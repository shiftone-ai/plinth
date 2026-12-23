# Mac実機の受け入れ試験

通常モードの通し試験には専用Macを用意し，接続ディスプレイを1台にしてから実行する．GUI試験はアプリを前面に出してマウスを動かす．通常モードはDock・メニューバー・アプリ切替の設定を変更する．普段の作業中の端末では実行しない．複数画面の試験も端末の操作者が許可したときに行う．[Testing規約](rules/testing.md) に従い，OSのPresentationを変える試験は実機で明示的に行う．

全画面固定の試験を始める前に，次を済ませる．全画面固定の間は，OSの許可画面が展示の裏に隠れて操作できないことがある．

1. ショートカットの実行許可など，試験で表示されるOSの許可画面にすべて応答する．
2. 操作者が知っている管理者パスワードを設定し，`⌘ ⌥ ⇧ K` で解除できることを伝える．
3. 別の端末からMacへSSHで接続しておく．試験が終わってもアプリが残った場合は，`ai.shiftone.plinth.tests.` で始まるBundle IDのアプリのプロセスを終了する．

ショートカットの試験は操作者を60秒待ち，成否にかかわらずアプリを強制終了する．待ち時間は `TEST_RUNNER_PLINTH_SHORTCUT_WAIT_SECONDS` で変更できる．

Mac版は全画面固定とウィンドウ表示に対応する．全画面固定では自動または指定した画面へ出力し，他の画面を黒く覆う．ウィンドウ表示では操作者が位置と大きさを決める．`--preview` はOS制限を変更しない．Native結合試験の表示fixtureで，複数の実ディスプレイの試験を代替しない．[Macの出力](design-docs/mac-output.md) を参照する．

## 全画面固定での再接続

専用Macで展示用ディスプレイに全画面表示し，開始ページから別のページへ移動する．操作ごとに画面ID，展示先，ページ，ほかの画面の遮蔽，カーソルの移動範囲を確認する．

1. 展示先を接続したままダミープラグを抜き差しする．ページが維持され，展示が継続することを確認する．
2. 展示先の電源を切り，再投入する．macOSが切断を認識した場合は再接続後に画面構成が2秒間安定すると，元の画面で最初の項目から再開する．切断を認識しなかった場合は展示が継続する．
3. 展示先のケーブルを抜く．別の画面に展示が移らず，待機中は `pmset -g assertions` でPlinthが本体のアイドルスリープだけを抑止していることを確認する．ケーブルを再接続し，電源再投入と同じ条件で再開することを確認する．
4. 再開した展示先のケーブルをもう一度抜く．ケーブルを外したまま `⌘ ⌥ ⇧ K` を押し，内蔵画面にパスワード欄が表示され，認証後に管理画面へ移行することを確認する．
5. 展示先を再接続して展示を開始する．再度切断した状態で管理者解除を開始し，認証前にケーブルを接続する．認証画面が維持され，成功後に管理画面へ移行することを確認する．

## 展示中の通知

専用Macの展示用アカウントで，macOSの「システム設定」から集中モードを作る．許可する人・アプリ・通話・時間指定通知，Intelligent Breakthrough & Silencing，ほかのAppleデバイスとの共有を確認する．展示の通知を止める場合は，許可対象を設けず，例外を有効にしない．「スケジュールを設定」からアプリにPlinthのMac専用版を指定すると，開いたときに集中モードが有効になり，閉じるか別のアプリに切り替えると解除される．[Appleの手順](https://support.apple.com/en-ie/guide/mac-help/mchl613dc43f/mac)

1. Plinthを開き，集中モードの有効状態を確認する．管理画面と展示中の両方を確かめる．
2. 外部画面へ展示している間に，別のアプリから試験用通知を送る．展示画面と内蔵画面にバナーと内容が出ないことを確認する．内蔵画面には「管理者解除」と `⌘ ⌥ ⇧ K` が表示されることも確認する．
3. 管理者解除後とPlinth終了後の集中モードを確認し，OSの確認画面が展示を遮る場合は記録する．

集中モードの設定だけで，すべてのOS画面を抑えられるとは扱わない．この項目の実機試験は未実施．

## 自動GUI試験

プロジェクトのルートで実行する．次はarm64 Mac向けのコマンド．GUI試験を有効にする指定がなければ，試験はアプリ起動前にskipする．

```sh
python3 scripts/create-xcode-project.py --enable-ui-tests
xcodebuild -project Plinth.xcodeproj -scheme Plinth \
  -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath .build/xcode \
  -resultBundlePath .build/plinth-ui-acceptance.xcresult test
```

結果bundleの出力先は未使用のディレクトリを指定する．既存の結果を消して再実行しない．

試験は `--preview` で起動し，専用の一時設定と `ai.shiftone.plinth.tests.` 配下のKeychain serviceを使う．製品の設定や管理者パスワードは使わない．設定入力・保存・展示開始・リンク操作・無操作復帰・認証失敗・取消・成功を確認し，管理画面と展示画面のスクリーンショットを結果bundleに残す．製品の資格情報を消さず，試験DriverからKeychainを削除しない．

この試験はOS制限の合格を証明しない．画面内の操作・見た目が設計に合うことを確認し，次の手動試験を行う．実行後は `python3 scripts/create-xcode-project.py` でGUI試験の既定値を無効へ戻す．

## 通常モードの自動試験

previewの通し試験後，同じ専用MacでOS制限を明示的に有効にする．次は通常モードのケースだけを実行する．Debugアプリの専用fixtureを使うため，製品の設定とKeychainは変更しない．Releaseアプリでは通常モードのfixture指定を受け付けない．

```sh
python3 scripts/create-xcode-project.py --enable-ui-tests --enable-os-tests
xcodebuild -project Plinth.xcodeproj -scheme Plinth \
  -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath .build/xcode \
  -only-testing:KioskUITests/KioskWorkflowUITests/testNormalPresentationRestoresAfterAdministratorUnlock \
  -resultBundlePath .build/plinth-normal-acceptance.xcresult test
```

1画面の全領域への展示，アプリ切替・終了要求の抑制，管理者解除後のウィンドウ復元を確認する．Dock・メニューバーの端での操作やOSジェスチャなどは，自動試験だけで確認済みとは扱わず，次の手動試験で確認する．終了後はprojectを既定値で生成し直す．

内蔵画面と外部画面があるMacでは，同じproject設定で `testBuiltInDisplayShowsAdministratorShortcut` を実行する．外部画面に試験用Webページを出し，内蔵画面の遮蔽に解除案内と `⌘ ⌥ ⇧ K` が見えること，ショートカットで認証画面へ進み，解除後に遮蔽が消えることを確かめる．XCTestの画像を結果bundleに保存する．この試験は画面間のカーソル制限や通知の抑制を検証しない．

内蔵画面と外部画面が1台ずつある専用Macでは，ケーブル切断後の認証を次のコマンドで検証できる．試験が切断を指示したら90秒以内に外部画面の映像ケーブルを外し，内蔵キーボードで `⌘ ⌥ ⇧ K` を押す．試験が内蔵画面のパスワード欄を操作し，認証後の管理画面を確認する．

```sh
python3 scripts/create-xcode-project.py --enable-ui-tests --enable-os-tests
TEST_RUNNER_PLINTH_PHYSICAL_DISCONNECT=1 xcodebuild -project Plinth.xcodeproj -scheme Plinth \
  -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath .build/xcode \
  -only-testing:KioskUITests/KioskWorkflowUITests/testBuiltInDisplayAllowsUnlockAfterExhibitionDisplayIsDisconnected \
  -resultBundlePath .build/plinth-display-disconnect.xcresult test
```

## 通常モードの手動試験

1. `zsh scripts/build-app.sh` でアプリを生成し，専用Macで `.build/Plinth.app/Contents/MacOS/Plinth` を起動する．通常モードは専用端末上の製品用設定とKeychainを使う．初回は管理画面で開始URL・許可origin・管理者パスワードを保存する．
2. 展示を開始し，次の表を操作する．解除は `⌘ ⌥ ⇧ K`．解除画面の取消・認証失敗では管理画面が出ず，成功したときだけ展示資源とOS制限を解放して管理画面に戻ることを確認する．
3. 管理画面から終了し，ウィンドウとDock・メニューバー・アプリ切替が元の状態へ戻ったことを確認する．アプリを再起動し，保存済みの有効な設定と資格情報があれば展示が始まることを確認する．

| 操作 | 確認する結果 |
| --- | --- |
| 画面端へのマウス移動，Dock・メニューバー，アプリ切替 | 展示中の制限が意図どおり働き，解除後に復元される |
| 任意のキー操作，Spotlight，画面収録のパネル，通知のクリック，ホットコーナー，強制終了，電源ボタン | 展示が止まらず，Plinthが前面に戻る．`⌘ ⌥ ⇧ K` で解除画面を開ける |
| ほかのアプリと前面を取り合う状態 | 3秒以内に10回前面を失うと停止し，停止画面と診断ログに理由が残る．ショートカット「展示をリセット」で一度だけ再開できる |
| 「ほかのアプリが前面に出たら展示に戻る」をオフにして保存し，展示中にほかのアプリを前面に表示する | 最初の操作で展示が停止し，ショートカット「展示をリセット」で一度だけ再開できる．全画面固定のDock・メニューバー・アプリ切替の制限は残る |
| クリック，hover，フォーム，スクロール，drag | 許可したWeb操作ができ，禁止した入力がWebに届かない |
| 右クリック，Control-click，戻る操作，多指ジェスチャ，終了操作 | メニューや別アプリへの経路が展示を中断しない．OSで抑制できない経路は記録する |
| 許可・禁止リンク，リダイレクト，新規ウィンドウ，ダウンロード | URL裁定を通り，許可GETの新規ウィンドウは既存surfaceへ移る．初回読み込みの拒否はSafeHoldへ移る |
| ファイル選択，カメラ・マイク・位置情報，JavaScriptダイアログ，HTTP認証 | 不許可の機能が展示を中断する外部UIを開かない．位置情報はOS別に確認する |
| Macで「カメラとマイクを許可」をオンにして保存し，許可先のページでカメラとマイクを使用する | 管理画面でmacOSの確認に応答した後に展示を開始でき，許可先のページで映像と音声を取得できる．許可していないoriginのフレームと設定オフでは拒否され，展示中にmacOSの確認画面が表示されない |

| 操作 | 確認する結果 |
| --- | --- |
| 操作後の無操作，設定したデータ保持方式 | 期限到達後にsurfaceを作り直して開始URLへ戻り，選択したサイトデータの保持方式に従う |
| 通信切断，Webコンテンツプロセス終了，証明書エラー | 再試行対象だけを設定上限まで試し，それ以外や上限到達時はSafeHoldへ移る |
| 初回読み込み中の解除，認証失敗・取消・連続失敗・60秒経過 | 管理画面を認証前に出さず，取消や期限後は元の展示／SafeHoldへ戻る |
| 認証・復帰中のディスプレイ追加，非アクティブ化，スリープ復帰 | SafeHoldへ移り，古い認証成功やWeb結果で展示・管理へ誤復帰しない |
| 復帰中のmouse down/up，終了・再起動 | 旧入力と旧operationを無効化し，資源解放と保存済み設定からの起動を確認できる |

完全なOSロックダウンは初版の対象外．Presentationと端末設定で成立する範囲を実機で記録する．macOS 14やIntel Macでの動作は，その環境で実行するまで未確認として扱う．

## 試験結果の記録

| 項目 | 記録内容 |
| --- | --- |
| 環境 | macOS，機種，CPU，ディスプレイ台数・解像度，マウス・キーボード・トラックパッド |
| 対象 | source revisionまたはsourceの識別情報，ビルド方法，通常／previewモード，設定した制限 |
| 証拠 | 操作した経路，期待結果と実際の結果，スクリーンショット，xcresult |
| 復元 | 管理者解除・終了後のOS設定とウィンドウ，残った資源や入力の有無 |
| 未確認 | 未実施の操作，その理由，次に確認する環境 |

管理者パスワード，入力した個人情報，URLの認証情報を記録へ含めない．テストやビルドの成功だけで実機の合格を宣言しない．

## 実機での確認結果

macOS 27.0.1の専用Mac（1920×1080の1画面）で署名付きSandboxアプリを試験した．カーソル制限・解除，ウィンドウ表示，旧Keychainからの引き継ぎ・管理者パスワード変更・再起動が成功した．通常の全画面固定でも，展示・5秒復帰・Cmd-Tab／Cmd-Q／Cmd-Wの抑制・誤認証・取消・解除・ウィンドウ復元・再起動が成功した．

内蔵画面と外部画面を持つMacでは，通常モードの `testBuiltInDisplayShowsAdministratorShortcut` が1件成功した．外部画面への試験用Webページ表示と，内蔵画面に保存した解除案内の画像を確認した．ショートカットからの解除後，遮蔽は消えた．

カーソル境界は専用Macの画面内に150ptの余白を置いた実表示領域で確認した．複数画面間のカーソル制限，TestFlightからの更新，macOS 14とIntel Macの実行は未確認．

macOS 26.6.2のMac実機（Touch ID）では，隔離したbundle IDと資格情報serviceを使うApple Development署名版のpreviewで，Touch IDを有効にし，展示中の解除画面から実際の指紋で管理者設定へ戻れた．この試行では管理者パスワードを入力していない．埋め込み表示の配置を直した版でも，認証中の取消と，Plinthを前面にして20秒待った後のTouch ID解除が成功した．通常モード，Developer ID配布版，誤った指紋・登録変更の実機試験は未実施．

iPadOS 26.6.2のiPad実機（Touch ID）では，Apple Development署名の隔離したDebugビルドで，本体展示と外部ディスプレイ展示の両方からTouch IDで管理者設定へ戻れた．外部ディスプレイ展示中の解除画面は本体だけに表示され，外部画面は黒画面だった．認証失敗・取消・遅延完了は実機では未確認．
