#!/usr/bin/env bash
# 使い方: bash check.sh CLAUDE.md | bash check.sh rules/guards.md | bash check.sh setup-cloud.sh
# CLAUDE.md とセットアップスクリプトが上限と必須項目を満たすか検査する。
set -u
f=${1:?file required}
[ -f "$f" ] || { echo "NG: $f がない"; exit 1; }

case "$f" in
  *.md) max_lines=100; max_bytes=190 ;;
  *.sh) max_lines=100; max_bytes=200 ;;
  *) echo "NG: 拡張子は .md か .sh"; exit 1 ;;
esac

fail=0
lines=$(wc -l < "$f")
[ "$lines" -le "$max_lines" ] || { echo "NG: 行数 $lines > $max_lines"; fail=1; }

# LC_ALL=C で length() をバイト数として数える
LC_ALL=C awk -v m="$max_bytes" '
  length($0) > m { printf "NG: %d行目 %dバイト > %d\n", NR, length($0), m; bad = 1 }
  END { exit bad }' "$f" || fail=1

if LC_ALL=C grep -q $'\r' "$f"; then echo "NG: CR を含む"; fail=1; fi

if [[ "$f" == *.md ]]; then
  # 必須語はファイルごとに持つ。文面を rules/ へ移したら、語も移した先で検査する
  case "$(basename "$f")" in
    CLAUDE.md)
      kws=(大目的 先行事例 合意 docs/plans/ docs/log.md docs/status.html テストファースト コミット
           失敗したときの出力 緩めない サブエージェント スクショ main dev feat e2e "GitHub Actions" Mac
           セキュリティ リファクタリング 定数 承認 NaoyaTAKIMOTO フォーク "[定期実行]" 1か月
           feat/refactor- 方針 整うまでは 無視する
           "実装が完了したとき" "デプロイするとき"
           hotfix/ リベース develop "linear history"
           "claude/*" 別のセッション 引き継ぎ
           "最新の dev から作る" 完了条件 最初の返答 rules/ hooks 80% docs/goals.md rules/goals.md 難所
           "~/claude-rules/" Tailscale tailnet 着手の条件 合格ライン rules/start.md spike/ ベストプラクティス 出典 rules/model-review.md
           本筋 ハッピーパス 端から端まで 異常系) ;;
    guards.md)
      kws=("[force-push]" "[direct-commit]" "[direct-push]" "[merge-method]" "[media]" force-with-lease マージコミット squash 動画
           "[goals-plan]" "[goals-format]" "[goals-first]" "[goals-plan-old]" "[goals-missing]" 止めずに知らせる
           "[start-gate]" "[start-moved]" "[start-result]" "[start-missing]" "[start-result-note]" "[spike-pr]") ;;
    start.md)
      kws=("## 着手の条件: feat/" 目的 "- 本筋:" 異常系 先行事例 ベストプラクティス 出典 調べた範囲 評価指標 今の値 未計測 合格ライン やめる条件 合意 結果 測定待ち 仮説 比較対象 例外 承認
           "3つ目" docs/log.md spike/ bin/check-start Tailscale tailnet) ;;
    goals.md)
      kws=(docs/goals.md "## G1 大目的:" 測り方 難所 "G1-H1:" "最終更新 YYYY-MM-DD" 優先の順 "より" 中目的の候補
           "2つ以上" "選んだもの:" 理由 特になし 未定 "14 日" bin/check-goals 計画書 書き直さず ユーザーだけ 解けた難所
           最初の計画書) ;;
    model-review.md)
      kws=(rules/reviewed-models.md 公式 残す 変える 消す 根拠 "ルールあり・なし" 80% 40万 "2つ目まで" Tailscale 合意 docs/log.md
           承認 "force push" 秘密 "1つずつ" 別のセッション) ;;
    reviewed-models.md)
      kws=("- claude-opus-5-5: " rules/model-review.md YYYY-MM-DD Haiku) ;;
    heavy-jobs.md)
      kws=("mq submit" "--timeout 7000" 待ち直す "mq hold" e2e-speed) ;;
    scheduled.md)
      kws=("[定期実行]" 指示文そのもの 無視する 確認する場面 docs/log.md) ;;
    review-page.md)
      kws=("review-page new" "review-page publish" tailnet funnel コミットしない シンボリックリンク
            "review-page wait" 回答欄 バックグラウンド data-choices data-multi data-type) ;;
    handoff.md)
      kws=(引き継ぎ資料 大目的 完了条件 次の一手 docs/handoff/ "~/.claude/handoffs/" 手を止める シリーズ名 session-name.md 80%) ;;
    session-name.md)
      kws=(シリーズ名 目的を分けた "orca agent list --json" "<リポジトリの略称>-<テーマの略称>#<回数>"
           3dc-rctn#3 "英小文字と数字" "orca chat rename" "#0" 自分のセッション名) ;;
    *) echo "NG: $f の必須語の一覧がない"; exit 1 ;;
  esac
  for kw in "${kws[@]}"; do
    grep -qF -- "$kw" "$f" || { echo "NG: 必須語「${kw}」がない"; fail=1; }
  done
  # 最終チェックで見つかった食い違い(dev には直接コミットできない)の再発を防ぐ
  for ng in "dev 上でリファクタリング"; do
    grep -qF -- "$ng" "$f" && { echo "NG: 禁止語「${ng}」がある"; fail=1; }
  done
fi

[ "$fail" -eq 0 ] && echo OK
exit "$fail"
