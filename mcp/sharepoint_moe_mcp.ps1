#Requires -Version 5.1
<#
.SYNOPSIS
    DeepWork SharePoint + Autonomous Tool-Forge MCP Server (Stdio JSON-RPC 2.0).
.DESCRIPTION
    Zero-dependency Model Context Protocol (MCP) server for Antigravity IDE / CLI.
    - Dual-mode SharePoint transport:
        1) Live Microsoft Graph API when $env:SHAREPOINT_ACCESS_TOKEN is set
           (uses exact documentLibraryId, parentFolderId, folderName schema).
        2) Local OneDrive / SharePoint Sync Bridge fallback for instant zero-config operation.
    - Autonomous Tool Forging:
        Hot-loads custom forged tools from tools/forged/*.json + *.ps1 so the MoE agent
        can profile data, synthesize new tools, validate them, and expose them immediately.
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

[Console]::InputEncoding = New-Object System.Text.UTF8Encoding($false)
[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)

Add-Type -AssemblyName System.IO.Compression.FileSystem

$Script:DeepWorkRoot = if ($env:DEEPWORK_ROOT -and (Test-Path $env:DEEPWORK_ROOT)) {
    $env:DEEPWORK_ROOT
} else {
    Split-Path -Parent $PSScriptRoot
}
$Script:ConnectionsFile = Join-Path $Script:DeepWorkRoot 'config\sharepoint_connections.json'
$Script:RegistryFile    = Join-Path $Script:DeepWorkRoot 'tools\registry.json'
$Script:ForgedDir       = Join-Path $Script:DeepWorkRoot 'tools\forged'
$Script:PluginSkillsDir = Join-Path $Script:DeepWorkRoot '.agents\plugins\deepwork-sharepoint\skills'
$Script:AuditLogFile    = Join-Path $Script:DeepWorkRoot 'logs\agentic_audit.jsonl'
$Script:OperationsFile  = Join-Path $Script:DeepWorkRoot 'logs\async_operations.json'

function Write-StdErr([string]$Message) {
    [Console]::Error.WriteLine("[deepwork-sharepoint-moe] $Message")
}

function Write-AuditEvent([string]$Action, [hashtable]$Details) {
    try {
        $logDir = Split-Path -Parent $Script:AuditLogFile
        if (-not (Test-Path $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null }
        $entry = [ordered]@{
            timestamp = (Get-Date).ToUniversalTime().ToString('o')
            source    = 'mcp-server'
            action    = $Action
            details   = $Details
        }
        $json = ($entry | ConvertTo-Json -Compress -Depth 8)
        [System.IO.File]::AppendAllText($Script:AuditLogFile, "$json`n", (New-Object System.Text.UTF8Encoding($false)))
    } catch {
        Write-StdErr "Audit log warning: $($_.Exception.Message)"
    }
}

function Get-SharePointConnections {
    if (-not (Test-Path $Script:ConnectionsFile)) {
        return @{ defaultConnection = ''; connections = @{} }
    }
    return (Get-Content -Raw -Path $Script:ConnectionsFile -Encoding UTF8 | ConvertFrom-Json)
}

function Resolve-Connection {
    param(
        [string]$ConnectionKey,
        [string]$DocumentLibraryId,
        [string]$ParentFolderId
    )
    $cfg = Get-SharePointConnections
    $matched = $null
    $matchedKey = $null

    if ($ConnectionKey -and $cfg.connections.PSObject.Properties[$ConnectionKey]) {
        $matchedKey = $ConnectionKey
        $matched = $cfg.connections.$ConnectionKey
    } elseif ($DocumentLibraryId) {
        foreach ($prop in $cfg.connections.PSObject.Properties) {
            if ($prop.Value.documentLibraryId -eq $DocumentLibraryId) {
                if (-not $ParentFolderId -or $prop.Value.parentFolderId -eq $ParentFolderId) {
                    $matchedKey = $prop.Name
                    $matched = $prop.Value
                    break
                }
            }
        }
    } elseif ($cfg.defaultConnection -and $cfg.connections.PSObject.Properties[$cfg.defaultConnection]) {
        $matchedKey = $cfg.defaultConnection
        $matched = $cfg.connections.($cfg.defaultConnection)
    }

    return [ordered]@{
        key                 = $matchedKey
        folderName          = if ($matched) { $matched.folderName } else { '' }
        documentLibraryId   = if ($DocumentLibraryId) { $DocumentLibraryId } elseif ($matched) { $matched.documentLibraryId } else { '' }
        parentFolderId      = if ($ParentFolderId) { $ParentFolderId } elseif ($matched) { $matched.parentFolderId } else { 'root' }
        destinationFolderId = if ($matched -and $matched.PSObject.Properties['destinationFolderId']) { $matched.destinationFolderId } else { '' }
        localSyncPath       = if ($matched -and $matched.PSObject.Properties['localSyncPath']) { $matched.localSyncPath } else { '' }
        parentLocalSyncPath = if ($matched -and $matched.PSObject.Properties['parentLocalSyncPath']) { $matched.parentLocalSyncPath } else { '' }
    }
}

function Test-HasGraphToken {
    return (-not [string]::IsNullOrWhiteSpace($env:SHAREPOINT_ACCESS_TOKEN))
}

function Invoke-GraphRequest {
    param(
        [string]$Method,
        [string]$Uri,
        $Body = $null,
        [string]$ContentType = 'application/json'
    )
    $headers = @{
        Authorization = "Bearer $($env:SHAREPOINT_ACCESS_TOKEN)"
        Accept        = 'application/json'
    }
    $params = @{
        Method  = $Method
        Uri     = $Uri
        Headers = $headers
    }
    if ($null -ne $Body) {
        $params['ContentType'] = $ContentType
        $params['Body'] = if ($Body -is [string]) { $Body } else { ($Body | ConvertTo-Json -Depth 10 -Compress) }
    }
    return Invoke-RestMethod @params
}

function Read-OfficeText {
    param([string]$FilePath, [int]$MaxChars = 12000)
    $ext = [System.IO.Path]::GetExtension($FilePath).ToLowerInvariant()
    $zip = [System.IO.Compression.ZipFile]::OpenRead($FilePath)
    try {
        $sb = New-Object System.Text.StringBuilder
        if ($ext -eq '.docx') {
            $entry = $zip.GetEntry('word/document.xml')
            if ($entry) {
                $reader = New-Object System.IO.StreamReader($entry.Open())
                $xmlText = $reader.ReadToEnd(); $reader.Close()
                [xml]$doc = $xmlText
                $nodes = $doc.SelectNodes('//*[local-name()="t"]')
                foreach ($n in $nodes) { [void]$sb.Append($n.InnerText).Append(' ') }
            }
        } elseif ($ext -eq '.pptx') {
            $slides = $zip.Entries | Where-Object { $_.FullName -match '^ppt/slides/slide\d+\.xml$' } | Sort-Object FullName
            foreach ($s in $slides) {
                [void]$sb.AppendLine("--- $($s.Name) ---")
                $reader = New-Object System.IO.StreamReader($s.Open())
                $xmlText = $reader.ReadToEnd(); $reader.Close()
                [xml]$doc = $xmlText
                $nodes = $doc.SelectNodes('//*[local-name()="t"]')
                foreach ($n in $nodes) { [void]$sb.Append($n.InnerText).Append(' ') }
                [void]$sb.AppendLine('')
            }
        } elseif ($ext -eq '.xlsx') {
            $sharedStrings = @()
            $ssEntry = $zip.GetEntry('xl/sharedStrings.xml')
            if ($ssEntry) {
                $reader = New-Object System.IO.StreamReader($ssEntry.Open())
                $xmlText = $reader.ReadToEnd(); $reader.Close()
                [xml]$ssDoc = $xmlText
                foreach ($si in $ssDoc.SelectNodes('//*[local-name()="si"]')) {
                    $sharedStrings += $si.InnerText
                }
            }
            $wbEntry = $zip.GetEntry('xl/workbook.xml')
            $sheetNames = @()
            if ($wbEntry) {
                $reader = New-Object System.IO.StreamReader($wbEntry.Open())
                $xmlText = $reader.ReadToEnd(); $reader.Close()
                [xml]$wbDoc = $xmlText
                foreach ($sh in $wbDoc.SelectNodes('//*[local-name()="sheet"]')) {
                    $sheetNames += $sh.GetAttribute('name')
                }
            }
            [void]$sb.AppendLine("Sheets: $($sheetNames -join ', ')")
            $sheetEntries = $zip.Entries | Where-Object { $_.FullName -match '^xl/worksheets/sheet\d+\.xml$' } | Sort-Object FullName | Select-Object -First 3
            $sIdx = 0
            foreach ($se in $sheetEntries) {
                $sLabel = if ($sIdx -lt $sheetNames.Count) { $sheetNames[$sIdx] } else { $se.Name }
                [void]$sb.AppendLine("--- Sheet: $sLabel ---")
                $reader = New-Object System.IO.StreamReader($se.Open())
                $xmlText = $reader.ReadToEnd(); $reader.Close()
                [xml]$shDoc = $xmlText
                $rows = $shDoc.SelectNodes('//*[local-name()="row"]') | Select-Object -First 25
                foreach ($row in $rows) {
                    $vals = @()
                    foreach ($c in $row.SelectNodes('*[local-name()="c"]')) {
                        $t = $c.GetAttribute('t')
                        $vNode = $c.SelectSingleNode('*[local-name()="v"]')
                        $val = if ($vNode) { $vNode.InnerText } else { '' }
                        if ($t -eq 's' -and $val -match '^\d+$' -and [int]$val -lt $sharedStrings.Count) {
                            $val = $sharedStrings[[int]$val]
                        }
                        $vals += $val
                    }
                    [void]$sb.AppendLine(($vals -join ' | '))
                }
                $sIdx++
            }
        }
        $out = $sb.ToString()
        if ($out.Length -gt $MaxChars) { $out = $out.Substring(0, $MaxChars) + "`n...[truncated]" }
        return $out
    } finally {
        $zip.Dispose()
    }
}

function Get-ForgedTools {
    $tools = @()
    if (-not (Test-Path $Script:ForgedDir)) { return $tools }
    $manifests = Get-ChildItem -Path $Script:ForgedDir -Filter '*.json' -File -ErrorAction SilentlyContinue
    foreach ($m in $manifests) {
        try {
            $spec = Get-Content -Raw -Path $m.FullName -Encoding UTF8 | ConvertFrom-Json
            if ($spec.name -and $spec.scriptPath) {
                $tools += $spec
            }
        } catch {
            Write-StdErr "Skipping invalid forged tool manifest $($m.Name): $($_.Exception.Message)"
        }
    }
    return $tools
}

function Get-CoreToolsSchema {
    return @(
        @{
            name        = 'sp_list_connections'
            description = 'List all configured DeepWork SharePoint MCP connections including folderName, documentLibraryId, parentFolderId, and active transport mode (Graph API vs Local Sync Bridge).'
            inputSchema = @{
                type       = 'object'
                properties = @{}
            }
        },
        @{
            name        = 'sp_list_items'
            description = 'List files and subfolders in a SharePoint document library folder using documentLibraryId and parentFolderId (or a named connection key).'
            inputSchema = @{
                type       = 'object'
                properties = @{
                    connectionKey     = @{ type = 'string'; description = 'Named connection key from config/sharepoint_connections.json (defaults to analyst-lead-handoff-artifacts).' }
                    documentLibraryId = @{ type = 'string'; description = 'SharePoint document library / Graph driveId (e.g. b!koCaBBlJnUKxad1-...).' }
                    parentFolderId    = @{ type = 'string'; description = 'SharePoint parent folder item ID (e.g. 013SXOB3AJ4IBZNIUMSNFYS7KKJ4QYJ724 or root).' }
                    subPath           = @{ type = 'string'; description = 'Optional relative subfolder path when using local sync bridge.' }
                    includeParent     = @{ type = 'boolean'; description = 'When true in local sync bridge mode, also list sibling files in the parent folder.' }
                }
            }
        },
        @{
            name        = 'sp_create_folder'
            description = 'Create a folder in SharePoint matching the canonical Work IQ / Agent 365 MCP signature (folderName, documentLibraryId, parentFolderId).'
            inputSchema = @{
                type       = 'object'
                required   = @('folderName')
                properties = @{
                    folderName        = @{ type = 'string'; description = 'Name of the folder to create (e.g. Analyst Lead Handoff Artifacts).' }
                    documentLibraryId = @{ type = 'string'; description = 'SharePoint document library / Graph driveId.' }
                    parentFolderId    = @{ type = 'string'; description = 'SharePoint parent folder item ID.' }
                    connectionKey     = @{ type = 'string'; description = 'Optional named connection key to resolve default IDs.' }
                }
            }
        },
        @{
            name        = 'sp_upload_from_url'
            description = 'Copy/upload a file from a SharePoint or OneDrive sourceUrl into destinationDocumentLibraryId / destinationFolderId without modifying the original file. Returns a verbatim operationToken for sp_check_operation_status.'
            inputSchema = @{
                type       = 'object'
                required   = @('sourceUrl')
                properties = @{
                    sourceUrl                    = @{ type = 'string'; description = 'SharePoint or OneDrive URL of the source file.' }
                    destinationDocumentLibraryId = @{ type = 'string'; description = 'Destination SharePoint Document Library (Drive) ID.' }
                    destinationFolderId          = @{ type = 'string'; description = 'Destination folder item ID (e.g. 013SXOB3HLAHWRH7LUOZCY4X7VMCYGANGZ).' }
                    filename                     = @{ type = 'string'; description = 'Optional destination filename override.' }
                    connectionKey                = @{ type = 'string'; description = 'Optional named connection key for defaults.' }
                }
            }
        },
        @{
            name        = 'sp_copy_drive_item'
            description = 'Copy a SharePoint file or folder (DriveItem) across drives or within the same drive using sourcedoclibid, sourcefileid, destdoclibid, and destfolderid. Returns a verbatim operationToken for sp_check_operation_status.'
            inputSchema = @{
                type       = 'object'
                required   = @('sourcedoclibid', 'sourcefileid', 'destdoclibid', 'destfolderid')
                properties = @{
                    sourcedoclibid = @{ type = 'string'; description = 'Source Document Library (Drive) ID (e.g. b!I5HS3IH6SU2wBby...).' }
                    sourcefileid   = @{ type = 'string'; description = 'Source DriveItem ID (e.g. 01XRE5WR3RQXAJFNLKEVBZJ5XFDA7JV7GX).' }
                    destdoclibid   = @{ type = 'string'; description = 'Destination Document Library (Drive) ID.' }
                    destfolderid   = @{ type = 'string'; description = 'Destination Folder DriveItem ID (e.g. 013SXOB3CMC67EF26FDBH34L7YEXSUSNAN).' }
                    filename       = @{ type = 'string'; description = 'Optional destination name override.' }
                }
            }
        },
        @{
            name        = 'sp_check_operation_status'
            description = 'Check the status of an asynchronous sp_upload_from_url operation using the exact verbatim operationToken (no modification, truncation, or reformatting).'
            inputSchema = @{
                type       = 'object'
                required   = @('operationToken')
                properties = @{
                    operationToken = @{ type = 'string'; description = 'Exact verbatim operationToken returned by sp_upload_from_url.' }
                }
            }
        },
        @{
            name        = 'sp_read_artifact'
            description = 'Read and extract structured content from a file in the SharePoint connection (supports .md, .txt, .json, .csv, .xlsx, .docx, .pptx with zero external dependencies).'
            inputSchema = @{
                type       = 'object'
                required   = @('filePath')
                properties = @{
                    filePath      = @{ type = 'string'; description = 'File path (absolute or relative to the connection folder / parent sync folder).' }
                    connectionKey = @{ type = 'string'; description = 'Optional named connection key.' }
                    maxChars      = @{ type = 'integer'; description = 'Maximum characters to return (default 12000).' }
                }
            }
        },
        @{
            name        = 'sp_write_artifact'
            description = 'Write or upload a structured Markdown, JSON, or CSV handoff artifact to a SharePoint connection folder.'
            inputSchema = @{
                type       = 'object'
                required   = @('fileName', 'content')
                properties = @{
                    fileName          = @{ type = 'string'; description = 'Target file name (e.g. handoff_summary.md).' }
                    content           = @{ type = 'string'; description = 'UTF-8 text content to write.' }
                    connectionKey     = @{ type = 'string'; description = 'Named connection key (default: analyst-lead-handoff-artifacts).' }
                    documentLibraryId = @{ type = 'string'; description = 'Optional override SharePoint documentLibraryId.' }
                    parentFolderId    = @{ type = 'string'; description = 'Optional override SharePoint parentFolderId.' }
                }
            }
        },
        @{
            name        = 'moe_profile_data'
            description = 'Profile a file or folder of incoming SharePoint/local data to infer file types, schemas, columns/sheets/slides, and recommend autonomous tools to forge.'
            inputSchema = @{
                type       = 'object'
                properties = @{
                    targetPath    = @{ type = 'string'; description = 'Path to a file or directory to profile (defaults to the active connection folder).' }
                    connectionKey = @{ type = 'string'; description = 'Optional named connection key.' }
                }
            }
        },
        @{
            name        = 'moe_forge_tool'
            description = 'Autonomously synthesize, safety-check, register, and hot-expose a new reusable MCP tool and Antigravity SKILL.md derived from observed data.'
            inputSchema = @{
                type       = 'object'
                required   = @('name', 'description', 'inputSchema', 'scriptBody')
                properties = @{
                    name           = @{ type = 'string'; description = 'Lowercase snake_case tool identifier (e.g. parse_action_items).' }
                    description    = @{ type = 'string'; description = 'Clear third-person description of what the forged tool does.' }
                    inputSchema    = @{ type = 'object'; description = 'JSON Schema object describing the tool arguments.' }
                    scriptBody     = @{ type = 'string'; description = 'PowerShell script body receiving $ArgsJson (string) / $ToolArgs (PSCustomObject) and returning a JSON-serializable object.' }
                    sourceDataHint = @{ type = 'string'; description = 'Optional reference to the SharePoint artifact/schema this tool was forged from.' }
                    generateSkill  = @{ type = 'boolean'; description = 'Whether to also generate an Antigravity SKILL.md under .agents/plugins/deepwork-sharepoint/skills/ (default true).' }
                }
            }
        },
        @{
            name        = 'moe_list_forged_tools'
            description = 'List all autonomously forged tools registered in tools/forged/ and their metadata.'
            inputSchema = @{
                type       = 'object'
                properties = @{}
            }
        }
    )
}

function Get-Arg {
    param($Obj, [string]$Prop, $Default = $null)
    if ($null -eq $Obj) { return $Default }
    $p = $Obj.PSObject.Properties[$Prop]
    if ($null -ne $p -and $null -ne $p.Value) { return $p.Value }
    return $Default
}

function Invoke-CoreTool {
    param([string]$Name, $ToolArgs)
    if ($null -eq $ToolArgs) { $ToolArgs = [PSCustomObject]@{} }

    switch ($Name) {
        'sp_list_connections' {
            $cfg = Get-SharePointConnections
            $mode = if (Test-HasGraphToken) { 'microsoft-graph' } else { 'local-sync-bridge' }
            return [ordered]@{
                activeTransport   = $mode
                defaultConnection = $cfg.defaultConnection
                connections       = $cfg.connections
            }
        }

        'sp_list_items' {
            $conn = Resolve-Connection -ConnectionKey (Get-Arg $ToolArgs 'connectionKey' '') -DocumentLibraryId (Get-Arg $ToolArgs 'documentLibraryId' '') -ParentFolderId (Get-Arg $ToolArgs 'parentFolderId' '')
            if (Test-HasGraphToken -and $conn.documentLibraryId) {
                $itemPart = if ($conn.parentFolderId -and $conn.parentFolderId -ne 'root') { "items/$($conn.parentFolderId)/children" } else { 'root/children' }
                $uri = "https://graph.microsoft.com/v1.0/drives/$($conn.documentLibraryId)/$itemPart"
                $res = Invoke-GraphRequest -Method 'GET' -Uri $uri
                $items = @($res.value | ForEach-Object {
                    [ordered]@{
                        id           = $_.id
                        name         = $_.name
                        type         = if ($_.PSObject.Properties['folder']) { 'folder' } else { 'file' }
                        size         = $_.size
                        lastModified = $_.lastModifiedDateTime
                        webUrl       = $_.webUrl
                    }
                })
                return [ordered]@{
                    transport         = 'microsoft-graph'
                    documentLibraryId = $conn.documentLibraryId
                    parentFolderId    = $conn.parentFolderId
                    itemCount         = $items.Count
                    items             = $items
                }
            }

            $includeParent = [bool](Get-Arg $ToolArgs 'includeParent' $false)
            $subPath = [string](Get-Arg $ToolArgs 'subPath' '')
            $basePath = if ($includeParent -and $conn.parentLocalSyncPath -and (Test-Path $conn.parentLocalSyncPath)) {
                $conn.parentLocalSyncPath
            } elseif ($conn.localSyncPath -and (Test-Path $conn.localSyncPath)) {
                $conn.localSyncPath
            } elseif ($conn.parentLocalSyncPath -and (Test-Path $conn.parentLocalSyncPath)) {
                $conn.parentLocalSyncPath
            } else {
                $Script:DeepWorkRoot
            }
            if ($subPath) {
                $basePath = Join-Path $basePath $subPath
            }
            if (-not (Test-Path $basePath)) {
                throw "Target path not found: $basePath"
            }
            $items = @(Get-ChildItem -Path $basePath -ErrorAction SilentlyContinue | ForEach-Object {
                [ordered]@{
                    name         = $_.Name
                    fullPath     = $_.FullName
                    type         = if ($_.PSIsContainer) { 'folder' } else { 'file' }
                    extension    = $_.Extension.ToLowerInvariant()
                    sizeBytes    = if ($_.PSIsContainer) { 0 } else { $_.Length }
                    lastModified = $_.LastWriteTimeUtc.ToString('o')
                }
            })
            return [ordered]@{
                transport         = 'local-sync-bridge'
                connectionKey     = $conn.key
                folderName        = $conn.folderName
                documentLibraryId = $conn.documentLibraryId
                parentFolderId    = $conn.parentFolderId
                resolvedPath      = $basePath
                itemCount         = $items.Count
                items             = $items
            }
        }

        'sp_create_folder' {
            $folderName = [string](Get-Arg $ToolArgs 'folderName' '')
            if ([string]::IsNullOrWhiteSpace($folderName) -or $folderName -match '[\\/:*?"<>|]') {
                throw "Invalid folderName: '$folderName'"
            }
            $conn = Resolve-Connection -ConnectionKey (Get-Arg $ToolArgs 'connectionKey' '') -DocumentLibraryId (Get-Arg $ToolArgs 'documentLibraryId' '') -ParentFolderId (Get-Arg $ToolArgs 'parentFolderId' '')
            if (Test-HasGraphToken -and $conn.documentLibraryId) {
                $itemPart = if ($conn.parentFolderId -and $conn.parentFolderId -ne 'root') { "items/$($conn.parentFolderId)/children" } else { 'root/children' }
                $uri = "https://graph.microsoft.com/v1.0/drives/$($conn.documentLibraryId)/$itemPart"
                $body = @{
                    name                              = $folderName
                    folder                            = @{}
                    '@microsoft.graph.conflictBehavior' = 'rename'
                }
                $created = Invoke-GraphRequest -Method 'POST' -Uri $uri -Body $body
                Write-AuditEvent -Action 'sp_create_folder' -Details @{ transport = 'microsoft-graph'; folderName = $folderName; documentLibraryId = $conn.documentLibraryId; parentFolderId = $conn.parentFolderId }
                return [ordered]@{
                    transport         = 'microsoft-graph'
                    created           = $true
                    id                = $created.id
                    folderName        = $created.name
                    documentLibraryId = $conn.documentLibraryId
                    parentFolderId    = $conn.parentFolderId
                    webUrl            = $created.webUrl
                }
            }

            $parentDir = if ($conn.localSyncPath -and (Test-Path $conn.localSyncPath)) { $conn.localSyncPath } elseif ($conn.parentLocalSyncPath) { $conn.parentLocalSyncPath } else { Join-Path $Script:DeepWorkRoot 'artifacts' }
            $targetDir = Join-Path $parentDir $folderName
            $existed = Test-Path $targetDir
            if (-not $existed) { New-Item -ItemType Directory -Path $targetDir -Force | Out-Null }
            Write-AuditEvent -Action 'sp_create_folder' -Details @{ transport = 'local-sync-bridge'; folderName = $folderName; targetDir = $targetDir; alreadyExisted = $existed }
            return [ordered]@{
                transport         = 'local-sync-bridge'
                created           = (-not $existed)
                alreadyExisted    = $existed
                folderName        = $folderName
                documentLibraryId = $conn.documentLibraryId
                parentFolderId    = $conn.parentFolderId
                resolvedPath      = $targetDir
            }
        }

        'sp_upload_from_url' {
            $sourceUrl = [string](Get-Arg $ToolArgs 'sourceUrl' '')
            if ($sourceUrl -notmatch '^https://[a-zA-Z0-9.-]+\.sharepoint\.com/') {
                throw "sourceUrl must be a valid SharePoint or OneDrive HTTPS URL: '$sourceUrl'"
            }
            $argConnKey = [string](Get-Arg $ToolArgs 'connectionKey' '')
            $argDestLib = [string](Get-Arg $ToolArgs 'destinationDocumentLibraryId' '')
            $argDestFld = [string](Get-Arg $ToolArgs 'destinationFolderId' '')
            $argFile    = [string](Get-Arg $ToolArgs 'filename' '')

            $conn = Resolve-Connection -ConnectionKey $argConnKey -DocumentLibraryId $argDestLib -ParentFolderId ''
            $destLibId = if ($argDestLib) { $argDestLib } else { $conn.documentLibraryId }
            $destFolderId = if ($argDestFld) { $argDestFld } elseif ($conn.destinationFolderId) { $conn.destinationFolderId } else { $conn.parentFolderId }

            $derivedName = if ($argFile) {
                $argFile
            } elseif ($sourceUrl -match '[?&]file=([^&]+)') {
                [System.Uri]::UnescapeDataString($Matches[1])
            } else {
                [System.Uri]::UnescapeDataString(([System.Uri]$sourceUrl).Segments[-1])
            }

            $opToken = "dwop_" + ([guid]::NewGuid().ToString('N'))
            $status = 'queued'
            $transport = 'local-sync-bridge'
            $monitorUrl = ''
            $resolvedLocalFile = ''

            if (Test-HasGraphToken -and $destLibId -and $destFolderId) {
                $transport = 'microsoft-graph'
                $b64 = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($sourceUrl)).TrimEnd('=').Replace('/','_').Replace('+','-')
                $shareId = "u!$b64"
                $copyUri = "https://graph.microsoft.com/v1.0/shares/$shareId/driveItem/copy"
                $copyBody = @{
                    parentReference = @{
                        driveId = $destLibId
                        id      = $destFolderId
                    }
                    name = $derivedName
                }
                $resp = Invoke-WebRequest -Method POST -Uri $copyUri -Headers @{ Authorization = "Bearer $($env:SHAREPOINT_ACCESS_TOKEN)"; 'Content-Type' = 'application/json' } -Body ($copyBody | ConvertTo-Json -Depth 6 -Compress) -UseBasicParsing
                $monitorUrl = [string]$resp.Headers['Location']
                if ($monitorUrl) { $opToken = $monitorUrl }
                $status = 'inProgress'
            } else {
                if ($conn.localSyncPath) {
                    $cand = Join-Path $conn.localSyncPath $derivedName
                    if (Test-Path $cand -PathType Leaf) {
                        $resolvedLocalFile = $cand
                        $status = 'completed'
                    } else {
                        $status = 'pending_remote_token_or_sync'
                    }
                }
            }

            $logDir = Split-Path -Parent $Script:OperationsFile
            if (-not (Test-Path $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null }
            $ops = @{}
            if (Test-Path $Script:OperationsFile) {
                $existing = Get-Content -Raw -Path $Script:OperationsFile -Encoding UTF8 | ConvertFrom-Json
                foreach ($p in $existing.PSObject.Properties) { $ops[$p.Name] = $p.Value }
            }
            $ops[$opToken] = [ordered]@{
                operationToken               = $opToken
                transport                    = $transport
                status                       = $status
                sourceUrl                    = $sourceUrl
                filename                     = $derivedName
                destinationDocumentLibraryId = $destLibId
                destinationFolderId          = $destFolderId
                resolvedLocalFile            = $resolvedLocalFile
                monitorUrl                   = $monitorUrl
                createdAtUtc                 = (Get-Date).ToUniversalTime().ToString('o')
            }
            [System.IO.File]::WriteAllText($Script:OperationsFile, ($ops | ConvertTo-Json -Depth 10), (New-Object System.Text.UTF8Encoding($false)))
            Write-AuditEvent -Action 'sp_upload_from_url' -Details @{ transport = $transport; filename = $derivedName; status = $status; destinationFolderId = $destFolderId }

            return [ordered]@{
                transport                    = $transport
                status                       = $status
                operationToken               = $opToken
                filename                     = $derivedName
                destinationDocumentLibraryId = $destLibId
                destinationFolderId          = $destFolderId
                resolvedLocalFile            = $resolvedLocalFile
                note                         = 'Pass operationToken verbatim (character-for-character) to sp_check_operation_status.'
            }
        }

        'sp_copy_drive_item' {
            $srcDrive  = [string](Get-Arg $ToolArgs 'sourcedoclibid' '')
            $srcFileId = [string](Get-Arg $ToolArgs 'sourcefileid' '')
            $dstDrive  = [string](Get-Arg $ToolArgs 'destdoclibid' '')
            $dstFolder = [string](Get-Arg $ToolArgs 'destfolderid' '')
            $argName   = [string](Get-Arg $ToolArgs 'filename' '')
            if (-not $srcDrive -or -not $srcFileId -or -not $dstDrive -or -not $dstFolder) {
                throw 'sourcedoclibid, sourcefileid, destdoclibid, and destfolderid are all required.'
            }

            $copyMode = if ($srcDrive -eq $dstDrive) { 'intra-drive' } else { 'cross-drive' }
            $opToken = "dwcopy_" + ([guid]::NewGuid().ToString('N'))
            $status = 'tracked_local_bridge'
            $transport = 'local-sync-bridge'
            $monitorUrl = ''

            if (Test-HasGraphToken) {
                $transport = 'microsoft-graph'
                $copyUri = "https://graph.microsoft.com/v1.0/drives/$srcDrive/items/$srcFileId/copy"
                $copyBody = @{
                    parentReference = @{
                        driveId = $dstDrive
                        id      = $dstFolder
                    }
                }
                if ($argName) { $copyBody['name'] = $argName }
                $resp = Invoke-WebRequest -Method POST -Uri $copyUri -Headers @{ Authorization = "Bearer $($env:SHAREPOINT_ACCESS_TOKEN)"; 'Content-Type' = 'application/json' } -Body ($copyBody | ConvertTo-Json -Depth 6 -Compress) -UseBasicParsing
                $monitorUrl = [string]$resp.Headers['Location']
                if ($monitorUrl) { $opToken = $monitorUrl }
                $status = 'inProgress'
            }

            $logDir = Split-Path -Parent $Script:OperationsFile
            if (-not (Test-Path $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null }
            $ops = @{}
            if (Test-Path $Script:OperationsFile) {
                $existing = Get-Content -Raw -Path $Script:OperationsFile -Encoding UTF8 | ConvertFrom-Json
                foreach ($p in $existing.PSObject.Properties) { $ops[$p.Name] = $p.Value }
            }
            $ops[$opToken] = [ordered]@{
                operationToken = $opToken
                transport      = $transport
                copyMode       = $copyMode
                status         = $status
                sourcedoclibid = $srcDrive
                sourcefileid   = $srcFileId
                destdoclibid   = $dstDrive
                destfolderid   = $dstFolder
                monitorUrl     = $monitorUrl
                createdAtUtc   = (Get-Date).ToUniversalTime().ToString('o')
            }
            [System.IO.File]::WriteAllText($Script:OperationsFile, ($ops | ConvertTo-Json -Depth 10), (New-Object System.Text.UTF8Encoding($false)))
            Write-AuditEvent -Action 'sp_copy_drive_item' -Details @{ transport = $transport; copyMode = $copyMode; sourcefileid = $srcFileId; destfolderid = $dstFolder }

            return [ordered]@{
                transport      = $transport
                copyMode       = $copyMode
                status         = $status
                operationToken = $opToken
                sourcedoclibid = $srcDrive
                sourcefileid   = $srcFileId
                destdoclibid   = $dstDrive
                destfolderid   = $dstFolder
                note           = 'Pass operationToken verbatim (character-for-character) to sp_check_operation_status.'
            }
        }

        'sp_check_operation_status' {
            $opToken = [string]$ToolArgs.operationToken
            if ([string]::IsNullOrWhiteSpace($opToken)) {
                throw 'operationToken is required and must be passed verbatim.'
            }
            if ($opToken -match '^https://' -and (Test-HasGraphToken)) {
                $statusRes = Invoke-RestMethod -Method GET -Uri $opToken -Headers @{ Accept = 'application/json' }
                return [ordered]@{
                    transport      = 'microsoft-graph'
                    operationToken = $opToken
                    status         = $statusRes.status
                    percentage     = $statusRes.percentageComplete
                    resourceId     = $statusRes.resourceId
                }
            }
            if (-not (Test-Path $Script:OperationsFile)) {
                throw "No tracked operation found for operationToken: $opToken"
            }
            $ops = Get-Content -Raw -Path $Script:OperationsFile -Encoding UTF8 | ConvertFrom-Json
            if (-not $ops.PSObject.Properties[$opToken]) {
                throw "Unknown operationToken (ensure verbatim unmodified value): $opToken"
            }
            $rec = $ops.$opToken
            return $rec
        }

        'sp_read_artifact' {
            $conn = Resolve-Connection -ConnectionKey (Get-Arg $ToolArgs 'connectionKey' '')
            $maxChars = [int](Get-Arg $ToolArgs 'maxChars' 12000)
            $fp = [string](Get-Arg $ToolArgs 'filePath' '')
            if (-not (Test-Path $fp)) {
                foreach ($cand in @($conn.localSyncPath, $conn.parentLocalSyncPath, $Script:DeepWorkRoot)) {
                    if ($cand) {
                        $joined = Join-Path $cand $fp
                        if (Test-Path $joined) { $fp = $joined; break }
                    }
                }
            }
            if (-not (Test-Path $fp -PathType Leaf)) {
                throw "Artifact file not found: $fp"
            }
            $ext = [System.IO.Path]::GetExtension($fp).ToLowerInvariant()
            $content = if ($ext -in @('.docx', '.pptx', '.xlsx')) {
                Read-OfficeText -FilePath $fp -MaxChars $maxChars
            } elseif ($ext -eq '.pdf') {
                $bytes = [System.IO.File]::ReadAllBytes($fp)
                $ascii = [System.Text.Encoding]::ASCII.GetString($bytes)
                $pageMatches = [regex]::Matches($ascii, '/Type\s*/Page\b')
                $titleMatch = [regex]::Match($ascii, '/Title\s*\(([^)]{1,200})\)')
                $textRuns = [regex]::Matches($ascii, '\(([\x20-\x7E]{6,120})\)') | Select-Object -First 40 | ForEach-Object { $_.Groups[1].Value }
                "PDF Metadata -> EstimatedPages: $($pageMatches.Count), Title: $(if($titleMatch.Success){$titleMatch.Groups[1].Value}else{'(embedded)'}), SizeBytes: $($bytes.Length)`nExtracted ASCII strings sample:`n" + (($textRuns | Select-Object -Unique) -join "`n")
            } else {
                $raw = Get-Content -Raw -Path $fp -Encoding UTF8
                if ($raw.Length -gt $maxChars) { $raw.Substring(0, $maxChars) + "`n...[truncated]" } else { $raw }
            }
            return [ordered]@{
                filePath  = $fp
                extension = $ext
                sizeBytes = (Get-Item $fp).Length
                content   = $content
            }
        }

        'sp_write_artifact' {
            $fileName = [string](Get-Arg $ToolArgs 'fileName' '')
            if ([string]::IsNullOrWhiteSpace($fileName) -or $fileName -match '[\\/:*?"<>|]') {
                throw "Invalid fileName: '$fileName'"
            }
            $content = [string](Get-Arg $ToolArgs 'content' '')
            $conn = Resolve-Connection -ConnectionKey (Get-Arg $ToolArgs 'connectionKey' '') -DocumentLibraryId (Get-Arg $ToolArgs 'documentLibraryId' '') -ParentFolderId (Get-Arg $ToolArgs 'parentFolderId' '')

            if (Test-HasGraphToken -and $conn.documentLibraryId) {
                $itemPart = if ($conn.parentFolderId -and $conn.parentFolderId -ne 'root') { "items/$($conn.parentFolderId):/$($fileName):/content" } else { "root:/$($fileName):/content" }
                $uri = "https://graph.microsoft.com/v1.0/drives/$($conn.documentLibraryId)/$itemPart"
                $uploaded = Invoke-GraphRequest -Method 'PUT' -Uri $uri -Body $content -ContentType 'text/plain; charset=utf-8'
                Write-AuditEvent -Action 'sp_write_artifact' -Details @{ transport = 'microsoft-graph'; fileName = $fileName; bytes = $content.Length; documentLibraryId = $conn.documentLibraryId }
                return [ordered]@{
                    transport         = 'microsoft-graph'
                    written           = $true
                    id                = $uploaded.id
                    fileName          = $uploaded.name
                    webUrl            = $uploaded.webUrl
                    documentLibraryId = $conn.documentLibraryId
                    parentFolderId    = $conn.parentFolderId
                }
            }

            $targetDir = if ($conn.localSyncPath) { $conn.localSyncPath } else { Join-Path $Script:DeepWorkRoot 'artifacts' }
            if (-not (Test-Path $targetDir)) { New-Item -ItemType Directory -Path $targetDir -Force | Out-Null }
            $outPath = Join-Path $targetDir $fileName
            [System.IO.File]::WriteAllText($outPath, $content, (New-Object System.Text.UTF8Encoding($false)))
            Write-AuditEvent -Action 'sp_write_artifact' -Details @{ transport = 'local-sync-bridge'; outPath = $outPath; bytes = $content.Length }
            return [ordered]@{
                transport         = 'local-sync-bridge'
                written           = $true
                fileName          = $fileName
                resolvedPath      = $outPath
                bytes             = $content.Length
                documentLibraryId = $conn.documentLibraryId
                parentFolderId    = $conn.parentFolderId
            }
        }

        'moe_profile_data' {
            $conn = Resolve-Connection -ConnectionKey (Get-Arg $ToolArgs 'connectionKey' '')
            $argTarget = [string](Get-Arg $ToolArgs 'targetPath' '')
            $target = if ($argTarget) { $argTarget } elseif ($conn.localSyncPath -and (Test-Path $conn.localSyncPath)) { $conn.localSyncPath } else { $conn.parentLocalSyncPath }
            if (-not (Test-Path $target)) { throw "Target path not found: $target" }
            $files = if (Test-Path $target -PathType Leaf) { @(Get-Item $target) } else { @(Get-ChildItem -Path $target -File -ErrorAction SilentlyContinue) }

            $profiles = @()
            $recommendations = @()
            foreach ($f in $files) {
                $ext = $f.Extension.ToLowerInvariant()
                $summary = [ordered]@{
                    name         = $f.Name
                    fullPath     = $f.FullName
                    extension    = $ext
                    sizeBytes    = $f.Length
                    lastModified = $f.LastWriteTimeUtc.ToString('o')
                }
                if ($ext -eq '.csv') {
                    $rows = @(Import-Csv -Path $f.FullName | Select-Object -First 5)
                    $cols = if ($rows.Count -gt 0) { @($rows[0].PSObject.Properties.Name) } else { @() }
                    $summary['columns'] = $cols
                    $summary['sampleRows'] = $rows.Count
                    $recommendations += "Forge a structured query/validator tool for $($f.Name) columns: $($cols -join ', ')"
                } elseif ($ext -eq '.json') {
                    $obj = Get-Content -Raw -Path $f.FullName -Encoding UTF8 | ConvertFrom-Json
                    $summary['topLevelKeys'] = if ($obj -is [System.Array]) { @("Array(length=$($obj.Count))") } else { @($obj.PSObject.Properties.Name) }
                    $recommendations += "Forge a JSON schema/selector tool for $($f.Name)"
                } elseif ($ext -in @('.xlsx', '.docx', '.pptx')) {
                    $preview = Read-OfficeText -FilePath $f.FullName -MaxChars 1200
                    $summary['preview'] = $preview
                    $recommendations += "Forge an Office extractor/summarizer tool for $($f.Name) ($ext)"
                } elseif ($ext -eq '.pdf') {
                    $bytes = [System.IO.File]::ReadAllBytes($f.FullName)
                    $ascii = [System.Text.Encoding]::ASCII.GetString($bytes)
                    $pageCount = ([regex]::Matches($ascii, '/Type\s*/Page\b')).Count
                    $summary['estimatedPages'] = $pageCount
                    $recommendations += "Forge a PDF KPI/section indexer tool for $($f.Name) (~$pageCount pages)"
                } else {
                    $lines = @(Get-Content -Path $f.FullName -TotalCount 10 -ErrorAction SilentlyContinue)
                    $summary['previewLines'] = $lines
                }
                $profiles += $summary
            }

            return [ordered]@{
                targetPath          = $target
                connectionKey       = $conn.key
                documentLibraryId   = $conn.documentLibraryId
                parentFolderId      = $conn.parentFolderId
                fileCount           = $profiles.Count
                profiles            = $profiles
                suggestedToolForges = $recommendations
            }
        }

        'moe_forge_tool' {
            $toolName = [string]$ToolArgs.name
            if ($toolName -notmatch '^[a-z][a-z0-9_]{2,48}$') {
                throw "Tool name must be lowercase snake_case (3-49 chars, starting with a letter): '$toolName'"
            }
            $reserved = @('sp_list_connections','sp_list_items','sp_create_folder','sp_upload_from_url','sp_copy_drive_item','sp_check_operation_status','sp_read_artifact','sp_write_artifact','moe_profile_data','moe_forge_tool','moe_list_forged_tools')
            if ($toolName -in $reserved) {
                throw "Cannot overwrite core built-in tool: '$toolName'"
            }
            $scriptBody = [string]$ToolArgs.scriptBody
            $blockedPatterns = @(
                'Remove-Item\s+.*-Recurse',
                'Format-Volume',
                'Clear-Disk',
                'Stop-Computer',
                'Restart-Computer',
                'Invoke-Expression',
                '\biex\b',
                'Start-Process\s+.*cmd'
            )
            foreach ($bp in $blockedPatterns) {
                if ($scriptBody -match $bp) {
                    throw "Safety gate blocked forged tool '$toolName': matched restricted pattern '$bp'"
                }
            }

            if (-not (Test-Path $Script:ForgedDir)) { New-Item -ItemType Directory -Path $Script:ForgedDir -Force | Out-Null }
            $scriptPath = Join-Path $Script:ForgedDir "$toolName.ps1"
            $manifestPath = Join-Path $Script:ForgedDir "$toolName.json"

            $wrappedScript = @"
param([string]`$ArgsJson = '{}')
Set-StrictMode -Version Latest
`$ErrorActionPreference = 'Stop'
`$ToolArgs = if ([string]::IsNullOrWhiteSpace(`$ArgsJson)) { [PSCustomObject]@{} } else { `$ArgsJson | ConvertFrom-Json }
`$DeepWorkRoot = '$($Script:DeepWorkRoot -replace "'","''")'

# --- Forged Tool Body ($toolName) ---
$scriptBody
"@
            [System.IO.File]::WriteAllText($scriptPath, $wrappedScript, (New-Object System.Text.UTF8Encoding($false)))

            # Syntax check using PowerShell parser
            $parseErrors = $null
            [void][System.Management.Automation.Language.Parser]::ParseFile($scriptPath, [ref]$null, [ref]$parseErrors)
            if ($parseErrors -and $parseErrors.Count -gt 0) {
                Remove-Item -Path $scriptPath -Force -ErrorAction SilentlyContinue
                $errMsgs = ($parseErrors | ForEach-Object { $_.Message }) -join '; '
                throw "Forged tool PowerShell syntax error: $errMsgs"
            }

            $manifest = [ordered]@{
                name           = $toolName
                description    = [string]$ToolArgs.description
                inputSchema    = $ToolArgs.inputSchema
                scriptPath     = $scriptPath
                sourceDataHint = if ($ToolArgs.PSObject.Properties['sourceDataHint']) { [string]$ToolArgs.sourceDataHint } else { '' }
                createdAtUtc   = (Get-Date).ToUniversalTime().ToString('o')
                verified       = $true
            }
            [System.IO.File]::WriteAllText($manifestPath, ($manifest | ConvertTo-Json -Depth 15), (New-Object System.Text.UTF8Encoding($false)))

            # Update registry.json
            $allForged = @(Get-ForgedTools | ForEach-Object {
                [ordered]@{
                    name         = $_.name
                    description  = $_.description
                    manifestPath = (Join-Path $Script:ForgedDir "$($_.name).json")
                    createdAtUtc = $_.createdAtUtc
                    verified     = $_.verified
                }
            })
            $regObj = [ordered]@{
                updatedAtUtc = (Get-Date).ToUniversalTime().ToString('o')
                forgedTools  = $allForged
            }
            [System.IO.File]::WriteAllText($Script:RegistryFile, ($regObj | ConvertTo-Json -Depth 10), (New-Object System.Text.UTF8Encoding($false)))

            $skillPath = ''
            $genSkill = if ($ToolArgs.PSObject.Properties['generateSkill']) { [bool]$ToolArgs.generateSkill } else { $true }
            if ($genSkill) {
                $skillSlug = "forged-" + ($toolName -replace '_', '-')
                $skillDir = Join-Path $Script:PluginSkillsDir $skillSlug
                if (-not (Test-Path $skillDir)) { New-Item -ItemType Directory -Path $skillDir -Force | Out-Null }
                $skillPath = Join-Path $skillDir 'SKILL.md'
                $skillContent = @"
---
name: $skillSlug
description: >-
  Autonomously forged DeepWork tool ($toolName). $($ToolArgs.description)
---

# Forged Tool: ``$toolName``

- **MCP Tool Name**: ``$toolName``
- **Manifest**: ``tools/forged/$toolName.json``
- **Script**: ``tools/forged/$toolName.ps1``
- **Source Data**: $($manifest.sourceDataHint)

## Input Schema

``````json
$($ToolArgs.inputSchema | ConvertTo-Json -Depth 10)
``````

## Usage

Invoke the MCP tool ``$toolName`` directly via ``deepwork-sharepoint-moe`` and verify its structured JSON output before publishing handoff artifacts to SharePoint.
"@
                [System.IO.File]::WriteAllText($skillPath, $skillContent, (New-Object System.Text.UTF8Encoding($false)))
            }

            Write-AuditEvent -Action 'moe_forge_tool' -Details @{ toolName = $toolName; manifestPath = $manifestPath; skillPath = $skillPath }
            return [ordered]@{
                forged       = $true
                hotLoaded    = $true
                name         = $toolName
                manifestPath = $manifestPath
                scriptPath   = $scriptPath
                skillPath    = $skillPath
                message      = "Tool '$toolName' forged, syntax-verified, registered, and immediately callable via tools/call."
            }
        }

        'moe_list_forged_tools' {
            $list = @(Get-ForgedTools)
            return [ordered]@{
                count = $list.Count
                tools = $list
            }
        }

        default {
            # Check dynamic forged tools
            $forged = Get-ForgedTools | Where-Object { $_.name -eq $Name } | Select-Object -First 1
            if ($null -eq $forged) {
                throw "Unknown tool: '$Name'"
            }
            if (-not (Test-Path $forged.scriptPath)) {
                throw "Forged tool script missing: $($forged.scriptPath)"
            }
            $argsJson = ($ToolArgs | ConvertTo-Json -Compress -Depth 15)
            $result = & $forged.scriptPath -ArgsJson $argsJson
            Write-AuditEvent -Action "forged:$Name" -Details @{ status = 'ok' }
            return $result
        }
    }
}

function Send-JsonRpcResponse {
    param($Id, $Result = $null, $ErrorObj = $null)
    $resp = [ordered]@{
        jsonrpc = '2.0'
        id      = $Id
    }
    if ($null -ne $ErrorObj) {
        $resp['error'] = $ErrorObj
    } else {
        $resp['result'] = $Result
    }
    $line = ($resp | ConvertTo-Json -Compress -Depth 20)
    [Console]::Out.WriteLine($line)
    [Console]::Out.Flush()
}

# --- Main Stdio JSON-RPC 2.0 Event Loop ---
while ($null -ne ($line = [Console]::In.ReadLine())) {
    if ([string]::IsNullOrWhiteSpace($line)) { continue }
    $req = $null
    try {
        $req = $line | ConvertFrom-Json
    } catch {
        Send-JsonRpcResponse -Id $null -ErrorObj @{ code = -32700; message = "Parse error: $($_.Exception.Message)" }
        continue
    }

    $hasId = $null -ne $req.PSObject.Properties['id']
    $id = if ($hasId) { $req.id } else { $null }
    $method = [string]$req.method

    # Notifications have no id and expect no response
    if (-not $hasId) { continue }

    try {
        switch ($method) {
            'initialize' {
                Send-JsonRpcResponse -Id $id -Result ([ordered]@{
                    protocolVersion = '2024-11-05'
                    capabilities    = [ordered]@{
                        tools     = [ordered]@{ listChanged = $true }
                        resources = [ordered]@{ subscribe = $false; listChanged = $false }
                    }
                    serverInfo      = [ordered]@{
                        name    = 'deepwork-sharepoint-moe'
                        version = '1.0.0'
                    }
                })
            }

            'ping' {
                Send-JsonRpcResponse -Id $id -Result @{}
            }

            'tools/list' {
                $allTools = @()
                $allTools += Get-CoreToolsSchema
                foreach ($ft in (Get-ForgedTools)) {
                    $allTools += [ordered]@{
                        name        = $ft.name
                        description = "[Forged] $($ft.description)"
                        inputSchema = $ft.inputSchema
                    }
                }
                Send-JsonRpcResponse -Id $id -Result ([ordered]@{ tools = $allTools })
            }

            'tools/call' {
                $toolName = [string]$req.params.name
                $toolArgs = if ($req.params.PSObject.Properties['arguments']) { $req.params.arguments } else { [PSCustomObject]@{} }
                try {
                    $data = Invoke-CoreTool -Name $toolName -ToolArgs $toolArgs
                    $textPayload = if ($data -is [string]) { $data } else { ($data | ConvertTo-Json -Depth 15) }
                    Send-JsonRpcResponse -Id $id -Result ([ordered]@{
                        content = @(
                            [ordered]@{
                                type = 'text'
                                text = $textPayload
                            }
                        )
                        isError = $false
                    })
                } catch {
                    Send-JsonRpcResponse -Id $id -Result ([ordered]@{
                        content = @(
                            [ordered]@{
                                type = 'text'
                                text = "Tool error ($toolName): $($_.Exception.Message)"
                            }
                        )
                        isError = $true
                    })
                }
            }

            'resources/list' {
                Send-JsonRpcResponse -Id $id -Result ([ordered]@{
                    resources = @(
                        [ordered]@{
                            uri         = 'deepwork://connections/sharepoint'
                            name        = 'SharePoint Connections Registry'
                            description = 'Configured SharePoint documentLibraryId & parentFolderId targets including Analyst Lead Handoff Artifacts.'
                            mimeType    = 'application/json'
                        },
                        [ordered]@{
                            uri         = 'deepwork://moe/experts'
                            name        = 'MoE Expert Routing Specification'
                            description = 'Sparse Mixture-of-Experts routing table and tool ownership.'
                            mimeType    = 'application/json'
                        }
                    )
                })
            }

            'resources/read' {
                $uri = [string]$req.params.uri
                $fileToRead = switch ($uri) {
                    'deepwork://connections/sharepoint' { $Script:ConnectionsFile }
                    'deepwork://moe/experts'            { Join-Path $Script:DeepWorkRoot 'config\moe_experts.json' }
                    default                             { throw "Unknown resource URI: $uri" }
                }
                $txt = Get-Content -Raw -Path $fileToRead -Encoding UTF8
                Send-JsonRpcResponse -Id $id -Result ([ordered]@{
                    contents = @(
                        [ordered]@{
                            uri      = $uri
                            mimeType = 'application/json'
                            text     = $txt
                        }
                    )
                })
            }

            default {
                Send-JsonRpcResponse -Id $id -ErrorObj @{ code = -32601; message = "Method not found: $method" }
            }
        }
    } catch {
        Send-JsonRpcResponse -Id $id -ErrorObj @{ code = -32603; message = $_.Exception.Message }
    }
}
