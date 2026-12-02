"""UserPromptSubmit の hook。指示文が [定期実行] で始まるときだけ、定期実行の決まりを渡す。"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from common import emit_context, read_event, rules_file, run  # noqa: E402

MARK = "[定期実行]"


def main() -> None:
    prompt = read_event().get("prompt") or ""
    if prompt.lstrip().startswith(MARK):
        emit_context("UserPromptSubmit", rules_file("scheduled.md").strip())


if __name__ == "__main__":
    run(main)
