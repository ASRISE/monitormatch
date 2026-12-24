#!/bin/bash
# 紹介ページを dist/site にまとめる。ページは site/、絵は docs/images から取る。
# 見るとき: open dist/site/index.html
set -euo pipefail
cd "$(dirname "$0")/.."
out=dist/site
rm -rf "$out"
mkdir -p "$out/images"
cp -R site/. "$out/"
# ページで使っている絵だけを写す。無い絵があれば、ここで止まる。
grep -rhoE 'images/[A-Za-z0-9_-]+\.(png|gif)' site | sort -u | while read -r image; do cp "docs/$image" "$out/$image"; done
echo "$out"
