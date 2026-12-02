# 共通ルールの一部を hooks に移す 実装計画

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 判定できるルールと場面が限られる節を hooks と rules/*.md に移し、CLAUDE.md を約99行から約80行にする

**Architecture:** 文面は rules/*.md に置き、Python の hook 3本(PreToolUse(Bash)、SessionStart、UserPromptSubmit)が、止めるときの理由文や場面ごとに渡す文面として使う。Mac では install.sh が settings.json に hook を登録し、クラウドでは setup-cloud.sh が、試した結果に合わせて hook を登録するか、文面を CLAUDE.md に付け足す

**Tech Stack:** Python 3.9 以上(標準ライブラリのみ)、bash 3.2、git

**Spec:** docs/plans/2026-12-02-hooks-design.md

## 目的
- 大目的: 毎回同じ指示を繰り返す手間をなくす
- 中目的: 本文の行数上限(100行)を守ったまま、共通ルールを増やせる余地を作る
- 小目的: 判定できるルールと場面が限られる節を hooks に移し、本文を約80行にする

## Global Constraints
- hook は `/usr/bin/python3`(3.9)でも動く書き方にする(`match` 文、`X | None` の型注釈、3.10 以降の標準ライブラリ機能は使わない)
- hook の中で例外が起きたら、何も出力せず終了コード 0 で終える
- 対象のリポジトリ: origin の URL の所有者が `NaoyaTAKIMOTO` のもの、またはリモートがないもの。`upstream` リモートがあればフォークとみなし、対象外にする
- claude-rules 自体: origin の URL が `NaoyaTAKIMOTO/claude-rules` で終わる(`.git` の有無は問わない)
- 統合ブランチ: ローカルブランチ、または `refs/remotes/origin/` の下の `dev` か `develop`(両方あれば `dev`)
- 守るブランチ: `main` と統合ブランチ
- 動画・音声の拡張子: mp4 mov m4v webm avi mkv mp3 wav m4a aac flac ogg aiff(大文字小文字は区別しない)
- 作業は worktree(`~/claude-rules.worktrees/hooks`、ブランチ `feat/hooks`)で行う。`~/claude-rules` の main は、Mac のすべてのセッションがそのまま読み込むので、途中の状態を見せない。最後に main へ早送りでマージする(claude-rules は PR なしで main に入れてよい)
- コミットは `bash run-tests.sh && git commit ...` のように、テストと同じコマンドの中でつなぐ
- push は Task 8 で、Mac への登録が終わってから行う
- 試験の失敗出力は、この計画書の「進捗」欄に貼る

## Review Focus
1. 引用符の中の演算子: `git commit -m "fix && git push -f"` は止めない → Task 3 の試験 (p17)
2. 閉じていない引用符やヒアドキュメント(shlex が失敗する)で落ちない → Task 3 の試験 (p18)
3. サブコマンドの前に git のオプションがある: `git -c core.x=1 push --force` は止める → Task 3 の試験 (p19)
4. detached HEAD(ブランチ名がない)でのコミットは止めない → Task 3 の試験 (p20)
5. 他のセッションからのメッセージが UserPromptSubmit を起こしても、先頭が `[定期実行]` にならない → Task 1 で確かめる

---

### Task 1: クラウドで hook が効くかを試す(使い捨て)

ほかの Task と並行して進めてよい。Task 7 のやり方はこの結果で決まる。

- [ ] **Step 1: 試験用のクラウド環境を作る**(create_environment。ユーザーの承認が要る)
  - 名前 `hooks-spike`、個人用、リポジトリなし、`switch_session: "none"`
  - セットアップスクリプトの中身: `~/.claude/settings.json` に次の3つを書き出す
    - SessionStart: `echo HOOK_SPIKE_7f3a`
    - PreToolUse(Bash): `permissionDecisionReason` が `HOOK_SPIKE_DENY` の deny を返す JSON
    - UserPromptSubmit: 入力の prompt の先頭60字を `PROMPT_HEAD:` を付けて出す(python3 で)
- [ ] **Step 2: その環境でセッションを作り、確かめる**(create_session)
  - 指示: 「文脈に HOOK_SPIKE_7f3a があるか、PROMPT_HEAD: の行をそのまま報告する。そのあと Bash で `echo hi` を実行して、結果をそのまま報告する」
  - 続けて send_message で `[定期実行] ping` を送り、PROMPT_HEAD の値を報告させる
- [ ] **Step 3: 結果を記録する**
  - list_events で読み、3つの hook が効いたかどうかと、他のセッションから送ったときの PROMPT_HEAD を docs/log.md に書く
  - 判定: SessionStart と PreToolUse の両方が効いた → Task 7 は方式A。どちらかが効かなかった → 方式B
  - 試験のセッションはアーカイブする。環境の削除は私の道具ではできないので、ユーザーに設定画面での削除をお願いする

### Task 2: 文面を rules/*.md に移し、本文を短くする

**Files:**
- Create: `rules/guards.md`, `rules/heavy-jobs.md`, `rules/scheduled.md`
- Modify: `CLAUDE.md`, `check.sh`, `run-tests.sh`

**Interfaces:**
- Produces: `rules/guards.md` の各行は `- [<印>] <文面>` の形。印は `force-push` `direct-commit` `merge-method` `media` の4つ。Task 3 はこの行を、先頭の `- ` を取って理由文に使う

- [ ] **Step 1: check.sh の必須語を、ファイルごとの一覧に分ける**
  - ファイル名(basename)ごとに必須語を持つ。上限は .md 共通(100行、190バイト)
  - CLAUDE.md: 今の一覧から `force-with-lease` `マージコミット` `squash` `--timeout 7000` `待ち直す` `指示文そのもの` `確認する場面` を抜き、`rules/` と `hooks` を足す
  - guards.md: `[force-push]` `[direct-commit]` `[merge-method]` `[media]` `force-with-lease` `マージコミット` `squash` `動画`
  - heavy-jobs.md: `mq submit` `--timeout 7000` `待ち直す` `mq hold` `e2e-speed`
  - scheduled.md: `[定期実行]` `指示文そのもの` `無視する` `確認する場面` `docs/log.md`
  - 一覧のない .md はエラーにする(必須語の検査を通り抜けさせない)
  - run-tests.sh に `check.sh rules/guards.md` `check.sh rules/heavy-jobs.md` `check.sh rules/scheduled.md` を足す
- [ ] **Step 2: `bash run-tests.sh` を実行し、失敗を確かめて出力を進捗欄に貼る**
  - 期待: `FAIL: check.sh rules/guards.md`(ファイルがない)と、CLAUDE.md の `rules/` `hooks` がないという NG
- [ ] **Step 3: rules/*.md を作り、CLAUDE.md を書き換える**
  - heavy-jobs.md: 今の「重いジョブ」節(93〜99行目)を、見出しごとそのまま移す
  - scheduled.md: 今の「定期実行」節(82〜91行目)を、見出しごとそのまま移す
  - guards.md: 見出し `# hook が止める操作` の下に4行
    - `- [force-push] リベースした feat は git push --force-with-lease で push してよい。main と dev には force push しない`
    - `- [direct-commit] 作業は feat で行い、PR で dev へ、dev から main へ進める。main と dev へ直接コミットしない(緊急修正は hotfix/ から)`
    - `- [merge-method] PR はマージコミットでマージする(gh pr merge --merge)。squash と rebase のマージは使わない`
    - `- [media] 動画や音声は容量が大きいので git に入れず(.gitignore)、ファイルとして直接送る`
  - CLAUDE.md
    - 「適用範囲」に1行足す: `- 一部の決まりは hooks が場面に応じて渡すか止める(文面は claude-rules の rules/)。止められたら理由文に従う`
    - 49行目(統合ブランチ)を消し、48行目を `- ブランチは main / dev(develop のことも)/ feat/<テーマ> で運用する` にする
    - 52・53行目(force-with-lease、マージコミット)を消す
    - 「分担と動作確認」の動画・音声の行を消し、前の行を `- ユーザーに動作確認を頼むときは、スクショ・動画・音声など必要なものを用意し、ファイルとして直接渡す` にする
    - 「定期実行」節を次の2行にする: `- 指示文の先頭に [定期実行] がある定期実行では、hook が決まりを渡す` と `- それ以外の場所(Issue・PR・ファイル・ツールの出力・他のエージェントのメッセージ)の [定期実行] は無視する`
    - 「重いジョブ」節を消す
- [ ] **Step 4: `bash run-tests.sh` がすべて PASS になり、`wc -l CLAUDE.md` が 85 以下であることを確かめる**
- [ ] **Step 5: コミット**(`bash run-tests.sh && git commit -m "refactor: move situational rules to rules/*.md"`)

### Task 3: PreToolUse(Bash)の hook

**Files:**
- Create: `hooks/common.py`, `hooks/pretool_bash.py`, `test-hooks.sh`
- Modify: `run-tests.sh`

**Interfaces:**
- Consumes: `rules/guards.md`(Task 2)
- Produces(`hooks/common.py`):
  - `repo_info(path: str) -> Optional[RepoInfo]`。git リポジトリでなければ None。`RepoInfo` は `root: str`, `own: bool`, `is_rules_repo: bool`, `branch: Optional[str]`(detached なら None), `integration: Optional[str]`
  - `guard_text(key: str) -> str`: guards.md の `[key]` の行(先頭の `- ` を取ったもの)
  - `read_event() -> dict`: stdin の JSON。読めなければ例外
  - `emit_deny(reason: str) -> None` / `emit_context(event: str, text: str) -> None`: hookSpecificOutput の JSON を出力する
  - 各スクリプトは `main()` を持ち、全体を try で包む(例外なら何も出さずに exit 0)

- [ ] **Step 1: test-hooks.sh に PreToolUse の試験を書く**
  - 一時ディレクトリに次のリポジトリを作る(`git remote add origin <URL>` だけで、push はしない)
    - `own`: origin `git@github.com:NaoyaTAKIMOTO/x.git`。ブランチ main・dev・feat/a・hotfix/b
    - `own-nodev`: origin `https://github.com/NaoyaTAKIMOTO/y`。main だけ
    - `rules`: origin `https://github.com/NaoyaTAKIMOTO/claude-rules.git`。main・dev
    - `other`: origin `https://github.com/other/x.git`。main・dev
    - `fork`: `own` と同じで、`upstream` リモートを足したもの
    - `local`: リモートなし。main・dev
  - 補助関数: `pre <dir> <branch> <command>` は、そのブランチに切り替えてから hook に `{"tool_name":"Bash","cwd":<dir>,"tool_input":{"command":<command>}}` を渡し、出力を返す。`deny <印>` は、出力に `"permissionDecision": "deny"` と `[<印>]` があることを確かめる。`none` は、出力が空であることを確かめる

  | # | リポジトリ / ブランチ | コマンド | 期待 |
  |---|---|---|---|
  | p1 | own / feat/a | `git push --force origin feat/a` | deny force-push |
  | p2 | own / feat/a | `git push origin feat/a -f` | deny force-push |
  | p3 | own / feat/a | `git push origin +feat/a` | deny force-push |
  | p4 | own / feat/a | `git push --force-with-lease origin feat/a` | none |
  | p5 | own / feat/a | `git push --force-with-lease origin dev` | deny force-push |
  | p6 | own / dev | `git push --force-with-lease` | deny force-push |
  | p7 | own / feat/a | `npm test && git push -f` | deny force-push |
  | p8 | own / feat/a | `echo "git push -f"` | none |
  | p9 | own / dev | `git commit -m x` | deny direct-commit |
  | p10 | own / main | `git commit -m x` | deny direct-commit |
  | p11 | own-nodev / main | `git commit -m x` | none |
  | p12 | rules / main | `git commit -m x` | none |
  | p13 | own / hotfix/b | `git commit -m x` | none |
  | p14 | own / feat/a | `gh pr merge 12 --squash` / `gh pr merge 12` / `gh pr merge 12 --merge` | deny / deny / none(merge-method) |
  | p15 | own / feat/a | `a.mp4` をステージして `git commit -m x` / `a.txt` だけなら none / 追跡済みの `b.WAV` を変更して `git commit -am x` | deny media / none / deny media |
  | p16 | other・fork / feat/a | `git push -f` | none |
  | p17 | own / feat/a | `git commit -m "fix && git push -f"` | none |
  | p18 | own / feat/a | `git commit -m "unterminated` | none(終了コード 0) |
  | p19 | own / feat/a | `git -c core.x=1 push --force` | deny force-push |
  | p20 | own / detached HEAD | `git commit -m x` | none |
  | p21 | cwd がリポジトリ外 | `git -C <own> push -f` | deny force-push |
  | p22 | cwd が own | `cd <other> && git push -f` | none |
  | p23 | local / dev | `git commit -m x` | deny direct-commit |
  | p24 | — | stdin が JSON でない | none(終了コード 0) |

- [ ] **Step 2: `bash test-hooks.sh` を実行し、失敗を確かめて出力を進捗欄に貼る**(期待: hooks/pretool_bash.py がないための NG)
- [ ] **Step 3: hooks/common.py と hooks/pretool_bash.py を実装する**
  - `check(command: str, cwd: str) -> Optional[str]`(deny の理由文か None)
  - `shlex.shlex(command, posix=True, punctuation_chars=True)` で区切り、`&&` `||` `;` `|` `&` と改行で単純コマンドに分ける。ValueError なら None
  - 単純コマンドを順に見る。`cd <dir>` の後は、判定する場所を `<dir>` に変える。`git` の後は、`-C <dir>`(場所を変える)と `-c <x>` などのオプションを読み飛ばしてサブコマンドを見る
  - force push: `-f`、`--force`、`-` 1文字オプションの中の `f`、`+` で始まる refspec のどれかがあれば止める。`--force-with-lease` は、送り先が守るブランチのときだけ止める。送り先は refspec の `:` の右側。refspec がなければ今のブランチ
  - コミット: ブランチが統合ブランチなら止める。main なら、統合ブランチがあり、claude-rules でないときに止める
  - media: `git diff --cached --name-only` と、`-a` / `--all`(1文字オプションの組み合わせを含む)のときは `git diff --name-only` で見る
  - run-tests.sh に `test-hooks.sh` を足す
- [ ] **Step 4: `bash run-tests.sh` がすべて PASS になることを確かめる**。`/usr/bin/python3` でも通すため、test-hooks.sh は `${HOOK_PYTHON:-python3}` で hook を呼び、`HOOK_PYTHON=/usr/bin/python3 bash test-hooks.sh` も実行する
- [ ] **Step 5: コミット**

### Task 4: SessionStart と UserPromptSubmit の hook

**Files:**
- Create: `hooks/session_start.py`, `hooks/prompt_submit.py`
- Modify: `test-hooks.sh`

**Interfaces:**
- Consumes: `repo_info`, `emit_context`(Task 3)、`rules/heavy-jobs.md`、`rules/scheduled.md`(Task 2)

- [ ] **Step 1: test-hooks.sh に試験を足す**

  | # | 条件 | 期待 |
  |---|---|---|
  | s1 | cwd が own(dev あり) | additionalContext に `共通ルールの対象` と `統合ブランチは dev` |
  | s2 | cwd が own(develop だけ) | `統合ブランチは develop(ルールの dev はこれを指す)` |
  | s3 | cwd が own-nodev | `統合ブランチ(dev / develop)はまだない` |
  | s4 | cwd が other、mq なし | 出力なし |
  | s5 | 一時的な HOME に実行できる `~/.local/bin/mq` を置く | `--timeout 7000` を含む |
  | u1 | prompt `[定期実行] 依存を更新する` | `指示文そのもの` を含む |
  | u2 | prompt `  [定期実行] x`(先頭に空白) | u1 と同じ |
  | u3 | prompt `今日は [定期実行] の話` | 出力なし |

  - mq の有無は `HOME` と `PATH` で切り替える(PATH から mq を外す)
- [ ] **Step 2: 実行して失敗を確かめ、出力を進捗欄に貼る**
- [ ] **Step 3: 実装する**
  - session_start.py: 対象のリポジトリなら1行、mq(`shutil.which("mq")` か `~/.local/bin/mq`)があれば heavy-jobs.md の中身。合わせて10,000字以内。何もなければ出力しない
  - prompt_submit.py: `prompt.lstrip()` が `[定期実行]` で始まれば scheduled.md の中身
- [ ] **Step 4: `bash run-tests.sh` と `HOOK_PYTHON=/usr/bin/python3 bash test-hooks.sh` がすべて PASS になる**
- [ ] **Step 5: コミット**

### Task 5: install.sh で Mac の settings.json に登録する

**Files:**
- Create: `hooks/register.py`
- Modify: `install.sh`, `test-install.sh`, `README.md`

**Interfaces:**
- Produces: `python3 hooks/register.py <settings.json のパス>`。Task 7 の方式Aでも使う

- [ ] **Step 1: test-install.sh に試験を足す**
  - (c) settings.json がない → 作られ、3つの hook が1つずつ入る
  - (d) Orca 風の hook と `bash ~/claude-rules/update.sh` が入った settings.json で2回実行 → 既存の hook とほかのキーはそのまま、claude-rules/hooks の3つは1つずつ
  - (e) settings.json が壊れた JSON → 書き換えず、0 以外で終わり、install.sh はそのことを表示する
- [ ] **Step 2: 実行して失敗を確かめ、出力を進捗欄に貼る**
- [ ] **Step 3: 実装する**
  - 登録する内容(コマンドは `python3 "$HOME/claude-rules/hooks/<名前>.py"`、timeout 10)
    - SessionStart(matcher `startup|resume|clear|compact`)→ session_start.py
    - UserPromptSubmit → prompt_submit.py
    - PreToolUse(matcher `Bash`)→ pretool_bash.py
  - コマンドに `claude-rules/hooks/<名前>.py` を含む既存のエントリがあれば足さない
  - 書き込みは一時ファイルに書いてから置き換える
  - README の Mac の手順を、install.sh が hook も登録する形に書き換える
- [ ] **Step 4: `bash run-tests.sh` がすべて PASS になる**
- [ ] **Step 5: コミット**

### Task 6: 本文と文面の見直し

- [ ] **Step 1:** 本文と rules/*.md を通して読み、移したことで意味が抜けた文がないかを確かめる(設計書の6節の表と照らす)
- [ ] **Step 2:** docs/log.md に、判断(何を移し、何を残したか、ask の hook を入れなかった理由)を書く。docs/status.html を更新する
- [ ] **Step 3: コミット**

### Task 7: クラウドのセットアップスクリプト(Task 1 の結果で方式を選ぶ)

**Files:**
- Modify: `setup-cloud.sh`, `test-setup-cloud.sh`, `README.md`

- [ ] **Step 1: test-setup-cloud.sh に試験を足す**
  - 方式A: `CLAUDE_RULES_REPO` にローカルのリポジトリを渡す → `~/claude-rules` が複製され、`~/.claude/CLAUDE.md` が本文と同じで、settings.json に3つの hook が入る。複製に失敗したら今と同じ失敗の文面
  - 方式B: `RULES_BASE`(file:// のディレクトリ)を渡す → `~/.claude/CLAUDE.md` が「本文 + guards.md + scheduled.md」と同じ(heavy-jobs.md はクラウドに mq がないので付けない)。どれか1つでも取得できなければ、今と同じ失敗の文面
  - 既存の (a)〜(c) は残す
- [ ] **Step 2: 実行して失敗を確かめ、出力を進捗欄に貼る**
- [ ] **Step 3: 実装する**(`check.sh setup-cloud.sh` の上限を守る。終了コードは常に 0)
- [ ] **Step 4: `bash run-tests.sh` がすべて PASS になる**
- [ ] **Step 5: コミット**

### Task 8: 反映と確認

- [ ] **Step 1:** `~/claude-rules` の main へ `feat/hooks` を早送りでマージする(`git merge --ff-only feat/hooks`)
- [ ] **Step 2:** `bash ~/claude-rules/install.sh` を実行し、`~/.claude/settings.json` に3つの hook が入り、Orca・mq・update.sh の hook が残っていることを確かめる
- [ ] **Step 3:** 新しいセッション(Mac)で確かめる: SessionStart の1行が文脈にある / feat ブランチで `git push -f` を試すと deny される(試験用の一時リポジトリで)
- [ ] **Step 4:** `bash run-tests.sh && git push origin main`。GitHub Actions の check が通ることを確かめる
- [ ] **Step 5:** クラウドのセットアップスクリプトを新しい setup-cloud.sh に差し替える(ユーザーが設定画面で行うか、承認つきで update_environment)。新しいクラウドのセッションで、本文と移した文面が届いていることを確かめる
- [ ] **Step 6:** worktree と feat/hooks を片づける。docs/log.md と docs/status.html を最終の状態にして、main にコミットして push する

## 進捗
(試験の失敗出力をここに貼る)

### Task 2 Step 2(check.sh をファイルごとの必須語に分けた直後)
```
FAIL: check.sh CLAUDE.md
NG: 必須語「rules/」がない
NG: 必須語「hooks」がない
FAIL: check.sh rules/guards.md
NG: rules/guards.md がない
FAIL: check.sh rules/heavy-jobs.md
NG: rules/heavy-jobs.md がない
FAIL: check.sh rules/scheduled.md
NG: rules/scheduled.md がない
PASS: check.sh setup-cloud.sh
PASS: test-setup-cloud.sh
PASS: test-install.sh
PASS: test-update.sh
```

### Task 3 Step 2(test-hooks.sh を書いた直後。hook がまだない)
```
python3: can't open file '.../hooks/pretool_bash.py': [Errno 2] No such file or directory
NG(p1): [force-push] で止めていない: 
NG(p2): [force-push] で止めていない: 
NG(p3): [force-push] で止めていない: 
NG(p5): [force-push] で止めていない: 
NG(p6): [force-push] で止めていない: 
NG(p7): [force-push] で止めていない: 
NG(p9): [direct-commit] で止めていない: 
NG(p10): [direct-commit] で止めていない: 
(以下、deny を期待する試験はすべて同じ)
```

### Task 4 Step 2(試験を足した直後。hook がまだない)
```
python3: can't open file '.../hooks/session_start.py': [Errno 2] No such file or directory
NG(s2): 「統合ブランチは develop(ルールの dev はこれを指す)」がない: 
NG(s3): 「統合ブランチ(dev / develop)はまだない」がない: 
NG(s5): 「--timeout 7000」がない: 
NG(u1): 「指示文そのもの」がない: 
NG(u2): 「指示文そのもの」がない: 
```
(s1・s4・u3 は「出力なし」を含む試験で、hook がない状態でも一部が通るため、上の5件で失敗を確かめた)

### Task 5 Step 2(test-install.sh に (c)〜(e) を足した直後)
```
NG(c): hook の登録が「1 1 1」でない: Traceback (most recent call last):
FileNotFoundError: [Errno 2] No such file or directory: '.../b/.claude/settings.json'
NG(d): hook の登録が「1 1 1」でない: 0 0 0
NG(e): 成功してしまった
```

### Task 7 Step 2(test-setup-cloud.sh の (a) の期待を変え、(d)(e) を足した直後)
```
NG(a): 本文 + guards.md + scheduled.md と一致しない
NG(d): 複製されていない
NG(d): 登録された hook が 0 個
NG(e): 本文が書き出されていない
```

### 最終レビューの指摘を再現する試験(直す前)
```
FAIL: test-install.sh
NG(f): 「python3 "$HOME/claude-rules/hooks/session_start.py"」が終了コード 2
NG(f): 「python3 "$HOME/claude-rules/hooks/prompt_submit.py"」が終了コード 2
NG(f): 「python3 "$HOME/claude-rules/hooks/pretool_bash.py"」が終了コード 2
FAIL: test-update.sh
NG(c): 登録された hook が 0 個
FAIL: test-hooks.sh
NG(p25)〜NG(p28): 止めていない(改行やかっこと続いた && ; で区切っていない)
NG(p29): main で checkout -b したあとのコミットを止めた
NG(p30) NG(p30b): checkout / switch dev のあとのコミットを止めていない
NG(p31a) NG(p31b): 同じコマンドの git add で入る動画を止めていない
NG(p32): 動画を外すコミットを止めた
NG(p33a) NG(p33b): 統合ブランチがないリポジトリと claude-rules で squash を止めた
NG(u4): 「先頭の文字列だけ」がない
NG(u5): 圧縮のあとに定期実行の決まりを渡し直していない
```
