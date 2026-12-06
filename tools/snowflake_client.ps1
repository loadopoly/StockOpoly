#Requires -Version 5.1
<#
.SYNOPSIS
    Reusable Snowflake client library and CLI tool:
    - session mode: Snowflake externalbrowser session/master/ID tokens cached with Windows DPAPI
    - odbc mode: SnowflakeDSIIDriver ODBC with externalbrowser + token cache
    - rest mode: Snowflake SQL REST API v2 (/api/v2/statements) with SNOWFLAKE_PAT
.DESCRIPTION
    Dot-source this script to access Snowflake helper functions (used by snowflake_mcp.ps1),
    or execute it directly from the command line as a standalone tool / API caller.
#>

[CmdletBinding()]
param(
    [ValidateSet('query', 'status', 'login', 'databases', 'schemas', 'tables', 'describe', 'warehouses', 'roles', 'set-context')]
    [string]$Action = 'query',
    [string]$Sql = '',
    [ValidateSet('auto', 'session', 'odbc', 'rest')]
    [string]$Mode = 'auto',
    [string]$Server = '',
    [string]$User = '',
    [string]$Role = '',
    [string]$Warehouse = '',
    [string]$Database = '',
    [string]$Schema = '',
    [int]$MaxRows = 200,
    [switch]$AllowWrite,
    [string]$Like = '',
    [string]$Table = '',
    [switch]$IncludeViews,
    [string]$SsoUrlFile = '',
    [switch]$NoAutoOpen,
    [int]$LoginTimeoutSeconds = 90,
    [switch]$Json
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$Script:SfDefaultServer        = 'HDSUPPLY-DATA.snowflakecomputing.com'
$Script:SfDefaultAccount       = 'HDSUPPLY-DATA'
$Script:SfDefaultUser          = 'ADAM.GARD@HDSUPPLY.COM'
$Script:SfDefaultAuthenticator = 'externalbrowser'

if (-not (Get-Variable -Name SfOdbcConn -Scope Script -ErrorAction SilentlyContinue)) {
    $Script:SfOdbcConn = $null
}
if (-not (Get-Variable -Name SfSeqId -Scope Script -ErrorAction SilentlyContinue)) {
    $Script:SfSeqId = 0
}
if (-not (Get-Variable -Name SfSessionOverrides -Scope Script -ErrorAction SilentlyContinue)) {
    $Script:SfSessionOverrides = [ordered]@{
        role      = $null
        warehouse = $null
        database  = $null
        schema    = $null
    }
}

function Get-SfSetting {
    param([string]$ExplicitValue, [string]$EnvVar, [string]$DefaultValue = '')
    if (-not [string]::IsNullOrWhiteSpace($ExplicitValue)) { return $ExplicitValue.Trim() }
    $envVal = [Environment]::GetEnvironmentVariable($EnvVar)
    if (-not [string]::IsNullOrWhiteSpace($envVal)) { return $envVal.Trim() }
    return $DefaultValue
}

function Get-SfSessionFilePath {
    $envPath = [Environment]::GetEnvironmentVariable('SNOWFLAKE_SESSION_FILE')
    if (-not [string]::IsNullOrWhiteSpace($envPath)) {
        return $envPath.Trim()
    }
    return (Join-Path $env:LOCALAPPDATA 'DeepWork\snowflake_session.dat')
}

function Save-SfSession {
    param([Parameter(Mandatory)][System.Collections.IDictionary]$SessionData)
    $path = Get-SfSessionFilePath
    $dir = Split-Path -Parent $path
    if (-not (Test-Path $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }
    $json = $SessionData | ConvertTo-Json -Compress -Depth 10
    $sec = ConvertTo-SecureString -String $json -AsPlainText -Force
    $enc = ConvertFrom-SecureString -SecureString $sec
    [System.IO.File]::WriteAllText($path, $enc, (New-Object System.Text.UTF8Encoding($false)))
}

function Load-SfSession {
    $path = Get-SfSessionFilePath
    if (-not (Test-Path $path)) {
        throw "No cached Snowflake session found at '$path'. Run with -Action login first."
    }
    $enc = ([System.IO.File]::ReadAllText($path, (New-Object System.Text.UTF8Encoding($false)))).Trim()
    if ([string]::IsNullOrWhiteSpace($enc)) {
        throw "Cached Snowflake session file '$path' is empty."
    }
    $sec = ConvertTo-SecureString -String $enc
    $bstr = [System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec)
    try {
        $plain = [System.Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr)
        return ($plain | ConvertFrom-Json)
    } finally {
        if ($bstr -ne [IntPtr]::Zero) {
            [System.Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
        }
    }
}

function Get-SnowflakeConfig {
    param(
        [string]$Server = '',
        [string]$User = '',
        [string]$Role = '',
        [string]$Warehouse = '',
        [string]$Database = '',
        [string]$Schema = '',
        [string]$Mode = 'auto'
    )

    $resolvedServer = Get-SfSetting -ExplicitValue $Server -EnvVar 'SNOWFLAKE_SERVER' -DefaultValue $Script:SfDefaultServer
    $resolvedServer = $resolvedServer -replace '^https?://', '' -replace '/.*$', ''

    $resolvedAccount = Get-SfSetting -ExplicitValue '' -EnvVar 'SNOWFLAKE_ACCOUNT' -DefaultValue $Script:SfDefaultAccount
    $resolvedUser    = Get-SfSetting -ExplicitValue $User -EnvVar 'SNOWFLAKE_USER' -DefaultValue $Script:SfDefaultUser
    $resolvedAuth    = Get-SfSetting -ExplicitValue '' -EnvVar 'SNOWFLAKE_AUTHENTICATOR' -DefaultValue $Script:SfDefaultAuthenticator

    $resolvedRole = if (-not [string]::IsNullOrWhiteSpace($Role)) { $Role.Trim() }
        elseif (-not [string]::IsNullOrWhiteSpace($Script:SfSessionOverrides.role)) { $Script:SfSessionOverrides.role }
        else { Get-SfSetting -ExplicitValue '' -EnvVar 'SNOWFLAKE_ROLE' -DefaultValue '' }

    $resolvedWarehouse = if (-not [string]::IsNullOrWhiteSpace($Warehouse)) { $Warehouse.Trim() }
        elseif (-not [string]::IsNullOrWhiteSpace($Script:SfSessionOverrides.warehouse)) { $Script:SfSessionOverrides.warehouse }
        else { Get-SfSetting -ExplicitValue '' -EnvVar 'SNOWFLAKE_WAREHOUSE' -DefaultValue '' }

    $resolvedDatabase = if (-not [string]::IsNullOrWhiteSpace($Database)) { $Database.Trim() }
        elseif (-not [string]::IsNullOrWhiteSpace($Script:SfSessionOverrides.database)) { $Script:SfSessionOverrides.database }
        else { Get-SfSetting -ExplicitValue '' -EnvVar 'SNOWFLAKE_DATABASE' -DefaultValue '' }

    $resolvedSchema = if (-not [string]::IsNullOrWhiteSpace($Schema)) { $Schema.Trim() }
        elseif (-not [string]::IsNullOrWhiteSpace($Script:SfSessionOverrides.schema)) { $Script:SfSessionOverrides.schema }
        else { Get-SfSetting -ExplicitValue '' -EnvVar 'SNOWFLAKE_SCHEMA' -DefaultValue '' }

    $pat = Get-SfSetting -ExplicitValue '' -EnvVar 'SNOWFLAKE_PAT' -DefaultValue ''
    if ([string]::IsNullOrWhiteSpace($pat)) {
        $pat = Get-SfSetting -ExplicitValue '' -EnvVar 'SNOWFLAKE_TOKEN' -DefaultValue ''
    }

    return [ordered]@{
        server        = $resolvedServer
        account       = $resolvedAccount
        user          = $resolvedUser
        authenticator = $resolvedAuth
        role          = $resolvedRole
        warehouse     = $resolvedWarehouse
        database      = $resolvedDatabase
        schema        = $resolvedSchema
        pat           = $pat
        requestedMode = $Mode
    }
}

function Resolve-SnowflakeMode {
    param([Parameter(Mandatory)]$Config)
    $m = if ([string]::IsNullOrWhiteSpace($Config.requestedMode)) { 'auto' } else { $Config.requestedMode.ToLowerInvariant() }
    switch ($m) {
        'rest' {
            if ([string]::IsNullOrWhiteSpace($Config.pat)) {
                throw 'REST mode requires SNOWFLAKE_PAT (or SNOWFLAKE_TOKEN) environment variable to be set.'
            }
            return 'rest'
        }
        'session' {
            if (-not (Test-Path (Get-SfSessionFilePath))) {
                throw "Session mode requires a cached session at '$(Get-SfSessionFilePath)'. Run with -Action login first."
            }
            return 'session'
        }
        'odbc' { return 'odbc' }
        'auto' {
            if (-not [string]::IsNullOrWhiteSpace($Config.pat)) { return 'rest' }
            if (Test-Path (Get-SfSessionFilePath)) { return 'session' }
            return 'odbc'
        }
        default { throw "Unsupported Snowflake mode: '$m'. Expected 'auto', 'session', 'odbc', or 'rest'." }
    }
}

function Format-SfIdentifier {
    param([Parameter(Mandatory)][string]$Name)
    $trimmed = $Name.Trim()
    if ([string]::IsNullOrWhiteSpace($trimmed)) {
        throw 'Identifier cannot be empty.'
    }
    if ($trimmed -match '[\x00;]') {
        throw "Invalid characters in Snowflake identifier: '$Name'"
    }
    if ($trimmed -match '^[A-Za-z_][A-Za-z0-9_$]*$') {
        return $trimmed
    }
    # Quote identifiers containing special characters (e.g. hyphens or spaces), escaping embedded double quotes
    $escaped = $trimmed.Replace('"', '""')
    return "`"$escaped`""
}

function Format-SfStringLiteral {
    param([Parameter(Mandatory)][string]$Value)
    return "'" + $Value.Replace("'", "''") + "'"
}

function Strip-LeadingSqlComments {
    param([string]$Text)
    $s = $Text
    while ($true) {
        $s = $s.TrimStart()
        if ($s.StartsWith('--')) {
            $nl = $s.IndexOf("`n")
            if ($nl -lt 0) { return '' }
            $s = $s.Substring($nl + 1)
            continue
        }
        if ($s.StartsWith('/*')) {
            $end = $s.IndexOf('*/')
            if ($end -lt 0) { throw 'Unterminated SQL block comment.' }
            $s = $s.Substring($end + 2)
            continue
        }
        break
    }
    return $s.Trim()
}

function Test-HasMultipleStatements {
    param([string]$SqlText)
    $trimmed = $SqlText.TrimEnd()
    if ($trimmed.EndsWith(';')) {
        $trimmed = $trimmed.Substring(0, $trimmed.Length - 1)
    }
    $inSingle = $false
    $inDouble = $false
    $inLineComment = $false
    $inBlockComment = $false
    $chars = $trimmed.ToCharArray()
    for ($i = 0; $i -lt $chars.Length; $i++) {
        $c = $chars[$i]
        $next = if ($i + 1 -lt $chars.Length) { $chars[$i + 1] } else { [char]0 }

        if ($inLineComment) {
            if ($c -eq "`n") { $inLineComment = $false }
            continue
        }
        if ($inBlockComment) {
            if ($c -eq '*' -and $next -eq '/') { $inBlockComment = $false; $i++ }
            continue
        }
        if ($inSingle) {
            if ($c -eq "'" -and $next -eq "'") { $i++; continue }
            if ($c -eq "'") { $inSingle = $false }
            continue
        }
        if ($inDouble) {
            if ($c -eq '"' -and $next -eq '"') { $i++; continue }
            if ($c -eq '"') { $inDouble = $false }
            continue
        }

        if ($c -eq '-' -and $next -eq '-') { $inLineComment = $true; $i++; continue }
        if ($c -eq '/' -and $next -eq '*') { $inBlockComment = $true; $i++; continue }
        if ($c -eq "'") { $inSingle = $true; continue }
        if ($c -eq '"') { $inDouble = $true; continue }
        if ($c -eq ';') { return $true }
    }
    return $false
}

function Assert-SqlAllowed {
    param(
        [Parameter(Mandatory)][string]$SqlText,
        [switch]$AllowWrite
    )
    if ([string]::IsNullOrWhiteSpace($SqlText)) {
        throw 'SQL statement cannot be empty.'
    }
    if (Test-HasMultipleStatements -SqlText $SqlText) {
        throw 'Multiple SQL statements in a single call are not permitted.'
    }
    if ($AllowWrite) { return }

    $cleaned = Strip-LeadingSqlComments -Text $SqlText
    if ([string]::IsNullOrWhiteSpace($cleaned)) {
        throw 'SQL statement contains only comments.'
    }
    if ($cleaned -notmatch '^(?i)(SELECT|WITH|SHOW|DESCRIBE|DESC|EXPLAIN|LIST)\b') {
        throw 'Read-only guard: only SELECT, WITH, SHOW, DESCRIBE, DESC, EXPLAIN, or LIST statements are allowed unless AllowWrite is enabled.'
    }
}

function ConvertTo-SafeOdbcValue {
    param($Value)
    if ($null -eq $Value -or [System.DBNull]::Value.Equals($Value)) {
        return $null
    }
    if ($Value -is [DateTime]) {
        return $Value.ToString('o')
    }
    if ($Value -is [DateTimeOffset]) {
        return $Value.ToString('o')
    }
    if ($Value -is [byte[]]) {
        return [Convert]::ToBase64String($Value)
    }
    if ($Value -is [Guid]) {
        return $Value.ToString()
    }
    return $Value
}

function ConvertFrom-SfRowsetValue {
    param($Value, [string]$ColType)
    if ($null -eq $Value) { return $null }
    $t = if ([string]::IsNullOrWhiteSpace($ColType)) { '' } else { $ColType.ToLowerInvariant() }
    if ($t -eq 'fixed') {
        $parsedLong = 0L
        $parsedDec = [decimal]0
        if ([long]::TryParse([string]$Value, [ref]$parsedLong)) { return $parsedLong }
        if ([decimal]::TryParse([string]$Value, [ref]$parsedDec)) { return $parsedDec }
        return $Value
    }
    if ($t -eq 'real') {
        $parsedDbl = [double]0
        if ([double]::TryParse([string]$Value, [ref]$parsedDbl)) { return $parsedDbl }
        return $Value
    }
    if ($t -eq 'boolean') {
        $s = ([string]$Value).ToLowerInvariant()
        return ($s -eq 'true' -or $s -eq '1')
    }
    return $Value
}

function Build-OdbcConnectionString {
    param([Parameter(Mandatory)]$Config)
    $parts = [System.Collections.Generic.List[string]]::new()
    $parts.Add('Driver={SnowflakeDSIIDriver}')
    $parts.Add("Server=$($Config.server)")
    $parts.Add("UID=$($Config.user)")
    $parts.Add("authenticator=$($Config.authenticator)")
    $parts.Add('client_store_temporary_credential=true')
    if (-not [string]::IsNullOrWhiteSpace($Config.role))      { $parts.Add("ROLE=$($Config.role)") }
    if (-not [string]::IsNullOrWhiteSpace($Config.warehouse)) { $parts.Add("WAREHOUSE=$($Config.warehouse)") }
    if (-not [string]::IsNullOrWhiteSpace($Config.database))  { $parts.Add("DATABASE=$($Config.database)") }
    if (-not [string]::IsNullOrWhiteSpace($Config.schema))    { $parts.Add("SCHEMA=$($Config.schema)") }
    return ($parts -join ';') + ';'
}

function Get-SnowflakeOdbcConnection {
    param(
        [Parameter(Mandatory)]$Config,
        [switch]$ForceNew
    )
    Add-Type -AssemblyName System.Data

    $connStr = Build-OdbcConnectionString -Config $Config

    if (-not $ForceNew -and $null -ne $Script:SfOdbcConn) {
        if ($Script:SfOdbcConn.State -eq [System.Data.ConnectionState]::Open -and
            $Script:SfOdbcConn.ConnectionString -eq $connStr) {
            return $Script:SfOdbcConn
        }
        try { $Script:SfOdbcConn.Dispose() } catch {}
        $Script:SfOdbcConn = $null
    }

    $conn = New-Object System.Data.Odbc.OdbcConnection($connStr)
    $conn.ConnectionTimeout = 120
    $conn.Open()
    $Script:SfOdbcConn = $conn
    return $conn
}

function Invoke-SnowflakeOdbcQuery {
    param(
        [Parameter(Mandatory)]$Config,
        [Parameter(Mandatory)][string]$Sql,
        [int]$MaxRows = 200,
        [int]$TimeoutSeconds = 60
    )

    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $conn = Get-SnowflakeOdbcConnection -Config $Config

    $cmd = $conn.CreateCommand()
    $cmd.CommandText = $Sql
    $cmd.CommandTimeout = $TimeoutSeconds

    $colNames = [System.Collections.Generic.List[string]]::new()
    $rows = [System.Collections.Generic.List[object]]::new()
    $truncated = $false

    $reader = $cmd.ExecuteReader()
    try {
        $fieldCount = $reader.FieldCount
        $seen = @{}
        for ($i = 0; $i -lt $fieldCount; $i++) {
            $rawName = [string]$reader.GetName($i)
            if ([string]::IsNullOrWhiteSpace($rawName)) { $rawName = "COL_$i" }
            if ($seen.ContainsKey($rawName)) {
                $seen[$rawName]++
                $colNames.Add("${rawName}_$($seen[$rawName])")
            } else {
                $seen[$rawName] = 1
                $colNames.Add($rawName)
            }
        }

        while ($reader.Read()) {
            if ($rows.Count -ge $MaxRows) {
                $truncated = $true
                break
            }
            $rowObj = [ordered]@{}
            for ($i = 0; $i -lt $fieldCount; $i++) {
                $rowObj[$colNames[$i]] = ConvertTo-SafeOdbcValue -Value $reader.GetValue($i)
            }
            $rows.Add($rowObj)
        }
    } finally {
        $reader.Close()
        $cmd.Dispose()
    }

    $sw.Stop()
    return [ordered]@{
        ok        = $true
        mode      = 'odbc'
        elapsedMs = [int]$sw.ElapsedMilliseconds
        columns   = @($colNames.ToArray())
        rowCount  = $rows.Count
        truncated = $truncated
        rows      = @($rows.ToArray())
    }
}

function Connect-SnowflakeSession {
    param(
        [string]$Server = '',
        [string]$User = '',
        [string]$Role = '',
        [string]$Warehouse = '',
        [string]$Database = '',
        [string]$Schema = '',
        [string]$SsoUrlFile = '',
        [switch]$NoAutoOpen,
        [int]$LoginTimeoutSeconds = 90
    )

    $cfg = Get-SnowflakeConfig -Server $Server -User $User -Role $Role -Warehouse $Warehouse -Database $Database -Schema $Schema -Mode 'session'
    $baseUrl = "https://$($cfg.server)"

    $listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
    $listener.Start()
    try {
        $port = ([System.Net.IPEndPoint]$listener.LocalEndpoint).Port

        $authReqBody = [ordered]@{
            data = [ordered]@{
                CLIENT_APP_ID              = 'DeepWorkSnowflakeClient'
                CLIENT_APP_VERSION         = '1.0.0'
                ACCOUNT_NAME               = $cfg.account
                LOGIN_NAME                 = $cfg.user
                AUTHENTICATOR              = 'EXTERNALBROWSER'
                BROWSER_MODE_REDIRECT_PORT = [string]$port
            }
        } | ConvertTo-Json -Compress -Depth 6

        $authHeaders = @{
            'Accept'       = 'application/json'
            'Content-Type' = 'application/json'
            'User-Agent'   = 'DeepWorkSnowflakeClient/1.0.0'
        }
        $authResp = Invoke-RestMethod -Method Post -Uri "$baseUrl/session/authenticator-request" -Headers $authHeaders -Body $authReqBody -TimeoutSec 30
        if (-not $authResp.success) {
            throw "Snowflake authenticator-request failed ($($authResp.code)): $($authResp.message)"
        }

        $ssoUrl   = [string]$authResp.data.ssoUrl
        $proofKey = [string]$authResp.data.proofKey
        if ([string]::IsNullOrWhiteSpace($ssoUrl) -or [string]::IsNullOrWhiteSpace($proofKey)) {
            throw 'Snowflake authenticator-request did not return ssoUrl and proofKey.'
        }

        if (-not [string]::IsNullOrWhiteSpace($SsoUrlFile)) {
            $urlDir = Split-Path -Parent $SsoUrlFile
            if (-not [string]::IsNullOrWhiteSpace($urlDir) -and -not (Test-Path $urlDir)) {
                New-Item -ItemType Directory -Path $urlDir -Force | Out-Null
            }
            [System.IO.File]::WriteAllText($SsoUrlFile, $ssoUrl, (New-Object System.Text.UTF8Encoding($false)))
        }
        [Console]::Error.WriteLine("SNOWFLAKE_SSO_URL=$ssoUrl")

        if (-not $NoAutoOpen) {
            Start-Process $ssoUrl | Out-Null
        }

        $samlToken = $null
        $deadline = [DateTime]::UtcNow.AddSeconds([Math]::Max($LoginTimeoutSeconds, 15))
        while ([string]::IsNullOrWhiteSpace($samlToken)) {
            $remainingMs = [int]($deadline - [DateTime]::UtcNow).TotalMilliseconds
            if ($remainingMs -le 0) {
                throw "Timed out after ${LoginTimeoutSeconds}s waiting for Snowflake externalbrowser SSO callback on http://127.0.0.1:$port/."
            }

            $acceptTask = $listener.AcceptTcpClientAsync()
            while (-not $acceptTask.IsCompleted) {
                $rem = [int]($deadline - [DateTime]::UtcNow).TotalMilliseconds
                if ($rem -le 0) {
                    throw "Timed out after ${LoginTimeoutSeconds}s waiting for Snowflake externalbrowser SSO callback on http://127.0.0.1:$port/."
                }
                [void]$acceptTask.Wait([Math]::Min(250, $rem))
            }

            $client = $acceptTask.GetAwaiter().GetResult()
            try {
                $stream = $client.GetStream()
                $reader = New-Object System.IO.StreamReader($stream, [System.Text.Encoding]::ASCII, $false, 1024, $true)
                $reqLine = $reader.ReadLine()
                while ($true) {
                    $hdrLine = $reader.ReadLine()
                    if ([string]::IsNullOrEmpty($hdrLine)) { break }
                }

                $extracted = $null
                if ($reqLine -match '^\S+\s+([^\s]+)') {
                    $reqPath = $Matches[1]
                    if ($reqPath -match '[?&]token=([^&]+)') {
                        $extracted = [Uri]::UnescapeDataString($Matches[1])
                    }
                }

                if (-not [string]::IsNullOrWhiteSpace($extracted)) {
                    $samlToken = $extracted
                    $html = '<html><body><h3>Snowflake authentication complete. You may close this tab.</h3></body></html>'
                    $respStr = "HTTP/1.1 200 OK`r`nContent-Type: text/html; charset=utf-8`r`nContent-Length: $([Text.Encoding]::UTF8.GetByteCount($html))`r`nConnection: close`r`n`r`n$html"
                    $bytes = [Text.Encoding]::UTF8.GetBytes($respStr)
                    $stream.Write($bytes, 0, $bytes.Length)
                    $stream.Flush()
                } else {
                    $notFound = "HTTP/1.1 404 Not Found`r`nContent-Length: 0`r`nConnection: close`r`n`r`n"
                    $bytes = [Text.Encoding]::ASCII.GetBytes($notFound)
                    $stream.Write($bytes, 0, $bytes.Length)
                    $stream.Flush()
                }
            } finally {
                $client.Close()
            }
        }
    } finally {
        $listener.Stop()
    }

    $reqGuid = [Guid]::NewGuid().ToString()
    $loginUrl = "$baseUrl/session/v1/login-request?request_id=$reqGuid&request_guid=$reqGuid"
    if (-not [string]::IsNullOrWhiteSpace($cfg.role))      { $loginUrl += "&roleName=$([Uri]::EscapeDataString($cfg.role))" }
    if (-not [string]::IsNullOrWhiteSpace($cfg.warehouse)) { $loginUrl += "&warehouse=$([Uri]::EscapeDataString($cfg.warehouse))" }
    if (-not [string]::IsNullOrWhiteSpace($cfg.database))  { $loginUrl += "&databaseName=$([Uri]::EscapeDataString($cfg.database))" }
    if (-not [string]::IsNullOrWhiteSpace($cfg.schema))    { $loginUrl += "&schemaName=$([Uri]::EscapeDataString($cfg.schema))" }

    $loginBody = [ordered]@{
        data = [ordered]@{
            CLIENT_APP_ID      = 'DeepWorkSnowflakeClient'
            CLIENT_APP_VERSION = '1.0.0'
            ACCOUNT_NAME       = $cfg.account
            LOGIN_NAME         = $cfg.user
            AUTHENTICATOR      = 'EXTERNALBROWSER'
            TOKEN              = $samlToken
            PROOF_KEY          = $proofKey
            CLIENT_ENVIRONMENT = [ordered]@{
                APPLICATION = 'DeepWorkSnowflakeClient'
                OS          = 'Windows'
                OCSP_MODE   = 'FAIL_OPEN'
            }
            SESSION_PARAMETERS = [ordered]@{
                CLIENT_STORE_TEMPORARY_CREDENTIAL    = $true
                CLIENT_SESSION_KEEP_ALIVE            = $true
                PYTHON_CONNECTOR_QUERY_RESULT_FORMAT = 'json'
            }
        }
    } | ConvertTo-Json -Compress -Depth 8

    $loginHeaders = @{
        'Accept'       = 'application/json'
        'Content-Type' = 'application/json'
        'User-Agent'   = 'DeepWorkSnowflakeClient/1.0.0'
    }
    $loginResp = Invoke-RestMethod -Method Post -Uri $loginUrl -Headers $loginHeaders -Body $loginBody -TimeoutSec 30
    if (-not $loginResp.success) {
        throw "Snowflake login-request failed ($($loginResp.code)): $($loginResp.message)"
    }

    $nowIso = (Get-Date).ToUniversalTime().ToString('o')
    $sInfo = $loginResp.data.sessionInfo
    $sessionRecord = [ordered]@{
        server      = $cfg.server
        account     = $cfg.account
        user        = $cfg.user
        token       = [string]$loginResp.data.token
        masterToken = [string]$loginResp.data.masterToken
        idToken     = if ($loginResp.data.PSObject.Properties['idToken'] -and $loginResp.data.idToken) { [string]$loginResp.data.idToken } else { '' }
        role        = if ($sInfo -and $sInfo.PSObject.Properties['roleName'] -and $sInfo.roleName) { [string]$sInfo.roleName } else { $cfg.role }
        warehouse   = if ($sInfo -and $sInfo.PSObject.Properties['warehouseName'] -and $sInfo.warehouseName) { [string]$sInfo.warehouseName } else { $cfg.warehouse }
        database    = if ($sInfo -and $sInfo.PSObject.Properties['databaseName'] -and $sInfo.databaseName) { [string]$sInfo.databaseName } else { $cfg.database }
        schema      = if ($sInfo -and $sInfo.PSObject.Properties['schemaName'] -and $sInfo.schemaName) { [string]$sInfo.schemaName } else { $cfg.schema }
        createdAt   = $nowIso
        renewedAt   = $nowIso
    }
    Save-SfSession -SessionData $sessionRecord

    return [ordered]@{
        ok          = $true
        mode        = 'session'
        server      = $cfg.server
        account     = $cfg.account
        user        = $cfg.user
        sessionFile = Get-SfSessionFilePath
        hasIdToken  = (-not [string]::IsNullOrWhiteSpace($sessionRecord.idToken))
        sessionInfo = $sInfo
    }
}

function Renew-SnowflakeSession {
    param([Parameter(Mandatory)]$Session)

    $baseUrl = "https://$($Session.server)"
    $renewed = $false

    if (-not [string]::IsNullOrWhiteSpace($Session.masterToken)) {
        try {
            $reqGuid = [Guid]::NewGuid().ToString()
            $headers = @{
                'Authorization' = "Snowflake Token=`"$($Session.masterToken)`""
                'Accept'        = 'application/json'
                'Content-Type'  = 'application/json'
                'User-Agent'    = 'DeepWorkSnowflakeClient/1.0.0'
            }
            $body = [ordered]@{
                oldSessionToken = [string]$Session.token
                requestType     = 'RENEW'
            } | ConvertTo-Json -Compress
            $resp = Invoke-RestMethod -Method Post -Uri "$baseUrl/session/token-request?requestId=$reqGuid" -Headers $headers -Body $body -TimeoutSec 30
            if ($resp.success -and $resp.data.PSObject.Properties['sessionToken'] -and $resp.data.sessionToken) {
                $Session.token = [string]$resp.data.sessionToken
                if ($resp.data.PSObject.Properties['masterToken'] -and $resp.data.masterToken) {
                    $Session.masterToken = [string]$resp.data.masterToken
                }
                $renewed = $true
            }
        } catch {}
    }

    if (-not $renewed -and -not [string]::IsNullOrWhiteSpace($Session.idToken)) {
        $reqGuid = [Guid]::NewGuid().ToString()
        $loginUrl = "$baseUrl/session/v1/login-request?request_id=$reqGuid&request_guid=$reqGuid"
        $loginBody = [ordered]@{
            data = [ordered]@{
                CLIENT_APP_ID      = 'DeepWorkSnowflakeClient'
                CLIENT_APP_VERSION = '1.0.0'
                ACCOUNT_NAME       = $Session.account
                LOGIN_NAME         = $Session.user
                AUTHENTICATOR      = 'ID_TOKEN'
                TOKEN              = [string]$Session.idToken
                CLIENT_ENVIRONMENT = [ordered]@{
                    APPLICATION = 'DeepWorkSnowflakeClient'
                    OS          = 'Windows'
                    OCSP_MODE   = 'FAIL_OPEN'
                }
                SESSION_PARAMETERS = [ordered]@{
                    CLIENT_STORE_TEMPORARY_CREDENTIAL    = $true
                    CLIENT_SESSION_KEEP_ALIVE            = $true
                    PYTHON_CONNECTOR_QUERY_RESULT_FORMAT = 'json'
                }
            }
        } | ConvertTo-Json -Compress -Depth 8
        $headers = @{
            'Accept'       = 'application/json'
            'Content-Type' = 'application/json'
            'User-Agent'   = 'DeepWorkSnowflakeClient/1.0.0'
        }
        $loginResp = Invoke-RestMethod -Method Post -Uri $loginUrl -Headers $headers -Body $loginBody -TimeoutSec 30
        if (-not $loginResp.success) {
            throw "Snowflake session expired and ID_TOKEN renewal failed ($($loginResp.code)): $($loginResp.message). Re-run -Action login."
        }
        $Session.token = [string]$loginResp.data.token
        if ($loginResp.data.PSObject.Properties['masterToken'] -and $loginResp.data.masterToken) {
            $Session.masterToken = [string]$loginResp.data.masterToken
        }
        if ($loginResp.data.PSObject.Properties['idToken'] -and $loginResp.data.idToken) {
            $Session.idToken = [string]$loginResp.data.idToken
        }
        $renewed = $true
    }

    if (-not $renewed) {
        throw 'Snowflake session token expired and could not be renewed. Re-run with -Action login.'
    }

    $updated = [ordered]@{
        server      = [string]$Session.server
        account     = [string]$Session.account
        user        = [string]$Session.user
        token       = [string]$Session.token
        masterToken = [string]$Session.masterToken
        idToken     = if ($Session.PSObject.Properties['idToken']) { [string]$Session.idToken } else { '' }
        role        = if ($Session.PSObject.Properties['role']) { [string]$Session.role } else { '' }
        warehouse   = if ($Session.PSObject.Properties['warehouse']) { [string]$Session.warehouse } else { '' }
        database    = if ($Session.PSObject.Properties['database']) { [string]$Session.database } else { '' }
        schema      = if ($Session.PSObject.Properties['schema']) { [string]$Session.schema } else { '' }
        createdAt   = if ($Session.PSObject.Properties['createdAt']) { [string]$Session.createdAt } else { (Get-Date).ToUniversalTime().ToString('o') }
        renewedAt   = (Get-Date).ToUniversalTime().ToString('o')
    }
    Save-SfSession -SessionData $updated
    return (Load-SfSession)
}

function Invoke-SnowflakeSessionRequestRaw {
    param(
        [Parameter(Mandatory)]$Session,
        [Parameter(Mandatory)][string]$Sql,
        [int]$TimeoutSeconds = 60
    )

    $baseUrl = "https://$($Session.server)"
    $Script:SfSeqId++
    $reqGuid = [Guid]::NewGuid().ToString()
    $headers = @{
        'Authorization' = "Snowflake Token=`"$($Session.token)`""
        'Accept'        = 'application/json'
        'Content-Type'  = 'application/json'
        'User-Agent'    = 'DeepWorkSnowflakeClient/1.0.0'
    }
    $body = [ordered]@{
        sqlText    = $Sql
        asyncExec  = $false
        sequenceId = $Script:SfSeqId
        isInternal = $false
        parameters = [ordered]@{
            PYTHON_CONNECTOR_QUERY_RESULT_FORMAT = 'json'
        }
    } | ConvertTo-Json -Compress -Depth 6

    $resp = Invoke-RestMethod -Method Post -Uri "$baseUrl/queries/v1/query-request?requestId=$reqGuid" -Headers $headers -Body $body -TimeoutSec ($TimeoutSeconds + 15)

    $pollDeadline = [DateTime]::UtcNow.AddSeconds($TimeoutSeconds)
    while ($resp.PSObject.Properties['code'] -and ([string]$resp.code -in @('333333', '333334')) -and
           $resp.data -and $resp.data.PSObject.Properties['getResultUrl'] -and $resp.data.getResultUrl) {
        if ([DateTime]::UtcNow -ge $pollDeadline) {
            throw "Snowflake query timed out after ${TimeoutSeconds}s while polling result URL."
        }
        Start-Sleep -Milliseconds 400
        $resPath = [string]$resp.data.getResultUrl
        $resUri = if ($resPath.StartsWith('http')) { $resPath } else { "$baseUrl$resPath" }
        $resp = Invoke-RestMethod -Method Get -Uri $resUri -Headers $headers -TimeoutSec 30
    }

    return $resp
}

function Invoke-SnowflakeSessionQuery {
    param(
        [Parameter(Mandatory)]$Config,
        [Parameter(Mandatory)][string]$Sql,
        [int]$MaxRows = 200,
        [int]$TimeoutSeconds = 60,
        [string]$Role = '',
        [string]$Warehouse = '',
        [string]$Database = '',
        [string]$Schema = ''
    )

    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $session = Load-SfSession

    $execWithRenew = {
        param([string]$Stmt)
        $attempt = 0
        while ($true) {
            $attempt++
            $needRenew = $false
            try {
                $r = Invoke-SnowflakeSessionRequestRaw -Session $session -Sql $Stmt -TimeoutSeconds $TimeoutSeconds
                if ($r.PSObject.Properties['code'] -and ([string]$r.code -in @('390112', '390111', '390114'))) {
                    $needRenew = $true
                } else {
                    return $r
                }
            } catch {
                $statusCode = $null
                if ($_.Exception.Response -and $_.Exception.Response.StatusCode) {
                    $statusCode = [int]$_.Exception.Response.StatusCode
                }
                if ($attempt -eq 1 -and $statusCode -eq 401) {
                    $needRenew = $true
                } else {
                    throw
                }
            }
            if ($needRenew -and $attempt -eq 1) {
                $session = Renew-SnowflakeSession -Session $session
                continue
            }
            throw "Snowflake session error after renewal attempt."
        }
    }

    # Apply requested context overrides (either explicit parameters or saved session defaults)
    $effRole      = if (-not [string]::IsNullOrWhiteSpace($Role)) { $Role.Trim() } elseif (-not [string]::IsNullOrWhiteSpace($Config.role)) { $Config.role } else { '' }
    $effWarehouse = if (-not [string]::IsNullOrWhiteSpace($Warehouse)) { $Warehouse.Trim() } elseif (-not [string]::IsNullOrWhiteSpace($Config.warehouse)) { $Config.warehouse } else { '' }
    $effDatabase  = if (-not [string]::IsNullOrWhiteSpace($Database)) { $Database.Trim() } elseif (-not [string]::IsNullOrWhiteSpace($Config.database)) { $Config.database } else { '' }
    $effSchema    = if (-not [string]::IsNullOrWhiteSpace($Schema)) { $Schema.Trim() } elseif (-not [string]::IsNullOrWhiteSpace($Config.schema)) { $Config.schema } else { '' }

    if (-not [string]::IsNullOrWhiteSpace($effRole))      { $u = & $execWithRenew ("USE ROLE " + (Format-SfIdentifier -Name $effRole)); if (-not $u.success) { throw "USE ROLE failed: $($u.message)" } }
    if (-not [string]::IsNullOrWhiteSpace($effWarehouse)) { $u = & $execWithRenew ("USE WAREHOUSE " + (Format-SfIdentifier -Name $effWarehouse)); if (-not $u.success) { throw "USE WAREHOUSE failed: $($u.message)" } }
    if (-not [string]::IsNullOrWhiteSpace($effDatabase))  { $u = & $execWithRenew ("USE DATABASE " + (Format-SfIdentifier -Name $effDatabase)); if (-not $u.success) { throw "USE DATABASE failed: $($u.message)" } }
    if (-not [string]::IsNullOrWhiteSpace($effSchema))    { $u = & $execWithRenew ("USE SCHEMA " + (Format-SfIdentifier -Name $effSchema)); if (-not $u.success) { throw "USE SCHEMA failed: $($u.message)" } }

    $resp = & $execWithRenew $Sql
    if (-not $resp.success) {
        throw "Snowflake query error ($($resp.code)): $($resp.message)"
    }

    $data = $resp.data
    if ($data -and $data.PSObject.Properties['rowsetBase64'] -and -not [string]::IsNullOrWhiteSpace($data.rowsetBase64)) {
        throw 'Snowflake returned Arrow binary rowsetBase64 instead of JSON rowset.'
    }

    $colNames = [System.Collections.Generic.List[string]]::new()
    $colTypes = [System.Collections.Generic.List[string]]::new()
    $seen = @{}
    if ($data -and $data.PSObject.Properties['rowtype'] -and $null -ne $data.rowtype) {
        foreach ($col in @($data.rowtype)) {
            $rawName = [string]$col.name
            if ([string]::IsNullOrWhiteSpace($rawName)) { $rawName = "COL_$($colNames.Count)" }
            if ($seen.ContainsKey($rawName)) {
                $seen[$rawName]++
                $colNames.Add("${rawName}_$($seen[$rawName])")
            } else {
                $seen[$rawName] = 1
                $colNames.Add($rawName)
            }
            $colTypes.Add(([string]$col.type).ToLowerInvariant())
        }
    }

    $rows = [System.Collections.Generic.List[object]]::new()
    $truncated = $false
    if ($data -and $data.PSObject.Properties['rowset'] -and $null -ne $data.rowset) {
        foreach ($rawRow in @($data.rowset)) {
            if ($rows.Count -ge $MaxRows) {
                $truncated = $true
                break
            }
            $rowObj = [ordered]@{}
            for ($i = 0; $i -lt $colNames.Count; $i++) {
                $rowObj[$colNames[$i]] = ConvertFrom-SfRowsetValue -Value $rawRow[$i] -ColType $colTypes[$i]
            }
            $rows.Add($rowObj)
        }
    }
    if ($data -and $data.PSObject.Properties['chunks'] -and @($data.chunks).Count -gt 0) {
        $truncated = $true
    }

    $sw.Stop()
    return [ordered]@{
        ok        = $true
        mode      = 'session'
        elapsedMs = [int]$sw.ElapsedMilliseconds
        queryId   = if ($data -and $data.PSObject.Properties['queryId']) { [string]$data.queryId } else { $null }
        columns   = @($colNames.ToArray())
        rowCount  = $rows.Count
        truncated = $truncated
        rows      = @($rows.ToArray())
    }
}

function Invoke-SnowflakeRestQuery {
    param(
        [Parameter(Mandatory)]$Config,
        [Parameter(Mandatory)][string]$Sql,
        [int]$MaxRows = 200,
        [int]$TimeoutSeconds = 60
    )

    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $baseUri = "https://$($Config.server)/api/v2/statements"
    $headers = @{
        'Authorization'                        = "Bearer $($Config.pat)"
        'X-Snowflake-Authorization-Token-Type' = 'PROGRAMMATIC_ACCESS_TOKEN'
        'Accept'                               = 'application/json'
        'Content-Type'                         = 'application/json'
        'User-Agent'                           = 'DeepWork-Snowflake-MCP/1.0'
    }

    $body = [ordered]@{
        statement = $Sql
        timeout   = $TimeoutSeconds
    }
    if (-not [string]::IsNullOrWhiteSpace($Config.database))  { $body['database']  = $Config.database }
    if (-not [string]::IsNullOrWhiteSpace($Config.schema))    { $body['schema']    = $Config.schema }
    if (-not [string]::IsNullOrWhiteSpace($Config.warehouse)) { $body['warehouse'] = $Config.warehouse }
    if (-not [string]::IsNullOrWhiteSpace($Config.role))      { $body['role']      = $Config.role }

    $jsonBody = $body | ConvertTo-Json -Depth 5
    $resp = Invoke-RestMethod -Method Post -Uri $baseUri -Headers $headers -Body $jsonBody -TimeoutSec ($TimeoutSeconds + 15)

    # Poll statement handle if Snowflake returns async in-progress status
    $pollDeadline = (Get-Date).AddSeconds($TimeoutSeconds)
    while ($resp.PSObject.Properties['statementHandle'] -and
           -not $resp.PSObject.Properties['data'] -and
           (Get-Date) -lt $pollDeadline) {
        Start-Sleep -Milliseconds 500
        $handle = [string]$resp.statementHandle
        $resp = Invoke-RestMethod -Method Get -Uri "$baseUri/$handle" -Headers $headers -TimeoutSec 30
    }

    $colNames = [System.Collections.Generic.List[string]]::new()
    $colTypes = [System.Collections.Generic.List[string]]::new()
    if ($resp.PSObject.Properties['resultSetMetaData'] -and $null -ne $resp.resultSetMetaData.rowType) {
        foreach ($col in @($resp.resultSetMetaData.rowType)) {
            $colNames.Add([string]$col.name)
            $colTypes.Add(([string]$col.type).ToLowerInvariant())
        }
    }

    $rows = [System.Collections.Generic.List[object]]::new()
    $truncated = $false
    if ($resp.PSObject.Properties['data'] -and $null -ne $resp.data) {
        foreach ($rawRow in @($resp.data)) {
            if ($rows.Count -ge $MaxRows) {
                $truncated = $true
                break
            }
            $rowObj = [ordered]@{}
            for ($i = 0; $i -lt $colNames.Count; $i++) {
                $rowObj[$colNames[$i]] = ConvertFrom-SfRowsetValue -Value $rawRow[$i] -ColType $colTypes[$i]
            }
            $rows.Add($rowObj)
        }
    }

    $sw.Stop()
    return [ordered]@{
        ok              = $true
        mode            = 'rest'
        elapsedMs       = [int]$sw.ElapsedMilliseconds
        statementHandle = if ($resp.PSObject.Properties['statementHandle']) { [string]$resp.statementHandle } else { $null }
        columns         = @($colNames.ToArray())
        rowCount        = $rows.Count
        truncated       = $truncated
        rows            = @($rows.ToArray())
    }
}

function Execute-OdbcUseStatement {
    param(
        [Parameter(Mandatory)]$Conn,
        [Parameter(Mandatory)][string]$Keyword,
        [Parameter(Mandatory)][string]$Identifier
    )
    $safeId = Format-SfIdentifier -Name $Identifier
    $cmd = $Conn.CreateCommand()
    try {
        $cmd.CommandText = "USE $Keyword $safeId"
        $cmd.CommandTimeout = 30
        [void]$cmd.ExecuteNonQuery()
    } finally {
        $cmd.Dispose()
    }
}

function Invoke-SnowflakeQuery {
    param(
        [Parameter(Mandatory)][string]$Sql,
        [int]$MaxRows = 200,
        [int]$TimeoutSeconds = 60,
        [switch]$AllowWrite,
        [string]$Mode = 'auto',
        [string]$Server = '',
        [string]$User = '',
        [string]$Role = '',
        [string]$Warehouse = '',
        [string]$Database = '',
        [string]$Schema = ''
    )

    Assert-SqlAllowed -SqlText $Sql -AllowWrite:$AllowWrite
    $clampedMax = [Math]::Min([Math]::Max($MaxRows, 1), 5000)
    $cfg = Get-SnowflakeConfig -Server $Server -User $User -Role $Role -Warehouse $Warehouse -Database $Database -Schema $Schema -Mode $Mode
    $resolvedMode = Resolve-SnowflakeMode -Config $cfg

    if ($resolvedMode -eq 'rest') {
        return Invoke-SnowflakeRestQuery -Config $cfg -Sql $Sql -MaxRows $clampedMax -TimeoutSeconds $TimeoutSeconds
    }
    if ($resolvedMode -eq 'session') {
        return Invoke-SnowflakeSessionQuery -Config $cfg -Sql $Sql -MaxRows $clampedMax -TimeoutSeconds $TimeoutSeconds -Role $Role -Warehouse $Warehouse -Database $Database -Schema $Schema
    }

    # In ODBC mode, apply per-query context overrides if explicitly passed
    $conn = Get-SnowflakeOdbcConnection -Config $cfg
    if (-not [string]::IsNullOrWhiteSpace($Role))      { Execute-OdbcUseStatement -Conn $conn -Keyword 'ROLE'      -Identifier $Role }
    if (-not [string]::IsNullOrWhiteSpace($Warehouse)) { Execute-OdbcUseStatement -Conn $conn -Keyword 'WAREHOUSE' -Identifier $Warehouse }
    if (-not [string]::IsNullOrWhiteSpace($Database))  { Execute-OdbcUseStatement -Conn $conn -Keyword 'DATABASE'  -Identifier $Database }
    if (-not [string]::IsNullOrWhiteSpace($Schema))    { Execute-OdbcUseStatement -Conn $conn -Keyword 'SCHEMA'    -Identifier $Schema }

    return Invoke-SnowflakeOdbcQuery -Config $cfg -Sql $Sql -MaxRows $clampedMax -TimeoutSeconds $TimeoutSeconds
}

function Get-SnowflakeStatus {
    param(
        [string]$Mode = 'auto',
        [string]$Server = '',
        [string]$User = '',
        [string]$Role = '',
        [string]$Warehouse = '',
        [string]$Database = '',
        [string]$Schema = ''
    )
    $sql = @"
SELECT
    CURRENT_USER() AS CURRENT_USER,
    CURRENT_ACCOUNT() AS CURRENT_ACCOUNT,
    CURRENT_ROLE() AS CURRENT_ROLE,
    CURRENT_WAREHOUSE() AS CURRENT_WAREHOUSE,
    CURRENT_DATABASE() AS CURRENT_DATABASE,
    CURRENT_SCHEMA() AS CURRENT_SCHEMA,
    CURRENT_VERSION() AS CURRENT_VERSION,
    CURRENT_AVAILABLE_ROLES() AS AVAILABLE_ROLES
"@
    $res = Invoke-SnowflakeQuery -Sql $sql -MaxRows 1 -Mode $Mode -Server $Server -User $User -Role $Role -Warehouse $Warehouse -Database $Database -Schema $Schema
    $cfg = Get-SnowflakeConfig -Server $Server -User $User -Role $Role -Warehouse $Warehouse -Database $Database -Schema $Schema -Mode $Mode
    return [ordered]@{
        ok        = $true
        mode      = $res.mode
        server    = $cfg.server
        elapsedMs = $res.elapsedMs
        context   = if ($res.rows.Count -gt 0) { $res.rows[0] } else { $null }
    }
}

function Set-SnowflakeContext {
    param(
        [string]$Role = '',
        [string]$Warehouse = '',
        [string]$Database = '',
        [string]$Schema = '',
        [string]$Mode = 'auto'
    )
    if ([string]::IsNullOrWhiteSpace($Role) -and
        [string]::IsNullOrWhiteSpace($Warehouse) -and
        [string]::IsNullOrWhiteSpace($Database) -and
        [string]::IsNullOrWhiteSpace($Schema)) {
        throw 'Provide at least one of Role, Warehouse, Database, or Schema.'
    }

    if (-not [string]::IsNullOrWhiteSpace($Role))      { $Script:SfSessionOverrides.role      = $Role.Trim() }
    if (-not [string]::IsNullOrWhiteSpace($Warehouse)) { $Script:SfSessionOverrides.warehouse = $Warehouse.Trim() }
    if (-not [string]::IsNullOrWhiteSpace($Database))  { $Script:SfSessionOverrides.database  = $Database.Trim() }
    if (-not [string]::IsNullOrWhiteSpace($Schema))    { $Script:SfSessionOverrides.schema    = $Schema.Trim() }

    $cfg = Get-SnowflakeConfig -Mode $Mode
    $resolvedMode = Resolve-SnowflakeMode -Config $cfg

    if ($resolvedMode -eq 'odbc') {
        $conn = Get-SnowflakeOdbcConnection -Config $cfg
        if (-not [string]::IsNullOrWhiteSpace($Role))      { Execute-OdbcUseStatement -Conn $conn -Keyword 'ROLE'      -Identifier $Role }
        if (-not [string]::IsNullOrWhiteSpace($Warehouse)) { Execute-OdbcUseStatement -Conn $conn -Keyword 'WAREHOUSE' -Identifier $Warehouse }
        if (-not [string]::IsNullOrWhiteSpace($Database))  { Execute-OdbcUseStatement -Conn $conn -Keyword 'DATABASE'  -Identifier $Database }
        if (-not [string]::IsNullOrWhiteSpace($Schema))    { Execute-OdbcUseStatement -Conn $conn -Keyword 'SCHEMA'    -Identifier $Schema }
    } elseif ($resolvedMode -eq 'session') {
        $sess = Load-SfSession
        $updated = [ordered]@{
            server      = [string]$sess.server
            account     = [string]$sess.account
            user        = [string]$sess.user
            token       = [string]$sess.token
            masterToken = [string]$sess.masterToken
            idToken     = if ($sess.PSObject.Properties['idToken']) { [string]$sess.idToken } else { '' }
            role        = if (-not [string]::IsNullOrWhiteSpace($Role)) { $Role.Trim() } elseif ($sess.PSObject.Properties['role']) { [string]$sess.role } else { '' }
            warehouse   = if (-not [string]::IsNullOrWhiteSpace($Warehouse)) { $Warehouse.Trim() } elseif ($sess.PSObject.Properties['warehouse']) { [string]$sess.warehouse } else { '' }
            database    = if (-not [string]::IsNullOrWhiteSpace($Database)) { $Database.Trim() } elseif ($sess.PSObject.Properties['database']) { [string]$sess.database } else { '' }
            schema      = if (-not [string]::IsNullOrWhiteSpace($Schema)) { $Schema.Trim() } elseif ($sess.PSObject.Properties['schema']) { [string]$sess.schema } else { '' }
            createdAt   = if ($sess.PSObject.Properties['createdAt']) { [string]$sess.createdAt } else { (Get-Date).ToUniversalTime().ToString('o') }
            renewedAt   = (Get-Date).ToUniversalTime().ToString('o')
        }
        Save-SfSession -SessionData $updated
    }

    return Get-SnowflakeStatus -Mode $Mode
}

function Get-SnowflakeDatabases {
    param([string]$Like = '', [int]$MaxRows = 500, [string]$Mode = 'auto')
    $sql = 'SHOW DATABASES'
    if (-not [string]::IsNullOrWhiteSpace($Like)) {
        $sql += ' LIKE ' + (Format-SfStringLiteral -Value $Like)
    }
    return Invoke-SnowflakeQuery -Sql $sql -MaxRows $MaxRows -Mode $Mode
}

function Get-SnowflakeSchemas {
    param([Parameter(Mandatory)][string]$Database, [string]$Like = '', [int]$MaxRows = 500, [string]$Mode = 'auto')
    $dbId = Format-SfIdentifier -Name $Database
    $sql = "SHOW SCHEMAS IN DATABASE $dbId"
    if (-not [string]::IsNullOrWhiteSpace($Like)) {
        $sql += ' LIKE ' + (Format-SfStringLiteral -Value $Like)
    }
    return Invoke-SnowflakeQuery -Sql $sql -MaxRows $MaxRows -Mode $Mode
}

function Get-SnowflakeTables {
    param(
        [Parameter(Mandatory)][string]$Database,
        [Parameter(Mandatory)][string]$Schema,
        [switch]$IncludeViews,
        [string]$Like = '',
        [int]$MaxRows = 500,
        [string]$Mode = 'auto'
    )
    $dbId = Format-SfIdentifier -Name $Database
    $schId = Format-SfIdentifier -Name $Schema
    $kind = if ($IncludeViews) { 'OBJECTS' } else { 'TABLES' }
    $sql = "SHOW $kind IN $dbId.$schId"
    if (-not [string]::IsNullOrWhiteSpace($Like)) {
        $sql += ' LIKE ' + (Format-SfStringLiteral -Value $Like)
    }
    return Invoke-SnowflakeQuery -Sql $sql -MaxRows $MaxRows -Mode $Mode
}

function Get-SnowflakeTableDescription {
    param(
        [Parameter(Mandatory)][string]$Database,
        [Parameter(Mandatory)][string]$Schema,
        [Parameter(Mandatory)][string]$Table,
        [int]$MaxRows = 500,
        [string]$Mode = 'auto'
    )
    $dbId = Format-SfIdentifier -Name $Database
    $schId = Format-SfIdentifier -Name $Schema
    $tblId = Format-SfIdentifier -Name $Table
    $sql = "DESCRIBE TABLE $dbId.$schId.$tblId"
    return Invoke-SnowflakeQuery -Sql $sql -MaxRows $MaxRows -Mode $Mode
}

function Get-SnowflakeWarehouses {
    param([int]$MaxRows = 200, [string]$Mode = 'auto')
    return Invoke-SnowflakeQuery -Sql 'SHOW WAREHOUSES' -MaxRows $MaxRows -Mode $Mode
}

function Get-SnowflakeRoles {
    param([int]$MaxRows = 200, [string]$Mode = 'auto')
    return Invoke-SnowflakeQuery -Sql 'SHOW ROLES' -MaxRows $MaxRows -Mode $Mode
}

# Only run CLI entrypoint when invoked directly (not when dot-sourced by snowflake_mcp.ps1)
if ($MyInvocation.InvocationName -ne '.') {
    $result = switch ($Action) {
        'login'       { Connect-SnowflakeSession -Server $Server -User $User -Role $Role -Warehouse $Warehouse -Database $Database -Schema $Schema -SsoUrlFile $SsoUrlFile -NoAutoOpen:$NoAutoOpen -LoginTimeoutSeconds $LoginTimeoutSeconds }
        'status'      { Get-SnowflakeStatus -Mode $Mode -Server $Server -User $User -Role $Role -Warehouse $Warehouse -Database $Database -Schema $Schema }
        'query'       { Invoke-SnowflakeQuery -Sql $Sql -MaxRows $MaxRows -AllowWrite:$AllowWrite -Mode $Mode -Server $Server -User $User -Role $Role -Warehouse $Warehouse -Database $Database -Schema $Schema }
        'databases'   { Get-SnowflakeDatabases -Like $Like -MaxRows $MaxRows -Mode $Mode }
        'schemas'     { Get-SnowflakeSchemas -Database $Database -Like $Like -MaxRows $MaxRows -Mode $Mode }
        'tables'      { Get-SnowflakeTables -Database $Database -Schema $Schema -IncludeViews:$IncludeViews -Like $Like -MaxRows $MaxRows -Mode $Mode }
        'describe'    { Get-SnowflakeTableDescription -Database $Database -Schema $Schema -Table $Table -MaxRows $MaxRows -Mode $Mode }
        'warehouses'  { Get-SnowflakeWarehouses -MaxRows $MaxRows -Mode $Mode }
        'roles'       { Get-SnowflakeRoles -MaxRows $MaxRows -Mode $Mode }
        'set-context' { Set-SnowflakeContext -Role $Role -Warehouse $Warehouse -Database $Database -Schema $Schema -Mode $Mode }
    }

    if ($Json) {
        $result | ConvertTo-Json -Depth 15
    } else {
        if ($result -is [System.Collections.IDictionary] -and $result.Contains('rows')) {
            Write-Host "OK ($($result.mode), $($result.elapsedMs) ms, rows=$($result.rowCount), truncated=$($result.truncated))"
            if ($result.rowCount -gt 0) {
                $result.rows | ForEach-Object { [PSCustomObject]$_ } | Format-Table -AutoSize
            }
        } else {
            $result | ConvertTo-Json -Depth 15
        }
    }
}
