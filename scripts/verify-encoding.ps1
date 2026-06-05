# verify-encoding.ps1
# 功能：验证转换后的文件编码正确性

param(
    [string]$ProjectRoot = (Get-Location).Path,
    [string[]]$ExcludeDirs = @('Objects', 'Bin'),
    [string[]]$FileFilter = @('*.c', '*.h')
)

$utf8BomFiles = @()
$sourceEncFiles = @()
$asciiFiles = @()

# 检查路径是否在排除目录中
function Test-InExcludeDir {
    param([string]$Path, [string[]]$ExcludeDirs)
    foreach ($dir in $ExcludeDirs) {
        if ($Path -match [regex]::Escape("\\$dir\\")) {
            return $true
        }
    }
    return $false
}

# 检测是否包含中文
function Test-ContainsChinese {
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

# 获取所有文件
$allFiles = @()
foreach ($filter in $FileFilter) {
    $allFiles += Get-ChildItem -Path $ProjectRoot -Filter $filter -Recurse -File | Where-Object {
        -not (Test-InExcludeDir -Path $_.FullName -ExcludeDirs $ExcludeDirs)
    }
}

foreach ($file in $allFiles) {
    $bytes = [System.IO.File]::ReadAllBytes($file.FullName)
    $relativePath = $file.FullName -replace [regex]::Escape("$ProjectRoot\"), ""
    
    if ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) {
        $utf8BomFiles += $relativePath
    } elseif (Test-ContainsChinese -Bytes $bytes) {
        $sourceEncFiles += $relativePath
    } else {
        $asciiFiles += $relativePath
    }
}

Write-Host "=== Encoding Status ===" -ForegroundColor White
Write-Host "UTF-8 BOM: $($utf8BomFiles.Count)" -ForegroundColor Green
Write-Host "Source Encoding (Chinese): $($sourceEncFiles.Count)" -ForegroundColor Red
Write-Host "ASCII/Other: $($asciiFiles.Count)" -ForegroundColor Gray

if ($sourceEncFiles.Count -gt 0) {
    Write-Host "`n=== Remaining Source Encoding Files ===" -ForegroundColor Red
    $sourceEncFiles | ForEach-Object { Write-Host $_ }
}

if ($utf8BomFiles.Count -gt 0) {
    Write-Host "`n=== UTF-8 BOM Files (first 10) ===" -ForegroundColor Green
    $utf8BomFiles | Select-Object -First 10 | ForEach-Object { Write-Host $_ }
    if ($utf8BomFiles.Count -gt 10) {
        Write-Host "... and $($utf8BomFiles.Count - 10) more" -ForegroundColor Gray
    }
}
