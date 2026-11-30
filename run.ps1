$VenvDir = "venv"

# the venv's own python (not "activate", which keeps the folder's old path if the folder is ever moved)
$Py = Join-Path $PSScriptRoot "$VenvDir\Scripts\python.exe"
if (-not (Test-Path $Py)) {
    Write-Host "Creating virtual environment..."
    python -m venv $VenvDir
    & $Py -m pip install -r requirements.txt
}

# Start ComfyUI in its own window unless it already answers (see start_comfy.bat).
# Where: COMFYUI_DIR, else comfyui.txt (written by setup_comfy), else C:\cc\ComfyUI.
$Cfg = @{}
$CfgFile = Join-Path $PSScriptRoot "comfyui.txt"
if ((Test-Path $CfgFile) -and -not $env:COMFYUI_DIR) {
    foreach ($line in Get-Content $CfgFile) { if ($line -match "^(\w+)=(.*)$") { $Cfg[$Matches[1]] = $Matches[2] } }
}
$ComfyDir = if ($env:COMFYUI_DIR) { $env:COMFYUI_DIR } elseif ($Cfg.dir) { $Cfg.dir } else { "C:\cc\ComfyUI" }
$ComfyArgs = if ($env:COMFYUI_ARGS) { $env:COMFYUI_ARGS } else { "--disable-comfy-compiler --disable-dynamic-vram --disable-async-offload --cache-ram 6 16" }
if ($Cfg.args) { $ComfyArgs = "$ComfyArgs $($Cfg.args)" }   # --cpu on a PC without a usable card
$ComfyServer = if ($env:COMFY_SERVER) { $env:COMFY_SERVER } else { "http://127.0.0.1:8188" }
function Test-Comfy { try { Invoke-WebRequest "$ComfyServer/system_stats" -UseBasicParsing -TimeoutSec 2 | Out-Null; $true } catch { $false } }

if ($ComfyServer -notmatch "127\.0\.0\.1|localhost") {
    Write-Host "Using ComfyUI at $ComfyServer"
} elseif (Test-Comfy) {
    Write-Host "ComfyUI already running at $ComfyServer"
} elseif (-not (Test-Path "$ComfyDir\main.py")) {
    Write-Host "ComfyUI not found in $ComfyDir - run setup_comfy.ps1 to install it for your graphics card, or set COMFYUI_DIR."
} else {
    # the portable build's own Python, a venv's, or the one on PATH
    $Embedded = Join-Path $ComfyDir "..\python_embeded\python.exe"
    $ComfyPy = if ($Cfg.python) { $Cfg.python }
               elseif (Test-Path $Embedded) { $Embedded }
               elseif (Test-Path "$ComfyDir\venv\Scripts\python.exe") { "$ComfyDir\venv\Scripts\python.exe" }
               else { "python" }
    # -s: the portable Python ignores user site-packages
    $Standalone = if ($ComfyPy -match "python_embeded") { "-s" } else { "" }
    Write-Host "Starting ComfyUI from $ComfyDir ..."
    # cmd /k keeps the window open if ComfyUI crashes, so the error stays readable.
    Start-Process cmd -ArgumentList "/k", "`"`"$ComfyPy`" $Standalone main.py $ComfyArgs`"" -WorkingDirectory $ComfyDir
    $up = $false
    for ($i = 0; $i -lt 90 -and -not $up; $i++) { Start-Sleep 2; $up = Test-Comfy }
    if ($up) { Write-Host "ComfyUI is up." } else { Write-Host "ComfyUI did not answer after 3 minutes - check its window." }
}

Write-Host "Starting AetherCanvas AI on http://127.0.0.1:7870"
& $Py app.py
