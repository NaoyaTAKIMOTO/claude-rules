# claude-rules

Claude Code の共通作業ルール(`CLAUDE.md`)の正本です。クラウドとローカル(Mac)の両方が、このリポジトリの main から取り込みます。

## Mac での設定

1. 導入スクリプトを実行します。何度実行しても大丈夫です。既存の `~/.claude/CLAUDE.md` の内容は残り、末尾に取り込み行 `@~/claude-rules/CLAUDE.md` が1行だけ足されます。あわせて `~/.claude/settings.json` に、claude-rules の hook(下の「hooks」)が1つずつ登録されます。既存の設定と hook は残ります。

   ```bash
   git clone https://github.com/NaoyaTAKIMOTO/claude-rules.git ~/claude-rules
   ```

   ```bash
   bash ~/claude-rules/install.sh
   ```

2. セッション開始のたびに最新版を取り込む `update.sh` も、導入スクリプトが SessionStart の hook に登録します(すでにあれば足しません)。手で足す必要はありません。

   `update.sh` は、更新のたびに hook の登録も確かめます(足りなければ足す)。導入済みの Mac で install.sh を実行し直さなくても、hook は次のセッションから入ります。直した内容は、次のセッションから効きます。`update.sh` は更新に失敗したときだけ、そのことを Claude に知らせます(Claude からあなたに伝わります)。`~/claude-rules` で直したまま commit と push をしないでいると、更新が失敗することがあります。

## hooks

本文に書かなくても済むルールは、hook が場面に応じて Claude に渡すか、操作を止めます。文面は `rules/` にあります。hook は自分のリポジトリ(origin の所有者が NaoyaTAKIMOTO か、リモートがないもの。`upstream` があればフォークとみなして対象外)でだけ働きます。

モデル見直し・引き継ぎ・命名の通知は `CLAUDE_RULES_SESSION_HINTS=1`、確認ページの手順の自動挿入は `CLAUDE_RULES_REVIEW_PAGE=1` を環境変数に設定した場合だけ有効です。どちらも既定では無効です。

| hook | 働き |
|---|---|
| `hooks/pretool_bash.py`(PreToolUse・Bash) | `rules/guards.md` の操作(force push、main・dev への直接コミット、PR を通さない main・dev への push と削除、`--merge` 以外の PR マージ、動画・音声のコミット、`docs/goals.md` の枝を指さない新しい計画書、書式を満たさない `docs/goals.md`、計画書がまだないリポジトリで goals.md より先に入る最初の計画書、着手の条件(`rules/start.md`)がそろわないままの3つ目からのコードのコミット、理由を残さない条件の書き換え、結果のない feat のマージ、`spike/` の PR)を止め、該当する行を理由として示す。既存の計画書が枝を指していないときと、計画書がすでにあって goals.md のないリポジトリに計画書を足すとき、着手の条件が足りない2つ目までのコードのコミットは、止めずに知らせる |
| `hooks/session_start.py`(SessionStart) | 対象のリポジトリかどうかと統合ブランチ(dev / develop)を伝える。mq がある Mac では `rules/heavy-jobs.md` を、`review-page setup` 済みの Mac の自分のリポジトリでは `rules/review-page.md` を渡す。`docs/goals.md` があれば、最終更新から 14 日を超えた難所を示す。結果が「測定待ち」のまま日付を過ぎた feat も示す |
| `hooks/prompt_submit.py`(UserPromptSubmit) | 指示文が `[定期実行]` で始まるときだけ `rules/scheduled.md` を渡す |
| `hooks/context_watch.py`(PostToolUse) | コンテキストの使用量が 80% を超えたら、`rules/handoff.md` と引き継ぎ資料の置き場所を1セッションに1回渡す。圧縮から戻ったときは SessionStart が渡し直す。サブエージェントでは動かない。すべてのリポジトリで働く(置き場所は、自分のリポジトリなら `docs/handoff/`、それ以外は `~/.claude/handoffs/`)。`orca agent launch` / `orca worktree create --agent` を実行した直後には、名前の決まり `rules/session-name.md` を毎回渡す(目的を分けたときは 80% の合図が来ないため)。`rules/reviewed-models.md` にないモデルを使っていたら、ルールの見直しを提案するよう1日1回まで知らせ、日付を `~/.claude/claude-rules-models.jsonl` に残す(Haiku・サブエージェント・定期実行は対象外) |

hook の中で例外が起きたときは、何もせずに通します(作業を止めない側に倒す)。

着手の条件で止めた・知らせた記録は `~/.claude/claude-rules-gate.jsonl` に残ります(日時・種類・理由の印・リポジトリ名・ブランチ名だけ)。誤って止めた回数を数えるためのものです。`hooks/start.py` の `SINCE` より前に始めた feat は、止めずに知らせるだけです。

使用量は、hook の入力にないので、transcript の末尾にある直近の応答の usage(`input + cache_read + cache_creation`)から推定します。割合の分母(窓)は、環境変数 `CLAUDE_CODE_AUTO_COMPACT_WINDOW` → settings の `modelSettings.<モデル>.autoCompactWindow` → `autoCompactWindow` → 20 万の順に決めます。Claude Code の自動圧縮と揃えるため、`register.py` は settings.json に `autoCompactWindow: 400000` を足します(すでに値があれば変えません)。

## 確認ページ(iPhone から見る)

動作確認の説明・スクショ・動画・音声を1枚の HTML にまとめ、Tailscale の tailnet の中だけで iPhone から見られるようにします。`bin/review-page` が作成・一覧・配信を受け持ちます。

1. Mac で一度だけ `~/claude-rules/bin/review-page setup` を実行します。launchd が `127.0.0.1:4790` で配信を常駐させ、`tailscale serve` が `https://<Mac の名前>.<tailnet>.ts.net:8447/` から中継します(tailnet の外には出しません)
2. セッションは `review-page new "<テーマ>"` → 素材を置く → `review-page publish <フォルダ>` の順で作り、出た URL を返答に書きます
3. ページの「確かめてほしいこと」は回答欄になっていて、iPhone から項目ごとに OK / NG / わからない とメモを送れます。質問に合わせて、選択肢の差し替え(`data-choices`)・複数選択(`data-multi`)・記述だけ(`data-type="text"`)にもできます。回答はページのフォルダの `answers.json` に保存され、セッションは `review-page wait <フォルダ>` をバックグラウンドで待って受け取ります(`review-page answers <フォルダ>` で読み直せます)
4. ページは `~/review-pages/<リポジトリ>/<日時-テーマ>/` に置かれ、一番上の URL が新しい順の一覧です。古いものは `review-page prune --days 30` で消せます

macOS のアプリ版の Tailscale はフォルダを直接配信できない(sandbox の制限)ため、手元のサーバーを中継する形にしています。iPhone の Safari が動画に Range 要求を使うので、サーバーは Range に応えます。書き込みは各ページの回答口(`POST /<リポジトリ>/<ページ>/answers`)だけで、Host と Origin が tailnet のこの Mac(か 127.0.0.1)であること、JSON で 64KB 以下であることを確かめます。

## クラウドでの設定

クラウド環境のセットアップスクリプトに、`setup-cloud.sh` の内容をそのまま貼ります。新しいセッションを始めるたびに、main の `CLAUDE.md` の後ろに `rules/guards.md` と `rules/scheduled.md` を付け足したものが、`~/.claude/CLAUDE.md` に書き出されます。あわせて `~/claude-rules` に複製を作り、hook を `~/.claude/settings.json` に登録します。クラウドは手元の settings.json を読まないと公式に書かれていて、セットアップスクリプトで書いた hook が効くかは確かめていません。効かなくても、付け足した文面で決まりは届きます。取得に失敗したときは、そのことをユーザーに伝えるよう書いた短いファイルになります。どちらの場合もセッションは起動します。

## ルールの直し方

1. `CLAUDE.md` を直す
2. 文面を `rules/` に移したときは、`check.sh` の必須語もそのファイルの一覧に移す
3. `bash run-tests.sh` を実行し、すべて PASS になることを確かめる
4. main にコミットして push する(このリポジトリだけは、ブランチと e2e の決まりの対象外)

push すると GitHub Actions でも同じ検査が動きます。

## ファイル

| ファイル | 役割 |
|---|---|
| `CLAUDE.md` | ルール本文(正本) |
| `rules/*.md` | hook が渡す・止めるときに使う文面(正本) |
| `hooks/*.py` | hook 本体と、settings.json への登録(`register.py`) |
| `setup-cloud.sh` | クラウド環境のセットアップスクリプト |
| `install.sh` | Mac 用の導入スクリプト(hook の登録を含む) |
| `update.sh` | Mac の SessionStart フックから呼ぶ更新スクリプト |
| `check.sh` | 本文とスクリプトの上限・必須語の検査 |
| `bin/check-goals` | 各リポジトリの `docs/goals.md`(目標の木)が書式 `rules/goals.md` を満たすかの検査 |
| `bin/check-start` | 計画書の「着手の条件」が書式 `rules/start.md` を満たすかの検査 |
| `test-setup-cloud.sh` / `test-install.sh` / `test-update.sh` / `test-hooks.sh` / `test-goals.sh` / `test-start.sh` / `test-model.sh` | スクリプトと hook の試験 |
| `run-tests.sh` | すべての検査と試験を実行する |
