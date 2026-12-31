ARCH ?= $(shell uname -m)
HOST_ARCH := $(shell uname -m)
MIN_MACOS ?= 11.0

ifeq ($(ARCH),arm64)
  RUST_TARGET := aarch64-apple-darwin
else
  RUST_TARGET := x86_64-apple-darwin
endif

CC := clang
CXX := clang++
ARCH_FLAGS := -arch $(ARCH) -mmacosx-version-min=$(MIN_MACOS)
OBJC_FLAGS := -fobjc-arc -O2 -Wall -Wextra -Wno-unused-parameter $(ARCH_FLAGS)
OBJCXX_FLAGS := $(OBJC_FLAGS) -std=c++17
INCLUDES := -Isrc -Ivendor/tinyasr/include -Ivendor/speaky_cleanup/include -Ivendor/whisper.cpp/include -Ivendor/whisper.cpp/ggml/include -Ivendor/onnxruntime/include

# Reuse default target/release/libtinyasr.a on native host if already built,
# otherwise build per-target so universal x86_64 + arm64 builds stay clean.
NATIVE_TINYASR := vendor/tinyasr/target/release/libtinyasr.a
TARGET_TINYASR := vendor/tinyasr/target/$(RUST_TARGET)/release/libtinyasr.a
ifeq ($(ARCH),$(HOST_ARCH))
  ifneq ($(wildcard $(NATIVE_TINYASR)),)
    TINYASR_LIB := $(NATIVE_TINYASR)
    TINYASR_DIR := vendor/tinyasr/target/release
  else
    TINYASR_LIB := $(TARGET_TINYASR)
    TINYASR_DIR := vendor/tinyasr/target/$(RUST_TARGET)/release
  endif
else
  TINYASR_LIB := $(TARGET_TINYASR)
  TINYASR_DIR := vendor/tinyasr/target/$(RUST_TARGET)/release
endif

WHISPER_LIB := vendor/whisper.cpp/build-static/libwhisper-$(ARCH).a

NATIVE_CLEANUP := vendor/speaky_cleanup/target/release/libspeaky_cleanup.a
TARGET_CLEANUP := vendor/speaky_cleanup/target/$(RUST_TARGET)/release/libspeaky_cleanup.a
ifeq ($(ARCH),$(HOST_ARCH))
  ifneq ($(wildcard $(NATIVE_CLEANUP)),)
    CLEANUP_LIB := $(NATIVE_CLEANUP)
    CLEANUP_DIR := vendor/speaky_cleanup/target/release
  else
    CLEANUP_LIB := $(TARGET_CLEANUP)
    CLEANUP_DIR := vendor/speaky_cleanup/target/$(RUST_TARGET)/release
  endif
else
  CLEANUP_LIB := $(TARGET_CLEANUP)
  CLEANUP_DIR := vendor/speaky_cleanup/target/$(RUST_TARGET)/release
endif

LDFLAGS := $(ARCH_FLAGS) -L$(TINYASR_DIR) -ltinyasr \
	-L$(CLEANUP_DIR) -lspeaky_cleanup \
	-Lvendor/whisper.cpp/build-static -lwhisper-$(ARCH) \
	-lz \
	-framework Accelerate -framework AppKit -framework AVFoundation -framework AudioToolbox \
	-framework CoreGraphics -framework ApplicationServices -framework Carbon -framework QuartzCore \
	-framework ServiceManagement \
	-Lvendor/onnxruntime/lib -lonnxruntime \
	-Wl,-rpath,@executable_path/../Frameworks \
	-Wl,-rpath,@loader_path/../vendor/onnxruntime/lib \
	-Wl,-rpath,@loader_path/../../vendor/onnxruntime/lib \
	-Wl,-dead_strip

BUILD_DIR := build
OBJ_DIR := $(BUILD_DIR)/obj-$(ARCH)

CORE_SRCS := \
	src/AppLogger.m \
	src/WordDictionary.m \
	src/FillerWordRemover.m \
	src/SelfCorrectionDetector.m \
	src/TextFormatter.m \
	src/ModelCatalog.m \
	src/AppSettings.m \
	src/TranscriptParser.m \
	src/OptionKeyStateMachine.m \
	src/GzipDecoder.m \
	src/ModelStore.m \
	src/TranscriptHistoryStore.m \
	src/TinyASREngine.m \
	src/GrammarCleanupEngine.m \
	src/AudioResampler.m \
	src/AudioGainProcessor.m

APP_CXX_SRCS := \
	src/WhisperASREngine.mm \
	src/ShrutiASREngine.mm

APP_SRCS := \
	$(CORE_SRCS) \
	src/MoonshineASREngine.m \
	src/AudioCapture.m \
	src/TextInjector.m \
	src/PermissionManager.m \
	src/OptionKeyMonitor.m \
	src/FloatingHUD.m \
	src/SettingsTheme.m \
	src/SettingsControls.m \
	src/SettingsWindowController.m \
	src/StatusBarController.m \
	src/AppDelegate.m \
	src/main.m

APP_OBJS := $(patsubst src/%.m,$(OBJ_DIR)/%.o,$(APP_SRCS)) $(patsubst src/%.mm,$(OBJ_DIR)/%.mm.o,$(APP_CXX_SRCS))
CORE_OBJS := $(patsubst src/%.m,$(OBJ_DIR)/%.o,$(CORE_SRCS))
CORE_CXX_OBJS := $(patsubst src/%.mm,$(OBJ_DIR)/%.mm.o,$(APP_CXX_SRCS))
TEST_OBJS := $(CORE_OBJS) $(filter-out $(OBJ_DIR)/ShrutiASREngine.mm.o,$(CORE_CXX_OBJS))

.PHONY: all app test clean tinyasr whisper install dmg

all: app

tinyasr: $(TINYASR_LIB)

whisper: $(WHISPER_LIB)

$(TARGET_TINYASR):
	cd vendor/tinyasr && cargo build --release --features c-api --target $(RUST_TARGET)

$(NATIVE_TINYASR):
	cd vendor/tinyasr && cargo build --release --features c-api

CLEANUP_SRCS := $(wildcard vendor/speaky_cleanup/src/*.rs) vendor/speaky_cleanup/Cargo.toml vendor/speaky_cleanup/include/speaky_cleanup.h

$(TARGET_CLEANUP): $(CLEANUP_SRCS)
	cd vendor/speaky_cleanup && MACOSX_DEPLOYMENT_TARGET=$(MIN_MACOS) cargo build --release --target $(RUST_TARGET)

$(NATIVE_CLEANUP): $(CLEANUP_SRCS)
	cd vendor/speaky_cleanup && MACOSX_DEPLOYMENT_TARGET=$(MIN_MACOS) cargo build --release

$(WHISPER_LIB):
	MIN_MACOS=$(MIN_MACOS) ./scripts/build_whisper.sh $(ARCH)

$(OBJ_DIR)/%.o: src/%.m
	@mkdir -p $(OBJ_DIR)
	$(CC) $(OBJC_FLAGS) $(INCLUDES) -c $< -o $@

$(OBJ_DIR)/%.mm.o: src/%.mm
	@mkdir -p $(OBJ_DIR)
	$(CXX) $(OBJCXX_FLAGS) $(INCLUDES) -c $< -o $@

$(BUILD_DIR)/Speaky-$(ARCH): $(TINYASR_LIB) $(CLEANUP_LIB) $(WHISPER_LIB) $(APP_OBJS)
	@mkdir -p $(BUILD_DIR)
	$(CXX) $(OBJC_FLAGS) $(APP_OBJS) $(LDFLAGS) -o $@
	strip -x $@

app: $(BUILD_DIR)/Speaky-$(ARCH)

test: $(TINYASR_LIB) $(CLEANUP_LIB) $(WHISPER_LIB) $(CORE_OBJS) tests/test_main.m
	@mkdir -p $(BUILD_DIR)
	$(CXX) $(OBJC_FLAGS) $(INCLUDES) $(TEST_OBJS) tests/test_main.m $(filter-out -Lvendor/onnxruntime/lib -lonnxruntime,$(LDFLAGS)) -o $(BUILD_DIR)/test_runner
	$(BUILD_DIR)/test_runner

install:
	./scripts/install.sh

dmg:
	./scripts/package_dmg.sh

clean:
	rm -rf $(BUILD_DIR)
