"""SessionStart の hook。対象のリポジトリかどうかと統合ブランチを伝え、mq がある Mac では重いジョブの決まりを、
review-page setup 済みの Mac では確認ページの決まりを渡す。目標の木(docs/goals.md)の放置された難所と、
結果が「測定待ち」のまま日付を過ぎた feat も示す。"""
import datetime
import os
import shutil
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import goals  # noqa: E402
import start  # noqa: E402
from common import (HANDOFF_THRESHOLD, emit_context, handoff_marker, handoff_text, read_event,  # noqa: E402
                    repo_info, rules_file, run, scheduled_marker, scheduled_text)

LIMIT = 10000  # additionalContext の上限(これを超えると Claude に届かない)


def repo_line(cwd: str) -> str:
    info = repo_info(cwd)
    if not info or not info.own:
        return ""
    name = os.path.basename(info.root)
    if info.integration == "dev":
        branch = "統合ブランチは dev"
    elif info.integration:
        branch = "統合ブランチは %s(ルールの dev はこれを指す)" % info.integration
    else:
        branch = "統合ブランチ(dev / develop)はまだない(整うまでは今の流れに従う)"
    return "このリポジトリ(%s)は共通ルールの対象。%s" % (name, branch)


def stale_text(cwd: str) -> str:
    """最終更新から goals.STALE_DAYS 日を超えた難所。自分のリポジトリで、docs/goals.md があるときだけ。"""
    info = repo_info(cwd)
    if not info or not info.own:
        return ""
    text = goals.read(os.path.join(info.root, goals.GOALS_PATH))
    if text is None:
        return ""
    today = datetime.date.today()
    spots = goals.stale(text, today)
    if not spots:
        return ""
    lines = ["- %s: %s(最終更新 %s、%d 日前)" % (h.id, h.text, h.updated, (today - h.updated).days)
             for h in spots]
    return ("放置された難所(docs/goals.md で、最終更新から %d 日を超えたもの):\n%s\n"
            "このセッションの目的がこれらに効くかを考える。作業か判断をつけたら、その難所の最終更新を書き換える"
            % (goals.STALE_DAYS, "\n".join(lines)))


def overdue_text(cwd: str) -> str:
    """結果が「測定待ち」のまま、書いた日付を過ぎた feat。自分のリポジトリだけ。"""
    info = repo_info(cwd)
    rows = start.overdue(info.root, datetime.date.today()) if info and info.own else []
    if not rows:
        return ""
    return ("結果が「測定待ち」のまま日付を過ぎた feat:\n%s\n"
            "測れるなら、合格ラインと比べた結果を計画書に書く。測れないなら、理由と新しい日付をユーザーと決める"
            % "\n".join("- %s: %s(%s)" % r for r in rows))


def has_mq() -> bool:
    return bool(shutil.which("mq")) or os.access(os.path.expanduser("~/.local/bin/mq"), os.X_OK)


def has_review_pages() -> bool:
    """review-page setup 済み(.base-url がある)か。"""
    root = os.environ.get("REVIEW_PAGES_ROOT") or os.path.expanduser("~/review-pages")
    return os.path.isfile(os.path.join(root, ".base-url"))


def main() -> None:
    ev = read_event()
    cwd = ev.get("cwd") or os.getcwd()
    line = repo_line(cwd)
    parts = [line, stale_text(cwd), overdue_text(cwd)]
    if has_mq():
        parts.append(rules_file("heavy-jobs.md").strip())
    if line and os.environ.get("CLAUDE_RULES_REVIEW_PAGE") == "1" and has_review_pages():  # 自分のリポジトリでだけ渡す
        parts.append(rules_file("review-page.md").strip())
    sid = ev.get("session_id") or ""
    if ev.get("source") == "compact":  # 圧縮で決まりが要約から抜けないように渡し直す
        marker = scheduled_marker(sid)
        if marker and os.path.exists(marker):
            parts.append(scheduled_text())
        marker = handoff_marker(sid)
        if os.environ.get("CLAUDE_RULES_SESSION_HINTS") == "1" and marker and os.path.exists(marker):
            parts.append(handoff_text(ev.get("cwd") or os.getcwd(),
                                      "圧縮の前に、コンテキストの使用量が %d%% を超えていた。"
                                      % round(HANDOFF_THRESHOLD * 100) +
                                      "まだ引き継いでいなければ、下の手順で引き継ぐ。"))
    text = "\n\n".join(p for p in parts if p)
    if text:
        emit_context("SessionStart", text[:LIMIT])


if __name__ == "__main__":
    run(main)
