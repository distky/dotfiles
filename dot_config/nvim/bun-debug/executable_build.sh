#!/bin/sh
# Rebuild adapter.js from bridge.ts and the debug adapter in Bun's repository
# (MIT licensed). Run it in the dotfiles repo; to update, change COMMIT.
set -eu
COMMIT=9749a871ac9f4fec0bc51eea60116890314e5e37 # bun-v1.5.0

here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

git init -q "$work/bun"
cd "$work/bun"
git remote add origin https://github.com/oven-sh/bun.git
git sparse-checkout set packages/bun-debug-adapter-protocol packages/bun-inspector-protocol
git fetch -q --depth 1 --filter=blob:none origin "$COMMIT"
git checkout -q FETCH_HEAD
(cd packages/bun-debug-adapter-protocol && bun install --frozen-lockfile --ignore-scripts)

cp "$here/bridge.ts" "$work/bridge.ts"
cd "$work"
bun build --target=bun --external ws \
	--banner "// Built by build.sh from bridge.ts and oven-sh/bun@$COMMIT (MIT). Do not edit." \
	--outfile="$here/adapter.js" bridge.ts
