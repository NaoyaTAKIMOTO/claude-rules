#!/usr/bin/env bash
# 新しいモデルを初めて使ったときに、ルールの見直しを提案させる hook(hooks/context_watch.py)の試験。
set -u
cd "$(dirname "$0")"
PY=$(command -v "${HOOK_PYTHON:-python3}")
fail=0
work=$(mktemp -d) || exit 1
trap 'rm -rf -- "${work:?}"' EXIT
mkdir -p "$work/home" "$work/tmp" "$work/repo"
export HOME="$work/home" TMPDIR="$work/tmp"
unset CLAUDE_CODE_AUTO_COMPACT_WINDOW
list="$work/reviewed.md"; export CLAUDE_RULES_REVIEWED="$list"
printf '# 見直し済みのモデル\n\n説明に claude-opus-9-9 と書いても数えない\n- claude-opus-5-5: 2026-12-04 作ったときのモデル\n' > "$list"

n=0
hook() { # $1=モデル(入力。空ならなし) $2=transcript(空ならなし) $3=agent_id $4=session_id
  n=$((n + 1))
  "$PY" -c 'import json,sys
e={"hook_event_name":"PostToolUse","session_id":sys.argv[4],"transcript_path":sys.argv[2],"cwd":sys.argv[5],"tool_name":"Read"}
if sys.argv[1]: e["model"]=sys.argv[1]
if sys.argv[3]: e["agent_id"]=sys.argv[3]
print(json.dumps(e))' "$1" "${2:-}" "${3:-}" "${4:-S$n}" "$work/repo" | "$PY" hooks/context_watch.py
}
mktr() { # $1=ファイル $2=使用量 $3=モデル
  "$PY" -c 'import json,sys; print(json.dumps({"type":"assistant","message":{"model":sys.argv[2],"usage":{"input_tokens":int(sys.argv[1])}}}))' "$2" "$3" > "$work/$1"
  echo "$work/$1"
}
seen="$HOME/.claude/claude-rules-models.jsonl"
fresh() { rm -rf "$work/tmp" "$HOME/.claude"; mkdir "$work/tmp"; }  # まだ知らせていない状態にする
bad() { echo "NG($1): $2"; fail=1; }
has() { case "$3" in *"$2"*) ;; *) bad "$1" "「$2」がない: $3" ;; esac; }
none() { [ -z "$2" ] || bad "$1" "出力がある: $2"; }

# 一覧にないモデルで知らせる。手順の場所と、今の作業を止めないことも伝える
unset CLAUDE_RULES_SESSION_HINTS
if [ -n "$(hook claude-opus-5-6)" ]; then echo "NG: 既定でモデル見直しを提案"; fail=1; fi
export CLAUDE_RULES_SESSION_HINTS=1
o=$(hook claude-opus-5-6); has m1 claude-opus-5-6 "$o"; has m1b rules/model-review.md "$o"; has m1c 止めず "$o"
has m1d '"hookEventName": "PostToolUse"' "$o"
# 同じ日の2回目は、別のセッションでも知らせない。別のモデルなら知らせる
none m2 "$(hook claude-opus-5-6)"
has m3 claude-sonnet-5-6 "$(hook claude-sonnet-5-6)"
fresh; has m4 claude-opus-5-6 "$(hook claude-opus-5-6)"
# 一覧にあれば知らせない。末尾の印や日付は外して比べる
none m5 "$(hook claude-opus-5-5)"; none m5b "$(hook 'claude-opus-5-5[1m]')"; none m5c "$(hook claude-opus-5-5-20261104)"
fresh; has m6 '新しいモデル(claude-opus-5-6)' "$(hook 'claude-opus-5-6[1m]')"; none m6b "$(hook claude-opus-5-6-20261201)"
# 前方だけが同じ名前を取り違えない。説明の中の名前は数えない
fresh; has m7 claude-opus-5 "$(hook claude-opus-5)"; has m7b claude-opus-5-51 "$(hook claude-opus-5-51)"; has m7c claude-opus-9-9 "$(hook claude-opus-9-9)"
# Haiku・サブエージェント・Claude でない名前・モデル名なしでは何もしない
fresh; none m8 "$(hook claude-haiku-5-5)"; none m9 "$(hook claude-opus-5-6 '' agent1)"
none m10 "$(hook '<synthetic>')"; none m11 "$(hook '')"
# 入力にモデル名がなければ transcript から読む
has m12 claude-opus-5-6 "$(hook '' "$(mktr a.jsonl 1000 claude-opus-5-6)")"
# 引き継ぎの知らせと重なっても、両方が届く。引き継ぎを渡したあとのセッションでも知らせる
fresh; o=$(hook claude-opus-5-6 "$(mktr b.jsonl 190000 claude-opus-5-6)" '' H1); has m13 引き継ぎ資料 "$o"; has m13b rules/model-review.md "$o"
[ "$(printf '%s\n' "$o" | "$PY" -c 'import json,sys; print(len([json.loads(l) for l in sys.stdin]))' 2>&1)" = 1 ] || bad m13c "JSON が1つでない"
has m14 claude-fable-5-2 "$(hook claude-fable-5-2 "$work/b.jsonl" '' H1)"
# 定期実行では知らせない(見る人がいない)。その日の分も使わない
fresh; mkdir -p "$work/tmp/claude-rules-scheduled"; : > "$work/tmp/claude-rules-scheduled/T1"
none m15 "$(hook claude-opus-5-6 '' '' T1)"; has m15b claude-opus-5-6 "$(hook claude-opus-5-6 '' '' T2)"
# 一覧が読めないときは何もしない
fresh; none m16 "$(CLAUDE_RULES_REVIEWED="$work/nothing" hook claude-opus-5-6)"
# 初めて使った日が残る。日が変われば、もう一度知らせる
fresh; mkdir -p "$HOME/.claude"; echo '{"date": "2020-01-01", "model": "claude-opus-5-6"}' > "$seen"
has m18 2020-01-01 "$(hook claude-opus-5-6)"; none m18b "$(hook claude-opus-5-6)"
[ "$(wc -l < "$seen" | tr -d ' ')" = 2 ] || bad m18c "記録が2行でない: $(cat "$seen")"
# 記録できないときは、毎回知らせることになるので知らせない。壊れた行は読み飛ばす
fresh; echo x > "$HOME/.claude"; none m19 "$(hook claude-opus-5-6)"; rm "$HOME/.claude"
mkdir -p "$HOME/.claude"; echo 壊れた行 > "$seen"; has m20 claude-opus-5-6 "$(hook claude-opus-5-6)"
# 本物の一覧が読める形になっている
unset CLAUDE_RULES_REVIEWED; fresh; none m17 "$(hook claude-opus-5-5)"; has m17b claude-opus-0-0 "$(hook claude-opus-0-0)"

[ "$fail" -eq 0 ] && echo OK
exit "$fail"
