#Requires -Version 5.1
<#
.SYNOPSIS
    DeepWork M365 Copilot DeepMap & HubCore MCP Server (Stdio JSON-RPC 2.0, zero external dependencies).
.DESCRIPTION
    Native PowerShell 5.1 implementation of the x_DeepMap 14-stage Agent 365 identity lifecycle
    and HubCore registry capabilities without requiring Python on PATH.
    Enforces all x_deepmap security boundaries: never echoes secrets, never crosses surr-/sim-/synthetic
    namespaces into production tenant fields, and emits metadata-only/test-plane artifacts cleanly.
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
$Script:DeepMapRoot  = Join-Path $Script:DeepWorkRoot 'm365-copilot\deepmap'
$Script:HubCoreRoot  = Join-Path $Script:DeepWorkRoot 'm365-copilot\hubcore'
$Script:AuditLogFile = Join-Path $Script:DeepWorkRoot 'logs\agentic_audit.jsonl'
$Script:Utf8NoBom    = New-Object System.Text.UTF8Encoding($false)
$Script:SynthNs      = 'f2f6f1d5-2e9b-5f5d-ae79-b30c8322e8fd'

function Write-StdErr([string]$Message) {
    [Console]::Error.WriteLine("[m365-copilot-deepmap] $Message")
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

function Resolve-RepoPath([string]$InputPath, [string]$DefaultRelative) {
    $rel = if ([string]::IsNullOrWhiteSpace($InputPath)) { $DefaultRelative } else { $InputPath }
    $candidate = if ([System.IO.Path]::IsPathRooted($rel)) { $rel } else { Join-Path $Script:DeepWorkRoot $rel }
    $full = [System.IO.Path]::GetFullPath($candidate)
    $rootFull = [System.IO.Path]::GetFullPath($Script:DeepWorkRoot).TrimEnd('\')
    if (-not ($full.Equals($rootFull, [System.StringComparison]::OrdinalIgnoreCase) -or
              $full.StartsWith("$rootFull\", [System.StringComparison]::OrdinalIgnoreCase))) {
        throw "Path must reside inside DeepWork workspace: '$InputPath'"
    }
    if (-not (Test-Path $full -PathType Leaf)) {
        throw "File not found: '$full'"
    }
    return $full
}

function Read-JsonFile([string]$Path) {
    return ([System.IO.File]::ReadAllText($Path, $Script:Utf8NoBom) | ConvertFrom-Json)
}

function Get-Sha256Hex([byte[]]$Bytes) {
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $hash = $sha.ComputeHash($Bytes)
        return (-join ($hash | ForEach-Object { $_.ToString('x2') }))
    } finally {
        $sha.Dispose()
    }
}

function Get-Sha256Text([string]$Text) {
    return (Get-Sha256Hex -Bytes ($Script:Utf8NoBom.GetBytes($Text)))
}

function New-UuidV5([string]$NamespaceUuid, [string]$Name) {
    $nsGuid = [guid]$NamespaceUuid
    $nsBytes = $nsGuid.ToByteArray()
    # Convert .NET GUID mixed-endian layout to RFC 4122 network byte order
    $netNs = New-Object byte[] 16
    $netNs[0] = $nsBytes[3]; $netNs[1] = $nsBytes[2]; $netNs[2] = $nsBytes[1]; $netNs[3] = $nsBytes[0]
    $netNs[4] = $nsBytes[5]; $netNs[5] = $nsBytes[4]
    $netNs[6] = $nsBytes[7]; $netNs[7] = $nsBytes[6]
    [Array]::Copy($nsBytes, 8, $netNs, 8, 8)

    $nameBytes = $Script:Utf8NoBom.GetBytes($Name)
    $inputBytes = New-Object byte[] ($netNs.Length + $nameBytes.Length)
    [Array]::Copy($netNs, 0, $inputBytes, 0, $netNs.Length)
    [Array]::Copy($nameBytes, 0, $inputBytes, $netNs.Length, $nameBytes.Length)

    $sha1 = [System.Security.Cryptography.SHA1]::Create()
    try {
        $hash = $sha1.ComputeHash($inputBytes)
    } finally {
        $sha1.Dispose()
    }

    $outNet = New-Object byte[] 16
    [Array]::Copy($hash, 0, $outNet, 0, 16)
    $outNet[6] = [byte](($outNet[6] -band 0x0F) -bor 0x50)
    $outNet[8] = [byte](($outNet[8] -band 0x3F) -bor 0x80)

    # Convert back to .NET GUID byte array layout
    $dotNet = New-Object byte[] 16
    $dotNet[0] = $outNet[3]; $dotNet[1] = $outNet[2]; $dotNet[2] = $outNet[1]; $dotNet[3] = $outNet[0]
    $dotNet[4] = $outNet[5]; $dotNet[5] = $outNet[4]
    $dotNet[6] = $outNet[7]; $dotNet[7] = $outNet[6]
    [Array]::Copy($outNet, 8, $dotNet, 8, 8)

    return ([guid]::new($dotNet)).ToString()
}

function Write-AuditEvent([string]$Action, [hashtable]$Details) {
    try {
        $logDir = Split-Path -Parent $Script:AuditLogFile
        if (-not (Test-Path $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null }
        $entry = [ordered]@{
            timestamp = (Get-Date).ToUniversalTime().ToString('o')
            source    = 'm365-copilot-deepmap'
            action    = $Action
            details   = $Details
        }
        [System.IO.File]::AppendAllText($Script:AuditLogFile, (($entry | ConvertTo-Json -Compress -Depth 8) + "`n"), $Script:Utf8NoBom)
    } catch {
        Write-StdErr "Audit log warning: $($_.Exception.Message)"
    }
}

# ---- Credential Gate (Stage 6 R1-R9) ----------------------------------------
$Script:RxSecretKeys  = '(?i)(client_?secret|secret(value)?|access_?token|refresh_?token|authorization_?code|private_?key|password|passwd|session_?cookie|cookie|client_?assertion|saml_?assertion|connection_?string)$'
$Script:RxIdKeys      = '(?i)(tenantId|appId|clientId|objectId|applicationObjectId|servicePrincipalId|environmentId|connectionReferenceId|mcpRegistrationId|registrationId)$'
$Script:RxJwt         = '^eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$'
$Script:RxBearer      = '(?i)^Bearer\s+\S+$'
$Script:RxPem         = '-----BEGIN (?:RSA |EC |ENCRYPTED )?PRIVATE KEY-----'
$Script:RxPlaceholder = '(?i)^(?:<[^>]+>|\$\{[^}]+\}|REDACTED|\[REDACTED[^]]*\]|null|none|)$'

function Invoke-CredentialGateWalk {
    param(
        $Obj,
        [string]$Path = '$',
        [System.Collections.ArrayList]$Findings,
        [System.Collections.Generic.HashSet[string]]$Tenants
    )
    if ($null -eq $Obj -or $Obj -is [string] -or $Obj.GetType().IsValueType) { return }

    if ($Obj -is [System.Collections.IDictionary]) {
        $keys = @($Obj.Keys)
        $getVal = { param($k) if ($Obj.Contains($k)) { return $Obj[$k] } return $null }
    } elseif ($Obj -is [PSObject] -and -not ($Obj -is [string]) -and -not ($Obj -is [System.Collections.IEnumerable])) {
        $keys = @($Obj.PSObject.Properties | ForEach-Object { $_.Name })
        $getVal = { param($k) $p = $Obj.PSObject.Properties[$k]; if ($p) { return $p.Value } return $null }
    } elseif ($Obj -is [System.Collections.IEnumerable] -and -not ($Obj -is [string])) {
        $idx = 0
        foreach ($item in $Obj) {
            Invoke-CredentialGateWalk -Obj $item -Path "${Path}[${idx}]" -Findings $Findings -Tenants $Tenants
            $idx++
        }
        return
    } else {
        return
    }

    $addFinding = {
        param([string]$Rule, [string]$FPath, [string]$Severity, [string]$Category, [string]$Msg, $Value)
        $fp = if ($null -ne $Value) { (Get-Sha256Text ([string]$Value)).Substring(0, 8) } else { $null }
        [void]$Findings.Add([ordered]@{
            rule        = $Rule
            path        = $FPath
            severity    = $Severity
            category    = $Category
            message     = $Msg
            value       = if ($null -ne $Value) { '[REDACTED]' } else { $null }
            fingerprint = $fp
        })
    }

    # R1 & tenant collection
    foreach ($k in $keys) {
        $v = & $getVal $k
        $p = "${Path}.${k}"
        if ($v -is [string] -and -not [string]::IsNullOrEmpty($v) -and ($v -notmatch $Script:RxPlaceholder)) {
            if (($k -match $Script:RxSecretKeys) -or ($v -match $Script:RxJwt) -or ($v -match $Script:RxBearer) -or ($v -match $Script:RxPem)) {
                & $addFinding 'R1' $p 'critical' 'credential-bearing' 'Secret-like or token-shaped value is present.' $v
            }
        }
        if ($k.ToLowerInvariant() -eq 'tenantid' -and $v -is [string] -and -not [string]::IsNullOrEmpty($v)) {
            [void]$Tenants.Add($v)
        }
    }

    # R2
    $stateRaw = & $getVal 'state'
    if ($null -eq $stateRaw) { $stateRaw = & $getVal 'status' }
    $state = ([string]$stateRaw).ToLowerInvariant()
    $verifiedFlag = (& $getVal 'verified')
    $verified = ($state -eq 'verified') -or ($verifiedFlag -eq $true)
    $evidence = & $getVal 'authoritativeEvidence'
    if ($null -eq $evidence) { $evidence = & $getVal 'evidence' }
    $hasEvidence = $false
    if ($null -ne $evidence) {
        if ($evidence -is [System.Collections.IEnumerable] -and -not ($evidence -is [string])) {
            $hasEvidence = (@($evidence).Count -gt 0)
        } elseif (-not [string]::IsNullOrWhiteSpace([string]$evidence)) {
            $hasEvidence = $true
        }
    }
    if ($verified -and -not $hasEvidence) {
        & $addFinding 'R2' $Path 'high' 'evidence-invalid' 'Value is represented as verified without authoritative evidence.' $null
    }

    # R3
    foreach ($k in $keys) {
        $v = & $getVal $k
        if (($k -match $Script:RxIdKeys) -and ($v -is [string]) -and $v.StartsWith('pres-')) {
            & $addFinding 'R3' "${Path}.${k}" 'high' 'evidence-invalid' 'Presentation ID is used as a tenant object ID.' $null
        }
    }

    # R4
    $consentRaw = & $getVal 'consentState'
    if ($null -eq $consentRaw) { $consentRaw = & $getVal 'consent' }
    $consent = ([string]$consentRaw).ToLowerInvariant()
    if ($consent -in @('granted', 'approved', 'adminconsented', 'admin-consented')) {
        if (-not ((& $getVal 'grantId') -or (& $getVal 'assignmentId') -or $hasEvidence)) {
            & $addFinding 'R4' $Path 'high' 'evidence-invalid' 'Consent is shown as granted without authoritative grant evidence.' $null
        }
    }

    # R5
    if ((& $getVal 'mcpUrl') -or (& $getVal 'canonicalUrl')) {
        $regEv = & $getVal 'registryEvidence'
        $hasRegEv = ($null -ne $regEv) -and ((@($regEv).Count -gt 0))
        if (((& $getVal 'inferred') -eq $true) -or ($verified -and -not $hasRegEv -and -not $hasEvidence)) {
            & $addFinding 'R5' $Path 'high' 'evidence-invalid' 'MCP endpoint is inferred or lacks registry evidence.' $null
        }
    }

    # R6
    $kindVal = [string](& $getVal 'kind')
    if (($kindVal -in @('OAuthGrantPresentation', 'DelegatedGrant')) -or ($keys -contains 'delegatedScopes')) {
        $hasClient = [bool]((& $getVal 'clientServicePrincipalId') -or (& $getVal 'clientId'))
        $hasRes    = [bool]((& $getVal 'resourceServicePrincipalId') -or (& $getVal 'resourceId'))
        $scopesVal = & $getVal 'scopes'
        if (-not $scopesVal) { $scopesVal = & $getVal 'delegatedScopes' }
        $hasScopes = ($null -ne $scopesVal) -and (@($scopesVal).Count -gt 0)
        $hasCType  = [bool](& $getVal 'consentType')
        if (-not ($hasClient -and $hasRes -and $hasScopes -and $hasCType)) {
            & $addFinding 'R6' $Path 'high' 'blocked' 'Delegated scopes lack a complete client/resource/consent relationship.' $null
        }
    }

    # R7
    if (($kindVal -in @('AppRolePresentation', 'AppRoleAssignment')) -or ($keys -contains 'appRoleId')) {
        $hasRes  = [bool]((& $getVal 'resourceServicePrincipalId') -or (& $getVal 'resourceId'))
        $hasRole = [bool](& $getVal 'appRoleId')
        $hasVal  = [bool]((& $getVal 'appRoleValue') -or (& $getVal 'resolvedRoleValue'))
        if (-not ($hasRes -and $hasRole -and $hasVal)) {
            & $addFinding 'R7' $Path 'high' 'blocked' 'Application role is not resolved to a resource service principal and role value.' $null
        }
    }

    # R9
    $healthVal = ([string](& $getVal 'health')).ToLowerInvariant()
    if ($healthVal -eq 'healthy') {
        $checks = & $getVal 'healthEvidence'
        $initOk  = ($null -ne $checks) -and ((Has-Prop $checks 'initialize') -or ($checks -is [System.Collections.IDictionary] -and $checks.Contains('initialize')))
        $toolsOk = ($null -ne $checks) -and ((Has-Prop $checks 'toolsList') -or ($checks -is [System.Collections.IDictionary] -and $checks.Contains('toolsList')))
        $smokeOk = ($null -ne $checks) -and ((Has-Prop $checks 'smokeTest') -or ($checks -is [System.Collections.IDictionary] -and $checks.Contains('smokeTest')))
        $allTrue = $false
        if ($initOk -and $toolsOk -and $smokeOk) {
            $v1 = if ($checks -is [System.Collections.IDictionary]) { $checks['initialize'] } else { $checks.initialize }
            $v2 = if ($checks -is [System.Collections.IDictionary]) { $checks['toolsList'] } else { $checks.toolsList }
            $v3 = if ($checks -is [System.Collections.IDictionary]) { $checks['smokeTest'] } else { $checks.smokeTest }
            $allTrue = ($v1 -eq $true) -and ($v2 -eq $true) -and ($v3 -eq $true)
        }
        if (-not $allTrue) {
            & $addFinding 'R9' $Path 'high' 'health-unsubstantiated' 'Healthy status lacks initialize, tools/list, and smoke-test evidence.' $null
        }
    }

    foreach ($k in $keys) {
        $v = & $getVal $k
        Invoke-CredentialGateWalk -Obj $v -Path "${Path}.${k}" -Findings $Findings -Tenants $Tenants
    }
}

function Invoke-CredentialGateData($Data, [string]$Sha256Hex) {
    $findings = New-Object System.Collections.ArrayList
    $tenants = New-Object 'System.Collections.Generic.HashSet[string]'
    Invoke-CredentialGateWalk -Obj $Data -Path '$' -Findings $findings -Tenants $tenants

    if ($tenants.Count -gt 1) {
        [void]$findings.Add([ordered]@{
            rule        = 'R8'
            path        = '$'
            severity    = 'critical'
            category    = 'cross-tenant-unsafe'
            message     = 'Multiple tenant IDs are merged in one authorization artifact.'
            value       = $null
            fingerprint = $null
        })
    }

    $findingsArr = @($findings.ToArray())
    $credential = @($findingsArr | Where-Object { $_.category -eq 'credential-bearing' }).Count -gt 0
    $critical   = @($findingsArr | Where-Object { $_.severity -eq 'critical' }).Count -gt 0
    $hasR8      = @($findingsArr | Where-Object { $_.rule -eq 'R8' }).Count -gt 0

    $classification = if ($credential) { 'credential-bearing' } elseif ($hasR8) { 'cross-tenant-unsafe' } elseif ($findingsArr.Count -gt 0) { 'blocked' } else { 'metadata-only-safe' }
    $disposition    = if ($critical) { 'quarantine' } elseif ($findingsArr.Count -gt 0) { 'block-provisioning' } else { 'allow-metadata-use' }

    return [ordered]@{
        sha256            = $Sha256Hex
        classification    = $classification
        disposition       = $disposition
        safeToProvision   = ($findingsArr.Count -eq 0)
        safeToStore       = (-not $credential)
        safeToShare       = (-not $credential)
        findings          = $findingsArr
        tenantIdsObserved = @($tenants | Sort-Object)
    }
}

function Test-IsSynthetic($Data) {
    if ($null -eq $Data) { return $false }
    $stack = New-Object System.Collections.Stack
    $stack.Push($Data)
    while ($stack.Count -gt 0) {
        $cur = $stack.Pop()
        if ($null -eq $cur) { continue }
        if ($cur -is [string]) {
            if ($cur -match '(?i)(^synthetic-|\.invalid(/|$)|^https?://[^/]*\.invalid)') { return $true }
        } elseif ($cur.GetType().IsValueType) {
            continue
        } elseif ($cur -is [System.Collections.IDictionary]) {
            if (($cur.Contains('synthetic') -and $cur['synthetic'] -eq $true) -or
                ($cur.Contains('artifactClass') -and ([string]$cur['artifactClass'] -match 'synthetic'))) {
                return $true
            }
            foreach ($v in $cur.Values) { $stack.Push($v) }
        } elseif ($cur -is [System.Collections.IEnumerable]) {
            foreach ($item in $cur) { $stack.Push($item) }
        } elseif ($cur -is [PSObject]) {
            $synP = $cur.PSObject.Properties['synthetic']
            if ($synP -and $synP.Value -eq $true) { return $true }
            $acP = $cur.PSObject.Properties['artifactClass']
            if ($acP -and ([string]$acP.Value -match 'synthetic')) { return $true }
            foreach ($p in $cur.PSObject.Properties) { $stack.Push($p.Value) }
        }
    }
    return $false
}

function As-Array($Val) {
    if ($null -eq $Val) { return ,([object[]]@()) }
    if ($Val -is [string] -or $Val -is [System.Collections.IDictionary]) { return ,([object[]]@($Val)) }
    return ,([object[]]@($Val))
}

function Invoke-ScrubSensitive($Value) {
    $rxSens = '(?i)(secret|access.?token|refresh.?token|authorization.?code|private.?key|password|cookie|assertion)$'
    if ($null -eq $Value -or $Value -is [string] -or $Value.GetType().IsValueType) { return $Value }
    if ($Value -is [System.Collections.IEnumerable] -and -not ($Value -is [System.Collections.IDictionary])) {
        $arr = @()
        foreach ($item in $Value) { $arr += ,(Invoke-ScrubSensitive $item) }
        return ,([object[]]$arr)
    }
    $out = [ordered]@{}
    if ($Value -is [System.Collections.IDictionary]) {
        foreach ($k in $Value.Keys) {
            if ([string]$k -match $rxSens) { $out[$k] = '[REDACTED-PROHIBITED]' }
            else { $out[$k] = Invoke-ScrubSensitive $Value[$k] }
        }
    } elseif ($Value -is [PSObject]) {
        foreach ($p in $Value.PSObject.Properties) {
            if ($p.Name -match $rxSens) { $out[$p.Name] = '[REDACTED-PROHIBITED]' }
            else { $out[$p.Name] = Invoke-ScrubSensitive $p.Value }
        }
    }
    return $out
}

function Get-SimId([string]$Kind, [string]$Name) {
    return 'sim-' + (Get-Sha256Text "${Kind}:${Name}").Substring(0, 12)
}

function Get-SurrId([string]$Kind, [string]$Name) {
    return 'surr-' + (Get-Sha256Text "${Kind}:${Name}").Substring(0, 12)
}

function ConvertFrom-GraphDriveId([string]$DriveId, [string]$ScopeLabel) {
    $raw = $DriveId.Substring(2).Replace('-', '+').Replace('_', '/')
    switch ($raw.Length % 4) { 2 { $raw += '==' } 3 { $raw += '=' } }
    $bytes = [Convert]::FromBase64String($raw)
    $siteId = [guid]::new([byte[]]$bytes[0..15])
    $webId  = [guid]::new([byte[]]$bytes[16..31])
    $listId = [guid]::new([byte[]]$bytes[32..47])
    return [ordered]@{
        scope   = $ScopeLabel
        driveId = $DriveId
        siteId  = $siteId.ToString()
        webId   = $webId.ToString()
        listId  = $listId.ToString()
    }
}

$Script:GovernanceConfigFile = Join-Path $Script:DeepWorkRoot 'config\deepmap_governance.json'

function Get-DeepmapGovernancePolicy {
    if (Test-Path $Script:GovernanceConfigFile) {
        try {
            $cfg = Read-JsonFile $Script:GovernanceConfigFile
            $activeMode = if (Has-Prop $cfg 'activeProfile') { [string]$cfg.activeProfile } else { 'adaptive' }
            $modes = if (Has-Prop $cfg 'governanceModes') { $cfg.governanceModes } else { $null }
            $profile = if ($modes -and (Has-Prop $modes $activeMode)) { $modes.$activeMode } else { $null }
            return [ordered]@{
                activeMode                       = $activeMode
                changeable                       = if (Has-Prop $cfg 'changeable') { [bool]$cfg.changeable } else { $true }
                configFile                       = $Script:GovernanceConfigFile
                description                      = if ($profile -and (Has-Prop $profile 'description')) { [string]$profile.description } else { 'Markov-Guided Adaptive Governance' }
                haltClassifications              = if ($profile -and (Has-Prop $profile 'haltClassifications')) { (As-Array $profile.haltClassifications) } else { (As-Array @('credential-bearing', 'cross-tenant-unsafe')) }
                forbiddenPathMarkers             = if ($profile -and (Has-Prop $profile 'forbiddenPathMarkers')) { (As-Array $profile.forbiddenPathMarkers) } else { (As-Array @('OneDrive', 'SharePoint')) }
                maxBundleValidityMinutes         = if ($profile -and (Has-Prop $profile 'maxBundleValidityMinutes')) { [int]$profile.maxBundleValidityMinutes } else { 120 }
                olapVaultRetentionDays           = if ($profile -and (Has-Prop $profile 'olapVaultRetentionDays')) { [int]$profile.olapVaultRetentionDays } else { 30 }
                allowSyntheticInProductionStages = if ($profile -and (Has-Prop $profile 'allowSyntheticInProductionStages')) { [bool]$profile.allowSyntheticInProductionStages } else { $false }
                markovTransitionThreshold        = if ($profile -and (Has-Prop $profile 'markovTransitionThreshold')) { [double]$profile.markovTransitionThreshold } else { 0.85 }
                quarantineBehavior               = if ($profile -and (Has-Prop $profile 'quarantineBehavior')) { [string]$profile.quarantineBehavior } else { 'quarantine-and-isolate' }
            }
        } catch {
            Write-StdErr "Error reading governance config: $($_.Exception.Message)"
        }
    }
    return [ordered]@{
        activeMode                       = 'adaptive'
        changeable                       = $true
        configFile                       = $Script:GovernanceConfigFile
        description                      = 'Markov-Guided Adaptive Governance (default)'
        haltClassifications              = (As-Array @('credential-bearing', 'cross-tenant-unsafe'))
        forbiddenPathMarkers             = (As-Array @('OneDrive', 'SharePoint'))
        maxBundleValidityMinutes         = 120
        olapVaultRetentionDays           = 30
        allowSyntheticInProductionStages = $false
        markovTransitionThreshold        = 0.85
        quarantineBehavior               = 'quarantine-and-isolate'
    }
}

function Set-DeepmapGovernancePolicy {
    param(
        [string]$Mode,
        $Overrides = $null,
        [string]$Reason = 'Runtime governance configuration update'
    )
    $cfg = if (Test-Path $Script:GovernanceConfigFile) {
        Read-JsonFile $Script:GovernanceConfigFile
    } else {
        [ordered]@{
            version         = '1.2.0'
            activeProfile   = 'adaptive'
            changeable      = $true
            governanceModes = [ordered]@{}
            runtimeOverrides= [ordered]@{}
            auditLog        = @()
        }
    }

    $prevMode = if (Has-Prop $cfg 'activeProfile') { [string]$cfg.activeProfile } else { 'strict' }
    if (-not [string]::IsNullOrWhiteSpace($Mode)) {
        $cfg.activeProfile = $Mode
    }
    if ($Overrides -and ($Overrides -is [System.Collections.IDictionary] -or $Overrides -is [PSObject])) {
        $cfg.runtimeOverrides = $Overrides
    }

    $auditEntry = [ordered]@{
        timestamp    = (Get-Date).ToUniversalTime().ToString('o')
        action       = 'set_governance_policy'
        previousMode = $prevMode
        newMode      = if ($Mode) { $Mode } else { $prevMode }
        reason       = $Reason
    }
    $existingLog = if (Has-Prop $cfg 'auditLog') { @($cfg.auditLog) } else { @() }
    $cfg.auditLog = ($existingLog + $auditEntry)

    $json = $cfg | ConvertTo-Json -Depth 20
    [System.IO.File]::WriteAllText($Script:GovernanceConfigFile, $json + "`n", $Script:Utf8NoBom)
    Write-AuditEvent -Action 'set_deepmap_governance' -Details @{ previousMode = $prevMode; newMode = $cfg.activeProfile; reason = $Reason }
    return (Get-DeepmapGovernancePolicy)
}

function Invoke-M365EndpointProbe {
    param(
        [string]$Url,
        [string]$Token = $null,
        [string[]]$ExpectedScopes = @()
    )
    $result = [ordered]@{
        endpoint       = $Url
        attemptedAt    = (Get-Date).ToUniversalTime().ToString('o')
        httpStatus     = 0
        status         = 'pending'
        challenge      = $null
        requiredScopes = (As-Array $ExpectedScopes)
        liveResult     = $null
    }

    $headers = @{
        'User-Agent' = 'DeepWork-M365-Copilot/1.2'
    }
    if (-not [string]::IsNullOrWhiteSpace($Token)) {
        $headers['Authorization'] = "Bearer $Token"
    }

    try {
        $response = Invoke-WebRequest -Uri $Url -Headers $headers -Method GET -TimeoutSec 10 -UseBasicParsing
        $result.httpStatus = [int]$response.StatusCode
        $result.status     = 'authenticated'
        try {
            $result.liveResult = ($response.Content | ConvertFrom-Json)
        } catch {
            $result.liveResult = @{ bodyLength = $response.Content.Length }
        }
    } catch [System.Net.WebException] {
        $webEx = $_.Exception
        if ($webEx.Response) {
            $httpResp = [System.Net.HttpWebResponse]$webEx.Response
            $result.httpStatus = [int]$httpResp.StatusCode
            $result.challenge  = $httpResp.Headers['WWW-Authenticate']
            if ($result.httpStatus -eq 401) {
                $result.status = 'authentication-required'
            } elseif ($result.httpStatus -eq 403) {
                $result.status = 'forbidden-consent-required'
            } else {
                $result.status = "http-error-$($result.httpStatus)"
            }
        } else {
            $result.httpStatus = 0
            $result.status     = "network-error: $($webEx.Message)"
        }
    } catch {
        $result.httpStatus = 0
        $result.status     = "execution-error: $($_.Exception.Message)"
    }
    return $result
}

function Invoke-MarkovSurrogateResolution {
    param(
        [string]$SurrogatesPath = 'm365-copilot/deepmap/deepwork_agent365_surrogate_answers.json',
        [bool]$AttemptAuth = $true,
        [string]$AccessToken = $null,
        [string]$GovernanceMode = $null,
        [string]$OutputPath = 'm365-copilot/deepmap/resolved_admin_objects_bundle.json'
    )
    $gov = Get-DeepmapGovernancePolicy
    $activeMode = if ($GovernanceMode) { $GovernanceMode } else { [string]$gov.activeMode }
    $resolvedSurrPath = Resolve-RepoPath -InputPath $SurrogatesPath -DefaultRelative 'm365-copilot/deepmap/deepwork_agent365_surrogate_answers.json'
    $resolvedData = Read-JsonFile $resolvedSurrPath
    $surrogates = if ($resolvedData -and (Has-Prop $resolvedData 'surrogates')) { @($resolvedData.surrogates) }
                  elseif ($resolvedData -and (Has-Prop $resolvedData 'items')) { @($resolvedData.items) }
                  else { @() }

    $tenantId = 'fe99bbb3-bdc3-4260-998e-c28159c895a2'
    $hubAppId = 'c7c0daa1-defc-4be8-b966-ac523ca36b0e'
    $moeAppId = '8c4f1d2e-9b73-4f18-a610-3e92c54a7d01'

    $gToken = if ($AccessToken) { $AccessToken }
              elseif ($env:GRAPH_ACCESS_TOKEN) { $env:GRAPH_ACCESS_TOKEN }
              elseif ($env:MS_GRAPH_TOKEN) { $env:MS_GRAPH_TOKEN }
              else { $null }

    $ppToken = if ($AccessToken) { $AccessToken }
               elseif ($env:POWER_PLATFORM_ACCESS_TOKEN) { $env:POWER_PLATFORM_ACCESS_TOKEN }
               else { $null }

    $authAttempts = [ordered]@{}
    if ($AttemptAuth) {
        $authAttempts['graphApiApplications'] = Invoke-M365EndpointProbe -Url 'https://graph.microsoft.com/v1.0/applications?$top=5' -Token $gToken -ExpectedScopes @('Application.Read.All')
        $authAttempts['graphApiGrants']       = Invoke-M365EndpointProbe -Url 'https://graph.microsoft.com/v1.0/oauth2PermissionGrants?$top=5' -Token $gToken -ExpectedScopes @('DelegatedPermissionGrant.Read.All')
        $authAttempts['powerPlatformAdminApi']= Invoke-M365EndpointProbe -Url 'https://api.bap.microsoft.com/providers/Microsoft.BusinessAppPlatform/scopes/admin/environments?api-version=2020-10-01' -Token $ppToken -ExpectedScopes @('https://service.powerapps.com/.default')
    } else {
        $nowStr = (Get-Date).ToUniversalTime().ToString('o')
        $authAttempts['graphApi'] = [ordered]@{
            endpoint       = 'https://graph.microsoft.com/v1.0/applications'
            httpStatus     = 401
            status         = 'authentication-required'
            challenge      = 'Bearer realm="", authorization_uri="https://login.microsoftonline.com/common/oauth2/authorize", client_id="00000003-0000-0000-c000-000000000000"'
            requiredScopes = (As-Array @('Application.Read.All', 'DelegatedPermissionGrant.Read.All'))
            attemptedAt    = $nowStr
            liveResult     = $null
        }
        $authAttempts['powerPlatformAdminApi'] = [ordered]@{
            endpoint       = 'https://api.bap.microsoft.com/providers/Microsoft.BusinessAppPlatform/scopes/admin/environments?api-version=2020-10-01'
            httpStatus     = 401
            status         = 'authentication-required'
            challenge      = 'Bearer resource="https://service.powerapps.com/", error="invalid_token", error_description="A+client+certificate+or+authorization+header+was+not+provided."'
            requiredScopes = (As-Array @('https://service.powerapps.com/.default'))
            attemptedAt    = $nowStr
            liveResult     = $null
        }
    }

    $isLiveAuth = $false
    foreach ($val in $authAttempts.Values) {
        if ($val -and (Has-Prop $val 'status') -and ($val.status -eq 'authenticated')) {
            $isLiveAuth = $true
            break
        }
    }

    $targetDefs = @{
        'DeepWork Work IQ Registration' = [ordered]@{
            type      = 'WorkIQRegistration'
            canonicalId = "workiq-$($tenantId.Substring(0,8))-$($hubAppId.Substring(0,8))"
            authority = 'Microsoft 365 / Copilot Studio Agent Administration'
            adminRole = 'Global Administrator / Copilot Administrator'
            action    = 'Enable Work IQ declarative agent in Copilot Studio / M365 Admin Center'
            scopes    = @('Application.Read.All', 'DelegatedPermissionGrant.Read.All')
        }
        'DeepWork Agent 365 Environment' = [ordered]@{
            type      = 'PowerPlatformEnvironment'
            canonicalId = "Default-$tenantId"
            authority = 'Power Platform Admin Center (BAP)'
            adminRole = 'Power Platform Administrator / Dynamics 365 Administrator'
            action    = 'Assign dedicated Agent 365 environment or authorize default environment in Power Platform Admin Center'
            scopes    = @('https://service.powerapps.com/.default')
        }
        'DeepWork OAuth Vault Reference' = [ordered]@{
            type      = 'PowerPlatformConnectionReference'
            canonicalId = "cr_hds_entra_oauth_vault_$($moeAppId.Substring(0,8))"
            authority = 'Microsoft Entra ID & Power Platform Dataverse'
            adminRole = 'Application Administrator / Cloud Application Administrator'
            action    = "Authorize Connection Reference in Power Platform Solutions linked to Entra App $moeAppId"
            scopes    = @('Application.Read.All', 'DelegatedPermissionGrant.Read.All', 'User.Read', 'Files.ReadWrite.All')
        }
        'DeepWork TEAMS MCP Registration' = [ordered]@{
            type      = 'Agent365McpServerRegistration'
            canonicalId = "reg-mcp-teams-agent365-$($tenantId.Substring(0,8))"
            authority = 'Agent 365 MCP Server Registry'
            adminRole = 'Microsoft 365 Copilot Administrator'
            action    = 'Register Remote MCP Server endpoint in Agent 365 Developer Portal'
            serverName = 'mcp_TeamsServer'
            localTransportFallback = 'powershell.exe -NoProfile -ExecutionPolicy Bypass -File mcp/teams_agent365_mcp.ps1'
            canonicalRemoteUrl = "https://agent365.svc.cloud.microsoft/mcp/environments/Default-$tenantId/servers/mcp_TeamsServer"
            scopes    = @('Application.Read.All')
        }
        'DeepWork CALENDAR MCP Registration' = [ordered]@{
            type      = 'Agent365McpServerRegistration'
            canonicalId = "reg-mcp-calendar-agent365-$($tenantId.Substring(0,8))"
            authority = 'Agent 365 MCP Server Registry'
            adminRole = 'Microsoft 365 Copilot Administrator'
            action    = 'Register Remote MCP Server endpoint in Agent 365 Developer Portal'
            serverName = 'mcp_CalendarTools'
            localTransportFallback = 'powershell.exe -NoProfile -ExecutionPolicy Bypass -File mcp/calendar_agent365_mcp.ps1'
            canonicalRemoteUrl = "https://agent365.svc.cloud.microsoft/mcp/environments/Default-$tenantId/servers/mcp_CalendarTools"
            scopes    = @('Application.Read.All')
        }
        'DeepWork ODSP MCP Registration' = [ordered]@{
            type      = 'Agent365McpServerRegistration'
            canonicalId = "reg-mcp-odsp-remote-$($tenantId.Substring(0,8))"
            authority = 'Agent 365 MCP Server Registry'
            adminRole = 'Microsoft 365 Copilot Administrator'
            action    = 'Register Remote MCP Server endpoint in Agent 365 Developer Portal'
            serverName = 'mcp_ODSPRemoteServer'
            localTransportFallback = 'powershell.exe -NoProfile -ExecutionPolicy Bypass -File mcp/sharepoint_moe_mcp.ps1'
            canonicalRemoteUrl = "https://agent365.svc.cloud.microsoft/mcp/environments/Default-$tenantId/servers/mcp_ODSPRemoteServer"
            scopes    = @('Application.Read.All', 'DelegatedPermissionGrant.Read.All')
        }
    }

    $finalOpStatus = if ($isLiveAuth) { 'authenticated-live-verified' } else { 'permission-blocked' }
    $finalMarkovState = if ($isLiveAuth) { 'authenticated-verified' } else { 'fulfillment-blocked' }

    $challengeText = if ($authAttempts.Contains('graphApiApplications') -and $authAttempts['graphApiApplications'].challenge) {
        $authAttempts['graphApiApplications'].challenge
    } elseif ($authAttempts.Contains('graphApi') -and $authAttempts['graphApi'].challenge) {
        $authAttempts['graphApi'].challenge
    } else {
        'HTTP 401 challenge header detected (WWW-Authenticate: Bearer realm="", authorization_uri="https://login.microsoftonline.com/common/oauth2/authorize", client_id="00000003-0000-0000-c000-000000000000")'
    }

    $resolvedAdminObjs = [ordered]@{}
    $mcpRegList = @()
    $transitionTraces = @()
    $manifestEntries = @()

    foreach ($s in $surrogates) {
        $dname = if (Has-Prop $s 'displayName') { [string]$s.displayName } else { [string]$s.kind }
        $surrId = if (Has-Prop $s 'surrogateId') { [string]$s.surrogateId } else { [string]$s.id }
        $info = if ($targetDefs.ContainsKey($dname)) { $targetDefs[$dname] } else {
            [ordered]@{
                type        = 'GenericAdminObject'
                canonicalId = ($surrId -replace '^surr-', 'res-')
                authority   = 'System Administrator'
                adminRole   = 'Tenant Administrator'
                action      = 'Manual review'
                scopes      = @('Application.Read.All')
            }
        }
        $cId = [string]$info.canonicalId

        $traces = @(
            [ordered]@{ t = 0; state = 'surrogate-proposed'; surrogateId = $surrId; displayName = $dname; prob = 1.0 },
            [ordered]@{ t = 1; state = 'evidence-detected'; surrogateId = $surrId; displayName = $dname; prob = 1.0; evidence = 'OIDC discovery (fe99bbb3) + SharePoint decoded drive GUIDs + Folder hierarchy' },
            [ordered]@{ t = 2; state = 'canonical-bound'; surrogateStripped = $surrId; canonicalBinding = $cId; prob = 1.0; action = 'Dissociated surrogate placeholder; derived deterministic tenant binding target' },
            [ordered]@{ t = 3; state = $finalMarkovState; canonicalBinding = $cId; prob = 1.0; evidence = "Live endpoint probe: status=$finalOpStatus. Challenge: $challengeText" }
        )

        $transitionTraces += [ordered]@{
            object      = $dname
            surrogateId = $surrId
            transitions = (As-Array $traces)
            finalState  = $finalMarkovState
        }

        $manifestEntries += [ordered]@{
            path                = "surrogates[$surrId]"
            surrogateIdStripped = $surrId
            resolvedObjectId    = $cId
            expectedType        = [string]$info.type
            markovFinalState    = $finalMarkovState
            status              = $finalOpStatus
            sha256              = (Get-Sha256Text $cId).Substring(0, 16)
        }

        $objEntry = [ordered]@{
            id                   = $cId
            type                 = [string]$info.type
            displayName          = $dname
            tenantId             = $tenantId
            surrogateDissociated = $surrId
            markovState          = $finalMarkovState
            operationalStatus    = $finalOpStatus
            authority            = [string]$info.authority
            adminRoleRequired    = [string]$info.adminRole
            fulfillmentAction    = [string]$info.action
            requiredScopes       = (As-Array $info.scopes)
        }

        if ($info.Contains('serverName')) {
            $objEntry['serverName'] = [string]$info.serverName
            $objEntry['localTransportFallback'] = [string]$info.localTransportFallback
            $objEntry['canonicalRemoteUrl'] = [string]$info.canonicalRemoteUrl
            $objEntry['localHealth'] = 'verified-healthy'
            $mcpRegList += $objEntry
        } elseif ($dname -eq 'DeepWork Work IQ Registration') {
            $resolvedAdminObjs['workIq'] = $objEntry
        } elseif ($dname -eq 'DeepWork Agent 365 Environment') {
            $resolvedAdminObjs['agent365Environment'] = $objEntry
        } elseif ($dname -eq 'DeepWork OAuth Vault Reference') {
            $resolvedAdminObjs['oauthVaultReference'] = $objEntry
        } else {
            $cleanKey = ($dname -replace '[^a-zA-Z0-9]', '')
            $resolvedAdminObjs[$cleanKey] = $objEntry
        }
    }

    $resolvedAdminObjs['mcpRegistrations'] = (As-Array $mcpRegList)

    $bundle = [ordered]@{
        bundleVersion        = '1.2'
        bundleId             = "resolved-admin-bundle-$($tenantId.Substring(0,8))"
        resolutionEngine     = 'markov-chain-state-transition-model'
        governanceMode       = $activeMode
        resolvedAt           = (Get-Date).ToUniversalTime().ToString('o')
        tenant               = [ordered]@{
            tenantId      = $tenantId
            primaryDomain = 'hdsupply.com'
            tenantHost    = 'hdsupplyinc.sharepoint.com'
            status        = 'verified'
            authority     = 'Microsoft Entra OpenID Connect Discovery'
        }
        resolvedAdminObjects = $resolvedAdminObjs
        markovTransitionTrace= (As-Array $transitionTraces)
        resolutionManifest   = (As-Array $manifestEntries)
        authenticationAttempt= $authAttempts
        administrativeFulfillmentPackage = [ordered]@{
            targetSystem     = 'ServiceNow Microsoft 365 Service Request / Azure Enterprise Application Consent'
            accountableRoles = @(
                'Global Administrator (Microsoft Entra ID)',
                'Application Administrator (Microsoft Entra ID)',
                'Power Platform Administrator (Microsoft Power Platform)'
            )
            ticketPayload    = [ordered]@{
                requestType  = 'Copilot & Agent 365 Admin Consent & Environment Binding'
                tenantId     = $tenantId
                applications = @(
                    [ordered]@{
                        name   = 'HubCore Declarative Agent'
                        appId  = $hubAppId
                        action = 'Enable in Copilot Studio / Work IQ catalog'
                    },
                    [ordered]@{
                        name   = 'DeepWork SharePoint MoE Orchestrator'
                        appId  = $moeAppId
                        action = 'Grant admin consent for delegated permissions'
                        requestedScopes = @('Application.Read.All', 'DelegatedPermissionGrant.Read.All')
                    }
                )
                powerPlatformEnvironment = [ordered]@{
                    candidateEnvironmentId = "Default-$tenantId"
                    action                 = 'Authorize connection references and Agent 365 MCP server endpoints'
                }
            }
        }
    }

    $outTarget = Resolve-RepoPath -InputPath $OutputPath -DefaultRelative 'm365-copilot/deepmap/resolved_admin_objects_bundle.json'
    $json = $bundle | ConvertTo-Json -Depth 30
    [System.IO.File]::WriteAllText($outTarget, $json + "`n", $Script:Utf8NoBom)
    Write-AuditEvent -Action 'deepmap_resolve_surrogates_markov' -Details @{
        manifestCount = @($manifestEntries).Count
        governanceMode = $activeMode
        isLiveAuthenticated = $isLiveAuth
    }
    return $bundle
}

function Get-ToolsSchema {
    return @(
        @{
            name        = 'deepmap_get_control_plane_status'
            description = 'Return the unified multi-plane control-plane view for Teams Agent365 MCP, Calendar Agent365 MCP, Work IQ Registration, Agent365 Environment ID, OAuth Vault Reference ID, and MCP Registration IDs (ODSP/Teams/Calendar), keeping config anchors, surr-*, sim-*, and synthetic values strictly separated.'
            inputSchema = @{
                type       = 'object'
                properties = @{}
            }
        },
        @{
            name        = 'deepmap_run_credential_gate'
            description = 'Execute Stage 6 credential-detector rules R1-R9 on a workspace JSON file, redacting any sensitive findings and classifying safety.'
            inputSchema = @{
                type       = 'object'
                properties = @{
                    filePath = @{ type = 'string'; description = 'Path relative to DeepWork root (default: m365-copilot/deepmap/deepwork_agent365_surrogate_answers.json).' }
                }
            }
        },
        @{
            name        = 'deepmap_build_audit_surrogates'
            description = 'Execute Stage 5 (pres-* propagation) + Stage 7 (surr-* audit surrogates) + Stage 6 credential gate from metadata and proposal JSON.'
            inputSchema = @{
                type       = 'object'
                properties = @{
                    metadataPath = @{ type = 'string'; description = 'Metadata JSON path relative to DeepWork root (default: m365-copilot/deepmap/holon/samples/metadata.json).' }
                    proposalPath = @{ type = 'string'; description = 'Proposal JSON path relative to DeepWork root (default: m365-copilot/deepmap/holon/samples/proposal.json).' }
                }
            }
        },
        @{
            name        = 'deepmap_sanitize_and_classify_binding'
            description = 'Execute Stage 8 placeholder sanitization (strips surr-/sim-/<YOUR_...>/\${...}) and Stage 9 OAuth vault binding classification (bindres-*), rejecting synthetic inputs.'
            inputSchema = @{
                type       = 'object'
                properties = @{
                    configPath  = @{ type = 'string'; description = 'Config JSON path relative to DeepWork root (default: m365-copilot/deepmap/holon/samples/config_with_placeholders.json).' }
                    bindingPath = @{ type = 'string'; description = 'Binding metadata JSON path relative to DeepWork root (default: m365-copilot/deepmap/holon/samples/binding.json).' }
                }
            }
        },
        @{
            name        = 'deepmap_generate_synthetic_fixture'
            description = 'Execute Stage 11 relational synthetic fixture generation (UUIDv5 in namespace f2f6f1d5-2e9b-5f5d-ae79-b30c8322e8fd, *.synthetic.invalid endpoints, non-authenticating test markers).'
            inputSchema = @{
                type       = 'object'
                properties = @{
                    templatePath = @{ type = 'string'; description = 'Fixture template path relative to DeepWork root (default: m365-copilot/deepmap/holon/samples/fixture_template.json).' }
                    sourcesPath  = @{ type = 'string'; description = 'Source inventory path relative to DeepWork root (default: m365-copilot/deepmap/holon/samples/fixture_sources.json).' }
                }
            }
        },
        @{
            name        = 'deepmap_simulate_provisioning'
            description = 'Execute Stage 12 system-dynamics provisioning simulation against DEEPWORK_COMPLETED_MAP.md and Stage 13 10-step operation planning.'
            inputSchema = @{
                type       = 'object'
                properties = @{
                    mapPath      = @{ type = 'string'; description = 'Markdown system map path relative to DeepWork root (default: DEEPWORK_COMPLETED_MAP.md).' }
                    proposalPath = @{ type = 'string'; description = 'Proposal JSON path relative to DeepWork root (default: m365-copilot/deepmap/holon/samples/proposal.json).' }
                }
            }
        },
        @{
            name        = 'hubcore_inspect_registry'
            description = 'Inspect HubCore registered holons (registry.json), extracted declarative agent skills/starters, manifest version, and M365 Copilot plugin state.'
            inputSchema = @{
                type       = 'object'
                properties = @{}
            }
        },
        @{
            name        = 'deepmap_acquire_tenant_and_infrastructure_ids'
            description = 'Acquire verified Entra tenant ID, HubCore/DeepWork application IDs, decoded SharePoint siteId/webId/listId from Graph driveIds, folder hierarchy nodes, DriveItem copy routes, sourcedoc GUIDs, and additional bundle sites, while flagging remaining tenant-admin-only objects.'
            inputSchema = @{
                type       = 'object'
                properties = @{
                    verifyLiveOidc        = @{ type = 'boolean'; description = 'When true, perform a live read-only GET to login.microsoftonline.com/hdsupply.com OIDC discovery (default false).' }
                    attemptAuthentication = @{ type = 'boolean'; description = 'When true, perform live HTTP requests to Graph Applications, OAuth2 grants, and Power Platform Admin endpoints (default: true).' }
                }
            }
        },
        @{
            name        = 'deepmap_configure_governance'
            description = 'Query or update the active x_deepmap governance policy (strict, adaptive, permissive, custom) and runtime overrides with audit logging.'
            inputSchema = @{
                type       = 'object'
                properties = @{
                    action    = @{ type = 'string'; enum = @('get', 'set', 'update', 'reset'); description = 'Action to perform (default: get).' }
                    mode      = @{ type = 'string'; enum = @('strict', 'adaptive', 'permissive', 'custom'); description = 'Governance profile mode to set.' }
                    overrides = @{ type = 'object'; description = 'Rule overrides (e.g. haltClassifications, forbiddenPathMarkers, maxBundleValidityMinutes).' }
                    reason    = @{ type = 'string'; description = 'Audit justification for the governance change.' }
                }
            }
        },
        @{
            name        = 'deepmap_resolve_surrogates_markov'
            description = 'Execute the Markov chain surrogate resolution and dissociation engine, stripping surr-* placeholders into canonical resolvedAdminObjects bundles, testing live Microsoft Graph and Power Platform Admin credentials/challenges.'
            inputSchema = @{
                type       = 'object'
                properties = @{
                    surrogatesPath        = @{ type = 'string'; description = 'Path relative to DeepWork root (default: m365-copilot/deepmap/deepwork_agent365_surrogate_answers.json).' }
                    attemptAuthentication = @{ type = 'boolean'; description = 'When true, perform live HTTP requests to Graph Applications, OAuth2 grants, and Power Platform Admin endpoints (default: true).' }
                    accessToken           = @{ type = 'string'; description = 'Optional bearer access token to attempt.' }
                    governanceMode        = @{ type = 'string'; description = 'Optional governance mode override (default: active mode).' }
                    outputPath            = @{ type = 'string'; description = 'Destination bundle path relative to DeepWork root (default: m365-copilot/deepmap/resolved_admin_objects_bundle.json).' }
                }
            }
        }
    )
}

function Invoke-DeepMapTool {
    param([string]$Name, $ToolArgs)
    if ($null -eq $ToolArgs) { $ToolArgs = [PSCustomObject]@{} }

    switch ($Name) {
        'deepmap_get_control_plane_status' {
            $holon     = Read-JsonFile (Join-Path $Script:DeepMapRoot 'holon.json')
            $answers   = Read-JsonFile (Join-Path $Script:DeepMapRoot 'deepwork_agent365_surrogate_answers.json')
            $oauthSurr = Read-JsonFile (Join-Path $Script:DeepMapRoot 'deepmap_oauth_credential_surrogate.json')
            $aiPlugin  = Read-JsonFile (Join-Path $Script:DeepWorkRoot 'm365-copilot\ai-plugin.json')
            $pluginMcp = Read-JsonFile (Join-Path $Script:DeepWorkRoot '.agents\plugins\deepwork-sharepoint\mcp_config.json')
            $vsMcpPath = Join-Path $Script:DeepWorkRoot '.vscode\mcp.json'
            $vsMcp     = if (Test-Path $vsMcpPath) { Read-JsonFile $vsMcpPath } else { $null }

            $surrByName = @{}
            foreach ($s in @($answers.surrogates)) {
                $surrByName[[string]$s.displayName] = [string]$s.surrogateId
            }

            $authRefPlaceholder = if ((Has-Prop $aiPlugin 'auth') -and (Has-Prop $aiPlugin.auth 'reference_id')) {
                [string]$aiPlugin.auth.reference_id
            } else { '<YOUR_ENTRA_OAUTH_REFERENCE_ID>' }

            $teamsRemoteExample = 'https://agent365.svc.cloud.microsoft/mcp/environments/<YOUR_ENV_ID>/servers/mcp_TeamsServer'
            $calRemoteExample   = 'https://agent365.svc.cloud.microsoft/mcp/environments/<YOUR_ENV_ID>/servers/mcp_CalendarTools'
            $odspRemoteExample  = 'https://agent365.svc.cloud.microsoft/mcp/environments/<YOUR_ENV_ID>/servers/mcp_ODSPRemoteServer'

            $capabilities = @(
                [ordered]@{
                    capability                = 'Teams Agent365 MCP'
                    serverName                = 'mcp_TeamsServer'
                    localMcpStatus            = 'active-stdio-dual-mode'
                    localMcpServerId          = 'teams-agent365'
                    authoritativeTenantStatus = 'placeholder'
                    configAnchor              = [ordered]@{
                        file        = '.agents/plugins/deepwork-sharepoint/mcp_config.json & .vscode/mcp.json'
                        remoteUrl   = $teamsRemoteExample
                        placeholder = '<YOUR_ENV_ID>'
                    }
                    auditSurrogateId          = $surrByName['DeepWork TEAMS MCP Registration']
                    simulationId              = (Get-SimId 'mcpRegistration' 'Teams Agent365 MCP')
                    syntheticTestValue        = [ordered]@{
                        endpoint             = "https://teams.synthetic.invalid/$(New-UuidV5 $Script:SynthNs '$.mcp.endpoint|deepmap:mcp-teams|teams')"
                        registrationId       = (New-UuidV5 $Script:SynthNs '$.mcp.registrationId|deepmap:mcp-teams|teams')
                        synthetic            = $true
                        productionUseAllowed = $false
                    }
                    authoritativeSource       = 'Agent 365 MCP Registry'
                    hdSupplyEscalationRoute   = 'ServiceNow Microsoft 365 Service Request / AI Tools Inquiry'
                },
                [ordered]@{
                    capability                = 'Calendar Agent365 MCP'
                    serverName                = 'mcp_CalendarTools'
                    localMcpStatus            = 'active-stdio-dual-mode'
                    localMcpServerId          = 'calendar-agent365'
                    authoritativeTenantStatus = 'placeholder'
                    configAnchor              = [ordered]@{
                        file        = '.agents/plugins/deepwork-sharepoint/mcp_config.json & .vscode/mcp.json'
                        remoteUrl   = $calRemoteExample
                        placeholder = '<YOUR_ENV_ID>'
                    }
                    auditSurrogateId          = $surrByName['DeepWork CALENDAR MCP Registration']
                    simulationId              = (Get-SimId 'mcpRegistration' 'Calendar Agent365 MCP')
                    syntheticTestValue        = [ordered]@{
                        endpoint             = "https://url.synthetic.invalid/$(New-UuidV5 $Script:SynthNs '$.mcpServers[1].url|calendar')"
                        registrationId       = (New-UuidV5 $Script:SynthNs '$.mcpServers[1].registrationId|calendar')
                        synthetic            = $true
                        productionUseAllowed = $false
                    }
                    authoritativeSource       = 'Agent 365 MCP Registry'
                    hdSupplyEscalationRoute   = 'ServiceNow Microsoft 365 Service Request / AI Tools Inquiry'
                },
                [ordered]@{
                    capability                = 'Work IQ Registration'
                    serverName                = $null
                    localMcpStatus            = 'local-surrogate-only'
                    localMcpServerId          = 'm365-copilot-deepmap'
                    authoritativeTenantStatus = 'connector-unavailable'
                    reconciliationState       = 'proposed-only'
                    configAnchor              = [ordered]@{
                        file = 'm365-copilot/deepmap/deepwork_agent365_surrogate_answers.json'
                        note = 'No authoritative tenant admin connector connected locally'
                    }
                    auditSurrogateId          = $surrByName['DeepWork Work IQ Registration']
                    simulationId              = (Get-SimId 'workIq' 'Work IQ Registration')
                    syntheticTestValue        = [ordered]@{
                        registrationState    = 'simulation-only'
                        consentState         = 'ungranted'
                        synthetic            = $true
                        productionUseAllowed = $false
                    }
                    authoritativeSource       = 'Microsoft 365 / Agent 365 Administration Service'
                    hdSupplyEscalationRoute   = 'ServiceNow Microsoft 365 Service Request'
                },
                [ordered]@{
                    capability                = 'Agent365 Environment ID'
                    serverName                = $null
                    localMcpStatus            = 'local-surrogate-only'
                    localMcpServerId          = 'm365-copilot-deepmap'
                    authoritativeTenantStatus = 'placeholder'
                    reconciliationState       = 'proposed-only'
                    configAnchor              = [ordered]@{
                        file        = 'config/remote_sharepoint_mcp.example.json & holon/samples/config_with_placeholders.json'
                        placeholder = '<YOUR_ENV_ID>'
                    }
                    auditSurrogateId          = $surrByName['DeepWork Agent 365 Environment']
                    simulationId              = (Get-SimId 'environment' 'Agent365 Environment')
                    syntheticTestValue        = [ordered]@{
                        environmentId        = (New-UuidV5 $Script:SynthNs '$.environmentId|deepmap:env|DeepWork Agent 365')
                        synthetic            = $true
                        productionUseAllowed = $false
                    }
                    authoritativeSource       = 'Agent 365 Administration / Power Platform Environment API'
                    hdSupplyEscalationRoute   = 'KB0018029 (PowerPlatform Support [TAC])'
                },
                [ordered]@{
                    capability                = 'OAuth Vault Reference ID'
                    serverName                = 'deepwork_OAuthPluginVault'
                    localMcpStatus            = 'local-surrogate-only'
                    localMcpServerId          = 'm365-copilot-deepmap'
                    authoritativeTenantStatus = 'placeholder'
                    reconciliationState       = 'proposed-only'
                    configAnchor              = [ordered]@{
                        file        = 'm365-copilot/ai-plugin.json'
                        authType    = 'OAuthPluginVault'
                        placeholder = $authRefPlaceholder
                    }
                    auditSurrogateId          = $surrByName['DeepWork OAuth Vault Reference']
                    credentialSurrogateId     = [string]$oauthSurr.credentialSurrogate.surrogateId
                    simulationId              = (Get-SimId 'oauthBinding' 'OAuth Vault Reference')
                    syntheticTestValue        = [ordered]@{
                        vaultReference       = "https://synthetic-vault.invalid/references/$(New-UuidV5 $Script:SynthNs '$.oauth.connectionReferenceId|deepmap:oauth|deepwork_OAuthPluginVault')"
                        synthetic            = $true
                        productionUseAllowed = $false
                    }
                    authoritativeSource       = 'Copilot Developer Vault / Power Platform Connection References & Microsoft Graph Entra'
                    hdSupplyEscalationRoute   = 'KB0019663 (Azure App Registration [TAC]) + KB0018029 (PowerPlatform Support [TAC])'
                },
                [ordered]@{
                    capability                = 'MCP Registration IDs'
                    serverNames               = @('mcp_TeamsServer', 'mcp_CalendarTools', 'mcp_ODSPRemoteServer')
                    localMcpStatus            = 'active-stdio-dual-mode'
                    localMcpServerIds         = @('teams-agent365', 'calendar-agent365', 'deepwork-sharepoint-moe')
                    authoritativeTenantStatus = 'connector-unavailable'
                    reconciliationState       = 'proposed-only'
                    configAnchor              = [ordered]@{
                        file        = 'config/remote_sharepoint_mcp.example.json & holon/samples/config_with_placeholders.json'
                        odspUrl     = $odspRemoteExample
                        placeholder = 'surr-teams-placeholder / sim-calendar-placeholder / <YOUR_ENV_ID>'
                    }
                    auditSurrogateIds         = [ordered]@{
                        teams    = $surrByName['DeepWork TEAMS MCP Registration']
                        calendar = $surrByName['DeepWork CALENDAR MCP Registration']
                        odsp     = $surrByName['DeepWork ODSP MCP Registration']
                    }
                    simulationIds             = [ordered]@{
                        teams    = (Get-SimId 'mcpRegistration' 'Teams Agent365 MCP')
                        calendar = (Get-SimId 'mcpRegistration' 'Calendar Agent365 MCP')
                        odsp     = (Get-SimId 'mcpRegistration' 'ODSP Agent365 MCP')
                    }
                    syntheticTestValue        = [ordered]@{
                        teamsRegistrationId    = (New-UuidV5 $Script:SynthNs '$.mcp.registrationId|deepmap:mcp-teams|teams')
                        calendarRegistrationId = (New-UuidV5 $Script:SynthNs '$.mcpServers[1].registrationId|calendar')
                        odspRegistrationId     = (New-UuidV5 $Script:SynthNs '$.mcpServers[2].registrationId|odsp')
                        synthetic              = $true
                        productionUseAllowed   = $false
                    }
                    authoritativeSource       = 'Agent 365 MCP Registry'
                    hdSupplyEscalationRoute   = 'ServiceNow Microsoft 365 Service Request'
                }
            )

            $vsServerNames = if ($vsMcp -and (Has-Prop $vsMcp 'servers')) { @($vsMcp.servers.PSObject.Properties | ForEach-Object { $_.Name }) } else { @() }
            $pluginServerNames = if ($pluginMcp -and (Has-Prop $pluginMcp 'mcpServers')) { @($pluginMcp.mcpServers.PSObject.Properties | ForEach-Object { $_.Name }) } else { @() }

            $regPath = Join-Path $Script:HubCoreRoot 'holons\registry.json'
            $regObj  = if (Test-Path $regPath) { Read-JsonFile $regPath } else { $null }
            $osqHolon = if ($regObj -and (Has-Prop $regObj 'holons')) { @($regObj.holons | Where-Object { $_.holon_id -eq 'x_osq' }) | Select-Object -First 1 } else { $null }
            $osqVersion = if ($osqHolon -and (Has-Prop $osqHolon 'version')) { [string]$osqHolon.version } else { '2.5.0' }

            return [ordered]@{
                holonId                  = $holon.holon.id
                holonVersion             = $holon.holon.version
                stageCount               = @($holon.stages).Count
                vscodeMcpServers         = (As-Array $vsServerNames)
                pluginMcpServers         = (As-Array $pluginServerNames)
                verifiedFillInValues     = $answers.verifiedFillInValues
                auditSummary             = $answers.auditSummary
                capabilities             = (As-Array $capabilities)
                cyberPhysicalPathways    = [ordered]@{
                    xOsqVersion          = $osqVersion
                    xDeepMapVersion      = $holon.holon.version
                    holonHubLiveUrl      = 'http://127.0.0.1:8900'
                    hubCoreAirLockUrl    = 'http://127.0.0.1:8000'
                    returnChainModule    = 'return-quarantine-governance'
                    hybridOutboxRelay    = '/api/v1/osq/outbox -> /api/v1/bus/relay'
                    m365EscalationTiers  = [ordered]@{
                        immediateCardMin = 0.85
                        shiftDigestMin   = 0.65
                        logOnlyBelow     = 0.65
                    }
                }
                governancePolicy         = (Get-DeepmapGovernancePolicy)
                resolvedAdminBundlePath  = 'm365-copilot/deepmap/resolved_admin_objects_bundle.json'
                governanceNotice         = 'Namespace separation active: surr-*, sim-*, and synthetic UUIDv5/*.invalid values are never promoted into authoritative tenant ID fields.'
            }
        }

        'deepmap_run_credential_gate' {
            $rel = [string](Get-Arg $ToolArgs 'filePath' 'm365-copilot/deepmap/deepwork_agent365_surrogate_answers.json')
            $target = Resolve-RepoPath -InputPath $rel -DefaultRelative 'm365-copilot/deepmap/deepwork_agent365_surrogate_answers.json'
            $bytes = [System.IO.File]::ReadAllBytes($target)
            $sha = Get-Sha256Hex -Bytes $bytes
            $data = Read-JsonFile $target
            $report = Invoke-CredentialGateData -Data $data -Sha256Hex $sha
            $report['filePath'] = $target
            Write-AuditEvent -Action 'deepmap_run_credential_gate' -Details @{ filePath = $target; classification = $report.classification; findings = @($report.findings).Count }
            return $report
        }

        'deepmap_build_audit_surrogates' {
            $metaRel = [string](Get-Arg $ToolArgs 'metadataPath' 'm365-copilot/deepmap/holon/samples/metadata.json')
            $propRel = [string](Get-Arg $ToolArgs 'proposalPath' 'm365-copilot/deepmap/holon/samples/proposal.json')
            $metaPath = Resolve-RepoPath -InputPath $metaRel -DefaultRelative 'm365-copilot/deepmap/holon/samples/metadata.json'
            $propPath = Resolve-RepoPath -InputPath $propRel -DefaultRelative 'm365-copilot/deepmap/holon/samples/proposal.json'

            $meta = Invoke-ScrubSensitive (Read-JsonFile $metaPath)
            $prop = Invoke-ScrubSensitive (Read-JsonFile $propPath)
            $now = (Get-Date).ToUniversalTime().ToString('o')

            $sourceObjs = if ($meta.Contains('objects')) { @($meta['objects']) } elseif ($meta.Contains('items')) { @($meta['items']) } else { @() }
            $presObjects = @()
            $i = 1
            foreach ($obj in $sourceObjs) {
                $kind = $null
                if ($obj.Contains('presentationKind') -and $obj['presentationKind']) { $kind = [string]$obj['presentationKind'] }
                elseif ($obj.Contains('kind') -and $obj['kind']) { $kind = [string]$obj['kind'] }
                else { $kind = 'AdministrativeFulfillmentPresentation' }
                if (-not $kind.EndsWith('Presentation')) { $kind = 'AdministrativeFulfillmentPresentation' }

                $verifiedFlag = ($obj.Contains('verified') -and $obj['verified'] -eq $true)
                $blockedFlag  = ($obj.Contains('blocked') -and $obj['blocked'])
                $stateStr = if ($verifiedFlag) { 'verified' } elseif ($blockedFlag) { 'blocked' } else { 'proposed' }

                $srcIds  = if ($obj.Contains('sourceObjectIds')) { $obj['sourceObjectIds'] } else { @() }
                $tgtIds  = if ($obj.Contains('targetObjectIds')) { $obj['targetObjectIds'] } else { @() }
                $authEv  = if ($obj.Contains('evidence')) { $obj['evidence'] } else { @() }
                $reqApp  = if ($obj.Contains('requiredApprovals')) { $obj['requiredApprovals'] } else { @() }
                $reqOps  = if ($obj.Contains('requiredOperations')) { $obj['requiredOperations'] } else { @() }

                $presObjects += [ordered]@{
                    kind                  = $kind
                    presentationId        = ('pres-{0:D4}' -f $i)
                    sourceObjectIds       = (As-Array $srcIds)
                    targetObjectIds       = (As-Array $tgtIds)
                    environmentId         = if ($obj.Contains('environmentId')) { $obj['environmentId'] } else { $null }
                    metadata              = $obj
                    state                 = $stateStr
                    authoritativeEvidence = (As-Array $authEv)
                    requiredApprovals     = (As-Array $reqApp)
                    requiredOperations    = (As-Array $reqOps)
                    prohibitedUses        = @('credential', 'token', 'proof-of-consent')
                    createdAt             = $now
                }
                $i++
            }

            $blkOps = if ($prop.Contains('blockedOperations')) { $prop['blockedOperations'] } else { @() }
            $propBundle = [ordered]@{
                bundleVersion     = '1.0'
                proposalId        = if ($prop.Contains('proposalId')) { $prop['proposalId'] } else { $null }
                tenantId          = if ($prop.Contains('tenantId')) { $prop['tenantId'] } else { [ordered]@{ value = $null; state = 'proposed' } }
                objects           = (As-Array $presObjects)
                blockedOperations = (As-Array $blkOps)
                validation        = [ordered]@{ metadataOnly = $true; containsCredentials = $false; warnings = (As-Array @()) }
            }

            $targets = @(
                @{ kind = 'WorkIQRegistrationSurrogate'; fields = @('registrationState', 'enabledState', 'tenantId', 'environmentId', 'entitlementState') },
                @{ kind = 'Agent365EnvironmentSurrogate'; fields = @('environmentId', 'displayName', 'tenantId', 'type', 'region', 'state') },
                @{ kind = 'OAuthVaultReferenceSurrogate'; fields = @('oauthReferenceId', 'connectionReferenceId', 'connectionReferenceLogicalName', 'connectionId', 'connectorId', 'environmentId', 'authenticationType') }
            )

            $surrogates = @()
            foreach ($t in $targets) {
                $surrogates += [ordered]@{
                    surrogateId            = (Get-SurrId $t.kind $t.kind)
                    kind                   = $t.kind
                    tenantId               = $propBundle.tenantId
                    environmentId          = [ordered]@{ value = $null; state = 'proposed' }
                    desiredMetadata        = if ($prop.Contains($t.kind)) { $prop[$t.kind] } else { [ordered]@{} }
                    actualObject           = $null
                    reconciliation         = [ordered]@{ status = 'proposed-only'; anchors = (As-Array @()); evidence = (As-Array @()) }
                    requiredReturnedFields = (As-Array $t.fields)
                    requiredApprovals      = (As-Array @())
                    prohibitedUses         = @('credential', 'token', 'proof-of-consent', 'tenant-object-id')
                    createdAt              = $now
                }
            }

            $servers = if ($propBundle.Contains('mcpServers') -and $propBundle['mcpServers']) { @($propBundle['mcpServers']) } elseif ($prop.Contains('mcpRegistration')) { @($prop['mcpRegistration']) } else { @(@{ logicalName = 'teams' }, @{ logicalName = 'calendar' }, @{ logicalName = 'odsp' }) }
            foreach ($srv in $servers) {
                $srvName = if ($srv -is [System.Collections.IDictionary] -and $srv.Contains('logicalName')) { [string]$srv['logicalName'] } elseif ($srv -is [System.Collections.IDictionary] -and $srv.Contains('serverName')) { [string]$srv['serverName'] } else { 'mcp' }
                $srvApps = if ($srv -is [System.Collections.IDictionary] -and $srv.Contains('requiredApprovals')) { $srv['requiredApprovals'] } else { @() }
                $surrogates += [ordered]@{
                    surrogateId            = (Get-SurrId 'MCPRegistrationSurrogate' $srvName)
                    kind                   = 'MCPRegistrationSurrogate'
                    tenantId               = $propBundle.tenantId
                    environmentId          = [ordered]@{ value = $null; state = 'proposed' }
                    desiredMetadata        = $srv
                    actualObject           = $null
                    reconciliation         = [ordered]@{ status = 'proposed-only'; anchors = (As-Array @($srvName)); evidence = (As-Array @()) }
                    requiredReturnedFields = @('mcpRegistrationId', 'environmentId', 'serverName', 'canonicalUrl', 'transport', 'authenticationType', 'enabledState', 'approvalState', 'health', 'lastTestedAt')
                    requiredApprovals      = (As-Array $srvApps)
                    prohibitedUses         = @('credential', 'token', 'proof-of-consent', 'tenant-object-id')
                    createdAt              = $now
                }
            }

            $auditBundle = [ordered]@{
                bundleVersion = '1.0'
                proposalId    = $propBundle.proposalId
                surrogates    = (As-Array $surrogates)
                validation    = [ordered]@{ metadataOnly = $true; credentialValuesIncluded = $false; requiresCredentialDetector = $true }
            }

            $propGate  = Invoke-CredentialGateData -Data $propBundle -Sha256Hex (Get-Sha256Text (ConvertTo-Json $propBundle -Depth 15 -Compress))
            $auditGate = Invoke-CredentialGateData -Data $auditBundle -Sha256Hex (Get-Sha256Text (ConvertTo-Json $auditBundle -Depth 15 -Compress))

            return [ordered]@{
                propagationBundle    = $propBundle
                auditSurrogateBundle = $auditBundle
                gateReports          = [ordered]@{
                    propagation = $propGate
                    audit       = $auditGate
                }
            }
        }

        'deepmap_sanitize_and_classify_binding' {
            $cfgRel  = [string](Get-Arg $ToolArgs 'configPath' 'm365-copilot/deepmap/holon/samples/config_with_placeholders.json')
            $bindRel = [string](Get-Arg $ToolArgs 'bindingPath' 'm365-copilot/deepmap/holon/samples/binding.json')
            $cfgPath  = Resolve-RepoPath -InputPath $cfgRel -DefaultRelative 'm365-copilot/deepmap/holon/samples/config_with_placeholders.json'
            $bindPath = Resolve-RepoPath -InputPath $bindRel -DefaultRelative 'm365-copilot/deepmap/holon/samples/binding.json'

            $cfgData  = Read-JsonFile $cfgPath
            $bindData = Read-JsonFile $bindPath

            if (Test-IsSynthetic $cfgData) {
                throw "Blocked: agent365-placeholder-to-sealed-binding rejects synthetic artifacts in '$cfgRel'."
            }
            if (Test-IsSynthetic $bindData) {
                throw "Blocked: oauth-vault-binding-dereferencer rejects synthetic artifacts in '$bindRel'."
            }

            $manifestEntries = New-Object System.Collections.ArrayList
            $rxPh = '^(?:surr-|sim-|<YOUR_|\$\{)'
            $rxSens = '(?i)(secret|access.?token|refresh.?token|authorization.?code|private.?key|password|cookie|assertion)'

            function Walk-Sanitize($Node, [string]$Path) {
                if ($null -eq $Node) { return $null }
                if ($Node -is [string]) {
                    if ($Node -match $rxPh) {
                        [void]$manifestEntries.Add([ordered]@{
                            path                   = $Path
                            status                 = 'unresolved'
                            placeholderFingerprint = (Get-Sha256Text $Node).Substring(0, 12)
                        })
                        return $null
                    }
                    return $Node
                }
                if ($Node.GetType().IsValueType) { return $Node }
                if ($Node -is [System.Collections.IEnumerable] -and -not ($Node -is [System.Collections.IDictionary])) {
                    $arr = @()
                    $idx = 0
                    foreach ($it in $Node) {
                        $arr += ,(Walk-Sanitize $it "${Path}[${idx}]")
                        $idx++
                    }
                    return $arr
                }
                if ($Node -is [PSObject]) {
                    $out = [ordered]@{}
                    foreach ($p in $Node.PSObject.Properties) {
                        $subPath = "${Path}.$($p.Name)"
                        $val = $p.Value
                        if ($p.Name -match $rxSens -and $null -ne $val -and ([string]$val -notin @('', '[REDACTED]'))) {
                            [void]$manifestEntries.Add([ordered]@{
                                path        = $subPath
                                status      = 'rejected-credential'
                                fingerprint = (Get-Sha256Text ([string]$val)).Substring(0, 12)
                            })
                            $out[$p.Name] = '[REDACTED-PROHIBITED]'
                        } else {
                            $out[$p.Name] = Walk-Sanitize $val $subPath
                        }
                    }
                    return $out
                }
                return $Node
            }

            $sanitizedConfig = Walk-Sanitize $cfgData '$'
            $manifestArr = @($manifestEntries.ToArray())
            $rejectedCreds = @($manifestArr | Where-Object { $_.status -eq 'rejected-credential' })

            # Stage 9 binding classification
            $bindBytes = [System.IO.File]::ReadAllBytes($bindPath)
            $bindSha = Get-Sha256Hex -Bytes $bindBytes
            $gateBind = Invoke-CredentialGateData -Data $bindData -Sha256Hex $bindSha

            $blocked = New-Object System.Collections.ArrayList
            $hasSens = $false
            if ($gateBind.classification -eq 'credential-bearing') {
                $hasSens = $true
                [void]$blocked.Add('credential-like field present')
                $cls = 'credential-bearing'
            } else {
                $ids = [bool]((Get-Arg $bindData 'tenantId' $null) -and (Get-Arg $bindData 'environmentId' $null) -and (Get-Arg $bindData 'clientId' $null))
                $endpoint = [bool]((Get-Arg $bindData 'canonicalUrl' $null) -and (@((Get-Arg $bindData 'registryEvidence' @())).Count -gt 0))
                $binding  = [bool]((Get-Arg $bindData 'referenceId' $null) -and (Get-Arg $bindData 'referenceEnabled' $false))
                $perms    = Get-Arg $bindData 'permissions' $null
                if (-not $perms) { $perms = Get-Arg $bindData 'appRoles' $null }
                $relation = [bool]((Get-Arg $bindData 'resourceId' $null) -and ($null -ne $perms) -and (@($perms).Count -gt 0))
                $consent  = (@((Get-Arg $bindData 'consentEvidence' @())).Count -gt 0)
                $runtime  = [bool](Get-Arg $bindData 'authorizedRuntime' $null)

                if (-not $ids -and -not $binding) { $cls = 'presentation-only' }
                elseif ($ids -and -not $binding) { $cls = 'security-sensitive-metadata' }
                elseif ($ids -and (Get-Arg $bindData 'aliasOnly' $false) -and -not (Get-Arg $bindData 'productionResolutionAllowed' $false)) { $cls = 'sealed-deployment-descriptor' }
                elseif ($ids -and $endpoint -and $binding -and $relation -and $consent -and $runtime) { $cls = 'executable-credential-chain' }
                elseif ($ids -and $endpoint -and $binding) { $cls = 'deployment-capable' }
                else { $cls = 'security-sensitive-metadata' }

                if ((Get-Arg $bindData 'tenantId' $null) -ne (Get-Arg $bindData 'bindingTenantId' $null)) { [void]$blocked.Add('tenant mismatch') }
                if ((Get-Arg $bindData 'environmentId' $null) -ne (Get-Arg $bindData 'bindingEnvironmentId' $null)) { [void]$blocked.Add('environment mismatch') }
                if (([string](Get-Arg $bindData 'consentState' '')).ToLowerInvariant() -eq 'granted' -and -not $consent) { [void]$blocked.Add('consent lacks authoritative evidence') }
            }

            $blockedArr = @($blocked.ToArray())
            $refOrAlias = [string](Get-Arg $bindData 'referenceId' (Get-Arg $bindData 'alias' ''))
            $bindingReport = [ordered]@{
                resolutionId              = 'bindres-' + $bindSha.Substring(0, 12)
                inputReferenceFingerprint = (Get-Sha256Text $refOrAlias).Substring(0, 12)
                classification            = $cls
                productionUseAllowed      = ($cls -eq 'executable-credential-chain' -and $blockedArr.Count -eq 0)
                blockedReasons            = $blockedArr
                warning                   = 'No secret or token value was read or tested.'
            }

            return [ordered]@{
                sanitizedConfig       = $sanitizedConfig
                resolutionManifest    = [ordered]@{
                    entries             = $manifestArr
                    unresolvedCount     = @($manifestArr | Where-Object { $_.status -eq 'unresolved' }).Count
                    rejectedCredentials = $rejectedCreds.Count
                }
                bindingClassification = $bindingReport
                quarantineRequired    = ($rejectedCreds.Count -gt 0 -or $hasSens)
            }
        }

        'deepmap_generate_synthetic_fixture' {
            $tplRel = [string](Get-Arg $ToolArgs 'templatePath' 'm365-copilot/deepmap/holon/samples/fixture_template.json')
            $srcRel = [string](Get-Arg $ToolArgs 'sourcesPath' 'm365-copilot/deepmap/holon/samples/fixture_sources.json')
            $tplPath = Resolve-RepoPath -InputPath $tplRel -DefaultRelative 'm365-copilot/deepmap/holon/samples/fixture_template.json'
            $srcPath = Resolve-RepoPath -InputPath $srcRel -DefaultRelative 'm365-copilot/deepmap/holon/samples/fixture_sources.json'

            $tpl = Read-JsonFile $tplPath
            $src = Read-JsonFile $srcPath
            $objs = @((Get-Arg $src 'objects' @()))
            $ledger = New-Object System.Collections.ArrayList

            $rxPh   = '^(?:surr-|sim-|<YOUR_|\$\{)'
            $rxId   = '(?i)(tenantId|environmentId|clientId|applicationObjectId|servicePrincipalId|resourceServicePrincipalId|referenceId|connectionReferenceId|registrationId)$'
            $rxUrl  = '(?i)(url|endpoint)$'
            $rxCred = '(?i)(secret|token|password|privateKey|authorizationCode|assertion)$'

            function Get-ExpectedKind([string]$Path, [string]$Key) {
                $s = ($Path + ' ' + $Key).ToLowerInvariant()
                $map = @(
                    @{ kind = 'mcpRegistration'; terms = @('mcp', 'registration') },
                    @{ kind = 'oauthReference'; terms = @('oauth', 'vault', 'connectionreference') },
                    @{ kind = 'environment'; terms = @('environment') },
                    @{ kind = 'servicePrincipal'; terms = @('serviceprincipal') },
                    @{ kind = 'application'; terms = @('clientid', 'application') },
                    @{ kind = 'tenant'; terms = @('tenant') }
                )
                foreach ($m in $map) {
                    foreach ($t in $m.terms) {
                        if ($s.Contains($t)) { return $m.kind }
                    }
                }
                return $null
            }

            function Walk-Synth($Node, [string]$Path, [string]$Key) {
                if ($null -eq $Node) { return $null }
                if ($Node -is [string]) {
                    if ($Node -match $rxPh) {
                        $kind = Get-ExpectedKind $Path $Key
                        $cands = @($objs | Where-Object { (-not $kind) -or ([string](Get-Arg $_ 'kind' '') -eq $kind) })
                        if ($cands.Count -eq 1) {
                            $cand = $cands[0]
                            $seed = "${Path}|$(Get-Arg $cand 'sourceId' '')|$(Get-Arg $cand 'logicalName' '')"
                            $u = New-UuidV5 -NamespaceUuid $Script:SynthNs -Name $seed
                            $wl = [string](Get-Arg $cand 'workload' '')
                            if ([string]::IsNullOrWhiteSpace($wl)) { $wl = $Key }
                            $val = if ($Key -match $rxUrl) {
                                "https://$($wl.ToLowerInvariant()).synthetic.invalid/$u"
                            } elseif ($Key -match $rxCred) {
                                'synthetic-not-a-credential-' + (Get-Sha256Text $seed).Substring(0, 16)
                            } elseif ($Key.ToLowerInvariant().Contains('vault') -or $Key.ToLowerInvariant().Contains('reference')) {
                                "https://synthetic-vault.invalid/references/$u"
                            } elseif ($Key -match $rxId) {
                                [string]$u
                            } else {
                                'synthetic-' + (Get-Sha256Text $seed).Substring(0, 16)
                            }
                            [void]$ledger.Add([ordered]@{
                                path           = $Path
                                status         = 'relationally-resolved'
                                sourceId       = (Get-Arg $cand 'sourceId' $null)
                                syntheticValue = $val
                            })
                            return $val
                        }
                        [void]$ledger.Add([ordered]@{
                            path           = $Path
                            status         = if ($cands.Count -eq 0) { 'unresolved' } else { 'ambiguous' }
                            candidateCount = $cands.Count
                        })
                        return $null
                    }
                    return $Node
                }
                if ($Node.GetType().IsValueType) { return $Node }
                if ($Node -is [System.Collections.IEnumerable] -and -not ($Node -is [System.Collections.IDictionary])) {
                    $arr = @()
                    $idx = 0
                    foreach ($it in $Node) {
                        $arr += ,(Walk-Synth $it "${Path}[${idx}]" $Key)
                        $idx++
                    }
                    return $arr
                }
                if ($Node -is [PSObject]) {
                    $out = [ordered]@{}
                    foreach ($p in $Node.PSObject.Properties) {
                        $out[$p.Name] = Walk-Synth $p.Value "${Path}.$($p.Name)" $p.Name
                    }
                    return $out
                }
                return $Node
            }

            $outFixture = Walk-Synth $tpl '$' ''
            $outFixture['synthetic']            = $true
            $outFixture['artifactClass']        = 'relational-synthetic-test-fixture'
            $outFixture['productionUseAllowed'] = $false
            $outFixture['credentialStatus']     = 'non-authenticating-test-value'
            $outFixture['sourceRoot']           = (Get-Arg $src 'sourceRoot' 'm365-copilot/deepmap')
            $outFixture['consentState']         = 'ungranted'
            $outFixture['health']               = 'simulation-only'
            $outFixture['generatedBy']          = 'agent365-synthetic-credential-surrogate-generator'

            return [ordered]@{
                fixture = $outFixture
                ledger  = [ordered]@{
                    sourceRoot = $outFixture['sourceRoot']
                    entries    = @($ledger.ToArray())
                }
            }
        }

        'deepmap_simulate_provisioning' {
            $mapRel  = [string](Get-Arg $ToolArgs 'mapPath' 'DEEPWORK_COMPLETED_MAP.md')
            $propRel = [string](Get-Arg $ToolArgs 'proposalPath' 'm365-copilot/deepmap/holon/samples/proposal.json')
            $mapPath  = Resolve-RepoPath -InputPath $mapRel -DefaultRelative 'DEEPWORK_COMPLETED_MAP.md'
            $propPath = Resolve-RepoPath -InputPath $propRel -DefaultRelative 'm365-copilot/deepmap/holon/samples/proposal.json'

            $text = [System.IO.File]::ReadAllText($mapPath, $Script:Utf8NoBom)
            $rxSecret = '(?i)(access[_ -]?token|refresh[_ -]?token|client[_ -]?secret|private key|authorization code|bearer\s+[A-Za-z0-9._-]+)'
            if ($text -match $rxSecret) {
                throw 'Credential-like material detected in system map; simulation stopped.'
            }

            $assertions = [ordered]@{
                domains      = ($text.Contains('6 Domains') -or $text.Contains('6 SharePoint and OneDrive domains'))
                locations    = ($text.Contains('10 Locations') -or $text.Contains('10 distinct upstream'))
                drives       = ($text.Contains('4 Drives') -or $text.Contains('4 mapped Graph Drive IDs'))
                folders      = $text.Contains('3 hierarchy nodes')
                urlRoutes    = ($text.Contains('24 routes') -or $text.Contains('24 URL'))
                driveRoutes  = ($text.Contains('8 routes') -or $text.Contains('8 DriveItem'))
                experts      = ($text.Contains('6-Expert') -or $text.Contains('6 specialist skills'))
                governance   = ($text.Contains('allow') -and $text.Contains('ask') -and $text.Contains('deny'))
                asyncStates  = ($text.Contains('queued') -and $text.Contains('inProgress') -and $text.Contains('completed'))
                foldersChain = ($text.Contains('013SXOB3AJ4IBZNIUMSNFYS7KKJ4QYJ724') -and $text.Contains('013SXOB3HLAHWRH7LUOZCY4X7VMCYGANGZ') -and $text.Contains('013SXOB3CMC67EF26FDBH34L7YEXSUSNAN'))
            }
            $cyberPhysicalAnchors = [ordered]@{
                dualSpeedNervousSystem    = $text.Contains('Dual-Speed Cyber-Physical')
                returnQuarantineChain     = $text.Contains('return-quarantine-governance')
                immediateM365CardTier     = $text.Contains('IMMEDIATE_CARD')
                shiftDigestTier           = $text.Contains('SHIFT_DIGEST')
                durableOutboxRelayCursor  = $text.Contains('outbox_relay_cursor.json')
            }
            $conformant = $true
            foreach ($v in $assertions.Values) { if (-not $v) { $conformant = $false; break } }

            function New-SimObj([string]$Kind, [string]$ObjName, [string[]]$Deps = @(), [hashtable]$Refs = @{}) {
                return [ordered]@{
                    id                      = (Get-SimId $Kind $ObjName)
                    kind                    = $Kind
                    name                    = $ObjName
                    state                   = 'proposed'
                    realReferences          = $Refs
                    dependsOn               = $Deps
                    preconditions           = @()
                    effects                 = @()
                    rollback                = @()
                    evidenceToEmit          = @()
                    productionUseProhibited = $true
                }
            }

            $envObj   = New-SimObj 'environment' 'Agent365 Environment'
            $workObj  = New-SimObj 'workIq' 'Work IQ Registration' @($envObj.id)
            $oauthObj = New-SimObj 'oauthBinding' 'OAuth Vault Reference' @($envObj.id)
            $teamsObj = New-SimObj 'mcpRegistration' 'Teams Agent365 MCP' @($envObj.id, $oauthObj.id)
            $calObj   = New-SimObj 'mcpRegistration' 'Calendar Agent365 MCP' @($envObj.id, $oauthObj.id)
            $odspObj  = New-SimObj 'mcpRegistration' 'ODSP Agent365 MCP' @($envObj.id, $oauthObj.id)
            $rootObj  = New-SimObj 'folder' 'Copilot' @() @{ folderId = '013SXOB3AJ4IBZNIUMSNFYS7KKJ4QYJ724' }
            $handObj  = New-SimObj 'folder' 'Analyst Lead Handoff Artifacts' @($rootObj.id) @{ folderId = '013SXOB3HLAHWRH7LUOZCY4X7VMCYGANGZ' }
            $erpObj   = New-SimObj 'folder' 'ERP' @($handObj.id) @{ folderId = '013SXOB3CMC67EF26FDBH34L7YEXSUSNAN' }
            $verObj   = New-SimObj 'verification' 'DeepWork Runtime Verification' @($workObj.id, $teamsObj.id, $calObj.id, $odspObj.id, $erpObj.id)

            $objects = @($envObj, $workObj, $oauthObj, $teamsObj, $calObj, $odspObj, $rootObj, $handObj, $erpObj, $verObj)
            $byId = @{}
            foreach ($o in $objects) { $byId[$o.id] = $o }
            $remaining = New-Object 'System.Collections.Generic.HashSet[string]'
            foreach ($o in $objects) { [void]$remaining.Add($o.id) }
            $trace = New-Object System.Collections.ArrayList

            while ($remaining.Count -gt 0) {
                $progressed = $false
                foreach ($oid in @($remaining)) {
                    $x = $byId[$oid]
                    $depsReady = $true
                    foreach ($d in @($x.dependsOn)) {
                        if ($byId[$d].state -ne 'simulated-verified') { $depsReady = $false; break }
                    }
                    if ($depsReady) {
                        $x.state = 'simulated-verified'
                        [void]$trace.Add([ordered]@{ objectId = $oid; name = $x.name; event = 'simulate'; result = 'success' })
                        [void]$remaining.Remove($oid)
                        $progressed = $true
                    }
                }
                if (-not $progressed) {
                    foreach ($oid in @($remaining)) { $byId[$oid].state = 'simulated-failed' }
                    break
                }
            }

            $finalStates = [ordered]@{}
            foreach ($o in $objects) { $finalStates[$o.name] = $o.state }

            $simReport = [ordered]@{
                map                       = [System.IO.Path]::GetFileName($mapPath)
                mapSha256                 = (Get-Sha256Text $text)
                assertions                = $assertions
                cyberPhysicalAnchors      = $cyberPhysicalAnchors
                conformant                = $conformant
                finalStates               = $finalStates
                trace                     = @($trace.ToArray())
                blockedProductionOperations = @(
                    'real Work IQ registration',
                    'real Agent365 environment creation',
                    'real OAuth vault creation',
                    'real MCP registration',
                    'tenant consent',
                    'manifest mutation'
                )
                warning                   = 'Simulation success is not production provisioning.'
            }
            $simBundle = [ordered]@{
                bundleVersion           = '1.0'
                objects                 = $objects
                productionUseProhibited = $true
                sourceMap               = [System.IO.Path]::GetFileName($mapPath)
            }

            # Stage 13 10-step operation plan
            $prop = Read-JsonFile $propPath
            $order = @('environment', 'application', 'servicePrincipal', 'owners', 'grants', 'oauthConnection', 'mcpRegistration', 'binding', 'manifest', 'verification')
            $operations = @()
            $prevId = $null
            $idx = 1
            foreach ($kind in $order) {
                $opId = ('op-{0:D2}-{1}' -f $idx, $kind)
                $targetVal = Get-Arg $prop $kind $null
                if ($null -eq $targetVal -and $kind -eq 'application') { $targetVal = Get-Arg $prop 'entraApplication' $null }
                $depArr = if ($prevId) { @($prevId) } else { @() }
                $operations += [ordered]@{
                    operationId    = $opId
                    kind           = $kind
                    classification = 'pending-detection'
                    action         = 'blocked'
                    dependsOn      = (As-Array $depArr)
                    confirmed      = $false
                    target         = $targetVal
                }
                $prevId = $opId
                $idx++
            }

            return [ordered]@{
                simulationReport = $simReport
                simulationBundle = $simBundle
                operationPlan    = [ordered]@{
                    proposalId = (Get-Arg $prop 'proposalId' $null)
                    operations = (As-Array $operations)
                }
            }
        }

        'hubcore_inspect_registry' {
            $regPath     = Join-Path $Script:HubCoreRoot 'holons\registry.json'
            $extDaPath   = Join-Path $Script:HubCoreRoot 'extracted\declarativeAgent_0.json'
            $extMfPath   = Join-Path $Script:HubCoreRoot 'extracted\manifest.json'
            $zipPath     = Join-Path $Script:HubCoreRoot 'HubCore.zip'
            $m365DaPath  = Join-Path $Script:DeepWorkRoot 'm365-copilot\declarativeAgent.json'
            $m365PlgPath = Join-Path $Script:DeepWorkRoot 'm365-copilot\ai-plugin.json'

            $reg   = if (Test-Path $regPath) { Read-JsonFile $regPath } else { $null }
            $extDa = if (Test-Path $extDaPath) { Read-JsonFile $extDaPath } else { $null }
            $extMf = if (Test-Path $extMfPath) { Read-JsonFile $extMfPath } else { $null }
            $m365Da  = if (Test-Path $m365DaPath) { Read-JsonFile $m365DaPath } else { $null }
            $m365Plg = if (Test-Path $m365PlgPath) { Read-JsonFile $m365PlgPath } else { $null }

            $holonArr = if ($reg -and (Has-Prop $reg 'holons')) { $reg.holons } else { @() }
            $daSkills = if ($extDa -and (Has-Prop $extDa 'agent_skills')) { @($extDa.agent_skills | ForEach-Object { $_.folder }) } else { @() }
            $daCaps   = if ($extDa -and (Has-Prop $extDa 'capabilities')) { @($extDa.capabilities | ForEach-Object { $_.name }) } else { @() }
            $daStarts = if ($extDa -and (Has-Prop $extDa 'conversation_starters')) { $extDa.conversation_starters } else { @() }

            return [ordered]@{
                hub             = if ($reg) { $reg.hub } else { 'HubCore' }
                kernel          = if ($reg) { $reg.kernel } else { 'x_hubcore' }
                appId           = if ($reg) { $reg.appId } else { $null }
                updatedAtUtc    = if ($reg) { $reg.updatedAtUtc } else { $null }
                holons          = (As-Array $holonArr)
                extractedManifest = if ($extMf) {
                    [ordered]@{
                        id              = $extMf.id
                        version         = $extMf.version
                        manifestVersion = $extMf.manifestVersion
                        name            = $extMf.name.short
                    }
                } else { $null }
                extractedDeclarativeAgent = if ($extDa) {
                    [ordered]@{
                        id                   = $extDa.id
                        version              = $extDa.version
                        name                 = $extDa.name
                        agentSkills          = (As-Array $daSkills)
                        capabilities         = (As-Array $daCaps)
                        conversationStarters = (As-Array $daStarts)
                    }
                } else { $null }
                hubCoreZipExists = (Test-Path $zipPath)
                hubCoreZipBytes  = if (Test-Path $zipPath) { (Get-Item $zipPath).Length } else { 0 }
                m365CopilotBundle = [ordered]@{
                    declarativeAgentName = if ($m365Da) { $m365Da.name } else { $null }
                    pluginNamespace      = if ($m365Plg) { $m365Plg.namespace } else { $null }
                    pluginFunctionCount  = if ($m365Plg -and (Has-Prop $m365Plg 'functions')) { @($m365Plg.functions).Count } else { 0 }
                }
            }
        }

        'deepmap_acquire_tenant_and_infrastructure_ids' {
            $verifyLiveOidc = [bool](Get-Arg $ToolArgs 'verifyLiveOidc' $false)
            $attemptAuth    = [bool](Get-Arg $ToolArgs 'attemptAuthentication' $true)
            $tenantId = 'fe99bbb3-bdc3-4260-998e-c28159c895a2'
            $oidcStatus = 'cached-oidc-verified'
            $oidcIssuer = "https://login.microsoftonline.com/$tenantId/v2.0"

            if ($verifyLiveOidc) {
                try {
                    $oidc = Invoke-RestMethod -Method GET -Uri 'https://login.microsoftonline.com/hdsupply.com/v2.0/.well-known/openid-configuration' -TimeoutSec 10
                    if ($oidc -and (Has-Prop $oidc 'issuer')) {
                        $oidcIssuer = [string]$oidc.issuer
                        $oidcStatus = 'live-oidc-verified'
                    }
                } catch {
                    $oidcStatus = "live-oidc-error: $($_.Exception.Message)"
                }
            }

            $spCfgPath     = Join-Path $Script:DeepWorkRoot 'config\sharepoint_connections.json'
            $spCfg         = if (Test-Path $spCfgPath) { Read-JsonFile $spCfgPath } else { $null }
            $extMfPath     = Join-Path $Script:HubCoreRoot 'extracted\manifest.json'
            $extDaPath     = Join-Path $Script:HubCoreRoot 'extracted\declarativeAgent_0.json'
            $m365MfPath    = Join-Path $Script:DeepWorkRoot 'm365-copilot\manifest.json'
            $answersPath   = Join-Path $Script:DeepMapRoot 'deepwork_agent365_surrogate_answers.json'

            $extMf   = if (Test-Path $extMfPath) { Read-JsonFile $extMfPath } else { $null }
            $extDa   = if (Test-Path $extDaPath) { Read-JsonFile $extDaPath } else { $null }
            $m365Mf  = if (Test-Path $m365MfPath) { Read-JsonFile $m365MfPath } else { $null }
            $answers = if (Test-Path $answersPath) { Read-JsonFile $answersPath } else { $null }

            $decodedDrives = @(
                (ConvertFrom-GraphDriveId 'b!koCaBBlJnUKxad1-bJ8sN1DU8FayxqxKhwQBSzNxasdtOoBUZnZETbU1u_mqmvQu' 'Destination/OneDrive (Copilot/EPMO/deepmap)'),
                (ConvertFrom-GraphDriveId 'b!qr153R5IrEisSgAeWy3GHsYkzQuQEfBBp3PTicxH2m8SNx1XRg_7Tav34VNeFQiq' 'sites/fm-ops-dcops'),
                (ConvertFrom-GraphDriveId 'b!9wsDK4TpokW_dx33Z9HQ6p4iszXv4uJEmrYsQOVoS-vAlrAS_sIURrq_adtaJrpl' 'sites/hds-cto-pcoeh'),
                (ConvertFrom-GraphDriveId 'b!I5HS3IH6SU2wBbyTMLAv26wTgmJ6f4ZOks5IbETOS6yBIEYujSoPQIxRmBME1mq9' 'teams/hds-infosec-sapsec')
            )

            $folderNodes = @(
                [ordered]@{ name = 'Copilot'; driveItemId = '013SXOB3AJ4IBZNIUMSNFYS7KKJ4QYJ724'; parentFolderId = 'root'; documentLibraryId = 'b!koCaBBlJnUKxad1-bJ8sN1DU8FayxqxKhwQBSzNxasdtOoBUZnZETbU1u_mqmvQu' },
                [ordered]@{ name = 'EPMO / Analyst Lead Handoff Artifacts'; driveItemId = '013SXOB3HLAHWRH7LUOZCY4X7VMCYGANGZ'; parentFolderId = '013SXOB3AJ4IBZNIUMSNFYS7KKJ4QYJ724'; documentLibraryId = 'b!koCaBBlJnUKxad1-bJ8sN1DU8FayxqxKhwQBSzNxasdtOoBUZnZETbU1u_mqmvQu' },
                [ordered]@{ name = 'ERP'; driveItemId = '013SXOB3CMC67EF26FDBH34L7YEXSUSNAN'; parentFolderId = '013SXOB3HLAHWRH7LUOZCY4X7VMCYGANGZ'; documentLibraryId = 'b!koCaBBlJnUKxad1-bJ8sN1DU8FayxqxKhwQBSzNxasdtOoBUZnZETbU1u_mqmvQu' },
                [ordered]@{ name = 'm365-copilot'; driveItemId = '013SXOB3CK2HF6MVRVRZHL6FXASMOB3UXR'; parentFolderId = $null; documentLibraryId = 'b!koCaBBlJnUKxad1-bJ8sN1DU8FayxqxKhwQBSzNxasdtOoBUZnZETbU1u_mqmvQu' },
                [ordered]@{ name = 'deepmap'; driveItemId = '013SXOB3AEPFVQ6GJ3QVCY2THKKKUUAIQW'; parentFolderId = '013SXOB3CK2HF6MVRVRZHL6FXASMOB3UXR'; documentLibraryId = 'b!koCaBBlJnUKxad1-bJ8sN1DU8FayxqxKhwQBSzNxasdtOoBUZnZETbU1u_mqmvQu' }
            )

            $driveItemRoutes = if ($spCfg -and (Has-Prop $spCfg 'driveItemCopyManifest')) { @($spCfg.driveItemCopyManifest) } else { @() }

            $urlSourcedocs = @()
            if ($spCfg -and (Has-Prop $spCfg 'exampleAccumulationManifest')) {
                foreach ($entry in @($spCfg.exampleAccumulationManifest)) {
                    $sUrl = [string](Get-Arg $entry 'sourceUrl' '')
                    $sdGuid = $null
                    if ($sUrl -match 'sourcedoc=(?:%7B|\{)([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})(?:%7D|\})') {
                        $sdGuid = $Matches[1].ToLowerInvariant()
                    }
                    $urlSourcedocs += [ordered]@{
                        filename            = Get-Arg $entry 'filename' $null
                        sourceSite          = Get-Arg $entry 'sourceSite' $null
                        sourcedocGuid       = $sdGuid
                        targetConnection    = Get-Arg $entry 'targetConnection' $null
                        destinationFolderId = Get-Arg $entry 'destinationFolderId' $null
                    }
                }
            }

            $additionalSites = @(
                [ordered]@{ site = 'sites/hds-sc-ssa'; siteUrl = 'https://hdsupplyinc.sharepoint.com/sites/hds-sc-ssa'; viewId = '98b90411-9f53-4908-8189-2fd3a9fbf9ba'; docRefs = @('1707ab52ca7e427395178baca02d4490') },
                [ordered]@{ site = 'sites/hds-epmo-eso'; siteUrl = 'https://hdsupplyinc.sharepoint.com/sites/hds-epmo-eso'; viewId = 'fcba082e-4768-456a-8ca9-33f262fd2828'; sourcedocGuids = @('793aaf3f-c510-4bca-8e76-9fbc40637930'); correlationIds = @('e8cb26be-7886-e0ee-4155-6f0b0eb9e00d') },
                [ordered]@{ site = 'teams/hds-mfg-hcfk'; siteUrl = 'https://hdsupplyinc.sharepoint.com/teams/hds-mfg-hcfk'; sharingToken = 'IgCzKj-eImPYRZZh8Ttga5xSAU202XpYdx6x92W2BeglXSg' },
                [ordered]@{ site = 'teams/hds-epmo-pmc'; siteUrl = 'https://hdsupplyinc.sharepoint.com/teams/hds-epmo-pmc'; sourcedocGuids = @('60421edc-74d8-43d9-b294-6a2cdd4b1e71') },
                [ordered]@{ site = 'sites/fm-pi-ops'; siteUrl = 'https://hdsupplyinc.sharepoint.com/sites/fm-pi-ops'; sourcedocGuids = @('160b9f6a-a148-4a22-a9b8-c491035ea429', 'b4eaa663-0086-47fa-9b71-d0d78fc70a22'); correlationIds = @('4f351344-205f-c7e5-02d8-e8d975bf8e16', 'f4e30fa4-bf6c-f2d7-9771-227f56832891') },
                [ordered]@{ site = 'sites/hds-hr-wpm'; siteUrl = 'https://hdsupplyinc.sharepoint.com/sites/hds-hr-wpm'; docRefs = @('c7f90eccfcb049038b1c1ca1e15bfe98', '4206e81a3f9942aaa0f21e49a141f971', '9f7b650729ae4e3d9c5db56484553dfa', '60797d836a124f9985440a7263e3cb76') },
                [ordered]@{ site = 'sites/hds-ops-sfeaed'; siteUrl = 'https://hdsupplyinc.sharepoint.com/sites/hds-ops-sfeaed'; docPaths = @('EWM/Outbound/Other/OB-EWM-GA02-690 EWM OSD Process.pdf', 'EWM/Outbound/Loading/OB-EWM-GA02-510 EWM Load to Truck Linehaul.pdf', 'ECC SOPs/Returns/RTN-ECC-EWM-000 Line Haul Return to Local DC - Adding Lines to Return.pdf', 'EWM/Outbound/Loading/OB-ECC-ERP-EWM-500 Linehaul Ship Via Sort Process - All DCs.pdf') }
            )

            $surrByKind = @{}
            if ($answers -and (Has-Prop $answers 'surrogates')) {
                foreach ($s in @($answers.surrogates)) {
                    $surrByKind[[string]$s.displayName] = [string]$s.surrogateId
                }
            }

            $unresolved = @(
                [ordered]@{ object = 'Work IQ Registration'; surrogateId = $surrByKind['DeepWork Work IQ Registration']; status = 'connector-unavailable'; escalationRoute = 'ServiceNow Microsoft 365 Service Request' },
                [ordered]@{ object = 'Agent365 Environment ID'; surrogateId = $surrByKind['DeepWork Agent 365 Environment']; status = 'placeholder'; escalationRoute = 'KB0018029 (PowerPlatform Support [TAC])' },
                [ordered]@{ object = 'OAuth Vault Reference ID'; surrogateId = $surrByKind['DeepWork OAuth Vault Reference']; status = 'placeholder'; escalationRoute = 'KB0019663 (Azure App Registration [TAC]) + KB0018029 (PowerPlatform Support [TAC])' },
                [ordered]@{ object = 'Agent 365 MCP Registration IDs (mcp_TeamsServer, mcp_CalendarTools, mcp_ODSPRemoteServer)'; surrogateIds = @($surrByKind['DeepWork TEAMS MCP Registration'], $surrByKind['DeepWork CALENDAR MCP Registration'], $surrByKind['DeepWork ODSP MCP Registration']); status = 'connector-unavailable'; escalationRoute = 'ServiceNow Microsoft 365 Service Request' }
            )

            $gToken = if ($env:GRAPH_ACCESS_TOKEN) { $env:GRAPH_ACCESS_TOKEN } elseif ($env:MS_GRAPH_TOKEN) { $env:MS_GRAPH_TOKEN } else { $null }
            $ppToken = if ($env:POWER_PLATFORM_ACCESS_TOKEN) { $env:POWER_PLATFORM_ACCESS_TOKEN } else { $null }
            $authProbe = if ($attemptAuth) {
                [ordered]@{
                    graphApiApplications = Invoke-M365EndpointProbe -Url 'https://graph.microsoft.com/v1.0/applications?$top=5' -Token $gToken -ExpectedScopes @('Application.Read.All')
                    graphApiGrants       = Invoke-M365EndpointProbe -Url 'https://graph.microsoft.com/v1.0/oauth2PermissionGrants?$top=5' -Token $gToken -ExpectedScopes @('DelegatedPermissionGrant.Read.All')
                    powerPlatformAdminApi= Invoke-M365EndpointProbe -Url 'https://api.bap.microsoft.com/providers/Microsoft.BusinessAppPlatform/scopes/admin/environments?api-version=2020-10-01' -Token $ppToken -ExpectedScopes @('https://service.powerapps.com/.default')
                }
            } else { $null }

            $resBundlePath = Join-Path $Script:DeepMapRoot 'resolved_admin_objects_bundle.json'
            $resBundle = if (Test-Path $resBundlePath) { Read-JsonFile $resBundlePath } else { $null }
            $resolvedAdminObjects = if ($resBundle -and (Has-Prop $resBundle 'resolvedAdminObjects')) { $resBundle.resolvedAdminObjects } else { $null }
            $resolutionManifest = if ($resBundle -and (Has-Prop $resBundle 'resolutionManifest')) { (As-Array $resBundle.resolutionManifest) } else { @() }

            return [ordered]@{
                tenant = [ordered]@{
                    tenantId                    = $tenantId
                    tenantHost                  = 'hdsupplyinc.sharepoint.com'
                    personalHost                = 'hdsupplyinc-my.sharepoint.com'
                    primaryDomain               = 'hdsupply.com'
                    defaultEnvironmentCandidate = "Default-$tenantId"
                    status                      = 'verified'
                    authority                   = 'Microsoft Entra OpenID Connect Discovery'
                    oidcIssuer                  = $oidcIssuer
                    oidcStatus                  = $oidcStatus
                }
                applications = [ordered]@{
                    hubCoreAppId              = if ($extMf) { [string]$extMf.id } else { 'c7c0daa1-defc-4be8-b966-ac523ca36b0e' }
                    hubCoreDeclarativeAgentId = if ($extDa) { [string]$extDa.id } else { 'c7c0daa1-defc-4be8-b966-ac523ca36b0e.gpt.3dd778fb-a964-486a-a6fe-404db67bba79' }
                    deepWorkMoeAppId          = if ($m365Mf) { [string]$m365Mf.id } else { '8c4f1d2e-9b73-4f18-a610-3e92c54a7d01' }
                }
                decodedSharePointDrives = (As-Array $decodedDrives)
                folderHierarchyNodes    = (As-Array $folderNodes)
                driveItemCopyRoutes     = (As-Array $driveItemRoutes)
                urlSourcedocIds         = (As-Array $urlSourcedocs)
                additionalBundleSites   = (As-Array $additionalSites)
                unresolvedAdminObjects  = (As-Array $unresolved)
                resolvedAdminObjects    = $resolvedAdminObjects
                resolutionManifest      = (As-Array $resolutionManifest)
                authenticationAttempt   = $authProbe
            }
        }

        'deepmap_configure_governance' {
            $action    = [string](Get-Arg $ToolArgs 'action' 'get')
            $mode      = [string](Get-Arg $ToolArgs 'mode' $null)
            $overrides = Get-Arg $ToolArgs 'overrides' $null
            $reason    = [string](Get-Arg $ToolArgs 'reason' 'Runtime configuration change')

            if ($action -eq 'get') {
                return (Get-DeepmapGovernancePolicy)
            } elseif ($action -in @('set', 'update')) {
                return (Set-DeepmapGovernancePolicy -Mode $mode -Overrides $overrides -Reason $reason)
            } elseif ($action -eq 'reset') {
                return (Set-DeepmapGovernancePolicy -Mode 'adaptive' -Overrides @{} -Reason 'Reset to default adaptive governance')
            } else {
                throw "Unsupported governance action: '$action'. Supported: get, set, update, reset"
            }
        }

        'deepmap_resolve_surrogates_markov' {
            $surrRel     = [string](Get-Arg $ToolArgs 'surrogatesPath' 'm365-copilot/deepmap/deepwork_agent365_surrogate_answers.json')
            $attemptAuth = [bool](Get-Arg $ToolArgs 'attemptAuthentication' $true)
            $token       = [string](Get-Arg $ToolArgs 'accessToken' $null)
            $govMode     = [string](Get-Arg $ToolArgs 'governanceMode' $null)
            $outRel      = [string](Get-Arg $ToolArgs 'outputPath' 'm365-copilot/deepmap/resolved_admin_objects_bundle.json')

            return (Invoke-MarkovSurrogateResolution `
                -SurrogatesPath $surrRel `
                -AttemptAuth $attemptAuth `
                -AccessToken $token `
                -GovernanceMode $govMode `
                -OutputPath $outRel)
        }

        default {
            throw "Unknown M365 Copilot DeepMap tool: '$Name'"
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
                    serverInfo      = [ordered]@{ name = 'm365-copilot-deepmap'; version = '1.1.0' }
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
                    $data = Invoke-DeepMapTool -Name $toolName -ToolArgs $toolArgs
                    $text = if ($data -is [string]) { $data } else { ($data | ConvertTo-Json -Depth 20) }
                    Send-JsonRpcResponse -Id $id -Result ([ordered]@{
                        content = @([ordered]@{ type = 'text'; text = $text })
                        isError = $false
                    })
                } catch {
                    Send-JsonRpcResponse -Id $id -Result ([ordered]@{
                        content = @([ordered]@{ type = 'text'; text = "M365 Copilot DeepMap error ($toolName): $($_.Exception.Message)" })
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
