#!/bin/sh
# Monitor Match を入れる・新しくする・消す。 / Installs, updates or removes Monitor Match.
#
#   curl -fsSL https://asrise.github.io/monitormatch/install.sh | sh
#   curl -fsSL https://asrise.github.io/monitormatch/install.sh | sh -s -- --uninstall
#
# すること
#   1. GitHub の Releases から、いちばん新しい zip と .sha256 を一時フォルダに落とす
#   2. SHA-256 と中身を確かめる。合わなければ、何も変えずに止まる
#   3. 前の版が動いていれば終了し、入れ替えて開く。途中で失敗したら前の版を戻す
#
# 置く先は /Applications。書けなければ ~/Applications。もう入っていれば、その場所で入れ替える。
# MONITORMATCH_DIR=フォルダ で、置く先を決められる。管理者の権限（sudo）は使わない。
#
# 全体を { } で包んでいるのは、通信が途中で切れたときに、届いた所までで動き出さないようにするため。
{
set -u
unset CDPATH

# scripts/test-install.sh は、ここの値を作り物に差し替えて試す。
name=MonitorMatch
id=jp.asrise.monitormatch
repo=https://github.com/ASRISE/monitormatch
protocol='=https'
system_apps=/Applications
PATH=/usr/bin:/bin:/usr/sbin:/sbin
export PATH

app='' others='' work='' box='' was_running=''

# say <日本語> <英語>
say() { if [ "$lang" = ja ]; then printf '%s\n' "$1"; else printf '%s\n' "$2"; fi; }
stop() { say "$1" "$2" >&2; exit 1; }

# LC_ALL か LC_MESSAGES があればそれに、無ければ Mac の「優先する言語」に合わせる。
pick_language() {
  tongue="${LC_ALL:-${LC_MESSAGES:-}}"
  [ -n "$tongue" ] || tongue="$(defaults read -g AppleLanguages 2> /dev/null | sed -n '2s/^[^A-Za-z]*//p')"
  [ -n "$tongue" ] || tongue="${LANG:-}"
  case "$tongue" in ja*) lang=ja ;; *) lang=en ;; esac
}

check_mac() {
  [ "$(uname -s)" = Darwin ] || stop "Monitor Match は Mac 専用です。" "Monitor Match runs only on a Mac."
  macos="$(sw_vers -productVersion)"
  [ "${macos%%.*}" -ge 13 ] || stop \
    "macOS 13 以上が要ります。この Mac は macOS ${macos} です。" \
    "Monitor Match needs macOS 13 or later. This Mac has macOS ${macos}."
  [ "$(id -u)" -ne 0 ] || stop "sudo を付けずに動かしてください。" "Please run this without sudo."
}

info() { plutil -extract "$2" raw -o - "$1/Contents/Info.plist" 2> /dev/null; }
is_ours() { [ -d "$1" ] && [ "$(info "$1" CFBundleIdentifier)" = "$id" ]; }

# そのアプリの、自分が動かしているプロセスの番号。
pids() {
  ps -xwwo pid=,comm= | while read -r pid path; do
    [ "$path" != "$1/Contents/MacOS/$name" ] || printf '%s\n' "$pid"
  done
}

# もう入っているものを探して app に入れる。いくつもあれば、動いているものを先に選び、残りを others に入れる。
find_app() {
  if [ -n "${MONITORMATCH_DIR:-}" ]; then
    place="$(cd "$MONITORMATCH_DIR" 2> /dev/null && pwd -P)" || return 0
    ! is_ours "$place/$name.app" || app="$place/$name.app"
    return 0
  fi
  all=''
  while IFS= read -r found; do
    # ゴミ箱、ほかのディスク（丸ごとの控えなど）、リポジトリで組み立てたものは数えない。
    case "$found" in */.Trash/* | /Volumes/*) continue ;; esac
    [ ! -e "${found%/*}/../Package.swift" ] || continue
    is_ours "$found" || continue
    found="$(cd "$found" && pwd -P)"
    case "
$all" in *"
$found
"*) continue ;; esac
    all="$all$found
"
    if [ -z "$app" ] || { [ -z "$(pids "$app")" ] && [ -n "$(pids "$found")" ]; }; then app="$found"; fi
  done << LIST
$system_apps/$name.app
$HOME/Applications/$name.app
$(mdfind "kMDItemCFBundleIdentifier == '$id'" 2> /dev/null)
LIST
  others="$(printf '%s' "$all" | while IFS= read -r found; do [ "$found" = "$app" ] || printf '%s\n' "$found"; done)"
}

mention_others() {
  [ -z "$others" ] || say "ほかの場所にもあります。使わないものは消してください：
$others" "There are other copies too. Delete the ones you don't use:
$others"
}

check_writable() {
  { [ -w "$app" ] && [ -w "$app/Contents" ] && [ -w "${app%/*}" ]; } || stop \
    "${app} を書き換えられません。この Mac の管理者のアカウントで、もう一度動かしてください。" \
    "Can't change ${app}. Try again from an administrator account on this Mac."
}

quit_app() {
  running="$(pids "$app")"
  [ -n "$running" ] || return 0
  was_running=yes
  # 番号ごとに分けて渡すので、引用符で囲まない。
  # shellcheck disable=SC2086
  kill -TERM $running 2> /dev/null
  tries=0
  while [ -n "$(pids "$app")" ]; do
    tries=$((tries + 1))
    [ "$tries" -le 50 ] || stop \
      "Monitor Match を終了できませんでした。⌘Q で終了してから、もう一度動かしてください。" \
      "Monitor Match didn't quit. Quit it with ⌘Q and try again."
    sleep 0.2
  done
}

# 終了した直後は開けないことがあるので、少し待って試し直す。
open_app() { open "$app" 2> /dev/null || { sleep 1; open "$app" 2> /dev/null; } || { sleep 2; open "$app" 2> /dev/null; }; }

# どこで止まっても、ここを通る（下の trap から呼ぶ）。
# shellcheck disable=SC2317,SC2329
finish() {
  status=$?
  trap '' HUP INT TERM
  if [ -n "$box" ] && [ -d "$box/old.app" ] && [ ! -e "$app" ]; then
    if mv "$box/old.app" "$app"; then
      say "前の版に戻しました。" "The previous version is back in place." >&2
    else
      say "前の版を戻せませんでした。ここに残しています：${box}/old.app" \
        "Couldn't put the previous version back. It is kept here: ${box}/old.app" >&2
      box=''
    fi
  fi
  [ -z "$box" ] || rm -rf "$box"
  [ -z "$work" ] || rm -rf "$work"
  if [ "$status" -ne 0 ] && [ -n "$was_running" ] && [ -d "$app" ]; then open_app; fi
  exit "$status"
}

get() {
  curl -fsSL --proto "$protocol" --proto-redir "$protocol" --connect-timeout 20 --speed-limit 1 --speed-time 30 "$@"
}

# いちばん新しい版を work に落とし、確かめて開く。
download() {
  offline_ja="落とせませんでした。通信を確かめて、もう一度動かしてください。何も変えていません。"
  offline_en="Couldn't download Monitor Match. Check your connection and try again. Nothing was changed."
  work="$(mktemp -d)" || exit 1
  latest="$(get -I -o /dev/null -w '%{url_effective}' "$repo/releases/latest")" || stop "$offline_ja" "$offline_en"
  version="${latest##*/v}"
  case "$version" in '' | *[!0-9.]*)
    stop "いちばん新しい版が分かりませんでした。何も変えていません。" "Couldn't tell which version is the latest. Nothing was changed." ;;
  esac
  zip="$name-$version.zip"
  { get -o "$work/$zip" "$repo/releases/download/v$version/$zip" &&
    get -o "$work/$zip.sha256" "$repo/releases/download/v$version/$zip.sha256"; } || stop "$offline_ja" "$offline_en"

  expected="$(cut -c1-64 "$work/$zip.sha256")"
  actual="$(shasum -a 256 "$work/$zip" | cut -c1-64)"
  { [ "${#expected}" -eq 64 ] && [ "$expected" = "$actual" ]; } || stop \
    "落とした zip の SHA-256 が合いません。何も変えていません。" "The SHA-256 of the download doesn't match. Nothing was changed."

  new="$work/new/$name.app"
  { ditto -x -k "$work/$zip" "$work/new" && is_ours "$new" && [ "$(info "$new" CFBundleShortVersionString)" = "$version" ] &&
    codesign --verify --deep --strict "$new"; } 2> /dev/null || stop \
    "落としたアプリの中身を確かめられませんでした。何も変えていません。" "The downloaded app didn't pass its checks. Nothing was changed."
}

# 新しく入れるときの置き先を app に入れる。
choose_place() {
  if [ -n "${MONITORMATCH_DIR:-}" ]; then place="$MONITORMATCH_DIR"
  elif [ -w "$system_apps" ]; then place="$system_apps"
  else place="$HOME/Applications"
  fi
  { mkdir -p "$place" 2> /dev/null && [ -w "$place" ] && place="$(cd "$place" && pwd -P)"; } || stop \
    "${place} に書き込めません。何も変えていません。" "Can't write to ${place}. Nothing was changed."
  app="$place/$name.app"
  if [ -e "$app" ] || [ -L "$app" ]; then
    other="$app"
    app=''
    stop "${other} に別のものがあります。何も変えていません。" "Something else is already at ${other}. Nothing was changed."
  fi
}

install_app() {
  find_app
  [ -z "$app" ] || check_writable
  download
  [ -n "$app" ] || choose_place

  # 同じフォルダの中に置いてから名前を変える。入れ替わりが一瞬で済み、書きかけのアプリが残らない。
  failed_ja="${app} に入れられませんでした。"
  failed_en="Couldn't install to ${app}."
  { box="$(mktemp -d "${app%/*}/.monitormatch.XXXXXX")" && ditto "$new" "$box/new.app"; } || stop "$failed_ja" "$failed_en"
  quit_app
  [ ! -e "$app" ] || mv "$app" "$box/old.app" || stop "$failed_ja" "$failed_en"
  mv "$box/new.app" "$app" || stop "$failed_ja" "$failed_en"

  if open_app; then
    say "Monitor Match ${version} を ${app} に入れて、開きました。" "Installed Monitor Match ${version} at ${app} and opened it."
  else
    say "Monitor Match ${version} を ${app} に入れました。Finder から開いてください。" \
      "Installed Monitor Match ${version} at ${app}. Open it from Finder."
  fi
  # curl で落としたものには、ふつうこの印は付かない。付くと、最初の1回は macOS が止める。
  if xattr -p com.apple.quarantine "$app" > /dev/null 2>&1; then
    say "警告が出て止まったら、「システム設定」の「プライバシーとセキュリティ」で「このまま開く」を押してください。" \
      "If macOS stops it with a warning, click Open Anyway in System Settings > Privacy & Security."
  fi
  mention_others
}

uninstall_app() {
  find_app
  if [ -z "$app" ]; then
    say "Monitor Match は見つかりませんでした。" "Monitor Match wasn't found."
    return
  fi
  check_writable
  quit_app
  was_running=''
  rm -rf "$app" || stop "${app} を消しきれませんでした。" "Couldn't delete all of ${app}."
  say "${app} を消しました。設定は残しています。設定も消すとき：defaults delete ${id}" \
    "Deleted ${app}. Its settings are still here. To delete them too: defaults delete ${id}"
  mention_others
}

pick_language
case "${1:-}" in
  '' | --uninstall) ;;
  *) say "使えるのは --uninstall だけです。" "The only option is --uninstall." >&2; exit 2 ;;
esac
check_mac
trap finish EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
if [ -z "${1:-}" ]; then install_app; else uninstall_app; fi
exit
}
