#!/bin/sh
# Rendered themes must match the palette, and templates must not hard-code colors.
# Run: sh tests/themes/test_render.sh
set -eu
cd "$(dirname "$0")/../.."
python3 themes/render.py --check
