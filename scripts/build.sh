#!/bin/bash
# dist/MonitorMatch.app を作る。Xcode は要らない（Command Line Tools だけでよい）。
# Apple シリコンと Intel の両方で動く形にする。
# 版の番号は VERSION から入れる。
# 配る人の証明書で署名するときは、SIGN_IDENTITY に証明書の名前を入れて動かす（docs/maintaining.md）。
#   --record  試す版。補正の前後の動きを ~/Library/Logs/MonitorMatch/ に残す。配る版では付けない。
set -euo pipefail
cd "$(dirname "$0")/.."

record=false
for arg in "$@"; do
  case "$arg" in
    --record) record=true ;;
    *) echo "使い方: $0 [--record]" >&2; exit 2 ;;
  esac
done

args=(-c release --product MonitorMatch --arch arm64 --arch x86_64)
swift build "${args[@]}"
bin="$(swift build "${args[@]}" --show-bin-path)/MonitorMatch"

app="dist/MonitorMatch.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin" "$app/Contents/MacOS/MonitorMatch"
# 調べるための情報を消す。組み立てた人の Mac の中の場所（ホームの名前など）が入っているため。
strip -S -x "$app/Contents/MacOS/MonitorMatch" 2> /dev/null
cp Resources/Info.plist "$app/Contents/Info.plist"
cp Resources/AppIcon.icns "$app/Contents/Resources/"
cp -R Resources/ja.lproj Resources/en.lproj "$app/Contents/Resources/"
version="$(cat VERSION)"
plutil -insert CFBundleShortVersionString -string "$version" "$app/Contents/Info.plist"
plutil -insert CFBundleVersion -string "$version" "$app/Contents/Info.plist"
if $record; then
  plutil -insert MonitorMatchRecordsCrossings -bool true "$app/Contents/Info.plist"
fi
plutil -lint -s "$app/Contents/Info.plist"

if [ -n "${SIGN_IDENTITY:-}" ]; then
  # 公証を受けられる形の署名。
  codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$app"
else
  # 証明書を使わない署名だけを付ける。ほかの Mac で最初に開くときは、「このまま開く」が要る。
  codesign --force --sign - "$app"
fi
codesign --verify --strict "$app"

for arch in arm64 x86_64; do
  lipo "$app/Contents/MacOS/MonitorMatch" -verify_arch "$arch"
done
if $record; then echo "${app}（記録つきの試す版。配らない）"; else echo "$app"; fi
