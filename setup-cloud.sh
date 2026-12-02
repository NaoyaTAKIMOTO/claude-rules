#!/bin/bash
# クラウド環境のセットアップスクリプト。
# 1. 共通ルールの本文の後ろに rules/guards.md と rules/scheduled.md を付け足し、~/.claude/CLAUDE.md に置く
# 2. claude-rules を ~/claude-rules に複製し、hook を ~/.claude/settings.json に登録する
#    (クラウドで hook が効くかは未確認。効かなくても 1 の文面で決まりは届く)
# 失敗してもセッションの起動を止めないよう、常に終了コード 0 で終える。
url="${RULES_URL:-https://raw.githubusercontent.com/NaoyaTAKIMOTO/claude-rules/main/CLAUDE.md}"
base="${url%/CLAUDE.md}"
repo="${CLAUDE_RULES_REPO:-https://github.com/NaoyaTAKIMOTO/claude-rules.git}"
dir="${HOME:-/root}/.claude"
mkdir -p "$dir" || exit 0
tmp="$dir/CLAUDE.md.tmp"
part="$dir/part.tmp"
ok=1
: > "$tmp" || exit 0
for src in "$url" "$base/rules/guards.md" "$base/rules/scheduled.md"; do
  if curl -fsSL --max-time 20 "$src" -o "$part" && [ -s "$part" ]; then
    [ -s "$tmp" ] && echo >> "$tmp"
    cat "$part" >> "$tmp"
  else
    ok=0
    break
  fi
done
rm -f "$part"
if [ "$ok" = 1 ]; then
  mv -f "$tmp" "$dir/CLAUDE.md"
else
  rm -f "$tmp"
  cat > "$dir/CLAUDE.md" <<'EOF'
# 共通ルールの取得に失敗しました
作業を始める前に、このことをユーザーに伝えてください。
取得元: https://raw.githubusercontent.com/NaoyaTAKIMOTO/claude-rules/main/CLAUDE.md
EOF
fi

dest="${HOME:-/root}/claude-rules"
if [ -d "$dest/.git" ]; then
  git -C "$dest" pull --ff-only -q >/dev/null 2>&1
else
  git clone -q --depth 1 "$repo" "$dest" >/dev/null 2>&1
fi
[ -f "$dest/hooks/register.py" ] && python3 "$dest/hooks/register.py" "$dir/settings.json" >/dev/null 2>&1
exit 0
