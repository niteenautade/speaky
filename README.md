# Speaky

A lightweight, offline macOS push-to-talk dictation tool powered by [`dkaraush/tinyasr`](https://github.com/dkaraush/tinyasr) and [`ggml-org/whisper.cpp`](https://github.com/ggml-org/whisper.cpp). Built natively in Objective-C/C++ + AppKit for fast builds, small app size, and Intel macOS Sonoma compatibility (including MacBook Air 2017).

## Features

- **Option (`⌥`) Push-to-Talk**: Hold `Option` to speak, release to insert punctuated text at your cursor.
- **Shortcut-Safe**: Pressing another key (e.g. `⌥⌫`, `⌥←`) or another modifier while holding `Option` immediately cancels dictation so normal macOS shortcuts keep working.
- **Multi-Model Catalog (Settings → Models)**: Browse, download, switch, benchmark, and delete open-source ASR models (`tinyasr` INT4 Zipformer and `whisper.cpp` GGML models) with exact **Size** and **Speed (`× realtime`)** displayed.
- **Full Live Transcript Pill**: Auto-expanding, scrollable floating HUD pill that displays the complete live transcript while speaking long sentences.
- **Configurable Settings**: Menu bar **Settings… (`⌘,`)** for Trigger Key, Microphone, Text Insertion (Direct `CGEvent` Typing or `⌘V` Clipboard Paste), Decoding Speed, HUD visibility, and feedback sounds.

## Install, Build & Run

Install directly to `/Applications/Speaky.app` and launch:

```bash
./scripts/install.sh
```

Or build a drag-and-drop macOS `.dmg` installer (`build/Speaky-1.0.0.dmg`):

```bash
./scripts/package_dmg.sh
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

## Permissions on macOS Sonoma

On first launch, grant:
1. **Microphone** — to record audio while holding `Option`.
2. **Accessibility** (System Settings → Privacy & Security → Accessibility) — to type text directly at the cursor and cancel `Option+key` shortcuts.
