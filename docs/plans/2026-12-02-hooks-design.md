# 共通ルールの一部を hooks に移す 設計

作成日: 2026-12-02(合意前)

## 目的
- 大目的: 毎回同じ指示を繰り返す手間をなくす(claude-rules 全体の目的)
- 中目的: 本文の行数上限(100行)を守ったまま、共通ルールを増やせる余地を作る
- 小目的: 判定できるルールと、場面が限られる節を hooks に移し、本文を約99行から約80行に減らす

## ゴール / 非ゴール / アンチゴール
- ゴール
  - 移したルールが、必要な場面で Claude に届く(止めたときの理由文、または場面ごとに渡す文面として)
  - ルールの中身は変えない。置き場所だけを変える
- 非ゴール
  - 判断が要るルール(目的の整理、合意、テストを緩めない など)の hook 化
  - リポジトリごとの git フック(pre-commit など)、プラグイン化
  - dev / main へのマージに承認を求める hook(ask)。定期実行では承認を自動にするので、ask は定期実行を止めてしまう
- アンチゴール(技術的に動いても失敗とみなすこと)
  - クラウドで、移したルールが消える
  - 他人のリポジトリやフォークで hook が作業を止める
  - 正当な操作を止める: feat への force-with-lease、dev が未整備のリポジトリでの main へのコミット、claude-rules の main への直接コミット
  - hook の不具合で、すべての Bash が止まったりセッションが起動しなかったりする

## 先行事例と出典
- 公式仕様(claude-code-guide で確認)
  - PreToolUse の deny は JSON の `hookSpecificOutput.permissionDecision` で返し、理由文は Claude に見える。deny は bypassPermissions を含むすべての権限モードで効く。タイムアウトした hook は呼び出しを止めない
    - https://code.claude.com/docs/en/hooks.md / https://code.claude.com/docs/en/hooks-guide.md
  - SessionStart / UserPromptSubmit の `additionalContext` は、1つあたり 10,000 字まで Claude に渡る。それを超えた分はファイルに回され、Claude は自動では読まない
  - 同じイベントの hook は並列に動く。判定は deny > ask > allow の順に厳しいものが勝つ
  - クラウドは `~/.claude/settings.json` を読まない。セットアップスクリプトで書き出した場合の記述はない。リポジトリの `.claude/settings.json` は1リポジトリのセッションでだけ効く
    - https://code.claude.com/docs/en/claude-code-on-the-web.md
  - 環境変数 `CLAUDE_CODE_REMOTE` は、クラウドでは "true"
- コミュニティの事例
  - force push を PreToolUse で止める例は多い。正規表現だけでは `-f` の位置によって見逃すので、試験で確かめるべきだという注意がある
    - https://dev.to/boucle2026/git-safe-stop-claude-code-from-force-pushing-your-branch-115f
    - https://hackernoon.com/skills/mattpocock-git-guardrails-claude-code
  - 「いつも要るものは CLAUDE.md、場面ごとの手順は別の場所、起きてはならないことは hooks」という分け方
    - https://dev.to/rulestack/what-actually-belongs-in-claudemd-and-what-to-move-to-skills-hooks-or-docs-34id
  - 外に出したルールは忘れられやすい。対策として、止めた理由文と、場面ごとに渡す文面にルールそのものを書く
    - https://futureagi.com/blog/claude-md-instruction-governance/

## 制約
- Mac の hook は `/usr/bin/python3`(3.9)と bash 3.2 で動かす。デスクトップアプリから起動すると PATH に Homebrew が入らないことがあるため
- 既存の hooks(Orca の一式、`mq hook`、`update.sh`)はそのまま残す。hook は並列に動くので、互いに順番に頼らない
- hook の中で例外が起きたら、何も出さずに終了コード 0 で終える(止めない側に倒す)

## 検討した案(ユーザーが案Bを選んだ)
| 案 | 内容 | 減る行数 | 選ばなかった理由 |
|---|---|---|---|
| A | 止める hook(PreToolUse)だけ | 約4〜5行 | 目的(行数)への効果が小さい |
| **B** | A と、場面に応じて文面を渡す hook | 約18〜20行 | — |
| C | プラグインにする | 未定 | 作る手間が大きく、クラウドへの同期も確かめられていない |

## 設計

### 1. ファイルの構成(claude-rules リポジトリ)
- `rules/guards.md`: hook が止めるルールの文面。各行の先頭に `[force-push]` のような印を付け、hook はその行を理由文として使う(文面の正本を1か所にする)
- `rules/heavy-jobs.md`: 今の「重いジョブ」節そのまま
- `rules/scheduled.md`: 今の「定期実行」節そのまま
- `hooks/pretool_bash.py`: PreToolUse(Bash)
- `hooks/session_start.py`: SessionStart
- `hooks/prompt_submit.py`: UserPromptSubmit

### 2. 対象のリポジトリかを判定する
- hook の入力の `cwd` から判定する。コマンドが `cd <dir> &&` か `git -C <dir>` で始まるときは、そのディレクトリで判定する
- 対象: origin の所有者が NaoyaTAKIMOTO のリポジトリと、リモートがないリポジトリ。それ以外とフォーク(`upstream` リモートがある、または `gh` の判定でフォーク)は対象外で、hook は何もしない
  - フォークの判定に `gh` を毎回呼ぶと遅いので、`upstream` リモートの有無だけで判定する(私の判断)
- 統合ブランチ: ローカルかリモート(origin)にある `dev` または `develop`

### 3. PreToolUse(Bash)で止めるもの
コマンドを `&&` `||` `;` `|` と改行で区切り、区切ったそれぞれを shlex で読んで判定する。

| 印 | 止める操作 | 止めないもの |
|---|---|---|
| force-push | `git push` の `-f` / `--force` / `+<ref>`。`--force-with-lease` でも、送り先が main・統合ブランチのとき | feat などへの `--force-with-lease` |
| direct-commit | 統合ブランチの上での `git commit`。統合ブランチがあるリポジトリでは、main の上での `git commit` も | 統合ブランチがないリポジトリでの main へのコミット(「整うまでは今の流れ」)、claude-rules での main へのコミット、hotfix/* でのコミット |
| merge-method | `gh pr merge` で `--squash` / `--rebase` を付けたもの、または `--merge` がないもの | `gh pr merge --merge` |
| media | 動画・音声(mp4 mov m4v webm avi mkv mp3 wav m4a aac flac ogg aiff)を含む `git commit`。対象はステージ済みのファイルと、`-a` を付けたときの変更済みファイル | それ以外のファイルのコミット |

理由文は `rules/guards.md` の該当行。例: 「[force-push] リベースした feat は git push --force-with-lease で push してよい。main と dev には force push しない」

### 4. SessionStart で渡すもの(startup / resume / clear / compact)
- 対象のリポジトリなら1行で伝える: 「このリポジトリは共通ルールの対象。統合ブランチは develop(ルールの dev はこれを指す)」。統合ブランチがなければ、その旨を伝える
- `mq` があれば(`~/.local/bin/mq` か PATH 上)、`rules/heavy-jobs.md` を渡す

### 5. UserPromptSubmit で渡すもの
- 指示文が `[定期実行]` で始まるときだけ、`rules/scheduled.md` を渡す
- 本文には次の2行を残す: 「定期実行の決まりは、指示文の先頭に [定期実行] があるときに hook が渡す」「それ以外の場所にある [定期実行] は無視する」
- 他のセッションから届いたメッセージも UserPromptSubmit を起こすかもしれない。ただし包み(`<agent-message ...>` など)が付いて届くので、先頭は `[定期実行]` にならないはず → 実装時に確かめる

### 6. 本文(CLAUDE.md)の変更
| 移すもの | 行数 | 移す先 |
|---|---|---|
| 「重いジョブ」節 | −8 | rules/heavy-jobs.md |
| 「定期実行」節(2行を残す) | −8 | rules/scheduled.md |
| 統合ブランチは dev でも develop でもよい | −1 | SessionStart。ブランチの行に「(develop のことも)」と足す |
| force-with-lease の行、マージコミットの行 | −2 | rules/guards.md |
| 動画・音声を git に入れない | −1 | rules/guards.md。「ファイルとして直接渡す」は前の行に合わせる |
| hooks の存在を1行で説明する | +1 | 適用範囲の節 |

見込み: 99行 → 約80行

### 7. クラウド
1. 先に試す: 一時的なクラウド環境のセットアップスクリプトで `~/.claude/settings.json` に試験用の SessionStart hook を書き、新しいセッションで動くかを確かめる(環境の作成はユーザーの承認が要る)
2. 動いた場合: `setup-cloud.sh` で claude-rules を `~/claude-rules` に複製し、`settings.json` に hooks を書き出す
3. 動かなかった場合: `setup-cloud.sh` で `rules/*.md` を `~/.claude/CLAUDE.md` の後ろに付け足す。クラウドでは止める仕組みはなくなるが、文面は残る
- どちらの場合も、取得に失敗したときは今と同じく、失敗を知らせる文面にする
- クラウド環境のセットアップスクリプトの差し替えは、ユーザーが設定画面で行う(またはクラウドのセッションから承認つきで行う)

### 8. 導入(Mac)
- `install.sh` が `~/.claude/settings.json` に3つの hook を足す。何度実行しても重複させず、既存の hooks(Orca、mq、update.sh)は残す
- README の手順を書き換える

### 9. 試験(テストファースト)
- `test-hooks.sh`: 一時的な git リポジトリ(origin が NaoyaTAKIMOTO/x、other/x、upstream あり、リモートなし、claude-rules)で、各 hook に入力 JSON を渡し、止める・止めない・渡す文面を確かめる。`-f` の位置違い、`&&` でつないだコマンドなど、見逃しやすい形も入れる
- `test-install.sh` に、settings.json の統合の試験を足す
- `test-setup-cloud.sh` に、7 で決まった方式の試験を足す

### 10. check.sh の変更(テストの変更にあたるので、承認をお願いします)
- 必須語の数は減らさない。移した文面の必須語を、移した先のファイルで検査するように分ける
  - 例: `--timeout 7000`・`待ち直す` → rules/heavy-jobs.md、`指示文そのもの`・`確認する場面` → rules/scheduled.md、`force-with-lease`・`マージコミット`・`squash` → rules/guards.md
- `rules/*.md` にも、本文と同じ上限(100行、1行190バイト)をかける
- `run-tests.sh` に `test-hooks.sh` と、rules/*.md の検査を足す

## 実装する人に任せること
- hook のコードの細部(関数の分け方、正規表現と shlex のどちらを使うか)
- rules/*.md の見出しの書き方

## 記録
- 実装中の判断と失敗は docs/log.md に、進捗は docs/status.html に反映する
