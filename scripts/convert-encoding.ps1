# convert-encoding.ps1
# 功能：将指定目录的源文件从一种编码转换为另一种编码（支持 UTF-8 with BOM）
# 用法：.\convert-encoding.ps1 [-WhatIf]

param(
    [string]$ProjectRoot = (Get-Location).Path,
    [string]$SourceEncoding = "GB2312",
    [string]$TargetEncoding = "UTF-8-BOM",
    [string[]]$IncludeDirs = @(),
    [string[]]$ExcludeFiles = @(),
    [string[]]$ExcludeDirs = @('Objects', 'Bin'),
    [string[]]$FileFilter = @('*.c', '*.h'),
    [switch]$WhatIf
)

# 编码对象
$sourceEnc = [System.Text.Encoding]::GetEncoding($SourceEncoding)

# BOM 字节
$bomBytes = [byte[]]@(0xEF, 0xBB, 0xBF)

# 统计
$converted = 0
$skipped = 0
$errors = @()

# 检测是否包含中文的函数
function Test-ContainsChinese {
    param([byte[]]$Bytes)
    for ($i = 0; $i -lt $Bytes.Length - 1; $i++) {
        $b1 = $Bytes[$i]
        $b2 = $Bytes[$i + 1]
        # GB2312 中文范围：第一个字节 0xB0-0xF7，第二个字节 0xA1-0xFE
        # GBK 扩展范围：第一个字节 0x81-0xFE，第二个字节 0x40-0xFE
        if (($b1 -ge 0xB0 -and $b1 -le 0xF7 -and $b2 -ge 0xA1 -and $b2 -le 0xFE) -or
            ($b1 -ge 0x81 -and $b1 -le 0xFE -and $b2 -ge 0x40 -and $b2 -le 0xFE)) {
            return $true
        }
    }
    return $false
}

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

# 处理单个文件的函数
function Convert-File {
    param(
        [string]$FilePath,
        [string]$RelativePath
    )
    
    if ($ExcludeFiles -contains $RelativePath) {
        Write-Host "SKIP (excluded): $RelativePath" -ForegroundColor Yellow
        $script:skipped++
        return
    }
    
    $bytes = [System.IO.File]::ReadAllBytes($FilePath)
    
    # 检查是否已有 UTF-8 BOM
    if ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) {
        Write-Host "SKIP (UTF-8 BOM): $RelativePath" -ForegroundColor Cyan
        $script:skipped++
        return
    }
    
    # 检测是否包含中文
    if (-not (Test-ContainsChinese -Bytes $bytes)) {
        Write-Host "SKIP (ASCII): $RelativePath" -ForegroundColor Gray
        $script:skipped++
        return
    }
    
    # 转换
    try {
        $text = $sourceEnc.GetString($bytes)
        $utf8Bytes = [System.Text.Encoding]::UTF8.GetBytes($text)
        
        # 合并 BOM + 内容
        $ms = New-Object System.IO.MemoryStream
        $ms.Write($bomBytes, 0, $bomBytes.Length)
        $ms.Write($utf8Bytes, 0, $utf8Bytes.Length)
        $newBytes = $ms.ToArray()
        $ms.Dispose()
        
        if ($WhatIf) {
            Write-Host "WHATIF: $RelativePath" -ForegroundColor Magenta
        } else {
            [System.IO.File]::WriteAllBytes($FilePath, $newBytes)
            Write-Host "CONVERTED: $RelativePath" -ForegroundColor Green
        }
        $script:converted++
    } catch {
        $script:errors += "$RelativePath : $_"
        Write-Host "ERROR: $RelativePath" -ForegroundColor Red
    }
}

# 主逻辑
Write-Host "=== Encoding Converter ===" -ForegroundColor White
Write-Host "Project Root: $ProjectRoot"
Write-Host "Source Encoding: $SourceEncoding"
Write-Host "Target Encoding: $TargetEncoding"
Write-Host "Include Dirs: $($IncludeDirs -join ', ')"
Write-Host "Exclude Dirs: $($ExcludeDirs -join ', ')"
Write-Host "Exclude Files: $($ExcludeFiles -join ', ')"
Write-Host "File Filter: $($FileFilter -join ', ')"
Write-Host ""

# 获取所有文件
$allFiles = @()

# 处理根目录文件
foreach ($filter in $FileFilter) {
    $allFiles += Get-ChildItem -Path $ProjectRoot -Filter $filter -File
}

# 处理子目录
if ($IncludeDirs.Count -gt 0) {
    foreach ($dir in $IncludeDirs) {
        $fullDir = Join-Path $ProjectRoot $dir
        if (-not (Test-Path $fullDir)) {
            Write-Host "WARNING: Directory not found: $dir" -ForegroundColor Yellow
            continue
        }
        foreach ($filter in $FileFilter) {
            $allFiles += Get-ChildItem -Path $fullDir -Filter $filter -Recurse -File
        }
    }
} else {
    # 如果没有指定包含目录，处理所有目录（排除排除目录）
    foreach ($filter in $FileFilter) {
        $allFiles += Get-ChildItem -Path $ProjectRoot -Filter $filter -Recurse -File | Where-Object {
            -not (Test-InExcludeDir -Path $_.FullName -ExcludeDirs $ExcludeDirs)
        }
    }
}

# 处理文件
foreach ($file in $allFiles) {
    $relativePath = $file.FullName -replace [regex]::Escape("$ProjectRoot\"), ""
    Convert-File -FilePath $file.FullName -RelativePath $relativePath
}

# 输出统计
Write-Host "`n=== Summary ===" -ForegroundColor White
Write-Host "Converted: $converted" -ForegroundColor Green
Write-Host "Skipped: $skipped" -ForegroundColor Yellow
Write-Host "Errors: $($errors.Count)" -ForegroundColor Red

if ($errors.Count -gt 0) {
    Write-Host "`n=== Errors ===" -ForegroundColor Red
    $errors | ForEach-Object { Write-Host $_ }
}
