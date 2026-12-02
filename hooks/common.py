"""claude-rules の hooks が共通で使う部品。Python 3.9 でも動く書き方にする。"""
import json
import os
import re
import subprocess
import sys
from typing import NamedTuple, Optional

OWNER = "naoyatakimoto"
RULES_DIR = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "rules")


class RepoInfo(NamedTuple):
    root: str
    own: bool  # 共通ルールの対象(自分のリポジトリ。フォークは除く)
    is_rules_repo: bool  # claude-rules 自体
    branch: Optional[str]  # detached HEAD なら None
    integration: Optional[str]  # dev か develop。なければ None


def git(path: str, *args: str) -> Optional[str]:
    """git を実行して標準出力を返す。失敗したら None。"""
    try:
        r = subprocess.run(["git", "-C", path] + list(args), capture_output=True,
                           text=True, timeout=5)
    except (OSError, subprocess.SubprocessError):
        return None
    return r.stdout.strip() if r.returncode == 0 else None


def owner_of(url: str) -> Optional[str]:
    m = re.search(r"github\.com[:/]+([^/]+)/[^/]+", url)
    return m.group(1).lower() if m else None


def repo_info(path: str) -> Optional[RepoInfo]:
    if not path or not os.path.isdir(path):
        return None
    root = git(path, "rev-parse", "--show-toplevel")
    if not root:
        return None
    remotes = (git(root, "remote") or "").split()
    url = git(root, "remote", "get-url", "origin") if "origin" in remotes else None
    if "upstream" in remotes:
        own = False  # フォークとみなす
    elif not remotes:
        own = True  # リモートがないリポジトリ
    else:
        own = bool(url) and owner_of(url) == OWNER
    is_rules = bool(url) and re.search(r"[/:]NaoyaTAKIMOTO/claude-rules(\.git)?/?$", url or "",
                                       re.IGNORECASE) is not None
    branch = git(root, "symbolic-ref", "--short", "-q", "HEAD") or None
    integration = None
    for name in ("dev", "develop"):
        if (git(root, "rev-parse", "--verify", "-q", "refs/heads/" + name) is not None
                or git(root, "rev-parse", "--verify", "-q", "refs/remotes/origin/" + name) is not None):
            integration = name
            break
    return RepoInfo(root, own, is_rules, branch, integration)


def rules_file(name: str) -> str:
    with open(os.path.join(RULES_DIR, name), encoding="utf-8") as f:
        return f.read()


def guard_text(key: str) -> str:
    for line in rules_file("guards.md").splitlines():
        if line.startswith("- [%s]" % key):
            return line[2:]
    return "[%s]" % key


def read_event() -> dict:
    return json.load(sys.stdin)


def _emit(obj: dict) -> None:
    print(json.dumps({"hookSpecificOutput": obj}, ensure_ascii=False))


def emit_deny(reason: str) -> None:
    _emit({"hookEventName": "PreToolUse", "permissionDecision": "deny",
           "permissionDecisionReason": reason})


def emit_context(event: str, text: str) -> None:
    _emit({"hookEventName": event, "additionalContext": text})


def run(main) -> None:
    """hook の入口。例外が起きても何も出さず、終了コード 0 で終える(止めない側に倒す)。"""
    try:
        main()
    except Exception:  # noqa: BLE001
        pass
    sys.exit(0)
