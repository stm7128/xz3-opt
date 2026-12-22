param(
    [string]$OutZip = ""
)

$ErrorActionPreference = "Stop"

$ModDir = $PSScriptRoot
if (-not $OutZip) {
    $OutZip = Join-Path $ModDir "xz3-opt-v0.1.0.zip"
}

if (Test-Path $OutZip) {
    Remove-Item -Force $OutZip
}

Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

$excludeDirs = @("state", "logs", ".git")
$excludeFiles = @("build-zip.ps1", ".gitignore")

$zip = [System.IO.Compression.ZipFile]::Open($OutZip, [System.IO.Compression.ZipArchiveMode]::Create)
try {
    $files = Get-ChildItem -Path $ModDir -Recurse -File | Where-Object {
        $rel = $_.FullName.Substring($ModDir.Length + 1)
        $parts = $rel -split '[\\/]'
        if ($parts.Length -gt 1 -and ($excludeDirs -contains $parts[0])) { return $false }
        if ($excludeFiles -contains $_.Name) { return $false }
        if ($_.Extension -eq ".zip") { return $false }
        return $true
    }

    foreach ($f in $files) {
        $entryName = $f.FullName.Substring($ModDir.Length + 1) -replace '\\', '/'
        [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
            $zip, $f.FullName, $entryName, [System.IO.Compression.CompressionLevel]::Optimal
        ) | Out-Null
    }
} finally {
    $zip.Dispose()
}

Write-Host "[+] Created module zip: $OutZip"
Get-Item $OutZip | Select-Object FullName, @{N='KB';E={[math]::Round($_.Length/1KB,1)}}
