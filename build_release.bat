@echo off
rem Builds the Windows release: release\FreeformCanvas.zip, ready to attach
rem to a GitHub release. Run it from the repository folder:
rem     build_release.bat
rem
rem The zip holds one folder, FreeformCanvas\, with the game, its assets and
rem data folders, and the README and ATTRIBUTION files. The game looks for
rem assets\ and data\ next to FreeformCanvas.exe, so they must stay together.

setlocal
set OUT=release\FreeformCanvas

rem Run from the repository folder even when double-clicked from elsewhere.
cd /d "%~dp0"

where odin >nul 2>nul
if errorlevel 1 (
    echo odin wasn't found. Run this from a terminal where "odin version" works.
    goto :fail
)

if exist release rmdir /s /q release
mkdir %OUT%

rem -o:speed: optimised build. -subsystem:windows: no console window behind
rem the game. raylib is linked in statically, so no DLLs are needed.
odin build src -o:speed -subsystem:windows -out:%OUT%\FreeformCanvas.exe
if errorlevel 1 (
    echo.
    echo -subsystem:windows failed; building with a console window instead.
    odin build src -o:speed -out:%OUT%\FreeformCanvas.exe
    if errorlevel 1 (
        echo Build failed. The compiler's message is above.
        goto :fail
    )
)

xcopy /e /i /q assets %OUT%\assets >nul
xcopy /e /i /q data %OUT%\data >nul
copy /y README.md %OUT% >nul
copy /y ATTRIBUTION.md %OUT% >nul

powershell -NoProfile -Command "Compress-Archive -Path 'release\FreeformCanvas' -DestinationPath 'release\FreeformCanvas.zip' -Force"
if errorlevel 1 (
    echo Zipping failed.
    goto :fail
)

echo.
echo Done: release\FreeformCanvas.zip
echo Test it: unzip it somewhere else, not inside this repository, and run FreeformCanvas.exe.
pause
endlocal
exit /b 0

rem Keeps the window open so the error can be read when double-clicked.
:fail
pause
endlocal
exit /b 1