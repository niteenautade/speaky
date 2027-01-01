# Product

<!-- impeccable:product-schema 1 -->

## Platform

web

## Stack

Static HTML/CSS in `docs/index.html`, deployed by the GitHub Pages workflow. No build step.

## Users

macOS users who talk faster than they type: developers, writers, and knowledge workers who want dictation at the cursor without sending audio to a cloud service.

## Product Purpose

Speaky is a lightweight, 100% offline push-to-talk dictation app for macOS. Hold Option, speak, release: punctuated text lands at the cursor. Success means the visitor trusts that everything runs locally and installs the DMG.

## Positioning

Offline on-device inference with 63 open-source ASR models (tinyasr, whisper.cpp, Moonshine, Shruti, Parakeet) in one catalog, plus shortcut-safe Option push-to-talk. A neighboring cloud dictation product cannot truthfully copy "no network calls, no accounts".

## Operating Context

Visitors arrive from GitHub or word of mouth, usually on a Mac. They evaluate privacy claims, model accuracy/speed, and screenshots, then download the universal DMG for macOS 11+ (Intel and Apple Silicon). All facts live in `README.md` and `docs/index.html`.

## Capabilities and Constraints

- Facts are fixed: 63 models, 36 languages, macOS 11.0+, Intel & Apple Silicon, free & open source, version 1.6.1. Parakeet GGUF models need macOS 13.0+.
- Must stay a single static HTML file with self-hosted Archivo font and existing screenshot assets in `docs/assets/`.
- No invented claims, testimonials, benchmarks, or pricing.

## Brand Commitments

Name: Speaky. Existing icon `docs/assets/icon.png`. Voice: direct, plain, confident about privacy. Current look (cobalt poster) is the anti-reference for this redesign.

## Evidence on Hand

- Real screenshots: `docs/assets/screenshots/settings-{general,models,dictionary,history}.png`, `hud-listening.png`, `hud-transcribing.png`
- Real model data tables in `README.md` and `docs/index.html` (from `src/ModelCatalog.m`)
- App icon and self-hosted Archivo font in `docs/assets/fonts/`.

## Product Principles

1. Prove it runs locally; show the mechanism instead of describing it.
2. One honest spec sheet: real model data, real sizes, real speeds.
3. Zero friction to install: the Download action is always one gaze away.

## Accessibility & Inclusion

WCAG AA contrast, keyboard focus rings, `prefers-reduced-motion` respected.

## Assumptions (inferred headless; not confirmed by user)

- Primary surface is the GitHub Pages site `docs/index.html`.
- Persuade mode: the visitor should download the app.
