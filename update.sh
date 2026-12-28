#!/bin/bash
# Mac の SessionStart フックから呼ぶ。~/claude-rules を最新にし、hook を settings.json に登録する。
# 標準出力は Claude の文脈に入るので、成功時は何も出さず、失敗時だけ知らせる。
dest="${CLAUDE_RULES_DIR:-$HOME/claude-rules}"
# pull は FETCH_HEAD を共有するので、セッションを同時に始めると失敗する。fetch と merge に分け、
# ロックがぶつかったときは少し待ってやり直す
update() {
  git -C "$dest" fetch -q --no-write-fetch-head && git -C "$dest" merge --ff-only -q '@{u}'
}
ok=0
for wait in 0 1 2; do
  sleep "$wait"
  if update >/dev/null 2>&1; then ok=1; break; fi
done
if [ "$ok" = 0 ]; then
  echo "共通ルール($dest)の更新に失敗しました。古いルールのままの可能性があることをユーザーに伝えてください。"
fi
reg="$dest/hooks/register.py"
if [ -f "$reg" ] && ! python3 "$reg" "$HOME/.claude/settings.json" >/dev/null 2>&1; then
  echo "共通ルールの hook を ~/.claude/settings.json に登録できませんでした。ユーザーに伝えてください。"
fi
exit 0
