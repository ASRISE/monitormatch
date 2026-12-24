#!/bin/bash
# 全部の画面の絵を、日本語と英語・明るい見た目と暗い見た目とで書き出す。画面に窓は出ない。
# 使い方: scripts/snapshots.sh [出力先のフォルダ]
set -euo pipefail
cd "$(dirname "$0")/.."
out="${1:-.build/snapshots}"
mkdir -p "$out"
swift build
app="$(swift build --show-bin-path)/MonitorMatch"
export app out
# 1枚ずつ別の実行なので、12ずつ並べて速くする。
"$app" --snapshot list | xargs -P 12 -I{} sh -c \
  '"$app" --snapshot "$1" "$out/$1.png" > /dev/null && "$app" --snapshot "$1" "$out/$1-dark.png" --dark > /dev/null' _ {}
echo "$out"
