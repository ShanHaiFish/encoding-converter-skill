---
name: encoding-converter
description: "Convert source files between text encodings. Use when an agent needs to migrate source comments, verify project encoding status, add or remove BOM, convert between encodings such as UTF-8, UTF-8-BOM, GB2312, GBK, Big5, Shift-JIS, UTF-16LE, or UTF-16BE, use git-tracked-file-aware encoding scans, prepare embedded firmware or Keil MDK source files for Chinese comment readability, or roll back tracked encoding-conversion changes."
---

# Encoding Converter

Use this skill to convert source files between text encodings while avoiding accidental double-conversion. The default workflow remains legacy Chinese source comments to UTF-8 with BOM, but explicit `-SourceEncoding` and `-TargetEncoding` parameters support broader conversions.

## Workflow

1. Check repository status before changing files:

   ```powershell
   git status --short --branch
   ```

2. If the project is not already under git, initialize it and commit a baseline before conversion.

3. Preview the conversion:

   ```powershell
   .\scripts\convert-encoding.ps1 -ProjectRoot "C:\Path\To\Project" -WhatIf
   ```

4. Convert files:

   ```powershell
   .\scripts\convert-encoding.ps1 -ProjectRoot "C:\Path\To\Project"
   ```

5. Verify the result:

   ```powershell
   .\scripts\verify-encoding.ps1 -ProjectRoot "C:\Path\To\Project"
   ```

6. Spot-check converted files and run the project build.

7. Commit the encoding migration separately from semantic code changes.

## Embedded Firmware / Keil Workflow

For MCU firmware projects, keep the first pass narrow and build-verified:

```powershell
.\scripts\convert-encoding.ps1 `
    -ProjectRoot "C:\Path\To\Firmware" `
    -FirmwareSafe `
    -WhatIf
```

- Use `-FirmwareSafe` for an initial pass when third-party or vendor trees should remain byte-identical. It adds common embedded vendor directories such as `Libraries`, `CMSIS`, `Middlewares`, `SEGGER`, and `FreeModbus` to `-ExcludeDirs`.
- Prefer `-IncludeDirs` for known application-owned folders such as `src`, `User`, `FOC`, `App`, or `Core/Src`.
- Do not include Keil project files such as `.uvprojx` or `.uvoptx` unless the user explicitly asks for project-file text conversion.
- After conversion, run the real firmware build. For Keil MDK, inspect the build log for `0 Error(s)` instead of trusting only the process exit code.

## Script Usage

Run the scripts from this skill folder, or copy `scripts/*.ps1` into the target project if that is more convenient. If your agent exposes a skill root path, build the script path from that root:

```powershell
$skillScripts = "C:\Path\To\agent-skills\encoding-converter\scripts"
& "$skillScripts\convert-encoding.ps1" -ProjectRoot "C:\Path\To\Project" -WhatIf
```

## convert-encoding.ps1

Defaults:

| Parameter | Default | Notes |
| --- | --- | --- |
| `-ProjectRoot` | current directory | Target project root. |
| `-SourceEncoding` | `Auto` | Auto detects BOM, ASCII, strict UTF-8, and legacy Chinese byte patterns. Use explicit encodings for reliable mutual conversion. |
| `-LegacyEncoding` | `GB2312` | Fallback used when Auto detects legacy Chinese byte patterns. Use `GBK`, `Big5`, etc. when appropriate. |
| `-TargetEncoding` | `UTF-8-BOM` | Supports common .NET names plus aliases such as `UTF-8`, `UTF-8-BOM`, `UTF-16LE`, and `UTF-16BE`. |
| `-ConvertAscii` | off | Convert ASCII-only files too. By default they are skipped. |
| `-ScanMode` | `Auto` | `Auto` uses git tracked files when available, otherwise filesystem scanning. |
| `-IncludeDirs` | empty | Optional scan boundary. Empty means all candidate files. |
| `-ExcludeFiles` | empty | Accepts either relative paths or leaf filenames. |
| `-ExcludeDirs` | generic VCS/dependency/build dirs | Avoid `.git`, `node_modules`, build output, and common binary output dirs. |
| `-FileFilter` | common C/C++/assembly source extensions | Add docs such as `*.md` or `*.txt` only when explicitly needed. |
| `-FirmwareSafe` | off | Add common embedded vendor directories to `-ExcludeDirs`. |
| `-WhatIf` | off | Preview only; no writes. |

Behavior:

- Skip files already matching the requested target encoding.
- Skip pure ASCII files unless `-ConvertAscii` is used.
- Add or remove BOM according to `-TargetEncoding`.
- Convert files using explicit source encoding when provided.
- In Auto mode, detect BOM, ASCII, strict UTF-8, and legacy Chinese byte patterns using `-LegacyEncoding`.
- Skip unknown non-UTF-8 files instead of guessing.
- Return exit code `1` only when conversion errors occur.

## verify-encoding.ps1

Use this after conversion and in CI-style checks.

```powershell
.\scripts\verify-encoding.ps1 -ProjectRoot "C:\Path\To\Project"
```

It reports:

- effective scan mode and candidate file count.
- target-encoding files.
- files needing conversion.
- ASCII files skipped by default.
- unknown/unsupported files.

It exits with code `1` when any candidate file still needs conversion or has unknown encoding.

## Scan Strategy

Prefer `-ScanMode Auto` for open-source use:

- In a git worktree, scan only tracked files. This avoids untracked build artifacts and dependency caches.
- Outside git, scan the filesystem using `-FileFilter`, `-IncludeDirs`, and `-ExcludeDirs`.
- Use `-ScanMode Filesystem` when untracked files must be included.
- Use `-ScanMode Tracked` when a git-only check should fail outside a repository.

Directories are only scan boundaries. Encoding state decides whether a candidate file is converted.

## Encoding Notes

Prefer explicit `-SourceEncoding` for non-UTF encodings that cannot be reliably auto-detected. Auto mode is intentionally conservative; it does not pretend to distinguish every possible legacy encoding.

## rollback-encoding.ps1

Use this only when the conversion result should be discarded.

```powershell
.\scripts\rollback-encoding.ps1 -ProjectRoot "C:\Path\To\Project" -WhatIf
.\scripts\rollback-encoding.ps1 -ProjectRoot "C:\Path\To\Project"
```

The rollback script reverts tracked changes matching `-FileFilter` from `HEAD` using git. It does not delete untracked files.

## Safety Rules

- Do not hand-repair already-garbled Chinese text unless the original encoding can be proven.
- Decide the firmware vendor boundary before conversion; use `-FirmwareSafe`, `-IncludeDirs`, or explicit `-ExcludeDirs` when third-party code should stay byte-identical.
- Keep encoding-only commits separate from logic, formatting, and generated-file changes.
- For Keil MDK projects, UTF-8 with BOM is often the safest target for files containing Chinese comments.
