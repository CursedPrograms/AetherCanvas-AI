#!/bin/bash
set -e
VENV_DIR="venv"

# the venv's own python (not "activate", which keeps the folder's old path if the folder is ever moved)
cd "$(dirname "$0")"
pick() { if [ -x "$VENV_DIR/Scripts/python.exe" ]; then PY="$VENV_DIR/Scripts/python.exe"; else PY="$VENV_DIR/bin/python"; fi; }
pick
if [ ! -x "$PY" ]; then
    echo "Creating virtual environment..."
    python3 -m venv "$VENV_DIR"
    pick
    "$PY" -m pip install -r requirements.txt
fi

# Start ComfyUI unless it already answers. Where: COMFYUI_DIR, else comfyui.txt (written by setup_comfy.sh).
COMFY_SERVER="${COMFY_SERVER:-http://127.0.0.1:8188}"
COMFY_ARGS="${COMFYUI_ARGS:---disable-comfy-compiler --disable-dynamic-vram --disable-async-offload --cache-ram 6 16}"
cfg() { if [ -z "$COMFYUI_DIR" ] && [ -f comfyui.txt ]; then sed -n "s/^$1=//p" comfyui.txt | head -1; fi; true; }
COMFY_DIR="${COMFYUI_DIR:-$(cfg dir)}"
if ! echo "$COMFY_SERVER" | grep -qE '127\.0\.0\.1|localhost'; then
    echo "Using ComfyUI at $COMFY_SERVER"
elif curl -s -o /dev/null "$COMFY_SERVER/system_stats"; then
    echo "ComfyUI already running at $COMFY_SERVER"
elif [ -z "$COMFY_DIR" ] || [ ! -f "$COMFY_DIR/main.py" ]; then
    echo "ComfyUI not found - run ./setup_comfy.sh to install it for your graphics card, or set COMFYUI_DIR."
else
    COMFY_PY="$(cfg python)"
    if [ -z "$COMFY_PY" ]; then COMFY_PY="$COMFY_DIR/venv/bin/python"; fi
    if [ ! -x "$COMFY_PY" ]; then COMFY_PY=python3; fi
    COMFY_ARGS="$COMFY_ARGS $(cfg args)"   # --cpu on a machine without a usable card
    echo "Starting ComfyUI from $COMFY_DIR (its log: comfy.log) ..."
    LOG="$(pwd)/comfy.log"
    # shellcheck disable=SC2086
    (cd "$COMFY_DIR" && nohup "$COMFY_PY" main.py $COMFY_ARGS > "$LOG" 2>&1 &)
    UP=""
    for _ in $(seq 90); do
        sleep 2
        if curl -s -o /dev/null "$COMFY_SERVER/system_stats"; then UP=1; break; fi
    done
    if [ -n "$UP" ]; then echo "ComfyUI is up."; else echo "ComfyUI did not answer after 3 minutes - see comfy.log."; fi
fi

echo "Starting AetherCanvas AI on http://127.0.0.1:7870"
"$PY" app.py
