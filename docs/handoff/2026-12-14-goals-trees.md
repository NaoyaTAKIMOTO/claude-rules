# 引き継ぎ: 3リポジトリの目標の木(docs/goals.md)の下書き(段階0の残り)

シリーズ名: リポジトリごとに新しいシリーズの #1(marketing-agents は mka-goal#1、3D_Chatting は 3dc-goal#1、tone-loop は tnl-goal#1)

## 目的
- 大目的: 各製品の質を、限られた資源で一番上がる場所へ向けて作る
- 中目的: 形の強制(hook・check)と PM エージェントで、作業と判断を目標の木の「難所」へ向ける
- 小目的(このセッション): 1つのリポジトリで docs/goals.md の下書きを作り、ユーザーに確かめてもらう

## 完了条件(1リポジトリにつき1セッション)
- そのリポジトリの feat ブランチに docs/goals.md の下書きがあり、`~/claude-rules/bin/check-goals` が OK を出す
- 大目的・測り方・難所・優先の順・中目的の候補を、ユーザーに確かめてもらった(確認ページの回答欄を使う)
- 難所の候補は、計画書の未決事項とリスク表、docs/status.html の課題、docs/log.md から拾い、出どころを添えた
- 既存の計画書に、指す枝を書き足すかどうかをユーザーに聞いた(hook は既存の計画書を止めず、知らせるだけ)
- PM の文面(rules/pm.md、段階2)はやらない

## 経緯
- 計画書: claude-rules の docs/plans/2026-12-14-pm-agent.md(2026-12-14 に合意)。書式は claude-rules の rules/goals.md
- clr-pmag#1(2026-12-14)で、claude-rules に書式・bin/check-goals・hook を入れた
  - docs/goals.md があるリポジトリでは、枝(G1-H1 か G1-A)を指していない新しい計画書のコミットを hook が止める。書式を満たさない goals.md のコミットも止める
  - 最終更新から 14 日を超えた難所は、セッションの始めに hook が示す
- 合意済みのこと
  - 試す順番は marketing-agents → 3D_Chatting → tone-loop
  - 3D_Chatting の大目的は「目の前にいるキャラクターと、自然に話せる体験を作る」
  - 大目的と測り方を変えるのはユーザーだけ
- 元のセッション(clr-pmag#0)で tone-loop の目標を新しい書式で書き直したとき、大目的の要の言葉(求める音)が未定義なことが難所として浮かんだ
- 3リポジトリに共通の偏り: お金・実物・人への連絡・好みの判断が要る作業が後回しになる。難所はそこに出やすい
  - tone-loop: 参考の音を決める・発注・実測が未着手
  - 3D_Chatting: 表示側(ELF-MN1)が未着手で実機も未購入。デモの中身も未決定
  - marketing-agents: 営業の下書きを手で送る段階2が未着手

## 今の状態
- claude-rules の main に clr-pmag#1 の変更が入っている
- 3リポジトリはまだ何も変えていない

## 次の一手
1. 対象のリポジトリで、最新の dev から feat/goals を作る(dev がなければそのリポジトリの今の流れに従う)
2. docs/plans/*.md の目的・未決事項・リスク表、docs/status.html、docs/log.md を読み、難所の候補を集める
3. rules/goals.md の書式で docs/goals.md の下書きを書き、check-goals を通す
4. 確認ページで、大目的・測り方・難所・候補をユーザーに確かめてもらう

## 関係するファイル
- claude-rules: docs/plans/2026-12-14-pm-agent.md、rules/goals.md、bin/check-goals、hooks/goals.py

## 注意
- 難所は「欄を埋めるため」に書かない。中身のない値は検査で弾かれるが、形だけの難所は弾けない(計画書のリスク表)
- 測り方が決められないこと自体が難所なら、難所として書く(「未定」とは書かない)
