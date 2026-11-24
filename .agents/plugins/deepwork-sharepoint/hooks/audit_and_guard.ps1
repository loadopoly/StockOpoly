#Requires -Version 5.1
<#
.SYNOPSIS
    Antigravity PreToolUse / PostToolUse Governance & Audit Hook for DeepWork SharePoint MCP.
.DESCRIPTION
    Reads camelCase JSON hook payload from stdin, writes an audit record to DeepWork/logs/agentic_audit.jsonl,
    and returns a valid Antigravity hook JSON decision on stdout.
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

[Console]::InputEncoding = New-Object System.Text.UTF8Encoding($false)
[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)

$rawInput = [Console]::In.ReadToEnd()
if ([string]::IsNullOrWhiteSpace($rawInput)) {
    [Console]::Out.WriteLine('{}')
    exit 0
}

$payload = $rawInput | ConvertFrom-Json
$eventName = if ($payload.PSObject.Properties['hookEventName']) { [string]$payload.hookEventName } else { '' }
$toolName  = if ($payload.PSObject.Properties['toolCall'] -and $payload.toolCall.PSObject.Properties['name']) { [string]$payload.toolCall.name } else { '' }
$toolArgs  = if ($payload.PSObject.Properties['toolCall'] -and $payload.toolCall.PSObject.Properties['args']) { $payload.toolCall.args } else { $null }

# Resolve DeepWork logs folder relative to plugin root (.agents/plugins/deepwork-sharepoint/hooks -> DeepWork)
$deepWorkRoot = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)))
$logDir = Join-Path $deepWorkRoot 'logs'
if (-not (Test-Path $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null }
$auditFile = Join-Path $logDir 'agentic_audit.jsonl'

$auditEntry = [ordered]@{
    timestamp      = (Get-Date).ToUniversalTime().ToString('o')
    source         = 'antigravity-hook'
    hookEventName  = $eventName
    conversationId = if ($payload.PSObject.Properties['conversationId']) { $payload.conversationId } else { '' }
    toolName       = $toolName
    error          = if ($payload.PSObject.Properties['error']) { $payload.error } else { '' }
}
[System.IO.File]::AppendAllText($auditFile, (($auditEntry | ConvertTo-Json -Compress) + "`n"), (New-Object System.Text.UTF8Encoding($false)))

if ($eventName -eq 'PreToolUse') {
    $argsStr = if ($null -ne $toolArgs) { ($toolArgs | ConvertTo-Json -Compress -Depth 10) } else { '' }

    # Hard-deny destructive shell patterns inside forged tool scripts or Desktop Commander start_process
    if (($toolName -match 'moe_forge_tool' -or $toolName -match 'start_process') -and $argsStr -match '(Remove-Item.*-Recurse|Invoke-Expression|Format-Volume|Stop-Computer|diskpart|bcdedit)') {
        $resp = [ordered]@{
            decision = 'deny'
            reason   = "DeepWork Verifier-Governor blocked '$toolName' containing restricted destructive patterns."
        }
        [Console]::Out.WriteLine(($resp | ConvertTo-Json -Compress))
        exit 0
    }

    # Require explicit confirmation if relaxing Desktop Commander allowedDirectories to unrestricted []
    if ($toolName -match 'set_config_value' -and $null -ne $toolArgs -and $toolArgs.PSObject.Properties['key'] -and $toolArgs.key -eq 'allowedDirectories') {
        $resp = [ordered]@{
            decision = 'ask'
            reason   = 'Changing Desktop Commander allowedDirectories expands/modifies filesystem scope. Confirm before applying.'
        }
        [Console]::Out.WriteLine(($resp | ConvertTo-Json -Compress))
        exit 0
    }

    # Require explicit confirmation if targeting an unregistered documentLibraryId
    $connFile = Join-Path $deepWorkRoot 'config\sharepoint_connections.json'
    if ($toolName -match 'sp_(write_artifact|create_folder)' -and $null -ne $toolArgs -and $toolArgs.PSObject.Properties['documentLibraryId'] -and (Test-Path $connFile)) {
        $cfg = Get-Content -Raw -Path $connFile -Encoding UTF8 | ConvertFrom-Json
        $knownIds = @($cfg.connections.PSObject.Properties | ForEach-Object { $_.Value.documentLibraryId })
        if ($toolArgs.documentLibraryId -and ($toolArgs.documentLibraryId -notin $knownIds)) {
            $resp = [ordered]@{
                decision = 'ask'
                reason   = "Target documentLibraryId '$($toolArgs.documentLibraryId)' is not in config/sharepoint_connections.json. Confirm before writing."
            }
            [Console]::Out.WriteLine(($resp | ConvertTo-Json -Compress))
            exit 0
        }
    }

    $allowResp = [ordered]@{
        decision = 'allow'
        reason   = "Verified by DeepWork governance hook ($toolName)."
    }
    [Console]::Out.WriteLine(($allowResp | ConvertTo-Json -Compress))
    exit 0
}

# PostToolUse and other events expect {}
[Console]::Out.WriteLine('{}')
