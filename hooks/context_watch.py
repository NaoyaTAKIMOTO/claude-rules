"""PostToolUse の hook。コンテキストの使用量が 70% を超えたら、引き継ぎの決まりを1セッションに1回だけ渡す。
hook の入力には使用量がないので、transcript の末尾にある直近の応答の usage から推定する。"""
import json
import os
import re
import sys
from typing import Optional, Tuple

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from common import (emit_context, handoff_marker, handoff_text, read_event, run,  # noqa: E402
                    touch)

THRESHOLD = 0.70  # 使用量がこの割合を超えたら知らせる(残り 30%)
DEFAULT_WINDOW = 200000
LONG_WINDOW = 1000000  # モデル名に [1m] があるとき
TAIL_BYTES = 1 << 20  # transcript の末尾をこれだけ読む


def parse_tokens(text: Optional[str]) -> Optional[int]:
    """'200k' '1m' '180000' をトークン数にする。読めなければ None。"""
    m = re.fullmatch(r"\s*(\d+(?:\.\d+)?)\s*([kKmM]?)\s*", text or "")
    if not m:
        return None
    n = float(m.group(1)) * {"": 1, "k": 1000, "m": 1000000}[m.group(2).lower()]
    return int(n) if n > 0 else None


def last_usage(path: str) -> Optional[Tuple[int, str]]:
    """本筋(サイドチェーンでない)の最後の応答が使ったトークン数とモデル名。"""
    with open(path, "rb") as f:
        f.seek(0, os.SEEK_END)
        f.seek(max(0, f.tell() - TAIL_BYTES))
        lines = f.read().splitlines()
    for line in reversed(lines):
        try:
            e = json.loads(line)
        except ValueError:
            continue  # 途中から読んだ先頭の行など
        if not isinstance(e, dict) or e.get("type") != "assistant" or e.get("isSidechain"):
            continue
        msg = e.get("message") or {}
        u = msg.get("usage")
        if not isinstance(u, dict):
            continue
        used = sum(int(u.get(k) or 0) for k in
                   ("input_tokens", "cache_read_input_tokens", "cache_creation_input_tokens"))
        return used, str(msg.get("model") or "")
    return None


def settings_window(cwd: str, model: str) -> Optional[int]:
    """settings の autoCompactWindow。後に読むファイルほど優先し、1つのファイルの中では modelSettings が優先。"""
    found = None
    paths = [os.path.expanduser("~/.claude/settings.json")]
    if cwd:
        paths += [os.path.join(cwd, ".claude", n) for n in ("settings.json", "settings.local.json")]
    for path in paths:
        try:
            with open(path, encoding="utf-8") as f:
                s = json.load(f)
        except (OSError, ValueError):
            continue
        if not isinstance(s, dict):
            continue
        vals = [s.get("autoCompactWindow")]
        for key, ms in (s.get("modelSettings") or {}).items():
            if isinstance(ms, dict) and key and model.lower().startswith(key.lower()):
                vals.append(ms.get("autoCompactWindow"))
        for v in vals:  # "auto" や数でない値は読み飛ばす
            if isinstance(v, int) and not isinstance(v, bool) and v > 0:
                found = v
    return found


def window(cwd: str, model: str) -> int:
    env = parse_tokens(os.environ.get("CLAUDE_CODE_AUTO_COMPACT_WINDOW"))
    if env:
        return env
    return settings_window(cwd, model) or (LONG_WINDOW if "[1m]" in model.lower() else DEFAULT_WINDOW)


def main() -> None:
    ev = read_event()
    if ev.get("agent_id"):
        return  # サブエージェントは自分で引き継がない
    marker = handoff_marker(ev.get("session_id") or "")
    if not marker or os.path.exists(marker):
        return
    path = ev.get("transcript_path") or ""
    if not os.path.isfile(path):
        return
    got = last_usage(path)
    if not got:
        return
    used, model = got
    cwd = ev.get("cwd") or os.getcwd()
    win = window(cwd, model)
    if used < win * THRESHOLD:
        return
    head = ("コンテキストの使用量が約%d%%(%s / %s トークン)に達した。"
            "今の小さな作業の区切りで、下の手順で新しいセッションへ引き継ぐ。"
            % (used * 100 // win, format(used, ","), format(win, ",")))
    emit_context("PostToolUse", handoff_text(cwd, head))
    touch(marker)


if __name__ == "__main__":
    run(main)
