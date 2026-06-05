---
name: encoding-converter
description: "Convert legacy Chinese source files from GB2312/GBK-style encodings to UTF-8 with BOM. Use when Codex needs to migrate source comments, verify project encoding status, add BOM to UTF-8 Chinese files, use git-tracked-file-aware encoding scans, or roll back tracked encoding-conversion changes."
---

# Encoding Converter

Use this skill to migrate source files with Chinese comments to UTF-8 with BOM while avoiding accidental double-conversion of files that are already UTF-8. The scripts decide whether a file needs work from its encoding state, not from project-specific directory names.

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

## Script Usage

Run the scripts from this skill folder, or copy `scripts/*.ps1` into the target project if that is more convenient.

If the skill is installed under `$CODEX_HOME\skills\encoding-converter`, scripts are available at:

```powershell
$skillScripts = "$env:CODEX_HOME\skills\encoding-converter\scripts"
if (-not $env:CODEX_HOME) {
    $skillScripts = "$env:USERPROFILE\.codex\skills\encoding-converter\scripts"
}
& "$skillScripts\convert-encoding.ps1" -ProjectRoot "C:\Path\To\Project" -WhatIf
```

## convert-encoding.ps1

Defaults:

| Parameter | Default | Notes |
| --- | --- | --- |
| `-ProjectRoot` | current directory | Target project root. |
| `-SourceEncoding` | `GB2312` | Use `GBK` when the project is known to use GBK. |
| `-TargetEncoding` | `UTF-8-BOM` | Currently the only supported target. |
| `-ScanMode` | `Auto` | `Auto` uses git tracked files when available, otherwise filesystem scanning. |
| `-IncludeDirs` | empty | Optional scan boundary. Empty means all candidate files. |
| `-ExcludeFiles` | empty | Accepts either relative paths or leaf filenames. |
| `-ExcludeDirs` | generic VCS/dependency/build dirs | Avoid `.git`, `node_modules`, build output, and common binary output dirs. |
| `-FileFilter` | common C/C++/assembly source extensions | Add docs such as `*.md` or `*.txt` only when explicitly needed. |
| `-WhatIf` | off | Preview only; no writes. |

Behavior:

- Skip files that already have UTF-8 BOM.
- Skip pure ASCII files; English-only files do not need conversion.
- Add BOM to UTF-8 Chinese files that do not already have BOM.
- Convert non-UTF-8 files that match legacy Chinese byte ranges with `-SourceEncoding`.
- Skip unknown non-UTF-8 files instead of guessing.
- Return exit code `1` only when conversion errors occur.

## verify-encoding.ps1

Use this after conversion and in CI-style checks.

```powershell
.\scripts\verify-encoding.ps1 -ProjectRoot "C:\Path\To\Project"
```

It reports:

- effective scan mode and candidate file count.
- UTF-8 BOM files.
- UTF-8 Chinese files missing BOM.
- remaining source-encoding Chinese candidates.
- ASCII files.
- other/unknown files.

It exits with code `1` when any Chinese file still needs conversion or BOM insertion.

## Scan Strategy

Prefer `-ScanMode Auto` for open-source use:

- In a git worktree, scan only tracked files. This avoids untracked build artifacts and dependency caches.
- Outside git, scan the filesystem using `-FileFilter`, `-IncludeDirs`, and `-ExcludeDirs`.
- Use `-ScanMode Filesystem` when untracked files must be included.
- Use `-ScanMode Tracked` when a git-only check should fail outside a repository.

Directories are only scan boundaries. Encoding state decides whether a candidate file is converted.

## rollback-encoding.ps1

Use this only when the conversion result should be discarded.

```powershell
.\scripts\rollback-encoding.ps1 -ProjectRoot "C:\Path\To\Project" -WhatIf
.\scripts\rollback-encoding.ps1 -ProjectRoot "C:\Path\To\Project"
```

The rollback script reverts tracked changes matching `-FileFilter` from `HEAD` using git. It does not delete untracked files.

## Safety Rules

- Do not hand-repair already-garbled Chinese text unless the original encoding can be proven.
- Do not convert vendored or generated files unless the user explicitly includes them.
- Keep encoding-only commits separate from logic, formatting, and generated-file changes.
- For Keil MDK projects, prefer UTF-8 with BOM for files containing Chinese comments.
