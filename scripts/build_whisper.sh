#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WHISPER_DIR="$ROOT_DIR/vendor/whisper.cpp"
OUT_DIR="$WHISPER_DIR/build-static"
OBJ_DIR="$OUT_DIR/obj"
GEN_DIR="$OUT_DIR/gen"
LIB_PATH="$OUT_DIR/libwhisper.a"

if [ -f "$LIB_PATH" ]; then
  echo "Using cached $LIB_PATH"
  exit 0
fi

mkdir -p "$OBJ_DIR" "$GEN_DIR"

cat > "$GEN_DIR/ggml-version.h" << 'EOF'
#pragma once
#define GGML_VERSION "1.0.0"
#define GGML_COMMIT  "local"
#define GGML_VERSION_MAJOR (1)
#define GGML_VERSION_MINOR (0)
#define GGML_VERSION_PATCH (0)
EOF

COMMON_DEFS=(
  -DGGML_USE_CPU
  -DGGML_USE_ACCELERATE
  -DACCELERATE_NEW_LAPACK
  -DACCELERATE_LAPACK_ILP64
  -DGGML_USE_LLAMAFILE
  -DGGML_SCHED_MAX_COPIES=4
  -D_XOPEN_SOURCE=600
  -D_DARWIN_C_SOURCE
  -DWHISPER_VERSION=\"1.8.0\"
)

ARCH_FLAGS=(-mavx -mavx2 -mfma -mf16c -mfxsr)
INC_FLAGS=(
  "-I$GEN_DIR"
  "-I$WHISPER_DIR/include"
  "-I$WHISPER_DIR/src"
  "-I$WHISPER_DIR/ggml/include"
  "-I$WHISPER_DIR/ggml/src"
  "-I$WHISPER_DIR/ggml/src/ggml-cpu"
)

C_FLAGS=(-O3 -std=c11 -mmacosx-version-min=14.0 -DNDEBUG -fPIC "${COMMON_DEFS[@]}" "${ARCH_FLAGS[@]}" "${INC_FLAGS[@]}")
CXX_FLAGS=(-O3 -std=c++17 -mmacosx-version-min=14.0 -DNDEBUG -fPIC "${COMMON_DEFS[@]}" "${ARCH_FLAGS[@]}" "${INC_FLAGS[@]}")

C_SRCS=(
  "$WHISPER_DIR/ggml/src/ggml.c"
  "$WHISPER_DIR/ggml/src/ggml-alloc.c"
  "$WHISPER_DIR/ggml/src/ggml-quants.c"
  "$WHISPER_DIR/ggml/src/ggml-cpu/ggml-cpu.c"
  "$WHISPER_DIR/ggml/src/ggml-cpu/quants.c"
  "$WHISPER_DIR/ggml/src/ggml-cpu/arch/x86/quants.c"
)

CXX_SRCS=(
  "$WHISPER_DIR/ggml/src/ggml.cpp"
  "$WHISPER_DIR/ggml/src/ggml-backend.cpp"
  "$WHISPER_DIR/ggml/src/ggml-backend-dl.cpp"
  "$WHISPER_DIR/ggml/src/ggml-backend-meta.cpp"
  "$WHISPER_DIR/ggml/src/ggml-backend-reg.cpp"
  "$WHISPER_DIR/ggml/src/ggml-opt.cpp"
  "$WHISPER_DIR/ggml/src/ggml-threading.cpp"
  "$WHISPER_DIR/ggml/src/gguf.cpp"
  "$WHISPER_DIR/ggml/src/ggml-cpu/ggml-cpu.cpp"
  "$WHISPER_DIR/ggml/src/ggml-cpu/repack.cpp"
  "$WHISPER_DIR/ggml/src/ggml-cpu/hbm.cpp"
  "$WHISPER_DIR/ggml/src/ggml-cpu/traits.cpp"
  "$WHISPER_DIR/ggml/src/ggml-cpu/binary-ops.cpp"
  "$WHISPER_DIR/ggml/src/ggml-cpu/unary-ops.cpp"
  "$WHISPER_DIR/ggml/src/ggml-cpu/vec.cpp"
  "$WHISPER_DIR/ggml/src/ggml-cpu/ops.cpp"
  "$WHISPER_DIR/ggml/src/ggml-cpu/amx/amx.cpp"
  "$WHISPER_DIR/ggml/src/ggml-cpu/amx/mmq.cpp"
  "$WHISPER_DIR/ggml/src/ggml-cpu/tiled/tiled.cpp"
  "$WHISPER_DIR/ggml/src/ggml-cpu/tiled/tiled-kernel.cpp"
  "$WHISPER_DIR/ggml/src/ggml-cpu/llamafile/sgemm.cpp"
  "$WHISPER_DIR/ggml/src/ggml-cpu/arch/x86/repack.cpp"
  "$WHISPER_DIR/ggml/src/ggml-cpu/arch/x86/cpu-feats.cpp"
  "$WHISPER_DIR/src/aneforge/whisper-aneforge.cpp"
  "$WHISPER_DIR/src/whisper.cpp"
)

echo "==> Compiling whisper.cpp + ggml static library..."
OBJS=()
PIDS=()

for src in "${C_SRCS[@]}"; do
  base="$(echo "$src" | sed "s|$WHISPER_DIR/||; s|/|_|g; s|\.c$|.c.o|")"
  obj="$OBJ_DIR/$base"
  OBJS+=("$obj")
  if [ ! -f "$obj" ]; then
    clang "${C_FLAGS[@]}" -c "$src" -o "$obj" &
    PIDS+=($!)
    if [ "${#PIDS[@]}" -ge 4 ]; then
      wait "${PIDS[0]}"
      PIDS=("${PIDS[@]:1}")
    fi
  fi
done

for src in "${CXX_SRCS[@]}"; do
  base="$(echo "$src" | sed "s|$WHISPER_DIR/||; s|/|_|g; s|\.cpp$|.o|")"
  obj="$OBJ_DIR/$base"
  OBJS+=("$obj")
  if [ ! -f "$obj" ]; then
    clang++ "${CXX_FLAGS[@]}" -c "$src" -o "$obj" &
    PIDS+=($!)
    if [ "${#PIDS[@]}" -ge 4 ]; then
      wait "${PIDS[0]}"
      PIDS=("${PIDS[@]:1}")
    fi
  fi
done

for pid in "${PIDS[@]}"; do
  wait "$pid"
done

ar rcs "$LIB_PATH" "${OBJS[@]}"
ranlib "$LIB_PATH"
echo "Built $LIB_PATH ($(ls -lh "$LIB_PATH" | awk '{print $5}'))"
