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
# ひな形に回答欄があり、./answers に送り、開き直したら answers.json から前の回答を出す
tpl=$(cat "$d1/index.html" 2>/dev/null)
has n5 'id="answer"' "$tpl"; has n5b "'answers'" "$tpl"; has n5c "answers.json" "$tpl"
# 質問ごとに答え方を変えられる(選択肢の差し替え・複数選択・記述だけ)
has n6 "dataset.choices" "$tpl"; has n6b "dataset.multi" "$tpl"; has n6c "dataset.type" "$tpl"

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

# --- serve ---
port=$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1])')
"$RP" serve --port "$port" --root "$root" > "$work/serve.log" 2>&1 &
spid=$!
for _ in $(seq 50); do curl -s -o /dev/null "http://127.0.0.1:$port/" && break; sleep 0.1; done
u="http://127.0.0.1:$port"
code() { curl -s --path-as-is -o "$work/body" -w '%{http_code}' "$@"; }
rel=$(python3 -c 'import sys,urllib.parse; print(urllib.parse.quote(sys.argv[1]))' "demo/$(basename "$d1")")
[ "$(code "$u/$rel/index.html")" = 200 ] || ng s1 "日本語のパスが 200 にならない"
head -c 1000 /dev/zero > "$d1/a.bin"
c=$(curl -s -o "$work/body" -D "$work/hdr" -w '%{http_code}' -H 'Range: bytes=0-99' "$u/$rel/a.bin")
[ "$c" = 206 ] || ng s2 "Range に 206 を返さない: $c"
grep -qi '^content-range: bytes 0-99/1000' "$work/hdr" || ng s2b "Content-Range が違う: $(cat "$work/hdr")"
[ "$(wc -c < "$work/body" | tr -d ' ')" = 100 ] || ng s2c "本体が 100 バイトでない"
grep -qi '^accept-ranges: bytes' "$work/hdr" || ng s2d "Accept-Ranges がない"
[ "$(code -H 'Range: bytes=900-' "$u/$rel/a.bin")" = 206 ] || ng s3 "bytes=900- が 206 でない"
[ "$(wc -c < "$work/body" | tr -d ' ')" = 100 ] || ng s3b "bytes=900- の本体が 100 バイトでない"
[ "$(code -H 'Range: bytes=5000-' "$u/$rel/a.bin")" = 416 ] || ng s3c "範囲外が 416 でない"
[ "$(code "$u/$rel/a.bin")" = 200 ] || ng s3d "Range なしが 200 でない"
[ "$(wc -c < "$work/body" | tr -d ' ')" = 1000 ] || ng s3e "Range なしの本体が 1000 バイトでない"
echo secret > "$HOME/secret.txt"
for p in "/../secret.txt" "/%2e%2e/secret.txt" "/demo/../../secret.txt"; do
  code "$u$p" > /dev/null; grep -q secret "$work/body" && ng s4 "root の外が読める: $p"
done
[ "$(code "$u/.base-url")" = 404 ] || ng s4b ".base-url が 404 でない"
# DNS rebinding を防ぐ: 知らない Host は 403。127.0.0.1・localhost・.base-url のホストは通す
[ "$(code -H "Host: evil.example:$port" "$u/")" = 403 ] || ng h1 "知らない Host に 403 を返さない"
[ "$(code -H "Host: localhost:$port" "$u/")" = 200 ] || ng h2 "localhost が通らない"
[ "$(code -H "Host: h.ts.net:8447" "$u/")" = 200 ] || ng h3 ".base-url のホストが通らない"
[ "$(code -H "Host: H.TS.NET" "$u/")" = 200 ] || ng h4 "大文字・ポートなしのホストが通らない"
# iOS Safari が再生できる Content-Type を返す(macOS の mimetypes は .m4a を audio/mp4a-latm にする)
for pair in "v.m4a audio/mp4" "v.mp4 video/mp4" "v.mov video/quicktime" "v.mp3 audio/mpeg"; do
  set -- $pair; : > "$d1/$1"
  ct=$(curl -s -o /dev/null -w '%{content_type}' "$u/$rel/$1")
  [ "$ct" = "$2" ] || ng s6 "$1 の Content-Type が $2 でない: $ct"
done
lan=$(python3 -c 'import socket
s=socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
try:
    s.connect(("192.0.2.1", 9)); print(s.getsockname()[0])
except OSError:
    pass')
if [ -n "$lan" ] && [ "${lan#127.}" = "$lan" ]; then
  curl -s -o /dev/null --max-time 2 "http://$lan:$port/" && ng s5 "LAN の IP($lan)から読める"
else
  echo "注意(s5): LAN の IP が取れず、確かめていない"
fi

# --- 回答(POST /<リポジトリ>/<ページ>/answers) ---
J='{"items":[{"q":"ボタンが押せる","result":"ok","note":""},{"q":"色が合う","result":"ng","note":"少し暗い"}],"comment":"全体に良い"}'
post() { curl -s --path-as-is -o "$work/body" -w '%{http_code}' -X POST "$@"; }
o="Origin: http://127.0.0.1:$port"; cj="Content-Type: application/json"
(cd "$work" && "$RP" answers "$d1" > "$work/ans.out" 2>&1); rc=$?
[ "$rc" -eq 3 ] || ng a0 "回答がないのに終了コード 3 でない: $rc"
c=$(post -H "$o" -H "$cj" --data "$J" "$u/$rel/answers")
[ "$c" = 200 ] || ng a1 "回答の保存が 200 でない: $c $(cat "$work/body")"
python3 - "$d1/answers.json" <<'PY' || ng a1b "answers.json の中身が違う"
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
sys.exit(0 if d["items"][1]["note"] == "少し暗い" and d.get("received") else 1)
PY
[ "$(code "$u/$rel/answers.json")" = 200 ] || ng a2 "answers.json が読めない(開き直したときに前の回答を出せない)"
cp "$d1/answers.json" "$work/saved.json" 2>/dev/null
[ "$(post -H "Origin: https://evil.example" -H "$cj" --data '{"x":1}' "$u/$rel/answers")" = 403 ] || ng a3 "知らない Origin を 403 にしない"
[ "$(post -H "$cj" --data '{"x":1}' "$u/$rel/answers")" = 403 ] || ng a4 "Origin なしを 403 にしない"
[ "$(post -H "$o" -H "Content-Type: text/plain" --data '{"x":1}' "$u/$rel/answers")" = 415 ] || ng a5 "JSON 以外を 415 にしない"
python3 -c 'print("{\"a\":\"" + "x"*70000 + "\"}")' > "$work/big.json"
[ "$(post -H "$o" -H "$cj" --data-binary @"$work/big.json" "$u/$rel/answers")" = 413 ] || ng a6 "64KB を超えても 413 にしない"
[ "$(post -H "$o" -H "$cj" --data 'not json' "$u/$rel/answers")" = 400 ] || ng a7 "壊れた JSON を 400 にしない"
[ "$(post -H "$o" -H "$cj" --data '[1]' "$u/$rel/answers")" = 400 ] || ng a7b "配列を 400 にしない"
cmp -s "$d1/answers.json" "$work/saved.json" || ng a7c "断った要求で answers.json が変わった"
for p in "/demo/nope/answers" "/answers" "/demo/answers" "/demo/../demo/$(basename "$d1")/answers" "/.x/y/answers" "/$rel/index.html"; do
  c=$(post -H "$o" -H "$cj" --data '{"x":1}' "$u$p"); [ "$c" = 404 ] || ng a8 "ページの回答口でない $p が 404 でない: $c"
done
grep -q 'id="answer"' "$d1/index.html" || ng a8b "index.html が上書きされた"
[ "$(post -H "Host: evil.example" -H "$o" -H "$cj" --data '{"x":1}' "$u/$rel/answers")" = 403 ] || ng a9 "知らない Host の POST を 403 にしない"
has a10 "回答済み" "$(cat "$root/index.html")"
out=$(cd "$work" && "$RP" answers "$d1" 2>&1); rc=$?
[ "$rc" -eq 0 ] || ng a11 "answers が失敗: $out"
has a11b "[OK] ボタンが押せる" "$out"; has a11c "[NG] 色が合う" "$out"; has a11d "少し暗い" "$out"; has a11e "全体に良い" "$out"
# 差し替えた選択肢・複数選択・記述だけの回答も読める
J2='{"items":[{"q":"どちらの色","type":"choice","result":"B案","note":""},{"q":"出た画面","type":"multi","result":["一覧","設定"],"note":""},{"q":"読み込みの秒数","type":"text","result":"","note":"3秒"},{"q":"未選択","type":"multi","result":[],"note":""}]}'
post -H "$o" -H "$cj" --data "$J2" "$u/$rel/answers" > /dev/null
out=$(cd "$work" && "$RP" answers "$d1" 2>&1)
has a12 "[B案] どちらの色" "$out"; has a12b "[一覧、設定] 出た画面" "$out"; has a12c "[記述] 読み込みの秒数" "$out"
has a12d "3秒" "$out"; has a12e "[未回答] 未選択" "$out"
# wait: 回答が届くまで待ち、届いたら出して終わる。時間切れは 124
rel2=$(python3 -c 'import sys,urllib.parse; print(urllib.parse.quote(sys.argv[1]))' "demo/$(basename "$d2")")
"$RP" wait "$d2" --timeout 20 > "$work/wait.out" 2>&1 &
wpid=$!
sleep 1
kill -0 "$wpid" 2>/dev/null || ng w1 "回答がないのに wait が先に終わった"
post -H "$o" -H "$cj" --data "$J" "$u/$rel2/answers" > /dev/null
wait "$wpid"; rc=$?
[ "$rc" -eq 0 ] || ng w2 "回答が届いても wait が 0 で終わらない: $rc"
has w2b "[NG] 色が合う" "$(cat "$work/wait.out")"
"$RP" wait "$d4" --timeout 1 > /dev/null 2>&1; rc=$?
[ "$rc" -eq 124 ] || ng w3 "時間切れが 124 でない: $rc"

kill "$spid" 2>/dev/null; wait "$spid" 2>/dev/null

# --- setup(偽の launchctl と tailscale。偽の bootstrap は plist の ProgramArguments を本当に起動する) ---
py=$(command -v python3)
fake="$work/fakebin"; mkdir -p "$fake" "$work/notail"
cat > "$fake/launchctl" <<EOF
#!/bin/sh
echo "launchctl \$*" >> "$work/calls.log"
case "\$1" in
  bootout) [ -f "$work/srv.pid" ] && kill "\$(cat "$work/srv.pid")" 2>/dev/null; rm -f "$work/srv.pid" ;;
  bootstrap)
    if [ "\${FAKE_LC_MODE:-}" = failonce ] && [ ! -f "$work/failed-once" ]; then
      touch "$work/failed-once"; echo "Bootstrap failed: 5: Input/output error" >&2; exit 5
    fi
    [ "\${FAKE_LC_MODE:-}" = nostart ] && exit 0
    "$py" -c 'import plistlib,subprocess,sys
a = plistlib.load(open(sys.argv[1], "rb"))["ProgramArguments"]
print(subprocess.Popen(a, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True).pid)' "\$3" > "$work/srv.pid" ;;
esac
exit 0
EOF
cat > "$fake/tailscale" <<EOF
#!/bin/sh
echo "tailscale \$*" >> "$work/calls.log"
[ "\$1" = status ] && echo '{"Self":{"DNSName":"h.ts.net."}}'
exit 0
EOF
printf '#!/bin/sh\nexit 1\n' > "$fake/python3"  # venv などの python3 が PATH の先頭にある場合を真似る
chmod +x "$fake/launchctl" "$fake/tailscale" "$fake/python3"
cp "$fake/launchctl" "$work/notail/"
trap '[ -f "$work/srv.pid" ] && kill "$(cat "$work/srv.pid")" 2>/dev/null; rm -rf -- "${work:?}"' EXIT
export LAUNCH_AGENTS_DIR="$work/agents"
sport=$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1])')
rm -f "$root/.base-url"
setup() { PATH="$1:/usr/bin:/bin" "$py" "$RP" setup --port "$sport" > "$work/setup.out" 2>&1; }
setup "$fake"; rc=$?
[ "$rc" -eq 0 ] || ng u0 "setup が失敗: $(cat "$work/setup.out")"
[ "$(curl -s -o /dev/null -w '%{http_code}' "http://127.0.0.1:$sport/")" = 200 ] || ng u0b "setup の後にサーバーが応えない"
plist="$LAUNCH_AGENTS_DIR/com.naoyatakimoto.review-pages.plist"
"$py" - "$plist" "$root" "$sport" "$fake/python3" <<'PY' || ng u1 "plist の中身が違う"
import plistlib, sys
d = plistlib.load(open(sys.argv[1], "rb"))
a = d["ProgramArguments"]
ok = "serve" in a and sys.argv[3] in a and sys.argv[2] in a and d["RunAtLoad"] and d["KeepAlive"]
ok = ok and d.get("StandardErrorPath") == sys.argv[2] + "/.serve.log"
ok = ok and a[0] != sys.argv[4]  # PATH の先頭の python3(venv など)を使わない
sys.exit(0 if ok else 1)
PY
calls=$(cat "$work/calls.log" 2>/dev/null)
has u2 "tailscale serve --bg --https=8447 http://127.0.0.1:$sport" "$calls"
has u2b "launchctl bootstrap gui/" "$calls"
hasnt u2c funnel "$calls"
[ "$(cat "$root/.base-url" 2>/dev/null)" = "https://h.ts.net:8447" ] || ng u3 ".base-url が違う: $(cat "$root/.base-url" 2>/dev/null)"
has u3b "https://h.ts.net:8447" "$(cat "$work/setup.out")"
setup "$fake"; rc=$?
[ "$rc" -eq 0 ] || ng u4 "2回目の setup が失敗: $(cat "$work/setup.out")"
[ "$(ls "$LAUNCH_AGENTS_DIR" | wc -l | tr -d ' ')" = 1 ] || ng u4b "plist が1つでない"
setup "$work/notail"; rc=$?
[ "$rc" -eq 2 ] || ng u5 "tailscale がないのに終了コード 2 でない: $rc"
# bootout の直後の bootstrap が一度失敗しても、やり直して成功する
: > "$work/calls.log"
FAKE_LC_MODE=failonce setup "$fake"; rc=$?
[ "$rc" -eq 0 ] || ng u6 "bootstrap の一時的な失敗でやり直さない: $(cat "$work/setup.out")"
[ "$(grep -c 'launchctl bootstrap' "$work/calls.log")" -ge 2 ] || ng u6b "bootstrap をやり直していない"
# サーバーが起動しなければ、成功と言わない
FAKE_LC_MODE=nostart setup "$fake"; rc=$?
[ "$rc" -ne 0 ] || ng u7 "サーバーが起動しないのに成功した"
has u7b "起動" "$(cat "$work/setup.out")"

[ "$fail" -eq 0 ] && echo OK
exit "$fail"
