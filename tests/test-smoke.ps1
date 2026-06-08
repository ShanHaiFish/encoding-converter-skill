Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$repoRoot = Split-Path -Parent (Split-Path -Parent $PSCommandPath)
$convertScript = Join-Path $repoRoot "scripts/convert-encoding.ps1"
$verifyScript = Join-Path $repoRoot "scripts/verify-encoding.ps1"
$rollbackScript = Join-Path $repoRoot "scripts/rollback-encoding.ps1"

if ("System.Text.CodePagesEncodingProvider" -as [type]) {
    [System.Text.Encoding]::RegisterProvider([System.Text.CodePagesEncodingProvider]::Instance)
}

function Assert-True {
    param(
        [bool]$Condition,
        [string]$Message
    )
    if (-not $Condition) {
        throw $Message
    }
}

function Get-EncodingByName {
    param([string]$Name)
    return [System.Text.Encoding]::GetEncoding(
        $Name,
        [System.Text.EncoderFallback]::ExceptionFallback,
        [System.Text.DecoderFallback]::ExceptionFallback
    )
}

function Write-EncodedFile {
    param(
        [string]$Path,
        [string]$Text,
        [System.Text.Encoding]$Encoding
    )
    [System.IO.File]::WriteAllBytes($Path, $Encoding.GetBytes($Text))
}

function Test-HasUtf8Bom {
    param([string]$Path)
    $bytes = [System.IO.File]::ReadAllBytes($Path)
    return $bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF
}

function Invoke-Tool {
    param(
        [string]$Script,
        [hashtable]$ToolParams,
        [int]$ExpectedExitCode
    )
    $output = & $Script @ToolParams 2>&1 6>&1 | Out-String
    $exitCode = $LASTEXITCODE
    if ($exitCode -ne $ExpectedExitCode) {
        Write-Host $output
        throw "Expected exit code $ExpectedExitCode from $Script but got $exitCode."
    }
    return $output
}

function New-TestRoot {
    param([string]$Name)
    $path = Join-Path ([System.IO.Path]::GetTempPath()) ("encoding-converter-$Name-" + [guid]::NewGuid().ToString("N"))
    New-Item -ItemType Directory -Path $path | Out-Null
    return $path
}

function New-UnicodeText {
    param([int[]]$CodePoints)
    return -join ($CodePoints | ForEach-Object { [string][char]$_ })
}

$textChineseComment = New-UnicodeText @(0x4E2D, 0x6587, 0x6CE8, 0x91CA)
$textUntrackedChinese = New-UnicodeText @(0x672A, 0x8DDF, 0x8E2A, 0x4E2D, 0x6587)
$textChineseHeader = New-UnicodeText @(0x4E2D, 0x6587, 0x5934, 0x6587, 0x4EF6)
$textBuildDir = New-UnicodeText @(0x6784, 0x5EFA, 0x76EE, 0x5F55)
$textChineseUtf8Bom = "$textChineseComment UTF-8 BOM"
$textRoundTrip = New-UnicodeText @(0x901A, 0x7528, 0x4E92, 0x8F6C)

$gb2312 = Get-EncodingByName -Name "GB2312"
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$ascii = [System.Text.Encoding]::ASCII

$tempRoots = @()

try {
    $gitRoot = New-TestRoot -Name "git"
    $tempRoots += $gitRoot
    Push-Location $gitRoot
    try {
        git init | Out-Null
        git config user.email test@example.com
        git config user.name "Encoding Converter Test"

        Write-EncodedFile -Path (Join-Path $gitRoot "tracked.c") -Text "// $textChineseComment`r`n" -Encoding $gb2312
        Write-EncodedFile -Path (Join-Path $gitRoot "english.cpp") -Text "// english only`r`n" -Encoding $ascii
        Write-EncodedFile -Path (Join-Path $gitRoot "untracked.c") -Text "// $textUntrackedChinese`r`n" -Encoding $gb2312

        git add tracked.c english.cpp
        git commit -m init | Out-Null

        $verifyBefore = Invoke-Tool -Script $verifyScript -ToolParams @{ ProjectRoot = $gitRoot } -ExpectedExitCode 1
        Assert-True ($verifyBefore.Contains("Scan Mode: Tracked")) "Auto mode should use tracked scanning in git worktrees."
        Assert-True ($verifyBefore.Contains("Candidate Files: 2")) "Tracked scan should ignore untracked files."

        $convertOutput = Invoke-Tool -Script $convertScript -ToolParams @{ ProjectRoot = $gitRoot } -ExpectedExitCode 0
        Assert-True ($convertOutput.Contains("CONVERTED") -and $convertOutput.Contains("tracked.c")) "Expected tracked.c conversion."
        Assert-True ($convertOutput.Contains("SKIP (ASCII): english.cpp")) "Expected ASCII file to be skipped."
        Assert-True (Test-HasUtf8Bom -Path (Join-Path $gitRoot "tracked.c")) "Converted tracked.c should have UTF-8 BOM."
        Assert-True (-not (Test-HasUtf8Bom -Path (Join-Path $gitRoot "untracked.c"))) "Auto tracked scan should not modify untracked files."

        Invoke-Tool -Script $verifyScript -ToolParams @{ ProjectRoot = $gitRoot } -ExpectedExitCode 0 | Out-Null

        git diff --quiet -- tracked.c
        Assert-True ($LASTEXITCODE -ne 0) "Conversion should create a tracked diff before rollback."
        Invoke-Tool -Script $rollbackScript -ToolParams @{ ProjectRoot = $gitRoot } -ExpectedExitCode 0 | Out-Null
        git diff --quiet -- tracked.c
        Assert-True ($LASTEXITCODE -eq 0) "Rollback should restore tracked source files."
    } finally {
        Pop-Location
    }

    $fsRoot = New-TestRoot -Name "fs"
    $tempRoots += $fsRoot
    New-Item -ItemType Directory -Path (Join-Path $fsRoot "build") | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $fsRoot "Libraries/CMSIS") | Out-Null

    Write-EncodedFile -Path (Join-Path $fsRoot "legacy.c") -Text "// $textChineseComment`r`n" -Encoding $gb2312
    Write-EncodedFile -Path (Join-Path $fsRoot "utf8.hpp") -Text "// $textChineseHeader`r`n" -Encoding $utf8NoBom
    Write-EncodedFile -Path (Join-Path $fsRoot "english.cpp") -Text "// english only`r`n" -Encoding $ascii
    Write-EncodedFile -Path (Join-Path $fsRoot "build/ignored.c") -Text "// $textBuildDir`r`n" -Encoding $gb2312
    Write-EncodedFile -Path (Join-Path $fsRoot "Libraries/CMSIS/vendor.c") -Text "// $textChineseComment vendor`r`n" -Encoding $gb2312
    Write-EncodedFile -Path (Join-Path $fsRoot "firmware.uvprojx") -Text "<Project>$textChineseComment</Project>`r`n" -Encoding $gb2312

    $fsVerifyBefore = Invoke-Tool -Script $verifyScript -ToolParams @{ ProjectRoot = $fsRoot } -ExpectedExitCode 1
    Assert-True ($fsVerifyBefore.Contains("Scan Mode: Filesystem")) "Auto mode should use filesystem scanning outside git."
    Assert-True ($fsVerifyBefore.Contains("Candidate Files: 4")) "Filesystem scan should exclude build output and Keil project files by default."

    Invoke-Tool -Script $convertScript -ToolParams @{ ProjectRoot = $fsRoot } -ExpectedExitCode 0 | Out-Null
    Invoke-Tool -Script $verifyScript -ToolParams @{ ProjectRoot = $fsRoot } -ExpectedExitCode 0 | Out-Null

    $legacyText = Get-Content -Raw -Encoding UTF8 (Join-Path $fsRoot "legacy.c")
    $utf8Text = Get-Content -Raw -Encoding UTF8 (Join-Path $fsRoot "utf8.hpp")
    Assert-True ($legacyText.Contains($textChineseComment)) "GB2312 source text should survive conversion."
    Assert-True ($utf8Text.Contains($textChineseHeader)) "UTF-8 no-BOM source text should survive BOM insertion."
    Assert-True (Test-HasUtf8Bom -Path (Join-Path $fsRoot "legacy.c")) "Converted legacy.c should have UTF-8 BOM."
    Assert-True (Test-HasUtf8Bom -Path (Join-Path $fsRoot "utf8.hpp")) "Updated utf8.hpp should have UTF-8 BOM."
    Assert-True (-not (Test-HasUtf8Bom -Path (Join-Path $fsRoot "build/ignored.c"))) "Excluded build file should not be modified."
    Assert-True (Test-HasUtf8Bom -Path (Join-Path $fsRoot "Libraries/CMSIS/vendor.c")) "Default filesystem scan should still include source files in non-build directories."
    Assert-True (-not (Test-HasUtf8Bom -Path (Join-Path $fsRoot "firmware.uvprojx"))) "Keil project files should not match the default source file filter."

    $firmwareRoot = New-TestRoot -Name "firmware"
    $tempRoots += $firmwareRoot
    New-Item -ItemType Directory -Path (Join-Path $firmwareRoot "src") | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $firmwareRoot "Libraries/CMSIS") | Out-Null
    Write-EncodedFile -Path (Join-Path $firmwareRoot "src/app.c") -Text "// $textChineseComment app`r`n" -Encoding $gb2312
    Write-EncodedFile -Path (Join-Path $firmwareRoot "Libraries/CMSIS/vendor.c") -Text "// $textChineseComment vendor`r`n" -Encoding $gb2312

    $firmwareVerifyBefore = Invoke-Tool -Script $verifyScript -ToolParams @{ ProjectRoot = $firmwareRoot; FirmwareSafe = $true } -ExpectedExitCode 1
    Assert-True ($firmwareVerifyBefore.Contains("Candidate Files: 1")) "FirmwareSafe should exclude common embedded vendor directories."
    Invoke-Tool -Script $convertScript -ToolParams @{ ProjectRoot = $firmwareRoot; FirmwareSafe = $true } -ExpectedExitCode 0 | Out-Null
    Assert-True (Test-HasUtf8Bom -Path (Join-Path $firmwareRoot "src/app.c")) "FirmwareSafe should convert application source files."
    Assert-True (-not (Test-HasUtf8Bom -Path (Join-Path $firmwareRoot "Libraries/CMSIS/vendor.c"))) "FirmwareSafe should leave vendor source files unchanged."

    $utfRoundTripRoot = New-TestRoot -Name "utf-roundtrip"
    $tempRoots += $utfRoundTripRoot
    $utf8BomBytes = [byte[]]@(0xEF, 0xBB, 0xBF) + $utf8NoBom.GetBytes("// $textChineseUtf8Bom`r`n")
    [System.IO.File]::WriteAllBytes((Join-Path $utfRoundTripRoot "utf8-bom.c"), $utf8BomBytes)

    Invoke-Tool -Script $convertScript -ToolParams @{ ProjectRoot = $utfRoundTripRoot; TargetEncoding = "UTF-8" } -ExpectedExitCode 0 | Out-Null
    Invoke-Tool -Script $verifyScript -ToolParams @{ ProjectRoot = $utfRoundTripRoot; TargetEncoding = "UTF-8" } -ExpectedExitCode 0 | Out-Null
    Assert-True (-not (Test-HasUtf8Bom -Path (Join-Path $utfRoundTripRoot "utf8-bom.c"))) "UTF-8 target should remove UTF-8 BOM."
    $utfRoundTripText = Get-Content -Raw -Encoding UTF8 (Join-Path $utfRoundTripRoot "utf8-bom.c")
    Assert-True ($utfRoundTripText.Contains($textChineseUtf8Bom)) "UTF-8 BOM removal should preserve text."

    $gbkRoundTripRoot = New-TestRoot -Name "gbk-roundtrip"
    $tempRoots += $gbkRoundTripRoot
    Write-EncodedFile -Path (Join-Path $gbkRoundTripRoot "utf8-to-gbk.c") -Text "// $textRoundTrip`r`n" -Encoding $utf8NoBom

    Invoke-Tool -Script $convertScript -ToolParams @{ ProjectRoot = $gbkRoundTripRoot; SourceEncoding = "UTF-8"; TargetEncoding = "GBK" } -ExpectedExitCode 0 | Out-Null
    Invoke-Tool -Script $verifyScript -ToolParams @{ ProjectRoot = $gbkRoundTripRoot; TargetEncoding = "GBK" } -ExpectedExitCode 0 | Out-Null
    $gbkText = (Get-EncodingByName -Name "GBK").GetString([System.IO.File]::ReadAllBytes((Join-Path $gbkRoundTripRoot "utf8-to-gbk.c")))
    Assert-True ($gbkText.Contains($textRoundTrip)) "UTF-8 to GBK conversion should preserve text."

    Write-Host "Smoke tests passed."
} finally {
    foreach ($root in $tempRoots) {
        if (Test-Path -LiteralPath $root) {
            Remove-Item -LiteralPath $root -Recurse -Force
        }
    }
}
