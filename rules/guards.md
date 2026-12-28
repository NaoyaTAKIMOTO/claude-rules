# hook が止める操作
claude-rules の hooks/pretool_bash.py が、自分のリポジトリでこれらの操作を止め、該当する行を理由として示す。

- [force-push] リベースした feat は git push --force-with-lease で push してよい。main と dev には force push しない
- [direct-commit] 作業は feat で行い、PR で dev へ、dev から main へ進める。main と dev へ直接コミットしない(緊急修正は hotfix/ から)
- [direct-push] main と dev へは PR でマージする。手元でマージした結果や feat を直接 push せず、削除もしない
- [merge-method] PR はマージコミットでマージする(feat → dev、dev → main、main → dev のどれも。gh pr merge --merge)。squash と rebase のマージは使わない
- [media] 動画や音声は容量が大きいので git に入れず(.gitignore)、ファイルとして直接送る
- [goals-plan] 新しい計画書は、目的を書き直さずに docs/goals.md の枝(例: G1-H1)を指し、どの難所に効くかを書く(書式は ~/claude-rules/rules/goals.md)
- [goals-format] docs/goals.md が書式(~/claude-rules/rules/goals.md)を満たしていない。下の理由を直す(検査は ~/claude-rules/bin/check-goals)
- [goals-first] 計画書がまだないリポジトリでは、最初の計画書より先に docs/goals.md(目標の木)を作る(書式は ~/claude-rules/rules/goals.md)
- [start-gate] 3つ目からのコードのコミットは、着手の条件を計画書に書いて合意してから行う(~/claude-rules/rules/start.md)
- [start-moved] 合意した条件を書き換えるなら、理由を docs/log.md に書いて同じコミットに入れ、ユーザーと合意し直す
- [start-result] 合格ラインと比べた結果を計画書に書いてからマージする。あとで測るなら「- 結果: 測定待ち YYYY-MM-DD」
- [spike-pr] spike/ は指標を決めるための試作なので、PR にしない。使うなら着手の条件を書いて feat に作り直す

## 止めずに知らせるもの
同じ hook が、操作を止めずにこれらを知らせる。

- [goals-plan-old] 既存の計画書が docs/goals.md の枝を指していない。手を入れるついでに、指す枝(例: G1-H1)を書き足す
- [goals-missing] このリポジトリには docs/goals.md(目標の木)がまだない。計画書を足すなら、先に作る(書式は ~/claude-rules/rules/goals.md)
- [start-missing] 着手の条件が足りない。コードのコミットは3つ目で止まるので、先に書いて合意する(~/claude-rules/rules/start.md)
- [start-result-note] 合格ラインと比べた結果が、計画書にまだ見当たらない。マージの前に書く
