@echo off
rem Start ComfyUI in its own window unless it already answers; called by run.bat and run-lan.bat.
rem Where ComfyUI is, first found wins:
rem   COMFYUI_DIR   a ComfyUI folder you set yourself
rem   comfyui.txt   written by setup_comfy.bat (the portable build for this PC's card)
rem   C:\cc\ComfyUI the old default
rem   COMFYUI_ARGS  flags for main.py (default: the README's; setup adds --cpu on a PC without a usable card)
rem   COMFY_SERVER  skipped when this points at another machine
setlocal
set "COMFY_PY="
set "COMFY_EXTRA="
if not defined COMFYUI_DIR if exist "%~dp0comfyui.txt" (
    for /f "usebackq eol=# tokens=1,* delims==" %%a in ("%~dp0comfyui.txt") do (
        if "%%a"=="dir" set "COMFYUI_DIR=%%b"
        if "%%a"=="python" set "COMFY_PY=%%b"
        if "%%a"=="args" set "COMFY_EXTRA=%%b"
    )
)
if not defined COMFYUI_DIR set "COMFYUI_DIR=C:\cc\ComfyUI"
if not defined COMFYUI_ARGS set "COMFYUI_ARGS=--disable-comfy-compiler --disable-dynamic-vram --disable-async-offload --cache-ram 6 16"
if not defined COMFY_SERVER set "COMFY_SERVER=http://127.0.0.1:8188"

echo %COMFY_SERVER% | findstr /i "127.0.0.1 localhost" >nul || (
    echo Using ComfyUI at %COMFY_SERVER%
    exit /b 0
)

curl -s -o nul "%COMFY_SERVER%/system_stats" && (
    echo ComfyUI already running at %COMFY_SERVER%
    exit /b 0
)

if not exist "%COMFYUI_DIR%\main.py" (
    echo ComfyUI not found in %COMFYUI_DIR% - run setup_comfy.bat to install it for your graphics card,
    echo or set COMFYUI_DIR to your own ComfyUI folder.
    exit /b 0
)

rem the portable build's own Python (and its flag), a venv's, or the one on PATH
set "COMFY_STANDALONE="
if not defined COMFY_PY if exist "%COMFYUI_DIR%\..\python_embeded\python.exe" set "COMFY_PY=%COMFYUI_DIR%\..\python_embeded\python.exe"
if not defined COMFY_PY if exist "%COMFYUI_DIR%\venv\Scripts\python.exe" set "COMFY_PY=%COMFYUI_DIR%\venv\Scripts\python.exe"
if not defined COMFY_PY set "COMFY_PY=python"
rem -s: the portable Python ignores user site-packages (not --windows-standalone-build, which opens ComfyUI's own page)
echo "%COMFY_PY%" | findstr /i "python_embeded" >nul && set "COMFY_STANDALONE=-s"

echo Starting ComfyUI from %COMFYUI_DIR% ...
rem cmd /k keeps the window open if ComfyUI crashes, so the error stays readable.
start "ComfyUI" /D "%COMFYUI_DIR%" cmd /k ""%COMFY_PY%" %COMFY_STANDALONE% main.py %COMFYUI_ARGS% %COMFY_EXTRA%"

for /l %%i in (1,1,90) do (
    timeout /t 2 /nobreak >nul
    curl -s -o nul "%COMFY_SERVER%/system_stats" && (
        echo ComfyUI is up.
        exit /b 0
    )
)
echo ComfyUI did not answer after 3 minutes - check its window.
exit /b 0
