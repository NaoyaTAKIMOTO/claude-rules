#!/usr/bin/env bash
# すべての検査と試験を実行する。GitHub Actions からも使う。
set -u
cd "$(dirname "$0")"
fail=0
tests=("check.sh CLAUDE.md" "check.sh rules/guards.md" "check.sh rules/heavy-jobs.md" "check.sh rules/scheduled.md" "check.sh rules/handoff.md" "check.sh rules/session-name.md" "check.sh rules/review-page.md" "check.sh rules/goals.md" "check.sh rules/start.md" "check.sh rules/model-review.md" "check.sh rules/reviewed-models.md" "check.sh setup-cloud.sh" "test-setup-cloud.sh" "test-install.sh" "test-update.sh" "test-hooks.sh" "test-goals.sh" "test-start.sh" "test-model.sh" "test-review-page.sh")
out=$(mktemp -d) || exit 1
trap 'rm -rf -- "${out:?}"' EXIT
# 互いに独立しているので並べて動かし、結果は書いた順に出す
for i in "${!tests[@]}"; do
  set -- ${tests[$i]}
  if [ ! -f "$1" ]; then echo "$1 がない" > "$out/$i"; continue; fi
  ( bash "$@" > "$out/$i" 2>&1 && : > "$out/$i.ok" ) &
done
wait
for i in "${!tests[@]}"; do
  if [ -f "$out/$i.ok" ]; then echo "PASS: ${tests[$i]}"; else echo "FAIL: ${tests[$i]}"; cat "$out/$i"; fail=1; fi
done
exit "$fail"
