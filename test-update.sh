#!/usr/bin/env bash
# update.sh(Mac の SessionStart フックから呼ぶ)の試験。
set -u
cd "$(dirname "$0")"
fail=0
work=$(mktemp -d) || exit 1
trap 'rm -rf -- "${work:?}"' EXIT
g() { git -c user.name=t -c user.email=t@example.com "$@"; }

src="$work/src"
mkdir -p "$src" && cp -R CLAUDE.md hooks rules "$src/"
g -C "$src" init -q -b main && g -C "$src" add . && g -C "$src" commit -qm init
g clone -q "$src" "$work/clone"

# (a) 更新できたときは何も出力しない(出力は Claude の文脈に入るため)
mkdir -p "$work/home"
out=$(HOME="$work/home" CLAUDE_RULES_DIR="$work/clone" bash update.sh); code=$?
[ "$code" = 0 ] || { echo "NG(a): 終了コード $code"; fail=1; }
[ -z "$out" ] || { echo "NG(a): 出力がある: $out"; fail=1; }

# (c) 更新のたびに hook も登録する(導入済みの Mac で、本文だけ短くなって hook がない状態を作らない)
n=$(python3 -c 'import json,sys; d=json.load(open(sys.argv[1]))
print(sum("claude-rules/hooks/" in h.get("command","") for ms in d.get("hooks",{}).values() for m in ms for h in m.get("hooks",[])))' \
  "$work/home/.claude/settings.json" 2>/dev/null || echo 0)
[ "$n" = 4 ] || { echo "NG(c): 登録された hook が $n 個"; fail=1; }

# (d) セッションを同時に始めても、失敗と知らせない。新しいコミットも取り込む
for i in 1 2 3 4; do
  g -C "$src" commit -q --allow-empty -m "n$i"
  for k in 1 2 3; do HOME="$work/home" CLAUDE_RULES_DIR="$work/clone" bash update.sh > "$work/d$i$k" 2>&1 & done
  wait
  [ -z "$(cat "$work/d$i"?)" ] || { echo "NG(d$i): 同時に動かすと失敗と知らせる: $(cat "$work/d$i"? | head -1)"; fail=1; }
  [ "$(git -C "$work/clone" rev-parse HEAD)" = "$(git -C "$src" rev-parse HEAD)" ] || { echo "NG(d$i): 最新になっていない"; fail=1; }
done

# (b) 更新に失敗したときは、ユーザーに伝えるよう標準出力で知らせる
mkdir -p "$work/not-a-repo"
out=$(CLAUDE_RULES_DIR="$work/not-a-repo" bash update.sh); code=$?
[ "$code" = 0 ] || { echo "NG(b): 終了コード $code"; fail=1; }
echo "$out" | grep -qF "更新に失敗しました" || { echo "NG(b): 失敗の知らせがない"; fail=1; }

[ "$fail" -eq 0 ] && echo OK
exit "$fail"
