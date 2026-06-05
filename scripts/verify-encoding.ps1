# verify-encoding.ps1
# Verify source-file encoding status for UTF-8 with BOM migration.

param(
    [string]$ProjectRoot = (Get-Location).Path,
    [string[]]$ExcludeDirs = @('Objects', 'Bin', 'Libraries'),
    [string[]]$FileFilter = @('*.c', '*.h')
)

$utf8Strict = New-Object System.Text.UTF8Encoding($false, $true)
$rootFullPath = [System.IO.Path]::GetFullPath($ProjectRoot).TrimEnd('\', '/')

$utf8BomFiles = @()
$utf8NoBomChineseFiles = @()
$sourceEncFiles = @()
$asciiFiles = @()
$otherFiles = @()

function Test-HasUtf8Bom {
    param([byte[]]$Bytes)
    return $Bytes.Length -ge 3 -and $Bytes[0] -eq 0xEF -and $Bytes[1] -eq 0xBB -and $Bytes[2] -eq 0xBF
}

function Test-ContainsLegacyChineseBytes {
    param([byte[]]$Bytes)
    for ($i = 0; $i -lt $Bytes.Length - 1; $i++) {
        $b1 = $Bytes[$i]
        $b2 = $Bytes[$i + 1]
        if (($b1 -ge 0xB0 -and $b1 -le 0xF7 -and $b2 -ge 0xA1 -and $b2 -le 0xFE) -or
            ($b1 -ge 0x81 -and $b1 -le 0xFE -and $b2 -ge 0x40 -and $b2 -le 0xFE)) {
            return $true
        }
    }
    return $false
}

function Test-ContainsCjkText {
    param([string]$Text)
    return $Text -match '[\u3400-\u9FFF\uF900-\uFAFF]'
}

function Test-IsAscii {
    param([byte[]]$Bytes)
    foreach ($byte in $Bytes) {
        if ($byte -gt 0x7F) {
            return $false
        }
    }
    return $true
}

function Get-RelativePath {
    param([string]$Path)
    $fullPath = [System.IO.Path]::GetFullPath($Path)
    $prefix = $script:rootFullPath + [System.IO.Path]::DirectorySeparatorChar
    if ($fullPath.StartsWith($prefix, [System.StringComparison]::OrdinalIgnoreCase)) {
        return $fullPath.Substring($prefix.Length)
    }
    return $fullPath
}

function Test-InExcludeDir {
    param([string]$RelativePath, [string[]]$Dirs)
    $parts = $RelativePath -split '[\\/]'
    foreach ($dir in $Dirs) {
        if ($parts -contains $dir) {
            return $true
        }
    }
    return $false
}

function Get-EncodingState {
    param([byte[]]$Bytes)

    if (Test-HasUtf8Bom -Bytes $Bytes) {
        return "Utf8Bom"
    }

    if (Test-IsAscii -Bytes $Bytes) {
        return "Ascii"
    }

    try {
        $utf8Text = $script:utf8Strict.GetString($Bytes)
        if (Test-ContainsCjkText -Text $utf8Text) {
            return "Utf8NoBomChinese"
        }
        return "Utf8NoBomOther"
    } catch {
        if (Test-ContainsLegacyChineseBytes -Bytes $Bytes) {
            return "SourceChinese"
        }
        return "UnknownNonUtf8"
    }
}

$allFiles = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
foreach ($filter in $FileFilter) {
    Get-ChildItem -LiteralPath $ProjectRoot -Filter $filter -Recurse -File | ForEach-Object {
        $relativePath = Get-RelativePath -Path $_.FullName
        if (-not (Test-InExcludeDir -RelativePath $relativePath -Dirs $ExcludeDirs)) {
            [void]$allFiles.Add($_.FullName)
        }
    }
}

foreach ($filePath in ($allFiles | Sort-Object)) {
    $bytes = [System.IO.File]::ReadAllBytes($filePath)
    $relativePath = Get-RelativePath -Path $filePath

    switch (Get-EncodingState -Bytes $bytes) {
        "Utf8Bom" { $utf8BomFiles += $relativePath }
        "Utf8NoBomChinese" { $utf8NoBomChineseFiles += $relativePath }
        "SourceChinese" { $sourceEncFiles += $relativePath }
        "Ascii" { $asciiFiles += $relativePath }
        default { $otherFiles += $relativePath }
    }
}

Write-Host "=== Encoding Status ===" -ForegroundColor White
Write-Host "UTF-8 BOM: $($utf8BomFiles.Count)" -ForegroundColor Green
Write-Host "UTF-8 no BOM (Chinese): $($utf8NoBomChineseFiles.Count)" -ForegroundColor Yellow
Write-Host "Source Encoding (Chinese candidates): $($sourceEncFiles.Count)" -ForegroundColor Red
Write-Host "ASCII: $($asciiFiles.Count)" -ForegroundColor Gray
Write-Host "Other/Unknown: $($otherFiles.Count)" -ForegroundColor DarkYellow

if ($sourceEncFiles.Count -gt 0) {
    Write-Host "`n=== Remaining Source Encoding Candidates ===" -ForegroundColor Red
    $sourceEncFiles | ForEach-Object { Write-Host $_ }
}

if ($utf8NoBomChineseFiles.Count -gt 0) {
    Write-Host "`n=== UTF-8 Chinese Files Missing BOM ===" -ForegroundColor Yellow
    $utf8NoBomChineseFiles | ForEach-Object { Write-Host $_ }
}

if ($utf8BomFiles.Count -gt 0) {
    Write-Host "`n=== UTF-8 BOM Files (first 10) ===" -ForegroundColor Green
    $utf8BomFiles | Select-Object -First 10 | ForEach-Object { Write-Host $_ }
    if ($utf8BomFiles.Count -gt 10) {
        Write-Host "... and $($utf8BomFiles.Count - 10) more" -ForegroundColor Gray
    }
}

if ($sourceEncFiles.Count -gt 0 -or $utf8NoBomChineseFiles.Count -gt 0) {
    exit 1
}

exit 0
