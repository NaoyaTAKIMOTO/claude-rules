#!/usr/bin/env bash
# bin/review-page の試験。HOME と REVIEW_PAGES_ROOT を一時フォルダにして確かめる。
# CI(Ubuntu)でも動くよう、日付や plist の確認は python で行う。
set -u
cd "$(dirname "$0")"
here=$PWD
RP="$here/bin/review-page"
fail=0
work=$(mktemp -d) || exit 1
trap 'rm -rf -- "${work:?}"' EXIT
export HOME="$work/home" REVIEW_PAGES_ROOT="$work/home/review-pages"
mkdir -p "$HOME"
root=$REVIEW_PAGES_ROOT
# 分をまたいでも n2 が揺れないよう、作成時刻を今日の 12:00 に固定する
REVIEW_PAGE_NOW="$(python3 -c 'import datetime as d; print(d.date.today().isoformat())')-1200"
export REVIEW_PAGE_NOW
g() { git -c user.name=t -c user.email=t@example.com "$@"; }
ok() { echo "ok($1)"; }
ng() { echo "NG($1): $2"; fail=1; }
has() { case "$3" in *"$2"*) ;; *) ng "$1" "「$2」がない: $3" ;; esac; }
hasnt() { case "$3" in *"$2"*) ng "$1" "「$2」がある: $3" ;; esac; }

# --- new ---
d1=$(cd "$work" && "$RP" new "計測 の確認" --repo demo 2>&1)
case "$d1" in "$root/demo/"*-計測-の確認) ;; *) ng n1 "パスが違う: $d1" ;; esac
grep -qF '<title>計測 の確認</title>' "$d1/index.html" 2>/dev/null || ng n1b "index.html に title がない"
d2=$(cd "$work" && "$RP" new "計測 の確認" --repo demo 2>&1)
case "$d2" in *-計測-の確認-2) ;; *) ng n2 "2回目に -2 が付かない: $d2" ;; esac
g init -q -b main "$work/myrepo" && echo x > "$work/myrepo/f" && g -C "$work/myrepo" add . && g -C "$work/myrepo" commit -qm i
g -C "$work/myrepo" worktree add -q "$work/wt-x" -b feat/x
d3=$(cd "$work/wt-x" && "$RP" new テスト 2>&1)
case "$d3" in "$root/myrepo/"*) ;; *) ng n3 "worktree で本体の名前にならない: $d3" ;; esac
d4=$(cd "$work" && "$RP" new "a/b" --repo demo 2>&1)
case "$d4" in *-a-b) ;; *) ng n4 "/ が - にならない: $d4" ;; esac

# --- publish ---
(cd "$work" && "$RP" publish "$d1" > /dev/null 2>&1); rc=$?
[ "$rc" -eq 2 ] || ng p1 ".base-url なしで終了コード 2 にならない: $rc"
printf 'https://h.ts.net:8447\n' > "$root/.base-url"
url=$("$RP" publish "$d1" 2>&1)
case "$url" in https://h.ts.net:8447/demo/*%E8%A8%88*/) ;; *) ng p2 "URL が違う: $url" ;; esac
[ -f "$root/index.html" ] || ng p2b "一覧がない"
idx=$(cat "$root/index.html" 2>/dev/null)
has p2c "計測 の確認" "$idx"; has p2d "テスト" "$idx"
# 新しい方(名前の大きい方)が先に並ぶ
python3 - "$root/index.html" "$(basename "$d1")" "$(basename "$d2")" <<'PY' || ng p2e "新しい順でない"
import sys, urllib.parse
s = open(sys.argv[1], encoding="utf-8").read()
a, b = (urllib.parse.quote(x) + '/"' for x in sys.argv[2:4])
sys.exit(0 if 0 <= s.find(b) < s.find(a) else 1)
PY
hasnt p2f ".base-url" "$idx"

# --- prune ---
old=$(python3 -c 'import datetime as d; print((d.date.today()-d.timedelta(days=40)).isoformat())')
mkdir -p "$root/demo/$old-0900-古い" && echo '<title>古い</title>' > "$root/demo/$old-0900-古い/index.html"
"$RP" prune --days 30 --dry-run > "$work/dry.txt" 2>&1
[ -d "$root/demo/$old-0900-古い" ] || ng r1 "dry-run で消えた"
has r1b "古い" "$(cat "$work/dry.txt")"
"$RP" prune --days 30 > /dev/null 2>&1
[ -d "$root/demo/$old-0900-古い" ] && ng r1c "40日前のページが消えない"
[ -d "$d1" ] || ng r1d "今日のページが消えた"
hasnt r1e "古い" "$(cat "$root/index.html")"

[ "$fail" -eq 0 ] && echo OK
exit "$fail"
