# VoiceInput

VoiceInputは、Apple Silicon Macで動く日本語の音声入力アプリです。既定では右Commandキーを押しながら話し、離すとカーソル位置に文字が入ります。録音音声の文字起こしはMac内で行います。

メニューバーから、長押しとトグルの録音、マイク、モデル、フィラー除去、ユーザー辞書、テキスト履歴を設定できます。 [操作デモ（初期版）](docs/demo/voiceinput-demo.mp4)

「ユーザー辞書を編集…」では、聞き取られた言葉と直したい表記を表で編集できます。保存すると次の文字起こしから反映されます。

## 動作環境とビルド

Apple Silicon搭載のMacとSwift 6.2以降が必要です。対象はmacOS 14以降で、動作確認にはmacOS 27.2.1とCommand Line Toolsを使用しました。

```sh
git clone https://github.com/HarutoKariya/voice-input.git
cd voice-input
scripts/build-app.sh
```

Finderで `build/VoiceInput.app` を開き、メニューバーのアイコンからマイクとアクセシビリティを許可してください。モデル重みは同梱せず、各モデルを初めて使うときにダウンロードします。

自動チェックは `swift run VoiceInputChecks` で実行できます。 [設計と検証結果](docs/DESIGN.md)

## ライセンス

VoiceInput本体は [MIT License](LICENSE) です。

- FluidAudio は Apache-2.0 です。 [FluidAudio のライセンス](https://github.com/FluidInference/FluidAudio/blob/4f2da071b5c4d2fd948676163fb55a4a78e5de3c/LICENSE)
- Cohere Transcribe 2.0 の Nano と 2B は Apache-2.0 です。 [Nano](https://huggingface.co/CohereLabs/cohere-transcribe-2.0-nano)・[2B](https://huggingface.co/CohereLabs/cohere-transcribe-2.0)
