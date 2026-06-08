# convert-encoding.ps1
# Convert candidate source files between text encodings.

param(
    [string]$ProjectRoot = (Get-Location).Path,
    [string]$SourceEncoding = "Auto",
    [string]$LegacyEncoding = "GB2312",
    [string]$TargetEncoding = "UTF-8-BOM",
    [switch]$ConvertAscii,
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
    [switch]$FirmwareSafe,
    [switch]$WhatIf
)

if ("System.Text.CodePagesEncodingProvider" -as [type]) {
    [System.Text.Encoding]::RegisterProvider([System.Text.CodePagesEncodingProvider]::Instance)
}

$rootFullPath = [System.IO.Path]::GetFullPath($ProjectRoot).TrimEnd('\', '/')
$converted = 0
$skipped = 0
$errors = @()
$effectiveScanMode = $ScanMode

if ($FirmwareSafe) {
    $firmwareVendorDirs = @(
        'Libraries', 'CMSIS', 'Middlewares',
        'Vendor', 'vendor', 'third_party', 'ThirdParty',
        'SEGGER', 'FreeModbus'
    )
    $ExcludeDirs = @($ExcludeDirs + $firmwareVendorDirs) | Select-Object -Unique
}

function New-EncodingSpec {
    param([string]$Name)

    $normalized = $Name.Trim().ToLowerInvariant()
    switch ($normalized) {
        { $_ -in @('auto') } {
            throw "'Auto' is only valid for -SourceEncoding."
        }
        { $_ -in @('utf-8-bom', 'utf8-bom') } {
            $enc = New-Object System.Text.UTF8Encoding($true, $true)
            return [pscustomobject]@{ Name = 'UTF-8-BOM'; Encoding = $enc; Preamble = [byte[]]@(0xEF, 0xBB, 0xBF) }
        }
        { $_ -in @('utf-8', 'utf8', 'utf-8-nobom', 'utf8-nobom', 'utf-8-no-bom', 'utf8-no-bom') } {
            $enc = New-Object System.Text.UTF8Encoding($false, $true)
            return [pscustomobject]@{ Name = 'UTF-8'; Encoding = $enc; Preamble = [byte[]]@() }
        }
        { $_ -in @('utf-16', 'utf-16le', 'unicode') } {
            $enc = New-Object System.Text.UnicodeEncoding($false, $true, $true)
            return [pscustomobject]@{ Name = 'UTF-16LE'; Encoding = $enc; Preamble = [byte[]]@(0xFF, 0xFE) }
        }
        { $_ -in @('utf-16-nobom', 'utf-16le-nobom') } {
            $enc = New-Object System.Text.UnicodeEncoding($false, $false, $true)
            return [pscustomobject]@{ Name = 'UTF-16LE-NOBOM'; Encoding = $enc; Preamble = [byte[]]@() }
        }
        { $_ -in @('utf-16be', 'bigendianunicode') } {
            $enc = New-Object System.Text.UnicodeEncoding($true, $true, $true)
            return [pscustomobject]@{ Name = 'UTF-16BE'; Encoding = $enc; Preamble = [byte[]]@(0xFE, 0xFF) }
        }
        { $_ -in @('utf-16be-nobom') } {
            $enc = New-Object System.Text.UnicodeEncoding($true, $false, $true)
            return [pscustomobject]@{ Name = 'UTF-16BE-NOBOM'; Encoding = $enc; Preamble = [byte[]]@() }
        }
        default {
            try {
                $enc = [System.Text.Encoding]::GetEncoding(
                    $Name,
                    [System.Text.EncoderFallback]::ExceptionFallback,
                    [System.Text.DecoderFallback]::ExceptionFallback
                )
                return [pscustomobject]@{ Name = $enc.WebName; Encoding = $enc; Preamble = [byte[]]@() }
            } catch {
                throw "Unsupported encoding '$Name'. Use a .NET encoding name such as GB2312, GBK, Big5, Shift-JIS, UTF-8, UTF-8-BOM, UTF-16LE, or UTF-16BE."
            }
        }
    }
}

try {
    $targetSpec = New-EncodingSpec -Name $TargetEncoding
    if ($SourceEncoding -ne "Auto") {
        $explicitSourceSpec = New-EncodingSpec -Name $SourceEncoding
    } else {
        $explicitSourceSpec = $null
    }
    $legacySpec = New-EncodingSpec -Name $LegacyEncoding
} catch {
    Write-Error $_
    exit 2
}

$knownBomSpecs = @(
    [pscustomobject]@{ Spec = (New-EncodingSpec -Name 'UTF-32'); Preamble = [byte[]]@(0xFF, 0xFE, 0x00, 0x00) },
    [pscustomobject]@{ Spec = (New-EncodingSpec -Name 'UTF-32BE'); Preamble = [byte[]]@(0x00, 0x00, 0xFE, 0xFF) },
    [pscustomobject]@{ Spec = (New-EncodingSpec -Name 'UTF-8-BOM'); Preamble = [byte[]]@(0xEF, 0xBB, 0xBF) },
    [pscustomobject]@{ Spec = (New-EncodingSpec -Name 'UTF-16LE'); Preamble = [byte[]]@(0xFF, 0xFE) },
    [pscustomobject]@{ Spec = (New-EncodingSpec -Name 'UTF-16BE'); Preamble = [byte[]]@(0xFE, 0xFF) }
)

function Test-ByteArrayStartsWith {
    param([byte[]]$Bytes, [byte[]]$Prefix)
    if ($Prefix.Length -eq 0 -or $Bytes.Length -lt $Prefix.Length) {
        return $false
    }
    for ($i = 0; $i -lt $Prefix.Length; $i++) {
        if ($Bytes[$i] -ne $Prefix[$i]) {
            return $false
        }
    }
    return $true
}

function Test-ByteArrayEqual {
    param([byte[]]$Left, [byte[]]$Right)
    if ($Left.Length -ne $Right.Length) {
        return $false
    }
    for ($i = 0; $i -lt $Left.Length; $i++) {
        if ($Left[$i] -ne $Right[$i]) {
            return $false
        }
    }
    return $true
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

function Find-BomEncoding {
    param([byte[]]$Bytes)
    foreach ($entry in $knownBomSpecs) {
        if (Test-ByteArrayStartsWith -Bytes $Bytes -Prefix $entry.Preamble) {
            return [pscustomobject]@{ Spec = $entry.Spec; PreambleLength = $entry.Preamble.Length }
        }
    }
    return $null
}

function Decode-Bytes {
    param(
        [byte[]]$Bytes,
        $Spec,
        [int]$PreambleLength = 0
    )
    return $Spec.Encoding.GetString($Bytes, $PreambleLength, $Bytes.Length - $PreambleLength)
}

function Encode-Text {
    param([string]$Text, $Spec)
    $payload = $Spec.Encoding.GetBytes($Text)
    if ($Spec.Preamble.Length -eq 0) {
        return $payload
    }
    $result = New-Object byte[] ($Spec.Preamble.Length + $payload.Length)
    [Array]::Copy($Spec.Preamble, 0, $result, 0, $Spec.Preamble.Length)
    [Array]::Copy($payload, 0, $result, $Spec.Preamble.Length, $payload.Length)
    return $result
}

function Test-BytesMatchEncodingSpec {
    param([byte[]]$Bytes, $Spec)

    if ($Spec.Preamble.Length -gt 0) {
        if (-not (Test-ByteArrayStartsWith -Bytes $Bytes -Prefix $Spec.Preamble)) {
            return $false
        }
        $offset = $Spec.Preamble.Length
    } else {
        if ($null -ne (Find-BomEncoding -Bytes $Bytes)) {
            return $false
        }
        $offset = 0
    }

    try {
        $text = Decode-Bytes -Bytes $Bytes -Spec $Spec -PreambleLength $offset
        $encoded = Encode-Text -Text $text -Spec $Spec
        return Test-ByteArrayEqual -Left $Bytes -Right $encoded
    } catch {
        return $false
    }
}

function Test-SameEncodingSpec {
    param($Left, $Right)
    if ($null -eq $Left -or $null -eq $Right) {
        return $false
    }
    return $Left.Name.Equals($Right.Name, [System.StringComparison]::OrdinalIgnoreCase) -or
        $Left.Encoding.WebName.Equals($Right.Encoding.WebName, [System.StringComparison]::OrdinalIgnoreCase)
}

function Get-SourceInfo {
    param([byte[]]$Bytes)

    $bom = Find-BomEncoding -Bytes $Bytes
    if ($null -ne $bom) {
        return [pscustomobject]@{ State = "Detected $($bom.Spec.Name)"; Spec = $bom.Spec; PreambleLength = $bom.PreambleLength }
    }

    if (Test-IsAscii -Bytes $Bytes) {
        return [pscustomobject]@{ State = "ASCII"; Spec = (New-EncodingSpec -Name 'us-ascii'); PreambleLength = 0 }
    }

    if ($null -ne $explicitSourceSpec) {
        return [pscustomobject]@{ State = "Explicit $($explicitSourceSpec.Name)"; Spec = $explicitSourceSpec; PreambleLength = 0 }
    }

    $utf8Spec = New-EncodingSpec -Name 'UTF-8'
    try {
        [void](Decode-Bytes -Bytes $Bytes -Spec $utf8Spec)
        return [pscustomobject]@{ State = "Detected UTF-8"; Spec = $utf8Spec; PreambleLength = 0 }
    } catch {
        if (Test-ContainsLegacyChineseBytes -Bytes $Bytes) {
            return [pscustomobject]@{ State = "Detected legacy $($legacySpec.Name)"; Spec = $legacySpec; PreambleLength = 0 }
        }
        return [pscustomobject]@{ State = "Unknown"; Spec = $null; PreambleLength = 0 }
    }
}

function Test-IsGitWorkTree {
    $previousErrorActionPreference = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        $insideWorkTree = git -C $ProjectRoot rev-parse --is-inside-work-tree 2>$null
        return $LASTEXITCODE -eq 0 -and $insideWorkTree -eq "true"
    } finally {
        $ErrorActionPreference = $previousErrorActionPreference
    }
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

        if ((Test-IsAscii -Bytes $bytes) -and -not $ConvertAscii) {
            Write-Host "SKIP (ASCII): $relativePath" -ForegroundColor Gray
            $script:skipped++
            return
        }

        $sourceInfo = Get-SourceInfo -Bytes $bytes
        if ($sourceInfo.State -eq "Unknown") {
            Write-Host "SKIP (unknown source encoding): $relativePath" -ForegroundColor DarkYellow
            $script:skipped++
            return
        }

        if ((Test-SameEncodingSpec -Left $sourceInfo.Spec -Right $targetSpec) -and
            (Test-BytesMatchEncodingSpec -Bytes $bytes -Spec $targetSpec)) {
            Write-Host "SKIP (target $($targetSpec.Name)): $relativePath" -ForegroundColor Cyan
            $script:skipped++
            return
        }

        $text = Decode-Bytes -Bytes $bytes -Spec $sourceInfo.Spec -PreambleLength $sourceInfo.PreambleLength
        $newBytes = Encode-Text -Text $text -Spec $targetSpec

        if ($WhatIf) {
            Write-Host "WHATIF ($($sourceInfo.Spec.Name) -> $($targetSpec.Name)): $relativePath" -ForegroundColor Magenta
        } else {
            [System.IO.File]::WriteAllBytes($FilePath, $newBytes)
            Write-Host "CONVERTED ($($sourceInfo.Spec.Name) -> $($targetSpec.Name)): $relativePath" -ForegroundColor Green
        }
        $script:converted++
    } catch {
        $script:errors += "$relativePath : $_"
        Write-Host "ERROR: $relativePath" -ForegroundColor Red
    }
}

$candidateFiles = @(Get-CandidateFiles)

Write-Host "=== Encoding Converter ===" -ForegroundColor White
Write-Host "Project Root: $ProjectRoot"
Write-Host "Source Encoding: $SourceEncoding"
Write-Host "Legacy Encoding: $LegacyEncoding"
Write-Host "Target Encoding: $($targetSpec.Name)"
Write-Host "Convert ASCII: $ConvertAscii"
Write-Host "Firmware Safe: $FirmwareSafe"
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
