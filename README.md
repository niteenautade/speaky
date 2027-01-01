<p align="center">
  <img src="assets/AppIcon.png" width="128" height="128" alt="Speaky app icon">
</p>

<h1 align="center">Speaky</h1>

<p align="center">
  Lightweight, 100% offline macOS push-to-talk dictation powered by <a href="https://github.com/dkaraush/tinyasr">tinyasr</a> and <a href="https://github.com/ggml-org/whisper.cpp">whisper.cpp</a>.<br>
  Universal binary (Intel &amp; Apple Silicon) for macOS 11.0+.
</p>

<p align="center">
  <a href="https://niteenautade.github.io/speaky/"><img src="https://img.shields.io/badge/Website-niteenautade.github.io/speaky-6e8bfe?style=flat-square" alt="Website"></a>
  <a href="https://github.com/niteenautade/speaky/releases/latest"><img src="https://img.shields.io/github/v/release/niteenautade/speaky?style=flat-square" alt="Latest release"></a>
  <img src="https://img.shields.io/badge/platform-macOS%2011%2B-lightgrey?style=flat-square" alt="Platform">
</p>

<p align="center">
  <img src="docs/assets/screenshots/settings-models.png" width="720" alt="Speaky Settings — Models tab">
</p>

## Install from Releases (recommended)

The fastest way to install: download the prebuilt universal app, no toolchain needed.

1. Open **[GitHub Releases → latest](https://github.com/niteenautade/speaky/releases/latest)**.
2. Download **`Speaky-1.7.1.dmg`** (universal binary — Intel &amp; Apple Silicon, macOS 11.0+).
3. Double-click the `.dmg`, then drag **Speaky** into your **Applications** folder.
4. Launch Speaky and grant **Microphone** and **Accessibility** when macOS asks
   (System Settings → Privacy &amp; Security). Accessibility is required to type at your cursor.
5. Open **Settings… (`⌘,`) → Models**, download a model, then hold `⌥` and speak.

On first launch macOS may warn that the app was downloaded from the internet — choose **Open**.
If the build is quarantined, clear it with:

```bash
xattr -dr com.apple.quarantine /Applications/Speaky.app
```

Release builds are signed with a Developer ID and notarized by Apple when the
signing secrets are set in the repository. Local builds are ad-hoc signed, so
clear quarantine only for those builds.

Each release also publishes **`Speaky-1.7.1.dmg.sha256`** so you can verify the download:

```bash
shasum -a 256 -c Speaky-1.7.1.dmg.sha256
```

## Features

- **Option (`⌥`) Push-to-Talk**: Hold `Option` to speak, release to insert punctuated text at your cursor.
- **Shortcut-Safe**: Pressing another key (e.g. `⌥⌫`, `⌥←`) or another modifier while holding `Option` immediately cancels dictation so normal macOS shortcuts keep working.
- **Multi-Model Catalog (Settings → Models)**: Search, filter by language, sort by size / accuracy / speed, download, switch, benchmark, and delete open-source ASR models (`tinyasr` INT4 Zipformer, `whisper.cpp` GGML, **Moonshine** Tiny/Base ONNX in English, Japanese, Mandarin, Arabic, Korean, French, Vietnamese and Ukrainian, **Shruti Hindi** Hindi/English/Hinglish ONNX, and **Parakeet 110M English** GGUF) with **Size**, **Accuracy**, and **Speed (`× realtime`)** displayed.
- **Full Live Transcript Pill**: Auto-expanding, scrollable floating HUD pill that displays the complete live transcript while speaking long sentences.
- **Adaptive Speech Gain**: Built-in DC filter + automatic gain control (`Auto Gain` / `Extra Boost (+26 dB)`) for soft-spoken voices and quiet microphones.
- **Custom Dictionary (Settings → Dictionary)**: Add custom names, jargon, or `"Misheard → Correct"` rules to bias ASR decoding (`tinyasr` context biasing + `whisper.cpp` prompt) and auto-correct live & final transcripts.
- **Sidebar Settings Window (General · Models · Dictionary · History)**: Resizable source-list layout with grouped General sections, model catalog with size/speed/accuracy, dictionary editor, and transcript history.
- **Transcript History**: Keeps the last 20 dictations with raw ASR and corrected text, target app/delivery metadata, and playable original 16 kHz audio; original/corrected toggle, delete, and clear.
- **Smart Formatting & Grammar Cleanup**: Optional smart formatting (lists, paragraphs, numbers, dates, times) plus offline Harper, T5-Efficient-Tiny, and CoEdIT-Small grammar models.
- **Offline Multilingual Models**: Moonshine (Tiny + Base) for fast English dictation, plus Japanese, Mandarin, Arabic, Korean, French, Vietnamese, Ukrainian, and Shruti Hindi for Hindi/English/Hinglish, all downloaded on demand.
- **Configurable Settings**: Menu bar **Settings… (`⌘,`)** for Trigger Key, Microphone, Mic Sensitivity, Text Insertion (`CGEvent` Direct Typing or `⌘V` Clipboard Paste), Decoding Speed, Launch at Login, HUD visibility, and feedback sounds.
- **Beam or Greedy Decoding**: the **Decoding Speed** control reaches tinyasr, whisper.cpp, Shruti and Moonshine (Balanced = beam 4, Fastest = greedy). Parakeet uses its own fixed decoding strategy.
- **Resumable Downloads**: an interrupted model download keeps its partial file and continues from where it stopped on the next attempt; the finished file is checked against its expected byte size before use.

## Supported ASR models

64 open-source models across 36 languages, all running on-device. Sizes are download sizes; speed is realtime factor (audio seconds per decode second), measured on this Mac unless noted. Pick one in **Settings → Models**.

**TinyASR** — Zipformer, INT4, ~30–40 MB, ~45× realtime. 38 models covering 75+ languages, all from the same engine.

| Model | Languages | Size | Accuracy | Speed |
| --- | --- | ---: | ---: | ---: |
| TinyASR English+ | EN, ES, IT, PT | 32.2 MB | ~92% | 45× |
| TinyASR EN / RU / UK | EN, RU, UK | 33.4 MB | ~92–95% | 45× |
| TinyASR French / German | FR, DE | 32.3 MB | ~91–92% | 45× |
| TinyASR Hindi / Marathi / Urdu | HI, MR, UR | 31.9 MB | ~82–90% | 45× |
| TinyASR Arabic | Arabic | 31.3 MB | ~95% | 45× |
| TinyASR Japanese | Japanese | 38.8 MB | ~92% | 45× |
| TinyASR Korean | Korean | 37.8 MB | ~94–95% | 45× |
| TinyASR Chinese | Chinese | 37.2 MB | ~90% | 45× |
| TinyASR Vietnamese | Vietnamese | 36.8 MB | ~93% | 45× |
| TinyASR Turkish / Azerbaijani | TR, AZ | 31.3 MB | ~92–93% | 45× |
| TinyASR Indonesian / Malay | ID, MS | 31.3 MB | ~91–94% | 45× |
| TinyASR Persian | Persian | 35.8 MB | ~94% | 45× |
| TinyASR Polish / Czech / Slovak | PL, CS, SK | 31.8 MB | ~92–94% | 45× |
| TinyASR Dutch / Swedish / Norwegian / Danish / Icelandic / Afrikaans | NL, SV, NO, DA, IS, AF | 38.3 MB | ~81–89% | 45× |
| TinyASR Thai / Lao | TH, LO | 36.8 MB | ~85–91% | 45× |
| TinyASR Bengali | Bengali | 35.8 MB | ~86% | 45× |
| TinyASR Ukrainian | Ukrainian | 36.8 MB | ~88–93% | 45× |
| TinyASR Romanian / Albanian | RO, SQ | 36.8 MB | ~89% | 45× |
| TinyASR Hungarian / Finnish / Estonian | HU, FI, ET | 37.8 MB | ~86–91% | 45× |
| TinyASR Kazakh / Kyrgyz | KK, KY | 37.8 MB | ~90–92% | 45× |
| TinyASR Uzbek | Uzbek | 34.2 MB | ~90% | 45× |
| TinyASR Tamil / Telugu / Kannada / Malayalam | TA, TE, KN, ML | 38.7 MB | ~75–82% | 45× |
| TinyASR Burmese | Burmese | 35.8 MB | ~93% | 45× |
| TinyASR Greek | Greek | 35.8 MB | ~89% | 45× |
| TinyASR Hebrew | Hebrew | 37.8 MB | ~80% | 45× |
| TinyASR Mongolian | Mongolian | 36.7 MB | ~88% | 45× |
| TinyASR Belarusian | Belarusian | 36.8 MB | ~89% | 45× |
| TinyASR Amharic | Amharic | 36.7 MB | ~82% | 45× |
| TinyASR Tajik | Tajik | 36.7 MB | ~88% | 45× |
| TinyASR Lithuanian / Latvian | LT, LV | 36.8 MB | ~88–93% | 45× |
| TinyASR Georgian / Armenian | KA, HY | 36.8 MB | ~87% | 45× |
| TinyASR Bulgarian / Serbian / Croatian / Bosnian / Slovenian / Macedonian | BG, SR, HR, BS, SL, MK | 36.8 MB | ~91% | 45× |
| TinyASR Gujarati / Bengali / Punjabi / Sinhala / Odia / Assamese | GU, BN, PA, SI, OR, AS | 38.3 MB | ~80–82% | 45× |
| TinyASR Kurdish | Kurdish | 36.8 MB | ~65% | 45× |
| TinyASR Cantonese | Cantonese | 39.7 MB | ~89% | 45× |
| TinyASR English / Persian | EN, FA | 30.1 MB | ~92% | 45× |
| TinyASR English / Khmer | EN, KM | 30.1 MB | ~92% | 45× |
| TinyASR Turkmen | Turkmen | 36.8 MB | unscored | 45× |
| TinyASR Tatar / Bashkir | TT, BA | 37.8 MB | unscored | 45× |

**Whisper** — whisper.cpp GGML, English

| Model | Quantization | Size | Accuracy | Speed |
| --- | --- | ---: | ---: | ---: |
| Whisper Tiny.en | Q5_1 | 32.2 MB | ~94% | 16× |
| Whisper Tiny.en | F16 | 77.7 MB | ~94.6% | 14× |
| Whisper Base.en | Q5_1 | 59.7 MB | ~95.5% | 9× |
| Whisper Base.en | F16 | 148.0 MB | ~95.9% | 7× |
| Whisper Small.en | Q5_1 | 190.1 MB | ~96.5% | 3× |
| Whisper Small.en | F16 | 487.6 MB | ~96.8% | 2× |

**Moonshine** — ONNX INT8 + GGUF streaming, 8 languages

| Model | Language | Size | Accuracy | Speed |
| --- | --- | ---: | ---: | ---: |
| Moonshine Streaming Tiny (Q8_0 GGUF) | English | 50.5 MB | ~88% | ~9× |
| Moonshine Tiny (Q8) | English | 31.5 MB | ~94% | 3.3× |
| Moonshine Tiny Japanese | Japanese | 31.8 MB | ~90% | 2.8× |
| Moonshine Tiny Mandarin | Mandarin | 31.8 MB | ~94% | 3.0× |
| Moonshine Tiny Arabic | Arabic | 31.8 MB | ~54% | 2.7× |
| Moonshine Tiny Korean | Korean | 31.8 MB | ~77% | 2.4× |
| Moonshine Tiny French | French | 31.8 MB | ~76% | 3.2× |
| Moonshine Tiny Vietnamese | Vietnamese | 41.5 MB | ~90% | 2.6× |
| Moonshine Tiny Ukrainian | Ukrainian | 41.5 MB | ~90% | 3.2× |
| Moonshine Base English | English | 66.2 MB | ~92% | 1.5× |
| Moonshine Base Japanese | Japanese | 66.7 MB | ~85% | 1.4× |
| Moonshine Base Mandarin | Mandarin | 66.7 MB | ~94% | 1.5× |
| Moonshine Base Korean | Korean | 66.7 MB | ~83% | 1.2× |
| Moonshine Base Ukrainian | Ukrainian | 80.5 MB | ~86% | 1.5× |

**Shruti** — ONNX, Hindi / English / Hinglish

| Model | Languages | Size | Accuracy | Speed |
| --- | --- | ---: | ---: | ---: |
| Shruti Hindi | Hindi, English, Hinglish | 32.1 MB | Good (Hindi) | 4× |

**Parakeet** — NVIDIA TDT-CTC 110M, GGUF English, under 250 MB

| Model | Quantization | Size | Accuracy | Speed |
| --- | --- | ---: | ---: | ---: |
| Parakeet 110M English | F16 | 229 MB | ~97.6% (2.43% WER, LibriSpeech test-clean) | ~149× (M4 CPU) |
| Parakeet 110M English | Q8_0 | 135 MB | ~97.6% (2.43% WER) | ~149× (M4 CPU) |
| Parakeet 110M English | Q6_K | 112 MB | ~97.6% (2.44% WER) | ~149× (M4 CPU) |
| Parakeet 110M English | Q5_K_M | 101 MB | ~97.5% (2.47% WER) | ~149× (M4 CPU) |
| Parakeet 110M English | Q4_K_M | 90 MB | ~97.5% (2.53% WER) | ~149× (M4 CPU) |

Parakeet GGUF models run through the vendored transcribe.cpp runtime, which loads only when a Parakeet model is active. The runtime needs **macOS 13.0 or later**; other models keep the macOS 11.0+ minimum. Accuracy and speed come from the model author's published figures.

## Screenshots

| General | Models |
| --- | --- |
| ![General](docs/assets/screenshots/settings-general.png) | ![Models](docs/assets/screenshots/settings-models.png) |
| **Dictionary** | **History** |
| ![Dictionary](docs/assets/screenshots/settings-dictionary.png) | ![History](docs/assets/screenshots/settings-history.png) |

<p align="center">
  <img src="docs/assets/screenshots/hud-listening.png" height="40" alt="Listening pill">
  &nbsp;&nbsp;
  <img src="docs/assets/screenshots/hud-transcribing.png" height="40" alt="Transcribing pill">
</p>

## Build & Run from Source

Only needed if you want to compile it yourself. Requires Xcode command line tools and Rust.


Install directly to `/Applications/Speaky.app` and launch:

```bash
./scripts/install.sh
```

Or build a universal drag-and-drop macOS `.dmg` installer (`build/Speaky-1.7.1.dmg`):

```bash
UNIVERSAL=1 ./scripts/package_dmg.sh
```

Or run locally from `build/Speaky.app`:

```bash
./scripts/run.sh
```

Or build and test separately:

```bash
make test
./scripts/build.sh
```

## Permissions on macOS

On first launch, grant:
1. **Microphone** — to record audio while holding `Option`.
2. **Accessibility** (System Settings → Privacy & Security → Accessibility) — to type text directly at the cursor and cancel `Option+key` shortcuts.

## Website

The project page lives at [niteenautade.github.io/speaky](https://niteenautade.github.io/speaky/) (source: [`docs/index.html`](docs/index.html)). GitHub Pages serves it directly from the `docs` folder on `master`; there is no Pages workflow.
