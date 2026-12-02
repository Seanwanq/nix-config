@echo off
rem Double-click launcher for install-wsl.ps1; extra arguments are passed through.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0install-wsl.ps1" %*
echo.
pause
