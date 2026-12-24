@echo off
setlocal
if not exist "%~dp0.playtest\Oasis-Playtest.exe" (
    echo Build the Map Playtest preset in Godot first. See docs\playtesting.md.
    pause
    exit /b 1
)
start "Oasis - Map Playtest" /D "%~dp0" "%~dp0.playtest\Oasis-Playtest.exe" --rendering-method forward_plus --log-file "%~dp0.playtest\playtest.log"
