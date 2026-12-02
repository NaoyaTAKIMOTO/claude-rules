#!/bin/bash
# Mac の SessionStart フックから呼ぶ。~/claude-rules を最新にし、hook を settings.json に登録する。
# 標準出力は Claude の文脈に入るので、成功時は何も出さず、失敗時だけ知らせる。
dest="${CLAUDE_RULES_DIR:-$HOME/claude-rules}"
if ! git -C "$dest" pull --ff-only -q >/dev/null 2>&1; then
  echo "共通ルール($dest)の更新に失敗しました。古いルールのままの可能性があることをユーザーに伝えてください。"
fi
reg="$dest/hooks/register.py"
if [ -f "$reg" ] && ! python3 "$reg" "$HOME/.claude/settings.json" >/dev/null 2>&1; then
  echo "共通ルールの hook を ~/.claude/settings.json に登録できませんでした。ユーザーに伝えてください。"
fi
exit 0
