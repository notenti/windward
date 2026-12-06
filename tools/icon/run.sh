#!/bin/bash
# Draw the app icon from Lanikai Beach at noon (see make.py).
set -euo pipefail
cd "$(dirname "$0")/../.."
mkdir -p build/icon
tools/snapshot/run.sh --coast lanikai --seed 3 --hour 12.5 --weather clear --out build/icon/lanikai.png
uv run --with pillow tools/icon/make.py build/icon/lanikai.png "${1:-120}" "${2:-170}" "${3:-200}"
