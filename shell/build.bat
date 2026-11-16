@echo off
setlocal
cd /d "%~dp0"
rem Builds AetherCanvas.exe (the window round the Python backend) and puts it beside app.py. Needs Visual Studio 2022 + CMake.
cmake -B build -G "Visual Studio 17 2022" -A x64 || goto :error
cmake --build build --config Release || goto :error
copy /y build\Release\AetherCanvas.exe ..\AetherCanvas.exe >nul || goto :error
echo Built: ..\AetherCanvas.exe
exit /b 0
:error
echo Build failed, see above.
pause
exit /b 1
