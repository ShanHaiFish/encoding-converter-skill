# convert-encoding.ps1
# Convert legacy Chinese source files to UTF-8 with BOM.

param(
    [string]$ProjectRoot = (Get-Location).Path,
    [string]$SourceEncoding = "GB2312",
    [ValidateSet("UTF-8-BOM")]
    [string]$TargetEncoding = "UTF-8-BOM",
    [ValidateSet("Auto", "Tracked", "Filesystem")]
    [string]$ScanMode = "Auto",
    [string[]]$IncludeDirs = @(),
    [string[]]$ExcludeFiles = @(),
    [string[]]$ExcludeDirs = @(
        '.git', '.hg', '.svn',
        'node_modules', '.venv', 'venv',
        'dist', 'build', 'out', 'target',
        'bin', 'obj', 'Objects', 'Bin',
        'Debug', 'Release'
    ),
    [string[]]$FileFilter = @('*.c', '*.h', '*.cpp', '*.hpp', '*.cc', '*.cxx', '*.hh', '*.hxx', '*.s', '*.S', '*.asm', '*.inc'),
    [switch]$WhatIf
)

if ("System.Text.CodePagesEncodingProvider" -as [type]) {
    [System.Text.Encoding]::RegisterProvider([System.Text.CodePagesEncodingProvider]::Instance)
}

try {
    $sourceEnc = [System.Text.Encoding]::GetEncoding(
        $SourceEncoding,
        [System.Text.EncoderFallback]::ExceptionFallback,
        [System.Text.DecoderFallback]::ExceptionFallback
    )
} catch {
    Write-Error "Unsupported source encoding '$SourceEncoding'. On PowerShell 7, install/use a runtime with System.Text.Encoding.CodePages support."
    exit 2
}

$utf8Strict = New-Object System.Text.UTF8Encoding($false, $true)
$bomBytes = [byte[]]@(0xEF, 0xBB, 0xBF)
$rootFullPath = [System.IO.Path]::GetFullPath($ProjectRoot).TrimEnd('\', '/')

$converted = 0
$skipped = 0
$errors = @()
$effectiveScanMode = $ScanMode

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

function Test-IsGitWorkTree {
    $insideWorkTree = git -C $ProjectRoot rev-parse --is-inside-work-tree 2>$null
    return $LASTEXITCODE -eq 0 -and $insideWorkTree -eq "true"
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

function Test-InDirList {
    param([string]$RelativePath, [string[]]$Dirs)
    if ($Dirs.Count -eq 0) {
        return $false
    }
    $parts = $RelativePath -split '[\\/]'
    foreach ($dir in $Dirs) {
        if ($parts -contains $dir) {
            return $true
        }
    }
    return $false
}

function Test-InIncludeDir {
    param([string]$RelativePath, [string[]]$Dirs)
    if ($Dirs.Count -eq 0) {
        return $true
    }
    $normalizedRelative = ($RelativePath -replace '/', '\')
    foreach ($dir in $Dirs) {
        $normalizedDir = ($dir -replace '/', '\').TrimEnd('\')
        if ($normalizedRelative.Equals($normalizedDir, [System.StringComparison]::OrdinalIgnoreCase) -or
            $normalizedRelative.StartsWith($normalizedDir + '\', [System.StringComparison]::OrdinalIgnoreCase)) {
            return $true
        }
    }
    return $false
}

function Test-MatchesFileFilter {
    param([string]$RelativePath, [string[]]$Filters)
    $leafName = [System.IO.Path]::GetFileName($RelativePath)
    foreach ($filter in $Filters) {
        if ($leafName -like $filter -or $RelativePath -like $filter) {
            return $true
        }
    }
    return $false
}

function Test-IsExcludedFile {
    param([string]$RelativePath, [string[]]$Files)
    $normalizedRelative = ($RelativePath -replace '/', '\')
    $leafName = [System.IO.Path]::GetFileName($RelativePath)
    foreach ($file in $Files) {
        $normalizedFile = ($file -replace '/', '\')
        if ($normalizedRelative.Equals($normalizedFile, [System.StringComparison]::OrdinalIgnoreCase) -or
            $leafName.Equals($file, [System.StringComparison]::OrdinalIgnoreCase)) {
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

function Write-Utf8BomFile {
    param([string]$FilePath, [byte[]]$Utf8Bytes)
    $ms = New-Object System.IO.MemoryStream
    try {
        $ms.Write($script:bomBytes, 0, $script:bomBytes.Length)
        $ms.Write($Utf8Bytes, 0, $Utf8Bytes.Length)
        [System.IO.File]::WriteAllBytes($FilePath, $ms.ToArray())
    } finally {
        $ms.Dispose()
    }
}

function Add-CandidatePath {
    param(
        [System.Collections.Generic.HashSet[string]]$Paths,
        [string]$FullPath
    )
    if (-not (Test-Path -LiteralPath $FullPath -PathType Leaf)) {
        return
    }
    $relativePath = Get-RelativePath -Path $FullPath
    if (-not (Test-InIncludeDir -RelativePath $relativePath -Dirs $IncludeDirs)) {
        return
    }
    if (Test-InDirList -RelativePath $relativePath -Dirs $ExcludeDirs) {
        return
    }
    if (-not (Test-MatchesFileFilter -RelativePath $relativePath -Filters $FileFilter)) {
        return
    }
    [void]$Paths.Add($FullPath)
}

function Get-TrackedCandidateFiles {
    $paths = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    git -C $ProjectRoot ls-files | ForEach-Object {
        if ($_ -ne "") {
            Add-CandidatePath -Paths $paths -FullPath (Join-Path $ProjectRoot $_)
        }
    }
    return $paths | Sort-Object
}

function Get-FilesystemCandidateFiles {
    $paths = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    $roots = @($ProjectRoot)
    if ($IncludeDirs.Count -gt 0) {
        $roots = @()
        foreach ($dir in $IncludeDirs) {
            $fullDir = Join-Path $ProjectRoot $dir
            if (Test-Path -LiteralPath $fullDir -PathType Container) {
                $roots += $fullDir
            } else {
                Write-Host "WARNING: Directory not found: $dir" -ForegroundColor Yellow
            }
        }
    }

    foreach ($root in $roots) {
        foreach ($filter in $FileFilter) {
            Get-ChildItem -LiteralPath $root -Filter $filter -Recurse -File | ForEach-Object {
                Add-CandidatePath -Paths $paths -FullPath $_.FullName
            }
        }
    }
    return $paths | Sort-Object
}

function Get-CandidateFiles {
    $gitAvailable = Test-IsGitWorkTree
    if ($ScanMode -eq "Tracked" -and -not $gitAvailable) {
        Write-Error "-ScanMode Tracked requires a git worktree."
        exit 2
    }

    if ($ScanMode -eq "Auto") {
        if ($gitAvailable) {
            $script:effectiveScanMode = "Tracked"
        } else {
            $script:effectiveScanMode = "Filesystem"
        }
    }

    if ($script:effectiveScanMode -eq "Tracked") {
        return Get-TrackedCandidateFiles
    }
    return Get-FilesystemCandidateFiles
}

function Convert-File {
    param([string]$FilePath)

    $relativePath = Get-RelativePath -Path $FilePath

    if (Test-IsExcludedFile -RelativePath $relativePath -Files $ExcludeFiles) {
        Write-Host "SKIP (excluded): $relativePath" -ForegroundColor Yellow
        $script:skipped++
        return
    }

    try {
        $bytes = [System.IO.File]::ReadAllBytes($FilePath)
        $state = Get-EncodingState -Bytes $bytes

        switch ($state) {
            "Utf8Bom" {
                Write-Host "SKIP (UTF-8 BOM): $relativePath" -ForegroundColor Cyan
                $script:skipped++
            }
            "Ascii" {
                Write-Host "SKIP (ASCII): $relativePath" -ForegroundColor Gray
                $script:skipped++
            }
            "Utf8NoBomChinese" {
                if ($WhatIf) {
                    Write-Host "WHATIF (add BOM): $relativePath" -ForegroundColor Magenta
                } else {
                    Write-Utf8BomFile -FilePath $FilePath -Utf8Bytes $bytes
                    Write-Host "ADDED BOM: $relativePath" -ForegroundColor Green
                }
                $script:converted++
            }
            "SourceChinese" {
                $text = $sourceEnc.GetString($bytes)
                $utf8Bytes = [System.Text.Encoding]::UTF8.GetBytes($text)
                if ($WhatIf) {
                    Write-Host "WHATIF (convert $SourceEncoding): $relativePath" -ForegroundColor Magenta
                } else {
                    Write-Utf8BomFile -FilePath $FilePath -Utf8Bytes $utf8Bytes
                    Write-Host "CONVERTED: $relativePath" -ForegroundColor Green
                }
                $script:converted++
            }
            default {
                Write-Host "SKIP ($state): $relativePath" -ForegroundColor DarkYellow
                $script:skipped++
            }
        }
    } catch {
        $script:errors += "$relativePath : $_"
        Write-Host "ERROR: $relativePath" -ForegroundColor Red
    }
}

$candidateFiles = @(Get-CandidateFiles)

Write-Host "=== Encoding Converter ===" -ForegroundColor White
Write-Host "Project Root: $ProjectRoot"
Write-Host "Source Encoding: $SourceEncoding"
Write-Host "Target Encoding: $TargetEncoding"
Write-Host "Scan Mode: $effectiveScanMode"
Write-Host "Include Dirs: $($IncludeDirs -join ', ')"
Write-Host "Exclude Dirs: $($ExcludeDirs -join ', ')"
Write-Host "Exclude Files: $($ExcludeFiles -join ', ')"
Write-Host "File Filter: $($FileFilter -join ', ')"
Write-Host "Candidate Files: $($candidateFiles.Count)"
Write-Host ""

$candidateFiles | ForEach-Object {
    Convert-File -FilePath $_
}

Write-Host "`n=== Summary ===" -ForegroundColor White
Write-Host "Converted/Updated: $converted" -ForegroundColor Green
Write-Host "Skipped: $skipped" -ForegroundColor Yellow
Write-Host "Errors: $($errors.Count)" -ForegroundColor Red

if ($errors.Count -gt 0) {
    Write-Host "`n=== Errors ===" -ForegroundColor Red
    $errors | ForEach-Object { Write-Host $_ }
    exit 1
}

exit 0
