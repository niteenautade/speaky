# Vendored ONNX Runtime (macOS universal)

- Version: 1.16.3 (macOS universal2, x86_64 + arm64)
- Source: https://github.com/microsoft/onnxruntime/releases/tag/v1.16.3
- Files: `include/` (C/C++ API headers), `lib/libonnxruntime.1.16.3.dylib` (stripped, ad-hoc signed), `LICENSE`, `ThirdPartyNotices.txt`
- License: MIT (see LICENSE)

Used by `src/ShrutiASREngine.mm` to run Shruti Hindi ONNX graphs offline.
`scripts/build.sh` copies the dylib into `Speaky.app/Contents/Frameworks` and the binary resolves it via `@rpath/libonnxruntime.1.16.3.dylib`.
