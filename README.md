# メディアブラウザ(iPhone) v0.1.0
Prompt Studio / SeaArt / 調べ物 の3画面を、再読み込みなしで切り替えるアプリ。

## 入れ方(植物管理と同じ)
1. このフォルダの中身を、新しいGitHubリポジトリ(植物管理とは別)の main に push
2. Actions「Build unsigned IPA」が自動で動く(手動なら Run workflow)。緑になったら下の Artifacts から `MediaBrowser-ipa` をダウンロードして展開
3. iPhoneをUSB接続 → Sideloadly に MediaBrowser.ipa をドラッグ → Apple ID → Start
4. 初回のみ: 設定→一般→VPNとデバイス管理で信頼、デベロッパモードをオン
5. 7日ごとに入れ直す(上書きなら設定は残る)。無料Apple IDは同時3アプリまで(植物管理+これで2つ)

## 注意
- Bundle ID は com.local.mediabrowser(植物管理 com.plantapp.client とは別)
- 失敗したら Artifacts の build-log を見せてください
- 実機未確認: 画面切替での再読み込み有無、入力欄の復元、PCのPrompt Studioへの接続
