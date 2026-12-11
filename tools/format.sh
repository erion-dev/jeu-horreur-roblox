#!/usr/bin/env bash
# Formats changed Luau files with StyLua without writing temp files inside the tree:
# `stylua src` creates *.tmp files that can crash a running `rojo serve`.
cd "$(dirname "$0")/.."
for f in $(git ls-files -m -o --exclude-standard src dev/capture dev/tests | grep '\.luau$'); do
  out="$(mktemp)"
  stylua --stdin-filepath "$f" - < "$f" > "$out" && ! cmp -s "$out" "$f" && cat "$out" > "$f"
  rm -f "$out"
done
