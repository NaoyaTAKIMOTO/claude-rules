"""PreToolUse(Bash)の hook。自分のリポジトリで、rules/guards.md の操作を止めるか、止めずに知らせる。"""
import os
import shlex
import sys
from typing import List, Optional

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import goals  # noqa: E402
from common import (RepoInfo, emit_context, emit_deny, git, guard_text, read_event, repo_info,  # noqa: E402
                    run)

PUNCT = "();<>|&\n"
SEP_CHARS = set(";&|\n()")
REDIRECTS = {">", ">>", "<", "<<", ">&", "<&", "&>", ">|", "&>>"}
MEDIA_EXT = {"mp4", "mov", "m4v", "webm", "avi", "mkv", "mp3", "wav", "m4a", "aac", "flac",
             "ogg", "aiff"}
GIT_OPTS_WITH_VALUE = {"-C", "-c", "--git-dir", "--work-tree", "--namespace", "--exec-path"}

PUSH_OPTS_WITH_VALUE = {"-o", "--push-option", "--repo", "--receive-pack", "--exec"}
MAIN_BRANCHES = ("main", "master")  # master を既定にしているリポジトリもある


def is_separator(tok: str) -> bool:
    """記号だけのトークンで、区切りの記号を含むもの(`&&\n` や `)&&` のように続いたものも)。"""
    return (tok not in REDIRECTS and all(c in PUNCT for c in tok)
            and any(c in SEP_CHARS for c in tok))


def split_commands(command: str) -> List[List[str]]:
    """コマンド列を単純コマンドに分ける。引用符の中の演算子では分けない。"""
    lex = shlex.shlex(command, posix=True, punctuation_chars=PUNCT)
    lex.whitespace = " \t\r"
    lex.whitespace_split = True
    segments, cur = [], []  # type: List[List[str]], List[str]
    skip_next = False
    for tok in lex:
        if skip_next:
            skip_next = False
            continue
        if is_separator(tok):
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
    force = lease = delete = everything = tags = False
    positional = []
    skip = False
    for a in args:
        if skip:
            skip = False
        elif a in PUSH_OPTS_WITH_VALUE:
            skip = True
        elif a in ("-n", "--dry-run"):
            return None
        elif a in ("--force", "-f") or short_flag(a, "f"):
            force = True
        elif a.startswith("--force-with-lease"):
            lease = True
        elif a == "--delete" or short_flag(a, "d"):
            delete = True
        elif a in ("--mirror", "--all", "--branches"):
            everything = True
        elif a == "--tags":
            tags = True
        elif not a.startswith("-"):
            positional.append(a)
    refspecs = positional[1:]
    if force or any(r.startswith("+") for r in refspecs):
        return guard_text("force-push")
    protected = set(MAIN_BRANCHES) | ({info.integration} if info.integration else set())
    pairs = []  # (送る元, 送り先)
    for r in refspecs or ([] if tags else [info.branch or ""]):
        src, dst = r.split(":", 1) if ":" in r else (r, r)
        src, dst = [info.branch if x in ("HEAD", "@") else x[len("refs/heads/"):]
                    if x.startswith("refs/heads/") else x for x in (src, dst)]
        pairs.append((src, dst))
    hits = [(s, d) for s, d in pairs if d and d in protected]
    if lease and hits:
        return guard_text("force-push")
    if not info.integration or info.is_rules_repo:
        return None  # 整うまでは今の流れに従う。claude-rules は main に直接入れる
    if everything:
        return guard_text("direct-push")
    for src, dst in hits:
        # まだ origin にないブランチを同じ名前で push するのは、dev を初めて作るときなので止めない
        first = (src == dst and not delete and git(
            info.root, "rev-parse", "--verify", "-q", "refs/remotes/origin/" + dst) is None)
        if not first:
            return guard_text("direct-push")
    return None


def changed(root: str, untracked: bool = True) -> List[str]:
    """ステージされていない変更(削除を除く)と、追跡していないファイル。"""
    files = (git(root, "diff", "--name-only", "--diff-filter=d") or "").splitlines()
    if untracked:
        files += (git(root, "ls-files", "--others", "--exclude-standard") or "").splitlines()
    return files


def added_files(root: str, here: str, args: List[str]) -> List[str]:
    """`git add <args>` でステージされるファイル(拡張子を見るための近似)。"""
    if any(a in ("-A", "--all", ".", "-u", "--update") for a in args):
        return changed(root, untracked=not any(a in ("-u", "--update") for a in args))
    paths = [a for a in args if not a.startswith("-")]
    if any(os.path.isdir(resolve(here, p)) for p in paths):
        return changed(root)
    real = os.path.realpath(root)
    return [os.path.relpath(os.path.realpath(resolve(here, p)), real) for p in paths]


def switched_branch(sub: str, args: List[str]) -> Optional[str]:
    """`git checkout` / `git switch` の後のブランチ名。ファイルの復元などなら None。"""
    new_opts = ("-b", "-B") if sub == "checkout" else ("-c", "-C", "--create", "--force-create")
    for i, a in enumerate(args):
        if a in new_opts and i + 1 < len(args):
            return args[i + 1]
    if "--" in args:
        return None
    positional = [a for a in args if not a.startswith("-")]
    return positional[0] if len(positional) == 1 and positional[0] != "-" else None


def check_goals(root: str, files: List[str], notes: List[str]) -> Optional[str]:
    """目標の木(docs/goals.md)と計画書の形を見る。書式は rules/goals.md。"""
    plans = sorted({f for f in files if goals.PLAN_RE.match(f)})
    text = goals.read(os.path.join(root, goals.GOALS_PATH))
    if goals.GOALS_PATH in files and text is not None:
        errors = goals.check_text(text)
        if errors:
            return guard_text("goals-format") + "\n" + "\n".join("- " + e for e in errors)
    is_new = {p: git(root, "cat-file", "-e", "HEAD:" + p) is None for p in plans}
    if text is None:
        if not any(is_new.values()):
            return None
        head_plans = (git(root, "ls-tree", "--name-only", "HEAD", "docs/plans/") or "").splitlines()
        if not any(goals.PLAN_RE.match(f) for f in head_plans):
            # 新しいリポジトリでは、最初の計画書より先に目標の木を作らせる。既存のリポジトリは邪魔しない
            return guard_text("goals-first")
        notes.append(guard_text("goals-missing"))
        return None
    ids = goals.branch_ids(text)
    new, old = [], []  # type: List[str], List[str]
    for p in plans:
        if not goals.refs(goals.read(os.path.join(root, p)) or "") & ids:
            (new if is_new[p] else old).append(p)
    if old:
        notes.append(guard_text("goals-plan-old") + "\n対象: " + ", ".join(old))
    if new:
        return "%s\n対象: %s\ndocs/goals.md の枝: %s" % (
            guard_text("goals-plan"), ", ".join(new), ", ".join(sorted(ids)) or "(まだない)")
    return None


def check_commit(info: RepoInfo, args: List[str], staged_extra: List[str],
                 notes: List[str]) -> Optional[str]:
    b = info.branch
    if b and (b == info.integration
              or (b in MAIN_BRANCHES and info.integration and not info.is_rules_repo)):
        return guard_text("direct-commit")
    files = (git(info.root, "diff", "--cached", "--name-only", "--diff-filter=d") or "").splitlines()
    files += staged_extra
    if any(a == "--all" or short_flag(a, "a") for a in args):
        files += changed(info.root, untracked=False)
    if any(f.rsplit(".", 1)[-1].lower() in MEDIA_EXT for f in files if "." in f):
        return guard_text("media")
    return check_goals(info.root, files, notes)


def check_merge(info: RepoInfo, args: List[str]) -> Optional[str]:
    if not info.integration or info.is_rules_repo:
        return None  # 整うまでは今の流れに従う。claude-rules は main に直接入れる
    if any(a in ("--squash", "-s", "--rebase", "-r") for a in args):
        return guard_text("merge-method")
    if "--merge" not in args and "-m" not in args:
        return guard_text("merge-method")
    return None


def resolve(base: str, path: str) -> str:
    return os.path.normpath(os.path.join(base, os.path.expanduser(path)))


def check(command: str, cwd: str, notes: Optional[List[str]] = None) -> Optional[str]:
    """止める理由文を返す。止めないなら None。止めずに知らせる文は notes に足す。"""
    notes = [] if notes is None else notes
    try:
        segments = split_commands(command)
    except ValueError:
        return None
    loc = cwd
    branch_after = {}  # type: dict  # リポジトリ → 前段の checkout / switch の後のブランチ
    added = {}  # type: dict  # リポジトリ → 前段の add でステージされるファイル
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
            if i >= len(seg) or seg[i] not in ("push", "commit", "checkout", "switch", "add"):
                continue
            sub, args = seg[i], seg[i + 1:]
            info = repo_info(here)
            if not info or not info.own:
                continue
            if info.root in branch_after:
                info = info._replace(branch=branch_after[info.root])
            if sub in ("checkout", "switch"):
                branch_after[info.root] = switched_branch(sub, args)
            elif sub == "add":
                added.setdefault(info.root, []).extend(added_files(info.root, here, args))
            elif sub == "push":
                reason = check_push(info, args)
            else:
                reason = check_commit(info, args, added.get(info.root, []), notes)
        elif seg[0] == "gh" and seg[1:3] == ["pr", "merge"]:
            info = repo_info(loc)
            if info and info.own:
                reason = check_merge(info, seg[3:])
        if reason:
            return reason
    return None


def main() -> None:
    ev = read_event()
    command = (ev.get("tool_input") or {}).get("command") or ""
    notes = []  # type: List[str]
    reason = check(command, ev.get("cwd") or os.getcwd(), notes)
    if reason:
        emit_deny(reason)
    elif notes:
        emit_context("PreToolUse", "\n".join(notes))


if __name__ == "__main__":
    run(main)
