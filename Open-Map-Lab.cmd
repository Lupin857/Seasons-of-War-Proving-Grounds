@echo off
setlocal
set "ENGINE=%USERPROFILE%\Documents\Codex\2026-12-03\can-x20\work\engine\Godot_v4.7.2-stable_win64.exe"
if not exist "%ENGINE%" (
    where godot.exe >nul 2>&1
    if errorlevel 1 (
        echo Open godot\map_lab\map_lab.tscn in Godot 4.7 and press F6.
        pause
        exit /b 1
    )
    set "ENGINE=godot.exe"
)
start "Oasis Map Lab" "%ENGINE%" --path "%~dp0godot" --windowed --resolution 1280x720 res://map_lab/map_lab.tscn
