#Requires -Version 5.1
<#
.SYNOPSIS
    End-to-end verification harness for DeepWork SharePoint MCP Server, Autonomous Tool Forge, and Governance Hooks.
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
[Console]::InputEncoding  = New-Object System.Text.UTF8Encoding($false)
[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)

$DeepWorkRoot      = Split-Path -Parent $PSScriptRoot
$McpScript         = Join-Path $DeepWorkRoot 'mcp\sharepoint_moe_mcp.ps1'
$DcMcpScript       = Join-Path $DeepWorkRoot 'mcp\desktop_commander_mcp.ps1'
$TeamsMcpScript    = Join-Path $DeepWorkRoot 'mcp\teams_agent365_mcp.ps1'
$CalendarMcpScript = Join-Path $DeepWorkRoot 'mcp\calendar_agent365_mcp.ps1'
$DeepMapMcpScript  = Join-Path $DeepWorkRoot 'mcp\m365_copilot_deepmap_mcp.ps1'
$HookScript        = Join-Path $DeepWorkRoot '.agents\plugins\deepwork-sharepoint\hooks\audit_and_guard.ps1'

function Invoke-McpSession {
    param([object[]]$Requests, [string]$ServerScript = $McpScript)
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = 'powershell.exe'
    $psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$ServerScript`""
    $psi.UseShellExecute = $false
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    $psi.EnvironmentVariables['DEEPWORK_ROOT'] = $DeepWorkRoot

    $proc = [System.Diagnostics.Process]::Start($psi)
    try {
        foreach ($r in $Requests) {
            $json = ($r | ConvertTo-Json -Compress -Depth 20)
            $proc.StandardInput.WriteLine($json)
        }
        $proc.StandardInput.Close()
        $stdout = $proc.StandardOutput.ReadToEnd()
        $stderr = $proc.StandardError.ReadToEnd()
        $proc.WaitForExit(30000) | Out-Null
        if ($stderr) { Write-Host "[stderr] $stderr" -ForegroundColor Yellow }
        $lines = @($stdout -split "`r?`n" | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
        return @($lines | ForEach-Object { $_ | ConvertFrom-Json })
    } finally {
        if (-not $proc.HasExited) { $proc.Kill() }
        $proc.Dispose()
    }
}

function Invoke-HookTest {
    param([hashtable]$Payload)
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = 'powershell.exe'
    $psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$HookScript`""
    $psi.UseShellExecute = $false
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    $proc = [System.Diagnostics.Process]::Start($psi)
    try {
        $proc.StandardInput.Write(($Payload | ConvertTo-Json -Compress -Depth 10))
        $proc.StandardInput.Close()
        $out = $proc.StandardOutput.ReadToEnd().Trim()
        $proc.WaitForExit(15000) | Out-Null
        return ($out | ConvertFrom-Json)
    } finally {
        if (-not $proc.HasExited) { $proc.Kill() }
        $proc.Dispose()
    }
}

Write-Host '=== 1. Testing MCP Handshake, SharePoint Tools & Dynamic Autonomous Tool Forging ===' -ForegroundColor Cyan

$testToolName = 'smoke_test_domain_counter'
$requests = @(
    @{ jsonrpc = '2.0'; id = 1; method = 'initialize'; params = @{ protocolVersion = '2024-11-05'; capabilities = @{}; clientInfo = @{ name = 'verify-deepwork'; version = '1.0' } } },
    @{ jsonrpc = '2.0'; id = 2; method = 'tools/list'; params = @{} },
    @{ jsonrpc = '2.0'; id = 3; method = 'tools/call'; params = @{ name = 'sp_list_connections'; arguments = @{} } },
    @{ jsonrpc = '2.0'; id = 4; method = 'tools/call'; params = @{ name = 'sp_list_items'; arguments = @{ connectionKey = 'analyst-lead-handoff-artifacts' } } },
    @{ jsonrpc = '2.0'; id = 5; method = 'tools/call'; params = @{ name = 'handoff_inventory_summary'; arguments = @{ includeParent = $false } } },
    @{ jsonrpc = '2.0'; id = 6; method = 'tools/call'; params = @{ name = 'sp_upload_from_url'; arguments = @{
        sourceUrl = 'https://hdsupplyinc.sharepoint.com/sites/hds-cto-pcoeh/Shared%20Documents/Supply%20Chain%20SLA%20Executive%20Summary.pdf'
        destinationDocumentLibraryId = 'b!koCaBBlJnUKxad1-bJ8sN1DU8FayxqxKhwQBSzNxasdtOoBUZnZETbU1u_mqmvQu'
        destinationFolderId = '013SXOB3HLAHWRH7LUOZCY4X7VMCYGANGZ'
        filename = 'Supply Chain SLA Executive Summary.pdf'
    } } },
    @{ jsonrpc = '2.0'; id = 7; method = 'tools/call'; params = @{ name = 'moe_forge_tool'; arguments = @{
        name = $testToolName
        description = 'Smoke test forged tool that counts configured SharePoint sourceDomains.'
        inputSchema = @{ type = 'object'; properties = @{} }
        sourceDataHint = 'config/sharepoint_connections.json'
        generateSkill = $false
        scriptBody = @'
$cfg = Get-Content -Raw -Path (Join-Path $DeepWorkRoot 'config\sharepoint_connections.json') -Encoding UTF8 | ConvertFrom-Json
return [ordered]@{ sourceDomainCount = $cfg.sourceDomains.Count; manifestCount = $cfg.exampleAccumulationManifest.Count }
'@
    } } },
    @{ jsonrpc = '2.0'; id = 8; method = 'tools/call'; params = @{ name = $testToolName; arguments = @{} } }
)

$responses = Invoke-McpSession -Requests $requests

if ($responses.Count -ne 8) { throw "Expected 8 JSON-RPC responses, got $($responses.Count)" }

# Check 1: initialize
$init = $responses[0].result
if ($init.serverInfo.name -ne 'deepwork-sharepoint-moe') { throw 'Unexpected serverInfo.name' }
Write-Host "[PASS] MCP initialize -> $($init.serverInfo.name) v$($init.serverInfo.version)" -ForegroundColor Green

# Check 2: tools/list
$toolNames = @($responses[1].result.tools | ForEach-Object { $_.name })
Write-Host "[PASS] MCP tools/list -> $($toolNames.Count) tools: $($toolNames -join ', ')" -ForegroundColor Green

# Check 3: sp_list_connections
$connData = $responses[2].result.content[0].text | ConvertFrom-Json
if ($connData.connections.'analyst-lead-handoff-artifacts'.destinationFolderId -ne '013SXOB3HLAHWRH7LUOZCY4X7VMCYGANGZ') {
    throw 'destinationFolderId mismatch'
}
if ($connData.connections.'analyst-lead-handoff-erp'.parentFolderId -ne '013SXOB3HLAHWRH7LUOZCY4X7VMCYGANGZ' -or
    $connData.connections.'analyst-lead-handoff-erp'.destinationFolderId -ne '013SXOB3CMC67EF26FDBH34L7YEXSUSNAN') {
    throw 'analyst-lead-handoff-erp folder ID mismatch'
}
Write-Host "[PASS] sp_list_connections -> transport=$($connData.activeTransport), connections=analyst-lead-handoff-artifacts + analyst-lead-handoff-erp" -ForegroundColor Green

# Check 4: sp_list_items
$itemsData = $responses[3].result.content[0].text | ConvertFrom-Json
Write-Host "[PASS] sp_list_items -> found $($itemsData.itemCount) synced artifact(s) in '$($itemsData.folderName)'" -ForegroundColor Green

# Check 5: Pre-forged tool handoff_inventory_summary
$invData = $responses[4].result.content[0].text | ConvertFrom-Json
Write-Host "[PASS] handoff_inventory_summary -> totalItems=$($invData.totalItems)" -ForegroundColor Green

# Check 6: sp_upload_from_url + verbatim operationToken check
$upData = $responses[5].result.content[0].text | ConvertFrom-Json
$statusResp = Invoke-McpSession -Requests @(
    @{ jsonrpc = '2.0'; id = 9; method = 'tools/call'; params = @{ name = 'sp_check_operation_status'; arguments = @{ operationToken = $upData.operationToken } } },
    @{ jsonrpc = '2.0'; id = 10; method = 'tools/call'; params = @{ name = 'sp_copy_drive_item'; arguments = @{
        sourcedoclibid = 'b!I5HS3IH6SU2wBbyTMLAv26wTgmJ6f4ZOks5IbETOS6yBIEYujSoPQIxRmBME1mq9'
        sourcefileid   = '01XRE5WR3RQXAJFNLKEVBZJ5XFDA7JV7GX'
        destdoclibid   = 'b!koCaBBlJnUKxad1-bJ8sN1DU8FayxqxKhwQBSzNxasdtOoBUZnZETbU1u_mqmvQu'
        destfolderid   = '013SXOB3CMC67EF26FDBH34L7YEXSUSNAN'
    } } }
)
$stData = $statusResp[0].result.content[0].text | ConvertFrom-Json
$cpData = $statusResp[1].result.content[0].text | ConvertFrom-Json
if ($stData.operationToken -ne $upData.operationToken) { throw 'operationToken mismatch' }
if ($cpData.copyMode -ne 'cross-drive' -or -not $cpData.operationToken) { throw 'sp_copy_drive_item check failed' }
$cpStatusResp = Invoke-McpSession -Requests @(
    @{ jsonrpc = '2.0'; id = 11; method = 'tools/call'; params = @{ name = 'sp_check_operation_status'; arguments = @{ operationToken = $cpData.operationToken } } }
)
$cpStData = $cpStatusResp[0].result.content[0].text | ConvertFrom-Json
if ($cpStData.operationToken -ne $cpData.operationToken) { throw 'sp_copy_drive_item operationToken mismatch' }
Write-Host "[PASS] sp_upload_from_url + sp_copy_drive_item + sp_check_operation_status -> cross-drive token=$($cpStData.operationToken)" -ForegroundColor Green

# Check 7 & 8: Autonomous tool forging + immediate hot-execution
$forgeData = $responses[6].result.content[0].text | ConvertFrom-Json
$execData  = $responses[7].result.content[0].text | ConvertFrom-Json
if (-not $forgeData.forged -or $execData.sourceDomainCount -lt 6 -or $execData.manifestCount -lt 24) {
    throw "Forged tool execution check failed: $($responses[7].result.content[0].text)"
}
Write-Host "[PASS] Autonomous moe_forge_tool + hot execution -> sourceDomains=$($execData.sourceDomainCount), exampleManifest=$($execData.manifestCount)" -ForegroundColor Green

# Clean up temporary smoke-test forged tool and restore registry
Remove-Item (Join-Path $DeepWorkRoot "tools\forged\$testToolName.json") -Force -ErrorAction SilentlyContinue
Remove-Item (Join-Path $DeepWorkRoot "tools\forged\$testToolName.ps1") -Force -ErrorAction SilentlyContinue
$regPath = Join-Path $DeepWorkRoot 'tools\registry.json'
$reg = Get-Content -Raw -Path $regPath -Encoding UTF8 | ConvertFrom-Json
$reg.forgedTools = @($reg.forgedTools | Where-Object { $_.name -ne $testToolName })
[System.IO.File]::WriteAllText($regPath, ($reg | ConvertTo-Json -Depth 10), (New-Object System.Text.UTF8Encoding($false)))

Write-Host '=== 2. Testing Antigravity Governance Hooks (PreToolUse / PostToolUse) ===' -ForegroundColor Cyan

$hAllow = Invoke-HookTest -Payload @{
    hookEventName = 'PreToolUse'
    conversationId = 'verify-deepwork'
    toolCall = @{
        id = 't1'
        name = 'sp_write_artifact'
        args = @{ documentLibraryId = 'b!koCaBBlJnUKxad1-bJ8sN1DU8FayxqxKhwQBSzNxasdtOoBUZnZETbU1u_mqmvQu'; fileName = 'test.md' }
    }
}
if ($hAllow.decision -ne 'allow') { throw "Expected allow, got $($hAllow.decision)" }
Write-Host "[PASS] Hook PreToolUse (known documentLibraryId) -> decision=$($hAllow.decision)" -ForegroundColor Green

$hAsk = Invoke-HookTest -Payload @{
    hookEventName = 'PreToolUse'
    conversationId = 'verify-deepwork'
    toolCall = @{
        id = 't2'
        name = 'sp_write_artifact'
        args = @{ documentLibraryId = 'b!UNREGISTERED_LIBRARY_ID'; fileName = 'test.md' }
    }
}
if ($hAsk.decision -ne 'ask') { throw "Expected ask, got $($hAsk.decision)" }
Write-Host "[PASS] Hook PreToolUse (unregistered documentLibraryId) -> decision=$($hAsk.decision)" -ForegroundColor Green

$hDeny = Invoke-HookTest -Payload @{
    hookEventName = 'PreToolUse'
    conversationId = 'verify-deepwork'
    toolCall = @{
        id = 't3'
        name = 'moe_forge_tool'
        args = @{ name = 'bad_tool'; scriptBody = 'Remove-Item C:\temp -Recurse -Force' }
    }
}
if ($hDeny.decision -ne 'deny') { throw "Expected deny, got $($hDeny.decision)" }
Write-Host "[PASS] Hook PreToolUse (restricted destructive forged script) -> decision=$($hDeny.decision)" -ForegroundColor Green

$hDcAsk = Invoke-HookTest -Payload @{
    hookEventName = 'PreToolUse'
    conversationId = 'verify-deepwork'
    toolCall = @{
        id = 't4'
        name = 'set_config_value'
        args = @{ key = 'allowedDirectories'; value = @() }
    }
}
if ($hDcAsk.decision -ne 'ask') { throw "Expected ask on Desktop Commander allowedDirectories change, got $($hDcAsk.decision)" }
Write-Host "[PASS] Hook PreToolUse (Desktop Commander allowedDirectories change) -> decision=$($hDcAsk.decision)" -ForegroundColor Green

Write-Host '=== 3. Testing Desktop Commander MCP Server ===' -ForegroundColor Cyan

$handoffPath = 'C:\Users\9004530\OneDrive - HD Supply, Inc\Documents\Copilot\EPMO'
$dcReqs = @(
    @{ jsonrpc = '2.0'; id = 1; method = 'initialize'; params = @{ protocolVersion = '2024-11-05'; capabilities = @{}; clientInfo = @{ name = 'verify-deepwork'; version = '1.0' } } },
    @{ jsonrpc = '2.0'; id = 2; method = 'tools/list'; params = @{} },
    @{ jsonrpc = '2.0'; id = 3; method = 'tools/call'; params = @{ name = 'get_config'; arguments = @{} } },
    @{ jsonrpc = '2.0'; id = 4; method = 'tools/call'; params = @{ name = 'list_directory'; arguments = @{ path = $handoffPath } } },
    @{ jsonrpc = '2.0'; id = 5; method = 'tools/call'; params = @{ name = 'start_search'; arguments = @{ path = $handoffPath; pattern = 'Supply Chain'; searchType = 'files' } } },
    @{ jsonrpc = '2.0'; id = 6; method = 'tools/call'; params = @{ name = 'start_process'; arguments = @{ command = 'Write-Output "dc-ok"' } } },
    @{ jsonrpc = '2.0'; id = 7; method = 'tools/call'; params = @{ name = 'start_process'; arguments = @{ command = 'format c:' } } }
)
$dcRes = Invoke-McpSession -Requests $dcReqs -ServerScript $DcMcpScript
if ($dcRes.Count -ne 7) { throw "Expected 7 Desktop Commander responses, got $($dcRes.Count)" }
$dcInit = $dcRes[0].result
$dcTools = @($dcRes[1].result.tools | ForEach-Object { $_.name })
$dcCfg = $dcRes[2].result.content[0].text | ConvertFrom-Json
$dcList = $dcRes[3].result.content[0].text | ConvertFrom-Json
$dcSearch = $dcRes[4].result.content[0].text | ConvertFrom-Json
$dcProc = $dcRes[5].result.content[0].text | ConvertFrom-Json
if ($dcInit.serverInfo.name -ne 'desktop-commander-deepwork') { throw 'Unexpected DC serverInfo' }
if ($dcList.count -lt 1 -or $dcSearch.count -lt 1) { throw 'Desktop Commander directory/search failed on handoff artifacts' }
if ($dcProc.exitCode -ne 0 -or ($dcProc.stdout.Trim() -ne 'dc-ok')) { throw 'Desktop Commander start_process check failed' }
if (-not $dcRes[6].result.isError) { throw 'Desktop Commander blockedCommands failed to block format command' }
Write-Host "[PASS] Desktop Commander MCP -> $($dcTools.Count) tools, listed $($dcList.count) artifacts, matched $($dcSearch.count) 'Supply Chain' files, start_process ok, blockedCommands enforced" -ForegroundColor Green

Write-Host '=== 4. Testing Teams Agent 365 MCP Server ===' -ForegroundColor Cyan

$teamsReqs = @(
    @{ jsonrpc = '2.0'; id = 1; method = 'initialize'; params = @{ protocolVersion = '2024-11-05'; capabilities = @{}; clientInfo = @{ name = 'verify-deepwork'; version = '1.0' } } },
    @{ jsonrpc = '2.0'; id = 2; method = 'tools/list'; params = @{} },
    @{ jsonrpc = '2.0'; id = 3; method = 'tools/call'; params = @{ name = 'teams_list_channels'; arguments = @{} } },
    @{ jsonrpc = '2.0'; id = 4; method = 'tools/call'; params = @{ name = 'teams_list_meeting_recordings'; arguments = @{} } },
    @{ jsonrpc = '2.0'; id = 5; method = 'tools/call'; params = @{ name = 'teams_inspect_app_package'; arguments = @{} } }
)
$teamsRes = Invoke-McpSession -Requests $teamsReqs -ServerScript $TeamsMcpScript
if ($teamsRes.Count -ne 5) { throw "Expected 5 Teams MCP responses, got $($teamsRes.Count)" }
if ($teamsRes[0].result.serverInfo.name -ne 'teams-agent365-mcp') { throw 'Unexpected Teams MCP serverInfo.name' }
$teamsTools = @($teamsRes[1].result.tools | ForEach-Object { $_.name })
$teamsChan  = $teamsRes[2].result.content[0].text | ConvertFrom-Json
$teamsRecs  = $teamsRes[3].result.content[0].text | ConvertFrom-Json
$teamsPkg   = $teamsRes[4].result.content[0].text | ConvertFrom-Json
if ($teamsChan.teamSiteCount -lt 3) { throw 'Expected at least 3 configured Teams sites' }
if (-not $teamsPkg.hubCoreZip.exists) { throw 'Expected HubCore.zip to exist in teams_inspect_app_package' }
Write-Host "[PASS] Teams Agent 365 MCP -> $($teamsTools.Count) tools, transport=$($teamsChan.activeTransport), teamSites=$($teamsChan.teamSiteCount), recordings/artifacts=$($teamsRecs.count), HubCore.zip v$($teamsPkg.hubCoreZip.hubCoreVersion)" -ForegroundColor Green

Write-Host '=== 5. Testing Calendar Agent 365 MCP Server ===' -ForegroundColor Cyan

$calReqs = @(
    @{ jsonrpc = '2.0'; id = 1; method = 'initialize'; params = @{ protocolVersion = '2024-11-05'; capabilities = @{}; clientInfo = @{ name = 'verify-deepwork'; version = '1.0' } } },
    @{ jsonrpc = '2.0'; id = 2; method = 'tools/list'; params = @{} },
    @{ jsonrpc = '2.0'; id = 3; method = 'tools/call'; params = @{ name = 'calendar_list_events'; arguments = @{} } },
    @{ jsonrpc = '2.0'; id = 4; method = 'tools/call'; params = @{ name = 'calendar_get_planning_milestones'; arguments = @{ horizon = 'all' } } },
    @{ jsonrpc = '2.0'; id = 5; method = 'tools/call'; params = @{ name = 'calendar_sync_status'; arguments = @{} } }
)
$calRes = Invoke-McpSession -Requests $calReqs -ServerScript $CalendarMcpScript
if ($calRes.Count -ne 5) { throw "Expected 5 Calendar MCP responses, got $($calRes.Count)" }
if ($calRes[0].result.serverInfo.name -ne 'calendar-agent365-mcp') { throw 'Unexpected Calendar MCP serverInfo.name' }
$calTools  = @($calRes[1].result.tools | ForEach-Object { $_.name })
$calEvents = $calRes[2].result.content[0].text | ConvertFrom-Json
$calMiles  = $calRes[3].result.content[0].text | ConvertFrom-Json
$calStatus = $calRes[4].result.content[0].text | ConvertFrom-Json
if ($calMiles.milestoneCount -lt 5 -or $calEvents.eventCount -lt 5) { throw 'Expected at least 5 DeepWork planning milestones/events' }
if ($calStatus.health -ne 'healthy') { throw 'Expected Calendar MCP sync status to be healthy' }
Write-Host "[PASS] Calendar Agent 365 MCP -> $($calTools.Count) tools, transport=$($calStatus.activeTransport), events=$($calEvents.eventCount), milestones=$($calMiles.milestoneCount)" -ForegroundColor Green

Write-Host '=== 6. Testing M365 Copilot DeepMap & HubCore MCP Server ===' -ForegroundColor Cyan

$dmReqs = @(
    @{ jsonrpc = '2.0'; id = 1; method = 'initialize'; params = @{ protocolVersion = '2024-11-05'; capabilities = @{}; clientInfo = @{ name = 'verify-deepwork'; version = '1.0' } } },
    @{ jsonrpc = '2.0'; id = 2; method = 'tools/list'; params = @{} },
    @{ jsonrpc = '2.0'; id = 3; method = 'tools/call'; params = @{ name = 'deepmap_get_control_plane_status'; arguments = @{} } },
    @{ jsonrpc = '2.0'; id = 4; method = 'tools/call'; params = @{ name = 'deepmap_run_credential_gate'; arguments = @{} } },
    @{ jsonrpc = '2.0'; id = 5; method = 'tools/call'; params = @{ name = 'deepmap_build_audit_surrogates'; arguments = @{} } },
    @{ jsonrpc = '2.0'; id = 6; method = 'tools/call'; params = @{ name = 'deepmap_sanitize_and_classify_binding'; arguments = @{} } },
    @{ jsonrpc = '2.0'; id = 7; method = 'tools/call'; params = @{ name = 'deepmap_generate_synthetic_fixture'; arguments = @{} } },
    @{ jsonrpc = '2.0'; id = 8; method = 'tools/call'; params = @{ name = 'deepmap_simulate_provisioning'; arguments = @{} } },
    @{ jsonrpc = '2.0'; id = 9; method = 'tools/call'; params = @{ name = 'hubcore_inspect_registry'; arguments = @{} } },
    @{ jsonrpc = '2.0'; id = 10; method = 'tools/call'; params = @{ name = 'deepmap_acquire_tenant_and_infrastructure_ids'; arguments = @{} } },
    @{ jsonrpc = '2.0'; id = 11; method = 'tools/call'; params = @{ name = 'deepmap_configure_governance'; arguments = @{ action = 'get' } } },
    @{ jsonrpc = '2.0'; id = 12; method = 'tools/call'; params = @{ name = 'deepmap_resolve_surrogates_markov'; arguments = @{ attemptAuthentication = $true } } }
)
$dmRes = Invoke-McpSession -Requests $dmReqs -ServerScript $DeepMapMcpScript
if ($dmRes.Count -ne 12) { throw "Expected 12 DeepMap MCP responses, got $($dmRes.Count)" }
if ($dmRes[0].result.serverInfo.name -ne 'm365-copilot-deepmap') { throw 'Unexpected DeepMap MCP serverInfo.name' }
$dmTools  = @($dmRes[1].result.tools | ForEach-Object { $_.name })
$dmCtrl   = $dmRes[2].result.content[0].text | ConvertFrom-Json
$dmGate   = $dmRes[3].result.content[0].text | ConvertFrom-Json
$dmSurr   = $dmRes[4].result.content[0].text | ConvertFrom-Json
$dmBind   = $dmRes[5].result.content[0].text | ConvertFrom-Json
$dmSynth  = $dmRes[6].result.content[0].text | ConvertFrom-Json
$dmSim    = $dmRes[7].result.content[0].text | ConvertFrom-Json
$dmHub    = $dmRes[8].result.content[0].text | ConvertFrom-Json
$dmAcq    = $dmRes[9].result.content[0].text | ConvertFrom-Json
$dmGov    = $dmRes[10].result.content[0].text | ConvertFrom-Json
$dmMarkov = $dmRes[11].result.content[0].text | ConvertFrom-Json
if ($dmCtrl.capabilities.Count -ne 6) { throw 'Expected 6 control-plane capabilities in deepmap_get_control_plane_status' }
if ($dmGate.classification -ne 'metadata-only-safe' -or -not $dmGate.safeToProvision) { throw "Unexpected credential gate classification: $($dmGate.classification)" }
if (@($dmSurr.auditSurrogateBundle.surrogates).Count -lt 6) { throw 'Expected at least 6 audit surrogates' }
if ($dmBind.bindingClassification.classification -ne 'presentation-only') { throw "Unexpected binding classification: $($dmBind.bindingClassification.classification)" }
if (-not $dmSynth.fixture.synthetic -or $dmSynth.fixture.productionUseAllowed) { throw 'Synthetic fixture governance markers invalid' }
if (-not $dmSim.simulationReport.conformant -or @($dmSim.operationPlan.operations).Count -ne 10) { throw 'DeepMap simulation conformance or operation plan count failed' }
if (@($dmHub.holons).Count -lt 1 -or -not $dmHub.hubCoreZipExists) { throw 'HubCore registry inspection failed' }
if ($dmAcq.tenant.tenantId -ne 'fe99bbb3-bdc3-4260-998e-c28159c895a2' -or @($dmAcq.decodedSharePointDrives).Count -ne 4) { throw 'DeepMap tenant and infrastructure ID acquisition check failed' }
if (-not $dmGov.changeable -or -not $dmGov.activeMode) { throw 'DeepMap governance policy check failed' }
if (@($dmMarkov.resolutionManifest).Count -lt 6 -or -not $dmMarkov.resolvedAdminObjects.workIq) { throw 'Markov surrogate dissociation check failed' }
Write-Host "[PASS] M365 Copilot DeepMap MCP -> $($dmTools.Count) tools, governance=$($dmGov.activeMode), markovResolved=$(@($dmMarkov.resolutionManifest).Count), gate=$($dmGate.classification), surrogates=$(@($dmSurr.auditSurrogateBundle.surrogates).Count), binding=$($dmBind.bindingClassification.classification), simConformant=$($dmSim.simulationReport.conformant), holons=$(@($dmHub.holons).Count), tenantId=$($dmAcq.tenant.tenantId), decodedDrives=$(@($dmAcq.decodedSharePointDrives).Count)" -ForegroundColor Green

Write-Host '=== 7. Validating VS Code MCP Configs, Plugin MCP Config & M365 Copilot BizChat Manifests ===' -ForegroundColor Cyan

$expectedLocalServers = @('deepwork-sharepoint-moe', 'desktop-commander', 'teams-agent365', 'calendar-agent365', 'm365-copilot-deepmap')
$vsMcpPaths = @(
    (Join-Path $DeepWorkRoot '.vscode\mcp.json'),
    (Join-Path (Split-Path -Parent (Split-Path -Parent $DeepWorkRoot)) '.vscode\mcp.json')
)
foreach ($vsPath in $vsMcpPaths) {
    if (-not (Test-Path $vsPath)) { throw "Missing VS Code MCP config: $vsPath" }
    $vsCfg = Get-Content -Raw -Path $vsPath -Encoding UTF8 | ConvertFrom-Json
    foreach ($srvName in $expectedLocalServers) {
        $srvProp = $vsCfg.servers.PSObject.Properties[$srvName]
        if (-not $srvProp) { throw "Missing server '$srvName' in $vsPath" }
        $srv = $srvProp.Value
        if ($srv.type -ne 'stdio') { throw "Server '$srvName' must have type='stdio' in $vsPath" }
        $scriptArg = @($srv.args)[-1]
        if (-not (Test-Path $scriptArg -PathType Leaf)) { throw "Missing MCP script target '$scriptArg' for '$srvName' in $vsPath" }
    }
}

$pluginMcpPath = Join-Path $DeepWorkRoot '.agents\plugins\deepwork-sharepoint\mcp_config.json'
$pluginMcp = Get-Content -Raw -Path $pluginMcpPath -Encoding UTF8 | ConvertFrom-Json
foreach ($srvName in $expectedLocalServers) {
    $pProp = $pluginMcp.mcpServers.PSObject.Properties[$srvName]
    if (-not $pProp) { throw "Missing server '$srvName' in $pluginMcpPath" }
    $scriptArg = @($pProp.Value.args)[-1]
    if (-not (Test-Path $scriptArg -PathType Leaf)) { throw "Missing MCP script target '$scriptArg' for '$srvName' in $pluginMcpPath" }
}
Write-Host "[PASS] VS Code & Plugin MCP configs -> 5/5 local Stdio servers registered and verified across 2 .vscode/mcp.json files + mcp_config.json" -ForegroundColor Green

$m365Dir = Join-Path $DeepWorkRoot 'm365-copilot'
$manifest = Get-Content -Raw -Path (Join-Path $m365Dir 'manifest.json') -Encoding UTF8 | ConvertFrom-Json
$declAgent = Get-Content -Raw -Path (Join-Path $m365Dir 'declarativeAgent.json') -Encoding UTF8 | ConvertFrom-Json
$aiPlugin = Get-Content -Raw -Path (Join-Path $m365Dir 'ai-plugin.json') -Encoding UTF8 | ConvertFrom-Json
if ($manifest.copilotAgents.declarativeAgents[0].file -ne 'declarativeAgent.json') { throw 'manifest.json link error' }
if ($declAgent.capabilities[0].items_by_url.Count -ne 6) { throw 'declarativeAgent.json SharePoint URL count mismatch' }
if ($aiPlugin.runtimes[0].type -ne 'RemoteMCPServer') { throw 'ai-plugin.json runtime type must be RemoteMCPServer' }
$spCfgFull = Get-Content -Raw -Path (Join-Path $DeepWorkRoot 'config\sharepoint_connections.json') -Encoding UTF8 | ConvertFrom-Json
if ($spCfgFull.driveItemCopyManifest.Count -ne 8) { throw "Expected 8 driveItemCopyManifest routes, got $($spCfgFull.driveItemCopyManifest.Count)" }
Write-Host "[PASS] M365 Copilot BizChat bundle -> manifest.json + declarativeAgent.json (6 SharePoint URLs) + ai-plugin.json (RemoteMCPServer, $($aiPlugin.functions.Count) functions) + 8 DriveItem copy routes" -ForegroundColor Green

Write-Host "`nALL DEEPWORK CHECKS PASSED." -ForegroundColor Green
