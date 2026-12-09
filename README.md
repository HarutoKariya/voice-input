# VoiceInput

右Commandを押しながら話すと、日本語を文字起こししてカーソル位置に入力します。Cohere Transcribe 2.0をMac内で動かします。モデルの初回取得にインターネットを使い、録音音声は送信・保存しません。

## 初回の起動と許可

1. Finderで `build/VoiceInput.app` の **VoiceInput** をダブルクリックします。画面右上のメニューバーにマイクのアイコンが出ます。
2. アイコンをクリックし、「マイクを許可…」を選び、macOSの確認で **許可** をクリックします。
3. 「アクセシビリティを許可…」を選び、システム設定の「プライバシーとセキュリティ → アクセシビリティ」で **VoiceInput** をオンにします。一覧に無ければ「＋」で起動したVoiceInputを選びます。許可後も反応しなければ、VoiceInputを終了して同じ場所から開き直してください。「入力監視の設定を開く…」がメニューに表示される場合は、そちらでVoiceInputも許可して再起動します。
4. Macの「メモ」で本文にカーソルを置きます。スペースキーの右側にある **右⌘** を押し、録音表示が出たら「今日は日本語の音声入力を試します」と話します。キーを離すと入力されます。次に普段使うSlackなどの入力欄や、かな入力中にも同じ操作を試せます。

## 使い方

- メニューの「録音方法」で1回押して開始、もう1回押して終了する方式に切り替えられます。各操作はキーを離した時点で確定します。録音中はEscで取り消せます。
- 「録音キー」「文字起こしモデル」「フィラーを除去」はメニューから選べます。通常はNanoを使います。2BはこのMacでは数秒の音声でも文字起こしに約10〜12秒かかり、5分間使わないとメモリから外れます。
- 自動入力されなかったら、「直前の文字起こしをコピー」を使って手動で貼り付けられます。貼り付け時に元のクリップボード内容が入る場合は「貼り付け後の待ち時間」を長くして試してください。
- 毎回起動する場合は、アプリを置く場所を決めてから「ログイン時に起動」をオンにします。許可待ちになったら、メニューの「ログイン項目の設定を開く…」から許可します。

## ビルドと検証

Apple Silicon MacのCommand Line Tools（Swift 6.2）で確認済みです。リポジトリのフォルダで実行します。

```sh
scripts/build-app.sh
swift run VoiceInputChecks
swift run -c release VoiceInputCLI /path/to/audio.wav
swift run -c release VoiceInputCLI --model 2b --mode verbatim /path/to/audio.wav
```

起動済みなら、再ビルドの前にメニューから終了してください。ビルド直後のアプリは `build/VoiceInput.app` にあります。モデルは `~/Library/Application Support/VoiceInput/Models/` に保存します。

このMacでは現在アドホック署名のため、再ビルド後にアクセシビリティの許可が切れる場合があります。そのときはアクセシビリティ一覧で以前のVoiceInputを選び、「−」で外し、同じ場所の新しいVoiceInputを「＋」で指定してオンにします。

同じ署名を使い続ける場合は、キーチェーンアクセスの「証明書アシスタント → 証明書を作成…」で、名前を **VoiceInput Local Dev**、IDの種類を「自己署名ルート」、証明書の種類を「コード署名」にして作成します。そのMacで `security find-identity -v -p codesigning` に証明書が表示される状態で再ビルドすると、スクリプトが証明書を使用します。別の名前を使う場合は `VOICEINPUT_SIGN_IDENTITY` を指定できます。 [Appleの証明書作成手順](https://support.apple.com/en-mide/guide/keychain-access/kyca8916/mac)

計測値と未確認項目は設計書の第8章を参照してください。 [設計書](docs/DESIGN.md)
