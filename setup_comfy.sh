#!/bin/bash
# AetherCanvas AI - install ComfyUI for this machine's graphics card (Linux and macOS).
#
#   ./setup_comfy.sh              detect the card, clone ComfyUI next to AetherCanvas, install the right PyTorch
#   ./setup_comfy.sh amd          choose it yourself: nvidia, nvidia_cu126, amd, intel, mac or cpu
#   DRY_RUN=1 ./setup_comfy.sh    only say what it would do
#
# PyTorch per card, as ComfyUI's own install guide gives it:
#   NVIDIA RTX 20 and newer  cu130      NVIDIA GTX 10 and older  cu126
#   AMD Radeon (ROCm)        rocm7.2    Intel Arc                xpu
#   Apple silicon            the default build (Metal)          none   cpu, run with --cpu
# Windows users: run setup_comfy.bat instead (it uses ComfyUI's portable builds).
set -e
cd "$(dirname "$0")"
REPO="$(pwd)"
COMFY="$REPO/comfyui/ComfyUI"
BUILD="${1:-}"
CARD="(chosen on the command line)"

if [ -z "$BUILD" ]; then
    if [ "$(uname)" = "Darwin" ]; then
        BUILD=mac; CARD="$(sysctl -n machdep.cpu.brand_string 2>/dev/null)"
    elif command -v nvidia-smi >/dev/null && nvidia-smi >/dev/null 2>&1; then
        ROW="$(nvidia-smi --query-gpu=name,compute_cap --format=csv,noheader | sort -t, -k2 -nr | head -1)"
        CARD="${ROW%%,*}"; CAP="${ROW##*, }"
        if awk "BEGIN{exit !($CAP >= 7.5)}"; then BUILD=nvidia; else BUILD=nvidia_cu126; fi
    else
        GPUS="$(lspci 2>/dev/null | grep -Ei 'vga|3d|display' || true)"
        if echo "$GPUS" | grep -qiE 'AMD|ATI|Radeon'; then
            BUILD=amd; CARD="$(echo "$GPUS" | grep -iE 'AMD|ATI|Radeon' | head -1 | cut -d: -f3-)"
        elif echo "$GPUS" | grep -qi 'Arc'; then
            BUILD=intel; CARD="$(echo "$GPUS" | grep -i 'Arc' | head -1 | cut -d: -f3-)"
        else
            BUILD=cpu; CARD="no supported graphics card found"
        fi
    fi
fi

case "$BUILD" in
    nvidia)       INDEX="--extra-index-url https://download.pytorch.org/whl/cu130" ;;
    nvidia_cu126) INDEX="--extra-index-url https://download.pytorch.org/whl/cu126" ;;
    amd)          INDEX="--index-url https://download.pytorch.org/whl/rocm7.2" ;;
    intel)        INDEX="--index-url https://download.pytorch.org/whl/xpu" ;;
    mac)          INDEX="" ;;
    cpu)          INDEX="--index-url https://download.pytorch.org/whl/cpu" ;;
    *) echo "Unknown build '$BUILD': use nvidia, nvidia_cu126, amd, intel, mac or cpu."; exit 1 ;;
esac
ARGS=""; [ "$BUILD" = cpu ] && ARGS="--cpu"

echo "AetherCanvas AI - ComfyUI setup"
echo "  graphics card : $CARD"
echo "  build         : $BUILD"
echo "  install into  : $COMFY"
[ "$BUILD" = cpu ] && echo "  No supported graphics card: images will take minutes each."
[ "$BUILD" = amd ] && echo "  If ComfyUI later says your card isn't supported, start it with HSA_OVERRIDE_GFX_VERSION=10.3.0 (RX 6000) or 11.0.0 (RX 7000)."
[ -n "$DRY_RUN" ] && { echo "Dry run: nothing installed."; exit 0; }

command -v git >/dev/null || { echo "git is needed: install it first (sudo apt install git, or xcode-select --install)."; exit 1; }
PY3="$(command -v python3.13 || command -v python3.12 || command -v python3)"
mkdir -p "$REPO/comfyui"
[ -f "$COMFY/main.py" ] || git clone --depth 1 https://github.com/Comfy-Org/ComfyUI.git "$COMFY"
[ -x "$COMFY/venv/bin/python" ] || "$PY3" -m venv "$COMFY/venv"
PY="$COMFY/venv/bin/python"
"$PY" -m pip install --upgrade pip
echo "Installing PyTorch ($BUILD) ..."
# shellcheck disable=SC2086
"$PY" -m pip install torch torchvision torchaudio $INDEX
"$PY" -m pip install -r "$COMFY/requirements.txt"

GGUF="$COMFY/custom_nodes/ComfyUI-GGUF"
[ -f "$GGUF/__init__.py" ] || git clone --depth 1 https://github.com/leejet/ComfyUI-GGUF "$GGUF"
"$PY" -m pip install -r "$GGUF/requirements.txt"

# ComfyUI reads the weights from AetherCanvas's models/ folder; optional sections whose drive isn't here are left out
mkdir -p "$REPO/models"
awk -v models="$REPO/models" '
    /^#/ { next }
    /^[A-Za-z0-9_]+:/ { section = $1; sub(":", "", section); held = $0; keep = 1; next }
    /^[ \t]+base_path:/ {
        path = $0; sub(/^[ \t]+base_path:[ \t]*/, "", path)
        if (section == "qwen_image_gguf") { print held; print "    base_path: " models; held = ""; next }
        if (system("test -d \"" path "\"") != 0) { keep = 0; held = ""; next }
        print held; held = ""
    }
    keep { print }
' "$REPO/extra_model_paths.example.yaml" > "$COMFY/extra_model_paths.yaml"
echo "Wrote $COMFY/extra_model_paths.yaml"

printf '%s\n' "# Written by setup_comfy: where AetherCanvas finds ComfyUI (run.sh, the Models page)." \
    "dir=$COMFY" "python=$PY" "args=$ARGS" "build=$BUILD" > "$REPO/comfyui.txt"
echo
echo "ComfyUI is ready ($BUILD)."
echo "Next: ./run.sh, open http://127.0.0.1:7870 and download the models on the Models page."
