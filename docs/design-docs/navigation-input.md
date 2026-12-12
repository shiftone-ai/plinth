# ドメインの入力と拒否時の動作

閲覧先にはドメインまたはURLを入力する．サブドメインを含めるときは `*.` を使う．入力をoriginへ正規化して評価し，部分文字列では判定しない．

| 入力例 | 評価範囲 |
| --- | --- |
| `example.co.jp` | HTTPS・443番のこのドメイン |
| `*.example.co.jp` | HTTPS・443番のこのドメインと全サブドメイン |
| `events.example.co.jp` | HTTPS・443番のこのサブドメインだけ |
| `https://*.example.co.jp:8443` | HTTPS・8443番のこのドメインと全サブドメイン |
| `http://example.com` | HTTP・80番．別途「HTTPを許可」が必要 |

URLのパスは制限条件に含めない．`https://example.com/path` を入力しても，対象は同じorigin全体になる．IPアドレスのワイルドカードは拒否する．旧設定のサブドメイン指定は読み込み時に `*.` の入力へ投影し，編集した文字列をMediatorが解析する．

「許可リスト」では，現在のWeb項目のURLのoriginを自動で許可する．端末・ほかの端末・Webからの編集画面では，展示URLから自動で許可したoriginを「自動追加」の行に鍵付きで表示し，適用する項目番号を添える．同じoriginの行はまとめ，編集・削除は展示URLの変更に追従させる．追加で許可するドメインはその下に並べる．項目のURLを変えると自動の許可先も変わり，同じoriginのほかのページも開ける．自動の行は保存するルールへ重複して書き込まず，明示的に追加したルールは保持する．複数項目でも，別の項目のoriginを現在のWeb項目へ持ち越さない．画像・動画・HLSの自動行は，その項目の入口を許可することを示す．

「拒否リスト」は一致する主ページを拒否し，項目のURLも例外にしない．画像・動画・HLS項目の入口と転送先にも共通のURL検証を適用する．Webページに埋め込まれた資源とHLSの分割データは，このoriginルールによるネットワーク隔離の対象外とする．自己完結したHTML項目は外部資源を読み込み前に遮断する．TLSはWebKit・URLSession・AVFoundationの標準検証を使い，証明書エラーを迂回しない．

自動許可でもHTTPの許可設定，危険なscheme，資格情報付きURLと壊れたルールの検証を省略しない．サブドメインや異なるport，リダイレクト先を自動で追加しない．

Macで「カメラとマイクを許可」をオンにすると，WebKitのカメラ・マイク要求をoriginで評価する．要求したページのoriginと，要求を送信したフレームのoriginの両方が許可される場合に限り許可する．許可リストでは現在のWeb項目のoriginと追加したドメイン，拒否リストでは現在のWeb項目のoriginだけが対象になる．HTTPのoriginには，「HTTPを許可」の設定にかかわらず許可しない．埋め込み先のフレームも，このときはoriginルールで評価する．設定がオフの場合，macOSがPlinthに許可していない場合，HTML・画像・動画・HLS項目では拒否する．iPad・iPhoneでは設定を表示せず，常に拒否する．

通常の操作で許可されない主ページへ移動すると，WebKitのnavigationをcancelして現在のページに留まる．別の警告バナーは表示しない．開始ページや復帰先のリダイレクトが拒否先へ進む場合は展示を停止し，その拒否に対して再試行しない．

`*.example.co.jp` は `https://events.example.co.jp/exhibitions/1` を許可する．`example.co.jp.attacker.invalid` と `notexample.co.jp` は含めない．期待値付きのケースは `Tests/KioskCoreTests/Policies/OriginRuleDraftTests.swift` にある．
