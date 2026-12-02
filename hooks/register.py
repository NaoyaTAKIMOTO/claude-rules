"""使い方: python3 register.py <settings.json のパス>
claude-rules の hook を settings.json に登録する。何度実行してもよく、既存の設定は残す。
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
)


def entry(name: str, matcher) -> dict:
    e = {"hooks": [{"type": "command",
                    # || true: hook のファイルがないときの終了コード 2 で、Bash やプロンプトを止めない
                    "command": 'python3 "$HOME/claude-rules/hooks/%s.py" || true' % name,
                    "timeout": 10}]}
    if matcher:
        e = dict({"matcher": matcher}, **e)
    return e


def register(settings: dict) -> dict:
    hooks = settings.setdefault("hooks", {})
    for event, name, matcher in HOOKS:
        entries = hooks.setdefault(event, [])
        mark = "claude-rules/hooks/%s.py" % name
        if not any(mark in h.get("command", "") for m in entries for h in m.get("hooks", [])):
            entries.append(entry(name, matcher))
    return settings


def main(path: str) -> int:
    settings = {}
    if os.path.exists(path):
        try:
            with open(path, encoding="utf-8") as f:
                settings = json.load(f)
        except ValueError as e:
            print("%s が JSON として読めないので、hook を登録しませんでした: %s" % (path, e))
            return 1
    before = json.dumps(settings, sort_keys=True)
    register(settings)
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
    sys.exit(main(sys.argv[1]))
