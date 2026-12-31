CC := clang
CXX := clang++
OBJC_FLAGS := -fobjc-arc -O2 -Wall -Wextra -Wno-unused-parameter -mmacosx-version-min=14.0
OBJCXX_FLAGS := $(OBJC_FLAGS) -std=c++17
INCLUDES := -Isrc -Ivendor/tinyasr/include -Ivendor/whisper.cpp/include -Ivendor/whisper.cpp/ggml/include
LDFLAGS := -Lvendor/tinyasr/target/release -ltinyasr \
	-Lvendor/whisper.cpp/build-static -lwhisper \
	-lc++ -lz \
	-framework Accelerate -framework AppKit -framework AVFoundation -framework AudioToolbox \
	-framework CoreGraphics -framework ApplicationServices -framework Carbon -framework QuartzCore \
	-framework ServiceManagement \
	-Wl,-dead_strip

BUILD_DIR := build
OBJ_DIR := $(BUILD_DIR)/obj
TINYASR_LIB := vendor/tinyasr/target/release/libtinyasr.a
WHISPER_LIB := vendor/whisper.cpp/build-static/libwhisper.a

CORE_SRCS := \
	src/AppLogger.m \
	src/ModelCatalog.m \
	src/AppSettings.m \
	src/TranscriptParser.m \
	src/OptionKeyStateMachine.m \
	src/GzipDecoder.m \
	src/ModelStore.m \
	src/TinyASREngine.m \
	src/AudioResampler.m \
	src/AudioGainProcessor.m

CORE_CXX_SRCS := \
	src/WhisperASREngine.mm

APP_SRCS := \
	$(CORE_SRCS) \
	src/AudioCapture.m \
	src/TextInjector.m \
	src/PermissionManager.m \
	src/OptionKeyMonitor.m \
	src/FloatingHUD.m \
	src/SettingsWindowController.m \
	src/StatusBarController.m \
	src/AppDelegate.m \
	src/main.m

APP_OBJS := $(patsubst src/%.m,$(OBJ_DIR)/%.o,$(APP_SRCS)) $(patsubst src/%.mm,$(OBJ_DIR)/%.mm.o,$(CORE_CXX_SRCS))
CORE_OBJS := $(patsubst src/%.m,$(OBJ_DIR)/%.o,$(CORE_SRCS)) $(patsubst src/%.mm,$(OBJ_DIR)/%.mm.o,$(CORE_CXX_SRCS))

.PHONY: all app test clean tinyasr whisper install dmg

all: app

tinyasr: $(TINYASR_LIB)

whisper: $(WHISPER_LIB)

$(TINYASR_LIB):
	cd vendor/tinyasr && cargo build --release --features c-api

$(WHISPER_LIB):
	./scripts/build_whisper.sh

$(OBJ_DIR)/%.o: src/%.m
	@mkdir -p $(OBJ_DIR)
	$(CC) $(OBJC_FLAGS) $(INCLUDES) -c $< -o $@

$(OBJ_DIR)/%.mm.o: src/%.mm
	@mkdir -p $(OBJ_DIR)
	$(CXX) $(OBJCXX_FLAGS) $(INCLUDES) -c $< -o $@

$(BUILD_DIR)/Speaky: $(TINYASR_LIB) $(WHISPER_LIB) $(APP_OBJS)
	@mkdir -p $(BUILD_DIR)
	$(CXX) $(OBJC_FLAGS) $(APP_OBJS) $(LDFLAGS) -o $@
	strip -x $@

app: $(BUILD_DIR)/Speaky

install:
	./scripts/install.sh

dmg:
	./scripts/package_dmg.sh

test: $(TINYASR_LIB) $(WHISPER_LIB) $(CORE_OBJS) tests/test_main.m
	@mkdir -p $(BUILD_DIR)
	$(CXX) $(OBJC_FLAGS) $(INCLUDES) $(CORE_OBJS) tests/test_main.m $(LDFLAGS) -o $(BUILD_DIR)/test_runner
	$(BUILD_DIR)/test_runner

clean:
	rm -rf $(BUILD_DIR)
