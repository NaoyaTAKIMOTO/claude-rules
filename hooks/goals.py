"""目標の木(docs/goals.md)を読む部品。書式は rules/goals.md。Python 3.9 でも動く書き方にする。

形だけを見る。中身が正しいか(難所の見立てなど)は判定しない(2026-12-02 の hooks の設計の非ゴール)。
"""
import datetime
import os
import re
from typing import List, NamedTuple, Optional, Set

GOALS_PATH = "docs/goals.md"
LOG_PATH = "docs/log.md"
PLAN_RE = re.compile(r"^docs/plans/[^/]+\.md$")
# 最終更新からこの日数を超えた難所を、放置されたとみなす(計画書 docs/plans/2026-12-14-pm-agent.md の初期値)
STALE_DAYS = 14
# 中身のない値。欄を埋めるだけの記述を通さない
PLACEHOLDERS = {"", "特になし", "なし", "未定", "未記入", "あとで", "後で", "tbd", "todo", "-", "…", "...", "?", "?"}

HEAD_RE = re.compile(r"^##\s+(G\d+)\b(.*)$")
GOAL_RE = re.compile(r"^\s*大目的\s*[::]\s*(.*)$")
FIELD_RE = re.compile(r"^-\s+([^::]+?)\s*[::]\s*(.*)$")
SUB_RE = re.compile(r"^\s{2,}-\s+(.*)$")
HARD_RE = re.compile(r"^(G\d+-H\d+)\s*[::]\s*(.*?)\s*[((]\s*最終更新\s*([^))]*?)\s*[))]\s*$")
CAND_RE = re.compile(r"^(G\d+-[A-Z])\s*[::]\s*(.*)$")
CHOSEN_RE = re.compile(r"^選んだもの\s*[::]\s*(.*)$")
# 計画書の中の枝の参照。日本語の文に続けて書いても拾えるよう、英数字だけを境にする
REF_RE = re.compile(r"(?<![A-Za-z0-9])(G\d+-(?:H\d+|[A-Z]))(?![A-Za-z0-9])")


class HardSpot(NamedTuple):
    id: str
    text: str
    updated: Optional[datetime.date]


class Goal(NamedTuple):
    id: str
    title: str
    fields: dict  # 欄の名前 → 値
    hard: List[HardSpot]
    candidates: List[str]  # 候補の ID
    chosen: Optional[str]  # 「選んだもの」の値
    errors: List[str]


def empty(value: str) -> bool:
    return value.strip().lower() in PLACEHOLDERS


def parse_date(s: str) -> Optional[datetime.date]:
    try:
        return datetime.datetime.strptime(s.strip(), "%Y-%m-%d").date()
    except ValueError:
        return None


def _parse_goal(gid: str, rest: str, lines: List[str]) -> Goal:
    errors = []  # type: List[str]
    m = GOAL_RE.match(rest)
    title = m.group(1).strip() if m else ""
    if not m:
        errors.append("## %s: 見出しは「## %s 大目的: …」と書く" % (gid, gid))
    elif empty(title):
        errors.append("## %s: 大目的が空か、中身のない値(特になし・未定など)" % gid)
    fields, hard, cands = {}, [], []  # type: dict, List[HardSpot], List[str]
    chosen = None
    section = None
    for line in lines:
        fm = FIELD_RE.match(line)
        if fm:
            name, value = fm.group(1).strip(), fm.group(2).strip()
            section = "中目的の候補" if name.startswith("中目的の候補") else name
            fields[section] = value
            continue
        sm = SUB_RE.match(line)
        if not sm or section not in ("難所", "中目的の候補"):
            continue
        item = sm.group(1).strip()
        if section == "難所":
            hm = HARD_RE.match(item)
            if not hm:
                errors.append("%s: 難所は「%s-H1: … (最終更新 YYYY-MM-DD)」と書く: %s" % (gid, gid, item))
                continue
            hid, text, date = hm.group(1), hm.group(2), parse_date(hm.group(3))
            if empty(text):
                errors.append("%s: 中身がない" % hid)
            if date is None:
                errors.append("%s: 最終更新の日付が YYYY-MM-DD でない: %s" % (hid, hm.group(3)))
            hard.append(HardSpot(hid, text, date))
        else:
            cm, ch = CAND_RE.match(item), CHOSEN_RE.match(item)
            if ch:
                chosen = ch.group(1).strip()
            elif cm:
                parts = [p.strip() for p in cm.group(2).split("/")]
                if len(parts) < 3 or any(empty(p) for p in parts[:1]) or any(not p for p in parts):
                    errors.append("%s: 候補は「%s: 中身 / 効く難所 / 費用」と書く" % (cm.group(1), cm.group(1)))
                cands.append(cm.group(1))
    for name in ("測り方", "優先の順"):
        if name not in fields or empty(fields[name]):
            errors.append("%s: 「- %s: …」がないか、中身のない値(特になし・未定など)" % (gid, name))
    if "優先の順" in fields and not empty(fields["優先の順"]) and "より" not in fields["優先の順"]:
        errors.append("%s: 優先の順は「〇〇より△△を優先する」と書く" % gid)
    if "難所" not in fields:
        errors.append("%s: 「- 難所:」がない" % gid)
    elif not hard:
        errors.append("%s: 難所が1つもない" % gid)
    if "中目的の候補" not in fields:
        errors.append("%s: 「- 中目的の候補:」がない" % gid)
    elif len(cands) < 2:
        errors.append("%s: 中目的の候補は2つ以上並べる" % gid)
    if "中目的の候補" in fields:
        if chosen is None:
            errors.append("%s: 「選んだもの: %s-A。B を選ばない理由: …」がない" % (gid, gid))
        else:
            first = re.match(r"(G\d+-[A-Z])", chosen)
            if not first or first.group(1) not in cands:
                errors.append("%s: 選んだものが、並べた候補(%s)のどれでもない" % (gid, ", ".join(cands)))
            if "理由" not in chosen:
                errors.append("%s: 選んだものに、ほかを選ばない理由がない" % gid)
    seen = set()  # type: Set[str]
    for i in [h.id for h in hard] + cands:
        if not i.startswith(gid + "-"):
            errors.append("%s: %s の下にあるので %s- で始める" % (i, gid, gid))
        if i in seen:
            errors.append("%s: ID が重なっている" % i)
        seen.add(i)
    return Goal(gid, title, fields, hard, cands, chosen, errors)


def parse(text: str) -> List[Goal]:
    """「## G<n>」の節を読む。G で始まらない節(解けた難所など)は読まない。"""
    goals = []  # type: List[Goal]
    cur = None  # type: Optional[list]
    for line in text.splitlines():
        if line.startswith("## "):
            if cur:
                goals.append(_parse_goal(*cur))
            m = HEAD_RE.match(line)
            cur = [m.group(1), m.group(2), []] if m else None
            if not m and "大目的" in line:
                cur = None
                goals.append(Goal("?", "", {}, [], [], None,
                                  ["見出しは「## G1 大目的: …」と書く: %s" % line.strip()]))
        elif cur:
            cur[2].append(line)
    if cur:
        goals.append(_parse_goal(*cur))
    return goals


def check_text(text: str) -> List[str]:
    goals = parse(text)
    errors = [e for g in goals for e in g.errors]
    if not any(g.id != "?" for g in goals):
        errors.append("「## G1 大目的: …」の節が1つもない")
    ids = [g.id for g in goals if g.id != "?"]
    errors += ["## %s: 大目的の ID が重なっている" % i for i in sorted({i for i in ids if ids.count(i) > 1})]
    return errors


def branch_ids(text: str) -> Set[str]:
    """計画書が指してよい枝(難所と中目的の候補の ID)。"""
    return {i for g in parse(text) for i in [h.id for h in g.hard] + g.candidates}


def refs(text: str) -> Set[str]:
    return set(REF_RE.findall(text))


def stale(text: str, today: datetime.date, days: int = STALE_DAYS) -> List[HardSpot]:
    return [h for g in parse(text) for h in g.hard
            if h.updated is not None and (today - h.updated).days > days]


def read(path: str) -> Optional[str]:
    try:
        with open(path, encoding="utf-8") as f:
            return f.read()
    except (OSError, UnicodeDecodeError):
        return None
