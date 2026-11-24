param([string]$ArgsJson = '{}')
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$ToolArgs = if ([string]::IsNullOrWhiteSpace($ArgsJson)) { [PSCustomObject]@{} } else { $ArgsJson | ConvertFrom-Json }
$DeepWorkRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)

$connCfg = Get-Content -Raw -Path (Join-Path $DeepWorkRoot 'config\sharepoint_connections.json') -Encoding UTF8 | ConvertFrom-Json
$conn = $connCfg.connections.'analyst-lead-handoff-artifacts'
$includeParent = ($null -ne $ToolArgs.PSObject.Properties['includeParent']) -and [bool]$ToolArgs.includeParent
$scanPath = if ($includeParent) { $conn.parentLocalSyncPath } else { $conn.localSyncPath }

$items = @(if (Test-Path $scanPath) {
    Get-ChildItem -Path $scanPath -ErrorAction SilentlyContinue
})

$byExt = @{}
foreach ($i in $items) {
    $k = if ($i.PSIsContainer) { 'folder' } elseif ($i.Extension) { $i.Extension.ToLowerInvariant() } else { 'no_ext' }
    if (-not $byExt.ContainsKey($k)) { $byExt[$k] = 0 }
    $byExt[$k]++
}

return [ordered]@{
    connection        = 'analyst-lead-handoff-artifacts'
    folderName        = $conn.folderName
    documentLibraryId = $conn.documentLibraryId
    parentFolderId    = $conn.parentFolderId
    scannedPath       = $scanPath
    totalItems        = $items.Count
    breakdownByType   = $byExt
    items             = @($items | ForEach-Object {
        [ordered]@{
            name         = $_.Name
            type         = if ($_.PSIsContainer) { 'folder' } else { 'file' }
            sizeBytes    = if ($_.PSIsContainer) { 0 } else { $_.Length }
            lastModified = $_.LastWriteTimeUtc.ToString('o')
        }
    })
}
