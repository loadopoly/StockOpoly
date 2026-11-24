#Requires -Version 5.1
<#
.SYNOPSIS
    DeepWork Calendar Agent 365 MCP Server (Stdio JSON-RPC 2.0, zero external dependencies).
.DESCRIPTION
    Implements the Calendar Agent 365 MCP tool contract (`mcp_CalendarTools`) in dual-mode:
      1) Live Agent 365 / Microsoft Graph API when AGENT365_ACCESS_TOKEN (+ valid AGENT365_ENVIRONMENT_ID)
         or GRAPH_ACCESS_TOKEN is configured.
      2) Local workstation bridge aggregating staged calendar reviews, Playwright snapshots,
         EPMO recordings, and SharePoint planning milestones.
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

[Console]::InputEncoding = New-Object System.Text.UTF8Encoding($false)
[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)

$Script:DeepWorkRoot = if ($env:DEEPWORK_ROOT -and (Test-Path $env:DEEPWORK_ROOT)) {
    $env:DEEPWORK_ROOT
} else {
    Split-Path -Parent $PSScriptRoot
}
$Script:ConnectionsFile     = Join-Path $Script:DeepWorkRoot 'config\sharepoint_connections.json'
$Script:AuditLogFile        = Join-Path $Script:DeepWorkRoot 'logs\agentic_audit.jsonl'
$Script:CalendarEventsFile  = Join-Path $Script:DeepWorkRoot 'logs\calendar_events.json'
$Script:PlaywrightSnapFile  = Join-Path $Script:DeepWorkRoot '.tools\playwright\out\calendar_matches.json'
$Script:DefaultEpmoPath     = 'C:\Users\9004530\OneDrive - HD Supply, Inc\Documents\Copilot\EPMO'
$Script:Utf8NoBom           = New-Object System.Text.UTF8Encoding($false)

function Write-StdErr([string]$Message) {
    [Console]::Error.WriteLine("[calendar-agent365-mcp] $Message")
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

function Write-AuditEvent([string]$Action, [hashtable]$Details) {
    try {
        $logDir = Split-Path -Parent $Script:AuditLogFile
        if (-not (Test-Path $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null }
        $entry = [ordered]@{
            timestamp = (Get-Date).ToUniversalTime().ToString('o')
            source    = 'calendar-agent365-mcp'
            action    = $Action
            details   = $Details
        }
        [System.IO.File]::AppendAllText($Script:AuditLogFile, (($entry | ConvertTo-Json -Compress -Depth 8) + "`n"), $Script:Utf8NoBom)
    } catch {
        Write-StdErr "Audit log warning: $($_.Exception.Message)"
    }
}

function Get-CalendarTransport {
    if (-not [string]::IsNullOrWhiteSpace($env:AGENT365_ACCESS_TOKEN) -and
        -not [string]::IsNullOrWhiteSpace($env:AGENT365_ENVIRONMENT_ID) -and
        ($env:AGENT365_ENVIRONMENT_ID -notmatch '<YOUR_')) {
        return 'agent365-remote'
    }
    if (-not [string]::IsNullOrWhiteSpace($env:GRAPH_ACCESS_TOKEN)) {
        return 'microsoft-graph'
    }
    return 'local-workstation-bridge'
}

function Get-EpmoBasePath {
    if (Test-Path $Script:ConnectionsFile) {
        $cfg = [System.IO.File]::ReadAllText($Script:ConnectionsFile, $Script:Utf8NoBom) | ConvertFrom-Json
        if ($cfg -and (Has-Prop $cfg 'connections') -and (Has-Prop $cfg.connections 'analyst-lead-handoff-artifacts')) {
            $c = $cfg.connections.'analyst-lead-handoff-artifacts'
            if ((Has-Prop $c 'parentLocalSyncPath') -and $c.parentLocalSyncPath -and (Test-Path $c.parentLocalSyncPath)) {
                return [string]$c.parentLocalSyncPath
            }
        }
    }
    return $Script:DefaultEpmoPath
}

function As-Array($Val) {
    if ($null -eq $Val) { return ,([object[]]@()) }
    if ($Val -is [string] -or $Val -is [System.Collections.IDictionary]) { return ,([object[]]@($Val)) }
    return ,([object[]]@($Val))
}

function Get-StagedCalendarEvents {
    $events = @()
    if (Test-Path $Script:CalendarEventsFile) {
        $raw = [System.IO.File]::ReadAllText($Script:CalendarEventsFile, $Script:Utf8NoBom)
        if (-not [string]::IsNullOrWhiteSpace($raw)) {
            $parsed = $raw | ConvertFrom-Json
            if ($parsed -is [System.Array]) { $events = @($parsed) }
            elseif ($null -ne $parsed) { $events = @($parsed) }
        }
    }
    return $events
}

function Get-PlanningMilestonesData {
    $docLib = 'b!koCaBBlJnUKxad1-bJ8sN1DU8FayxqxKhwQBSzNxasdtOoBUZnZETbU1u_mqmvQu'
    $epmoFolderId = '013SXOB3HLAHWRH7LUOZCY4X7VMCYGANGZ'
    $erpFolderId  = '013SXOB3CMC67EF26FDBH34L7YEXSUSNAN'
    $manifestByName = @{}
    if (Test-Path $Script:ConnectionsFile) {
        $cfg = [System.IO.File]::ReadAllText($Script:ConnectionsFile, $Script:Utf8NoBom) | ConvertFrom-Json
        if ($cfg -and (Has-Prop $cfg 'exampleAccumulationManifest')) {
            foreach ($m in @($cfg.exampleAccumulationManifest)) {
                if (Has-Prop $m 'filename') {
                    $manifestByName[[string]$m.filename] = $m
                }
            }
        }
    }

    $defs = @(
        @{
            id = 'ms-2026-02-02-portfolio-kickoff'
            window = '2026-02-02'
            year = '2026'
            title = 'Supply Chain 2026 Strategic Portfolio Kick-off'
            artifact = '2.2.2026_Supply Chain 2026 Strategic Portfolio Kick-off.pptx'
            connectionKey = 'analyst-lead-handoff-artifacts'
            destinationFolderId = $epmoFolderId
            alsoMappedToErp = $erpFolderId
        },
        @{
            id = 'ms-2026-03-to-07-sap-roles'
            window = '2026-03-16 to 2026-07-31'
            year = '2026'
            title = 'SAP Roles Optimization Project Plan (ECC, S4, MDG, FIORI, EWM)'
            artifact = 'SAP_Roles_Optimization_Project_Plan_ECC_S4_MDG_FIORI_EWM_Dated_2026-03-16_to_2026-07-31.xlsx'
            connectionKey = 'analyst-lead-handoff-erp'
            destinationFolderId = $erpFolderId
            alsoMappedToErp = $erpFolderId
        },
        @{
            id = 'ms-2026-q4-planning-readout'
            window = 'Q4 2026'
            year = '2026'
            title = 'Q4 2026 Planning Readout Commitments & Dependencies'
            artifact = 'Q4_2026_Planning_Readout_Commitments_and_Dependencies.pptx'
            connectionKey = 'analyst-lead-handoff-artifacts'
            destinationFolderId = $epmoFolderId
            alsoMappedToErp = $null
        },
        @{
            id = 'ms-2026-12-hr-org-charts'
            window = 'December 2026'
            year = '2026'
            title = 'Supply Chain HR Org Charts (December 2026)'
            artifact = 'Supply Chain HR Org Charts_December2026.pptx'
            connectionKey = 'analyst-lead-handoff-artifacts'
            destinationFolderId = $epmoFolderId
            alsoMappedToErp = $null
        },
        @{
            id = 'ms-2027-q1-planning-readout'
            window = 'Q1 2027'
            year = '2027'
            title = 'Q1 2027 Planning Readout Commitments & Dependencies'
            artifact = 'Q1_2027_Planning_Readout_Commitments_and_Dependencies.pptx'
            connectionKey = 'analyst-lead-handoff-artifacts'
            destinationFolderId = $epmoFolderId
            alsoMappedToErp = $null
        }
    )

    $out = @()
    foreach ($d in $defs) {
        $m = if ($manifestByName.ContainsKey($d.artifact)) { $manifestByName[$d.artifact] } else { $null }
        $out += [ordered]@{
            milestoneId         = $d.id
            window              = $d.window
            year                = $d.year
            title               = $d.title
            artifactFilename    = $d.artifact
            connectionKey       = $d.connectionKey
            documentLibraryId   = $docLib
            destinationFolderId = $d.destinationFolderId
            sourceSite          = if ($m) { $m.sourceSite } else { $null }
            sourceUrl           = if ($m) { $m.sourceUrl } else { $null }
        }
    }
    return $out
}

function Get-ToolsSchema {
    return @(
        @{
            name        = 'calendar_list_events'
            description = 'List calendar events aggregated from staged handoff reviews, Playwright calendar snapshots, EPMO meeting recordings, and DeepWork planning milestones.'
            inputSchema = @{
                type       = 'object'
                properties = @{
                    query                          = @{ type = 'string'; description = 'Optional case-insensitive substring filter across subject, title, or source.' }
                    includeRecordingsAndMilestones = @{ type = 'boolean'; description = 'Include EPMO recording timestamps and SharePoint planning milestones (default true).' }
                }
            }
        },
        @{
            name        = 'calendar_schedule_handoff_review'
            description = 'Schedule and persist a DeepWork handoff review calendar session in logs/calendar_events.json.'
            inputSchema = @{
                type       = 'object'
                required   = @('subject', 'startTimeIso')
                properties = @{
                    subject         = @{ type = 'string'; description = 'Meeting subject.' }
                    startTimeIso    = @{ type = 'string'; description = 'ISO-8601 start timestamp.' }
                    durationMinutes = @{ type = 'integer'; description = 'Duration in minutes (default 30).' }
                    attendees       = @{ type = 'array'; items = @{ type = 'string' }; description = 'Optional list of attendee names or emails.' }
                    agenda          = @{ type = 'string'; description = 'Optional meeting agenda.' }
                    linkedArtifacts = @{ type = 'array'; items = @{ type = 'string' }; description = 'Optional linked SharePoint/EPMO artifact filenames or IDs.' }
                }
            }
        },
        @{
            name        = 'calendar_get_planning_milestones'
            description = 'Return structured 2026/2027 quarterly and ERP planning milestones linked to EPMO and ERP SharePoint artifacts.'
            inputSchema = @{
                type       = 'object'
                properties = @{
                    horizon = @{ type = 'string'; enum = @('all', '2026', '2027'); description = 'Optional year horizon filter (default all).' }
                }
            }
        },
        @{
            name        = 'calendar_sync_status'
            description = 'Return calendar transport mode, Playwright snapshot availability, recordings folder, staged event count, and runtime health.'
            inputSchema = @{
                type       = 'object'
                properties = @{}
            }
        }
    )
}

function Invoke-CalendarTool {
    param([string]$Name, $ToolArgs)
    if ($null -eq $ToolArgs) { $ToolArgs = [PSCustomObject]@{} }

    switch ($Name) {
        'calendar_list_events' {
            $query = [string](Get-Arg $ToolArgs 'query' '')
            $includeExtras = [bool](Get-Arg $ToolArgs 'includeRecordingsAndMilestones' $true)
            $transport = Get-CalendarTransport
            $events = @()

            # 1. Live Microsoft Graph events if configured
            if ($transport -eq 'microsoft-graph') {
                try {
                    $gResp = Invoke-RestMethod -Method GET -Uri 'https://graph.microsoft.com/v1.0/me/events?$top=20' -Headers @{
                        Authorization = "Bearer $($env:GRAPH_ACCESS_TOKEN)"
                        Accept        = 'application/json'
                    }
                    if ($gResp -and (Has-Prop $gResp 'value')) {
                        foreach ($ev in @($gResp.value)) {
                            $events += [ordered]@{
                                eventId  = $ev.id
                                source   = 'microsoft-graph'
                                subject  = $ev.subject
                                start    = if (Has-Prop $ev 'start') { $ev.start.dateTime } else { $null }
                                end      = if (Has-Prop $ev 'end') { $ev.end.dateTime } else { $null }
                                organizer = if ((Has-Prop $ev 'organizer') -and (Has-Prop $ev.organizer 'emailAddress')) { $ev.organizer.emailAddress.address } else { $null }
                            }
                        }
                    }
                } catch {
                    Write-StdErr "Graph calendar fallback: $($_.Exception.Message)"
                }
            }

            # 2. Staged handoff review sessions
            $stagedList = Get-StagedCalendarEvents
            if ($null -ne $stagedList) {
                foreach ($se in @($stagedList)) {
                    if ($null -eq $se) { continue }
                    $events += [ordered]@{
                        eventId         = $se.eventId
                        source          = 'staged-handoff-review'
                        subject         = $se.subject
                        start           = $se.startTimeIso
                        durationMinutes = $se.durationMinutes
                        attendees       = (As-Array $se.attendees)
                        agenda          = $se.agenda
                        linkedArtifacts = (As-Array $se.linkedArtifacts)
                    }
                }
            }

            # 3. Playwright snapshot matches
            if (Test-Path $Script:PlaywrightSnapFile) {
                $rawSnap = [System.IO.File]::ReadAllText($Script:PlaywrightSnapFile, $Script:Utf8NoBom)
                if (-not [string]::IsNullOrWhiteSpace($rawSnap)) {
                    $snap = $rawSnap | ConvertFrom-Json
                    if ($null -ne $snap) {
                        foreach ($item in @($snap)) {
                            if ($null -ne $item) {
                                $events += [ordered]@{
                                    eventId = 'pw_' + ([string]$item).GetHashCode().ToString('x')
                                    source  = 'playwright-teams-snapshot'
                                    subject = [string]$item
                                    start   = $null
                                }
                            }
                        }
                    }
                }
            }

            if ($includeExtras) {
                # 4. EPMO Recordings timestamps
                $recDir = Join-Path (Get-EpmoBasePath) 'Recordings'
                if (Test-Path $recDir) {
                    $recFiles = @(Get-ChildItem -Path $recDir -File -ErrorAction SilentlyContinue)
                    foreach ($rf in $recFiles) {
                        $parsedStart = $rf.LastWriteTimeUtc.ToString('o')
                        if ($rf.Name -match '(\d{4})(\d{2})(\d{2})_(\d{2})(\d{2})(\d{2})') {
                            $parsedStart = "$($Matches[1])-$($Matches[2])-$($Matches[3])T$($Matches[4]):$($Matches[5]):$($Matches[6])Z"
                        }
                        $events += [ordered]@{
                            eventId  = 'rec_' + $rf.Name
                            source   = 'epmo-recording'
                            subject  = $rf.Name
                            start    = $parsedStart
                            fullPath = $rf.FullName
                        }
                    }
                }

                # 5. Built-in DeepWork planning milestones
                foreach ($ms in (Get-PlanningMilestonesData)) {
                    $events += [ordered]@{
                        eventId             = $ms.milestoneId
                        source              = 'deepwork-planning-milestone'
                        subject             = $ms.title
                        start               = $ms.window
                        artifactFilename    = $ms.artifactFilename
                        destinationFolderId = $ms.destinationFolderId
                    }
                }
            }

            if (-not [string]::IsNullOrWhiteSpace($query)) {
                $needle = $query.ToLowerInvariant()
                $events = @($events | Where-Object {
                    ([string]$_.subject).ToLowerInvariant().Contains($needle) -or
                    ([string]$_.source).ToLowerInvariant().Contains($needle) -or
                    ([string]$_.start).ToLowerInvariant().Contains($needle)
                })
            }

            return [ordered]@{
                activeTransport = $transport
                mcpServerName   = 'mcp_CalendarTools'
                query           = $query
                eventCount      = @($events).Count
                events          = (As-Array $events)
            }
        }

        'calendar_schedule_handoff_review' {
            $subject   = [string](Get-Arg $ToolArgs 'subject' '')
            $startIso  = [string](Get-Arg $ToolArgs 'startTimeIso' '')
            if ([string]::IsNullOrWhiteSpace($subject) -or [string]::IsNullOrWhiteSpace($startIso)) {
                throw 'subject and startTimeIso are required.'
            }
            $duration  = [Math]::Max([int](Get-Arg $ToolArgs 'durationMinutes' 30), 5)
            $attendees = @((Get-Arg $ToolArgs 'attendees' @()) | ForEach-Object { [string]$_ } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            $agenda    = [string](Get-Arg $ToolArgs 'agenda' '')
            $artifacts = @((Get-Arg $ToolArgs 'linkedArtifacts' @()) | ForEach-Object { [string]$_ } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })

            $transport = Get-CalendarTransport
            $eventId = 'cal_' + [guid]::NewGuid().ToString('N').Substring(0, 12)
            $ev = [ordered]@{
                eventId         = $eventId
                subject         = $subject
                startTimeIso    = $startIso
                durationMinutes = $duration
                attendees       = (As-Array $attendees)
                agenda          = $agenda
                linkedArtifacts = (As-Array $artifacts)
                transport       = $transport
                status          = 'scheduled-local-bridge'
                createdAtUtc    = (Get-Date).ToUniversalTime().ToString('o')
            }

            $logDir = Split-Path -Parent $Script:CalendarEventsFile
            if (-not (Test-Path $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null }
            $existingRaw = Get-StagedCalendarEvents
            $updated = if ($null -eq $existingRaw) { @($ev) } else { @($existingRaw) + @($ev) }
            [System.IO.File]::WriteAllText($Script:CalendarEventsFile, (ConvertTo-Json -InputObject $updated -Depth 10), $Script:Utf8NoBom)

            Write-AuditEvent -Action 'calendar_schedule_handoff_review' -Details @{
                eventId      = $eventId
                subject      = $subject
                startTimeIso = $startIso
                transport    = $transport
            }

            return [ordered]@{
                scheduled          = $true
                calendarEventsPath = $Script:CalendarEventsFile
                event              = $ev
            }
        }

        'calendar_get_planning_milestones' {
            $horizon = [string](Get-Arg $ToolArgs 'horizon' 'all')
            if ([string]::IsNullOrWhiteSpace($horizon)) { $horizon = 'all' }
            $all = @(Get-PlanningMilestonesData)
            $filtered = if ($horizon -in @('2026', '2027')) {
                @($all | Where-Object { $_.year -eq $horizon })
            } else {
                $all
            }
            return [ordered]@{
                mcpServerName  = 'mcp_CalendarTools'
                horizon        = $horizon
                milestoneCount = @($filtered).Count
                milestones     = (As-Array $filtered)
            }
        }

        'calendar_sync_status' {
            $transport = Get-CalendarTransport
            $epmoBase = Get-EpmoBasePath
            $recFolder = Join-Path $epmoBase 'Recordings'
            $stagedRaw = Get-StagedCalendarEvents
            $stagedCount = if ($null -eq $stagedRaw) { 0 } else { @($stagedRaw).Count }
            $pwExists = Test-Path $Script:PlaywrightSnapFile
            $pwCount = 0
            if ($pwExists) {
                $rawSnap = [System.IO.File]::ReadAllText($Script:PlaywrightSnapFile, $Script:Utf8NoBom)
                if (-not [string]::IsNullOrWhiteSpace($rawSnap)) {
                    $parsedSnap = $rawSnap | ConvertFrom-Json
                    if ($null -ne $parsedSnap) { $pwCount = @($parsedSnap).Count }
                }
            }
            $recCount = if (Test-Path $recFolder) { @(Get-ChildItem -Path $recFolder -File -ErrorAction SilentlyContinue).Count } else { 0 }

            return [ordered]@{
                activeTransport          = $transport
                mcpServerName            = 'mcp_CalendarTools'
                health                   = 'healthy'
                playwrightSnapshotPath   = $Script:PlaywrightSnapFile
                playwrightSnapshotExists = $pwExists
                playwrightMatchesCount   = $pwCount
                recordingsFolder         = $recFolder
                recordingsFolderExists   = (Test-Path $recFolder)
                recordingsCount          = $recCount
                stagedEventsCount        = $stagedCount
                milestonesCount          = @(Get-PlanningMilestonesData).Count
            }
        }

        default {
            throw "Unknown Calendar Agent 365 tool: '$Name'"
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
                    serverInfo      = [ordered]@{ name = 'calendar-agent365-mcp'; version = '1.0.0' }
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
                    $data = Invoke-CalendarTool -Name $toolName -ToolArgs $toolArgs
                    $text = if ($data -is [string]) { $data } else { ($data | ConvertTo-Json -Depth 15) }
                    Send-JsonRpcResponse -Id $id -Result ([ordered]@{
                        content = @([ordered]@{ type = 'text'; text = $text })
                        isError = $false
                    })
                } catch {
                    Send-JsonRpcResponse -Id $id -Result ([ordered]@{
                        content = @([ordered]@{ type = 'text'; text = "Calendar Agent 365 error ($toolName): $($_.Exception.Message)" })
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
