# Vendored transcribe.cpp runtime (macOS universal)

- Project: [handy-computer/transcribe.cpp](https://github.com/handy-computer/transcribe.cpp)
- Version: 0.6.0 (`TranscribeCpp.xcframework.zip` release asset)
- Files: `include/` (public C API headers), `lib/libCTranscribe.dylib` (macOS arm64 + x86_64, unmodified), `LICENSE`
- License: MIT (see `LICENSE`)

Used by `src/ParakeetASREngine.mm` to run the Parakeet GGUF models in the catalog.
The dylib requires macOS 13.0 or later. `scripts/build.sh` stores it gzip-compressed
in `Speaky.app/Contents/Resources/libCTranscribe.dylib.gz`; the engine unpacks and
loads it only when a Parakeet model is active. Local builds also accept the raw
`lib/libCTranscribe.dylib` directly.
