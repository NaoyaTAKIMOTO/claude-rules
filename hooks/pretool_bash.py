"""PreToolUse(Bash)の hook。自分のリポジトリで、rules/guards.md の操作を止めるか、止めずに知らせる。"""
import os
import re
import shlex
import subprocess
import sys
from typing import List, Optional, Tuple

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import goals  # noqa: E402
import start  # noqa: E402
from common import (RepoInfo, emit_context, emit_deny, git, guard_text, read_event, repo_info,  # noqa: E402
                    run)

PUNCT = "();<>|&\n"
SEP_CHARS = set(";&|\n()")
REDIRECTS = {">", ">>", "<", "<<", ">&", "<&", "&>", ">|", "&>>"}
MEDIA_EXT = {"mp4", "mov", "m4v", "webm", "avi", "mkv", "mp3", "wav", "m4a", "aac", "flac",
             "ogg", "aiff"}
GIT_OPTS_WITH_VALUE = {"-C", "-c", "--git-dir", "--work-tree", "--namespace", "--exec-path"}

COMMIT_OPTS_WITH_VALUE = {"-m", "--message", "-F", "--file", "-C", "--reuse-message", "-c", "--reedit-message",
                          "--author", "--date", "-t", "--template", "--fixup", "--squash", "--trailer", "--cleanup"}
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


def commit_paths(root: str, here: str, args: List[str]) -> List[str]:
    """`git commit <args>` で名前を挙げたファイル。"""
    paths, i = [], 0
    while i < len(args):
        a = args[i]
        if a == "--":
            paths += args[i + 1:]
            break
        if a in COMMIT_OPTS_WITH_VALUE or re.match(r"-[^-mFCct]*[mFCct]$", a):
            i += 1  # 次は値(-am のようにまとめた書き方も含む)
        elif a and not a.startswith("-"):
            paths.append(a)
        i += 1
    return added_files(root, here, paths) if paths else []


def gate_text(key: str, branch: str, lines: List[str]) -> str:
    return "%s\n対象: %s\n%s" % (guard_text(key), branch, "\n".join("- " + x for x in lines))


def check_start(info: RepoInfo, args: List[str], files: List[str], made: int,
                notes: List[str]) -> Optional[str]:
    """着手の条件(rules/start.md)。made は、同じコマンドの前段で済ませたコードのコミットの数。"""
    if info.is_rules_repo or "--dry-run" in args:
        return None
    if goals.LOG_PATH not in files:
        hits = [h for p in sorted({f for f in files if start.is_plan(f)}) for h in start.moved(
            git(info.root, "show", "HEAD:" + p) or "", goals.read(os.path.join(info.root, p)) or "")]
        if hits:
            start.record("deny", "start-moved", info.root, info.branch or "")
            return gate_text("start-moved", info.branch or "", hits)
    if not info.branch or not start.FEAT_RE.match(info.branch):
        return None
    amend = "--amend" in args
    if not any(start.is_code(f) for f in files):
        return None  # 文書と試験だけのコミットは止めない
    if git(info.root, "rev-parse", "--verify", "-q", "MERGE_HEAD") is not None:
        return None  # マージの途中のコミットは数えない
    exists = git(info.root, "rev-parse", "--verify", "-q", "refs/heads/" + info.branch) is not None
    work = start.work(info, info.branch if exists else "HEAD")
    if work is None:
        return None
    here = git(info.root, "symbolic-ref", "--short", "-q", "HEAD") == info.branch or not exists
    texts = start.plan_texts(info.root, None if here else info.branch, tuple(files))
    sec = start.find(texts, info.branch)
    lack = (start.missing(sec, start.branch_ids(info.root)) if sec
            else ["計画書に「## 着手の条件: %s」の節がない(%s)" % (info.branch, "・".join(start.REQUIRED))])
    if not lack:
        return None
    count = work.code + made + (0 if amend and work.head_is_code else 1)
    if count <= start.FREE_COMMITS or work.old:
        start.record("notice", "start-missing", info.root, info.branch)
        notes.append(gate_text("start-missing", info.branch, lack))
        return None
    start.record("deny", "start-gate", info.root, info.branch)
    return gate_text("start-gate", info.branch, lack)


def check_commit(info: RepoInfo, args: List[str], staged_extra: List[str], notes: List[str],
                 here: str, made: Optional[int]) -> Tuple[Optional[str], bool]:
    """止める理由と、コードのコミットかどうか。made が None でなければ、同じコマンドの前段でコミットしている。"""
    b = info.branch
    if b and (b == info.integration
              or (b in MAIN_BRANCHES and info.integration and not info.is_rules_repo)):
        return guard_text("direct-commit"), False
    files = []  # type: List[str]
    if made is None:  # 前段でコミットしていれば、前からステージされていたものはもうない
        files = (git(info.root, "diff", "--cached", "--name-only", "--diff-filter=d") or "").splitlines()
    files += staged_extra + commit_paths(info.root, here, args)
    if any(a == "--all" or short_flag(a, "a") for a in args):
        files += changed(info.root, untracked=False)
    if any(f.rsplit(".", 1)[-1].lower() in MEDIA_EXT for f in files if "." in f):
        return guard_text("media"), False
    reason = check_goals(info.root, files, notes) or check_start(info, args, files, made or 0, notes)
    return reason, any(start.is_code(f) for f in files)


def option_value(args: List[str], *names: str) -> Optional[str]:
    for i, a in enumerate(args):
        if a in names and i + 1 < len(args):
            return args[i + 1]
        if a.startswith("--") and "=" in a and a.split("=", 1)[0] in names:
            return a.split("=", 1)[1]
    return None


def pr_head(root: str, args: List[str]) -> Optional[str]:
    """`gh pr merge <args>` の PR の head のブランチ。調べられなければ None。"""
    target = args[:1] if args and not args[0].startswith("-") else []
    try:
        r = subprocess.run(["gh", "pr", "view"] + target + ["--json", "headRefName", "-q", ".headRefName"],
                           cwd=root, capture_output=True, text=True, timeout=5)  # hook の制限時間(10秒)より短くする
    except (OSError, subprocess.SubprocessError):
        return None
    return (r.stdout.strip() or None) if r.returncode == 0 else None


def check_result(info: RepoInfo, sub: str, args: List[str], notes: List[str]) -> Optional[str]:
    """PR を作る・マージするときに、合格ラインと比べた結果があるかを見る。"""
    if info.is_rules_repo:
        return None
    merge = sub == "merge"
    known = pr_head(info.root, args) if merge else option_value(args, "--head", "-H") or info.branch
    head = known or info.branch  # PR を調べられなければ今のブランチとみなし、止めずに知らせるだけにする
    if not head:
        return None
    if known and start.SPIKE_RE.match(head):
        start.record("deny", "spike-pr", info.root, head)
        return guard_text("spike-pr")
    if not start.FEAT_RE.match(head):
        return None
    refs = ["refs/remotes/origin/" + head, "refs/heads/" + head]
    ref = next((r for r in (refs if merge else refs[::-1])
                if git(info.root, "rev-parse", "--verify", "-q", r) is not None), None)
    work = start.work(info, ref) if ref else None
    if ref is None or work is None:
        if merge:
            notes.append(gate_text("start-result-note", head, ["手元にブランチがなく、確かめられなかった"]))
        return None
    if work.code <= start.FREE_COMMITS or start.result_ok(start.find(start.plan_texts(info.root, ref), head)):
        return None
    lack = ["「- 結果: 達成(または未達)と実測の値」がない(push していなければ push する)"]
    if merge and known and not work.old:
        start.record("deny", "start-result", info.root, head)
        return gate_text("start-result", head, lack)
    start.record("notice", "start-result-note", info.root, head)
    notes.append(gate_text("start-result-note", head, lack))
    return None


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
    made = {}  # type: dict  # リポジトリ → 前段で済ませたコードのコミットの数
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
                reason, code = check_commit(info, args, added.pop(info.root, []), notes, here,
                                            made.get(info.root))
                made[info.root] = made.get(info.root, 0) + int(code and "--amend" not in args)
        elif seg[0] == "gh" and seg[1:3] in (["pr", "merge"], ["pr", "create"]):
            info = repo_info(loc)
            if info and info.own:
                reason = ((check_merge(info, seg[3:]) if seg[2] == "merge" else None)
                          or check_result(info, seg[2], seg[3:], notes))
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
