"""PreToolUse(Bash)の hook。自分のリポジトリで、rules/guards.md の操作を止める。"""
import os
import shlex
import sys
from typing import List, Optional

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from common import RepoInfo, emit_deny, git, guard_text, read_event, repo_info, run  # noqa: E402

SEPARATORS = {"&&", "||", ";", ";;", "|", "|&", "&", "\n", "(", ")"}
REDIRECTS = {">", ">>", "<", "<<", ">&", "<&", "&>", ">|", "&>>"}
MEDIA_EXT = {"mp4", "mov", "m4v", "webm", "avi", "mkv", "mp3", "wav", "m4a", "aac", "flac",
             "ogg", "aiff"}
GIT_OPTS_WITH_VALUE = {"-C", "-c", "--git-dir", "--work-tree", "--namespace", "--exec-path"}


def split_commands(command: str) -> List[List[str]]:
    """コマンド列を単純コマンドに分ける。引用符の中の演算子では分けない。"""
    lex = shlex.shlex(command, posix=True, punctuation_chars="();<>|&\n")
    lex.whitespace = " \t\r"
    lex.whitespace_split = True
    segments, cur = [], []  # type: List[List[str]], List[str]
    skip_next = False
    for tok in lex:
        if skip_next:
            skip_next = False
            continue
        if tok in SEPARATORS:
            if cur:
                segments.append(cur)
            cur = []
        elif tok in REDIRECTS:
            if cur and cur[-1].isdigit():
                cur.pop()
            skip_next = True
        else:
            cur.append(tok)
    if cur:
        segments.append(cur)
    return segments


def short_flag(arg: str, ch: str) -> bool:
    return arg.startswith("-") and not arg.startswith("--") and ch in arg[1:]


def check_push(info: RepoInfo, args: List[str]) -> Optional[str]:
    force = lease = False
    positional = []
    for a in args:
        if a in ("--force", "-f") or short_flag(a, "f"):
            force = True
        elif a.startswith("--force-with-lease"):
            lease = True
        elif not a.startswith("-"):
            positional.append(a)
    refspecs = positional[1:]
    if force or any(r.startswith("+") for r in refspecs):
        return guard_text("force-push")
    if lease:
        targets = []
        for r in refspecs or [info.branch or ""]:
            dst = r.split(":", 1)[1] if ":" in r else r
            dst = dst[len("refs/heads/"):] if dst.startswith("refs/heads/") else dst
            targets.append(info.branch if dst == "HEAD" else dst)
        protected = {"main", info.integration} - {None}
        if any(t in protected for t in targets):
            return guard_text("force-push")
    return None


def check_commit(info: RepoInfo, args: List[str]) -> Optional[str]:
    b = info.branch
    if b and (b == info.integration
              or (b == "main" and info.integration and not info.is_rules_repo)):
        return guard_text("direct-commit")
    files = (git(info.root, "diff", "--cached", "--name-only") or "").splitlines()
    if any(a == "--all" or short_flag(a, "a") for a in args):
        files += (git(info.root, "diff", "--name-only") or "").splitlines()
    if any(f.rsplit(".", 1)[-1].lower() in MEDIA_EXT for f in files if "." in f):
        return guard_text("media")
    return None


def check_merge(args: List[str]) -> Optional[str]:
    if any(a in ("--squash", "-s", "--rebase", "-r") for a in args):
        return guard_text("merge-method")
    if "--merge" not in args and "-m" not in args:
        return guard_text("merge-method")
    return None


def resolve(base: str, path: str) -> str:
    return os.path.normpath(os.path.join(base, os.path.expanduser(path)))


def check(command: str, cwd: str) -> Optional[str]:
    """止める理由文を返す。止めないなら None。"""
    try:
        segments = split_commands(command)
    except ValueError:
        return None
    loc = cwd
    for seg in segments:
        while seg and "=" in seg[0] and seg[0].split("=", 1)[0].isidentifier():
            seg = seg[1:]  # 先頭の環境変数の代入を読み飛ばす
        if not seg:
            continue
        if seg[0] == "cd" and len(seg) > 1:
            loc = resolve(loc, seg[1])
            continue
        reason = None
        if seg[0] == "git":
            here, i = loc, 1
            while i < len(seg) and seg[i].startswith("-"):
                if seg[i] == "-C" and i + 1 < len(seg):
                    here = resolve(here, seg[i + 1])
                i += 2 if seg[i] in GIT_OPTS_WITH_VALUE else 1
            if i >= len(seg) or seg[i] not in ("push", "commit"):
                continue
            info = repo_info(here)
            if not info or not info.own:
                continue
            if seg[i] == "push":
                reason = check_push(info, seg[i + 1:])
            else:
                reason = check_commit(info, seg[i + 1:])
        elif seg[0] == "gh" and seg[1:3] == ["pr", "merge"]:
            info = repo_info(loc)
            if info and info.own:
                reason = check_merge(seg[3:])
        if reason:
            return reason
    return None


def main() -> None:
    ev = read_event()
    command = (ev.get("tool_input") or {}).get("command") or ""
    reason = check(command, ev.get("cwd") or os.getcwd())
    if reason:
        emit_deny(reason)


if __name__ == "__main__":
    run(main)
