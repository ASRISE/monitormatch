# 手入れする人向けの手順

## 新しい版を出す

1. `VERSION` の番号を直し、`docs/release-notes/v（番号）.md` に説明を日本語と英語で書いて、main に入れます。
2. 手元で確かめるときは `./scripts/release.sh` を動かします。`dist/` に zip と SHA-256 ができます。
3. `v` と番号のタグ（例：`v0.1.0`）を送ります。GitHub Actions が同じ手順で zip を作り、Releases に下書きで置きます。
4. 下書きの zip を落として開けることを確かめてから、「Publish release」を押します。

`main` に送ったときと Pull Request のたびに、GitHub Actions の「check」がテストと組み立てを行います。紹介ページは、`site/` か `docs/images/` を直して main に入れると、「pages」が出し直します。

## 1行で入れるコマンド

紹介ページの `install.sh`（元は `site/install.sh`）は、いちばん新しい Release を自分で探します。版を上げるときに直す所はありません。下書きと「Pre-release」は選ばれません。

zip と `.sha256` の名前、アプリの識別子を変えると、入れられなくなります。変えるときは `install.sh` も一緒に直し、`./scripts/test-install.sh` で確かめてください。

Homebrew の cask は、公証を受けるまで置きません。Homebrew 7.0 で試したところ、cask で入れたものにはブラウザーと同じ印が付き、「このまま開く」が要りました。証明書の無い署名は版ごとに別のものとして扱われるので、更新のたびに同じ操作をやり直すことになります。

## 公証を足す

いまは公証を受けていないので、使う人は最初の1回だけ「このまま開く」を押す必要があります。Apple Developer Program（有料）に入ると無くせます。

1. 「Developer ID Application」の証明書を作り、キーチェーンに入れます。
2. `xcrun notarytool store-credentials <付ける名前>` で鍵をしまいます。
3. `SIGN_IDENTITY` に証明書の名前、`NOTARY_PROFILE` に2で付けた名前を入れて `./scripts/release.sh` を動かします。
4. GitHub Actions でも行うときは、証明書と鍵をリポジトリの Secrets に入れ、`release.yml` の印の所でキーチェーンにしまう手順を足します。
5. README と `site/`、`site/install.sh` から「このまま開く」の説明を消します。Homebrew の cask も置けるようになります。

この手順は、証明書が無いのでまだ試していません。

## 絵を書き出し直す

README と紹介ページの絵は、`./scripts/docs-images.sh` で全部書き出し直せます。実際の画面は撮りません。
