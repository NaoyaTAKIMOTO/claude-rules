"""着手の条件(目的・評価指標・合格ラインなど)を計画書から読む部品。書式は rules/start.md。Python 3.9 でも動く書き方にする。

形だけを見る。指標が妥当か、本当に合意したかは判定しない(計画書 docs/plans/2026-12-28-start-gate.md の「できないこと」)。
"""
import datetime
import json
import os
import re
import sys
from typing import Dict, List, NamedTuple, Optional, Tuple

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import goals  # noqa: E402
from common import RepoInfo, git  # noqa: E402

# この日より前に始めた feat は、止めずに知らせるだけにする。main に入れる日に合わせる
SINCE = "2026-12-28"
FREE_COMMITS = 2  # コードのコミットがこの数までは、止めずに知らせる
PLAN_DIRS = ("docs/plans/", "docs/implementation-plans/", "docs/superpowers/plans/")
FEAT_RE = re.compile(r"^(feat|claude|NaoyaTAKIMOTO)/.")
SPIKE_RE = re.compile(r"^spike/.")
# コードとして数えないファイル。今の値(2026-12-28)を測ったときと同じ範囲にして、導入の前後を比べられるようにする
NONCODE_RE = re.compile(
    r"\.(md|html?|txt|png|jpe?g|gif|svg|webp|ico|pdf|csv|jsonl?|lock|mp4|mov|wav|mp3|m4a|glb|vrm|fbx|stl|step"
    r"|fcstd|pptx|npz|parquet)$|(^|/)docs/|test|(^|/)\.gitignore$|-lock\.", re.I)

REQUIRED = ("目的", "本筋", "先行事例", "評価指標", "今の値", "合格ライン", "やめる条件", "合意")
# この日までに合意した条件には「本筋」を求めない。欄を足した日に進んでいた feat を止めないため
MAINLINE_AFTER = "2026-12-28"
FROZEN = ("評価指標", "合格ライン", "やめる条件")  # 合意のあとで変えるなら理由を残すもの
FIELDS = REQUIRED + ("仮説", "比較対象", "結果", "例外")
HEAD_RE = re.compile(r"^(#{1,6})\s+(.*?)\s*$")
START_RE = re.compile(r"^着手の条件\s*[::]\s*`?([^\s`]+)`?$")
FIELD_RE = re.compile(r"^-\s+\**(%s)\**\s*[::]\**\s*(.*)$" % "|".join(FIELDS))
DATE_RE = re.compile(r"\d{4}-\d{2}-\d{2}")
WAIT_RE = re.compile(r"測定待ち\s*[::]?\s*(\d{4}-\d{2}-\d{2})")
SEARCHED_RE = re.compile(r"調べた範囲\s*[::]\s*[^\s))]")
APPROVED_RE = re.compile(r"[((]\s*承認\s*(\d{4}-\d{2}-\d{2})\s*[))]")
# これらの語だけでできた合格ラインは「テストが通る」と言っているだけで、目的に届いたかを分けられない
TESTS_ONLY_RE = re.compile(
    r"(?:テスト|試験|単体|結合|契約|型検査|型チェック|ビルド|e2e|ci|lint|build|tests?|pass(?:es)?|green|"
    r"すべて|全て|全部|全|通る|通ること|通過|成功|合格|緑|する|こと|になる|が|は|も|と|で|に|の|[\s、。・,./+&])+", re.I)


class Section(NamedTuple):
    branch: str
    fields: Dict[str, str]


def parse(text: str) -> List[Section]:
    """「## 着手の条件: <ブランチ>」の節を読む。``` の囲みの中は見本なので読まない。"""
    out = []  # type: List[Section]
    cur, level, name, fence = None, 0, None, False  # type: Optional[Section], int, Optional[str], bool
    for line in text.splitlines():
        if line.lstrip().startswith(("```", "~~~")):
            fence = not fence
            continue
        if fence:
            continue
        head = HEAD_RE.match(line)
        if head:
            m = START_RE.match(head.group(2))
            if m:
                cur, level, name = Section(m.group(1), {}), len(head.group(1)), None
                out.append(cur)
            elif len(head.group(1)) <= level:
                cur = None
            continue
        if cur is None:
            continue
        fm = FIELD_RE.match(line)
        if fm:
            name = fm.group(1)
            cur.fields[name] = fm.group(2).strip()
        elif name and line.strip():  # 下の行の箇条書きや表も、その欄の値に含める
            cur.fields[name] = (cur.fields[name] + "\n" + line.strip()).strip()
    return out


def _blank(value: str) -> bool:
    return goals.empty(value) or goals.empty(value.strip("-*|・ \n"))


def _date(value: str) -> bool:
    return any(goals.parse_date(d) for d in DATE_RE.findall(value))


def _before_mainline(fields: Dict[str, str]) -> bool:
    """「本筋」の欄を足す前に合意した条件か。合意し直したら新しい日付で見る。"""
    days = [d for d in DATE_RE.findall(fields.get("合意", "")) if goals.parse_date(d)]
    return bool(days) and max(days) <= MAINLINE_AFTER


def exempt(sec: Section) -> bool:
    """ユーザーが例外を認めたか。理由と承認の日付の両方が要る。"""
    value = sec.fields.get("例外", "")
    m = APPROVED_RE.search(value)
    return bool(m and goals.parse_date(m.group(1)) and not _blank(APPROVED_RE.sub("", value)))


def missing(sec: Section, ids: Optional[set] = None) -> List[str]:
    """足りない項目。ids は docs/goals.md の枝(なければ空)。"""
    if exempt(sec):
        return []
    f = sec.fields
    out = []
    if "例外" in f:
        out.append("例外: 「理由(承認 YYYY-MM-DD)」と書く")
    for name in REQUIRED:
        value = f.get(name, "")
        if name == "本筋" and name not in f and _before_mainline(f):
            continue
        if _blank(value):
            out.append("%s: ないか、中身のない値(特になし・未定など)" % name)
        elif name == "目的" and ids and not goals.refs(value) & ids:
            out.append("目的: docs/goals.md の枝(%s)を指す" % ", ".join(sorted(ids)))
        elif name == "先行事例" and not re.search(r"https?://", value) and not SEARCHED_RE.search(value):
            out.append("先行事例: 出典の URL を書く。見つからなければ「見つからなかった(調べた範囲: …)」と書く")
        elif name == "合格ライン" and TESTS_ONLY_RE.fullmatch(value):
            out.append("合格ライン: 「テストが通る」だけでなく、目的に届いたかを分ける条件を書く")
        elif name == "合意" and not _date(value) and "定期実行" not in value:
            out.append("合意: ユーザーが合意した日(YYYY-MM-DD)を書く")
    for a, b in (("仮説", "比較対象"), ("比較対象", "仮説")):
        if a in f and _blank(f.get(b, "")):
            out.append("%s: 実験では仮説と比較対象の両方を書く" % b)
    return out


def result_ok(sec: Optional[Section]) -> bool:
    """合格ラインと比べた結果(達成 / 未達 と実測)か、「測定待ち YYYY-MM-DD」があるか。"""
    if sec is None:
        return False
    if exempt(sec):
        return True
    value = sec.fields.get("結果", "")
    wait = WAIT_RE.search(value)
    if wait and goals.parse_date(wait.group(1)):
        return True
    return bool(re.search("達成|未達", value)) and not _blank(re.sub(r"達成|未達|[\s、。::]", "", value))


def moved(old: str, new: str) -> List[str]:
    """合意のあとで書き換えたか消した項目(「feat/a の合格ライン」の形)。"""
    now = {s.branch: s.fields for s in parse(new)}
    out = []
    for s in parse(old):
        if not _date(s.fields.get("合意", "")):
            continue
        for name in FROZEN:
            before = s.fields.get(name, "")
            if before and before != now.get(s.branch, {}).get(name, ""):
                out.append("%s の%s" % (s.branch, name))
    return out


def is_plan(path: str) -> bool:
    return path.endswith(".md") and path.startswith(PLAN_DIRS)


def is_code(path: str) -> bool:
    return not NONCODE_RE.search(path)


def plan_texts(root: str, ref: Optional[str] = None,
               extra: Tuple[str, ...] = ()) -> List[Tuple[str, str]]:
    """計画書のパスと中身。ref がなければ作業ツリーから読む。git に入れていないものは、extra にあるときだけ読む。"""
    if ref:
        # 計画書が多いリポジトリでも速いように、着手の条件があるものだけを読む
        hits = git(root, "grep", "-l", "-z", "-F", "着手の条件", ref, "--", *PLAN_DIRS) or ""
        paths = [h.split(":", 1)[1] for h in hits.split("\0") if ":" in h]
        pairs = [(p, git(root, "show", "%s:%s" % (ref, p))) for p in sorted(paths) if is_plan(p)]
    else:
        paths = (git(root, "ls-files", "-z", "--", *PLAN_DIRS) or "").split("\0")
        pairs = [(p, goals.read(os.path.join(root, p))) for p in sorted(set(paths) | set(extra)) if is_plan(p)]
    return [(p, t) for p, t in pairs if t]


def find(texts: List[Tuple[str, str]], branch: str) -> Optional[Section]:
    """そのブランチの節。複数あれば、足りない項目が一番少ないもの。"""
    secs = [s for _, t in texts for s in parse(t) if s.branch == branch]
    return min(secs, key=lambda s: len(missing(s))) if secs else None


def branch_ids(root: str) -> set:
    return goals.branch_ids(goals.read(os.path.join(root, goals.GOALS_PATH)) or "")


class Work(NamedTuple):
    code: int  # コードを変えたコミットの数
    head_is_code: bool
    old: bool  # 導入(SINCE)より前に始めた


def work(info: RepoInfo, ref: str) -> Optional[Work]:
    """統合ブランチ(なければ main / master)との分かれ目から後の、マージ以外のコミット。数えられなければ None。"""
    base = []
    for name in ([info.integration] if info.integration else []) + ["main", "master"]:
        for r in ("refs/heads/" + name, "refs/remotes/origin/" + name):
            if git(info.root, "rev-parse", "--verify", "-q", r) is not None:
                base.append(r)
    if not base:
        return None
    out = git(info.root, "log", "--no-merges", "--name-only", "--date=short",
              "--format=%x01%H %ad", ref, "--not", *base)
    if out is None:
        return None
    commits = [c.strip().splitlines() for c in out.split("\x01") if c.strip()]
    flags = [any(is_code(p) for p in c[1:] if p) for c in commits]
    head = git(info.root, "rev-parse", ref)
    since = os.environ.get("CLAUDE_RULES_GATE_SINCE") or SINCE
    return Work(sum(flags), bool(commits and commits[0][0].split()[0] == head and flags[0]),
                any(c[0].split()[1] < since for c in commits))


def record(kind: str, reason: str, root: str, branch: str) -> None:
    """止めた・知らせた記録。誤って止めた回数をあとで数えるため。コードや文面は残さず、書けなくても止めない。"""
    path = os.environ.get("CLAUDE_RULES_GATE_LOG") or os.path.expanduser("~/.claude/claude-rules-gate.jsonl")
    row = {"time": datetime.datetime.now().isoformat(timespec="seconds"), "kind": kind,
           "reason": reason, "repo": os.path.basename(root), "branch": branch}
    try:
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "a", encoding="utf-8") as f:
            f.write(json.dumps(row, ensure_ascii=False) + "\n")
    except OSError:
        pass


def overdue(root: str, today: datetime.date) -> List[Tuple[str, str, str]]:
    """「測定待ち」の日付を過ぎた節(ブランチ・日付・計画書)。"""
    out = []
    for path, text in plan_texts(root):
        for s in parse(text):
            m = WAIT_RE.search(s.fields.get("結果", ""))
            day = goals.parse_date(m.group(1)) if m else None
            if day and day < today:
                out.append((s.branch, m.group(1), path))
    return out
