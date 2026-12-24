#!/bin/bash
# 配る zip と、その SHA-256 を dist/ に作る。版の番号は VERSION から読む。公開はしない。
#
# 公証の鍵があるときは、次の2つを入れて動かすと、署名・公証・証明の貼り付けまで行う。
#   SIGN_IDENTITY   証明書の名前（"Developer ID Application: …"）
#   NOTARY_PROFILE  `xcrun notarytool store-credentials` で付けた名前
# 無ければ公証なしで作る。
set -euo pipefail
cd "$(dirname "$0")/.."

version="$(cat VERSION)"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "VERSION が 1.2.3 の形ではありません: $version" >&2; exit 1; }
if [ -n "${NOTARY_PROFILE:-}" ] && [ -z "${SIGN_IDENTITY:-}" ]; then
  echo "公証には SIGN_IDENTITY も要ります" >&2
  exit 1
fi
[ -z "$(git status --porcelain)" ] || echo "注意：コミットしていない変更が入ります" >&2

./scripts/build.sh
app="dist/MonitorMatch.app" zip="MonitorMatch-$version.zip"

# 動きを記録する試す版や、組み立てた人の Mac の中の場所が混ざったものは配らない。
if plutil -extract MonitorMatchRecordsCrossings raw "$app/Contents/Info.plist" > /dev/null 2>&1; then
  echo "記録つきの試す版です。配れません" >&2
  exit 1
fi
if grep -aq "$HOME/" "$app/Contents/MacOS/MonitorMatch"; then
  echo "組み立てた Mac の中の場所（${HOME}）が入っています。配れません" >&2
  exit 1
fi

pack() { rm -f "dist/$zip"; ditto -c -k --keepParent "$app" "dist/$zip"; }
pack
if [ -n "${NOTARY_PROFILE:-}" ]; then
  xcrun notarytool submit "dist/$zip" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$app"
  pack
fi

(cd dist && shasum -a 256 "$zip" > "$zip.sha256" && shasum -a 256 -c "$zip.sha256")
echo "dist/$zip"
