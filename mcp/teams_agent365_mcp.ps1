#Requires -Version 5.1
<#
.SYNOPSIS
    DeepWork Teams Agent 365 MCP Server (Stdio JSON-RPC 2.0, zero external dependencies).
.DESCRIPTION
    Implements the Teams Agent 365 MCP tool contract (`mcp_TeamsServer`) in dual-mode:
      1) Live Agent 365 / Microsoft Graph API when AGENT365_ACCESS_TOKEN (+ valid AGENT365_ENVIRONMENT_ID)
         or GRAPH_ACCESS_TOKEN is configured.
      2) Local OneDrive / SharePoint Sync Bridge + workspace artifact fallback for immediate zero-config operation.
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
$Script:AuditLogFile    = Join-Path $Script:DeepWorkRoot 'logs\agentic_audit.jsonl'
$Script:HandoffsFile    = Join-Path $Script:DeepWorkRoot 'logs\teams_handoffs.json'
$Script:DefaultEpmoPath = 'C:\Users\9004530\OneDrive - HD Supply, Inc\Documents\Copilot\EPMO'
$Script:Utf8NoBom       = New-Object System.Text.UTF8Encoding($false)

function Write-StdErr([string]$Message) {
    [Console]::Error.WriteLine("[teams-agent365-mcp] $Message")
}

function Get-Arg {
    param($Obj, [string]$Prop, $Default = $null)
    if ($null -eq $Obj) { return $Default }
    $p = $Obj.PSObject.Properties[$Prop]
    if ($null -ne $p -and $null -ne $p.Value) { return $p.Value }
    return $Default
}

function Has-Prop($Obj, [string]$Name) {
    return ($null -ne $Obj -and $null -ne $Obj.PSObject.Properties[$Name])
}

function As-Array($Val) {
    if ($null -eq $Val) { return ,([object[]]@()) }
    if ($Val -is [string] -or $Val -is [System.Collections.IDictionary]) { return ,([object[]]@($Val)) }
    return ,([object[]]@($Val))
}

function Write-AuditEvent([string]$Action, [hashtable]$Details) {
    try {
        $logDir = Split-Path -Parent $Script:AuditLogFile
        if (-not (Test-Path $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null }
        $entry = [ordered]@{
            timestamp = (Get-Date).ToUniversalTime().ToString('o')
            source    = 'teams-agent365-mcp'
            action    = $Action
            details   = $Details
        }
        [System.IO.File]::AppendAllText($Script:AuditLogFile, (($entry | ConvertTo-Json -Compress -Depth 8) + "`n"), $Script:Utf8NoBom)
    } catch {
        Write-StdErr "Audit log warning: $($_.Exception.Message)"
    }
}

function Get-SharePointConfig {
    if (-not (Test-Path $Script:ConnectionsFile)) { return $null }
    return ([System.IO.File]::ReadAllText($Script:ConnectionsFile, $Script:Utf8NoBom) | ConvertFrom-Json)
}

function Get-EpmoBasePath {
    $cfg = Get-SharePointConfig
    if ($cfg -and (Has-Prop $cfg 'connections') -and (Has-Prop $cfg.connections 'analyst-lead-handoff-artifacts')) {
        $conn = $cfg.connections.'analyst-lead-handoff-artifacts'
        if ((Has-Prop $conn 'parentLocalSyncPath') -and $conn.parentLocalSyncPath -and (Test-Path $conn.parentLocalSyncPath)) {
            return [string]$conn.parentLocalSyncPath
        }
    }
    return $Script:DefaultEpmoPath
}

function Get-TeamsTransport {
    if (-not [string]::IsNullOrWhiteSpace($env:AGENT365_ACCESS_TOKEN) -and
        -not [string]::IsNullOrWhiteSpace($env:AGENT365_ENVIRONMENT_ID) -and
        ($env:AGENT365_ENVIRONMENT_ID -notmatch '<YOUR_')) {
        return 'agent365-remote'
    }
    if (-not [string]::IsNullOrWhiteSpace($env:GRAPH_ACCESS_TOKEN)) {
        return 'microsoft-graph'
    }
    return 'local-sync-bridge'
}

function Get-ToolsSchema {
    return @(
        @{
            name        = 'teams_list_channels'
            description = 'List configured Teams sites/channels, active transport mode (Agent 365, Microsoft Graph, or Local Sync Bridge), and the DeepWork handoff destination.'
            inputSchema = @{
                type       = 'object'
                properties = @{}
            }
        },
        @{
            name        = 'teams_list_meeting_recordings'
            description = 'Scan Copilot EPMO Recordings and synced SharePoint folders for meeting recordings, transcripts, and Wave/governance call artifacts (.mp4, .vtt, .docx, .pptx, .pdf).'
            inputSchema = @{
                type       = 'object'
                properties = @{
                    filter = @{ type = 'string'; description = 'Optional substring filter applied to filename or path.' }
                }
            }
        },
        @{
            name        = 'teams_post_handoff_card'
            description = 'Create and persist a structured Teams Adaptive Card handoff record in logs/teams_handoffs.json, optionally publishing a Markdown summary to the synced EPMO SharePoint bridge.'
            inputSchema = @{
                type       = 'object'
                required   = @('title', 'summary')
                properties = @{
                    title                   = @{ type = 'string'; description = 'Card title.' }
                    summary                 = @{ type = 'string'; description = 'Concise executive handoff summary.' }
                    channelOrSite           = @{ type = 'string'; description = 'Target Teams site or channel identifier (default: teams/hds-cto-pte).' }
                    artifactLinks           = @{ type = 'array'; items = @{ type = 'string' }; description = 'Optional list of artifact filenames or URLs.' }
                    writeToSharePointBridge = @{ type = 'boolean'; description = 'When true, also write a Markdown summary file to the synced EPMO folder.' }
                }
            }
        },
        @{
            name        = 'teams_list_handoffs'
            description = 'List persisted Teams handoff cards from logs/teams_handoffs.json along with declarative agent conversation starters.'
            inputSchema = @{
                type       = 'object'
                properties = @{
                    limit = @{ type = 'integer'; description = 'Maximum number of recent handoffs to return (default 20).' }
                }
            }
        },
        @{
            name        = 'teams_inspect_app_package'
            description = 'Inspect M365 Copilot / Teams app manifests (manifest.json, declarativeAgent.json, ai-plugin.json) and HubCore.zip package metadata.'
            inputSchema = @{
                type       = 'object'
                properties = @{}
            }
        }
    )
}

function Invoke-TeamsTool {
    param([string]$Name, $ToolArgs)
    if ($null -eq $ToolArgs) { $ToolArgs = [PSCustomObject]@{} }

    switch ($Name) {
        'teams_list_channels' {
            $transport = Get-TeamsTransport
            $cfg = Get-SharePointConfig
            $teamSites = @()
            $handoffDest = $null

            if ($cfg -and (Has-Prop $cfg 'sourceDomains')) {
                foreach ($dom in @($cfg.sourceDomains)) {
                    if ((Has-Prop $dom 'siteUrl') -and ([string]$dom.siteUrl -match '/teams/')) {
                        $locs = @()
                        if (Has-Prop $dom 'folderLocations') {
                            $locs = @($dom.folderLocations | ForEach-Object {
                                [ordered]@{
                                    id            = $_.id
                                    libraryOrPath = $_.libraryOrPath
                                    fullUrl       = $_.fullUrl
                                }
                            })
                        }
                        $teamSites += [ordered]@{
                            id                = $dom.id
                            siteUrl           = $dom.siteUrl
                            category          = $dom.category
                            targetConnections = (As-Array $dom.targetConnections)
                            folderLocations   = (As-Array $locs)
                        }
                    }
                }
            }

            if ($cfg -and (Has-Prop $cfg 'connections') -and (Has-Prop $cfg.connections 'analyst-lead-handoff-artifacts')) {
                $c = $cfg.connections.'analyst-lead-handoff-artifacts'
                $handoffDest = [ordered]@{
                    connectionKey       = 'analyst-lead-handoff-artifacts'
                    folderName          = $c.folderName
                    documentLibraryId   = $c.documentLibraryId
                    parentFolderId      = $c.parentFolderId
                    destinationFolderId = $c.destinationFolderId
                    localSyncPath       = $c.localSyncPath
                    parentLocalSyncPath = $c.parentLocalSyncPath
                }
            }

            $joinedTeams = @()
            $graphNote = $null
            if ($transport -eq 'microsoft-graph') {
                try {
                    $resp = Invoke-RestMethod -Method GET -Uri 'https://graph.microsoft.com/v1.0/me/joinedTeams' -Headers @{
                        Authorization = "Bearer $($env:GRAPH_ACCESS_TOKEN)"
                        Accept        = 'application/json'
                    }
                    if ($resp -and (Has-Prop $resp 'value')) {
                        $joinedTeams = @($resp.value | ForEach-Object {
                            [ordered]@{
                                id          = $_.id
                                displayName = $_.displayName
                                description = $_.description
                            }
                        })
                    }
                } catch {
                    $graphNote = "Graph API fallback to local config: $($_.Exception.Message)"
                }
            }

            $result = [ordered]@{
                activeTransport     = $transport
                mcpServerName       = 'mcp_TeamsServer'
                teamSiteCount       = @($teamSites).Count
                configuredTeamSites = (As-Array $teamSites)
                handoffDestination  = $handoffDest
            }
            if (@($joinedTeams).Count -gt 0) { $result['joinedTeams'] = (As-Array $joinedTeams) }
            if ($graphNote) { $result['graphNote'] = $graphNote }
            return $result
        }

        'teams_list_meeting_recordings' {
            $filter = [string](Get-Arg $ToolArgs 'filter' '')
            $epmoBase = Get-EpmoBasePath
            $recPath = Join-Path $epmoBase 'Recordings'
            $exts = @('.mp4', '.vtt', '.docx', '.pptx', '.pdf')
            $seen = @{}
            $items = @()

            foreach ($dir in @($recPath, $epmoBase)) {
                if (-not [string]::IsNullOrWhiteSpace($dir) -and (Test-Path $dir)) {
                    $found = @(Get-ChildItem -Path $dir -Recurse -File -ErrorAction SilentlyContinue | Where-Object {
                        $exts -contains $_.Extension.ToLowerInvariant()
                    })
                    foreach ($f in $found) {
                        if ($seen.ContainsKey($f.FullName)) { continue }
                        if (-not [string]::IsNullOrWhiteSpace($filter)) {
                            $needle = $filter.ToLowerInvariant()
                            if (-not ($f.Name.ToLowerInvariant().Contains($needle) -or $f.FullName.ToLowerInvariant().Contains($needle))) {
                                continue
                            }
                        }
                        $seen[$f.FullName] = $true
                        $items += [ordered]@{
                            name         = $f.Name
                            fullPath     = $f.FullName
                            extension    = $f.Extension.ToLowerInvariant()
                            sizeBytes    = $f.Length
                            lastModified = $f.LastWriteTimeUtc.ToString('o')
                        }
                    }
                }
            }

            $sorted = @($items | Sort-Object { $_.lastModified } -Descending)
            return [ordered]@{
                activeTransport = (Get-TeamsTransport)
                mcpServerName   = 'mcp_TeamsServer'
                recordingsPath  = $recPath
                epmoBasePath    = $epmoBase
                filter          = $filter
                count           = $sorted.Count
                recordings      = (As-Array $sorted)
            }
        }

        'teams_post_handoff_card' {
            $title   = [string](Get-Arg $ToolArgs 'title' '')
            $summary = [string](Get-Arg $ToolArgs 'summary' '')
            if ([string]::IsNullOrWhiteSpace($title) -or [string]::IsNullOrWhiteSpace($summary)) {
                throw 'title and summary are required.'
            }
            $channelOrSite = [string](Get-Arg $ToolArgs 'channelOrSite' 'teams/hds-cto-pte')
            if ([string]::IsNullOrWhiteSpace($channelOrSite)) { $channelOrSite = 'teams/hds-cto-pte' }
            $rawLinks = Get-Arg $ToolArgs 'artifactLinks' @()
            $links = @($rawLinks | ForEach-Object { [string]$_ } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            $writeBridge = [bool](Get-Arg $ToolArgs 'writeToSharePointBridge' $false)

            $transport = Get-TeamsTransport
            $cardId = 'tmcard_' + [guid]::NewGuid().ToString('N').Substring(0, 12)
            $ts = (Get-Date).ToUniversalTime().ToString('o')

            $card = [ordered]@{
                cardId        = $cardId
                timestamp     = $ts
                title         = $title
                summary       = $summary
                channelOrSite = $channelOrSite
                artifactLinks = (As-Array $links)
                transport     = $transport
                adaptiveCard  = [ordered]@{
                    type    = 'AdaptiveCard'
                    version = '1.5'
                    body    = @(
                        [ordered]@{ type = 'TextBlock'; size = 'Medium'; weight = 'Bolder'; text = $title },
                        [ordered]@{ type = 'TextBlock'; wrap = $true; text = $summary }
                    )
                }
            }

            $logDir = Split-Path -Parent $Script:HandoffsFile
            if (-not (Test-Path $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null }

            $existing = @()
            if (Test-Path $Script:HandoffsFile) {
                $rawJson = [System.IO.File]::ReadAllText($Script:HandoffsFile, $Script:Utf8NoBom)
                if (-not [string]::IsNullOrWhiteSpace($rawJson)) {
                    $parsed = $rawJson | ConvertFrom-Json
                    if ($parsed -is [System.Array]) {
                        $existing = @($parsed)
                    } elseif ($null -ne $parsed) {
                        $existing = @($parsed)
                    }
                }
            }
            $updated = @($existing + @($card))
            [System.IO.File]::WriteAllText($Script:HandoffsFile, (ConvertTo-Json -InputObject $updated -Depth 12), $Script:Utf8NoBom)

            $bridgeFile = ''
            if ($writeBridge) {
                $epmoDir = Get-EpmoBasePath
                if (-not (Test-Path $epmoDir)) { New-Item -ItemType Directory -Path $epmoDir -Force | Out-Null }
                $safeSlug = ($title.ToLowerInvariant() -replace '[^a-z0-9]+', '_').Trim('_')
                if ($safeSlug.Length -gt 40) { $safeSlug = $safeSlug.Substring(0, 40) }
                if ([string]::IsNullOrWhiteSpace($safeSlug)) { $safeSlug = 'handoff' }
                $bridgeFile = Join-Path $epmoDir "${cardId}_${safeSlug}.md"
                $linksBlock = if ($links.Count -gt 0) { ($links | ForEach-Object { "- $_" }) -join "`n" } else { '- (none)' }
                $md = @"
# Teams Handoff Card: $title

- **Card ID**: ``$cardId``
- **Timestamp (UTC)**: $ts
- **Channel / Site**: ``$channelOrSite``
- **Transport**: ``$transport``

## Summary

$summary

## Linked Artifacts

$linksBlock
"@
                [System.IO.File]::WriteAllText($bridgeFile, $md, $Script:Utf8NoBom)
            }

            Write-AuditEvent -Action 'teams_post_handoff_card' -Details @{
                cardId        = $cardId
                channelOrSite = $channelOrSite
                transport     = $transport
                wroteBridge   = $writeBridge
            }

            return [ordered]@{
                posted           = $true
                cardId           = $cardId
                timestamp        = $ts
                channelOrSite    = $channelOrSite
                transport        = $transport
                handoffsLogPath  = $Script:HandoffsFile
                sharePointBridge = $bridgeFile
                card             = $card
            }
        }

        'teams_list_handoffs' {
            $limit = [Math]::Max([int](Get-Arg $ToolArgs 'limit' 20), 1)
            $handoffs = @()
            if (Test-Path $Script:HandoffsFile) {
                $rawJson = [System.IO.File]::ReadAllText($Script:HandoffsFile, $Script:Utf8NoBom)
                if (-not [string]::IsNullOrWhiteSpace($rawJson)) {
                    $parsed = $rawJson | ConvertFrom-Json
                    $all = if ($parsed -is [System.Array]) { @($parsed) } else { @($parsed) }
                    if ($all.Count -gt $limit) {
                        $handoffs = @($all[($all.Count - $limit)..($all.Count - 1)])
                    } else {
                        $handoffs = $all
                    }
                }
            }

            $daPath = Join-Path $Script:DeepWorkRoot 'm365-copilot\declarativeAgent.json'
            $hcPath = Join-Path $Script:DeepWorkRoot 'm365-copilot\hubcore\extracted\declarativeAgent_0.json'
            $daStarters = @()
            $hcStarters = @()
            if (Test-Path $daPath) {
                $da = [System.IO.File]::ReadAllText($daPath, $Script:Utf8NoBom) | ConvertFrom-Json
                if (Has-Prop $da 'conversation_starters') { $daStarters = @($da.conversation_starters) }
            }
            if (Test-Path $hcPath) {
                $hc = [System.IO.File]::ReadAllText($hcPath, $Script:Utf8NoBom) | ConvertFrom-Json
                if (Has-Prop $hc 'conversation_starters') { $hcStarters = @($hc.conversation_starters) }
            }

            return [ordered]@{
                count                      = @($handoffs).Count
                handoffs                   = (As-Array $handoffs)
                declarativeAgentStarters   = (As-Array $daStarters)
                hubCoreAgentStarters       = (As-Array $hcStarters)
            }
        }

        'teams_inspect_app_package' {
            $m365Dir    = Join-Path $Script:DeepWorkRoot 'm365-copilot'
            $mfPath     = Join-Path $m365Dir 'manifest.json'
            $daPath     = Join-Path $m365Dir 'declarativeAgent.json'
            $pluginPath = Join-Path $m365Dir 'ai-plugin.json'
            $zipPath    = Join-Path $m365Dir 'hubcore\HubCore.zip'

            $manifestInfo = $null
            if (Test-Path $mfPath) {
                $mf = [System.IO.File]::ReadAllText($mfPath, $Script:Utf8NoBom) | ConvertFrom-Json
                $manifestInfo = [ordered]@{
                    exists          = $true
                    id              = $mf.id
                    version         = $mf.version
                    manifestVersion = $mf.manifestVersion
                    shortName       = $mf.name.short
                    validDomains    = @($mf.validDomains)
                }
            }

            $daInfo = $null
            if (Test-Path $daPath) {
                $da = [System.IO.File]::ReadAllText($daPath, $Script:Utf8NoBom) | ConvertFrom-Json
                $spUrls = @()
                if (Has-Prop $da 'capabilities') {
                    foreach ($cap in @($da.capabilities)) {
                        if ($cap.name -eq 'OneDriveAndSharePoint' -and (Has-Prop $cap 'items_by_url')) {
                            $spUrls = @($cap.items_by_url | ForEach-Object { $_.url })
                        }
                    }
                }
                $daInfo = [ordered]@{
                    exists             = $true
                    version            = $da.version
                    name               = $da.name
                    sharePointUrlCount = $spUrls.Count
                    sharePointUrls     = $spUrls
                    actionCount        = if (Has-Prop $da 'actions') { @($da.actions).Count } else { 0 }
                }
            }

            $pluginInfo = $null
            if (Test-Path $pluginPath) {
                $pl = [System.IO.File]::ReadAllText($pluginPath, $Script:Utf8NoBom) | ConvertFrom-Json
                $rt = if ((Has-Prop $pl 'runtimes') -and @($pl.runtimes).Count -gt 0) { $pl.runtimes[0] } else { $null }
                $fnNames = if (Has-Prop $pl 'functions') { @($pl.functions | ForEach-Object { $_.name }) } else { @() }
                $pluginInfo = [ordered]@{
                    exists               = $true
                    schemaVersion        = $pl.schema_version
                    namespace            = $pl.namespace
                    authType             = if (Has-Prop $pl 'auth') { $pl.auth.type } else { $null }
                    authRefIsPlaceholder = if ((Has-Prop $pl 'auth') -and (Has-Prop $pl.auth 'reference_id')) { ([string]$pl.auth.reference_id -match '<YOUR_') } else { $true }
                    runtimeType          = if ($rt) { $rt.type } else { $null }
                    functionCount        = @($fnNames).Count
                    functions            = (As-Array $fnNames)
                }
            }

            $hubZipInfo = [ordered]@{ exists = $false; entryCount = 0; hubCoreVersion = $null; declarativeAgentVersion = $null; agentSkills = @() }
            if (Test-Path $zipPath) {
                $zip = [System.IO.Compression.ZipFile]::OpenRead($zipPath)
                try {
                    $entries = @($zip.Entries)
                    $hubZipInfo['exists'] = $true
                    $hubZipInfo['path'] = $zipPath
                    $hubZipInfo['entryCount'] = $entries.Count
                    $zMf = $entries | Where-Object { $_.FullName -eq 'manifest.json' } | Select-Object -First 1
                    if ($zMf) {
                        $r = New-Object System.IO.StreamReader($zMf.Open(), $Script:Utf8NoBom)
                        try { $zMfObj = $r.ReadToEnd() | ConvertFrom-Json; $hubZipInfo['hubCoreVersion'] = $zMfObj.version; $hubZipInfo['hubCoreAppId'] = $zMfObj.id } finally { $r.Dispose() }
                    }
                    $zDa = $entries | Where-Object { $_.FullName -eq 'declarativeAgent_0.json' } | Select-Object -First 1
                    if ($zDa) {
                        $r = New-Object System.IO.StreamReader($zDa.Open(), $Script:Utf8NoBom)
                        try {
                            $zDaObj = $r.ReadToEnd() | ConvertFrom-Json
                            $hubZipInfo['declarativeAgentVersion'] = $zDaObj.version
                            if (Has-Prop $zDaObj 'agent_skills') {
                                $hubZipInfo['agentSkills'] = @($zDaObj.agent_skills | ForEach-Object { $_.folder })
                            }
                        } finally { $r.Dispose() }
                    }
                } finally {
                    $zip.Dispose()
                }
            }

            return [ordered]@{
                mcpServerName    = 'mcp_TeamsServer'
                manifest         = $manifestInfo
                declarativeAgent = $daInfo
                aiPlugin         = $pluginInfo
                hubCoreZip       = $hubZipInfo
            }
        }

        default {
            throw "Unknown Teams Agent 365 tool: '$Name'"
        }
    }
}

function Send-JsonRpcResponse {
    param($Id, $Result = $null, $ErrorObj = $null)
    $resp = [ordered]@{ jsonrpc = '2.0'; id = $Id }
    if ($null -ne $ErrorObj) { $resp['error'] = $ErrorObj } else { $resp['result'] = $Result }
    [Console]::Out.WriteLine(($resp | ConvertTo-Json -Compress -Depth 20))
    [Console]::Out.Flush()
}

while ($null -ne ($line = [Console]::In.ReadLine())) {
    $line = $line.TrimStart([char]0xFEFF)
    if ([string]::IsNullOrWhiteSpace($line)) { continue }
    try { $req = $line | ConvertFrom-Json } catch {
        Send-JsonRpcResponse -Id $null -ErrorObj @{ code = -32700; message = "Parse error: $($_.Exception.Message)" }
        continue
    }
    $hasId = $null -ne $req.PSObject.Properties['id']
    if (-not $hasId) { continue }
    $id = $req.id
    $method = [string]$req.method
    try {
        switch ($method) {
            'initialize' {
                Send-JsonRpcResponse -Id $id -Result ([ordered]@{
                    protocolVersion = '2024-11-05'
                    capabilities    = [ordered]@{ tools = [ordered]@{ listChanged = $false } }
                    serverInfo      = [ordered]@{ name = 'teams-agent365-mcp'; version = '1.0.0' }
                })
            }
            'ping' { Send-JsonRpcResponse -Id $id -Result @{} }
            'tools/list' {
                Send-JsonRpcResponse -Id $id -Result ([ordered]@{ tools = @(Get-ToolsSchema) })
            }
            'tools/call' {
                $toolName = [string]$req.params.name
                $toolArgs = if ($req.params.PSObject.Properties['arguments']) { $req.params.arguments } else { [PSCustomObject]@{} }
                try {
                    $data = Invoke-TeamsTool -Name $toolName -ToolArgs $toolArgs
                    $text = if ($data -is [string]) { $data } else { ($data | ConvertTo-Json -Depth 15) }
                    Send-JsonRpcResponse -Id $id -Result ([ordered]@{
                        content = @([ordered]@{ type = 'text'; text = $text })
                        isError = $false
                    })
                } catch {
                    Send-JsonRpcResponse -Id $id -Result ([ordered]@{
                        content = @([ordered]@{ type = 'text'; text = "Teams Agent 365 error ($toolName): $($_.Exception.Message)" })
                        isError = $true
                    })
                }
            }
            default {
                Send-JsonRpcResponse -Id $id -ErrorObj @{ code = -32601; message = "Method not found: $method" }
            }
        }
    } catch {
        Send-JsonRpcResponse -Id $id -ErrorObj @{ code = -32603; message = $_.Exception.Message }
    }
}
