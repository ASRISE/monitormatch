#!/bin/bash
# README と紹介ページに載せる絵を、docs/images に全部書き出し直す。画面に窓は出ない。
# アプリの見た目を変えたら、これを動かしてコミットするだけでよい。
set -euo pipefail
cd "$(dirname "$0")/.."

# 載せる画面。名前は `--snapshot list` で出るもの。変えたら README と site/ の絵の名前も変える。
screens=(line-near done-near window arrange-insert window-partly)

swift build
app="$(swift build --show-bin-path)/MonitorMatch"
for s in "${screens[@]}"; do "$app" --snapshot "$s" "docs/images/$s.png"; done
"$app" --trace docs/images/crossing.gif > /dev/null
"$app" --trace docs/images/trace.png > /dev/null
echo docs/images
