@echo off
setlocal
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File "%~dp0tools\playtest-dev.ps1" %*
if errorlevel 1 (
    echo Oasis could not start. See the message above and the .playtest logs.
    pause
    exit /b 1
)
