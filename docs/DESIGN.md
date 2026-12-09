# Mac向けローカル日本語音声入力アプリ 設計書（Cohere Transcribe 2.0）

- 作成日: 2026-12-09
- 対象環境: MacBook Air (Apple M5 / メモリ 16GB / SSD 512GB / macOS 27)
- ステータス: 実装・ビルド済み。確定仕様と実機検証の範囲は第8章を参照

---

## 0. わかりやすい要約（まずここだけ読めばOK）

### 何を作るか
キーボードの決めたボタン（既定は **右 `Command` キー**）を押しながら日本語で話すと、Macの中だけで文字起こしして、カーソルのある入力欄に日本語を入力する常駐アプリです。音声はインターネットに送信しません。

### 推す方針
1. **既存OSSのフォークではなく、日本語専用・超軽量なMacネイティブアプリ（Swift）を一から作る**
   - 既存OSSは多機能すぎたり（会議録音・AI要約・クラウド連携・Windows対応など）、画面表示用にブラウザエンジン（Electron / WebView）を積んでいてメモリを多く消費します。
   - 一からSwiftで作れば、常駐時のアプリ本体は **約20〜30MB** と極小で、余計な機能や通信もゼロにできます。
   - ※補足：もし「自作にはこだわらず、今すぐ Cohere Transcribe 2.0 をMacで使いたい」だけであれば、MITライセンスの既存OSS **[Handy](https://github.com/cjpais/Handy)（v0.10.3）** がすでに Cohere Transcribe 2.0 に対応しているため、それをそのまま使う選択肢もあります。
2. **Cohere Transcribe 2.0 は完全ローカル利用OK・ライセンスも問題なし（Apache 2.0）**
   - 2026年12月7日に公開された最新モデルで、個人利用・改変すべて無料かつ自由です。
   - 標準版（**2B**・最高精度）と軽量版（**Nano / 450M**）の2種類があります。
3. **推論エンジンは Apple Neural Engine を使う「Core ML（`FluidAudio`）」を第1推奨**
   - MacBook Air M5（ファンレス・メモリ16GB）と最も相性が良く、省電力・発熱少・低メモリで動きます。
   - **標準モデルは「Transcribe 2.0 Nano（Core ML 8bit量子化）」を推奨**：
     - 容量は **約505MB**、メモリ消費も非常に小さく（アプリ＋プロセス常駐で **約100MB未満** 想定）、1日じゅう起動したままでもMacが重くなりません。
     - 日本語精度（誤字率 4.17%）は、従来の定番 **Whisper large-v3（4.61%）より高精度** です。
     - 話し終えてから **約0.2〜0.4秒** で文字が出る見込みです。
   - もし「もっと最高精度がほしい」となれば、同じアプリのまま設定で **標準版 2B（誤字率 2.28%・ただし約4GB使用、使わない時は自動メモリ解放）** に切り替えられる設計にします。

### 主なリスクと注意点
- **リアルタイム逐次表示は非対応**：Cohere Transcribe 2.0 は「話し終わってから一括で文字起こし」する仕組みです（ただし処理が0.2〜0.4秒と速いため、短文の音声入力ではむしろ誤変換のチラつきがなく快適です）。
- **初回の権限許可が必要**：Macのセキュリティ仕様上、初回のみ「マイク」と「アクセシビリティ（文字を自動入力する権限）」の許可設定が必要です。
- **ビルドと実機速度の事前検証が必要**：開発環境にフル版 Xcode が未導入のため、実装の最初のステップ（Phase 0）で「Command Line Tools だけでビルドできるか」「M5実機で想定どおりの速さ・精度か」を最初に確認し、問題があれば代替エンジン（`transcribe.cpp` 等）へ切り替えられる構成にしています。
- **専門用語の辞書登録はモデル非対応**：Cohere Transcribe 2.0 自体に「単語リストを渡す機能」はありません（必要なら将来、簡単な文字列置換辞書をアプリ側に足せます）。

### 本人に決めてほしいこと（詳細は第7章）
1. **モデル方針**（推奨：普段は軽量な Nano、必要時に設定で 2B に切替）
2. **録音ボタンの操作方法**（推奨：押している間だけ録音、設定でトグル切替も可）
3. **録音ボタンに割り当てるキー**（本人決定：右 `Command` キー）
4. **「えーと」等のフィラー除去**（推奨：除去する `clean` モードを標準）
5. **自作を進めるか／既存OSS（Handy）をまず試すか**（推奨：日本語特化の自作を進める）

---

## 1. Cohere Transcribe 2.0 一次情報調査

調査基準日: 2026-12-09。すべての一次情報は Hugging Face 公式モデルカード・ファイルメタデータおよび各推論ライブラリの公式 GitHub リポジトリから直接確認した。

### 1.1 モデル概要・ライセンス・ローカル利用可否

| 項目 | Cohere Transcribe 2 (`cohere-transcribe-2.0`) | Cohere Transcribe 2 Nano (`cohere-transcribe-2.0-nano`) | 出典 |
|---|---|---|---|
| リポジトリ | `CohereLabs/cohere-transcribe-2.0` | `CohereLabs/cohere-transcribe-2.0-nano` | HF公式 |
| 公開日 | 2026-12-07 | 2026-12-07 | HF API (`lastModified`) |
| ローカル利用 | **可**（完全オープンウェイト、`gated: false`） | **可**（完全オープンウェイト、`gated: false`） | HF API |
| ライセンス | **Apache 2.0**（個人・商用・改変・再配布すべて可） | **Apache 2.0**（個人・商用・改変・再配布すべて可） | モデルカード |
| パラメータ数 | 約 2B（2.15B、48層 FastConformer Encoder + 8層 GQA Decoder） | 約 450M（456M、24層 FastConformer Encoder + 4層 GQA Decoder） | モデルカード / `transcribe.cpp` |
| 原版重みサイズ | `model.safetensors` **4.29 GB**（BF16） | `model.safetensors` **0.91 GB**（BF16） | HF Tree API |
| 入力仕様 | 16 kHz モノラル波形 → 128-bin log-Mel（25ms窓 / 10msホップ / 35秒ウィンドウ） | 同左 | モデルカード / Core ML仕様 |
| 対応言語 | 14言語（`ja` 日本語含む）＋ 自動言語検出 | 同左 | モデルカード |
| 出力モード | `verbatim`（フィラー・言い直し保持） / `clean`（フィラー除去、**ディクテーション向けと公式推奨**） | 同左 | モデルカード |
| ストリーミング | **ネイティブ非対応（No native streaming）**。オフライン一括推論（35秒超は無音区間分割） | 同左 | モデルカード |
| カスタム辞書 / プロンプト | **非対応**（言語と `verbatim`/`clean` の制御のみ） | 同左 | モデルカード |

### 1.2 日本語の対応と精度（一次データ）

公式モデルカード掲載の多言語ベンチマーク **FLEURS**（日本語・中国語・韓国語は **CER: 文字誤り率**、低いほど高精度）および無音ハルシネーション指標 **HushBench**（無音クリップで勝手に文字を生成してしまう割合、低いほど良い）：

| モデル | 日本語 FLEURS CER (%) | 14言語平均 (%) | HushBench無音出力 (%) | 備考 |
|---|---:|---:|---:|---|
| **Cohere Transcribe 2 (2B)** | **2.28%** | **2.99%** | **0.00%** | オープンウェイト首位 |
| **Cohere Transcribe 2 Nano (450M)** | **4.17%** | **4.51%** | **0.61%** | 450Mで Whisper large-v3 超え |
| Cohere Transcribe (03-2026・初代) | 4.05% | 5.33% | 48.71% | 無音ハルシネーションが課題だった |
| OpenAI Whisper large-v3 | 4.61% | 5.31% | — | 従来のローカル定番 |
| Whisper large-v3-turbo | 4.27% | 4.58% | — | 軽量Whisper定番 |
| （参考・クラウドAPI）OpenAI gpt-transcribe | 3.84% | 3.54% | — | クラウド商用 |
| （参考・クラウドAPI）Gemini 3.5 Transcribe | 3.15% | 3.24% | — | クラウド商用 |

**日本語ディクテーション設計上の重要な一次知見**：
1. **`language="ja"` の明示が必須**：公式モデルカードに「3〜4秒未満の短い発話では、自動言語検出（`language=None`）を使うと誤り率が 2B で +0.90pt、Nano で +2.29pt 悪化する」と明記されている。本アプリは日本語専用のため、常に `ja` を明示指定する。
2. **無音誤爆が劇的に少ない**：初代（03-2026）は HushBench 48.71% だったが、2.0 では 2B が 0.00%、Nano が 0.61% まで改善。ボタン誤押し時の「ご視聴ありがとうございました」等のハルシネーションが起きにくい。
3. **35秒超の長文日本語はポーズ分割が必要**：`FluidAudio` の調査（Issue #1140）により、日本語・中国語（スペース区切りのない言語）では単純な35秒スライディングウィンドウ分割だと文の欠落が起きるため、**最大20秒の無音区間分割（`pauseChunkSeconds = 20.0`）** が有効と確認されている。

### 1.3 Apple Silicon でのローカル実行方式の比較

2026-12-09 時点で、すでに複数の Apple Silicon 対応バックエンドが Cohere Transcribe 2.0（`cohere_asr_v2`）をサポートしている。

| バックエンド | 実行先 | 2B モデル（サイズ / 速度 / メモリ） | Nano モデル（サイズ / 速度 / メモリ） | ビルド・構成上の評価 |
|---|---|---|---|---|
| **Core ML (`FluidInference/FluidAudio`, Swift, Apache-2.0)** | **ANE** + CPU/GPU | `f16` のみ **約4.0 GB**（※INT8は日本語等で精度崩壊のため不可）。M5 Pro 実測：日本語107秒を10.4秒（10x）、最大RSS **4.2 GB**、初回ロード29秒 | `q8` **約505 MB**（Encoder 345MB + Decoder 160MB）。M5 Pro macOS 27 実測：日本語107秒を **1.64秒（65x）**、プロセスフットプリント **~40〜50 MB** | **最有力**。純Swift・外部依存ゼロ（`traits: []` でASRのみ抽出可）。日本語20秒ポーズ分割＆ANE RMSNorm修正（#1242）内蔵。単一バイナリで最も軽量。 |
| **GGUF / Metal (`handy-computer/transcribe.cpp`, C++, MIT)** | **Metal GPU** / CPU | `Q4_K_M` **1.40 GB** / `Q8_0` **2.35 GB**。M1 Metal 実測：11秒音声を 0.63〜0.67秒（16〜17x）。FLEURS 日本語 Q8_0 CER 3.14%（Whisper正規化基準） | `Q4_K_M` **330 MB** / `Q8_0` **528 MB**。M1 Metal 実測：11秒音声を 0.22秒（50x）。日本語 Q8_0 CER 4.57% | **第2候補（2Bを低メモリで動かしたい場合の最有力）**。CMake + C++ ビルドが必要（現開発環境は `cmake` 未導入）。Swiftからは C API ブリッジまたはサブプロセス連携。 |
| **MLX Python (`Blaizzy/mlx-audio`, MIT)** | **Apple GPU (MLX)** | `8bit` **2.57 GB**（M4 Pro 51x、ピーク **2.7 GB**）、非公式 `4bit` 1.62 GB | `8bit` **0.56 GB**（M4 Pro 113x、ピーク **0.7 GB**）、非公式 `4bit` 0.37 GB | 精度・速度は優秀だが、Swift UI + Python常駐サーバの2プロセス構成になり、起動・終了・依存管理が煩雑。 |
| **MLX Swift (`Blaizzy/mlx-audio-swift`, MIT)** | **Apple GPU (MLX)** | 同上（2026-12-09 PR #425 で `cohere_asr_v2` マージ直後） | 同上 | `Package.swift` が `swift-tools-version: 6.3` 要求（現環境は Swift 6.2.4）かつ、`mlx-swift` の Metal シェーダコンパイルに通常フル版 Xcode が必要（現環境は Command Line Tools のみ）。 |
| **PyTorch MPS (`transformers`)** | Apple GPU (MPS) | BF16 4.29 GB（実メモリ 5〜9 GB 規模） | BF16 0.91 GB（実メモリ 1.5〜2 GB 規模） | 公式リファレンスだが Python＋PyTorch 依存が重く、16GB Mac の常駐アプリには不向き。 |
| **ONNX Runtime** | CPU / CoreML EP | コミュニティ変換（`whisperian/...`, `onnx-community/...`）あり | 同左 | 公開直後で検証・最適化が初期段階。Apple Silicon 専用の Core ML / Metal / MLX に比べ優位性が薄い。 |

### 1.4 未確認事項（設計時点で確認できていない点）

- **未確認①（実機性能）**: 本人の **MacBook Air M5（16GB・ファンレス）** 実機での実測レイテンシ・発熱・OS全体（ANE共有メモリ含む）の実消費メモリ。上記数値は M5 Pro / M4 Pro / M1 での公開ベンチマークであり、Phase 0 で実測する。
- **未確認②（Xcodeなしビルド）**: 開発用Macの現状（macOS 27.2.1 / Swift 6.2.4 / Command Line Tools のみ・`/Applications/Xcode.app` なし）で、`FluidInference/FluidAudio`（`Package@swift-6.2.swift`, `traits: []`）が `swift build` 単体でエラーなくビルド完走するか。Phase 0 の最優先検証項目とする。
- **未確認③（日本語ディクテーション体感差）**: FLEURS は朗読音声ベンチマークであり、日常の話し言葉・IT用語・句読点の付き方における **Nano vs 2B** および **`clean` vs `verbatim`** の実用上の体感差は未確認（Phase 0〜1 で本人の声で比較検証する）。
- **未確認④（Q4量子化の日本語CER）**: `transcribe.cpp` の `Q4_K_M` や `nativ-community` 4-bit MLX における日本語単体の CER 数値は未公開のため未確認（公開されているのは `transcribe.cpp` Q8_0 のみ）。
- **未確認⑤（macOS 27 での入力・貼り付け細部）**: macOS 27 における `CGEventTap` の修飾キー単独検出（特に右 `Option` / `Fn`）と、Slack / VS Code / Chrome / Notion / ターミナル等での `Cmd+V` 貼り付け〜クリップボード復元ディレイの最適値は実機未確認（Phase 1〜2 で実機確認する）。

---

## 2. 既存OSS調査と方針比較（フォーク vs 一から作る）

### 2.1 主な既存OSS候補

| OSS | 言語 / UI | ライセンス | Cohere Transcribe 2.0 対応（2026-12-09時点） | 長所 | フォーク元としての短所 |
|---|---|---|---|---|---|
| **[cjpais/Handy](https://github.com/cjpais/Handy)** (41.8k★) | Rust + Tauri (WebView) + `transcribe.cpp` | **MIT** | **対応済み（v0.10.3）** | 完成度が非常に高い。Hold/Toggle、Silero VAD、クリップボード復元、Homebrew配布あり。 | Rust + TypeScript + C++ の複合構成＋Tauri WebView常駐＋Windows/Linux対応コードが混在。現Macに `cargo` / `cmake` 未導入。フォーク保守が重い。 |
| **[altic-dev/FluidVoice](https://github.com/altic-dev/FluidVoice)** (13.5k★) | Swift (`FluidAudio` / `transcribe-cpp-swift`) | **GPL-3.0** | 未追従（古い `FluidAudio` リビジョン固定） | macOSネイティブSwiftで高速。 | 会議録音（FluidMeet）・カレンダー連携・AI整形・ローカルHTTPサーバ・PostHog分析など巨大化しており、最小日本語アプリ向けに削る作業が大変。 |
| **[Beingpax/VoiceInk](https://github.com/Beingpax/VoiceInk)** (7.3k★) | Swift | **非標準（商用併用 / `NOASSERTION`）** | 未対応（Whisper / Parakeet 中心） | UIが洗練されている。 | ライセンス条項が個人フォークに向かず、Cohere Transcribe 2.0 も未対応。 |
| **[OpenWhispr](https://github.com/OpenWhispr/openwhispr)** / **[Typd](https://github.com/SameRainbows/typd-app)** | Electron (JS) | MIT / GPL-3.0 | 連携紹介あり | クロスプラットフォーム。 | Electron 常駐だけで数百MBのメモリを消費し、16GB Mac 向けの軽量要件に反する。 |

### 2.2 比較と推奨方針

**結論：ネイティブ Swift で「一から作る」方針を推奨する。**

**推奨理由**：
1. **メモリ消費が最小**：AppKit メニューバーアプリ単体は 20〜30MB。WebView や Electron、Python ランタイムの常駐オーバーヘッドが一切ない。
2. **日本語専用・完全ローカルに最適化できる**：言語設定・多言語UI・クラウドAPI連携・会議録音・テレメトリを最初から持たないため、構造がシンプルで不具合の温床が少ない。
3. **推論コアは実績あるOSSライブラリ（`FluidAudio` / Apache-2.0）をそのまま利用する**：「一から作る」のは薄い Mac アプリの殻（録音・ホットキー・貼り付け・メニューバーUI）だけで、複雑な音声認識モデル推論や日本語ポーズ分割は `FluidAudio` に任せるため、実装量は小さく（全体 800〜1,500 行程度）、Codex が堅実に実装・保守できる。
4. **開発環境の適合性**：現Macに標準導入済みの Swift 6.2.4 のみでビルドできる見込みが高い（`cargo` や `cmake` や Electron ツールチェーンの追加導入が不要）。

> **誠実な補足**：本人が「自作すること自体にはこだわらず、今すぐ Cohere Transcribe 2.0 を使えればよい」という場合は、フォークせずに **`cjpais/Handy`（MIT・v0.10.3）をそのまま利用する**のが最短ルートである（本設計書末尾の質問で確認する）。

---

## 3. システム設計

### 3.1 アプリケーション形態・技術スタック

- **形態**: macOS メニューバー常駐アプリ（`LSUIElement = true`、Dock アイコン非表示、メインウィンドウなし）。
- **言語・フレームワーク**:
  - **Swift 6**（Swift Package Manager ベース + `.app` バンドル生成スクリプト）
  - **AppKit**（`NSStatusItem`, `NSMenu`, `NSPanel`, `NSPasteboard`, `CGEvent`, `NSWorkspace`）
  - **AVFoundation**（`AVAudioEngine`, `AVAudioConverter`）
  - **ServiceManagement**（`SMAppService.mainApp`：ログイン時自動起動）
  - **推論ライブラリ**: [`FluidInference/FluidAudio`](https://github.com/FluidInference/FluidAudio)（Apache-2.0、`Package@swift-6.2.swift` の **`traits: []`** を指定し、`NemoTextProcessing` / `TTS` / `Diarizer` を除外して ASR のみリンク）
- **最小対応OS**: macOS 14.0+（Apple Silicon 専用、M5 / macOS 27 ターゲット）
- **外部通信ポリシー**:
  - 推論・録音・テキスト入力は **100% ローカル完結**。
  - ネットワーク通信が発生するのは「初回モデルダウンロード時（Hugging Face から Core ML 重みを取得）」のみ。手動でモデルを配置すれば完全オフラインでも動作する。

### 3.2 アーキテクチャとモジュール構成

バックエンド差し替え容易性（将来の `transcribe.cpp` / MLX 対応や Phase 0 でのフォールバック）のため、推論層を `TranscriptionEngine` プロトコルで疎結合に分離する。

```mermaid
flowchart LR
    HK["HotkeyMonitor\n(CGEventTap)"] --> CO["AppCoordinator\n(State Machine)"]
    MB["MenuBarController\n(NSStatusItem + HUD)"] <--> CO
    CO --> AR["AudioRecorder\n(AVAudioEngine 16kHz Mono)"]
    AR -- "[Float] PCM" --> TE["TranscriptionEngine\n(Protocol)"]
    TE --> FA["FluidAudioEngine\n(Core ML / ANE\nCoherePipeline)"]
    FA -- "日本語テキスト" --> TI["TextInserter\n(NSPasteboard + Cmd+V\n+ 復元)"]
    CO --> PM["PermissionManager\n(Mic / Accessibility)"]
```

想定ディレクトリ構成（SwiftPM）：

```text
VoiceInput/
├── Package.swift
├── scripts/
│   └── build-app.sh          # releaseビルド → VoiceInput.app生成・署名
├── Resources/
│   └── Info.plist            # LSUIElement=true, NSMicrophoneUsageDescription 等
├── Sources/
│   ├── VoiceInputCLI/        # Phase 0 スパイク・モデル単体検証用CLI
│   │   └── main.swift
│   └── VoiceInputApp/
│       ├── AppDelegate.swift
│       ├── AppCoordinator.swift       # 状態機械・録音→推論→入力オーケストレーション
│       ├── SettingsStore.swift        # UserDefaults 永続化
│       ├── Permissions/
│       │   └── PermissionManager.swift
│       ├── Hotkey/
│       │   └── HotkeyMonitor.swift    # CGEventTap (Hold / Toggle / Escキャンセル)
│       ├── Audio/
│       │   └── AudioRecorder.swift    # AVAudioEngine → 16kHz mono Float32
│       ├── Engine/
│       │   ├── TranscriptionEngine.swift   # 共通プロトコル
│       │   ├── FluidAudioEngine.swift      # CoherePipeline ラッパ＋自動アンロード
│       │   └── ModelDownloader.swift       # HF からの Core ML モデル取得・検証
│       ├── Insertion/
│       │   └── TextInserter.swift     # クリップボード退避→Cmd+V→復元
│       └── UI/
│           ├── MenuBarController.swift
│           └── RecordingHUDPanel.swift # 非アクティブ極小フローティング表示
└── Tests/
    └── VoiceInputTests/
```

### 3.3 状態機械（State Machine）

```mermaid
stateDiagram-v2
    [*] --> idle
    idle --> loadingModel : モデル未読込で起動/録音開始
    loadingModel --> idle : 読込完了
    loadingModel --> error : 読込失敗
    idle --> recording : ホットキー押下
    recording --> idle : 短押し(<0.3s) / Escキャンセル / 無音
    recording --> transcribing : キー離し(Hold) / 再押下(Toggle) / 上限到達
    transcribing --> inserting : 文字起こし結果あり
    transcribing --> idle : 空結果（無音）
    transcribing --> error : 推論エラー
    inserting --> idle : 貼り付け完了
    error --> idle : 自動復帰(3秒) / 手動操作
```

- 録音中または推論中の多重トリガーは状態チェックで確実に排他制御する。
- メニューバーアイコン（SF Symbols）で状態を常時視覚化：
  - `idle`: `mic`（通常）
  - `loadingModel`: `arrow.down.circle` / `ellipsis.circle`
  - `recording`: `mic.fill`（赤色強調）＋ 画面下部中央に極小の非アクティブHUD（`NSPanel` with `.nonactivatingPanel`、絶対にフォーカスを奪わない）
  - `transcribing`: `waveform`
  - `error`: `exclamationmark.triangle`（メニュー内にエラー詳細を表示）

### 3.4 ホットキー設計

- **操作方式**:
  - **標準推奨: Push-to-Talk（Hold：押している間だけ録音、離したら文字起こし＆入力）**。押し忘れによる無限録音が起きず、単発の音声入力で最速。
  - **切替対応: Toggle（1回押して録音開始、もう1回押して終了）**。長文を話す用途向けにメニュー／設定から切り替え可能にする。
- **デフォルトキー**は **右 `Command` キー（`kVK_RightCommand = 0x36`）**。本人のJIS配列に右Optionがなく、英数・かなキーはIME切替に使うため。
  - `Fn`（地球儀）キーは macOS 標準の絵文字ピッカー・入力ソース切替と競合しやすくOS依存の癖があるため、デフォルトにはしない（希望があれば選択肢として対応）。
- **検出方式**:
  - `CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, ...)` で `flagsChanged`（修飾キー単独）および `keyDown` / `keyUp`（通常キー・組み合わせ・`Esc` キャンセル）を監視。
  - 右 `Command` を押している間に別のキー（例：`Command + V`）を押したら、保留中の録音開始を取り消す。すでに録音中なら文字起こしせず破棄する。右Commandと組み合わせたキーイベントは入力先へ通す。
  - Holdは0.3秒経過後に録音開始。Toggleは単独で押して離した時点で確定する。
  - `CGEventTap` はシステム負荷時にOSから自動無効化される（`tapDisabledByTimeout`）ことがあるため、コールバック内で即座に `CGEvent.tapEnable(tap:, enable: true)` で自動復旧する。

### 3.5 録音パイプライン

- `AVAudioEngine` の `inputNode` を使用し、デフォルト入力デバイス（内蔵マイク／Bluetoothヘッドセット等）からリアルタイムに取得。
- 取得フォーマット（通常 48 kHz 等）から `AVAudioConverter` を使い、オンメモリで **16,000 Hz / 1ch (Mono) / Float32 PCM** へ変換して `[Float]` 配列に蓄積する。
- **プライバシー & SSD保護**: 録音音声はメモリ内のみに保持し、**原則ディスク（一時ファイル）に書き出さない**。推論終了後ただちにバッファを破棄する。
- **安全装置**:
  - 最大連続録音時間の上限を設ける（例：**5分 = 300秒** ≒ Float32 で約 19 MB）。上限到達時は自動停止して文字起こしへ進む。
  - 録音終了時、全体の RMS エネルギーが閾値未満（実質無音）であれば推論をスキップし、無駄な計算と誤入力を防ぐ。
  - デバイス変更通知（`AVAudioEngineConfigurationChange`）を監視し、AirPods 接続・切断時もクラッシュしないようにエンジンを安全に再構築する。

### 3.6 推論エンジン設計（`FluidAudio` / `CoherePipeline`）

一次ソース（`FluidAudio/Sources/FluidAudio/ASR/Cohere/CoherePipeline.swift`・`CohereAsrConfig.swift`）で確認した実APIに基づき、以下の方針で呼び出す。

- **モデルロード**:
  - `CoherePipeline.loadModels(..., model: .transcribe2Nano, wordTimestamps: false)`（2B 選択時は `.transcribe2`）
  - **`wordTimestamps: false` を明示**：ディクテーションには単語タイムスタンプ不要なため、FP32 アライメントヘッド（51〜81 MB）のロードと計算を省略してメモリ・速度を最適化する。
  - `FluidAudio` 側で自動的に ANE 修正済みの `cohere_encoder_v3.mlmodelc` / `cohere_decoder_cache_external_v4.mlmodelc`（#1242 対策済み）が優先選択される。
- **推論呼び出し**:
  - `pipeline.transcribeLong(audio: samples, models: loadedModels, language: .japanese, transcriptMode: settings.transcriptMode, chunking: .automatic, skipSilentWindows: true)`
  - **`language: .japanese` 固定**：3〜4秒未満の短発話精度劣化を防ぎ、かつ 35秒超の長発話で自動的に日本語向け **20秒ポーズ分割（`pauseAligned`）** とスペースなし結合が有効になる。
  - **`transcriptMode` 既定値：`.clean`**（フィラー・言い直しを除去。設定で `.verbatim` にも切替可能）。
- **モデル選択と常駐／アンロード方針（16GB Mac 最適化）**:

| モード | モデル | ディスク容量 | メモリ方針 | 想定メモリ消費 | 想定待ち時間（5〜10秒発話・M5） | 日本語精度 (FLEURS CER) |
|---|---|---|---|---|---|---|
| **標準（推奨）** | `Cohere Transcribe 2.0 Nano` (Core ML `q8`) | **約 505 MB** | **常駐**（アプリ起動中保持） | アプリ ~25MB + 推論プロセス ~40〜50MB（※OS/ANE共有分含め極小・実機確認要） | **約 0.2〜0.4 秒** | **4.17%**（Whisper large-v3超え） |
| **高精度（任意切替）** | `Cohere Transcribe 2.0` (2B, Core ML `f16`) | **約 4.0 GB** | **アイドル自動アンロード**（例：5分未使用でメモリ解放） | ロード中 最大約 **4.2 GB** / 解放後 ~30 MB | 常駐時 **約 0.6〜1.5 秒** / 再ロード時 数秒（初回ANEコンパイル時のみ ~20〜30秒） | **2.28%**（オープン最高水準） |

- **将来の2B低メモリ代替パス**:
  - 「2Bの精度（2.28%）を、4GBではなく 1.5〜2.5GB で常駐させたい」というニーズが出た場合、`TranscriptionEngine` プロトコルの実装として `TranscribeCppEngine`（GGUF `Q4_K_M` 1.40 GB / `Q8_0` 2.35 GB）または `MLXEngine`（`mlx-audio` 8-bit 2.57 GB）を追加すれば、UI・ホットキー・録音・貼り付けを一切書き換えずに差し替えられる。

### 3.7 カーソル位置へのテキスト入力方法（日本語IME・クリップボード復元）

#### 採用方式：**クリップボード経由の `Cmd+V` 貼り付け ＋ 元クリップボード復元**

**キーボード入力模擬（`CGEventKeyboardSetUnicodeString` 等）を採らない理由**：
1. **日本語IMEとの深刻な干渉**：macOS標準IME・Google日本語入力・ATOK が「かな入力」状態のとき、キーイベント模擬では未確定文字列（変換候補）に入ってしまったり、記号や長文で文字化け・順序崩れが起きる。
2. **アプリ間の互換性差**：Electron系（Slack / VS Code / Notion）、ブラウザ（Chrome / Safari）、ターミナル、JetBrains IDE などで長文の Unicode キーイベントは文字落ち・極端な遅延が起きやすい。
3. 一方、`NSPasteboard` + `Cmd+V` は **IMEの入力モード（英数/かな）に一切左右されず、確定済みの日本語テキストを一瞬で正確に入力できる**（Handy / Superwhisper / VoiceInk 等の主要Macディクテーションアプリでも標準採用されている手法）。

#### 丁寧な貼り付け＆復元シーケンス
1. **元クリップボードの退避**：
   - `NSPasteboard.general.pasteboardItems` の全アイテム・全 UTI タイプ（プレーンテキスト、RTF、HTML、画像バイナリ等）の `Data` をメモリに退避する。
   - **安全上限**：退避データ合計が 50 MB を超える場合（巨大な画像コピー直後など）はクラッシュ防止のため退避をスキップし、復元しない旨をログに記録する。
2. **文字起こしテキストのセット（履歴汚染防止付き）**：
   - `pasteboard.clearContents()`
   - `.string` としてテキストを書き込み、同時にクリップボード履歴ツール（Raycast / Maccy / Clipy / Paste 等）の規約マーカーを空データで付与する：
     - `org.nspasteboard.TransientType`
     - `org.nspasteboard.AutoGeneratedType`
   - 直後の `pasteboard.changeCount` を記録する。
3. **`Cmd+V` の送信**：
   - `CGEvent(keyboardEventSource: nil, virtualKey: 0x09 /* kVK_ANSI_V */, keyDown: true/false)` に `.maskCommand` を付けて `.cgAnnotatedSessionEventTap` へポストする。
   - 送信前に対象の修飾キー（例：右 `Option`）が論理的に押下扱いになっていないことを確認する（Holdモードでは離した後に推論が走るため通常問題ないが、念のため `flags = .maskCommand` のみを明示指定する）。
4. **待機後の元クリップボード復元**：
   - **180 ms 待機**（Electron / ブラウザ等は `Cmd+V` 受信後に非同期でクリップボードを読むため、50 ms 等で早急に復元すると「元のクリップボード内容」が貼り付けられてしまう既知の不具合がある。150〜200 ms が安全圏、設定で調整可能にする）。
   - `NSPasteboard.general.changeCount == 記録値` の場合のみ元データを復元する（待機中にユーザーが別のコピー操作をしていた場合は上書きしない）。
5. **フォールバック**：
   - 貼り付けを受け付けない画面（パスワード欄や非テキスト領域など）でも失われないよう、直近の文字起こし結果1件をメモリに保持し、メニューバーから「直前の結果をコピー」できるようにする（アプリ終了で消去、ディスク保存しない）。
   - 日本語IMEに未確定の変換中テキストが残っている状態で音声入力した場合、IME側が未確定文字列を確定してから貼り付くアプリと、貼り付けが無視されるアプリがある。まずは標準挙動とし、実機確認で必要なら案内・対策を検討する。

### 3.8 macOS 権限と署名・配布（個人用）

#### 必要な権限
1. **マイク権限（Microphone）**
   - `Info.plist` に `NSMicrophoneUsageDescription` を記載。
   - 初回録音前または起動時に `AVCaptureDevice.requestAccess(for: .audio)` で許可要求。
2. **アクセシビリティ権限（Accessibility）**
   - グローバルホットキー（`CGEventTap`）および `Cmd+V` 送信に必須。
   - `AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt: true])` で確認・誘導し、未許可時はメニューバーに「システム設定 → プライバシーとセキュリティ → アクセシビリティ を開く」ボタンを表示。
3. **入力監視（Input Monitoring）についての補足**
   - `.defaultTap` は通常アクセシビリティ権限で動作するが、macOS の仕様変更や環境によって入力監視も必要になるケースがある。Phase 1 で実機確認し、必要であれば権限ガイドに併記する。

#### 個人用のビルド・署名・起動方法
- **App Sandbox は無効（OFF）**：`CGEventTap` および他アプリへの `Cmd+V` 送信・クリップボード制御は App Sandbox 下では動作しないため、非サンドボックスの個人用ローカル `.app` としてビルドする。
- **ビルドと `.app` 化**：`scripts/build-app.sh` で `swift build -c release` を実行し、`VoiceInput.app/Contents/{MacOS/VoiceInput, Info.plist, Resources}` を生成して `/Applications/VoiceInput.app` に配置。
- **署名・公証（最小限・無料アカウント不要）**：
  - 有料の Apple Developer Program や公証（Notarization）は不要（自分のMac上でビルドしたアプリには Gatekeeper の Quarantine 属性が付かない）。
  - **重要（権限リセット回避）**：アドホック署名（`codesign --sign -`）は再ビルドのたびに署名のハッシュ（CDHash）が変わり、macOSのアクセシビリティ権限が毎回切れた状態になりやすい。個人用でもキーチェーンアクセスで **自己署名証明書（コード署名用）を1回作成** して `codesign --sign "VoiceInput Local Dev"` で固定署名すれば、再ビルド後も権限が維持されやすい（証明書がない場合はアドホック署名へフォールバックするスクリプトにする）。
- **ログイン時自動起動**：`SMAppService.mainApp.register()` / `.unregister()` をメニューバーのチェック項目で1クリック切り替え可能にする。

---

## 4. 段階別実装計画（Codex向け）

実装は **最小の検証 → 動く最小版（MVP） → 実用化 → 仕上げ** の4段階で進める。各フェーズの完了条件を満たしてから次へ進むこと。

### Phase 0: 技術スパイク（ビルド＆M5実機ベンチマーク）
**目的**: 最大の技術リスク（Command Line Tools のみでの `FluidAudio` ビルド可否、M5実機での速度・メモリ・日本語精度）を最小コードで最初に潰す。

- **実装内容**:
  1. `Package.swift` を作成し、`FluidInference/FluidAudio`（`traits: []`、最新 main または 0.18.6 以降の Cohere 2.0 対応コミット固定）を依存に追加。
  2. `VoiceInputCLI`（実行ファイルターゲット）を作成：
     - `CohereAsrConfig.Model.transcribe2Nano`（`q8`、`wordTimestamps: false`）のモデルを取得・ロード。
     - 指定した 16kHz モノラル WAV（または短いテスト音声）を `language: .japanese`, `transcriptMode: .clean` で文字起こしし、結果テキスト・ロード時間・推論時間・ピークRSSを標準出力に表示。
     - オプションで `--model 2b` と `--mode verbatim` も切り替えられるようにする。
- **完了条件（DoD）**:
  - `swift build` が Xcode なし（Command Line Tools のみ）で成功すること。
  - 日本語音声ファイルに対して正しい日本語文字起こしが出力されること。
  - ロード時間・推論時間・メモリ使用量の実測ログが取得できていること。
- **確認方法**:
  - 5〜10秒の日本語WAVおよび40秒程度の長文日本語WAVを CLI に渡し、文字起こし精度・所要時間・`/usr/bin/time -l`（最大RSS）を確認する。
- **フォールバック基準（重要ゲート）**:
  - 万一、`FluidAudio` が Command Line Tools のみでビルドできない／macOS 27 M5 の ANE で異常出力が出る場合は、ここで停止して **`transcribe.cpp`（GGUF）または `mlx-audio`（Python）へエンジン層のみ切り替え**を設計担当へ相談する（後続フェーズのUI/録音/入力設計はそのまま流用可能）。

### Phase 1: MVP（押して話してカーソル位置に日本語入力）
**目的**: 本人の依頼の核となる体験（ボタンを押す→話す→離す→カーソル位置に日本語が入る）を最短で動かす。

- **実装内容**:
  1. `VoiceInputApp` ターゲットおよび `Resources/Info.plist`、`scripts/build-app.sh` を作成し、メニューバー常駐 `.app` として起動できるようにする。
  2. `PermissionManager`: マイク権限・アクセシビリティ権限の状態確認と許可誘導。
  3. `AudioRecorder`: `AVAudioEngine` + `AVAudioConverter` で 16kHz / Mono / Float32 のオンメモリ録音（無音チェック・5分上限付き）。
  4. `HotkeyMonitor`: `CGEventTap` で既定ホットキー（右 `Command` キー長押し Hold）を検出し、他キー同時押し時の誤爆キャンセルと 0.3秒未満の短押し無視を実装。
  5. `FluidAudioEngine`: `TranscriptionEngine` プロトコル実装。起動時にバックグラウンドで `transcribe2Nano`（`q8`）をロード（モデル未取得時は初回ダウンロード＆進捗をメニュー表示）。
  6. `TextInserter`: クリップボード退避 → 一時マーカー付きセット → `Cmd+V` 送信 → 180ms 後に元クリップボード復元。
  7. `MenuBarController`: 状態別アイコン、ステータス行、権限チェック、終了メニュー。
- **完了条件（DoD）**:
  - `/Applications/VoiceInput.app`（または `build/VoiceInput.app`）を起動し、Dock に出ずメニューバーに常駐すること。
  - メモ帳・Chrome（検索欄）・ターミナル・VS Code のいずれでも、右 `Command` を押しながら日本語を話して離すと、カーソル位置に日本語が入力されること。
  - 日本語IMEが「かな」でも「英数」でも文字化けせず入力されること。
  - 入力前にクリップボードに入っていたテキスト／画像が、入力後に復元されること。
  - 無音でボタンを押して離したときに、ゴミ文字が入力されないこと。
- **確認方法**:
  - 上記4アプリ × IME（かな/英数）で手動E2Eテストを実施。
  - アクティビティモニタで待機時・推論時のメモリ使用量を確認。
  - 単体テスト（`swift test`）で状態機械の排他制御・無音判定・テキストトリム・設定保存を検証。

### Phase 2: 実用性・快適性の強化
**目的**: 毎日ストレスなく使える品質へ引き上げる。

- **実装内容**:
  1. **録音モード切替**: Hold（押している間だけ）と Toggle（押して開始／もう一度で終了）をメニューから切替可能に。`Esc` キーでの録音キャンセル追加。
  2. **ホットキー変更**: よく使うプリセット（右 `Option` / 右 `Command` / `Option + Space` 等）またはカスタムキー登録をメニュー／簡易設定から選択可能に。
  3. **極小フローティングHUD（`RecordingHUDPanel`）**: 録音中（波形／レベルメーター＋経過秒）と文字起こし中（スピナー）を画面下部中央に表示。`NSPanel` の `.nonactivatingPanel` + `ignoresMouseEvents = true` でフォーカスを一切奪わない。
  4. **モデル & スタイル切替**:
     - `Nano (軽量・高速)` / `2B (高精度・約4GB)` の切替。
     - 2B 選択時（および任意設定時）の **アイドル自動アンロード（例：5分未使用で解放）** タイマー。
     - `clean`（フィラー除去） / `verbatim`（逐語）の切替。
  5. **直前結果コピー & エラー通知**: 貼り付けに失敗した時用に、メニューから「直前の文字起こしをコピー」可能に（オンメモリ1件のみ）。
  6. **オーディオデバイス切替耐性**: AirPods 接続・切断時の `AVAudioEngineConfigurationChange` 復旧。
- **完了条件（DoD）**:
  - Hold / Toggle / `Esc` キャンセルが競合なく動作すること。
  - HUD表示時に、入力先アプリのカーソルフォーカスが外れないこと。
  - 2B 切替後にアイドル時間経過でメモリが解放され、次回録音時に自動再ロードされて文字起こしできること。
  - 40秒以上の連続日本語発話でも文欠落なく入力されること。
- **確認方法**:
  - 各機能の手動E2Eシナリオ実行＋長文発話テスト＋AirPods等デバイス切替テスト＋状態機械・自動アンロードタイマーのユニットテスト。

### Phase 3: 日常運用仕上げ
**目的**: 本人が開発を意識せず普段使いできる状態にする。

- **実装内容**:
  1. **ログイン時自動起動**: `SMAppService.mainApp` 連携（メニューバーからON/OFF）。
  2. **固定署名ビルド手順**: 自己署名証明書を使った `scripts/build-app.sh` の整備と手順ドキュメント化（アップデート時のアクセシビリティ権限維持）。
  3. **実機チューニング & 互換性チェック**:
     - Electron系（Slack / Notion / VS Code）やブラウザでの貼り付け〜復元ディレイ（既定180ms）の最終調整。
     - アイドル時CPU 0%・メモリ最小の最終確認。
- **完了条件（DoD）**:
  - Mac再起動後に自動起動し、すぐ音声入力できること。
  - 待機時CPU負荷がほぼ 0%、Nano 常駐時メモリ消費が目標範囲内（アプリ＋推論プロセス合計 100MB 前後・システム全体でも1GB未満）に収まること。
  - 本人向けの簡易使い方・トラブルシュート（権限リセット時の対処等）が README にまとまっていること。

---

## 5. リスクと対策一覧

| リスク | 影響度 | 発生確率 | 対策 |
|---|---|---|---|
| Command Line Tools のみ（Xcodeなし）で `FluidAudio` のビルドに失敗する | 高 | 低〜中 | Phase 0 の最初に検証。不可なら ①Xcode導入 または ②`transcribe.cpp`（GGUF）バックエンドへ切替（`TranscriptionEngine` で吸収）。 |
| Core ML 2B モデル（FP16 約4.2GB）が 16GB Mac のメモリを圧迫する | 中 | 中 | 標準モデルを **Nano（q8 約505MB）** とし、2B は任意切替＋**5分アイドル自動アンロード**を必須実装。さらに必要なら将来 GGUF `Q4_K_M`（1.40GB）へ切替可能。 |
| クリップボード復元が早すぎて「元のクリップボード内容」が貼り付く | 中 | 中 | 復元待機時間を 180ms（設定変更可）に設定し、主要アプリ（Slack / Chrome / VS Code / メモ）で実機検証。 |
| 再ビルドのたびにアクセシビリティ権限が切れる | 中 | 高 | 個人用の自己署名証明書を作成して固定署名するスクリプトを用意。 |
| `CGEventTap` がOSタイムアウトで無反応になる | 中 | 中 | `tapDisabledByTimeout` / `tapDisabledByUserInput` を受信したら即 `CGEvent.tapEnable` で自動復帰する。 |
| 専門用語・固有名詞の誤変換（Cohere Transcribe 2.0 はカスタム辞書非対応） | 低〜中 | 中 | まず Nano / 2B の素の精度を確認。必要になれば Phase 3 以降でアプリ側に軽量なローカル置換辞書（JSON）を後処理として追加できる設計とする。 |
| macOS 27 / Apple M5 固有の Core ML ANE バグ | 中 | 低 | `FluidAudio` の #1242 対策済みモデル（`encoder_v3` / `decoder_v4`）を使用。万一 ANE で出力異常が出た場合、`computeUnits` を `.cpuAndGPU` へフォールバックする設定を用意。 |

---

## 6. 参考一次情報リンク

- Cohere Transcribe 2.0（2B）モデルカード: https://huggingface.co/CohereLabs/cohere-transcribe-2.0
- Cohere Transcribe 2.0 Nano（450M）モデルカード: https://huggingface.co/CohereLabs/cohere-transcribe-2.0-nano
- FluidAudio（Core ML Swift ライブラリ / Apache-2.0）: https://github.com/FluidInference/FluidAudio
- FluidAudio Core ML モデル（Nano / 2B）:
  - https://huggingface.co/FluidInference/cohere-transcribe-2.0-nano-coreml
  - https://huggingface.co/FluidInference/cohere-transcribe-2.0-coreml
- transcribe.cpp（GGUF ランタイム / MIT）: https://github.com/handy-computer/transcribe.cpp
  - GGUF 重み: https://huggingface.co/handy-computer/cohere-transcribe-2.0-gguf / `cohere-transcribe-2.0-nano-gguf`
- mlx-audio（Python MLX / MIT）: https://github.com/Blaizzy/mlx-audio
  - MLX 8-bit 重み: https://huggingface.co/mlx-community/cohere-transcribe-2.0-8bit / `cohere-transcribe-2.0-nano-8bit`
- mlx-audio-swift（Swift MLX / MIT）: https://github.com/Blaizzy/mlx-audio-swift
- 既存OSS比較対象:
  - Handy (MIT): https://github.com/cjpais/Handy
  - FluidVoice (GPL-3.0): https://github.com/altic-dev/FluidVoice
  - VoiceInk: https://github.com/Beingpax/VoiceInk

---

## 7. 本人への確認事項（設計時の提案）

実装に入る前に、以下の5点について本人の希望を確認したい（いずれも推奨案どおりで進めれば問題ない設計）。

1. **モデルの優先方針（軽さ重視 vs 最高精度重視）**
   - **推奨案**: 普段は超軽量・高速な **Nano（約505MB、Whisper large-v3 より高精度）** を常駐させ、必要なら設定で **2B（最高精度・約4GB・未使用時は自動メモリ解放）** に切り替えられる構成にする。
   - （別案：最初から「2Bの最高精度を低メモリ約1.5〜2.5GBで常駐」させたい場合は、`transcribe.cpp` の GGUF 量子化版を使う構成に変更可能）
2. **録音ボタンの操作方式**
   - **推奨案**: **押している間だけ録音（Push-to-Talk）** を標準にし、長文用に「1回押して開始・もう1回で終了（トグル）」も設定で切り替えられるようにする。
3. **録音ボタンに使うキー**
   - **推奨案**: **右 `Option` キー（単独押し）**（日本語入力や他のショートカットと衝突しにくい）。
   - （他の候補：右 `Command` キー、`Fn` キー、`Option + Space` など希望があれば指定）
4. **「えーと」「あのー」などのフィラー除去**
   - **推奨案**: 自動で除去して自然な文章にする **`clean` モード** を標準にする（そのまま残す `verbatim` モードも設定で切替可にする）。
5. **自作を進めるか、既存OSSを先に試すか**
   - **推奨案**: 本設計どおり、日本語専用・超軽量な自作Swiftアプリの実装（Phase 0 → Phase 1）へ進む。
   - （補足：もし自作にこだわらず今すぐ使いたいだけなら、MITライセンスの既存OSS `Handy` v0.10.3 がすでに Cohere Transcribe 2.0 に対応済み）

---

## 8. 確定仕様と実装後の検証（2026-12-09）

本人の決定を反映し、Nano q8を既定かつ常駐、2B f16を任意選択かつ5分待機で解放とした。右Command単独の長押しが既定。トグル、右Option／Option＋Spaceのキー選択、モデルの `clean`／`verbatim` 切替、直前の結果のコピー、ログイン時起動の切替を実装した。

### 設計からの変更と理由

- SwiftPMの依存はFluidAudioの `4f2da071b5c4d2fd948676163fb55a4a78e5de3c` に固定。CLTでビルドできた。初回はSwiftPMのバイナリ取得が進まなかったため、公式配布のアーカイブをSHA-256照合後にワークスペース内のSwiftPMキャッシュに置いて再開した。他の作業ツリーでも再利用できるよう、同じアーカイブをこのMacの標準SwiftPMキャッシュにも置いた。
- FluidAudioにモデル取得とキャッシュ検証を委譲。対象はANE対策済みencoder v3／decoder v4。固定した上流版の `base` は旧エクスポートを選ぶため、新エクスポートを得る既定の取得セットを使う。単語タイムスタンプ関連のファイルも取得し、推論時のロードと演算を無効にした。
- クリップボードの読み取れない型とファイルのプロミス型は退避から除外する。50 MBを超えたら貼り付け後の復元を省略する。録音開始時のアプリが前面にあり、Secure Inputやパスワード欄でなければ貼り付けを試みる。同じアプリ内でフォーカス要素の識別子が変わることがあるため、録音時と貼り付け時の要素の同一性は要件にしない。
- 録音中に入力機器が切り替わったら録音を中断し、次回に入力機器とエンジンを取り直す。
- このCLTではSwiftPM標準のテストランナーが利用できなかったため、追加の依存なしで実行できる `swift run VoiceInputChecks` を用意した。アプリは `build/VoiceInput.app` に生成・署名する。

### M5実測

Apple M5・16 GB・macOS 27.2.1・Swift 6.2.4。macOSのKyokoで合成した16 kHzモノラルの日本語WAVをリリースCLIで計測した。ロードは取得済み、推論はファイルの読み込み・変換後から。ピークRSSには共有・ファイルマップ済みページも含まれ、プロセスの物理フットプリントとは別の指標。

| モデル | ロード | 7.30秒の音声 | 44.31秒の音声 | 最大RSS | ピーク物理フットプリント |
|---|---:|---:|---:|---:|---:|
| Nano q8（clean） | 0.24秒 | 0.21〜0.24秒 | 1.06秒 | 92 MiB | 102 MiB |
| 2B f16（verbatim） | 2.85秒 | 11.80〜12.15秒 | 38.41秒 | 3,392 MiB | 221 MiB |
| 2B f16（clean） | 0.26秒 | 10.07秒 | — | — | — |

Nanoは初回取得込みで約41秒、2Bは約154秒でロードできた（初回のデバッグCLI。回線とCore MLのキャッシュに依存）。別回のNanoではロードに18.1秒、ピークRSSは402 MiBだった。どちらのモデルも短文と長文の内容を出力し、長文の全8文を確認した。2BはこのM5では設計見込みより大幅に遅く、デバッグログでは44秒音声の各分割区間で主にencoderに時間を要した。4秒のフィラー入り合成音声では両モードが同じ文を返した。日常発話での除去効果は要確認。

署名済みアプリを起動し、Nanoの準備完了をログで確認した。待機時は `top` で約28 MB、CPU 0.0〜0.1%。4件の自動チェックは無音判定、設定保存、右Commandと⌘Vのイベント処理、モデル読み込みの排他と短縮したアイドル解放タイマー。2BモデルをCLIで解放した直後の物理フットプリントは96.1 MiBから65.3 MiBに下がった。ANE側も含むシステム全体のメモリは計測していない。

本人による権限付与後の録音・貼り付け、IMEと各アプリの組み合わせ、テキスト・画像のクリップボード復元、入力機器の切替、実際の5分待機とログイン時の起動は未確認。起動と試用の手順は [README](../README.md) を参照。

レビュー後は自動チェックを11件に拡充した。専用のテスト用クリップボードと模擬イベントで、読めない型のスキップと容量超過時の貼り付け、別途コピーされた内容の保護、キーやクリック・ドラッグの競合、離したキーの状態照合、権限の再確認を検証した。貼り付け直前にだけAXでフォーカスを確認する。SecureTextFieldの判定には、フォーカス要素とそのサブロールの取得が各1回必要。

### 辞書・履歴・入力機器の追加

- ユーザー辞書は `~/Library/Application Support/VoiceInput/dictionary.txt`。メニューからテキストエディタで開く。UTF-8、1行1件のタブ区切りで、`#` で始まる行と形式外の行を読み飛ばし、同じ語は先頭の登録を採用する。長い一致を優先して元のテキストを一度走査し、置換結果は再置換しない。英数字またはアンダースコアで始まる・終わる語は、その側で別の英数字・アンダースコアに隣接する場合は一致させない。辞書は文字起こし後に読み、貼り付けと履歴の両方に適用する。
- 録音方式はメニューの一段目に並べ、選択中の方式にチェックを付けた。既定は押している間だけ録音。
- 履歴は `~/Library/Application Support/VoiceInput/History/history.json` に保存する。日時・入力先アプリ名・辞書適用後のテキストを貼り付け前に記録する。保存オンと30日が既定で、7日・無期限も選べる。保存をオフにすると新規登録を止め、既存分は設定中の期間と削除操作に従う。期限の確認は起動、履歴の参照・追加、保存期間の変更時に行う。履歴ファイルは必要時に読み、専用ウィンドウを閉じたら表示用データを解放する。
- マイクはシステムの入力を既定とし、明示的な選択はCore Audioの機器UIDで保存する。録音用のAudio Unitにだけ選択を適用し、Mac側の既定入力は変更しない。選択中は機器変更通知を受け取り、リストや次回録音の確認で選択機器が見つからない場合もシステムの入力に戻す。選んだ機器が録音中に外れたらその録音を中断する。 [AppleのCore Audio技術資料](https://developer.apple.com/library/archive/technotes/tn2091/)

自動チェック16件は、辞書の長い語の優先と部分置換防止、履歴の再読込・検索・削除・保存期間・保存オフ、マイク切断時の既定への復帰を含む。テスト用の履歴ウィンドウに日時・アプリ名・テキストが表示され、Core AudioでMacBook Airの内蔵マイクを取得できることを確認した。更新版は署名検証とNanoのロードに成功し、M5の起動直後の待機時は `top` で30〜31 MB、CPU 0.0%だった。実際のAirPodsでの録音・抜き差しと、許可後の録音から別アプリへの自動入力は未確認。

追加機能のレビュー後、Secure Inputまたはセキュアテキスト欄を録音直前・録音終了時・結果の保存直前に確認するようにした。保護中はその結果を破棄し、履歴・直前の結果・自動入力に渡さない。履歴ファイルは作成時と更新時に所有者だけが読み書きできる権限 `0600` を使い、既存ファイルも読込時に権限を絞る。履歴を個別削除した際は、同じテキストの直前結果も消える。

マイクの録音タップは入力機器の形式に従い、受け取ったPCM形式が変わったときに変換器を作り直す。辞書は定義と入力テキストをNFCに揃え、辞書ファイルが存在しても読めない場合は内容を含まない警告をログに記録する。自動チェックは21件。モックで保護された入力を検証し、48 kHzステレオから16 kHzモノラルへ切り替えたテスト用PCMの変換継続を確認した。

ユーザー辞書をタブ専用のテキスト編集から二列表に変更した。旧ファイルからはタブ、全角スペース、連続した半角スペースを区切りとして読める。初回に `dictionary.json` へ移行し、元の `dictionary.txt` は保管する。表で保存した変更は次の文字起こしに適用し、履歴では選択中の結果やその一部分から辞書の入力欄を開ける。
