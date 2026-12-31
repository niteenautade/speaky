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
2. Download **`Speaky-1.6.0.dmg`** (universal binary — Intel &amp; Apple Silicon, macOS 11.0+).
3. Double-click the `.dmg`, then drag **Speaky** into your **Applications** folder.
4. Launch Speaky and grant **Microphone** and **Accessibility** when macOS asks
   (System Settings → Privacy &amp; Security). Accessibility is required to type at your cursor.
5. Open **Settings… (`⌘,`) → Models**, download a model, then hold `⌥` and speak.

On first launch macOS may warn that the app was downloaded from the internet — choose **Open**.
If the build is quarantined, clear it with:

```bash
xattr -dr com.apple.quarantine /Applications/Speaky.app
```

Each release also publishes **`Speaky-1.6.0.dmg.sha256`** so you can verify the download:

```bash
shasum -a 256 -c Speaky-1.6.0.dmg.sha256
```

## Features

- **Option (`⌥`) Push-to-Talk**: Hold `Option` to speak, release to insert punctuated text at your cursor.
- **Shortcut-Safe**: Pressing another key (e.g. `⌥⌫`, `⌥←`) or another modifier while holding `Option` immediately cancels dictation so normal macOS shortcuts keep working.
- **Multi-Model Catalog (Settings → Models)**: Search, filter by language, sort by size / accuracy / speed, download, switch, benchmark, and delete open-source ASR models (`tinyasr` INT4 Zipformer, `whisper.cpp` GGML, **Moonshine** Tiny/Base ONNX in English, Japanese, Mandarin, Arabic, Korean, French, Vietnamese and Ukrainian, and **Shruti Hindi** Hindi/English/Hinglish ONNX) with **Size**, **Accuracy**, and **Speed (`× realtime`)** displayed.
- **Full Live Transcript Pill**: Auto-expanding, scrollable floating HUD pill that displays the complete live transcript while speaking long sentences.
- **Adaptive Speech Gain**: Built-in DC filter + automatic gain control (`Auto Gain` / `Extra Boost (+26 dB)`) for soft-spoken voices and quiet microphones.
- **Custom Dictionary (Settings → Dictionary)**: Add custom names, jargon, or `"Misheard → Correct"` rules to bias ASR decoding (`tinyasr` context biasing + `whisper.cpp` prompt) and auto-correct live & final transcripts.
- **Sidebar Settings Window (General · Models · Dictionary · History)**: Resizable source-list layout with grouped General sections, model catalog with size/speed/accuracy, dictionary editor, and transcript history.
- **Transcript History**: Keeps the last 20 dictations with raw ASR and corrected text, target app/delivery metadata, and playable original 16 kHz audio; original/corrected toggle, delete, and clear.
- **Smart Formatting & Grammar Cleanup**: Optional smart formatting (lists, paragraphs, numbers, dates, times) plus offline Harper, T5-Efficient-Tiny, and CoEdIT-Small grammar models.
- **Offline Multilingual Models**: Moonshine (Tiny + Base) for fast English dictation, plus Japanese, Mandarin, Arabic, Korean, French, Vietnamese, Ukrainian, and Shruti Hindi for Hindi/English/Hinglish, all downloaded on demand.
- **Configurable Settings**: Menu bar **Settings… (`⌘,`)** for Trigger Key, Microphone, Mic Sensitivity, Text Insertion (`CGEvent` Direct Typing or `⌘V` Clipboard Paste), Decoding Speed, Launch at Login, HUD visibility, and feedback sounds.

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

Or build a universal drag-and-drop macOS `.dmg` installer (`build/Speaky-1.6.0.dmg`):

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

The project page lives at [niteenautade.github.io/speaky](https://niteenautade.github.io/speaky/) (source: [`docs/index.html`](docs/index.html), deployed by the Pages workflow).
