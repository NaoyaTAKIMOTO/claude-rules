#!/usr/bin/env bash
# setup-cloud.sh の試験。RULES_URL を差し替え、一時的な HOME で3通りを確かめる。
set -u
cd "$(dirname "$0")"
fail=0
work=$(mktemp -d) || exit 1
trap 'rm -rf -- "${work:?}"' EXIT

# hook の複製元(本文・hooks・rules を入れたローカルのリポジトリ)
src="$work/src"
mkdir -p "$src" && cp -R CLAUDE.md hooks rules "$src/"
git -C "$src" init -q -b main && git -C "$src" add . \
  && git -C "$src" -c user.name=t -c user.email=t@example.com commit -qm init

run() { # $1=試験名 $2=URL $3=複製元(省略時は $src)
  local home="$work/$1"
  mkdir -p "$home"
  HOME="$home" RULES_URL="$2" CLAUDE_RULES_REPO="${3:-$src}" bash setup-cloud.sh >/dev/null 2>&1
  echo $?
}
hooks_in() { # settings.json に登録された claude-rules の hook の数
  python3 -c 'import json,sys; d=json.load(open(sys.argv[1]))
print(sum("claude-rules/hooks/" in h.get("command","") for ms in d.get("hooks",{}).values() for m in ms for h in m.get("hooks",[])))' "$1" 2>/dev/null || echo 0
}

# (a) 取得に成功したら、本文の後ろに guards.md と scheduled.md を付け足したファイルになる
#     (クラウドで hook が効かなくても、止める決まりと定期実行の決まりが文面で届くように)
code=$(run ok "file://$PWD/CLAUDE.md")
[ "$code" = 0 ] || { echo "NG(a): 終了コード $code"; fail=1; }
{ cat CLAUDE.md; echo; cat rules/guards.md; echo; cat rules/scheduled.md; } | cmp -s - "$work/ok/.claude/CLAUDE.md" \
  || { echo "NG(a): 本文 + guards.md + scheduled.md と一致しない"; fail=1; }

# (d) claude-rules が ~/claude-rules に複製され、settings.json に hook が4つ登録される
[ -f "$work/ok/claude-rules/hooks/pretool_bash.py" ] || { echo "NG(d): 複製されていない"; fail=1; }
n=$(hooks_in "$work/ok/.claude/settings.json")
[ "$n" = 4 ] || { echo "NG(d): 登録された hook が $n 個"; fail=1; }

# (e) 複製に失敗しても、本文は書き出され、終了コードは 0
code=$(run noclone "file://$PWD/CLAUDE.md" "$work/no-such-repo")
[ "$code" = 0 ] || { echo "NG(e): 終了コード $code"; fail=1; }
grep -qF "[force-push]" "$work/noclone/.claude/CLAUDE.md" 2>/dev/null || { echo "NG(e): 本文が書き出されていない"; fail=1; }

# (b) 取得先がないときは、失敗を知らせる本文になり、終了コードは 0
code=$(run missing "file://$work/no-such-file.md")
[ "$code" = 0 ] || { echo "NG(b): 終了コード $code"; fail=1; }
grep -qF "共通ルールの取得に失敗しました" "$work/missing/.claude/CLAUDE.md" 2>/dev/null \
  || { echo "NG(b): 失敗の知らせがない"; fail=1; }

# (c) 中身が空のときも (b) と同じ
: > "$work/empty.md"
code=$(run empty "file://$work/empty.md")
[ "$code" = 0 ] || { echo "NG(c): 終了コード $code"; fail=1; }
grep -qF "共通ルールの取得に失敗しました" "$work/empty/.claude/CLAUDE.md" 2>/dev/null \
  || { echo "NG(c): 失敗の知らせがない"; fail=1; }

[ "$fail" -eq 0 ] && echo OK
exit "$fail"
