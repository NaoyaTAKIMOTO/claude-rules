# 確認ページをスマホで見る仕組み 実装計画

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**目的:** 大目的: Mac の前にいなくてもエージェントの作業を確かめて判断できるようにする / 中目的: 動作確認の材料を iPhone から一か所で見る / 小目的: 各セッションが図解ページを `~/review-pages/` に作り、tailnet の中の URL を渡す

**Goal:** `bin/review-page` でページを作って一覧化し、Range 対応の手元サーバーを `tailscale serve`(8447)で tailnet に見せる。tailscale のある Mac では hook が決まりを渡す。

**Architecture:** Python 標準ライブラリだけの CLI `bin/review-page`(new / publish / prune / serve / setup)。serve は 127.0.0.1 だけで待ち受け、launchd が常駐させ、`tailscale serve --https=8447` が proxy する。決まりは `rules/review-page.md`、`hooks/session_start.py` が渡す。

**Tech Stack:** Python 3(標準ライブラリ)、bash のテスト(既存の test-*.sh と同じ形)、launchd、Tailscale 1.104

**Spec:** `docs/plans/2026-12-04-review-pages-design.md`

## Global Constraints
- tailnet の中だけ。`tailscale funnel` は使わない。手元サーバーは 127.0.0.1 だけで待ち受ける
- 置き場所は `$REVIEW_PAGES_ROOT`(既定 `~/review-pages`)。素材はリポジトリにコミットしない
- 公開ポートは 8447(https)。手元サーバーのポートは 4790(setup の前に空きを確かめる)
- ページは1枚の HTML で完結(CSS 埋め込み、外部の読み込みなし)。スマホ幅・ダークモード対応
- rules/*.md と CLAUDE.md は check.sh の上限(1行190バイト、100行)と必須語を満たす
- テストが通るまでコミットしない。claude-rules は run-tests.sh が通ったら main に直接 push(先に `git pull --rebase`)

## 事前の確認(2026-12-04 済み)
- `tailscale serve --https=8447 <フォルダ>` は失敗する: `Path serving is not supported on macOS due to sandbox restrictions.` → 設計の代わりの形(手元サーバーを proxy)に確定
- Python の `http.server` は Range 要求に応えない(iOS Safari は動画に Range を要る)→ serve は Range を自前で扱う

## Review Focus
1. 日本語のテーマ名: URL はパーセントエンコードして表示し、サーバーはそれを正しく解いて返す(Task 1・2 でテスト)
2. 動画の Range: `bytes=0-99` は 206 と Content-Range、`bytes=100-` は末尾まで、範囲外は 416(Task 2)
3. ルートの外を読まれない: `/../` や `%2e%2e/` を含む要求で root の外のファイルが返らない(Task 2)
4. 同じ分に同じテーマで2回 new しても上書きしない(`-2` を付ける)(Task 1)
5. LAN に漏れない: serve は 127.0.0.1 にだけ bind する(Task 2 で LAN の IP に接続できないことを確かめる)

---

### Task 1: ページの作成と一覧(new / publish / prune)

**Files:**
- Create: `bin/review-page`(実行可能、`#!/usr/bin/env python3`)
- Create: `bin/review-page-template.html`
- Create: `test-review-page.sh`
- Modify: `run-tests.sh`(`test-review-page.sh` を足す)

**Interfaces:**
- Produces:
  - `review-page new <テーマ> [--repo NAME]` → 作ったフォルダの絶対パスを1行で出す。フォルダは `<root>/<repo>/<YYYY-MM-DD-HHMM>-<テーマ>/`、中に `index.html`(テンプレートの `{{TITLE}}` を置換)。repo の既定は `git rev-parse --git-common-dir` の親フォルダ名(worktree でも本体の名前)、git の外なら `misc`。テーマの `/` と空白は `-` に置換。既にあれば `-2`, `-3`…
  - `review-page publish <フォルダ>` → `<root>/index.html` を作り直し(全ページを新しい順、リポジトリ名と `<title>` を表示)、`<base-url>/<repo>/<dir>/` をパーセントエンコードして1行で出す。`<root>/.base-url` がなければ終了コード 2、「先に review-page setup を実行する」を stderr へ
  - `review-page prune --days N [--dry-run]` → フォルダ名の日付が N 日より前のページを消し(dry-run は一覧を出すだけ)、一覧を作り直す
  - テンプレートの枠: 概要 / 図解(インライン SVG)/ スクショ(`<img>`)/ 動画(`<video controls playsinline preload="metadata">`)/ 音声(`<audio controls>`)/ 確かめてほしいこと(チェックリスト)。使わない枠は消す旨のコメント

- [x] **Step 1: 失敗するテストを書く** — `test-review-page.sh`(HOME と REVIEW_PAGES_ROOT を一時フォルダに)
  - n1: `new "計測 の確認" --repo demo` の出力が `$root/demo/` で始まり `-計測-の確認` で終わり、`index.html` に `<title>計測 の確認</title>` がある
  - n2: 同じ引数で2回目は末尾が `-計測-の確認-2`
  - n3: git の worktree の中で `--repo` なしなら、本体のリポジトリ名のフォルダに作る
  - p1: `.base-url` なしの publish は終了コード 2
  - p2: `.base-url` に `https://h.ts.net:8447` を書いた後の publish は `https://h.ts.net:8447/demo/` で始まり `%E8%A8%88` を含む。`$root/index.html` に両方のページのタイトルがあり、新しい方が先
  - r1: 日付を 40 日前にしたフォルダは `prune --days 30` で消え、今日のは残る。`--dry-run` では消えない
- [ ] **Step 2: 実行して失敗を確かめ、出力を下の「進捗」に貼る** — `bash test-review-page.sh` → FAIL(`bin/review-page` がない)
- [ ] **Step 3: `bin/review-page` の new / publish / prune とテンプレートを実装する**
- [ ] **Step 4: `bash run-tests.sh` → すべて PASS**
- [ ] **Step 5: コミット** `feat: review-page の new / publish / prune を追加`

### Task 2: Range 対応の手元サーバー(serve)

**Files:**
- Modify: `bin/review-page`(`serve` を足す)
- Modify: `test-review-page.sh`

**Interfaces:**
- Produces: `review-page serve --port P [--root DIR]` → `127.0.0.1:P` で root を配信する。`SimpleHTTPRequestHandler` を継承し、Range(`bytes=a-b` / `bytes=a-`)に 206、範囲外に 416、常に `Accept-Ranges: bytes`。本体は 64KB ずつ送る(全体を読み込まない)。`.base-url` など `.` で始まるファイルは 404

- [ ] **Step 1: 失敗するテストを書く**(空きポートで serve を裏で起こし、curl で確かめて止める)
  - s1: `/demo/<日本語のフォルダをエンコード>/index.html` が 200
  - s2: 1000 バイトのファイルに `Range: bytes=0-99` → 206、`Content-Range: bytes 0-99/1000`、本体 100 バイト
  - s3: `bytes=900-` → 206、本体 100 バイト。`bytes=5000-` → 416
  - s4: root の外に置いた `secret.txt` が `/../secret.txt` と `/%2e%2e/secret.txt` で返らない。`/.base-url` は 404
  - s5: `lsof -nP -iTCP:<port> -sTCP:LISTEN` の待ち受けが `127.0.0.1` だけ
- [ ] **Step 2: 実行して失敗を確かめ、出力を進捗に貼る**
- [ ] **Step 3: serve を実装する**
- [ ] **Step 4: `bash run-tests.sh` → すべて PASS**
- [ ] **Step 5: コミット** `feat: review-page に Range 対応の serve を追加`

### Task 3: 常駐と公開の設定(setup)

**Files:**
- Modify: `bin/review-page`(`setup` を足す)
- Modify: `test-review-page.sh`

**Interfaces:**
- Consumes: Task 2 の `serve --port --root`
- Produces: `review-page setup [--port 4790] [--https-port 8447]`(何度実行してもよい)
  1. root を作る
  2. `$LAUNCH_AGENTS_DIR`(既定 `~/Library/LaunchAgents`)に `com.naoyatakimoto.review-pages.plist` を書く。ProgramArguments は `[sys.executable, <review-page の絶対パス>, serve, --port, P, --root, <root>]`、RunAtLoad と KeepAlive は true
  3. `launchctl bootout gui/<uid>/com.naoyatakimoto.review-pages`(失敗は無視)→ `launchctl bootstrap gui/<uid> <plist>`
  4. `tailscale serve --bg --https=<https-port> http://127.0.0.1:<port>`
  5. `tailscale status --json` の `Self.DNSName`(末尾の `.` を除く)から `https://<dns>:<https-port>` を `<root>/.base-url` に書き、表示する
  - tailscale がなければ終了コード 2、理由を stderr へ。funnel は呼ばない

- [ ] **Step 1: 失敗するテストを書く**(PATH の先頭に、引数を記録するだけの `launchctl` と `tailscale` の偽物を置く。`tailscale status --json` には `{"Self":{"DNSName":"h.ts.net."}}` を返させる)
  - u1: plist ができ、ProgramArguments に `serve` と `4790` と root がある(`plutil -lint` が通る)
  - u2: 偽の tailscale の記録に `serve --bg --https=8447 http://127.0.0.1:4790` があり、`funnel` はない
  - u3: `.base-url` が `https://h.ts.net:8447`
  - u4: 2回目の実行も終了コード 0 で、plist は1つ
  - u5: PATH に tailscale がなければ終了コード 2
- [ ] **Step 2: 実行して失敗を確かめ、出力を進捗に貼る**
- [ ] **Step 3: setup を実装する**
- [ ] **Step 4: `bash run-tests.sh` → すべて PASS**
- [ ] **Step 5: コミット** `feat: review-page に launchd と tailscale serve の setup を追加`

### Task 4: 決まりと hook と CLAUDE.md

**Files:**
- Create: `rules/review-page.md`
- Modify: `hooks/session_start.py`、`test-hooks.sh`、`check.sh`(必須語)、`run-tests.sh`(`check.sh rules/review-page.md`)、`CLAUDE.md:34`、`README.md`(hooks の表と使い方)

**Interfaces:**
- Consumes: Task 1〜3 の CLI
- Produces: `session_start.py` の `has_review_pages() -> bool`(`~/review-pages/.base-url` があるか。`REVIEW_PAGES_ROOT` があればそちら)。自分のリポジトリで真のときだけ `rules/review-page.md` を渡す
- `rules/review-page.md` の中身(要点): 動作確認を頼むときは `review-page new` → 図解・スクショ・動画・音声を置く → `review-page publish` → 出た URL を返答に書く / 素材はページのフォルダに置き、リポジトリにコミットしない / 公開は tailnet の中だけ、funnel や公開リンクは使わない / 開けないときは `review-page setup` を案内
- check.sh の必須語(review-page.md): `review-page new` `review-page publish` tailnet funnel コミットしない
- CLAUDE.md:34 を「ユーザーに動作確認を頼むときは、確認ページを作って URL を渡す(手順は rules/review-page.md)。作れない環境では、スクショ・動画・音声などをファイルとして直接渡す」に改める(必須語「スクショ」を残す)

- [ ] **Step 1: 失敗するテストを書く** — test-hooks.sh に
  - v1: HOME に `review-pages/.base-url` があり自分のリポジトリなら、出力に `review-page publish` がある
  - v2: 同じ HOME で他人のリポジトリなら、出力に `review-page` がない
  - v3: `.base-url` がなければ、自分のリポジトリでも `review-page` がない
- [ ] **Step 2: 実行して失敗を確かめ、出力を進捗に貼る**(`check.sh rules/review-page.md` の NG も含む)
- [ ] **Step 3: rules・hook・CLAUDE.md・README・check.sh・run-tests.sh を直す**
- [ ] **Step 4: `bash run-tests.sh` → すべて PASS**
- [ ] **Step 5: コミットして push** `feat: 確認ページの決まりを hook で渡す`(`git pull --rebase` の後)

### Task 5: Mac での導入と iPhone での確認

**Files:**
- Modify: `docs/log.md`、`docs/status.html`、この計画の進捗

- [ ] **Step 1:** `lsof -nP -iTCP:4790 -sTCP:LISTEN` が空であることを確かめ、`~/claude-rules/bin/review-page setup` を実行する
- [ ] **Step 2:** `tailscale serve status` に 8447 → `http://127.0.0.1:4790` があり、既存の 8443〜8446 と 8444 が残っていることを確かめる
- [ ] **Step 3:** 試しのページを `review-page new 確認ページの試し --repo claude-rules` で作る。この仕組みの図解(SVG)、スクショ1枚、数秒の動画(`screencapture -v` か ffmpeg)、数秒の音声(`say -o`)を入れて publish する
- [ ] **Step 4:** Mac から `curl -H "Range: bytes=0-99"` で動画が 206 を返すことを確かめる
- [ ] **Step 5:** ユーザーに URL を渡し、iPhone で確かめてもらう: ページが開く / スクショが見える / 動画が途中から再生できる / 音声が鳴る / 一覧から辿れる
- [ ] **Step 6:** `launchctl kickstart -k` でサーバーを再起動しても開けることを確かめる
- [ ] **Step 7:** log.md(path serving が使えなかったこと、Range の判断)と status.html を更新し、コミットして push する

## 進捗
(テストの失敗出力と確認結果をここに貼る)

### Task 1(RED, 2026-12-04)
```
NG(n1): パスが違う: test-review-page.sh: line 21: .../bin/review-page: No such file or directory
NG(n2): 2回目に -2 が付かない: ... No such file or directory
NG(n3): worktree で本体の名前にならない: ... No such file or directory
NG(n4): / が - にならない: ... No such file or directory
NG(p1): .base-url なしで終了コード 2 にならない: 127
NG(p2): URL が違う / NG(p2b): 一覧がない / NG(p2e): 新しい順でない
NG(r1b) NG(r1c) NG(r1d): prune がない
```
- 実装後に p2e だけ NG。テストの誤り(1つ目の名前が2つ目の名前の先頭部分で、find が2つ目の href の中に当たった)。href の `/"` まで含めて探すよう直した。あわせて、分をまたぐと n2 が揺れるので REVIEW_PAGE_NOW で時刻を固定した
- GREEN: run-tests.sh すべて PASS

### Task 2(RED, 2026-12-04)
```
NG(s1): 日本語のパスが 200 にならない
NG(s2): Range に 206 を返さない: 000
NG(s2b) NG(s2c) NG(s2d) NG(s3) NG(s3b) NG(s3c) NG(s3d) NG(s3e): (serve がなく接続できない)
NG(s4b): .base-url が 404 でない
```
- GREEN: test-review-page.sh OK。s5 は bind を 0.0.0.0 に変えると `NG(s5): LAN の IP(10.32.2.54)から読める` になることを確かめた(変更は戻した)

### Task 3(RED, 2026-12-04)
```
FileNotFoundError: ... agents/com.naoyatakimoto.review-pages.plist
NG(u1): plist の中身が違う
NG(u2): 「tailscale serve --bg --https=8447 http://127.0.0.1:4790」がない
NG(u2b): 「launchctl bootstrap gui/」がない
NG(u3): .base-url が違う
NG(u3b): ... invalid choice: 'setup'
NG(u4): 2回目の setup が失敗 / NG(u4b): plist が1つでない
```
- u5 は RED の時点で argparse の終了コード 2 によりたまたま通っていた。実装後は「tailscale が見つからない」で 2 を返す
- GREEN: test-review-page.sh OK

### Task 4(RED, 2026-12-04)
```
NG(v1): 「review-page publish」がない: {"hookSpecificOutput": {"hookEventName": "SessionStart", "additionalContext": "このリポジトリ(own)は共通ルールの対象。統合ブランチは dev"}}
NG: rules/review-page.md がない
```
- GREEN: run-tests.sh すべて PASS(HOOK_PYTHON=/usr/bin/python3 の test-hooks.sh も OK)

### Task 5(導入, 2026-12-04)
- setup 成功。8447 → 127.0.0.1:4790 が加わり、既存の 8443〜8446・8444 は残った。launchd は running(/opt/homebrew/bin/python3)
- tailnet 経由の curl: ページ 200、demo.mp4 に Range で 206、一覧 200、.base-url 404
- 見つけた不具合: .m4a の Content-Type が audio/mp4a-latm(macOS の mimetypes)。テスト s6 を足して RED を確認してから直した
```
NG(s6): v.m4a の Content-Type が audio/mp4 でない: audio/mp4a-latm
```
- launchctl kickstart -k の後も 200、m4a は audio/mp4

### Task 5(iPhone, 2026-12-04)
- ユーザーが iPhone で6項目(ページ・図解・スクショ・動画の途中再生・音声・一覧)をすべて確認できた
