---
name: encoding-converter
description: "Convert source file encoding (GB2312 to UTF-8 with BOM, etc.) for projects with Chinese comments. Use when user asks to convert file encoding, fix garbled Chinese text, or migrate legacy ANSI/GB2312 projects to UTF-8."
---

# Encoding Converter Skill

Convert source file encoding for projects with Chinese comments, particularly from GB2312 to UTF-8 with BOM.

## When to use

- User asks to convert project files from GB2312/ANSI to UTF-8 with BOM
- User reports garbled Chinese comments in source files
- User wants to improve AI Agent compatibility for reading/writing files
- User needs to unify project encoding for modern toolchain compatibility

## Features

- **Smart detection**: Only converts files containing Chinese characters (skips pure ASCII)
- **Exclusion support**: Configurable file/directory exclusion list
- **BOM handling**: Properly adds UTF-8 BOM (EF BB BF) header
- **Verification**: Built-in verification script to confirm conversion results
- **Rollback support**: Git-based rollback capability

## Quick Start

### 1. Copy scripts to project

```powershell
# Copy scripts to your project root
Copy-Item "$CODEX_HOME\skills\.system\encoding-converter\scripts\*.ps1" -Destination "YourProjectRoot"
```

### 2. Preview conversion (WhatIf mode)

```powershell
.\convert-encoding.ps1 -WhatIf
```

### 3. Execute conversion

```powershell
.\convert-encoding.ps1
```

### 4. Verify results

```powershell
.\verify-encoding.ps1
```

### 5. Rollback if needed

```powershell
.\rollback-encoding.ps1
```

## Script Parameters

### convert-encoding.ps1

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| `-ProjectRoot` | String | Current directory | Project root path |
| `-SourceEncoding` | String | "GB2312" | Source file encoding |
| `-TargetEncoding` | String | "UTF-8-BOM" | Target encoding |
| `-IncludeDirs` | String[] | @('src', 'FOC', 'DX8', 'FreeModbus', 'SEGGER') | Directories to process |
| `-ExcludeFiles` | String[] | @('stm32f10x_it.c', 'stm32f10x_it.h') | Files to exclude |
| `-ExcludeDirs` | String[] | @('Objects', 'Bin', 'Libraries') | Directories to exclude |
| `-FileFilter` | String[] | @('*.c', '*.h') | File patterns to process |
| `-WhatIf` | Switch | False | Preview mode (no changes) |

### verify-encoding.ps1

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| `-ProjectRoot` | String | Current directory | Project root path |
| `-ExcludeDirs` | String[] | @('Objects', 'Bin') | Directories to exclude |

### rollback-encoding.ps1

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| `-ProjectRoot` | String | Current directory | Project root path |

## Examples

### Example 1: Basic GB2312 to UTF-8 BOM conversion

```powershell
# Navigate to project root
cd "C:\MyProject"

# Preview
.\convert-encoding.ps1 -WhatIf

# Convert
.\convert-encoding.ps1

# Verify
.\verify-encoding.ps1
```

### Example 2: Custom directory and exclusion list

```powershell
.\convert-encoding.ps1 `
    -ProjectRoot "C:\MyProject" `
    -IncludeDirs @('src', 'app', 'lib') `
    -ExcludeFiles @('config.h', 'version.c') `
    -ExcludeDirs @('vendor', 'third_party', 'build')
```

### Example 3: Convert from other encoding (e.g., GBK)

```powershell
.\convert-encoding.ps1 -SourceEncoding "GBK"
```

## Workflow

1. **Backup**: Always commit current state before conversion
2. **Preview**: Run with `-WhatIf` to see which files will be converted
3. **Convert**: Execute conversion
4. **Verify**: Run verification script to confirm results
5. **Spot check**: Open 2-3 converted files to verify Chinese displays correctly
6. **Build test**: Compile project to ensure no build errors
7. **Commit**: Commit converted files with descriptive message

## Detection Logic

The script uses byte-level detection to identify Chinese characters:

- **GB2312 range**: First byte 0xB0-0xF7, second byte 0xA1-0xFE
- **GBK extended range**: First byte 0x81-0xFE, second byte 0x40-0xFE

Files are skipped if:
- Already have UTF-8 BOM (EF BB BF)
- Contain no Chinese characters (pure ASCII)
- Match exclusion list

## BOM Handling

UTF-8 BOM (Byte Order Mark) consists of 3 bytes: `EF BB BF`

- Added at the beginning of each converted file
- Ensures editors and tools correctly identify UTF-8 encoding
- Required for Keil MDK-ARM to display Chinese correctly

## Git Integration

### Recommended commit message

```
refactor: Convert project encoding from GB2312 to UTF-8 with BOM

- Converted files: [count]
- Skipped files: [count] (ASCII/excluded)
- Scope: src/, FOC/, DX8/, etc.

Reasons:
- Improve AI Agent read/write efficiency
- Unify encoding standards
- Modern toolchain compatibility
```

### Rollback

If issues occur after conversion:

```powershell
# Option 1: Git rollback (recommended)
.\rollback-encoding.ps1

# Option 2: Manual rollback
git checkout -- "*.c" "*.h"
```

## Troubleshooting

### Issue: Chinese still garbled after conversion

**Solution**: 
1. Verify BOM exists: Check first 3 bytes are `EF BB BF`
2. Check editor encoding: Ensure editor uses UTF-8 (not ANSI)
3. Re-open file: Close and reopen in editor

### Issue: Keil build fails after conversion

**Solution**:
1. Check Keil encoding settings: `Edit → Configuration → Editor → Encoding`
2. Set to "UTF-8" or "UTF-8 with BOM"
3. Clean and rebuild project

### Issue: Script execution policy error

**Solution**:
```powershell
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass
```

## Best Practices

1. **Always backup**: Commit before conversion
2. **Preview first**: Use `-WhatIf` to verify scope
3. **Verify after**: Run verification script
4. **Spot check**: Manually verify 2-3 files
5. **Build test**: Compile to ensure no errors
6. **Document**: Update AGENTS.md with new encoding info

## Limitations

- **Windows only**: Scripts use PowerShell
- **GB2312/GBK focus**: Optimized for Chinese character detection
- **File types**: Default to .c/.h files (configurable)
- **Large files**: May be slow for very large files (>10MB)

## Future Enhancements

- Support for more source encodings (Big5, Shift-JIS, etc.)
- GUI interface for non-technical users
- Batch processing for multiple projects
- Integration with CI/CD pipeline

## License

MIT License - Free to use and modify

## Credits

Created for AZC48V100A-CLK-YX project encoding migration.
Adapted for general use in embedded systems projects with Chinese comments.
