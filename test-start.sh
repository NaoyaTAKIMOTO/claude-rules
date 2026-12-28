#!/usr/bin/env bash
# 着手の条件(rules/start.md)の試験。bin/check-start と、コミット・PR・セッション開始の hook を確かめる。
set -u
cd "$(dirname "$0")"
here=$PWD
PY=$(command -v "${HOOK_PYTHON:-python3}")
fail=0
work=$(mktemp -d) || exit 1
trap 'rm -rf -- "${work:?}"' EXIT
env_for() { # 節ごとに別の置き場所を使う
work="$work/$1"; mkdir -p "$work/home" "$work/bin"
export HOME="$work/home"  # 記録(~/.claude/claude-rules-gate.jsonl)を本物に書かない
export CLAUDE_RULES_GATE_SINCE=2026-01-01
unset CLAUDE_RULES_GATE_LOG
log="$HOME/.claude/claude-rules-gate.jsonl"
# gh の代わり。PR 番号が 9 なら調べられなかったことにし、ほかは $work/head の中身を head とする
cat > "$work/bin/gh" <<EOF
#!/bin/sh
case "\$*" in *" 9 "*) exit 1 ;; *" 8 "*) exec sleep 12 ;; esac
cat "$work/head"
EOF
chmod +x "$work/bin/gh"; export PATH="$work/bin:$PATH"
g() { git -c user.name=t -c user.email=t@example.com "$@"; }
}
sec() { # $1=ブランチ。条件がそろった節
  cat <<EOF
## 着手の条件: $1
- 目的: 待ち時間を減らす
- 本筋: 質問を送る → 返事の最初の一文が画面に出る
- 先行事例: 先に一部を返す方式を採る https://example.com/streaming
- 評価指標: 返事が始まるまでの秒数を e2e で測る
- 今の値: 未計測
- 合格ライン: 中央値 1.0 秒以下
- やめる条件: 2週間で 1.5 秒を切れない
- 合意: 2027-01-05

EOF
}
mk() { # $1=リポジトリ名 $2=origin $3=ブランチ $4=コードのコミットの数。$r にパスを入れる
  r="$work/$1"; g init -q -b main "$r"; echo x > "$r/f.txt"; mkdir -p "$r/docs/plans"; echo 前からある > "$r/docs/plans/old.md"; g -C "$r" add .; g -C "$r" commit -qm init
  [ -n "$2" ] && g -C "$r" remote add origin "$2"
  [ "${5:-dev}" = none ] || g -C "$r" branch "${5:-dev}"
  g -C "$r" checkout -qb "$3"; code "$4"
}
own() { n=$((${n:-0} + 1)); mk "own$n" https://github.com/NaoyaTAKIMOTO/x "$1" "$2" "${3:-dev}"; }
code() { local i; for ((i = 1; i <= $1; i++)); do echo "$i$RANDOM" >> "$r/m$i.py"; g -C "$r" add .; g -C "$r" commit -qm "c$i"; done; }
plan() { mkdir -p "$r/${2:-docs/plans}"; cat > "$r/${2:-docs/plans}/${1:-p.md}"; }
keep() { g -C "$r" add .; g -C "$r" commit -qm "${1:-docs}"; }
stage() { echo "$RANDOM" >> "$r/new.py"; g -C "$r" add new.py; }
hook() { # $1=コマンド $2=cwd
  "$PY" -c 'import json,sys; print(json.dumps({"tool_name":"Bash","cwd":sys.argv[1],"tool_input":{"command":sys.argv[2]}}))' "${2:-$r}" "$1" | "$PY" hooks/pretool_bash.py
}
bad() { echo "NG($1): $2"; fail=1; }
deny() { case "$3" in *'"permissionDecision": "deny"'*"[$2]"*) ;; *) bad "$1" "[$2] で止めていない: $3" ;; esac; }
warn() { case "$3" in *'"permissionDecision"'*) bad "$1" "止めている: $3" ;; *"[$2]"*) ;; *) bad "$1" "[$2] を知らせていない: $3" ;; esac; }
pass() { hasnt "$1" permissionDecision "$2"; hasnt "$1" "[start" "$2"; }  # 着手の条件では止めも知らせもしない
none() { [ -z "$2" ] || bad "$1" "出力がある: $2"; }
has() { case "$3" in *"$2"*) ;; *) bad "$1" "「$2」がない: $3" ;; esac; }
hasnt() { case "$3" in *"$2"*) bad "$1" "「$2」がある: $3" ;; esac; }

res() { sec "$1" | sed '/^$/d'; echo "- 結果: $2"; }

# --- 書式(bin/check-start) ---
t_format() {
cs() { "$PY" "$here/bin/check-start" "$@" 2>&1; }
f="$work/p.md"
ok() { local o; o=$(cs "$f"); [ "$?" = 0 ] || bad "$1" "通らない: $o"; }
ng() { local o; if o=$(cs "$f"); then bad "$1" "通ってしまう: $o"; else has "$1" "$2" "$o"; fi; }
ed() { sec feat/a | sed -e "$1" > "$f"; }
ed ''; ok a1
for k in 目的 本筋 先行事例 評価指標 今の値 合格ライン やめる条件 合意; do ed "/^- $k:/d"; ng "a2-$k" "$k"; done
for v in 未定 特になし TBD; do ed "s/^- 合格ライン:.*/- 合格ライン: $v/"; ng "a3-$v" 合格ライン; done
for v in テストが通る '単体・結合テストと e2e がすべて通る' 'CI が緑'; do ed "s/^- 合格ライン:.*/- 合格ライン: $v/"; ng "a4-$v" 合格ライン; done
ed 's/^- 合格ライン:.*/- 合格ライン: e2e 20件がすべて通り、誤検出が 0 件/'; ok a5
ed 's/^- 合意:.*/- 合意: 済み/'; ng a6 合意
ed 's/^- 合意:.*/- 合意: 自動(定期実行)/'; ok a7
# 本筋は中身が要る。下の行に分けて書いてもよい
for v in '' 未定 特になし; do ed "s/^- 本筋:.*/- 本筋: $v/"; ng "a7e-$v" 本筋; done
sec feat/a | awk '/^- 本筋/{print "- 本筋:\n  - 送る → 出る\n  - あとで足す異常系: 通信が切れたとき";next}1' > "$f"; ok a7f
# 欄を足した日までに合意した条件には求めない。次の日からの合意と、合意がないものには求める
ed '/^- 本筋/d; s/^- 合意:.*/- 合意: 2026-12-28/'; ok a7g
ed '/^- 本筋/d; s/^- 合意:.*/- 合意: 2026-12-29/'; ng a7h 本筋
ed '/^- 本筋/d; s/^- 合意:.*/- 合意: 2026-12-28。2027-01-05 に合意し直し/'; ng a7i 本筋
ed '/^- 本筋/d; s/^- 合意:.*/- 合意: 自動(定期実行)/'; ng a7j 本筋
ed 's/^- 本筋:.*/- 本筋: 未定/; s/^- 合意:.*/- 合意: 2026-12-28/'; ng a7k 本筋
# 先行事例は出典(URL)が要る。見つからなければ、調べた範囲を書く
ed 's/^- 先行事例:.*/- 先行事例: 調べた/'; ng a7b 出典
ed 's/^- 先行事例:.*/- 先行事例: 見つからなかった/'; ng a7c 調べた範囲
ed 's/^- 先行事例:.*/- 先行事例: 見つからなかった(調べた範囲: 公式の文書と GitHub)/'; ok a7d
# 値を下の行(箇条書き・表)に書いてもよい
sec feat/a | awk '/合格ライン/{print "- 合格ライン:\n  - 中央値 1.0 秒以下";next}1' > "$f"; ok a8
sec feat/a | awk '/合格ライン/{print "- 合格ライン:\n";next}1' > "$f"; ng a9 合格ライン
# 実験は仮説と比較対象をそろえる
{ sec feat/a | sed '/^$/d'; echo '- 仮説: 先に送れば速い'; } > "$f"; ng a10 比較対象
{ sec feat/a | sed '/^$/d'; printf -- '- 仮説: 先に送れば速い\n- 比較対象: 今の dev\n'; } > "$f"; ok a11
# 例外は、理由と承認の日付があるときだけ
printf '## 着手の条件: feat/a\n- 例外: 締め切りが今日(承認 2026-12-28)\n' > "$f"; ok a12
printf '## 着手の条件: feat/a\n- 例外: 締め切りが今日\n' > "$f"; ng a13 例外
printf '## 着手の条件: feat/a\n- 例外: (承認 2026-12-28)\n' > "$f"; ng a14 例外
# 囲みの中の見本は読まない。節がなければ NG
{ echo '```'; sec feat/a; echo '```'; } > "$f"; ng a15 節
echo '# 計画' > "$f"; ng a16 節
{ sec feat/a; sec feat/b | sed '/合格ライン/d'; } > "$f"; ng a17 feat/b
}

# --- コミット ---
t_commit() {
own feat/a 0; stage; warn b1 start-missing "$(hook 'git commit -m x')"
own feat/a 1; stage; warn b2 start-missing "$(hook 'git commit -m x')"
own feat/a 2; stage; o=$(hook 'git commit -m x'); deny b3 start-gate "$o"; has b3b 合格ライン "$o"; has b3c feat/a "$o"
sec feat/a | plan; keep; stage; none b4 "$(hook 'git commit -m x')"
# 計画書を同じコミットに入れてもよい。git に入れていない計画書は数えない
own feat/a 2; stage; sec feat/a | plan; deny b5 start-gate "$(hook 'git commit -m x')"
pass b6 "$(hook 'git add docs && git commit -m x')"
# 足りない項目だけを示す
own feat/a 2; sec feat/a | sed '/やめる条件/d' | plan; keep; stage; o=$(hook 'git commit -m x'); deny b7 start-gate "$o"; has b7b やめる条件 "$o"; hasnt b7c '- 合意' "$o"
own feat/a 2; sec feat/a | sed '/^- 本筋/d' | plan; keep; stage; o=$(hook 'git commit -m x'); deny b7d start-gate "$o"; has b7e 本筋 "$o"
# 別の feat の節では通らない。1つの計画書に2つあっても取り違えない
own feat/a 2; sec feat/b | plan; keep; stage; deny b8 start-gate "$(hook 'git commit -m x')"
own feat/a 2; { sec feat/b; sec feat/a | sed '/合格ライン/d'; } | plan; keep; stage; deny b9 start-gate "$(hook 'git commit -m x')"
own feat/a 2; { sec feat/b | sed '/合格ライン/d'; sec '`feat/a`'; } | plan; keep; stage; none b10 "$(hook 'git commit -m x')"
# ほかの置き場所の計画書
own feat/a 2; sec feat/a | plan p.md docs/implementation-plans; keep; stage; none b11 "$(hook 'git commit -m x')"
# 文書と試験だけのコミットは数えず、止めない
own feat/a 0; for i in 1 2 3 4; do echo "$i" >> "$r/README.md"; echo "$i" >> "$r/test_x.py"; keep; done
echo z >> "$r/README.md"; g -C "$r" add .; none b12 "$(hook 'git commit -m x')"; g -C "$r" reset -q --hard
stage; warn b13 start-missing "$(hook 'git commit -m x')"
own feat/a 5; echo z >> "$r/README.md"; g -C "$r" add .; none b14 "$(hook 'git commit -m x')"
}

# --- 対象と数え方 ---
t_scope() {
# 対象のブランチ
for b in claude/x-1 NaoyaTAKIMOTO/y; do own "$b" 2; stage; deny "b15-$b" start-gate "$(hook 'git commit -m x')"; done
for b in fix/a hotfix/a chore/a docs/a spike/a; do own "$b" 4; stage; none "b16-$b" "$(hook 'git commit -m x')"; done
# 対象外のリポジトリ
mk other https://github.com/other/x feat/a 4; stage; none b17 "$(hook 'git commit -m x')"
mk fork https://github.com/NaoyaTAKIMOTO/x feat/a 4; g -C "$r" remote add upstream https://github.com/other/x; stage; none b18 "$(hook 'git commit -m x')"
mk rules https://github.com/NaoyaTAKIMOTO/claude-rules feat/a 4; stage; none b19 "$(hook 'git commit -m x')"
# リモートも dev もないリポジトリでは main から数える
mk local "" feat/a 2 none; stage; deny b20 start-gate "$(hook 'git commit -m x')"
# 導入より前に始めた feat は知らせるだけ
own feat/a 4; stage; warn b21 start-missing "$(CLAUDE_RULES_GATE_SINCE=2999-01-01 hook 'git commit -m x')"
# 1つのコマンドで続けてコミットしても数える。-a とファイル名の指定も見る
own feat/a 0; for i in 1 2 3; do echo y > "$r/q$i.py"; done
deny b22 start-gate "$(hook 'git add q1.py && git commit -m 1 && git add q2.py && git commit -m 2 && git add q3.py && git commit -m 3')"
warn b23 start-missing "$(hook 'git add q1.py && git commit -m 1 && git add q2.py && git commit -m 2')"
own feat/a 2; echo y >> "$r/m1.py"; deny b24 start-gate "$(hook 'git commit -am x')"
deny b25 start-gate "$(hook 'git commit -m x m1.py')"
none b26 "$(hook 'git commit -m m1.py')"
# amend はコミットを増やさない
own feat/a 2; stage; warn b27 start-missing "$(hook 'git commit --amend --no-edit')"
own feat/a 3; stage; deny b28 start-gate "$(hook 'git commit --amend --no-edit')"
# 日本語の名前の文書はコードと数えない。日本語の名前の計画書も読む
own feat/a 2; echo z > "$r/手順.md"; g -C "$r" add .; none b34 "$(hook 'git commit -m x')"; keep
sec feat/a | plan 2026-12-28-速さ.md; keep; stage; none b35 "$(hook 'git commit -m x')"
sec feat/a | sed 's/1.0/2.0/' | plan 2026-12-28-速さ.md; deny b36 start-moved "$(hook 'git commit -am x')"
# マージの途中のコミットは数えない
own feat/a 3; g -C "$r" checkout -q dev; echo d > "$r/m1.py"; keep; g -C "$r" checkout -q feat/a; g -C "$r" merge -q dev > /dev/null 2>&1; g -C "$r" add .; none b37 "$(hook 'git commit -m merge')"
# 空の引数や、値を続けて書いたオプションでも取りこぼさない
own feat/a 2; echo y >> "$r/m1.py"; deny b38 start-gate "$(hook 'git commit -mfoc m1.py')"; deny b39 start-gate "$(hook 'git commit -a -m x ""')"
# 新しい feat を作ってすぐのコミットは1つ目。別の feat に切り替えたらその feat で見る
own feat/z 0; stage; warn b29 start-missing "$(hook 'git checkout -b feat/new && git commit -m x')"
own feat/a 2; sec feat/a | plan; keep; g -C "$r" checkout -q dev; echo y > "$r/w.py"
none b30 "$(hook 'git checkout feat/a && git add w.py && git commit -m x')"
# dev を取り込んでも、dev のコミットは数えない
own feat/a 1; g -C "$r" checkout -q dev; code 4; g -C "$r" checkout -q feat/a; g -C "$r" merge -q -X ours dev -m merge > /dev/null; stage; warn b31 start-missing "$(hook 'git commit -m x')"
# goals.md があれば、目的は枝を指す
own feat/a 2; mkdir -p "$r/docs"; printf '## G1 大目的: 速くする\n- 難所:\n  - G1-H1: 遅い (最終更新 2026-12-28)\n' > "$r/docs/goals.md"; sec feat/a | plan; keep; stage
o=$(hook 'git commit -m x'); deny b32 start-gate "$o"; has b32b G1-H1 "$o"
sec feat/a | sed 's/^- 目的:.*/- 目的: G1-H1 返事の遅れ/' | plan; keep; stage; none b33 "$(hook 'git commit -m x')"
}

# --- 合意のあとの書き換え ---
t_moved() {
own feat/a 0; sec feat/a | plan; keep
sec feat/a | sed 's/1.0 秒以下/2.0 秒以下/' | plan; o=$(hook 'git commit -am x'); deny c1 start-moved "$o"; has c1b 合格ライン "$o"
mkdir -p "$r/docs"; echo '理由' > "$r/docs/log.md"; pass c2 "$(hook 'git add -A && git commit -m x')"; rm "$r/docs/log.md"
{ sec feat/a | sed '/^$/d'; echo '- 結果: 達成。中央値 0.8 秒'; } | plan; pass c3 "$(hook 'git commit -am x')"
sec feat/a | sed 's/未計測/1.8 秒/' | plan; pass c4 "$(hook 'git commit -am x')"
echo '# 計画' | plan; deny c5 start-moved "$(hook 'git commit -am x')"
own feat/a 0; sec feat/a | sed '/合意/d' | plan; keep; sec feat/a | sed 's/1.0/2.0/' | plan; pass c6 "$(hook 'git commit -am x')"
own feat/a 0; { sec feat/a; sec feat/b; } | plan; keep; { sec feat/a; sec feat/b | sed '/^- 合意/d; s/1.0/2.0/'; } | plan; deny c7 start-moved "$(hook 'git commit -am x')"
}

# --- PR ---
t_pr() {
own feat/a 3; sec feat/a | plan; keep; echo feat/a > "$work/head"
warn d1 start-result-note "$(hook 'gh pr create --base dev --fill')"
deny d2 start-result "$(hook 'gh pr merge 3 --merge')"
deny d2b start-result "$(hook 'gh pr merge --merge')"
res feat/a '達成。中央値 0.8 秒' | plan; keep; none d3 "$(hook 'gh pr create --base dev --fill')"; none d4 "$(hook 'gh pr merge 3 --merge')"
for v in 未定 達成 良かった 測定待ち; do res feat/a "$v" | plan; keep; deny "d5-$v" start-result "$(hook 'gh pr merge 3 --merge')"; done
res feat/a '未達。中央値 1.4 秒' | plan; keep; none d6 "$(hook 'gh pr merge 3 --merge')"
res feat/a '測定待ち 2027-01-11' | plan; keep; none d7 "$(hook 'gh pr merge 3 --merge')"
# 別のブランチにいても、PR の head で見る。origin があればそちらを見る
g -C "$r" checkout -q dev; none d8 "$(hook 'gh pr merge 3 --merge')"
g -C "$r" update-ref refs/remotes/origin/feat/a feat/a~4; deny d9 start-result "$(hook 'gh pr merge 3 --merge')"
# PR を調べられないときは、今のブランチで見て、止めずに知らせる
none d10a "$(hook 'gh pr merge 9 --merge')"; g -C "$r" checkout -q feat/a; res feat/a 未定 | plan; keep
g -C "$r" update-ref -d refs/remotes/origin/feat/a
warn d10 start-result-note "$(hook 'gh pr merge 9 --merge')"
# gh の返事が遅くても、hook の制限時間(10秒)より前に知らせる
t0=$SECONDS; warn d10b start-result-note "$(hook 'gh pr merge 8 --merge')"; [ $((SECONDS - t0)) -lt 9 ] || bad d10c "$((SECONDS - t0)) 秒かかった"
# 小さな feat と、dev から main への PR は見ない。マージの方法の決まりは今までどおり
own feat/a 2; none d11 "$(hook 'gh pr merge 3 --merge')"
echo dev > "$work/head"; none d12 "$(hook 'gh pr merge 3 --merge')"; deny d13 merge-method "$(hook 'gh pr merge 3 --squash')"
# 導入より前の feat は知らせるだけ。例外の承認があれば通る
own feat/a 3; echo feat/a > "$work/head"; warn d14 start-result-note "$(CLAUDE_RULES_GATE_SINCE=2999-01-01 hook 'gh pr merge 3 --merge')"
printf '## 着手の条件: feat/a\n- 例外: 締め切りが今日(承認 2026-12-28)\n' | plan; keep; none d15 "$(hook 'gh pr merge 3 --merge')"
# spike は PR を作らず、マージもしない
own spike/a 1; echo spike/a > "$work/head"; deny d16 spike-pr "$(hook 'gh pr create --fill')"; deny d17 spike-pr "$(hook 'gh pr merge 3 --merge')"
g -C "$r" checkout -q dev; deny d18 spike-pr "$(hook 'gh pr create --head spike/a --fill')"
}

# --- 記録とセッションの開始 ---
t_log() {
rm -f "$log"; own feat/a 2; stage; hook 'git commit -m "秘密の文"' > /dev/null
[ "$(wc -l < "$log" 2>/dev/null | tr -d ' ')" = 1 ] || bad e1 "記録が1行でない"
o=$(cat "$log" 2>/dev/null); has e2 '"deny"' "$o"; has e3 start-gate "$o"; has e4 feat/a "$o"; hasnt e5 秘密 "$o"; hasnt e6 new.py "$o"
hook 'git push -f' > /dev/null; [ "$(wc -l < "$log" 2>/dev/null | tr -d ' ')" = 1 ] || bad e7 "着手の条件と関係ない停止を記録した"
rm -rf "$HOME/.claude"; echo x > "$HOME/.claude"; deny e8 start-gate "$(hook 'git commit -m x')"; rm "$HOME/.claude"

# --- セッションの開始 ---
ss() { "$PY" -c 'import json,sys; print(json.dumps({"hook_event_name":"SessionStart","source":"startup","session_id":"s","cwd":sys.argv[1]}))' "$r" | "$PY" hooks/session_start.py; }
own feat/a 0; res feat/a '測定待ち 2020-01-01' | plan; g -C "$r" add .; o=$(ss); has s1 測定待ち "$o"; has s2 feat/a "$o"; has s3 2020-01-01 "$o"
res feat/a '測定待ち 2999-01-01' | plan; hasnt s4 測定待ち "$(ss)"
res feat/a '達成。0.8 秒' | plan; hasnt s5 測定待ち "$(ss)"
}

# 節どうしは独立しているので、並べて動かす
for t in format commit scope moved pr log; do
  ( env_for "$t"; "t_$t"; [ "$fail" -eq 0 ] && : > "$work/ok" ) > "$work/$t.out" 2>&1 &
done
wait
for t in format commit scope moved pr log; do
  cat "$work/$t.out"; [ -f "$work/$t/ok" ] || { echo "NG: $t"; fail=1; }
done
[ "$fail" -eq 0 ] && echo OK
exit "$fail"
