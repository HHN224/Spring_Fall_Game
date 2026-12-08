@echo off
rem ---------------------------------------------------------------------------
rem  Launcher for COILFALL / 下坠协议
rem
rem  Works from any drive or folder: every path below is relative to this file.
rem  On a fresh copy (fresh git clone) the engine has not imported the assets
rem  yet, so this script runs one headless import pass first. Everything it
rem  generates lives in .godot\ and is disposable.
rem
rem  Extra arguments are forwarded to the engine, e.g.  play.cmd --headless
rem ---------------------------------------------------------------------------
setlocal
pushd "%~dp0"

set "GODOT="

rem 1) Anything already on PATH (godot, godot4, godot4.x).
for %%C in (godot godot4 godot4.7 godot4.6 godot4.5 godot4.4) do (
    if not defined GODOT for /f "delims=" %%P in ('where %%C 2^>nul') do (
        if not defined GODOT set "GODOT=%%P"
    )
)

rem 2) Common install folders, newest build first.
if not defined GODOT call :scan "%LOCALAPPDATA%\Programs\Godot"
if not defined GODOT call :scan "%ProgramFiles%\Godot"
if not defined GODOT call :scan "%ProgramFiles%\Godot Engine"
if not defined GODOT call :scan "%ProgramFiles(x86)%\Godot"
if not defined GODOT call :scan "D:\Applications\Godot"
if not defined GODOT call :scan "D:\Godot"
if not defined GODOT call :scan "C:\Godot"

rem 2b) Steam: the engine also ships as the free Steam app "Godot Engine"
rem     (app id 404790). It lands in <library>\steamapps\common\Godot Engine,
rem     and the library can live on any drive, so walk the likely letters.
for %%D in (C D E F G H I J K) do call :scan "%%D:\steam\steamapps\common\Godot Engine"
for %%D in (C D E F G H I J K) do call :scan "%%D:\SteamLibrary\steamapps\common\Godot Engine"

if not defined GODOT goto :missing

echo Using Godot: %GODOT%

rem 3) Import once if the asset cache is absent. Without this the icon (and any
rem    texture you add later) has no .ctex and the engine re-imports on launch.
if not exist ".godot\imported\*" (
    echo First run: importing assets ^(one time only^)...
    call "%GODOT%" --headless --path . --import
    if errorlevel 1 goto :import_failed
)

call "%GODOT%" --path . %*
set "RESULT=%ERRORLEVEL%"
popd
exit /b %RESULT%

:missing
echo.
echo Godot 4 was not found on PATH, in the usual install folders, or in a
echo Steam library folder.
echo.
echo Fix it in any one of these ways:
echo   1. Install Godot 4.4 or newer, then add it to PATH.
echo   2. Install it from Steam (free app "Godot Engine"), or drop the Godot
echo      folder into one of the scanned locations:
echo        %%LOCALAPPDATA%%\Programs\Godot
echo        %%ProgramFiles%%\Godot
echo        C:\Godot
echo   3. Or open project.godot in the Godot editor and press F5.
echo.
popd
pause
exit /b 1

:import_failed
echo.
echo Found Godot at "%GODOT%" but importing the project failed.
echo Delete the .godot folder and try again, or open project.godot in the editor.
echo.
popd
pause
exit /b 1

rem Recursive search for a Godot build inside one install folder.
:scan
if "%~1"=="" exit /b 0
if not exist "%~1" exit /b 0
for /f "delims=" %%E in ('dir /b /s /o-n "%~1\Godot*.exe" 2^>nul') do (
    if not defined GODOT set "GODOT=%%E"
)
exit /b 0
