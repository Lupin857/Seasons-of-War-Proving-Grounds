@echo off
setlocal
cd /d "%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\balance-map.ps1" -Interactive
if errorlevel 1 echo Balance run stopped. Check the message above.
pause
