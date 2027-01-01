#!/usr/bin/env bash
# hooks/*.py の試験。一時的な git リポジトリに入力 JSON を渡して確かめる。
# HOOK_PYTHON で hook を動かす python を選べる(Mac の /usr/bin/python3 での確認用)。
set -u
cd "$(dirname "$0")"
here=$PWD
PY=${HOOK_PYTHON:-python3}
fail=0
work=$(mktemp -d) || exit 1
trap 'rm -rf -- "${work:?}"' EXIT
g() { git -c user.name=t -c user.email=t@example.com "$@"; }

mkrepo() { # $1=名前 $2=origin の URL(空ならリモートなし) $3..=main 以外のブランチ
  local d="$work/$1"; shift
  local url=$1; shift
  g init -q -b main "$d" && echo x > "$d/f.txt" && echo w > "$d/b.WAV"
  g -C "$d" add . && g -C "$d" commit -qm init
  [ -n "$url" ] && g -C "$d" remote add origin "$url"
  local b; for b in "$@"; do g -C "$d" branch "$b"; done
}
mkrepo own git@github.com:NaoyaTAKIMOTO/x.git dev feat/a hotfix/b
mkrepo own-nodev https://github.com/NaoyaTAKIMOTO/y
mkrepo own-develop https://github.com/NaoyaTAKIMOTO/z develop
mkrepo rules https://github.com/NaoyaTAKIMOTO/claude-rules.git dev
mkrepo other https://github.com/other/x.git dev feat/a
mkrepo fork git@github.com:NaoyaTAKIMOTO/x.git dev feat/a
g -C "$work/fork" remote add upstream https://github.com/other/x.git
mkrepo local "" dev
own="$work/own"

pre() { # $1=リポジトリ名 $2=ブランチ(空なら切り替えない) $3=コマンド $4=cwd(省略時はリポジトリ)
  local d="$work/$1"
  [ -n "$2" ] && g -C "$d" checkout -q "$2"
  "$PY" -c 'import json,sys; print(json.dumps({"tool_name":"Bash","cwd":sys.argv[1],"tool_input":{"command":sys.argv[2]}}))' \
    "${4:-$d}" "$3" | "$PY" hooks/pretool_bash.py
}
deny() { # $1=試験名 $2=印 $3=出力
  case "$3" in
    *'"permissionDecision": "deny"'*"[$2]"*) ;;
    *) echo "NG($1): [$2] で止めていない: $3"; fail=1 ;;
  esac
}
none() { # $1=試験名 $2=出力
  [ -z "$2" ] || { echo "NG($1): 出力がある: $2"; fail=1; }
}

has() { # $1=試験名 $2=含むべき文字列 $3=出力
  case "$3" in *"$2"*) ;; *) echo "NG($1): 「$2」がない: $3"; fail=1 ;; esac
}

# --- PreToolUse(Bash) ---
deny p1 force-push "$(pre own feat/a 'git push --force origin feat/a')"
deny p2 force-push "$(pre own feat/a 'git push origin feat/a -f')"
deny p3 force-push "$(pre own feat/a 'git push origin +feat/a')"
none p4 "$(pre own feat/a 'git push --force-with-lease origin feat/a')"
deny p5 force-push "$(pre own feat/a 'git push --force-with-lease origin dev')"
deny p6 force-push "$(pre own dev 'git push --force-with-lease')"
deny p7 force-push "$(pre own feat/a 'npm test && git push -f')"
none p8 "$(pre own feat/a 'echo "git push -f"')"
deny p9 direct-commit "$(pre own dev 'git commit -m x')"
deny p10 direct-commit "$(pre own main 'git commit -m x')"
none p11 "$(pre own-nodev main 'git commit -m x')"
none p12 "$(pre rules main 'git commit -m x')"
none p13 "$(pre own hotfix/b 'git commit -m x')"
deny p14a merge-method "$(pre own feat/a 'gh pr merge 12 --squash')"
deny p14b merge-method "$(pre own feat/a 'gh pr merge 12')"
none p14c "$(pre own feat/a 'gh pr merge 12 --merge')"
echo v > "$own/a.mp4" && g -C "$own" add a.mp4
deny p15a media "$(pre own feat/a 'git commit -m x')"
g -C "$own" reset -q && rm -f "$own/a.mp4"
echo t > "$own/a.txt" && g -C "$own" add a.txt
none p15b "$(pre own feat/a 'git commit -m x')"
g -C "$own" reset -q && rm -f "$own/a.txt"
echo w2 > "$own/b.WAV"
deny p15c media "$(pre own feat/a 'git commit -am x')"
g -C "$own" checkout -q -- b.WAV
none p16a "$(pre other feat/a 'git push -f')"
none p16b "$(pre fork feat/a 'git push -f')"
none p17 "$(pre own feat/a 'git commit -m "fix && git push -f"')"
out=$(pre own feat/a 'git commit -m "unterminated'); code=$?
none p18 "$out"; [ "$code" = 0 ] || { echo "NG(p18): 終了コード $code"; fail=1; }
deny p19 force-push "$(pre own feat/a 'git -c core.x=1 push --force')"
g -C "$own" checkout -q --detach
none p20 "$(pre own '' 'git commit -m x')"
g -C "$own" checkout -q feat/a
deny p21 force-push "$(pre own '' "git -C $own push -f" "$work")"
none p22 "$(pre own feat/a "cd $work/other && git push -f")"
deny p23 direct-commit "$(pre local dev 'git commit -m x')"
out=$(echo 'not json' | "$PY" hooks/pretool_bash.py); code=$?
none p24 "$out"; [ "$code" = 0 ] || { echo "NG(p24): 終了コード $code"; fail=1; }
# 最終レビューの指摘: 記号が改行やかっこと続いても区切る(C1)
deny p25 direct-commit "$(pre own dev $'npm test &&\ngit commit -m x')"
deny p26 direct-commit "$(pre own dev $'git add -A\n\ngit commit -m x')"
deny p27 force-push "$(pre own feat/a $'git fetch\n\ngit push --force-with-lease origin dev')"
deny p28 direct-commit "$(pre own dev '(npm test)&& git commit -m x')"
# 同じコマンドの前段の checkout・switch・add を見る(I1)
none p29 "$(pre own main 'git checkout -b feat/new && git add -A && git commit -m x')"
deny p30 direct-commit "$(pre own feat/a 'git checkout dev && git commit -m x')"
deny p30b direct-commit "$(pre own feat/a 'git switch dev; git commit -m x')"
echo v > "$own/new.mov"
deny p31a media "$(pre own feat/a 'git add new.mov && git commit -m x')"
deny p31b media "$(pre own feat/a 'git add -A && git commit -m x')"
rm -f "$own/new.mov"
# 動画を外すコミットは止めない(I2)
g -C "$own" rm -q --cached b.WAV
none p32 "$(pre own feat/a 'git commit -m "stop tracking audio"')"
g -C "$own" reset -q
# 統合ブランチがないリポジトリと claude-rules では、マージの方法を問わない(I7)
none p33a "$(pre own-nodev main 'gh pr merge 3 --squash')"
none p33b "$(pre rules main 'gh pr merge 3 --squash')"

# main・dev へ PR を通さずに push しない(refspec・ローカルのマージ・削除・全ブランチ)
deny q1 direct-push "$(pre own feat/a 'git push origin feat/a:dev')"
deny q2 direct-push "$(pre own feat/a 'git push origin HEAD:refs/heads/main')"
g -C "$own" update-ref refs/remotes/origin/dev dev
deny q3 direct-push "$(pre own dev 'git merge feat/a && git push origin dev')"
deny q4 direct-push "$(pre own dev 'git push')"
deny q4b direct-push "$(pre own feat/a 'git checkout dev && git merge feat/a && git push')"
deny q5 direct-push "$(pre own feat/a 'git push origin --delete dev')"
deny q6 direct-push "$(pre own feat/a 'git push origin :main')"
deny q7 direct-push "$(pre own feat/a 'git push --mirror')"
deny q7b direct-push "$(pre own feat/a 'git push --all origin')"
none q8 "$(pre own feat/a 'git push -u origin feat/a')"
none q8b "$(pre own feat/a 'git push')"
none q8c "$(pre own feat/a 'git push origin --delete feat/old')"
none q8d "$(pre own dev 'git push origin --tags')"
none q8e "$(pre own dev 'git push origin feat/a')"
none q8f "$(pre own feat/a 'git push -o ci.skip origin feat/a')"
# dev を初めて作って push するのは止めない
g -C "$own" update-ref -d refs/remotes/origin/dev
none q9 "$(pre own dev 'git push -u origin dev')"
# 統合ブランチがないリポジトリ・claude-rules・他人のリポジトリでは止めない
none q10a "$(pre own-nodev main 'git push origin main')"
none q10b "$(pre rules main 'git push origin main')"
none q10c "$(pre other dev 'git push origin feat/a:dev')"
# master も main と同じに扱う
mkrepo own-master https://github.com/NaoyaTAKIMOTO/m dev
g -C "$work/own-master" branch -m main master
deny q11a direct-commit "$(pre own-master master 'git commit -m x')"
deny q11b direct-push "$(pre own-master dev 'git push origin dev:master')"
deny q11c force-push "$(pre own-master master 'git push --force-with-lease')"

# --- 目標の木(docs/goals.md)と計画書の形 ---
warn() { # $1=試験名 $2=印 $3=出力。止めずに知らせる
  case "$3" in
    *'"permissionDecision"'*) echo "NG($1): 止めている: $3"; fail=1 ;;
    *'"additionalContext"'*"[$2]"*) ;;
    *) echo "NG($1): [$2] を知らせていない: $3"; fail=1 ;;
  esac
}
today=$(date +%Y-%m-%d)
goals_md() { # $1=放置されていない難所の日付
  cat <<EOF
# 目標の木

## G1 大目的: 試しの製品を、使う人の手に届ける
- 測り方: 4週後に、毎週使う人が10人いる
- 難所:
  - G1-H1: 値段が決まらない (最終更新 2020-01-01)
  - G1-H2: 実機がない (最終更新 $1)
- 優先の順: 速さより確実さを優先する
- 中目的の候補:
  - G1-A: 先に売る / G1-H1 / 2週
  - G1-B: 先に作る / G1-H2 / 4週
  - 選んだもの: G1-A。B を選ばない理由: 実機が届くまで動けない
EOF
}
mkrepo goals https://github.com/NaoyaTAKIMOTO/g.git dev feat/a
gd="$work/goals"
mkdir -p "$gd/docs/plans" && goals_md "$today" > "$gd/docs/goals.md"
printf '# 古い計画\n- 目的: 前からある\n' > "$gd/docs/plans/2020-01-01-old.md"
g -C "$gd" add docs && g -C "$gd" commit -qm goals && g -C "$gd" checkout -q feat/a && g -C "$gd" merge -q main
plan() { printf '# 計画\n%s\n' "$2" > "$gd/docs/plans/$1"; }
reset_goals() { g -C "$gd" reset -q --hard && g -C "$gd" clean -qfd; }
plan 2026-12-14-new.md '- 指す枝: G1-H1(値段を決める)'
g -C "$gd" add docs/plans
none k1 "$(pre goals feat/a 'git commit -m plan')"
reset_goals
plan 2026-12-14-new.md '- 大目的: 計画ごとに書き直した目的'
g -C "$gd" add docs/plans
out=$(pre goals feat/a 'git commit -m plan'); deny k2 goals-plan "$out"; has k2b "2026-12-14-new.md" "$out"
reset_goals
# goals.md にない枝や、根(G1)だけを指しても通さない
plan 2026-12-14-new.md '- 指す枝: G9-H9'
g -C "$gd" add docs/plans
deny k3 goals-plan "$(pre goals feat/a 'git commit -m plan')"
reset_goals
plan 2026-12-14-new.md '- 指す枝: G1'
g -C "$gd" add docs/plans
deny k3b goals-plan "$(pre goals feat/a 'git commit -m plan')"
reset_goals
# 中目的の候補(G1-A)を指してもよい。日本語の文に続けて書いてもよい
plan 2026-12-14-new.md '- この計画はG1-Aを進める'
g -C "$gd" add docs/plans
none k4 "$(pre goals feat/a 'git commit -m plan')"
reset_goals
# 同じコマンドの前段の add も見る
plan 2026-12-14-new.md '- 枝なし'
deny k5 goals-plan "$(pre goals feat/a 'git add docs/plans/2026-12-14-new.md && git commit -m plan')"
deny k5b goals-plan "$(pre goals feat/a 'git add -A && git commit -m plan')"
deny k5c goals-plan "$(pre goals feat/a 'cd docs && git add plans/2026-12-14-new.md && git commit -m plan')"
reset_goals
# 既存の計画書は止めずに知らせる
printf -- '- 追記\n' >> "$gd/docs/plans/2020-01-01-old.md"
warn k6 goals-plan-old "$(pre goals feat/a 'git commit -am plan')"
reset_goals
# 計画書の外のファイルは見ない
echo y > "$gd/f.txt" && g -C "$gd" add f.txt
none k7 "$(pre goals feat/a 'git commit -m x')"
reset_goals
# 計画書が1本もなく goals.md もないリポジトリでは、最初の計画書を止める(先に目標の木を作らせる)
mkdir -p "$own/docs/plans" && plan_own="$own/docs/plans/2026-12-14-x.md" && printf '# 計画\n' > "$plan_own"
g -C "$own" add docs
out=$(pre own feat/a 'git commit -m plan'); deny k12 goals-first "$out"; has k12b "docs/goals.md" "$out"
g -C "$own" reset -q
deny k12c goals-first "$(pre own feat/a 'git add -A && git commit -m plan')"
# 計画書がすでにあるのに goals.md がないリポジトリでは止めず、作るように知らせる
g -C "$own" add docs && g -C "$own" commit -qm plan
printf '# 計画2\n' > "$own/docs/plans/2026-12-15-y.md" && g -C "$own" add docs
warn k8 goals-missing "$(pre own feat/a 'git commit -m plan')"
g -C "$own" reset -q && rm -f "$own/docs/plans/2026-12-15-y.md"
# 既存の計画書に手を入れるだけなら知らせない
echo '- 追記' >> "$plan_own"
none k8b "$(pre own feat/a 'git commit -am plan')"
g -C "$own" reset -q --hard HEAD~1
# 書式を満たさない goals.md はコミットさせない。満たすなら通す
goals_md "$today" | sed 's/^- 測り方: .*/- 測り方: 未定/' > "$gd/docs/goals.md" && g -C "$gd" add docs
out=$(pre goals feat/a 'git commit -m goals'); deny k9 goals-format "$out"; has k9b 測り方 "$out"
reset_goals
goals_md 2026-12-01 > "$gd/docs/goals.md" && g -C "$gd" add docs
none k10 "$(pre goals feat/a 'git commit -m goals')"
reset_goals
# 他人のリポジトリでは見ない
mkdir -p "$work/other/docs/plans" && printf '# 計画\n' > "$work/other/docs/plans/2026-12-14-x.md"
g -C "$work/other" add docs
none k11 "$(pre other feat/a 'git commit -m plan')"
g -C "$work/other" reset -q && rm -rf "$work/other/docs"

# --- SessionStart / UserPromptSubmit ---
pyabs=$(command -v "$PY")
mkdir -p "$work/home-nomq" "$work/home-mq/.local/bin"
printf '#!/bin/sh\n' > "$work/home-mq/.local/bin/mq" && chmod +x "$work/home-mq/.local/bin/mq"
ss() { # $1=HOME $2=cwd
  "$pyabs" -c 'import json,sys; print(json.dumps({"hook_event_name":"SessionStart","source":"startup","cwd":sys.argv[1]}))' "$2" \
    | HOME="$1" PATH=/usr/bin:/bin "$pyabs" hooks/session_start.py
}
up() { # $1=prompt
  "$pyabs" -c 'import json,sys; print(json.dumps({"hook_event_name":"UserPromptSubmit","cwd":"/","prompt":sys.argv[1]}))' "$1" \
    | "$pyabs" hooks/prompt_submit.py
}
out=$(ss "$work/home-nomq" "$own"); has s1a 共通ルールの対象 "$out"; has s1b "統合ブランチは dev" "$out"
has s2 "統合ブランチは develop(ルールの dev はこれを指す)" "$(ss "$work/home-nomq" "$work/own-develop")"
has s3 "統合ブランチ(dev / develop)はまだない" "$(ss "$work/home-nomq" "$work/own-nodev")"
none s4 "$(ss "$work/home-nomq" "$work/other")"
has s5 "--timeout 7000" "$(ss "$work/home-mq" "$work/other")"
# 確認ページの決まりは、setup 済み(.base-url がある)の Mac の自分のリポジトリでだけ渡す
mkdir -p "$work/home-rp/review-pages" && echo https://h.ts.net:8447 > "$work/home-rp/review-pages/.base-url"
unset CLAUDE_RULES_REVIEW_PAGE
case "$(ss "$work/home-rp" "$own")" in *review-page*) echo "NG: 確認ページが既定で有効"; fail=1 ;; esac
export CLAUDE_RULES_REVIEW_PAGE=1
has v1 "review-page publish" "$(ss "$work/home-rp" "$own")"
none v2 "$(ss "$work/home-rp" "$work/other")"
case "$(ss "$work/home-nomq" "$own")" in *review-page*) echo "NG(v3): setup 前なのに渡した"; fail=1 ;; esac
has u1 指示文そのもの "$(up '[定期実行] 依存を更新する')"
has u2 指示文そのもの "$(up '  [定期実行] x')"
none u3 "$(up '今日は [定期実行] の話')"
# 渡す文面に、先頭の文字列だけで判定していることを添える(I8)
has u4 "先頭の文字列だけ" "$(up '[定期実行] x')"
# 自動で進めてよいものが「進める」の行のすぐ下にある(「無視する」の下にぶら下がると意味が逆になる)
grep -A2 -F '次の承認を待たずに進める' rules/scheduled.md | tr -d '\n' | grep -q '進める  - 計画の合意  - dev / main へのマージの承認' \
  || { echo "NG(u8): 自動で進めてよいものが「進める」の下にない"; fail=1; }
# 止める理由文だけで書式の場所がわかる(ほかのリポジトリで働くので、絶対パスで示す)
[ "$(grep -c 'rules/goals.md' rules/guards.md)" = "$(grep -c '~/claude-rules/rules/goals.md' rules/guards.md)" ] \
  || { echo "NG(r1): guards.md の rules/goals.md が絶対パスでない"; fail=1; }
# 圧縮(compact)のあとも、定期実行のセッションには渡し直す(I9)
export TMPDIR="$work/tmp"; mkdir -p "$TMPDIR"
sid() { # $1=session_id $2=hook $3=source か prompt
  if [ "$2" = up ]; then
    "$pyabs" -c 'import json,sys; print(json.dumps({"session_id":sys.argv[1],"cwd":"/","prompt":sys.argv[2]}))' "$1" "$3" | "$pyabs" hooks/prompt_submit.py
  else
    "$pyabs" -c 'import json,sys; print(json.dumps({"session_id":sys.argv[1],"cwd":"/","source":sys.argv[2]}))' "$1" "$3" \
      | HOME="$work/home-nomq" PATH=/usr/bin:/bin "$pyabs" hooks/session_start.py
  fi
}
sid S1 up '[定期実行] 依存を更新する' > /dev/null
has u5 指示文そのもの "$(sid S1 ss compact)"
none u6 "$(sid S2 ss compact)"
none u7 "$(sid S1 ss startup)"
# 最終更新から 14 日を超えた難所を、セッションの始めに示す
out=$(ss "$work/home-nomq" "$gd"); has n1a 放置された難所 "$out"; has n1b "G1-H1: 値段が決まらない" "$out"
case "$out" in *G1-H2*) echo "NG(n2): 放置されていない難所も示した: $out"; fail=1 ;; esac
ago() { "$PY" -c 'import datetime,sys; print(datetime.date.today()-datetime.timedelta(days=int(sys.argv[1])))' "$1"; }
goals_md "$(ago 14)" | sed 's/2020-01-01/'"$today"'/' > "$gd/docs/goals.md"
case "$(ss "$work/home-nomq" "$gd")" in *放置*) echo "NG(n3): 14日ちょうどで示した"; fail=1 ;; esac
goals_md "$(ago 15)" | sed 's/2020-01-01/'"$today"'/' > "$gd/docs/goals.md"
has n3b "G1-H2: 実機がない" "$(ss "$work/home-nomq" "$gd")"
goals_md "$today" | sed 's/2020-01-01/'"$today"'/' > "$gd/docs/goals.md"
case "$(ss "$work/home-nomq" "$gd")" in *放置*) echo "NG(n4): 今日の日付なのに示した"; fail=1 ;; esac
echo 'こわれた goals.md' > "$gd/docs/goals.md"
has n5 共通ルールの対象 "$(ss "$work/home-nomq" "$gd")"
reset_goals

# --- PostToolUse(コンテキストの使用量を見て引き継ぎを促す) ---
unset CLAUDE_CODE_AUTO_COMPACT_WINDOW
mktr() { # $1=ファイル $2=本筋の使用量 $3=サイドチェーンの使用量(0なら書かない) $4=モデル名
  "$pyabs" - "$@" <<'PY'
import json, sys
path, main, side, model = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), sys.argv[4]
def a(n, sidechain):
    return {"type": "assistant", "isSidechain": sidechain, "message": {"model": model, "usage": {
        "input_tokens": 2, "cache_creation_input_tokens": 1000,
        "cache_read_input_tokens": n - 1002, "output_tokens": 50}}}
with open(path, "w") as f:
    for e in ({"type": "user", "message": {"content": "x"}}, a(main, False)):
        f.write(json.dumps(e) + "\n")
    if side:
        f.write(json.dumps(a(side, True)) + "\n")
PY
}
cw() { # $1=session_id $2=transcript $3=cwd $4=agent_id(省略可)
  "$pyabs" -c 'import json,sys
e={"hook_event_name":"PostToolUse","session_id":sys.argv[1],"transcript_path":sys.argv[2],"cwd":sys.argv[3],"tool_name":"Bash"}
if sys.argv[4]: e["agent_id"]=sys.argv[4]
print(json.dumps(e))' "$1" "$2" "$3" "${4:-}" | HOME="${CW_HOME:-$work/home-nomq}" "$pyabs" hooks/context_watch.py
}
tr="$work/tr"; mkdir -p "$tr"
mktr "$tr/high.jsonl" 170000 0 claude-opus-5-5
mktr "$tr/mid.jsonl" 150000 0 claude-opus-5-5
mktr "$tr/low.jsonl" 100000 0 claude-opus-5-5
mktr "$tr/side.jsonl" 100000 190000 claude-opus-5-5
mktr "$tr/1m.jsonl" 170000 0 'claude-opus-5-5[1m]'
unset CLAUDE_RULES_SESSION_HINTS
none default-handoff "$(cw C0 "$tr/high.jsonl" "$own")"
export CLAUDE_RULES_SESSION_HINTS=1
out=$(cw C1 "$tr/high.jsonl" "$own"); has c1a 引き継ぎ資料 "$out"; has c1b "/own/docs/handoff/YYYY" "$out"
has c1c '"hookEventName": "PostToolUse"' "$out"; has c1d 85% "$out"
# しきい値は 80%。75% では知らせない
none c1e "$(cw C1E "$tr/mid.jsonl" "$own")"
none c2 "$(cw C2 "$tr/low.jsonl" "$own")"
none c3 "$(cw C1 "$tr/high.jsonl" "$own")"
none c4 "$(cw C4 "$tr/high.jsonl" "$own" agent-1)"
none c5 "$(cw C5 "$tr/side.jsonl" "$own")"
none c6 "$(cw C6 "$tr/1m.jsonl" "$own")"
none c7 "$(CLAUDE_CODE_AUTO_COMPACT_WINDOW=400k cw C7 "$tr/high.jsonl" "$own")"
has c8 引き継ぎ資料 "$(CLAUDE_CODE_AUTO_COMPACT_WINDOW=120000 cw C8 "$tr/low.jsonl" "$own")"
# 渡す文面には両方の置き場所が書いてあるので、「置き場所:」の行で確かめる
out=$(cw C9 "$tr/high.jsonl" "$work/other"); has c9 "置き場所: ~/.claude/handoffs/" "$out"
out=$(cw C10 "$tr/none.jsonl" "$own"); code=$?
none c10 "$out"; [ "$code" = 0 ] || { echo "NG(c10): 終了コード $code"; fail=1; }
# 印のあるセッションが圧縮から戻ったら渡し直す
out=$(sid C1 ss compact); has c11 引き継ぎ資料 "$out"; has c11b 80% "$out"
none c12 "$(sid C2 ss compact)"
# 窓の大きさは settings の autoCompactWindow から読む(modelSettings が優先。後の settings ほど優先。環境変数が最優先)
mkst() { mkdir -p "$(dirname "$1")" && printf '%s' "$2" > "$1"; }
mkst "$work/hw/.claude/settings.json" '{"autoCompactWindow": 400000}'
mkst "$work/hm/.claude/settings.json" '{"autoCompactWindow": 200000, "modelSettings": {"claude-opus-5-5": {"autoCompactWindow": 1000000}}}'
mkst "$work/ha/.claude/settings.json" '{"autoCompactWindow": 400000, "modelSettings": {"claude-opus-5-5": {"autoCompactWindow": "auto"}}}'
mkst "$work/hs/.claude/settings.json" '{"autoCompactWindow": 130000}'
mkst "$work/proj/.claude/settings.local.json" '{"autoCompactWindow": 180000}'
mktr "$tr/300k.jsonl" 300000 0 claude-opus-5-5
mktr "$tr/330k.jsonl" 330000 0 claude-opus-5-5
none c13 "$(CW_HOME="$work/hw" cw C13 "$tr/high.jsonl" "$own")"
none c14a "$(CW_HOME="$work/hw" cw C14A "$tr/300k.jsonl" "$own")"
has c14b 82% "$(CW_HOME="$work/hw" cw C14 "$tr/330k.jsonl" "$own")"
none c15 "$(CW_HOME="$work/hm" cw C15 "$tr/high.jsonl" "$own")"
none c16 "$(CW_HOME="$work/ha" cw C16 "$tr/high.jsonl" "$own")"
none c17a "$(CW_HOME="$work/hw" cw C17 "$tr/low.jsonl" "$work/proj")"
has c17b 引き継ぎ資料 "$(CW_HOME="$work/hw" cw C17 "$tr/high.jsonl" "$work/proj")"
none c18 "$(CLAUDE_CODE_AUTO_COMPACT_WINDOW=1m CW_HOME="$work/hs" cw C18 "$tr/high.jsonl" "$own")"

# 新しいセッションを起動したら、名前の決まり(rules/session-name.md)を渡す。引き継ぎでなく、目的を分けたときも
lc() { # $1=session_id $2=コマンド
  "$pyabs" -c 'import json,sys
print(json.dumps({"hook_event_name":"PostToolUse","session_id":sys.argv[1],"transcript_path":"","cwd":sys.argv[3],"tool_name":"Bash","tool_input":{"command":sys.argv[2]}}))' "$1" "$2" "$own" | HOME="$work/home-nomq" "$pyabs" hooks/context_watch.py
}
out=$(lc L1 'orca agent launch --agent claude --prompt "続き" --json'); has l1a シリーズ名 "$out"; has l1b "orca chat rename" "$out"
has l1c '"hookEventName": "PostToolUse"' "$out"
has l2 シリーズ名 "$(lc L2 'cd x && /Applications/Orca.app/Contents/Resources/bin/orca worktree create --name デモ --agent claude --prompt "$(cat h.md)"')"
# 同じセッションで2回起動しても、そのたびに渡す
has l3 シリーズ名 "$(lc L1 'orca agent launch --agent codex --json')"
none l4 "$(lc L4 'orca agent list --json')"
none l5 "$(lc L5 'orca worktree create --name x --base-branch dev')"
none l6 "$(lc L6 'orca agent launch --help')"
# コマンドとして動かしたときだけ。文字列や検索の中に現れただけでは渡さない
none l8 "$(lc L8 'grep -n "orca agent launch" README.md')"
none l9 "$(lc L9 "echo 'orca worktree create --name x --agent claude'")"
none l11 "$(lc L11 'git commit -m "原因: \`orca worktree create --agent claude\` で起動 (orca agent launch も)"')"
has l10 シリーズ名 "$(lc L10 'id=$(orca agent launch --agent claude --json)')"
# 引き継ぎで渡す文面にも、名前の決まりが入る
has l7 "orca chat rename" "$(cw L7 "$tr/high.jsonl" "$own")"

[ "$fail" -eq 0 ] && echo OK
exit "$fail"
