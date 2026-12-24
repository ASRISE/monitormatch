# 参加のしかた

[English](CONTRIBUTING.en.md)

## 不具合を知らせる

[不具合の報告](https://github.com/ASRISE/monitormatch/issues/new?template=bug.yml)から送ってください。画面の台数・並び・解像度・macOS の版が分かると、同じ状態を作って調べられます。

上下の並び、3台以上、Intel の Mac、macOS 13〜26 は、まだ誰も確かめていません。「動いた」という知らせも助かります。

### 動きの記録を取る

カーソルが固まる・震える・ずれるときは、記録つきの版で調べられます。

1. `./scripts/build.sh --record` で組み立て、いつもの Monitor Match を終了してから `open dist/MonitorMatch.app` で開きます。
2. 線を合わせ、おかしな動きが出るまで使います。
3. `dist/MonitorMatch.app/Contents/MacOS/MonitorMatch --log-report` を動かし、出た文を報告に貼ります。

記録は `~/Library/Logs/MonitorMatch/` に残り、どこにも送りません。中身は境目の近くのカーソルの位置と時刻です。終わったら、フォルダごと消してかまいません。

## コードを直す

- macOS 13 以上と Command Line Tools で組み立てられます。命令は [README の「開発」](README.md#開発)にあります。
- 大きな変更は、先に Issue で相談してください。
- 計算は `Sources/MonitorMatchCore` に置き、テストを付けます。`swift test` が通ることを確かめてから送ってください。
- 画面を変えたら `./scripts/snapshots.sh` で絵を書き出し、日本語と英語、明るい見た目と暗い見た目（`-dark`）の両方を見てください。
- 許可を増やす変更、通信をする変更、キー入力を読む変更は受け取りません。
- ほかの製品のコードを写さないでください。送った変更は、このリポジトリと同じ [MIT](LICENSE) で公開されます。

報告もコードも、日本語と英語のどちらでもかまいません。
