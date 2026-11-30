@echo off
rem AetherCanvas AI - install ComfyUI for this PC's graphics card (NVIDIA, AMD, Intel Arc or none).
rem   setup_comfy.bat              detect the card and set it all up
rem   setup_comfy.bat -Gpu amd     choose: nvidia, nvidia_cu126, amd, intel or cpu
rem   setup_comfy.bat -DryRun      only say what it would do
rem The work is in setup_comfy.ps1; PowerShell 7 is used if installed, else Windows PowerShell.
setlocal
set "PS=powershell"
where pwsh >nul 2>nul && set "PS=pwsh"
%PS% -NoProfile -ExecutionPolicy Bypass -File "%~dp0setup_comfy.ps1" %*
pause
