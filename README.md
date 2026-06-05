# Encoding Converter Skill

A Codex skill for converting source file encoding, particularly useful for embedded systems projects with Chinese comments.

## Quick Start

```powershell
# 1. Navigate to your project
cd "C:\YourProject"

# 2. Copy scripts to project (optional, or use full path)
Copy-Item "$env:USERPROFILE\.codex\skills\.system\encoding-converter\scripts\*.ps1" .

# 3. Preview conversion
.\convert-encoding.ps1 -WhatIf

# 4. Execute conversion
.\convert-encoding.ps1

# 5. Verify results
.\verify-encoding.ps1
```

## Files

- `SKILL.md` - Skill documentation and usage guide
- `scripts/convert-encoding.ps1` - Main conversion script
- `scripts/verify-encoding.ps1` - Verification script
- `scripts/rollback-encoding.ps1` - Rollback script (Git-based)
- `EXAMPLES.ps1` - Usage examples

## Features

- Smart Chinese character detection (GB2312/GBK)
- Configurable inclusion/exclusion lists
- UTF-8 BOM support
- Git-based rollback
- WhatIf preview mode

## Usage in Codex

This skill is automatically available in Codex. Just ask:

> "Convert my project files from GB2312 to UTF-8 with BOM"

Or reference the skill:

> "Use encoding-converter skill to convert my C files"

## License

MIT License
