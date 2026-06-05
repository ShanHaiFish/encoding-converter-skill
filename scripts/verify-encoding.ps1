# verify-encoding.ps1
# Verify source-file encoding status for UTF-8 with BOM migration.

param(
    [string]$ProjectRoot = (Get-Location).Path,
    [ValidateSet("Auto", "Tracked", "Filesystem")]
    [string]$ScanMode = "Auto",
    [string[]]$IncludeDirs = @(),
    [string[]]$ExcludeDirs = @(
        '.git', '.hg', '.svn',
        'node_modules', '.venv', 'venv',
        'dist', 'build', 'out', 'target',
        'bin', 'obj', 'Objects', 'Bin',
        'Debug', 'Release'
    ),
    [string[]]$FileFilter = @('*.c', '*.h', '*.cpp', '*.hpp', '*.cc', '*.cxx', '*.hh', '*.hxx', '*.s', '*.S', '*.asm', '*.inc')
)

$utf8Strict = New-Object System.Text.UTF8Encoding($false, $true)
$rootFullPath = [System.IO.Path]::GetFullPath($ProjectRoot).TrimEnd('\', '/')
$effectiveScanMode = $ScanMode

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

$candidateFiles = @(Get-CandidateFiles)

foreach ($filePath in $candidateFiles) {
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
Write-Host "Project Root: $ProjectRoot"
Write-Host "Scan Mode: $effectiveScanMode"
Write-Host "Candidate Files: $($candidateFiles.Count)"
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
