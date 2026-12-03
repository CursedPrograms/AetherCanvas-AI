# AetherCanvas AI - install ComfyUI for whatever graphics card this PC has (Windows).
#
#   .\setup_comfy.ps1                 detect the card, download and set up ComfyUI next to AetherCanvas
#   .\setup_comfy.ps1 -Gpu amd        choose the build yourself: nvidia, nvidia_cu126, amd, intel or cpu
#   .\setup_comfy.ps1 -DryRun         only say what it would do
#   .\setup_comfy.ps1 -Dir D:\Comfy   install somewhere else (big: about 6 GB unpacked)
#
# It uses ComfyUI's official portable builds, one per card maker, each with its own Python and PyTorch:
#   NVIDIA RTX 20 series and newer   ComfyUI_windows_portable_nvidia.7z      (CUDA 13)
#   NVIDIA GTX 10 series and older   ComfyUI_windows_portable_nvidia_cu126.7z (CUDA 12.6; also Tesla P100, Titan V)
#   AMD Radeon RX 7000 and newer     ComfyUI_windows_portable_amd.7z         (AMD's ROCm for Windows)
#   AMD Radeon RX 6000 (RDNA 2)      not in that build (checked 2026-12-03: its libraries are gfx110x,
#                                    gfx115x and gfx120x only, and AMD's Windows PyTorch starts at RX 7000):
#                                    use comfyui-rocm (patientx-cfz/comfyui-rocm: Windows ROCm with RDNA 2
#                                    support), ComfyUI-Zluda, or Linux (setup_comfy.sh, PyTorch ROCm)
#   Intel Arc                        ComfyUI_windows_portable_intel.7z       (PyTorch XPU)
#   anything else                    the NVIDIA build, run on the processor (slow, but it works)
# Then it adds the ComfyUI-GGUF nodes, points ComfyUI at AetherCanvas's models\ folder, and writes
# comfyui.txt so run.bat, run.ps1 and the Models page find this ComfyUI.
param(
    [ValidateSet("", "nvidia", "nvidia_cu126", "amd", "intel", "cpu")] [string]$Gpu = "",
    [string]$Dir = "",
    [switch]$DryRun,
    [switch]$Force
)
$ErrorActionPreference = "Continue"   # native tools' warnings must not stop it; failures throw below
$ProgressPreference = "SilentlyContinue"   # Invoke-WebRequest is far faster without its progress bar
$Repo = $PSScriptRoot
if (-not $Dir) { $Dir = $Repo }
$Releases = "https://github.com/Comfy-Org/ComfyUI/releases/latest/download"
$GgufZip = "https://github.com/leejet/ComfyUI-GGUF/archive/refs/heads/main.zip"

function Say($text, $colour = "Gray") { Write-Host $text -ForegroundColor $colour }

# ---------------------------------------------------------------- which card
function Find-Gpu {
    $names = @(Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue | ForEach-Object { $_.Name })
    # NVIDIA first: nvidia-smi gives the compute capability, which decides CUDA 13 (7.5+, RTX 20 and up) or 12.6
    $smi = Get-Command nvidia-smi -ErrorAction SilentlyContinue
    if ($smi) {
        $rows = @(& $smi.Source --query-gpu=name,compute_cap --format=csv,noheader 2>$null)
        if ($LASTEXITCODE -eq 0 -and $rows.Count -gt 0) {
            $best = $rows | ForEach-Object { $n, $c = $_ -split ",\s*"; [pscustomobject]@{ Name = $n.Trim(); Cap = [double]$c } } |
                Sort-Object Cap -Descending | Select-Object -First 1
            if ($best.Cap -ge 7.5) { return @("nvidia", $best.Name) }
            return @("nvidia_cu126", $best.Name)
        }
    }
    $nv = $names | Where-Object { $_ -match "NVIDIA|GeForce|Quadro|Tesla|TITAN" } | Select-Object -First 1
    if ($nv) {
        if ($nv -match "GTX|Quadro [KMP]|Tesla [KMPV]|TITAN (X|V|Xp)\b|GT \d") { return @("nvidia_cu126", $nv) }
        return @("nvidia", $nv)
    }
    # AMD: ComfyUI's AMD build (AMD's ROCm for Windows) covers RDNA 3 and newer (RX 7000, 9000,
    # Radeon PRO W7000+, Ryzen AI Max). RDNA 2 (RX 6000, PRO W6000) isn't in it.
    $amd = $names | Where-Object { $_ -match "AMD|Radeon" }
    $rdna = $amd | Where-Object { $_ -match "RX\s*(7[6-9]\d\d|9\d{3})|PRO\s+W[79]\d{3}|AI\s+PRO|Radeon\s+80[56]0S|Radeon\s+(7[68]0M|8[4-9]0M)" } | Select-Object -First 1
    if ($rdna) { return @("amd", $rdna) }
    $rdna2 = $amd | Where-Object { $_ -match "RX\s*6[4-9]\d\d|PRO\s+W6\d{3}" } | Select-Object -First 1
    if ($rdna2) { return @("amd_rdna2", $rdna2) }
    $arc = $names | Where-Object { $_ -match "Intel.*Arc" } | Select-Object -First 1
    if ($arc) { return @("intel", $arc) }
    if ($amd) { return @("cpu", "$(@($amd)[0]) (too old for AMD's ROCm: RX 6000 or newer is needed)") }
    return @("cpu", $(if ($names) { $names[0] } else { "no graphics card found" }))
}

if ($Gpu) { $Build = $Gpu; $Card = "(chosen with -Gpu)" } else { $Build, $Card = Find-Gpu }
if ($Build -eq "amd_rdna2") {
    Say "AetherCanvas AI - ComfyUI setup" Cyan
    Say "  graphics card : $Card"
    Say "  Radeon RX 6000 cards (RDNA 2) aren't supported by ComfyUI's AMD build for Windows, nor by AMD's" Yellow
    Say "  Windows PyTorch: both start at the RX 7000 series. What works on this card:" Yellow
    Say "    - Windows: comfyui-rocm (github.com/patientx-cfz/comfyui-rocm), a ComfyUI with ROCm for Windows"
    Say "      that supports the RX 6000 series; install it, then point AetherCanvas at it with COMFYUI_DIR"
    Say "    - Windows, the fallback: ComfyUI-Zluda (github.com/patientx/ComfyUI-Zluda)"
    Say "    - Linux: ./setup_comfy.sh amd (PyTorch's ROCm build supports the RX 6000 series)"
    Say "    - Windows, slow: .\setup_comfy.ps1 -Gpu cpu"
    Say "  .\setup_comfy.ps1 -Gpu amd installs the AMD build anyway (it won't find the card)." Yellow
    exit 2
}
$Package = if ($Build -eq "cpu") { "nvidia" } else { $Build }
$Archive = "ComfyUI_windows_portable_$Package.7z"
$ExtraArgs = if ($Build -eq "cpu") { "--cpu" } else { "" }

Say "AetherCanvas AI - ComfyUI setup" Cyan
Say "  graphics card : $Card"
Say "  build         : $Archive$(if ($ExtraArgs) { '  (run on the processor: slow)' })"
Say "  install into  : $Dir"
if ($Build -eq "cpu") { Say "  No supported graphics card: images will take minutes each. NVIDIA, AMD RX 6000+ or Intel Arc is recommended." Yellow }
if ($Build -eq "amd") { Say "  AMD needs Windows 11 and a current Adrenalin driver (amd.com/support)." Yellow }
if ($Build -like "nvidia*") { Say "  Update your NVIDIA driver first if it is more than a few months old." Yellow }

$Portable = Join-Path $Dir "ComfyUI_windows_portable"
$Comfy = Join-Path $Portable "ComfyUI"
$Py = Join-Path $Portable "python_embeded\python.exe"
if ($DryRun) { Say "Dry run: nothing downloaded." Cyan; exit 0 }

# ---------------------------------------------------------------- download and unpack
if ((Test-Path (Join-Path $Comfy "main.py")) -and -not $Force) {
    Say "ComfyUI is already in $Portable - keeping it (use -Force to install it again)." Green
} else {
    $Downloads = Join-Path $Dir "downloads"
    New-Item -ItemType Directory -Force $Downloads | Out-Null
    $File = Join-Path $Downloads $Archive
    Say "Downloading $Archive (1.5 to 2 GB; an interrupted download carries on where it stopped) ..." Cyan
    # curl.exe ships with Windows 10 and 11; -C - resumes, --fail stops on an error page
    & curl.exe -L --fail -C - --retry 5 -o $File "$Releases/$Archive"
    if ($LASTEXITCODE -ne 0) { throw "The download failed (curl exit $LASTEXITCODE). Run setup_comfy again to carry on." }

    Say "Unpacking (a few minutes) ..." Cyan
    if ($Force -and (Test-Path $Portable)) { Remove-Item -Recurse -Force $Portable }
    # Windows' own tar (libarchive) reads .7z; 7-Zip and py7zr are the fall-backs
    & tar.exe -xf $File -C $Dir 2>$null
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path (Join-Path $Comfy "main.py"))) {
        $sz = @((Get-Command 7z -ErrorAction SilentlyContinue).Source, "$env:ProgramFiles\7-Zip\7z.exe") | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
        if ($sz) { & $sz x $File "-o$Dir" -y | Out-Null }
        else { & python -m pip install --quiet py7zr; & python -c "import py7zr,sys; py7zr.SevenZipFile(sys.argv[1]).extractall(sys.argv[2])" $File $Dir }
    }
    if (-not (Test-Path (Join-Path $Comfy "main.py"))) { throw "Unpacking failed: $Comfy\main.py is missing. Unpack $File yourself with 7-Zip into $Dir and run setup_comfy again." }
    Remove-Item $File -ErrorAction SilentlyContinue   # 2 GB that is no longer needed
}

# ---------------------------------------------------------------- the GGUF nodes (leejet's fork reads Qwen-Image 2.1)
$Gguf = Join-Path $Comfy "custom_nodes\ComfyUI-GGUF"
if (-not (Test-Path (Join-Path $Gguf "__init__.py"))) {
    Say "Adding the ComfyUI-GGUF nodes ..." Cyan
    $zip = Join-Path $env:TEMP "ComfyUI-GGUF.zip"
    Invoke-WebRequest $GgufZip -OutFile $zip -UseBasicParsing -ErrorAction Stop
    $tmp = Join-Path $env:TEMP "ComfyUI-GGUF-unzip"
    Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue
    Expand-Archive $zip $tmp -ErrorAction Stop
    Move-Item (Get-ChildItem $tmp -Directory | Select-Object -First 1).FullName $Gguf -ErrorAction Stop
    Remove-Item -Recurse -Force $tmp, $zip -ErrorAction SilentlyContinue
}
Say "Installing the GGUF nodes' Python packages ..." Cyan
& $Py -s -m pip install --quiet -r (Join-Path $Gguf "requirements.txt")
if ($LASTEXITCODE -ne 0) { throw "pip could not install ComfyUI-GGUF's requirements." }

# ---------------------------------------------------------------- point ComfyUI at AetherCanvas's models\
$Yaml = Join-Path $Comfy "extra_model_paths.yaml"
$models = (Join-Path $Repo "models") -replace "\\", "/"
New-Item -ItemType Directory -Force (Join-Path $Repo "models") | Out-Null
$out = New-Object System.Collections.Generic.List[string]
$out.Add("# Written by AetherCanvas AI's setup_comfy: ComfyUI reads the weights from AetherCanvas's models\ folder.")
$keep = $true
foreach ($line in Get-Content (Join-Path $Repo "extra_model_paths.example.yaml")) {
    if ($line -match "^#") { continue }
    if ($line -match "^(\w+):") { $section = $Matches[1]; $keep = $true }
    if ($line -match "^\s+base_path:\s*(.+)$") {
        if ($section -eq "qwen_image_gguf") { $line = "    base_path: $models" }
        elseif (-not (Test-Path $Matches[1].Trim())) { $keep = $false; $out.RemoveAt($out.Count - 1); continue }   # an optional drive this PC hasn't got
    }
    if ($keep) { $out.Add($line) }
}
[IO.File]::WriteAllLines($Yaml, $out, (New-Object Text.UTF8Encoding $false))   # no BOM: ComfyUI's YAML reader trips on one
Say "Wrote $Yaml" Green

# ---------------------------------------------------------------- tell the launchers where it is
$cfg = @("# Written by setup_comfy: where AetherCanvas finds ComfyUI (run.bat, run.ps1, the Models page).",
         "dir=$Comfy", "python=$Py", "args=$ExtraArgs", "build=$Build")
[IO.File]::WriteAllLines((Join-Path $Repo "comfyui.txt"), [string[]]$cfg, (New-Object Text.UTF8Encoding $false))
Say ""
Say "ComfyUI is ready ($Build)." Green
Say "Next: run run.bat (or run.ps1), open http://127.0.0.1:7870 and download the models on the Models page." Green
