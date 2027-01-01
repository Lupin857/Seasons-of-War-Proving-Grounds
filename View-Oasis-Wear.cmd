@echo off
setlocal
set "engine=%USERPROFILE%\Downloads\Godot_v4.6.2-stable_win64.exe\Godot_v4.6.2-stable_win64.exe"
if not exist "%engine%" (
    echo Could not find Godot 4.6.2 at "%engine%"
    pause
    exit /b 1
)
if not exist "%~dp0.playtest" mkdir "%~dp0.playtest"
start "Oasis Wear Studio" "%engine%" --path "%~dp0godot" --rendering-method forward_plus --log-file "%~dp0.playtest\wear-studio.log" --script res://tests/wear_studio.gd
