# Encoding Converter 使用示例
# 将此文件复制到项目根目录后执行

# 设置执行策略（仅当前会话）
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass

# 定义 Skill 路径
$CODEX_HOME = $env:CODEX_HOME
if (-not $CODEX_HOME) { $CODEX_HOME = "$env:USERPROFILE\.codex" }
$SKILL_SCRIPTS = "$CODEX_HOME\skills\.system\encoding-converter\scripts"

# 示例 1: 基本用法 - 转换当前目录的 .c/.h 文件
Write-Host "=== 示例 1: 基本用法 ===" -ForegroundColor Cyan
Write-Host "预览转换（不实际修改）:"
Write-Host "  & `"$SKILL_SCRIPTS\convert-encoding.ps1`" -WhatIf"
Write-Host ""
Write-Host "执行转换:"
Write-Host "  & `"$SKILL_SCRIPTS\convert-encoding.ps1`""
Write-Host ""
Write-Host "验证结果:"
Write-Host "  & `"$SKILL_SCRIPTS\verify-encoding.ps1`""
Write-Host ""

# 示例 2: 自定义目录和排除列表
Write-Host "=== 示例 2: 自定义配置 ===" -ForegroundColor Cyan
Write-Host @"
& "$SKILL_SCRIPTS\convert-encoding.ps1" ``
    -ProjectRoot "C:\MyProject" ``
    -IncludeDirs @('src', 'app', 'lib') ``
    -ExcludeFiles @('config.h', 'version.c') ``
    -ExcludeDirs @('vendor', 'third_party', 'build') ``
    -FileFilter @('*.c', '*.h', '*.cpp')
"@
Write-Host ""

# 示例 3: 转换其他编码（如 GBK）
Write-Host "=== 示例 3: 其他编码 ===" -ForegroundColor Cyan
Write-Host "  & `"$SKILL_SCRIPTS\convert-encoding.ps1`" -SourceEncoding `"GBK`""
Write-Host ""

# 示例 4: 回滚转换
Write-Host "=== 示例 4: 回滚 ===" -ForegroundColor Cyan
Write-Host "  & `"$SKILL_SCRIPTS\rollback-encoding.ps1`""
Write-Host ""

# 示例 5: 完整工作流
Write-Host "=== 示例 5: 完整工作流 ===" -ForegroundColor Cyan
Write-Host @"
# 1. 进入项目目录
cd "C:\MyProject"

# 2. 提交当前状态
git add -A
git commit -m "chore: backup before encoding conversion"

# 3. 预览转换
& "$SKILL_SCRIPTS\convert-encoding.ps1" -WhatIf

# 4. 执行转换
& "$SKILL_SCRIPTS\convert-encoding.ps1"

# 5. 验证结果
& "$SKILL_SCRIPTS\verify-encoding.ps1"

# 6. 抽查文件（手动检查 2-3 个文件）

# 7. 编译测试

# 8. 提交转换结果
git add -A
git commit -m "refactor: convert encoding from GB2312 to UTF-8 with BOM"
"@
