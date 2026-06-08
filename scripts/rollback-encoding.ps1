# rollback-encoding.ps1
# Roll back tracked source-file changes produced by an encoding conversion.

param(
    [string]$ProjectRoot = (Get-Location).Path,
    [string[]]$FileFilter = @('*.c', '*.h', '*.cpp', '*.hpp', '*.cc', '*.cxx', '*.hh', '*.hxx', '*.s', '*.S', '*.asm', '*.inc'),
    [switch]$WhatIf
)

$previousErrorActionPreference = $ErrorActionPreference
$ErrorActionPreference = "Continue"
try {
    $insideWorkTree = git -C $ProjectRoot rev-parse --is-inside-work-tree 2>$null
} finally {
    $ErrorActionPreference = $previousErrorActionPreference
}

if ($LASTEXITCODE -ne 0 -or $insideWorkTree -ne "true") {
    Write-Host "ERROR: Not a Git repository" -ForegroundColor Red
    exit 2
}

$changedFiles = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)

foreach ($filter in $FileFilter) {
    git -C $ProjectRoot diff --name-only -- $filter | ForEach-Object {
        if ($_ -ne "") { [void]$changedFiles.Add($_) }
    }
    git -C $ProjectRoot diff --cached --name-only -- $filter | ForEach-Object {
        if ($_ -ne "") { [void]$changedFiles.Add($_) }
    }
}

if ($changedFiles.Count -eq 0) {
    Write-Host "No tracked source-file changes to roll back." -ForegroundColor Green
    exit 0
}

Write-Host "Files to roll back:" -ForegroundColor Cyan
$changedFiles | Sort-Object | ForEach-Object { Write-Host "  $_" }

if ($WhatIf) {
    Write-Host "`nWHATIF: no files were changed." -ForegroundColor Magenta
    exit 0
}

$pathsToRestore = @($changedFiles | Sort-Object)
git -C $ProjectRoot restore --staged --worktree -- $pathsToRestore
if ($LASTEXITCODE -eq 0) {
    Write-Host "`nSuccessfully rolled back tracked source-file changes." -ForegroundColor Green
} else {
    Write-Host "`nERROR: Rollback failed" -ForegroundColor Red
    exit 1
}
