#!/usr/bin/env bash
# bin/check-goals(docs/goals.md の形の検査)の試験。書式は rules/goals.md。
# HOOK_PYTHON で動かす python を選べる(Mac の /usr/bin/python3 での確認用)。
set -u
cd "$(dirname "$0")"
PY=${HOOK_PYTHON:-python3}
fail=0
work=$(mktemp -d) || exit 1
trap 'rm -rf -- "${work:?}"' EXIT

good() { # 書式を満たす目標の木
  cat <<'EOF'
# 目標の木

## G1 大目的: 試しの製品を、使う人の手に届ける
- 測り方: 4週後に、毎週使う人が10人いる
- 難所:
  - G1-H1: 値段が決まらない (最終更新 2026-12-01)
  - G1-H2: 実機がない(最終更新 2026-12-10)
- 優先の順: 速さより確実さを優先する
- 中目的の候補(2つ以上):
  - G1-A: 先に売る / G1-H1 / 2週
  - G1-B: 先に作る / G1-H2 / 4週
  - 選んだもの: G1-A。B を選ばない理由: 実機が届くまで動けない

## G2 大目的: 運用の手間を減らす
- 測り方: 手で直す回数が週1回以下
- 難所:
  - G2-H1: 失敗の原因が記録に残らない (最終更新 2026-12-12)
- 優先の順: 自動化より記録を優先する
- 中目的の候補:
  - G2-A: 記録を先に整える / G2-H1 / 1週
  - G2-B: 監視を入れる / なし / 3日
  - 選んだもの: G2-A。B を選ばない理由: 原因が分からないまま知らせても直せない

## 解けた難所
- G1-H0: 名前が決まらない(2026-11-30 に解けた)
EOF
}
cg() { "$PY" bin/check-goals "$@" 2>&1; }
ok() { # $1=試験名 $2=ファイル
  local out; out=$(cg "$2") || { echo "NG($1): 通らない: $out"; fail=1; return; }
  [ "$out" = OK ] || { echo "NG($1): OK と出ない: $out"; fail=1; }
}
ng() { # $1=試験名 $2=含むべき文字列 $3=ファイル
  local out; if out=$(cg "$3"); then echo "NG($1): 通ってしまう: $out"; fail=1; return; fi
  case "$out" in *"$2"*) ;; *) echo "NG($1): 「$2」がない: $out"; fail=1 ;; esac
}
edit() { # $1=名前 $2=sed の式。good を書き換えたファイルのパスを出す
  local f="$work/$1.md"; good | sed -e "$2" > "$f"; echo "$f"
}

f="$work/good.md"; good > "$f"
ok g1 "$f"
# 引数を省くと、今いるリポジトリの docs/goals.md を見る
mkdir -p "$work/repo/docs" && git init -q "$work/repo" && good > "$work/repo/docs/goals.md"
out=$(cd "$work/repo" && "$PY" "$OLDPWD/bin/check-goals" 2>&1); [ "$out" = OK ] || { echo "NG(g2): $out"; fail=1; }
ng g3 "がない" "$work/none.md"
ng g4 測り方 "$(edit g4 '/^- 測り方: 4週後/d')"
ng g5 測り方 "$(edit g5 's/^- 測り方: 4週後.*/- 測り方: 特になし/')"
ng g6 測り方 "$(edit g6 's/^- 測り方: 4週後.*/- 測り方:/')"
ng g7 最終更新 "$(edit g7 's/ (最終更新 2026-12-01)//')"
ng g8 最終更新 "$(edit g8 's/2026-12-01/2026-13-40/')"
ng g9 G1-H1 "$(edit g9 's/G1-H1: 値段が決まらない/G1-H1: 未定/')"
ng g10 難所 "$(edit g10 '/G2-H1: 失敗/d')"
ng g11 優先の順 "$(edit g11 's/速さより確実さを優先する/確実さ/')"
ng g12 優先の順 "$(edit g12 '/^- 優先の順: 速さ/d')"
ng g13 "2つ以上" "$(edit g13 '/G1-B: 先に作る/d')"
ng g14 選んだもの "$(edit g14 '/選んだもの: G1-A/d')"
ng g15 選んだもの "$(edit g15 's/選んだもの: G1-A。/選んだもの: G1-C。/')"
ng g16 理由 "$(edit g16 's/選んだもの: G1-A。.*/選んだもの: G1-A/')"
ng g17 G1-A "$(edit g17 's|G1-A: 先に売る / G1-H1 / 2週|G1-A: 先に売る|')"
ng g18 大目的 "$(edit g18 's/^## G2 大目的: 運用/## G2 運用/')"
ng g19 大目的 "$(edit g19 's/^## G1 大目的: .*/## G1 大目的: TBD/')"
ng g20 G1-H1 "$(edit g20 's/G1-H2: 実機/G1-H1: 実機/')"
ng g21 "G2- で始める" "$(edit g21 's/G2-H1: 失敗/G1-H3: 失敗/')"
ng g22 "## G1" "$(edit g22 's/^## G[12] 大目的/## 大目的/')"
# 「解けた難所」のような G で始まらない節は検査しない(g1 で確認済み)。中目的の候補の見出しに説明を添えてもよい(g1 の G1)

[ "$fail" -eq 0 ] && echo OK
exit "$fail"
