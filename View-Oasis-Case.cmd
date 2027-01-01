@echo off
setlocal
set "engine=%USERPROFILE%\Downloads\Godot_v4.6.2-stable_win64.exe\Godot_v4.6.2-stable_win64.exe"
if not exist "%engine%" (
  echo Godot 4.6.2 was not found.
  pause
  exit /b 1
)
if not exist "%~dp0.playtest\case-G.glb" (
  echo Build the G preview with art_pipeline/merchant_case/assembly.py first.
  pause
  exit /b 1
)
start "Oasis Case" "%engine%" --path "%~dp0godot" --rendering-method forward_plus --log-file "%~dp0.playtest\case-inspect.log" --script res://tests/merchant_case_preview.gd -- --inspect
