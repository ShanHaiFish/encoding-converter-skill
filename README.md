# Encoding Converter Agent Skill

A portable agent skill and PowerShell toolkit for converting source files between text encodings.

The repository is designed for any AI coding agent or automation runner that can read `SKILL.md` and execute bundled scripts. Its default behavior still supports the common embedded workflow of migrating legacy Chinese comments to UTF-8 with BOM, but the scripts also support explicit conversions such as UTF-8 to GBK, GBK to UTF-8, UTF-8 BOM to UTF-8 without BOM, and UTF-16 variants.

## What It Does

- Converts candidate source files between supported .NET text encodings.
- Defaults to `SourceEncoding=Auto`, `LegacyEncoding=GB2312`, and `TargetEncoding=UTF-8-BOM`.
- Supports explicit source and target encodings, including `UTF-8`, `UTF-8-BOM`, `GB2312`, `GBK`, `Big5`, `Shift-JIS`, `UTF-16LE`, and `UTF-16BE`.
- Skips ASCII/English-only files by default because they do not need conversion.
- Can convert ASCII files too when `-ConvertAscii` is specified.
- Skips files already matching the requested target encoding.
- Uses git tracked files by default when the target project is a git worktree.
- Falls back to filesystem scanning outside git.
- Provides a `-FirmwareSafe` scan option for embedded projects that should leave common vendor trees untouched.
- Provides verification and git-based rollback scripts.

## Repository Layout

```text
encoding-converter/
├── SKILL.md
├── LICENSE
├── README.md
├── agents/
│   └── openai.yaml
├── scripts/
│   ├── convert-encoding.ps1
│   ├── verify-encoding.ps1
│   └── rollback-encoding.ps1
└── tests/
    └── test-smoke.ps1
```

## Install as a Generic Agent Skill

Clone or copy this repository into the skill/plugin directory used by your agent runtime. The installed folder should normally be named `encoding-converter` so the skill name, folder name, and `SKILL.md` frontmatter stay aligned.

```powershell
git clone https://github.com/<owner>/encoding-converter-skill.git encoding-converter
```

Minimum runtime expectation:

- The agent can read `SKILL.md`.
- The agent can run PowerShell scripts in `scripts/`.
- The target project is backed up or committed before conversion.

`agents/openai.yaml` is optional metadata for OpenAI-compatible skill UIs. Other agent platforms can ignore it safely.

## Use the Scripts Directly

Preview the default migration to UTF-8 with BOM:

```powershell
.\scripts\convert-encoding.ps1 -ProjectRoot "C:\Path\To\Project" -WhatIf
```

Convert with explicit source and target encodings:

```powershell
.\scripts\convert-encoding.ps1 `
    -ProjectRoot "C:\Path\To\Project" `
    -SourceEncoding "UTF-8" `
    -TargetEncoding "GBK"
```

Remove UTF-8 BOM:

```powershell
.\scripts\convert-encoding.ps1 `
    -ProjectRoot "C:\Path\To\Project" `
    -TargetEncoding "UTF-8"
```

Preview an embedded firmware conversion while excluding common vendor trees:

```powershell
.\scripts\convert-encoding.ps1 `
    -ProjectRoot "C:\Path\To\Firmware" `
    -FirmwareSafe `
    -WhatIf
```

Verify against a target encoding:

```powershell
.\scripts\verify-encoding.ps1 `
    -ProjectRoot "C:\Path\To\Project" `
    -TargetEncoding "UTF-8-BOM"
```

Roll back tracked source-file changes:

```powershell
.\scripts\rollback-encoding.ps1 -ProjectRoot "C:\Path\To\Project"
```

## Scan Modes

`-ScanMode Auto` is the default:

- In a git worktree, it scans only files returned by `git ls-files`.
- Outside git, it scans the filesystem using `-FileFilter`, `-IncludeDirs`, and `-ExcludeDirs`.

Use `-ScanMode Filesystem` when untracked files must be included. Use `-ScanMode Tracked` when the command should fail outside a git worktree.

## Default File Types

The default `-FileFilter` targets common source files:

```powershell
*.c, *.h, *.cpp, *.hpp, *.cc, *.cxx, *.hh, *.hxx, *.s, *.S, *.asm, *.inc
```

Documentation files such as `*.md` and `*.txt` are not included by default. Add them explicitly only when that is intended.

Keil project files such as `*.uvprojx` and `*.uvoptx` are also not included by default. Keep project-file conversion explicit because those files can carry IDE-specific generated state.

## Embedded Firmware Notes

For Keil MDK or similar MCU firmware repositories:

- Run `-WhatIf` first and inspect the candidate list before writing files.
- Use `-FirmwareSafe` when `Libraries`, `CMSIS`, `Middlewares`, `SEGGER`, `FreeModbus`, or similar vendor directories should remain byte-identical.
- Prefer `-IncludeDirs` for application-owned directories when the project has a mixed vendor/application tree.
- Run the real firmware build after conversion and inspect the build log for errors.
- Keep encoding-only changes in a separate commit from firmware behavior changes.

## Safety Notes

- Commit or otherwise back up the target project before conversion.
- Run `-WhatIf` first and inspect the candidate file list.
- Keep encoding-only changes separate from logic or formatting changes.
- Do not manually repair already-garbled text unless the original encoding can be proven.
- Review and build the target project after conversion.

## Test

Run the smoke test locally:

```powershell
.\tests\test-smoke.ps1
```

The smoke test covers GB2312 conversion, UTF-8-without-BOM BOM insertion, ASCII skip behavior, git-tracked Auto scanning, filesystem scanning, excluded build directories, firmware-safe vendor exclusion, Keil project-file filtering, rollback, UTF-8 BOM removal, and UTF-8 to GBK conversion.

## License

MIT License. See [LICENSE](LICENSE).
