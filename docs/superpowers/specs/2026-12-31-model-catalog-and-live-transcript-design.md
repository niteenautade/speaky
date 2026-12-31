# Model Catalog, Multi-Engine ASR, and Full Live Transcript Design

## Goals
1. Allow users to browse, download, switch between, benchmark, and delete open-source ASR models (`tinyasr` and `whisper.cpp` GGML models) from a **Models** tab in Settings.
2. Display each model's **download size** and **speed** (baseline CPU estimate plus actual measured `× realtime` on the user's Mac).
3. Fix live transcript cutoff in `FloatingHUD` so long multi-sentence dictations wrap cleanly across multiple lines and remain completely visible while speaking.

## Architecture
- **`ASREngine` protocol** (`src/ASREngine.h`): Shared interface (`startSessionWithLanguage:beamWidth:error:`, `pushFloatSamplesData:onPreview:`, `finishSessionWithCompletion:`, `cancelSession`, `modelIdentifier`) implemented by `TinyASREngine` and `WhisperASREngine`.
- **`WhisperASREngine`** (`src/WhisperASREngine.h/.mm`): Wraps static `libwhisper.a` compiled from `vendor/whisper.cpp` (`clang++ -O3`, Apple Accelerate, x86_64 AVX/AVX2) without `cmake`. Buffers 16 kHz mono Float32 samples during Push-to-Talk, optionally emits periodic preview updates for fast models, and runs `whisper_full` on release.
- **`ModelCatalog` & `ModelStore`** (`src/ModelCatalog.h/.m`, `src/ModelStore.h/.m`):
  - Catalog entries include `tinyasr` packs (`en-es-it-pt`, `en-ru-uk`, `fr-de`, `hi-mr-ur`) and `whisper.cpp` GGML models (`ggml-tiny.en-q5_1.bin`, `ggml-tiny.en.bin`, `ggml-base.en-q5_1.bin`, `ggml-base.en.bin`, `ggml-small.en-q5_1.bin`, `ggml-small.en.bin`).
  - Tracks exact file size, estimated speed rating, and measured `× realtime` speed (`audioDuration / decodeDuration`) in `AppSettings`.
  - Supports downloading `.gz` (gunzipped) and raw `.bin` files atomically, switching active models in background, and deleting non-active models.
- **`SettingsWindowController`** (`src/SettingsWindowController.m`): Two-tab UI (**General** | **Models**). **Models** tab uses an `NSTableView` showing Model, Size, Speed, Status, and Download/Use/Delete actions, plus a **Test Speed** button.
- **`FloatingHUD`** (`src/FloatingHUD.m`): Replaces the single-line truncating label with an auto-expanding wrapping `NSTextView` inside an `NSScrollView` (up to `540 px` wide × `220 px` tall) that auto-scrolls to the latest spoken words.
