#!/usr/bin/env bash
# Copy this folder into a repo created from https://github.com/TinyTapeout/ttsky-verilog-template
# Usage: asic/port_to_template.sh <path to the template repo>
set -euo pipefail
SRC="$(cd "$(dirname "$0")" && pwd)"
DST="${1:?usage: port_to_template.sh <template repo>}"
[ -f "$DST/info.yaml" ] && [ -d "$DST/src" ] || { echo "$DST does not look like the Tiny Tapeout template" >&2; exit 1; }

cp "$SRC/info.yaml" "$DST/info.yaml"
cp "$SRC/docs/info.md" "$DST/docs/info.md"
cp "$SRC"/src/*.v "$DST/src/"
cp "$SRC/test/Makefile" "$SRC/test/tb.v" "$SRC/test/test.py" "$DST/test/"
echo "Copied. Review with: git -C $DST status && git -C $DST diff"
echo "src/config.json and .github/ stay as the template ships them."
