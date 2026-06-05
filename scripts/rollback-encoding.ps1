# rollback-encoding.ps1
# 功能：回滚编码转换（使用 Git）

param(
    [string]$ProjectRoot = (Get-Location).Path
)

Set-Location $ProjectRoot

# 检查是否是 Git 仓库
if (-not (Test-Path ".git")) {
    Write-Host "ERROR: Not a Git repository" -ForegroundColor Red
    return
}

# 检查是否有未提交的更改
$status = git status --porcelain
if ($status) {
    Write-Host "WARNING: There are uncommitted changes:" -ForegroundColor Yellow
    $status | Select-Object -First 10 | ForEach-Object { Write-Host $_ }
    if ($status.Count -gt 10) {
        Write-Host "... and $($status.Count - 10) more" -ForegroundColor Gray
    }
    Write-Host "`nPlease commit or stash changes before rollback." -ForegroundColor Yellow
    return
}

# 回滚所有 .c 和 .h 文件
Write-Host "Rolling back .c and .h files to last commit..." -ForegroundColor Cyan
git checkout -- "*.c" "*.h"

if ($LASTEXITCODE -eq 0) {
    Write-Host "Successfully rolled back all .c and .h files." -ForegroundColor Green
} else {
    Write-Host "ERROR: Rollback failed" -ForegroundColor Red
}
