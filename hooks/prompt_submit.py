"""UserPromptSubmit の hook。指示文が [定期実行] で始まるときだけ、定期実行の決まりを渡す。"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from common import emit_context, read_event, run, scheduled_marker, scheduled_text  # noqa: E402

MARK = "[定期実行]"


def main() -> None:
    ev = read_event()
    prompt = ev.get("prompt") or ""
    if prompt.lstrip().startswith(MARK):
        emit_context("UserPromptSubmit", scheduled_text())
        marker = scheduled_marker(ev.get("session_id") or "")
        if marker:
            os.makedirs(os.path.dirname(marker), exist_ok=True)
            open(marker, "w").close()


if __name__ == "__main__":
    run(main)
