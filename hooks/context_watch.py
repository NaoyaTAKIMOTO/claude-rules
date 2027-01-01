"""PostToolUse の hook。コンテキストの使用量が HANDOFF_THRESHOLD(80%)を超えたら、引き継ぎの決まりを1セッションに1回だけ渡す。
新しいセッションを起動するコマンド(orca agent launch / orca worktree create --agent)の直後には、名前の決まりを毎回渡す。
ルールを見直していないモデル(rules/reviewed-models.md にないもの)を使っていたら、見直しの提案を促す。
hook の入力には使用量がないので、transcript の末尾にある直近の応答の usage から推定する。"""
import datetime
import json
import os
import re
import sys
from typing import Optional, Tuple

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from common import (HANDOFF_THRESHOLD, RULES_DIR, emit_context, handoff_marker, handoff_text,  # noqa: E402
                    read_event, run, scheduled_marker, session_name_text, touch)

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


# 新しいセッションを起動するコマンド。目的を分けたときは 80% の合図が来ないので、起動の直後に名前の決まりを渡す
# 行頭かコマンドの区切り(; & | $( 改行)の直後にあるときだけ。文字列や検索の中に現れただけでは反応しない
# (バッククォートとかっこだけは区切りにしない。Markdown や文の中に多いため)
LAUNCH = re.compile(r"(?:^|[;&|\n]|\$\()\s*(?:\S*/)?orca\s+(?:agent\s+launch|worktree\s+create\b.*\s--agent\b)",
                    re.S)
LAUNCH_HEAD = ("新しいセッションを起動した。下の決まりで、そのセッションの名前をシリーズ名にする"
               "(まだなら今すぐ orca chat rename で付け直す)。")


def launched(ev: dict) -> bool:
    if ev.get("tool_name") != "Bash":
        return False
    cmd = (ev.get("tool_input") or {}).get("command") or ""
    return bool(LAUNCH.search(cmd)) and "--help" not in cmd


def model_name(raw: str) -> str:
    """比べるためのモデル名。末尾の印([1m])と日付を外す。見直しの対象でなければ空。"""
    m = re.match(r"(claude-[a-z0-9-]+?)(?:-\d{8})?(?:\[|$)", raw or "")
    return m.group(1) if m and "haiku" not in m.group(1) else ""


def review_text(model: str) -> str:
    """見直していないモデルなら、提案を促す文。同じモデルでは1日1回だけ。"""
    listed = os.environ.get("CLAUDE_RULES_REVIEWED") or os.path.join(RULES_DIR, "reviewed-models.md")
    try:
        with open(listed, encoding="utf-8") as f:
            reviewed = re.findall(r"^- (claude-[a-z0-9-]+):", f.read(), re.M)
    except OSError:
        return ""
    if not model or model in reviewed:
        return ""
    # 知らせた日の記録。見直しまでの日数を測るのにも使う
    path = os.path.expanduser("~/.claude/claude-rules-models.jsonl")
    days = []
    try:
        with open(path, encoding="utf-8") as f:
            for line in f:
                try:
                    row = json.loads(line)
                except ValueError:
                    continue
                if isinstance(row, dict) and row.get("model") == model:
                    days.append(str(row.get("date")))
    except OSError:
        pass
    today = datetime.date.today().isoformat()
    if today in days:
        return ""
    try:
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "a", encoding="utf-8") as f:
            f.write(json.dumps({"date": today, "model": model}) + "\n")
    except OSError:
        return ""  # 記録できないと、ツールを使うたびに知らせてしまう
    return ("共通ルールをまだ見直していない新しいモデル(%s)を使っている(初めて使った日: %s)。"
            "今の作業は止めず、返答の終わりに、別のセッションで見直すことをユーザーに1行で提案する"
            "(手順は ~/claude-rules/rules/model-review.md)。" % (model, min(days + [today])))


def main() -> None:
    if os.environ.get("CLAUDE_RULES_SESSION_HINTS") != "1":
        return
    ev = read_event()
    if launched(ev):
        emit_context("PostToolUse", "%s\n\n%s" % (LAUNCH_HEAD, session_name_text()))
        return
    if ev.get("agent_id"):
        return  # サブエージェントは自分で引き継がない
    sid = ev.get("session_id") or ""
    marker = handoff_marker(sid)
    wants_handoff = bool(marker) and not os.path.exists(marker)
    path = ev.get("transcript_path") or ""
    got = None
    if (wants_handoff or not ev.get("model")) and os.path.isfile(path):
        got = last_usage(path)
    scheduled = scheduled_marker(sid)
    parts = []
    if not (scheduled and os.path.exists(scheduled)):  # 定期実行には、提案を見る人がいない
        parts.append(review_text(model_name(str(ev.get("model") or (got[1] if got else "")))))
    if wants_handoff and got:
        parts.append(handoff(ev, got, marker))
    text = "\n\n".join(p for p in parts if p)
    if text:
        emit_context("PostToolUse", text)


def handoff(ev: dict, got: Tuple[int, str], marker: str) -> str:
    """使用量が HANDOFF_THRESHOLD を超えていれば、引き継ぎの決まり。渡した印もつける。"""
    used, model = got
    cwd = ev.get("cwd") or os.getcwd()
    win = window(cwd, model)
    if used < win * HANDOFF_THRESHOLD:
        return ""
    head = ("コンテキストの使用量が約%d%%(%s / %s トークン)に達した。"
            "今の小さな作業の区切りで、下の手順で新しいセッションへ引き継ぐ。"
            % (used * 100 // win, format(used, ","), format(win, ",")))
    text = handoff_text(cwd, head)
    touch(marker)
    return text


if __name__ == "__main__":
    run(main)
