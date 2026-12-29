@echo off
chcp 65001 >nul
echo 正在运行 InFalsusPad v2.027 有线工具链拉取脚本...
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0fetch-tools.ps1" %*
echo.
pause
