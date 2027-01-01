@echo off
setlocal
if exist "%~dp0.playtest\native-playtest.lock" goto native_error
if exist "%~dp0.playtest\native-playtest.json" goto native_check
if exist "%~dp0.playtest\bridge.dll" goto native_check
if exist "%~dp0.playtest\build.txt" (
    "%SystemRoot%\System32\findstr.exe" /B /L /C:"native-" "%~dp0.playtest\build.txt" >nul
    if errorlevel 2 goto native_error
    if not errorlevel 1 goto native_check
)
goto launch
:native_check
node "%~dp0tools\native-bridge\deliver.cjs" check-installed
if errorlevel 1 goto native_error
if exist "%~dp0.playtest\native-playtest.lock" goto native_error
:launch
if not exist "%~dp0.playtest\Oasis-Playtest.exe" (
    echo Build the Map Playtest preset in Godot first. See docs\playtesting.md.
    pause
    exit /b 1
)
start "Oasis - Map Playtest" /D "%~dp0" "%~dp0.playtest\Oasis-Playtest.exe" --rendering-method forward_plus --log-file "%~dp0.playtest\playtest.log"
exit /b %errorlevel%
:native_error
echo Oasis could not verify the native player. Check the build and installation lock before retrying.
pause
exit /b 1
