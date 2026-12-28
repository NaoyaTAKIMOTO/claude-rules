"""使い方: python3 register.py <settings.json のパス> [--update]
claude-rules の hook と自動圧縮の窓を settings.json に登録する。何度実行してもよく、既存の設定は残す。
--update を付けると、セッション開始のたびに最新にする update.sh も登録する(Mac 用。クラウドでは付けない)。
settings.json が壊れた JSON なら書き換えず、終了コード 1 で終える。"""
import json
import os
import sys
import tempfile

# (イベント, スクリプト名, matcher)
HOOKS = (
    ("SessionStart", "session_start", "startup|resume|clear|compact"),
    ("UserPromptSubmit", "prompt_submit", None),
    ("PreToolUse", "pretool_bash", "Bash"),
    ("PostToolUse", "context_watch", "*"),
)


def entry(name: str, matcher) -> dict:
    e = {"hooks": [{"type": "command",
                    # || true: hook のファイルがないときの終了コード 2 で、Bash やプロンプトを止めない
                    "command": 'python3 "$HOME/claude-rules/hooks/%s.py" || true' % name,
                    "timeout": 10}]}
    if matcher:
        e = dict({"matcher": matcher}, **e)
    return e


# 自動圧縮の窓。context_watch.py も同じ値を読むので、使用量の割合が Claude Code と揃う。既存の値は変えない
AUTO_COMPACT_WINDOW = 400000


# update.sh がないときも終了コード 0 で終え、黙らずに知らせる
UPDATE = {"hooks": [{"type": "command", "timeout": 15, "command":
                     "bash ~/claude-rules/update.sh || echo '共通ルールの更新に失敗しました。ユーザーに伝えてください。'"}]}


def register(settings: dict, update: bool = False) -> dict:
    settings.setdefault("autoCompactWindow", AUTO_COMPACT_WINDOW)
    hooks = settings.setdefault("hooks", {})
    for event, name, matcher in HOOKS:
        entries = hooks.setdefault(event, [])
        mark = "claude-rules/hooks/%s.py" % name
        if not any(mark in h.get("command", "") for m in entries for h in m.get("hooks", [])):
            entries.append(entry(name, matcher))
    if update:
        entries = hooks["SessionStart"]
        if not any("claude-rules/update.sh" in h.get("command", "") for m in entries for h in m.get("hooks", [])):
            entries.append(UPDATE)
    return settings


def main(path: str, update: bool = False) -> int:
    settings = {}
    if os.path.exists(path):
        try:
            with open(path, encoding="utf-8") as f:
                settings = json.load(f)
        except ValueError as e:
            print("%s が JSON として読めないので、hook を登録しませんでした: %s" % (path, e))
            return 1
    before = json.dumps(settings, sort_keys=True)
    register(settings, update)
    if os.path.exists(path) and json.dumps(settings, sort_keys=True) == before:
        return 0  # 変更がなければ書かない(毎回のセッション開始で書き換えない)
    d = os.path.dirname(os.path.abspath(path))
    os.makedirs(d, exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=d, prefix=".settings.", suffix=".tmp")
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        json.dump(settings, f, ensure_ascii=False, indent=2)
        f.write("\n")
    os.replace(tmp, path)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1], "--update" in sys.argv[2:]))
