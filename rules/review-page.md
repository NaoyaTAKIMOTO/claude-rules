## 確認ページ(Tailscale のある Mac)
- 状態・挙動の説明や、スクショ・動画・音声をユーザーに見せるときは、確認ページを作り、iPhone で開ける URL を渡す
- 作り方: dir=$(~/claude-rules/bin/review-page new "<テーマ>") でフォルダとひな形を作る
- 図解はインライン SVG で描く。使わない節は消す
- 素材はページのフォルダにコピーで置き、相対パスで参照する。シンボリックリンクは配信されない。リポジトリにコミットしない
- 仕上げ: ~/claude-rules/bin/review-page publish "$dir" で一覧を作り直し、出た URL を返答に書く(ファイルのパスも添える)
- 公開は tailnet の中だけ。tailscale funnel や、URL を知れば誰でも見られる公開リンクは使わない
- URL が開けないと言われたら、review-page setup の実行をユーザーに提案する。古いページは review-page prune で消せる
