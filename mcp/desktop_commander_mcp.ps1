#Requires -Version 5.1
<#
.SYNOPSIS
    DeepWork Desktop Commander-Compatible MCP Server (Stdio JSON-RPC 2.0, zero external dependencies).
.DESCRIPTION
    Implements the core @wonderwhy-er/desktop-commander MCP tool contract natively on Windows PowerShell 5.1+
    so DeepWork & M365 Copilot / BizChat workflows can perform local filesystem ops, surgical edit_block diffs,
    recursive search, and guarded process execution immediately without requiring Node.js.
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
$Script:ConfigFile   = Join-Path $Script:DeepWorkRoot 'config\desktop_commander.json'
$Script:AuditLogFile = Join-Path $Script:DeepWorkRoot 'logs\agentic_audit.jsonl'

function Get-Arg {
    param($Obj, [string]$Prop, $Default = $null)
    if ($null -eq $Obj) { return $Default }
    $p = $Obj.PSObject.Properties[$Prop]
    if ($null -ne $p -and $null -ne $p.Value) { return $p.Value }
    return $Default
}

function Write-AuditEvent([string]$Action, [hashtable]$Details) {
    try {
        $logDir = Split-Path -Parent $Script:AuditLogFile
        if (-not (Test-Path $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null }
        $entry = [ordered]@{
            timestamp = (Get-Date).ToUniversalTime().ToString('o')
            source    = 'desktop-commander-mcp'
            action    = $Action
            details   = $Details
        }
        [System.IO.File]::AppendAllText($Script:AuditLogFile, (($entry | ConvertTo-Json -Compress -Depth 8) + "`n"), (New-Object System.Text.UTF8Encoding($false)))
    } catch {}
}

function Get-DcConfig {
    if (-not (Test-Path $Script:ConfigFile)) {
        return [ordered]@{
            defaultShell       = 'powershell.exe'
            fileReadLineLimit  = 1000
            fileWriteLineLimit = 200
            allowedDirectories = @($Script:DeepWorkRoot)
            blockedCommands    = @('format', 'diskpart', 'shutdown', 'stop-computer', 'restart-computer')
        }
    }
    return (Get-Content -Raw -Path $Script:ConfigFile -Encoding UTF8 | ConvertFrom-Json)
}

function Assert-PathAllowed([string]$PathToCheck) {
    if ([string]::IsNullOrWhiteSpace($PathToCheck)) { throw 'Path is required.' }
    $full = [System.IO.Path]::GetFullPath($PathToCheck)
    $cfg = Get-DcConfig
    $allowed = @($cfg.allowedDirectories)
    if ($allowed.Count -eq 0) { return $full }
    foreach ($dir in $allowed) {
        $normDir = [System.IO.Path]::GetFullPath([string]$dir).TrimEnd('\')
        if ($full.Equals($normDir, [System.StringComparison]::OrdinalIgnoreCase) -or
            $full.StartsWith("$normDir\", [System.StringComparison]::OrdinalIgnoreCase)) {
            return $full
        }
    }
    throw "Access denied by Desktop Commander allowedDirectories policy: '$full'. Update config/desktop_commander.json or call set_config_value."
}

function Assert-CommandAllowed([string]$CommandText) {
    $cfg = Get-DcConfig
    $lower = $CommandText.ToLowerInvariant()
    foreach ($blocked in @($cfg.blockedCommands)) {
        if (-not [string]::IsNullOrWhiteSpace($blocked) -and $lower.Contains(([string]$blocked).ToLowerInvariant())) {
            throw "Blocked by Desktop Commander blockedCommands policy: matched '$blocked'"
        }
    }
}

function Get-ToolsSchema {
    return @(
        @{
            name        = 'get_config'
            description = 'Get the current Desktop Commander MCP configuration (allowedDirectories, blockedCommands, defaultShell, fileReadLineLimit).'
            inputSchema = @{ type = 'object'; properties = @{} }
        },
        @{
            name        = 'set_config_value'
            description = 'Update a Desktop Commander MCP configuration key (e.g. fileReadLineLimit, allowedDirectories, blockedCommands).'
            inputSchema = @{
                type       = 'object'
                required   = @('key', 'value')
                properties = @{
                    key   = @{ type = 'string'; description = 'Config property name.' }
                    value = @{ description = 'New JSON value for the property.' }
                }
            }
        },
        @{
            name        = 'list_directory'
            description = 'List files and subdirectories inside an allowed directory path.'
            inputSchema = @{
                type       = 'object'
                required   = @('path')
                properties = @{
                    path  = @{ type = 'string'; description = 'Directory path to list.' }
                    depth = @{ type = 'integer'; description = 'Optional recursion depth (default 1, max 4).' }
                }
            }
        },
        @{
            name        = 'get_file_info'
            description = 'Get metadata (size, timestamps, line count, extension) for a file or directory.'
            inputSchema = @{
                type       = 'object'
                required   = @('path')
                properties = @{
                    path = @{ type = 'string'; description = 'Target file or directory path.' }
                }
            }
        },
        @{
            name        = 'read_file'
            description = 'Read a text file with optional line offset and length bounds.'
            inputSchema = @{
                type       = 'object'
                required   = @('path')
                properties = @{
                    path   = @{ type = 'string'; description = 'File path inside allowedDirectories.' }
                    offset = @{ type = 'integer'; description = '0-based starting line index (default 0).' }
                    length = @{ type = 'integer'; description = 'Maximum lines to read (default from config).' }
                }
            }
        },
        @{
            name        = 'write_file'
            description = 'Write or append UTF-8 text content to a file inside allowedDirectories.'
            inputSchema = @{
                type       = 'object'
                required   = @('path', 'content')
                properties = @{
                    path    = @{ type = 'string'; description = 'Target file path.' }
                    content = @{ type = 'string'; description = 'UTF-8 content to write.' }
                    mode    = @{ type = 'string'; enum = @('rewrite', 'append'); description = 'rewrite (default) or append.' }
                }
            }
        },
        @{
            name        = 'edit_block'
            description = 'Apply a surgical exact-string replacement inside an existing file.'
            inputSchema = @{
                type       = 'object'
                required   = @('file_path', 'old_string', 'new_string')
                properties = @{
                    file_path             = @{ type = 'string'; description = 'File path to edit.' }
                    old_string            = @{ type = 'string'; description = 'Exact text to replace.' }
                    new_string            = @{ type = 'string'; description = 'Replacement text.' }
                    expected_replacements = @{ type = 'integer'; description = 'Expected match count (default 1).' }
                }
            }
        },
        @{
            name        = 'start_search'
            description = 'Search files by name or text content inside an allowed directory.'
            inputSchema = @{
                type       = 'object'
                required   = @('path', 'pattern')
                properties = @{
                    path       = @{ type = 'string'; description = 'Root directory to search.' }
                    pattern    = @{ type = 'string'; description = 'Substring or regex pattern.' }
                    searchType = @{ type = 'string'; enum = @('files', 'content'); description = 'Search filenames ("files") or file text ("content"). Defaults to "files".' }
                    maxResults = @{ type = 'integer'; description = 'Maximum matches to return (default 50).' }
                }
            }
        },
        @{
            name        = 'start_process'
            description = 'Execute a guarded shell command on the local workstation and capture stdout, stderr, and exit code.'
            inputSchema = @{
                type       = 'object'
                required   = @('command')
                properties = @{
                    command    = @{ type = 'string'; description = 'PowerShell command to execute.' }
                    cwd        = @{ type = 'string'; description = 'Working directory inside allowedDirectories (defaults to DeepWork root).' }
                    timeout_ms = @{ type = 'integer'; description = 'Timeout in milliseconds (default 15000, max 60000).' }
                }
            }
        },
        @{
            name        = 'list_processes'
            description = 'List running system processes (optionally filtered by name) for workstation diagnostics.'
            inputSchema = @{
                type       = 'object'
                properties = @{
                    filter = @{ type = 'string'; description = 'Optional regex filter on process name.' }
                    limit  = @{ type = 'integer'; description = 'Maximum processes to return (default 30).' }
                }
            }
        }
    )
}

function Invoke-DcTool {
    param([string]$Name, $ToolArgs)
    if ($null -eq $ToolArgs) { $ToolArgs = [PSCustomObject]@{} }

    switch ($Name) {
        'get_config' {
            return (Get-DcConfig)
        }

        'set_config_value' {
            $key = [string](Get-Arg $ToolArgs 'key' '')
            $allowedKeys = @('defaultShell', 'fileReadLineLimit', 'fileWriteLineLimit', 'allowedDirectories', 'blockedCommands')
            if ($key -notin $allowedKeys) {
                throw "Unsupported config key '$key'. Allowed keys: $($allowedKeys -join ', ')"
            }
            $val = Get-Arg $ToolArgs 'value' $null
            $cfg = Get-DcConfig
            $out = [ordered]@{}
            foreach ($p in $cfg.PSObject.Properties) { $out[$p.Name] = $p.Value }
            $out[$key] = $val
            [System.IO.File]::WriteAllText($Script:ConfigFile, ($out | ConvertTo-Json -Depth 10), (New-Object System.Text.UTF8Encoding($false)))
            Write-AuditEvent -Action 'set_config_value' -Details @{ key = $key }
            return $out
        }

        'list_directory' {
            $dir = Assert-PathAllowed ([string](Get-Arg $ToolArgs 'path' ''))
            if (-not (Test-Path $dir -PathType Container)) { throw "Directory not found: $dir" }
            $depth = [Math]::Min([Math]::Max([int](Get-Arg $ToolArgs 'depth' 1), 1), 4)
            $entries = @(Get-ChildItem -Path $dir -Depth ($depth - 1) -ErrorAction SilentlyContinue | ForEach-Object {
                [ordered]@{
                    name         = $_.Name
                    path         = $_.FullName
                    type         = if ($_.PSIsContainer) { 'DIR' } else { 'FILE' }
                    sizeBytes    = if ($_.PSIsContainer) { 0 } else { $_.Length }
                    lastModified = $_.LastWriteTimeUtc.ToString('o')
                }
            })
            return [ordered]@{
                path    = $dir
                count   = $entries.Count
                entries = $entries
            }
        }

        'get_file_info' {
            $target = Assert-PathAllowed ([string](Get-Arg $ToolArgs 'path' ''))
            if (-not (Test-Path $target)) { throw "Path not found: $target" }
            $item = Get-Item -Path $target
            $info = [ordered]@{
                path         = $item.FullName
                name         = $item.Name
                isDirectory  = $item.PSIsContainer
                sizeBytes    = if ($item.PSIsContainer) { 0 } else { $item.Length }
                extension    = $item.Extension
                createdUtc   = $item.CreationTimeUtc.ToString('o')
                modifiedUtc  = $item.LastWriteTimeUtc.ToString('o')
            }
            return $info
        }

        'read_file' {
            $fp = Assert-PathAllowed ([string](Get-Arg $ToolArgs 'path' ''))
            if (-not (Test-Path $fp -PathType Leaf)) { throw "File not found: $fp" }
            $cfg = Get-DcConfig
            $offset = [Math]::Max([int](Get-Arg $ToolArgs 'offset' 0), 0)
            $limit  = [int](Get-Arg $ToolArgs 'length' ([int]$cfg.fileReadLineLimit))
            $allLines = @([System.IO.File]::ReadAllLines($fp, [System.Text.Encoding]::UTF8))
            $slice = if ($offset -lt $allLines.Count) {
                $end = [Math]::Min($allLines.Count - 1, $offset + $limit - 1)
                @($allLines[$offset..$end])
            } else { @() }
            return [ordered]@{
                path       = $fp
                totalLines = $allLines.Count
                offset     = $offset
                linesRead  = $slice.Count
                content    = ($slice -join "`n")
            }
        }

        'write_file' {
            $fp = Assert-PathAllowed ([string](Get-Arg $ToolArgs 'path' ''))
            $content = [string](Get-Arg $ToolArgs 'content' '')
            $mode = [string](Get-Arg $ToolArgs 'mode' 'rewrite')
            $parent = Split-Path -Parent $fp
            if ($parent -and -not (Test-Path $parent)) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
            $enc = New-Object System.Text.UTF8Encoding($false)
            if ($mode -eq 'append') {
                [System.IO.File]::AppendAllText($fp, $content, $enc)
            } else {
                [System.IO.File]::WriteAllText($fp, $content, $enc)
            }
            Write-AuditEvent -Action 'write_file' -Details @{ path = $fp; mode = $mode; bytes = $content.Length }
            return [ordered]@{ path = $fp; mode = $mode; bytesWritten = $content.Length; written = $true }
        }

        'edit_block' {
            $fp = Assert-PathAllowed ([string](Get-Arg $ToolArgs 'file_path' ''))
            if (-not (Test-Path $fp -PathType Leaf)) { throw "File not found: $fp" }
            $oldStr = [string](Get-Arg $ToolArgs 'old_string' '')
            $newStr = [string](Get-Arg $ToolArgs 'new_string' '')
            $expected = [int](Get-Arg $ToolArgs 'expected_replacements' 1)
            if ([string]::IsNullOrEmpty($oldStr)) { throw 'old_string must not be empty.' }
            $raw = [System.IO.File]::ReadAllText($fp, [System.Text.Encoding]::UTF8)
            $count = ([regex]::Matches($raw, [regex]::Escape($oldStr))).Count
            if ($count -ne $expected) {
                throw "Expected $expected occurrence(s) of old_string in '$fp', found $count."
            }
            $updated = $raw.Replace($oldStr, $newStr)
            [System.IO.File]::WriteAllText($fp, $updated, (New-Object System.Text.UTF8Encoding($false)))
            Write-AuditEvent -Action 'edit_block' -Details @{ path = $fp; replacements = $count }
            return [ordered]@{ file_path = $fp; replacements = $count; updated = $true }
        }

        'start_search' {
            $root = Assert-PathAllowed ([string](Get-Arg $ToolArgs 'path' ''))
            if (-not (Test-Path $root)) { throw "Search path not found: $root" }
            $pattern = [string](Get-Arg $ToolArgs 'pattern' '')
            $searchType = [string](Get-Arg $ToolArgs 'searchType' 'files')
            $maxResults = [Math]::Min([Math]::Max([int](Get-Arg $ToolArgs 'maxResults' 50), 1), 200)
            $results = @()

            if ($searchType -eq 'content') {
                $files = Get-ChildItem -Path $root -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.Length -lt 2MB }
                foreach ($f in $files) {
                    if ($results.Count -ge $maxResults) { break }
                    $hits = Select-String -Path $f.FullName -Pattern $pattern -ErrorAction SilentlyContinue
                    foreach ($h in $hits) {
                        if ($results.Count -ge $maxResults) { break }
                        $results += [ordered]@{ file = $f.FullName; line = $h.LineNumber; match = $h.Line.Trim() }
                    }
                }
            } else {
                $results = @(Get-ChildItem -Path $root -Recurse -ErrorAction SilentlyContinue |
                    Where-Object { $_.Name -match $pattern } |
                    Select-Object -First $maxResults |
                    ForEach-Object { [ordered]@{ name = $_.Name; path = $_.FullName; type = if ($_.PSIsContainer) { 'DIR' } else { 'FILE' } } })
            }

            return [ordered]@{
                path       = $root
                searchType = $searchType
                pattern    = $pattern
                count      = $results.Count
                results    = $results
            }
        }

        'start_process' {
            $cmd = [string](Get-Arg $ToolArgs 'command' '')
            if ([string]::IsNullOrWhiteSpace($cmd)) { throw 'command is required.' }
            Assert-CommandAllowed $cmd
            $cwdArg = [string](Get-Arg $ToolArgs 'cwd' $Script:DeepWorkRoot)
            $cwd = Assert-PathAllowed $cwdArg
            $timeoutMs = [Math]::Min([Math]::Max([int](Get-Arg $ToolArgs 'timeout_ms' 15000), 1000), 60000)

            $psi = New-Object System.Diagnostics.ProcessStartInfo
            $psi.FileName = 'powershell.exe'
            $encoded = [Convert]::ToBase64String([System.Text.Encoding]::Unicode.GetBytes($cmd))
            $psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -EncodedCommand $encoded"
            $psi.WorkingDirectory = $cwd
            $psi.UseShellExecute = $false
            $psi.RedirectStandardOutput = $true
            $psi.RedirectStandardError = $true
            $psi.CreateNoWindow = $true

            $proc = [System.Diagnostics.Process]::Start($psi)
            try {
                $finished = $proc.WaitForExit($timeoutMs)
                if (-not $finished) {
                    $proc.Kill()
                    throw "Process timed out after ${timeoutMs}ms"
                }
                $stdout = $proc.StandardOutput.ReadToEnd()
                $stderr = $proc.StandardError.ReadToEnd()
                Write-AuditEvent -Action 'start_process' -Details @{ cwd = $cwd; exitCode = $proc.ExitCode }
                return [ordered]@{
                    cwd      = $cwd
                    exitCode = $proc.ExitCode
                    stdout   = $stdout
                    stderr   = $stderr
                }
            } finally {
                $proc.Dispose()
            }
        }

        'list_processes' {
            $filter = [string](Get-Arg $ToolArgs 'filter' '')
            $limit  = [Math]::Min([Math]::Max([int](Get-Arg $ToolArgs 'limit' 30), 1), 100)
            $procs = Get-Process | Where-Object { -not $filter -or $_.ProcessName -match $filter } | Select-Object -First $limit
            return [ordered]@{
                count     = @($procs).Count
                processes = @($procs | ForEach-Object {
                    [ordered]@{
                        pid  = $_.Id
                        name = $_.ProcessName
                        wsMB = [Math]::Round($_.WorkingSet64 / 1MB, 1)
                    }
                })
            }
        }

        default {
            throw "Unknown Desktop Commander tool: '$Name'"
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
                    serverInfo      = [ordered]@{ name = 'desktop-commander-deepwork'; version = '1.0.0' }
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
                    $data = Invoke-DcTool -Name $toolName -ToolArgs $toolArgs
                    $text = if ($data -is [string]) { $data } else { ($data | ConvertTo-Json -Depth 15) }
                    Send-JsonRpcResponse -Id $id -Result ([ordered]@{
                        content = @([ordered]@{ type = 'text'; text = $text })
                        isError = $false
                    })
                } catch {
                    Send-JsonRpcResponse -Id $id -Result ([ordered]@{
                        content = @([ordered]@{ type = 'text'; text = "Desktop Commander error ($toolName): $($_.Exception.Message)" })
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
