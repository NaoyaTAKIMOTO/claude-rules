#!/usr/bin/env bash
# すべての検査と試験を実行する。GitHub Actions からも使う。
set -u
cd "$(dirname "$0")"
fail=0
for t in "check.sh CLAUDE.md" "check.sh rules/guards.md" "check.sh rules/heavy-jobs.md" "check.sh rules/scheduled.md" "check.sh rules/handoff.md" "check.sh rules/session-name.md" "check.sh rules/review-page.md" "check.sh rules/goals.md" "check.sh setup-cloud.sh" "test-setup-cloud.sh" "test-install.sh" "test-update.sh" "test-hooks.sh" "test-goals.sh" "test-review-page.sh"; do
  set -- $t
  if [ ! -f "$1" ]; then echo "FAIL: $1 がない"; fail=1; continue; fi
  if out=$(bash "$@" 2>&1); then echo "PASS: $t"; else echo "FAIL: $t"; echo "$out"; fail=1; fi
done
exit "$fail"
