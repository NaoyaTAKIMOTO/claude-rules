# 確認ページに回答欄を付ける 計画

## 目的
- 大目的: ユーザーの動作確認を、iPhone だけで少ない手間で終えられるようにする
- 中目的: 確認ページを見たその場で確認結果を返せ、セッションが回答をそのまま受け取れるようにする
- 小目的: ひな形に回答欄を付け、配信サーバーに保存口を足し、回答を読む・待つコマンドを足す

## 先行事例とベストプラクティス
- Netlify Forms / Google Forms: 静的なページのフォームの送信先だけをサーバーが受け持ち、送信結果は管理側で読む。今回も「ページは静的、保存口だけ足す」形にする
  - https://docs.netlify.com/forms/setup/
- OWASP CSRF Prevention Cheat Sheet: 状態を変える要求は Origin ヘッダーを確かめる。JSON の Content-Type を必須にすると、別のサイトからの送信はプリフライトが要り、OPTIONS に応えなければ止まる
  - https://cheatsheetseries.owasp.org/cheatsheets/Cross-Site_Request_Forgery_Prevention_Cheat_Sheet.html
- 既存の確認ページ(docs/plans/2026-12-04-review-pages-design.md): tailnet の中だけ、Host を確かめる(DNS rebinding 対策)。この方針はそのまま守る

## 設計
- ひな形の「確かめてほしいこと」を回答欄にする
  - 項目ごとに「OK / NG / わからない」と一言のコメント。最後に全体のコメント欄と送信ボタン
  - 送信は JSON で `./answers` に POST。開き直すと前の回答が入った状態で出る(送り直しは上書き)
- 配信サーバー(serve)に保存口を足す
  - `POST /<リポジトリ>/<ページ>/answers` だけを受ける。ページのフォルダに `answers.json` として保存し、受け取った時刻を付ける
  - Host の確認(既存)に加え、Origin が許可したホストであること、Content-Type が JSON であること、64KB 以下、JSON のオブジェクトであることを確かめる。外れたら 403 / 415 / 413 / 400
  - ほかの書き込みは受けない(ページのフォルダがないパス、`.` で始まる名前は 404)
- コマンドを足す
  - `review-page answers <フォルダ>`: 回答を読みやすく出す。まだなければ終了コード 3
  - `review-page wait <フォルダ> [--timeout 秒]`: 回答が届く(更新される)まで待って出す。セッションはこれをバックグラウンドで待ち、届いたら自動で起きて読む
- 一覧に「回答済み」の印を出す
- 決まり(rules/review-page.md)に、回答欄の書き方と、publish の後に wait をバックグラウンドで待つことを足す
- 導入: 常駐サーバーは起動時のコードを使うので、反映後に `review-page setup` を実行し直す

## 進め方(チェックリスト)
- [x] test-review-page.sh に試験を足し、失敗を確かめて出力をここに貼る
- [x] check.sh の review-page.md の必須語に「review-page wait」「回答」を足し、NG を確かめる
- [x] 実装(ひな形・serve・answers・wait・一覧)
- [x] 決まりと README を直す。run-tests.sh がすべて通る
- [x] main に入れ、Mac で setup をやり直す
- [x] 回答を送る確認ページを作り、iPhone で送れることをユーザーに確かめてもらう
- [x] docs/log.md に記録する

## 進捗

### 2026-12-11 試験を足して失敗を確かめた(実装前)
```
NG(n5): 「id="answer"」がない: <!doctype html>
NG(n5b): 「'answers'」がない: <!doctype html>
NG(n5c): 「answers.json」がない: <!doctype html>
NG(a0): 回答がないのに終了コード 3 でない: 2
NG(a1): 回答の保存が 200 でない: 501 <!DOCTYPE HTML>
NG(a1b): answers.json の中身が違う
NG(a2): answers.json が読めない(開き直したときに前の回答を出せない)
NG(a3): 知らない Origin を 403 にしない
NG(a4): Origin なしを 403 にしない
NG(a5): JSON 以外を 415 にしない
NG(a6): 64KB を超えても 413 にしない
NG(a7): 壊れた JSON を 400 にしない
NG(a7b): 配列を 400 にしない
NG(a7c): 断った要求で answers.json が変わった
NG(a8): ページの回答口でない /demo/nope/answers が 404 でない: 501
NG(a8): ページの回答口でない /answers が 404 でない: 501
NG(a8): ページの回答口でない /demo/answers が 404 でない: 501
NG(a8): ページの回答口でない /demo/../demo/2026-12-11-1200-計測-の確認/answers が 404 でない: 501
NG(a8): ページの回答口でない /.x/y/answers が 404 でない: 501
NG(a8): ページの回答口でない /demo/2026-12-11-1200-%E8%A8%88%E6%B8%AC-%E3%81%AE%E7%A2%BA%E8%AA%8D/index.html が 404 でない: 501
NG(a8b): index.html が上書きされた
NG(a9): 知らない Host の POST を 403 にしない
NG(a10): 「回答済み」がない: <!doctype html>
NG(a11): answers が失敗: usage: review-page [-h] {new,publish,prune,serve,setup} ...
NG(a11b): 「[OK] ボタンが押せる」がない: usage: review-page [-h] {new,publish,prune,serve,setup} ...
NG(a11c): 「[NG] 色が合う」がない: usage: review-page [-h] {new,publish,prune,serve,setup} ...
NG(a11d): 「少し暗い」がない: usage: review-page [-h] {new,publish,prune,serve,setup} ...
NG(a11e): 「全体に良い」がない: usage: review-page [-h] {new,publish,prune,serve,setup} ...
NG(w1): 回答がないのに wait が先に終わった
NG(w2): 回答が届いても wait が 0 で終わらない: 2
NG(w2b): 「[NG] 色が合う」がない: usage: review-page [-h] {new,publish,prune,serve,setup} ...
NG(w3): 時間切れが 124 でない: 2
NG: 必須語「review-page wait」がない
NG: 必須語「回答欄」がない
NG: 必須語「バックグラウンド」がない
```

### 2026-12-11 実装後
- run-tests.sh がすべて PASS(check.sh の6本、test-setup-cloud / install / update / hooks / review-page)
- check.sh で review-page.md の11行目が 192 バイトになり NG → 文面を縮めて通した
- ブラウザの動き(JS)は試験で動かせないので、一時サーバー(127.0.0.1)と Chrome で確かめた: 回答欄が項目ごとに出る、OK/NG とメモと全体コメントを送ると「送信しました」と出る、`review-page answers` で読める、開き直すと前の回答が入る

### 2026-12-11 答え方を質問ごとに変えられるようにした(ユーザーの指摘)
- 指摘: OK / NG / わからない の固定では、選択や数値を問う質問に答えきれない
- 変更: li の属性で答え方を変える。data-choices="A|B"(選択肢の差し替え)、data-multi(複数選択)、data-type="text"(記述だけ)。メモ欄はどれにも残す
- 試験を先に足して失敗を確かめた:
```
NG(n6): 「dataset.choices」がない
NG(n6b): 「dataset.multi」がない
NG(n6c): 「dataset.type」がない
NG(a12〜a12e): 複数選択の回答を読むと Traceback(list を辞書の鍵にして落ちる)
NG: 必須語「data-choices」「data-multi」「data-type」がない
```
- 実装後に run-tests.sh がすべて PASS。Chrome と一時サーバーで4種類を選んで送り、開き直すと戻ること、answers で読めることを確かめた

### 2026-12-11 iPhone での確認
- 1回目(22:46): 複数選択だけ答えて送信。1つ選ぶ質問の未回答はユーザーがわざと飛ばしたもの
- 2回目(22:48): OK、差し替えた選択肢(見やすい)、複数選択(3つ)、OK を送り直し、answers.json が上書きされた。iPhone から4種類とも答えて送れることを確かめた
- ユーザーの回答: 確認では選択肢の差し替え・複数選択・記述のどれも要る
