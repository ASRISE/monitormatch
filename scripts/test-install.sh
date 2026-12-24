#!/bin/bash
# 紹介ページで配る install.sh を試す。使い方: scripts/test-install.sh [sh か dash]
# 本物の Monitor Match・/Applications・~/Applications・GitHub には触らない。名前と識別子を変えた作り物のアプリを
# 一時フォルダと手元のサーバーに置き、install.sh の写しの値をそれに差し替えて動かす。最後に全部消す。
# 作り物のアプリは本当に開いて終了する（窓も Dock のアイコンも出ない）。
# shellcheck disable=SC2016,SC2088 # 作り物の命令の中身と、題の「~」は、そのままの字で渡す。
set -euo pipefail
cd "$(dirname "$0")/.."
shell="${1:-sh}"
name=InstallTrial id=jp.asrise.installtrial

root="$(cd "$(mktemp -d)" && pwd -P)"
server=''
cleanup() {
  pkill -KILL -f "^$root/.*/$name\$" || true
  [ -z "$server" ] || kill "$server" 2> /dev/null || true
  chmod -R u+w "$root"
  rm -rf "$root"
  # 開いたアプリの場所を macOS が覚えているので、それも消す。
  local place
  for place in apps home/Applications other "other/道具 箱"; do
    /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister \
      -u "$root/$place/$name.app" > /dev/null 2>&1 || true
  done
}
trap cleanup EXIT

# 作り物のアプリと、それを配るサーバー ----------------------------------------
mkdir -p "$root"/{web,bin,home,apps,log}
cat > "$root/main.swift" << 'END'
import AppKit
let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
// 隣に stubborn というファイルがあれば、終了の合図を聞かない。
if access(Bundle.main.bundlePath + "/../stubborn", F_OK) == 0 { signal(SIGTERM, SIG_IGN) }
app.run()
END
swiftc -O "$root/main.swift" -o "$root/$name"

# pack <版> <Info.plist に書く版> [識別子]
pack() {
  local app="$root/pack/$name.app"
  rm -rf "$root/pack"
  mkdir -p "$app/Contents/MacOS" "$root/web/v$1"
  cp "$root/$name" "$app/Contents/MacOS/"
  plutil -create xml1 "$app/Contents/Info.plist"
  local pair
  for pair in "CFBundleIdentifier=${3:-$id}" "CFBundleExecutable=$name" "CFBundleName=$name" CFBundlePackageType=APPL "CFBundleShortVersionString=$2"; do
    plutil -insert "${pair%%=*}" -string "${pair#*=}" "$app/Contents/Info.plist"
  done
  plutil -insert LSUIElement -bool true "$app/Contents/Info.plist"
  codesign --force --sign - "$app" 2> /dev/null
  ditto -c -k --keepParent "$app" "$root/web/v$1/$name-$1.zip"
  (cd "$root/web/v$1" && shasum -a 256 "$name-$1.zip" > "$name-$1.zip.sha256")
}
pack 1.0.0 1.0.0
pack 1.1.0 1.1.0
pack 1.2.0 1.2.0 && echo "$(printf '0%.0s' {1..64})  $name-1.2.0.zip" > "$root/web/v1.2.0/$name-1.2.0.zip.sha256" # ハッシュ違い
pack 1.3.0 1.3.0                                         # サーバーが途中で切る
pack 1.4.0 1.4.0 && rm "$root/web/v1.4.0/"*.sha256       # .sha256 が無い
pack 1.5.0 1.5.0 jp.asrise.installtrial.other            # 中身が別のアプリ
pack 1.6.0 9.9.9                                         # 中身の版が違う

cat > "$root/server.py" << 'END'
import http.server, os, sys
root = sys.argv[1]
class Handler(http.server.BaseHTTPRequestHandler):
    def do_HEAD(self): self.reply(False)
    def do_GET(self): self.reply(True)
    def reply(self, body):
        if self.path == "/releases/latest":
            self.send_response(302)
            self.send_header("Location", "/releases/tag/v" + open(root + "/latest").read().strip())
            self.end_headers()
            return
        data = b"page"
        if self.path.startswith("/releases/download/"):
            path = root + "/web/" + self.path[len("/releases/download/"):]
            if not os.path.isfile(path):
                self.send_error(404)
                return
            data = open(path, "rb").read()
        self.send_response(200)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        if body: self.wfile.write(data[:len(data) // 2] if self.path.endswith("-1.3.0.zip") else data)
    def log_message(self, *args): pass
server = http.server.HTTPServer(("127.0.0.1", 0), Handler)
with open(root + "/port.new", "w") as f: f.write(str(server.server_port))
os.rename(root + "/port.new", root + "/port")
server.serve_forever()
END
python3 -I "$root/server.py" "$root" &
server=$!
disown
for _ in {1..100}; do [ ! -e "$root/port" ] || break; sleep 0.1; done
port="$(cat "$root/port")"

# install.sh の写し。1つでも差し替わっていなければ、動かさずに止まる。
sed -e "s|^name=MonitorMatch\$|name=$name|" -e "s|^id=jp.asrise.monitormatch\$|id=$id|" \
  -e "s|^repo=https://github.com/ASRISE/monitormatch\$|repo=http://127.0.0.1:$port|" -e "s|^protocol='=https'\$|protocol='=http'|" \
  -e "s|^system_apps=/Applications\$|system_apps=$root/apps|" -e "s|^PATH=/usr/bin:|PATH=$root/bin:/usr/bin:|" \
  site/install.sh > "$root/install.sh"
for line in "name=$name" "id=$id" "repo=http://127.0.0.1:$port" "protocol='=http'" "system_apps=$root/apps" "PATH=$root/bin:/usr/bin:/bin:/usr/sbin:/sbin"; do
  grep -qxF "$line" "$root/install.sh" || { echo "install.sh の値を差し替えられませんでした: $line" >&2; exit 1; }
done

# 道具 ------------------------------------------------------------------------
# stub <命令> <中身>  install.sh から見える命令を、作り物に替える。
stub() { printf '#!/bin/bash\n%s\n' "$2" > "$root/bin/$1"; chmod +x "$root/bin/$1"; }

# begin <題>  何も入っていない所から始める。
begin() {
  title="$1"
  pkill -f "^$root/.*/$name\$" || true
  chmod -R u+w "$root"/{apps,home}
  rm -rf "${root:?}"/{apps,home,bin,tmp,other}
  mkdir -p "$root"/{apps,home,bin,tmp}
  stub mdfind ''
  echo 1.0.0 > "$root/latest"
}
# run [引数…]  紹介ページの命令と同じく、標準入力から渡す。出た文は $out、終わりの値は $status。
run() {
  status=0
  out="$(env -i HOME="$root/home" TMPDIR="$root/tmp" LC_ALL="${lang:-ja_JP.UTF-8}" ${dir:+MONITORMATCH_DIR="$dir"} "$shell" -s -- "$@" < "$root/install.sh" 2>&1)" || status=$?
}
fail() { printf '失敗：%s（%s）\n終わりの値 %s\n%s\n' "$title" "$1" "$status" "$out" >&2; exit 1; }
ends() { [ "$status" -eq "$1" ] || fail "終わりの値が $1 でない"; }
says() { [[ "$out" == *"$1"* ]] || fail "「$1」と出ない"; }
version() { plutil -extract CFBundleShortVersionString raw "$1/$name.app/Contents/Info.plist" 2> /dev/null || echo none; }
has() { [ "$(version "$1")" = "$2" ] || fail "$1 の版が $2 でない"; }
pid() { pgrep -f "^$1/$name.app/Contents/MacOS/$name\$" || true; }
runs() { for _ in {1..50}; do [ -z "$(pid "$1")" ] || return 0; sleep 0.1; done; fail "$1 のアプリが動いていない"; }
rests() { [ -z "$(pid "$1")" ] || fail "$1 のアプリが動いている"; }
# 書きかけのもの・一時フォルダ・前の版が、どこにも残っていないか。
tidy() {
  local left
  left="$(ls -A "$root/tmp"; find "$root/apps" "$root/home" "$root/other" -name '.monitormatch*' 2> /dev/null || true)"
  [ -z "$left" ] || fail "残り物がある: $left"
}
passed() { tidy; echo "合格：$title"; }

# 入れる・新しくする ----------------------------------------------------------
begin "初めて入れる"
run; ends 0; has "$root/apps" 1.0.0; runs "$root/apps"
says "Monitor Match 1.0.0 を $root/apps/$name.app に入れて、開きました。"
[ "$(wc -l <<< "$out")" -eq 1 ] || fail "1行でない"
! xattr -lr "$root/apps/$name.app" | grep -q com.apple.quarantine || fail "ブラウザーで落としたときの印が付いた"
passed

begin "動いているものを新しくする"
run; runs "$root/apps"; before="$(pid "$root/apps")"
echo 1.1.0 > "$root/latest"
run; ends 0; has "$root/apps" 1.1.0; runs "$root/apps"
[ "$(pid "$root/apps")" != "$before" ] || fail "開き直していない"
passed

begin "英語で出す"
lang=en_US.UTF-8 run; ends 0; says "Installed Monitor Match 1.0.0 at $root/apps/$name.app and opened it."
passed

begin "言語の指定が無ければ、Mac の優先する言語に合わせる"
stub defaults 'printf "(\n    \"ja-JP\",\n    \"en-JP\"\n)\n"'
status=0; out="$(env -i HOME="$root/home" LANG=en_US.UTF-8 "$shell" -s -- --uninstall < "$root/install.sh" 2>&1)" || status=$?
ends 0; says "見つかりませんでした"
stub defaults 'printf "(\n    \"en-JP\",\n    \"ja-JP\"\n)\n"'
out="$(env -i HOME="$root/home" LANG=ja_JP.UTF-8 "$shell" -s -- --uninstall < "$root/install.sh" 2>&1)" || status=$?
ends 0; says "wasn't found"
passed

begin "/Applications に書けなければ ~/Applications"
chmod 555 "$root/apps"
run; ends 0; has "$root/home/Applications" 1.0.0; has "$root/apps" none
passed

begin "~/Applications にあれば、そこを新しくする"
mkdir "$root/home/Applications"
dir="$root/home/Applications" run
echo 1.1.0 > "$root/latest"
run; ends 0; has "$root/home/Applications" 1.1.0; has "$root/apps" none
passed

begin "ほかのフォルダにあれば、そこを新しくする"
dir="$root/other/道具 箱" run; ends 0; has "$root/other/道具 箱" 1.0.0
stub mdfind "echo '$root/other/道具 箱/$name.app'"
echo 1.1.0 > "$root/latest"
run; ends 0; has "$root/other/道具 箱" 1.1.0; has "$root/apps" none
passed

begin "ゴミ箱のものと、組み立てたものは数えない"
mkdir -p "$root/home/.Trash" "$root/other/repo/dist"
touch "$root/other/repo/Package.swift"
cp -R "$root/pack/$name.app" "$root/home/.Trash/"
plutil -replace CFBundleIdentifier -string "$id" "$root/home/.Trash/$name.app/Contents/Info.plist"
cp -R "$root/home/.Trash/$name.app" "$root/other/repo/dist/"
stub mdfind "echo '$root/home/.Trash/$name.app'; echo '$root/other/repo/dist/$name.app'"
run; ends 0; has "$root/apps" 1.0.0; has "$root/home/.Trash" 9.9.9; has "$root/other/repo/dist" 9.9.9
passed

begin "2か所にあれば、動いている方を新しくして、もう1つを知らせる"
run
dir="$root/home/Applications" run
pkill -f "^$root/apps/" || true
runs "$root/home/Applications"
echo 1.1.0 > "$root/latest"
run; ends 0; has "$root/home/Applications" 1.1.0; has "$root/apps" 1.0.0; says "ほかの場所にもあります"; says "$root/apps/$name.app"
passed

# 途中で止まる ----------------------------------------------------------------
for bad in "1.2.0:SHA-256 が合いません" "1.3.0:落とせませんでした" "1.4.0:落とせませんでした" "1.5.0:中身を確かめられません" "1.6.0:中身を確かめられません" "x:版が分かりません"; do
  begin "${bad#*:}（${bad%%:*}）"
  echo "${bad%%:*}" > "$root/latest"
  run; ends 1; says "${bad#*:}"; [ -z "$(ls -A "$root/apps")$(ls -A "$root/home")" ] || fail "何か置いた"
  echo 1.0.0 > "$root/latest"
  run; ends 0; runs "$root/apps"; before="$(pid "$root/apps")"
  echo "${bad%%:*}" > "$root/latest"
  run; ends 1; says "何も変えていません"; has "$root/apps" 1.0.0
  [ "$(pid "$root/apps")" = "$before" ] || fail "動いていたアプリを止めた"
  passed
done

begin "つながらない"
stub curl 'exec /usr/bin/curl --proxy http://127.0.0.1:1 "$@"'
run; ends 1; says "落とせませんでした"; has "$root/apps" none
passed

begin "決めた置き先に書けない"
mkdir "$root/other"; chmod 555 "$root/other"
dir="$root/other/a" run; ends 1; says "書き込めません"; has "$root/apps" none
chmod 755 "$root/other"
passed

begin "入っているものを書き換えられなければ、2つに増やさずに止まる"
run; echo 1.1.0 > "$root/latest"; chmod 555 "$root/apps"
run; ends 1; says "書き換えられません"; has "$root/apps" 1.0.0; has "$root/home/Applications" none
passed

begin "置き先に別のアプリがある"
mkdir -p "$root/apps/$name.app"
run; ends 1; says "別のものがあります"; [ -z "$(ls -A "$root/apps/$name.app")" ] || fail "書き換えた"
passed

begin "入れ替えの途中で失敗したら、前の版を戻して開き直す"
run; runs "$root/apps"; echo 1.1.0 > "$root/latest"
stub mv 'case "$1" in */new.app) exit 1 ;; esac; exec /bin/mv "$@"'
run; ends 1; says "入れられませんでした"; says "前の版に戻しました"; has "$root/apps" 1.0.0; runs "$root/apps"
passed

begin "入れ替えの途中で中断されたら、前の版を戻す"
run; echo 1.1.0 > "$root/latest"
stub mv 'case "$1" in */new.app) kill -INT $PPID; sleep 0.5; exit 1 ;; esac; exec /bin/mv "$@"'
run; [ "$status" -ne 0 ] || fail "成功で終わった"; says "前の版に戻しました"; has "$root/apps" 1.0.0
passed

begin "終了しなければ、入れ替えない"
touch "$root/apps/stubborn"
run; runs "$root/apps"; sleep 1; before="$(pid "$root/apps")"; echo 1.1.0 > "$root/latest"
run; ends 1; says "終了できませんでした"; has "$root/apps" 1.0.0
[ "$(pid "$root/apps")" = "$before" ] || fail "動いていたアプリが変わった"
kill -KILL "$before"
passed

begin "印が付いていたら、開き方を知らせる"
stub open 'exit 0'
stub ditto '/usr/bin/ditto "$@" && case "$1" in -x) ;; *) /usr/bin/xattr -w com.apple.quarantine "0081;0;test;" "${@: -1}" ;; esac'
run; ends 0; says "このまま開く"
passed

begin "Mac でない・古い macOS・sudo・知らない引数"
stub uname 'echo Linux'; run; ends 1; says "Mac 専用"; rm "$root/bin/uname"
stub sw_vers 'echo 12.7.6'; run; ends 1; says "macOS 13 以上"; rm "$root/bin/sw_vers"
stub id 'echo 0'; run; ends 1; says "sudo を付けずに"; rm "$root/bin/id"
run --help; ends 2; says "--uninstall だけ"; has "$root/apps" none
passed

begin "途中で切れた install.sh は、何もしない"
size="$(wc -c < "$root/install.sh")"
for ((cut = size - 2; cut > 0; cut -= cut > size - 60 ? 1 : 397)); do
  status=0
  out="$(head -c "$cut" "$root/install.sh" | env -i HOME="$root/home" TMPDIR="$root/tmp" "$shell" 2>&1)" || status=$?
  [ -z "$(ls -A "$root/apps")$(ls -A "$root/home")" ] || fail "先頭の $cut バイトだけで動いた"
done
passed

# 消す ------------------------------------------------------------------------
begin "動いているものを消す"
run; runs "$root/apps"
run --uninstall; ends 0; has "$root/apps" none; rests "$root/apps"; says "defaults delete $id"
[ -z "$(ls -A "$root/apps")" ] || fail "残っている"
run --uninstall; ends 0; says "見つかりませんでした"
passed

begin "決めた置き先のものだけを消す"
run
dir="$root/other" run
dir="$root/other" run --uninstall; ends 0; has "$root/other" none; has "$root/apps" 1.0.0
passed

echo "全部合格（${shell}）"
