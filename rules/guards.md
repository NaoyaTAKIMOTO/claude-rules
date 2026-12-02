# hook が止める操作
claude-rules の hooks/pretool_bash.py が、自分のリポジトリでこれらの操作を止め、該当する行を理由として示す。

- [force-push] リベースした feat は git push --force-with-lease で push してよい。main と dev には force push しない
- [direct-commit] 作業は feat で行い、PR で dev へ、dev から main へ進める。main と dev へ直接コミットしない(緊急修正は hotfix/ から)
- [merge-method] PR はマージコミットでマージする(feat → dev、dev → main、main → dev のどれも。gh pr merge --merge)。squash と rebase のマージは使わない
- [media] 動画や音声は容量が大きいので git に入れず(.gitignore)、ファイルとして直接送る
