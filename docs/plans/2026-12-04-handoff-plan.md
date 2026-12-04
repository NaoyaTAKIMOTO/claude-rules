# コンテキストが残り少なくなったら引き継ぐ 実装計画

## 目的
- 大目的: 長い作業でも、目的と経緯を失わずに最後までやり切る
- 中目的: 自動圧縮(要約で細部が落ちる)に頼らず、残りが少なくなった時点で新しいセッション・ランへ引き継ぐ
- 小目的: 使用量が 70% を超えたら hook が知らせ、Claude が引き継ぎ資料を書いて新しいセッションを始め、元のセッションは手を止める

## 合意した方針(2026-12-04)
| 項目 | 決めたこと |
|---|---|
| 合図 | コンテキストの使用量が 70%(残り 30%)を超えたとき |
| 新しいセッション | 作れる環境(Orca・T3 Code・`claude --bg` など)では Claude が自分で作る。作れなければ資料の場所と最初に送る文をユーザーに示す |
| 置き場所 | 自分のリポジトリは `docs/handoff/YYYY-MM-DD-<テーマ>.md` に置いてコミットする。それ以外は `~/.claude/handoffs/` |
| 元のセッション | 引き継いだら手を止める(新しいセッションが動き出したのを確かめてから終える) |

## 先行事例と出典
- hook の入力に使用量は入らない。statusLine には `context_window.used_percentage` があるが、いまの statusLine は Orca が管理している
  - https://code.claude.com/docs/en/hooks.md / https://code.claude.com/docs/en/statusline.md
- しきい値で動く hook は公式にはなく、要望が複数出ている(#24320, #25689, #50978, #56880)
  - https://claudeissues.com/issue/24320-feature-context-threshold-hooks-to-auto-trigger-skills-e-g-session-handoff-at-70
- コミュニティの回避策: hook が `transcript_path` の末尾から直近の usage を読んで使用率を推定し、HANDOFF.md を書かせる
  - https://dev.to/semiherdogan/context-rollovers-without-compact-338l
  - claude-mem はしきい値で作業状態を保存させ、新しい会話では二度起こさない: https://www.greptile.com/grepository/thedotmack/claude-mem/docs/automatic-context-clearing
- Anthropic: 文脈の外にノートを書き、新しい文脈で読み直す。進捗ファイルと git 履歴で状態を素早くつかむ
  - https://www.anthropic.com/engineering/effective-context-engineering-for-ai-agents
  - https://www.anthropic.com/engineering/effective-harnesses-for-long-running-agents

## 設計
- `hooks/context_watch.py`(PostToolUse・matcher `*`)
  - `transcript_path` の末尾(最大 1MB)から、`isSidechain` でない最後の assistant の usage を読む
  - 使用量 = `input_tokens + cache_read_input_tokens + cache_creation_input_tokens`
  - 窓の大きさ: `CLAUDE_CODE_AUTO_COMPACT_WINDOW`(`200k` のような書き方も読む)→ settings(ユーザー → プロジェクト → ローカル。後ほど優先)の `modelSettings.<モデル>.autoCompactWindow` → `autoCompactWindow` → モデル名に `[1m]` があれば 1,000,000 → それ以外は 200,000
  - `register.py` が `autoCompactWindow: 400000` を足す(既存の値は変えない)。Claude Code の圧縮と hook が同じ値を使う
  - 70% を超えたら、`rules/handoff.md` と置き場所(リポジトリから決める)を additionalContext で渡す
  - 1セッションで1回だけ渡す(一時フォルダに印を置く)。サブエージェント(入力に `agent_id`)では何もしない
- `hooks/session_start.py`: 印のあるセッションが圧縮から戻ったら(source が compact)、同じ文面を渡し直す
- `rules/handoff.md`: 引き継ぎ資料の項目と手順(目的の3段・完了条件・経緯・今の状態・次の一手・関係ファイル・注意、コミット、新しいセッションの起動、手を止める)
- `CLAUDE.md`「セッションの役割と分け方」に1行足す(hook が効かない環境でも決まりが残るように)
- `register.py` に PostToolUse を足す。`check.sh`・`run-tests.sh` に `rules/handoff.md` を足す
- クラウド(setup-cloud.sh)には付け足さない。hook が効かなければ使用率を測れず、本文の1行で足りるため

## 計画の変更(2026-12-04、ユーザーと合意)
- 実装中に、このセッションが 22.9 万トークンを使っても圧縮されていないことがわかった(既定 20 万の前提が外れた)
- 過去の自動圧縮(Opus 5.5)は 36 万前後が最多(25回)で、20 万〜96 万とばらつく。transcript のモデル名に `[1m]` は付かない
- 正確な値が渡る statusLine は Orca が管理しているので使わない
- → settings で窓を 400000 に固定し、hook も settings を読む(70% = 28 万で知らせ、圧縮はおよそ 38 万)

## 既知の限界
- 使用量は直前の応答の時点の値で、ツールの結果のぶんだけ遅れる(しきい値に余裕を持たせて吸収する)
- 窓が 40 万より小さいモデルでは、Claude Code が窓を縮めると、知らせる前に圧縮されうる
- プロジェクトの settings は cwd 直下の `.claude/` だけを見る(サブディレクトリで動いているときは読まない)
- 起動時に付けた環境変数 `CLAUDE_CODE_AUTO_COMPACT_WINDOW` は hook に届かないことがある(実際のセッションで確認)。窓は settings で揃える

## タスク(テストファースト)
- [x] 1. test-hooks.sh に試験を足し、失敗を確かめて出力を下の進捗欄に貼る
  - 75% で文面を渡す / 50% では渡さない / 同じセッションの2回目は渡さない / サブエージェントでは渡さない
  - サイドチェーンの usage は無視する / 窓を 1M にすると 75%(15万)でも渡さない / transcript がなくても終了コード 0
  - 置き場所: 自分のリポジトリは docs/handoff/、他人のリポジトリは ~/.claude/handoffs/
  - 印のあるセッションが compact から戻ると渡し直す。印がなければ渡さない
  - test-install.sh: PostToolUse に context_watch が登録される
- [x] 2. rules/handoff.md・check.sh の必須語・CLAUDE.md の1行を足す
- [x] 3. context_watch.py・session_start.py・register.py を実装し、`bash run-tests.sh` がすべて PASS
- [x] 4. Mac で `/usr/bin/python3` でも試験を通す(`HOOK_PYTHON=/usr/bin/python3 bash test-hooks.sh`)
- [x] 5. README・docs/log.md・docs/status.html を更新し、main に入れて push
- [x] 6. 実際のセッションで登録されたことを確かめる(update.sh が次のセッションで登録する)

## 進捗
### 2026-12-04 タスク1: 試験を先に書いて実行(実装前なので失敗する。python の「ファイルがない」行は省いた)
```
FAIL: check.sh CLAUDE.md
NG: 必須語「70%」がない
PASS: check.sh rules/guards.md
PASS: check.sh rules/heavy-jobs.md
PASS: check.sh rules/scheduled.md
FAIL: check.sh rules/handoff.md
NG: rules/handoff.md がない
PASS: check.sh setup-cloud.sh
PASS: test-setup-cloud.sh
FAIL: test-install.sh
NG(c): hook の登録が「1 1 1 1」でない: 1 1 1 0
NG(d): hook の登録が「1 1 1 1」でない: 1 1 1 0
PASS: test-update.sh
FAIL: test-hooks.sh
NG(c1a): 「引き継ぎ資料」がない: 
NG(c1b): 「docs/handoff/」がない: 
NG(c1c): 「"hookEventName": "PostToolUse"」がない: 
NG(c1d): 「75%」がない: 
NG(c8): 「引き継ぎ資料」がない: 
NG(c9a): 「~/.claude/handoffs/」がない: 
NG(c10): 終了コード 2
NG(c11): 「引き継ぎ資料」がない: 
```

### 2026-12-04 タスク3: 実装して全試験 PASS。ただし試験の前提を2か所直した
- test-update.sh・test-setup-cloud.sh: 登録される hook の数を 3 → 4 に(新しい hook のぶん)
- c9: 渡す文面(handoff.md)には両方の置き場所が書いてあるので、「置き場所:」の行で確かめるよう絞った
- c1b: macOS の /var → /private/var で絶対パスが合わないので、リポジトリ名から後ろを見る

### 2026-12-04 計画の変更(窓を settings から読む): 試験を先に足して実行
```
FAIL: test-install.sh
NG(g): autoCompactWindow が 400000 でない: None
FAIL: test-hooks.sh
NG(c13): 出力がある: (渡した文面。省略)
NG(c14): 「75%」がない: (渡した文面。省略)
NG(c15): 出力がある: (渡した文面。省略)
NG(c16): 出力がある: (渡した文面。省略)
```
- 実装後は `bash run-tests.sh` がすべて PASS、`HOOK_PYTHON=/usr/bin/python3 bash test-hooks.sh` も OK

### 2026-12-04 タスク6: 実際のセッションで確かめた
- ~/.claude/settings.json に登録した(autoCompactWindow: 400000 と PostToolUse の hook。ほかの設定は変わっていないことを diff で確認)
- 登録の直後、Orca の別のセッションで「使用量が約87%(349,588 / 400,000 トークン)」として文面が届いた(PostToolUse:Bash の additionalContext)
- 使い捨ての `claude -p`(窓を環境変数で 10 万に)では発火しなかった。同じ transcript を手で hook に渡すと 71% で発火する
  - → 起動時の環境変数 `CLAUDE_CODE_AUTO_COMPACT_WINDOW` が hook のプロセスに届いていないとみられる。settings の値は届くので、通常の運用には影響しない
