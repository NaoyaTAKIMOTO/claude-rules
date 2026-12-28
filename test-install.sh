#!/usr/bin/env bash
# install.sh の試験。ローカルの複製元と一時的な HOME を使う。
set -u
cd "$(dirname "$0")"
fail=0
work=$(mktemp -d) || exit 1
trap 'rm -rf -- "${work:?}"' EXIT
line='@~/claude-rules/CLAUDE.md'

# 複製元のリポジトリを用意する
src="$work/src"
mkdir -p "$src" && cp -R CLAUDE.md hooks rules "$src/"
git -C "$src" init -q -b main
git -C "$src" -c user.name=t -c user.email=t@example.com add CLAUDE.md hooks rules
git -C "$src" -c user.name=t -c user.email=t@example.com commit -qm init

inst() { HOME="$1" CLAUDE_RULES_REPO="$src" bash install.sh >/dev/null 2>&1; }

# (a) 既存の CLAUDE.md(末尾に改行なし)がある場合。2回実行する
home="$work/a"
mkdir -p "$home/.claude" && printf '既存の設定' > "$home/.claude/CLAUDE.md"
inst "$home" || { echo "NG(a): 1回目が失敗"; fail=1; }
inst "$home" || { echo "NG(a): 2回目が失敗"; fail=1; }
grep -qxF '既存の設定' "$home/.claude/CLAUDE.md" || { echo "NG(a): 既存の行が残っていない"; fail=1; }
n=$(grep -cxF "$line" "$home/.claude/CLAUDE.md")
[ "$n" = 1 ] || { echo "NG(a): import 行が $n 行"; fail=1; }
cmp -s CLAUDE.md "$home/claude-rules/CLAUDE.md" || { echo "NG(a): 複製の本文が一致しない"; fail=1; }

# (b) ~/.claude がない場合
home="$work/b"
mkdir -p "$home"
inst "$home" || { echo "NG(b): 失敗"; fail=1; }
[ "$(cat "$home/.claude/CLAUDE.md" 2>/dev/null)" = "$line" ] || { echo "NG(b): import 行だけの内容になっていない"; fail=1; }

# settings.json の claude-rules の hook を数える。「SessionStart UserPromptSubmit PreToolUse PostToolUse」の順に件数を出す
count() {
  python3 - "$1" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
out = []
for ev, name, matcher in (("SessionStart", "session_start", "startup|resume|clear|compact"),
                          ("UserPromptSubmit", "prompt_submit", None), ("PreToolUse", "pretool_bash", "Bash"),
                          ("PostToolUse", "context_watch", "*")):
    n = 0
    for m in d.get("hooks", {}).get(ev, []):
        for h in m.get("hooks", []):
            if "claude-rules/hooks/%s.py" % name in h.get("command", "") and m.get("matcher") == matcher:
                n += 1
    out.append(str(n))
print(" ".join(out))
PY
}

# (c) settings.json がない場合((b) の続き)。hook が1つずつ入る
s="$home/.claude/settings.json"
[ -f "$s" ] && [ "$(count "$s")" = "1 1 1 1" ] || { echo "NG(c): hook の登録が「1 1 1 1」でない: $(count "$s" 2>&1)"; fail=1; }

# (g) 窓の大きさ(autoCompactWindow)がなければ 400000 を入れる
acw() { python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("autoCompactWindow"))' "$1"; }
[ "$(acw "$s")" = 400000 ] || { echo "NG(g): autoCompactWindow が 400000 でない: $(acw "$s" 2>&1)"; fail=1; }

# (h) 更新スクリプトも1つだけ登録する(登録がないと、古いルールのまま気づけない)
upd() { grep -cF 'claude-rules/update.sh' "$1"; }
[ "$(upd "$s")" = 1 ] || { echo "NG(h): update.sh の登録が $(upd "$s") 個"; fail=1; }

# (f) hook のファイルがなくても、登録したコマンドは終了コード 0 で終わる(2 だと Bash とプロンプトが止まる)
mkdir -p "$work/nohooks"
for cmd in $(python3 -c 'import json,sys; d=json.load(open(sys.argv[1]))
for ms in d["hooks"].values():
  for m in ms:
    for h in m["hooks"]: print(h["command"].replace(" ", "\x01"))' "$s" | tr '\001' '@'); do
  cmd=$(printf '%s' "$cmd" | tr '@' ' ')
  echo '{}' | HOME="$work/nohooks" bash -c "$cmd" >/dev/null 2>&1; code=$?
  [ "$code" = 0 ] || { echo "NG(f): 「$cmd」が終了コード $code"; fail=1; }
done

# (d) 既存の hook とほかのキーがある場合。2回実行しても既存は残り、重複しない
home="$work/d"
mkdir -p "$home/.claude"
cat > "$home/.claude/settings.json" <<'JSON'
{"theme": "dark", "autoCompactWindow": 300000, "hooks": {
  "SessionStart": [{"hooks": [{"type": "command", "command": "bash ~/claude-rules/update.sh", "timeout": 15}]}],
  "PreToolUse": [{"matcher": "*", "hooks": [{"type": "command", "command": "orca-hook.sh"}]}]}}
JSON
inst "$home" && inst "$home" || { echo "NG(d): 失敗"; fail=1; }
s="$home/.claude/settings.json"
[ "$(count "$s")" = "1 1 1 1" ] || { echo "NG(d): hook の登録が「1 1 1 1」でない: $(count "$s" 2>&1)"; fail=1; }
[ "$(upd "$s")" = 1 ] || { echo "NG(h2): 既存の update.sh と重なった: $(upd "$s") 個"; fail=1; }
[ "$(acw "$s")" = 300000 ] || { echo "NG(d): 既存の autoCompactWindow が変わった: $(acw "$s" 2>&1)"; fail=1; }
for kw in update.sh orca-hook.sh '"theme": "dark"'; do
  grep -qF "$kw" "$s" || { echo "NG(d): 既存の「$kw」が消えた"; fail=1; }
done

# (e) settings.json が壊れている場合。書き換えず、失敗で終わる
home="$work/e"
mkdir -p "$home/.claude" && printf '{broken' > "$home/.claude/settings.json"
if inst "$home"; then echo "NG(e): 成功してしまった"; fail=1; fi
[ "$(cat "$home/.claude/settings.json")" = "{broken" ] || { echo "NG(e): 書き換えられた"; fail=1; }

[ "$fail" -eq 0 ] && echo OK
exit "$fail"
