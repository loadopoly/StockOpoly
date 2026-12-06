#Requires -Version 5.1
<#
.SYNOPSIS
    DeepWork Snowflake Stdio MCP Server (JSON-RPC 2.0, PowerShell 5.1+, zero external dependencies).
.DESCRIPTION
    Exposes Snowflake querying and metadata inspection tools over stdio MCP, backed by
    tools\snowflake_client.ps1 (ODBC via SnowflakeDSIIDriver with externalbrowser SSO + token cache,
    or Snowflake SQL REST API v2 when SNOWFLAKE_PAT is configured).
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

[Console]::InputEncoding  = New-Object System.Text.UTF8Encoding($false)
[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)

$Script:DeepWorkRoot = if ($env:DEEPWORK_ROOT -and (Test-Path $env:DEEPWORK_ROOT)) {
    $env:DEEPWORK_ROOT
} else {
    Split-Path -Parent $PSScriptRoot
}
$Script:ClientScript = Join-Path $Script:DeepWorkRoot 'tools\snowflake_client.ps1'
$Script:AuditLogFile = Join-Path $Script:DeepWorkRoot 'logs\agentic_audit.jsonl'

. $Script:ClientScript

function Get-Arg {
    param($Obj, [string]$Prop, $Default = $null)
    if ($null -eq $Obj) { return $Default }
    $p = $Obj.PSObject.Properties[$Prop]
    if ($null -ne $p -and $null -ne $p.Value) { return $p.Value }
    return $Default
}

function Write-AuditEvent {
    param([string]$Action, [hashtable]$Details)
    try {
        $logDir = Split-Path -Parent $Script:AuditLogFile
        if (-not (Test-Path $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null }
        $entry = [ordered]@{
            timestamp = (Get-Date).ToUniversalTime().ToString('o')
            source    = 'snowflake-mcp'
            action    = $Action
            details   = $Details
        }
        [System.IO.File]::AppendAllText(
            $Script:AuditLogFile,
            (($entry | ConvertTo-Json -Compress -Depth 8) + "`n"),
            (New-Object System.Text.UTF8Encoding($false))
        )
    } catch {}
}

function Get-ToolsSchema {
    $tools = @(
        @{
            name        = 'snowflake_status'
            description = 'Check Snowflake connection status and return current user, account, role, warehouse, database, schema, Snowflake version, and available roles.'
            inputSchema = @{
                type       = 'object'
                properties = @{}
            }
        },
        @{
            name        = 'snowflake_query'
            description = 'Execute a SQL query against Snowflake and return structured JSON rows. Read-only by default (SELECT, WITH, SHOW, DESCRIBE, EXPLAIN, LIST); set allow_write=true for DDL/DML.'
            inputSchema = @{
                type       = 'object'
                required   = @('sql')
                properties = @{
                    sql         = @{ type = 'string'; description = 'Single SQL statement to execute.' }
                    max_rows    = @{ type = 'integer'; description = 'Maximum rows to return (default 200, max 5000).' }
                    role        = @{ type = 'string'; description = 'Optional Snowflake role override for this query.' }
                    warehouse   = @{ type = 'string'; description = 'Optional Snowflake warehouse override for this query.' }
                    database    = @{ type = 'string'; description = 'Optional Snowflake database override for this query.' }
                    schema      = @{ type = 'string'; description = 'Optional Snowflake schema override for this query.' }
                    allow_write = @{ type = 'boolean'; description = 'Allow non-read-only SQL statements (default false).' }
                }
            }
        },
        @{
            name        = 'snowflake_set_context'
            description = 'Set the active session role, warehouse, database, and/or schema for subsequent queries.'
            inputSchema = @{
                type       = 'object'
                properties = @{
                    role      = @{ type = 'string'; description = 'Snowflake role name.' }
                    warehouse = @{ type = 'string'; description = 'Snowflake warehouse name.' }
                    database  = @{ type = 'string'; description = 'Snowflake database name.' }
                    schema    = @{ type = 'string'; description = 'Snowflake schema name.' }
                }
            }
        },
        @{
            name        = 'snowflake_list_databases'
            description = 'List accessible Snowflake databases (optionally filtered with SQL LIKE pattern).'
            inputSchema = @{
                type       = 'object'
                properties = @{
                    like = @{ type = 'string'; description = 'Optional SQL LIKE pattern (e.g. %INVENTORY%).' }
                }
            }
        },
        @{
            name        = 'snowflake_list_schemas'
            description = 'List schemas in a Snowflake database.'
            inputSchema = @{
                type       = 'object'
                required   = @('database')
                properties = @{
                    database = @{ type = 'string'; description = 'Target database name.' }
                    like     = @{ type = 'string'; description = 'Optional SQL LIKE pattern.' }
                }
            }
        },
        @{
            name        = 'snowflake_list_tables'
            description = 'List tables (and optionally views) in a Snowflake database and schema.'
            inputSchema = @{
                type       = 'object'
                required   = @('database', 'schema')
                properties = @{
                    database      = @{ type = 'string'; description = 'Target database name.' }
                    schema        = @{ type = 'string'; description = 'Target schema name.' }
                    include_views = @{ type = 'boolean'; description = 'Include views as well as tables (SHOW OBJECTS).' }
                    like          = @{ type = 'string'; description = 'Optional SQL LIKE pattern.' }
                }
            }
        },
        @{
            name        = 'snowflake_describe_table'
            description = 'Describe columns and types of a Snowflake table or view.'
            inputSchema = @{
                type       = 'object'
                required   = @('database', 'schema', 'table')
                properties = @{
                    database = @{ type = 'string'; description = 'Database name.' }
                    schema   = @{ type = 'string'; description = 'Schema name.' }
                    table    = @{ type = 'string'; description = 'Table or view name.' }
                }
            }
        },
        @{
            name        = 'snowflake_list_warehouses'
            description = 'List Snowflake virtual warehouses visible to the current role.'
            inputSchema = @{
                type       = 'object'
                properties = @{}
            }
        },
        @{
            name        = 'snowflake_list_roles'
            description = 'List Snowflake roles visible to the current session.'
            inputSchema = @{
                type       = 'object'
                properties = @{}
            }
        }
    )
    return ,$tools
}

function Invoke-SnowflakeMcpTool {
    param(
        [Parameter(Mandatory)][string]$Name,
        $ToolArgs
    )

    switch ($Name) {
        'snowflake_status' {
            $res = Get-SnowflakeStatus
            Write-AuditEvent -Action 'snowflake_status' -Details @{ mode = $res.mode; ok = $true }
            return $res
        }
        'snowflake_query' {
            $sql        = [string](Get-Arg $ToolArgs 'sql' '')
            $maxRows    = [int](Get-Arg $ToolArgs 'max_rows' 200)
            $role       = [string](Get-Arg $ToolArgs 'role' '')
            $warehouse  = [string](Get-Arg $ToolArgs 'warehouse' '')
            $database   = [string](Get-Arg $ToolArgs 'database' '')
            $schema     = [string](Get-Arg $ToolArgs 'schema' '')
            $allowWrite = [bool](Get-Arg $ToolArgs 'allow_write' $false)

            $res = Invoke-SnowflakeQuery -Sql $sql -MaxRows $maxRows -AllowWrite:$allowWrite -Role $role -Warehouse $warehouse -Database $database -Schema $schema
            Write-AuditEvent -Action 'snowflake_query' -Details @{
                mode       = $res.mode
                rowCount   = $res.rowCount
                truncated  = $res.truncated
                elapsedMs  = $res.elapsedMs
                allowWrite = $allowWrite
            }
            return $res
        }
        'snowflake_set_context' {
            $role      = [string](Get-Arg $ToolArgs 'role' '')
            $warehouse = [string](Get-Arg $ToolArgs 'warehouse' '')
            $database  = [string](Get-Arg $ToolArgs 'database' '')
            $schema    = [string](Get-Arg $ToolArgs 'schema' '')
            $res = Set-SnowflakeContext -Role $role -Warehouse $warehouse -Database $database -Schema $schema
            Write-AuditEvent -Action 'snowflake_set_context' -Details @{ role = $role; warehouse = $warehouse; database = $database; schema = $schema }
            return $res
        }
        'snowflake_list_databases' {
            $like = [string](Get-Arg $ToolArgs 'like' '')
            $res = Get-SnowflakeDatabases -Like $like
            Write-AuditEvent -Action 'snowflake_list_databases' -Details @{ rowCount = $res.rowCount }
            return $res
        }
        'snowflake_list_schemas' {
            $db   = [string](Get-Arg $ToolArgs 'database' '')
            $like = [string](Get-Arg $ToolArgs 'like' '')
            $res = Get-SnowflakeSchemas -Database $db -Like $like
            Write-AuditEvent -Action 'snowflake_list_schemas' -Details @{ database = $db; rowCount = $res.rowCount }
            return $res
        }
        'snowflake_list_tables' {
            $db           = [string](Get-Arg $ToolArgs 'database' '')
            $schema       = [string](Get-Arg $ToolArgs 'schema' '')
            $includeViews = [bool](Get-Arg $ToolArgs 'include_views' $false)
            $like         = [string](Get-Arg $ToolArgs 'like' '')
            $res = Get-SnowflakeTables -Database $db -Schema $schema -IncludeViews:$includeViews -Like $like
            Write-AuditEvent -Action 'snowflake_list_tables' -Details @{ database = $db; schema = $schema; rowCount = $res.rowCount }
            return $res
        }
        'snowflake_describe_table' {
            $db     = [string](Get-Arg $ToolArgs 'database' '')
            $schema = [string](Get-Arg $ToolArgs 'schema' '')
            $table  = [string](Get-Arg $ToolArgs 'table' '')
            $res = Get-SnowflakeTableDescription -Database $db -Schema $schema -Table $table
            Write-AuditEvent -Action 'snowflake_describe_table' -Details @{ database = $db; schema = $schema; table = $table; rowCount = $res.rowCount }
            return $res
        }
        'snowflake_list_warehouses' {
            $res = Get-SnowflakeWarehouses
            Write-AuditEvent -Action 'snowflake_list_warehouses' -Details @{ rowCount = $res.rowCount }
            return $res
        }
        'snowflake_list_roles' {
            $res = Get-SnowflakeRoles
            Write-AuditEvent -Action 'snowflake_list_roles' -Details @{ rowCount = $res.rowCount }
            return $res
        }
        default {
            throw "Unknown Snowflake MCP tool: '$Name'"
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
    try {
        $req = $line | ConvertFrom-Json
    } catch {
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
                    serverInfo      = [ordered]@{ name = 'snowflake-deepwork'; version = '1.0.0' }
                })
            }
            'ping' {
                Send-JsonRpcResponse -Id $id -Result @{}
            }
            'tools/list' {
                Send-JsonRpcResponse -Id $id -Result ([ordered]@{ tools = (Get-ToolsSchema) })
            }
            'tools/call' {
                $toolName = [string]$req.params.name
                $toolArgs = if ($req.params.PSObject.Properties['arguments'] -and $null -ne $req.params.arguments) {
                    $req.params.arguments
                } else {
                    [PSCustomObject]@{}
                }
                try {
                    $data = Invoke-SnowflakeMcpTool -Name $toolName -ToolArgs $toolArgs
                    $text = if ($data -is [string]) { $data } else { ($data | ConvertTo-Json -Compress -Depth 15) }
                    Send-JsonRpcResponse -Id $id -Result ([ordered]@{
                        content = @([ordered]@{ type = 'text'; text = $text })
                        isError = $false
                    })
                } catch {
                    Write-AuditEvent -Action 'tool_error' -Details @{ tool = $toolName; error = $_.Exception.Message }
                    Send-JsonRpcResponse -Id $id -Result ([ordered]@{
                        content = @([ordered]@{ type = 'text'; text = "Snowflake MCP error ($toolName): $($_.Exception.Message)" })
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
