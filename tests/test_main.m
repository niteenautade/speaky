#import <AVFoundation/AVFoundation.h>
#import <Foundation/Foundation.h>
#import <assert.h>
#import <math.h>
#import <stdio.h>
#import <zlib.h>

#import "AppSettings.h"
#import "AudioGainProcessor.h"
#import "AudioResampler.h"
#import "FillerWordRemover.h"
#import "GrammarCleanupEngine.h"
#import "GzipDecoder.h"
#import "ModelCatalog.h"
#import "ModelStore.h"
#import "OptionKeyStateMachine.h"
#import "ParakeetASREngine.h"
#import "SelfCorrectionDetector.h"
#import "ShrutiASREngine.h"
#import "TextFormatter.h"
#import "TinyASREngine.h"
#import "TranscriptHistoryStore.h"
#import "TranscriptParser.h"
#import "WordDictionary.h"
#import "whisper.h"
#import "speaky_cleanup.h"

static NSData *GzipCompress(NSData *input) {
    z_stream stream;
    memset(&stream, 0, sizeof(stream));
    int rc = deflateInit2(&stream, Z_DEFAULT_COMPRESSION, Z_DEFLATED, 16 + MAX_WBITS, 8, Z_DEFAULT_STRATEGY);
    assert(rc == Z_OK);

    NSMutableData *out = [NSMutableData data];
    uint8_t buf[4096];
    stream.next_in = (Bytef *)input.bytes;
    stream.avail_in = (uInt)input.length;

    while (1) {
        stream.next_out = buf;
        stream.avail_out = sizeof(buf);
        int status = deflate(&stream, Z_FINISH);
        size_t produced = sizeof(buf) - stream.avail_out;
        if (produced > 0) [out appendBytes:buf length:produced];
        if (status == Z_STREAM_END) break;
        assert(status == Z_OK);
    }
    deflateEnd(&stream);
    return out;
}

static void TestOptionKeyStateMachine(void) {
    // 1. Either Option starts and stops after hold >= 0.18s
    OptionKeyStateMachine *sm = [[OptionKeyStateMachine alloc] initWithChoice:OptionKeyChoiceEither minimumHoldDuration:0.18];
    assert([sm handleFlagsChangedWithKeyCode:kMacKeyCodeLeftOption modifiers:ModifierSnapshotOption timestamp:10.0] == OptionPTTActionStartRecording);
    assert([sm handleFlagsChangedWithKeyCode:kMacKeyCodeLeftOption modifiers:ModifierSnapshotNone timestamp:10.5] == OptionPTTActionStopRecording);

    // 2. Right-only ignores Left Option
    sm.choice = OptionKeyChoiceRightOnly;
    assert([sm handleFlagsChangedWithKeyCode:kMacKeyCodeLeftOption modifiers:ModifierSnapshotOption timestamp:1.0] == OptionPTTActionNone);
    assert([sm handleFlagsChangedWithKeyCode:kMacKeyCodeRightOption modifiers:ModifierSnapshotOption timestamp:2.0] == OptionPTTActionStartRecording);
    assert([sm handleFlagsChangedWithKeyCode:kMacKeyCodeRightOption modifiers:ModifierSnapshotNone timestamp:2.5] == OptionPTTActionStopRecording);

    // 3. Shortcut safety: keyDown while Option held cancels recording & suppresses until release
    sm.choice = OptionKeyChoiceEither;
    assert([sm handleFlagsChangedWithKeyCode:kMacKeyCodeLeftOption modifiers:ModifierSnapshotOption timestamp:3.0] == OptionPTTActionStartRecording);
    assert([sm handleKeyDown] == OptionPTTActionCancelRecording);
    assert([sm handleFlagsChangedWithKeyCode:kMacKeyCodeLeftOption modifiers:ModifierSnapshotNone timestamp:3.4] == OptionPTTActionNone);
    assert([sm handleFlagsChangedWithKeyCode:kMacKeyCodeRightOption modifiers:ModifierSnapshotOption timestamp:4.0] == OptionPTTActionStartRecording);
    assert([sm handleFlagsChangedWithKeyCode:kMacKeyCodeRightOption modifiers:ModifierSnapshotNone timestamp:4.5] == OptionPTTActionStopRecording);

    // 4. Quick tap (< 0.18s) cancels instead of transcribing
    assert([sm handleFlagsChangedWithKeyCode:kMacKeyCodeLeftOption modifiers:ModifierSnapshotOption timestamp:5.0] == OptionPTTActionStartRecording);
    assert([sm handleFlagsChangedWithKeyCode:kMacKeyCodeLeftOption modifiers:ModifierSnapshotNone timestamp:5.08] == OptionPTTActionCancelRecording);

    // 5. Additional modifier (Command+Option) cancels recording
    assert([sm handleFlagsChangedWithKeyCode:kMacKeyCodeLeftOption modifiers:ModifierSnapshotOption timestamp:6.0] == OptionPTTActionStartRecording);
    assert([sm handleFlagsChangedWithKeyCode:55 modifiers:(ModifierSnapshotOption | ModifierSnapshotCommand) timestamp:6.1] == OptionPTTActionCancelRecording);
    assert([sm handleFlagsChangedWithKeyCode:kMacKeyCodeLeftOption modifiers:ModifierSnapshotNone timestamp:6.3] == OptionPTTActionNone);

    // 6. Double-tap Option locks hands-free recording; typing normal keys stays locked; 3rd tap stops
    assert([sm handleFlagsChangedWithKeyCode:kMacKeyCodeLeftOption modifiers:ModifierSnapshotOption timestamp:10.0] == OptionPTTActionStartRecording);
    assert([sm handleFlagsChangedWithKeyCode:kMacKeyCodeLeftOption modifiers:ModifierSnapshotNone timestamp:10.08] == OptionPTTActionCancelRecording);
    assert([sm handleFlagsChangedWithKeyCode:kMacKeyCodeLeftOption modifiers:ModifierSnapshotOption timestamp:10.22] == OptionPTTActionStartLockedRecording);
    assert([sm handleFlagsChangedWithKeyCode:kMacKeyCodeLeftOption modifiers:ModifierSnapshotNone timestamp:10.30] == OptionPTTActionNone);
    assert(sm.state == OptionPTTStateLocked);
    assert([sm handleKeyDownWithKeyCode:49] == OptionPTTActionNone); // Spacebar stays locked
    assert([sm handleFlagsChangedWithKeyCode:kMacKeyCodeRightOption modifiers:ModifierSnapshotOption timestamp:22.0] == OptionPTTActionStopRecording);
    assert([sm handleFlagsChangedWithKeyCode:kMacKeyCodeRightOption modifiers:ModifierSnapshotNone timestamp:22.08] == OptionPTTActionNone);
    assert(sm.state == OptionPTTStateIdle);

    // 7. Escape cancels hands-free locked recording cleanly
    assert([sm handleFlagsChangedWithKeyCode:kMacKeyCodeRightOption modifiers:ModifierSnapshotOption timestamp:30.0] == OptionPTTActionStartRecording);
    assert([sm handleFlagsChangedWithKeyCode:kMacKeyCodeRightOption modifiers:ModifierSnapshotNone timestamp:30.08] == OptionPTTActionCancelRecording);
    assert([sm handleFlagsChangedWithKeyCode:kMacKeyCodeRightOption modifiers:ModifierSnapshotOption timestamp:30.20] == OptionPTTActionStartLockedRecording);
    assert([sm handleFlagsChangedWithKeyCode:kMacKeyCodeRightOption modifiers:ModifierSnapshotNone timestamp:30.28] == OptionPTTActionNone);
    assert([sm handleKeyDownWithKeyCode:kMacKeyCodeEscape] == OptionPTTActionCancelRecording);
    assert(sm.state == OptionPTTStateIdle);

    // 8. Slow gap (> 0.35s) does NOT trigger lock, and disabling doubleTapEnabled prevents locking
    assert([sm handleFlagsChangedWithKeyCode:kMacKeyCodeLeftOption modifiers:ModifierSnapshotOption timestamp:40.0] == OptionPTTActionStartRecording);
    assert([sm handleFlagsChangedWithKeyCode:kMacKeyCodeLeftOption modifiers:ModifierSnapshotNone timestamp:40.08] == OptionPTTActionCancelRecording);
    assert([sm handleFlagsChangedWithKeyCode:kMacKeyCodeLeftOption modifiers:ModifierSnapshotOption timestamp:40.60] == OptionPTTActionStartRecording);
    assert(sm.state == OptionPTTStateRecording);
    assert([sm handleFlagsChangedWithKeyCode:kMacKeyCodeLeftOption modifiers:ModifierSnapshotNone timestamp:40.68] == OptionPTTActionCancelRecording);

    sm.doubleTapEnabled = NO;
    assert([sm handleFlagsChangedWithKeyCode:kMacKeyCodeLeftOption modifiers:ModifierSnapshotOption timestamp:50.0] == OptionPTTActionStartRecording);
    assert([sm handleFlagsChangedWithKeyCode:kMacKeyCodeLeftOption modifiers:ModifierSnapshotNone timestamp:50.08] == OptionPTTActionCancelRecording);
    assert([sm handleFlagsChangedWithKeyCode:kMacKeyCodeLeftOption modifiers:ModifierSnapshotOption timestamp:50.20] == OptionPTTActionStartRecording);
    assert([sm handleFlagsChangedWithKeyCode:kMacKeyCodeLeftOption modifiers:ModifierSnapshotNone timestamp:50.28] == OptionPTTActionCancelRecording);

    // 9. AppSettings doubleTapLockEnabled default & persistence
    NSUserDefaults *suite = [[NSUserDefaults alloc] initWithSuiteName:@"com.speaky.ptt.tests"];
    [suite removePersistentDomainForName:@"com.speaky.ptt.tests"];
    AppSettings *settings = [[AppSettings alloc] initWithUserDefaults:suite];
    assert(settings.doubleTapLockEnabled == YES);
    settings.doubleTapLockEnabled = NO;
    assert(settings.doubleTapLockEnabled == NO);
    [suite removePersistentDomainForName:@"com.speaky.ptt.tests"];

    printf("[PASS] OptionKeyStateMachine tests\n");
}

static void TestTranscriptParser(void) {
    TranscriptAccumulator *acc = [[TranscriptAccumulator alloc] init];
    NSError *err = nil;

    NSString *ev1 = @"[{\"type\":\"commit\",\"words\":[{\"text\":\"Hello,\",\"start\":0.1,\"end\":0.4}]},"
                    @"{\"type\":\"partial\",\"open\":[{\"text\":\"world\",\"start\":0.5,\"end\":0.8}],"
                    @"\"tail\":[{\"text\":\"today\",\"start\":0.8,\"end\":1.0}]}]";
    assert([acc applyEventsJSON:ev1 error:&err]);
    assert(err == nil);
    assert([acc.committedText isEqualToString:@"Hello,"]);
    assert([acc.previewText isEqualToString:@"Hello, world today"]);

    NSString *ev2 = @"[{\"type\":\"replace\",\"words\":["
                    @"{\"text\":\"Hello,\",\"start\":0.1,\"end\":0.4},"
                    @"{\"text\":\"world.\",\"start\":0.5,\"end\":0.8},"
                    @"{\"text\":\"\\n\\n\",\"start\":0.8,\"end\":0.8,\"join\":true},"
                    @"{\"text\":\"New\",\"start\":0.9,\"end\":1.1,\"join\":true},"
                    @"{\"text\":\"paragraph!\",\"start\":1.1,\"end\":1.4}]}]";
    assert([acc applyEventsJSON:ev2 error:&err]);
    assert(err == nil);
    assert([acc.committedText isEqualToString:@"Hello, world.\n\nNew paragraph!"]);
    assert([acc.previewText isEqualToString:@"Hello, world.\n\nNew paragraph!"]);

    NSArray<TranscriptWord *> *joined = @[
        [[TranscriptWord alloc] initWithText:@"foo" start:0 end:0 join:NO],
        [[TranscriptWord alloc] initWithText:@"bar" start:0 end:0 join:YES],
        [[TranscriptWord alloc] initWithText:@"baz" start:0 end:0 join:NO],
    ];
    assert([[TranscriptAccumulator joinWords:joined] isEqualToString:@"foobar baz"]);

    printf("[PASS] TranscriptParser tests\n");
}

static void TestGzipDecoder(void) {
    NSData *original = [@"TinyASR Handy streaming gzip verification payload 12345!\n" dataUsingEncoding:NSUTF8StringEncoding];
    NSData *gz = GzipCompress(original);

    NSError *err = nil;
    NSData *decoded = [GzipDecoder decompressData:gz error:&err];
    assert(err == nil);
    assert([decoded isEqualToData:original]);

    NSURL *dir = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:[[NSUUID UUID] UUIDString]]];
    [[NSFileManager defaultManager] createDirectoryAtURL:dir withIntermediateDirectories:YES attributes:nil error:nil];
    NSURL *src = [dir URLByAppendingPathComponent:@"test.gz"];
    NSURL *dst = [dir URLByAppendingPathComponent:@"test.bin"];
    assert([gz writeToURL:src atomically:YES]);
    assert([GzipDecoder decompressFileAtURL:src toURL:dst error:&err]);
    assert(err == nil);
    NSData *fileOut = [NSData dataWithContentsOfURL:dst];
    assert([fileOut isEqualToData:original]);
    [[NSFileManager defaultManager] removeItemAtURL:dir error:nil];

    printf("[PASS] GzipDecoder tests\n");
}

static void TestAudioResamplerAndFFI(void) {
    // Verify static linkage and C symbols in libtinyasr.a
    assert([TinyASREngine libraryVersion] >= 10);
    assert([TinyASREngine recommendedThreadCount] >= 1);

    AVAudioFormat *fmt = [[AVAudioFormat alloc] initWithCommonFormat:AVAudioPCMFormatFloat32
                                                          sampleRate:48000.0
                                                            channels:2
                                                         interleaved:NO];
    AVAudioFrameCount frames = 4800; // 100 ms
    AVAudioPCMBuffer *buf = [[AVAudioPCMBuffer alloc] initWithPCMFormat:fmt frameCapacity:frames];
    buf.frameLength = frames;
    for (AVAudioChannelCount ch = 0; ch < 2; ch++) {
        float *ptr = buf.floatChannelData[ch];
        for (AVAudioFrameCount i = 0; i < frames; i++) {
            ptr[i] = 0.1f * sinf((float)i * 0.05f);
        }
    }

    AudioResampler *resampler = [[AudioResampler alloc] initWithInputFormat:fmt];
    NSData *out = [resampler convertBufferTo16kMonoFloat32:buf];
    size_t sampleCount = out.length / sizeof(float);
    printf("  AudioResampler produced %zu samples (expected ~1600)\n", sampleCount);
    assert(sampleCount >= 1200 && sampleCount <= 1800);

    float level = [AudioResampler normalizedLevelForFloat32Data:out];
    assert(level > 0.2f && level <= 1.0f);

    // Dynamic format switch (e.g., Bluetooth 44.1kHz -> 8kHz HFP -> 48kHz)
    AVAudioFormat *fmt8k = [[AVAudioFormat alloc] initWithCommonFormat:AVAudioPCMFormatFloat32
                                                            sampleRate:8000.0
                                                              channels:1
                                                           interleaved:NO];
    AVAudioPCMBuffer *buf8k = [[AVAudioPCMBuffer alloc] initWithPCMFormat:fmt8k frameCapacity:800];
    buf8k.frameLength = 800;
    for (AVAudioFrameCount i = 0; i < 800; i++) {
        buf8k.floatChannelData[0][i] = 0.08f * sinf((float)i * 0.2f);
    }
    NSData *out8k = [resampler convertBufferTo16kMonoFloat32:buf8k];
    assert(out8k.length / sizeof(float) >= 1200);

    printf("[PASS] AudioResampler & tinyasr FFI tests (tinyasr v%u, threads=%u)\n",
           [TinyASREngine libraryVersion], [TinyASREngine recommendedThreadCount]);
}

static void TestModelCatalogAndWhisperLinkage(void) {
    NSArray<ASRModelDescriptor *> *models = [ModelCatalog allModels];
    assert(models.count >= 8);
    assert([ModelCatalog modelWithID:[ModelCatalog defaultModelID]] != nil);
    for (ASRModelDescriptor *m in models) {
        assert(m.accuracySummary.length > 0);
        assert(m.accuracyDetail.length > 0);
    }

    BOOL sawTinyASR = NO;
    BOOL sawWhisper = NO;
    BOOL sawMoonshine = NO;
    BOOL sawShruti = NO;
    BOOL sawParakeet = NO;
    for (ASRModelDescriptor *m in models) {
        assert(m.modelID.length > 0);
        assert(m.displayName.length > 0);
        assert(m.sizeBytes > 0);
        assert(m.estimatedRealtimeFactor > 0.0);
        if (m.engineKind == ASREngineKindTinyASR) sawTinyASR = YES;
        if (m.engineKind == ASREngineKindWhisperCpp) sawWhisper = YES;
        if (m.engineKind == ASREngineKindMoonshine) sawMoonshine = YES;
        if (m.engineKind == ASREngineKindShruti) sawShruti = YES;
        if (m.engineKind == ASREngineKindParakeet) sawParakeet = YES;
    }
    assert(sawTinyASR && sawWhisper && sawMoonshine && sawShruti && sawParakeet);

    // Every Parakeet entry is English and under the 250 MB cap, and uses a
    // single GGUF file (not a model directory).
    NSArray<NSString *> *parakeetIDs = @[@"parakeet-110m-f16", @"parakeet-110m-q8_0", @"parakeet-110m-q6_k",
                                         @"parakeet-110m-q5_k_m", @"parakeet-110m-q4_k_m"];
    for (NSString *pid in parakeetIDs) {
        ASRModelDescriptor *p = [ModelCatalog modelWithID:pid];
        assert(p != nil);
        assert(p.engineKind == ASREngineKindParakeet);
        assert([p.engineLabel isEqualToString:@"parakeet-gguf"]);
        assert([p.languageCode isEqualToString:@"en"]);
        assert(p.sizeBytes > 0 && p.sizeBytes < 250000000);
        assert([p.localFilename hasSuffix:@".gguf"]);
        assert([p.remoteURLString hasSuffix:p.localFilename]);
    }

    // Moonshine Streaming Tiny runs on the transcribe.cpp runtime the Parakeet
    // engine loads, so it is Parakeet-kind but must not be labelled Parakeet.
    ASRModelDescriptor *mst = [ModelCatalog modelWithID:@"moonshine-streaming-tiny-q8_0"];
    assert(mst != nil);
    assert(mst.engineKind == ASREngineKindParakeet);
    assert([mst.engineLabel isEqualToString:@"moonshine-gguf"]);
    assert([mst.languageCode isEqualToString:@"en"]);
    assert(mst.sizeBytes > 0 && mst.sizeBytes < 60000000);
    assert([mst.localFilename hasSuffix:@".gguf"]);
    assert([mst.remoteURLString hasSuffix:mst.localFilename]);
    assert([mst.engineLabel rangeOfString:@"parakeet"].location == NSNotFound);

    ASRModelDescriptor *moonshine = [ModelCatalog modelWithID:@"moonshine-tiny-q8"];
    ASRModelDescriptor *shruti = [ModelCatalog modelWithID:@"shruti-hi"];
    assert(moonshine != nil && shruti != nil);
    assert([moonshine.engineLabel isEqualToString:@"moonshine"]);
    assert([shruti.engineLabel isEqualToString:@"shruti-onnx"]);
    assert([shruti.languageCode isEqualToString:@"hi"]);

    NSURL *storeRoot = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:@"speaky-modelstore-tests"]];
    [[NSFileManager defaultManager] removeItemAtURL:storeRoot error:nil];
    ModelStore *testStore = [[ModelStore alloc] initWithModelsDirectory:storeRoot];
    assert(![testStore isModelDownloaded:moonshine]);
    assert(![testStore isModelDownloaded:shruti]);
    ModelFiles *mFiles = [testStore modelFilesForDescriptor:moonshine];
    assert(mFiles.modelDirectoryURL != nil);
    assert([mFiles.modelDirectoryURL.lastPathComponent isEqualToString:@"moonshine-tiny-q8"]);
    assert(!mFiles.allExist);
    NSURL *mDir = [testStore localURLForModel:moonshine];
    [[NSFileManager defaultManager] createDirectoryAtURL:mDir withIntermediateDirectories:YES attributes:nil error:nil];
    for (NSString *name in @[@"encoder_model_quantized.onnx", @"decoder_model_quantized.onnx", @"tokenizer.json"]) {
        [[name dataUsingEncoding:NSUTF8StringEncoding] writeToURL:[mDir URLByAppendingPathComponent:name] atomically:YES];
    }
    assert([testStore isModelDownloaded:moonshine]);
    assert([[testStore modelFilesForDescriptor:moonshine] allExist]);
    assert([testStore deleteModel:moonshine error:nil]);
    assert(![testStore isModelDownloaded:moonshine]);

    NSURL *sDir = [testStore localURLForModel:shruti];
    [[NSFileManager defaultManager] createDirectoryAtURL:sDir withIntermediateDirectories:YES attributes:nil error:nil];
    for (NSString *name in @[@"frontend.onnx", @"encoder.onnx", @"decoder.onnx"]) {
        [[name dataUsingEncoding:NSUTF8StringEncoding] writeToURL:[sDir URLByAppendingPathComponent:name] atomically:YES];
    }
    assert(![testStore isModelDownloaded:shruti]);
    [[@"{}" dataUsingEncoding:NSUTF8StringEncoding] writeToURL:[sDir URLByAppendingPathComponent:@"shruti.json"] atomically:YES];
    assert([testStore isModelDownloaded:shruti]);
    assert([testStore deleteModel:shruti error:nil]);
    [[NSFileManager defaultManager] removeItemAtURL:storeRoot error:nil];

    // Every Moonshine checkpoint in the catalog must be under the 150 MB cap
    // and carry per-file artifact sizes that sum to its reported total.
    NSArray<NSString *> *moonshineIDs = @[@"moonshine-tiny-q8", @"moonshine-base-en", @"moonshine-tiny-ja",
                                          @"moonshine-tiny-zh", @"moonshine-tiny-ar", @"moonshine-tiny-ko",
                                          @"moonshine-tiny-fr", @"moonshine-tiny-vi", @"moonshine-tiny-uk",
                                          @"moonshine-base-ja", @"moonshine-base-zh", @"moonshine-base-ko",
                                          @"moonshine-base-uk"];
    for (NSString *mid in moonshineIDs) {
        ASRModelDescriptor *m = [ModelCatalog modelWithID:mid];
        assert(m != nil);
        assert(m.engineKind == ASREngineKindMoonshine);
        assert(m.sizeBytes > 0 && m.sizeBytes < 150000000);
        assert(m.languageCode.length > 0);
        assert([m.remoteURLString hasSuffix:@"resolve/main"]);
        assert(![m.localFilename isEqualToString:@""]);
    }

    // Language filter: default is English, "all" returns everything, and
    // every model in the catalog appears under its own language.
    NSArray<NSString *> *langCodes = [ModelCatalog availableLanguageCodes];
    assert(langCodes.count > 1);
    assert([langCodes[0] isEqualToString:@"all"]);
    assert([langCodes containsObject:@"en"]);

    NSArray<ASRModelDescriptor *> *enModels = [ModelCatalog modelsInLanguageFilter:@"en"];
    assert(enModels.count > 0);
    for (ASRModelDescriptor *m in enModels) {
        BOOL matches = [m.languageCode isEqualToString:@"en"];
        if (!matches) {
            NSArray<NSString *> *tokens = [m.languageSummary componentsSeparatedByCharactersInSet:
                                           [NSCharacterSet characterSetWithCharactersInString:@",/ "]];
            for (NSString *t in tokens) {
                if ([t.lowercaseString isEqualToString:@"en"]) { matches = YES; break; }
            }
        }
        assert(matches);
    }
    assert([ModelCatalog modelsInLanguageFilter:@"all"].count == [ModelCatalog allModels].count);
    assert([[ModelCatalog displayNameForLanguageFilter:@"en"] isEqualToString:@"English"]);
    assert([[ModelCatalog displayNameForLanguageFilter:@"all"] isEqualToString:@"All languages"]);
    for (ASRModelDescriptor *m in [ModelCatalog allModels]) {
        NSArray<ASRModelDescriptor *> *scoped = [ModelCatalog modelsInLanguageFilter:m.languageCode];
        assert([scoped containsObject:m]);
    }

    // Accuracy parser: percentages, ranges, and grade-only strings all yield
    // an orderable score; higher is better.
    ASRModelDescriptor *high = [ModelCatalog modelWithID:@"whisper-small-en"];
    ASRModelDescriptor *base = [ModelCatalog modelWithID:@"whisper-base-en-q5_1"];
    assert([ModelCatalog numericAccuracyForModel:high] > 96.0);
    assert([ModelCatalog numericAccuracyForModel:base] > 94.0);
    assert([ModelCatalog numericAccuracyForModel:high] > [ModelCatalog numericAccuracyForModel:base]);
    NSArray<ASRModelDescriptor *> *sortModels = [ModelCatalog allModels];
    for (ASRModelDescriptor *m in sortModels) {
        double v = [ModelCatalog numericAccuracyForModel:m];
        assert(v >= 0.0 && v <= 100.0);
    }

    // Sorting by size is monotonic, and so is the numeric accuracy order.
    NSArray<ASRModelDescriptor *> *bySize = [sortModels sortedArrayUsingComparator:^NSComparisonResult(ASRModelDescriptor *a, ASRModelDescriptor *b) {
        if (a.sizeBytes < b.sizeBytes) return NSOrderedAscending;
        if (a.sizeBytes > b.sizeBytes) return NSOrderedDescending;
        return NSOrderedSame;
    }];
    for (NSUInteger i = 1; i < bySize.count; i++) {
        assert(bySize[i - 1].sizeBytes <= bySize[i].sizeBytes);
    }
    NSArray<ASRModelDescriptor *> *byAccuracy = [sortModels sortedArrayUsingComparator:^NSComparisonResult(ASRModelDescriptor *a, ASRModelDescriptor *b) {
        double av = [ModelCatalog numericAccuracyForModel:a];
        double bv = [ModelCatalog numericAccuracyForModel:b];
        if (av < bv) return NSOrderedAscending;
        if (av > bv) return NSOrderedDescending;
        return NSOrderedSame;
    }];
    for (NSUInteger i = 1; i < byAccuracy.count; i++) {
        assert([ModelCatalog numericAccuracyForModel:byAccuracy[i - 1]] <= [ModelCatalog numericAccuracyForModel:byAccuracy[i]]);
    }

    // TinyASR now ships the full multilingual set: every entry must point at
    // a real model file, carry a language, and stay under the 64 MB ceiling.
    NSArray<ASRModelDescriptor *> *tinyasrModels = [ModelCatalog allModels];
    NSUInteger tinyasrCount = 0;
    NSMutableSet<NSString *> *tinyasrLangs = [NSMutableSet set];
    for (ASRModelDescriptor *m in tinyasrModels) {
        if (m.engineKind != ASREngineKindTinyASR) continue;
        tinyasrCount++;
        assert(m.sizeBytes > 0 && m.sizeBytes < 64000000);
        assert(m.languageCode.length > 0);
        assert([m.remoteURLString hasSuffix:@".tzf.gz"]);
        assert([m.localFilename hasSuffix:@".tzf"]);
        assert([m.accuracyDetail containsString:@"WER"] || [m.accuracyDetail containsString:@"FLEURS"]);
        [tinyasrLangs addObject:m.languageCode];
    }
    assert(tinyasrCount >= 38);
    assert(tinyasrLangs.count >= 30);
    assert([ModelCatalog modelWithID:@"tinyasr-ja"] != nil);
    assert([ModelCatalog modelWithID:@"tinyasr-zh"] != nil);
    assert([ModelCatalog modelWithID:@"tinyasr-ar"] != nil);
    assert([ModelCatalog modelWithID:@"tinyasr-vi"] != nil);

    // Accuracy string stays parseable for the sort column on the new entries.
    for (ASRModelDescriptor *m in tinyasrModels) {
        if (m.engineKind != ASREngineKindTinyASR) continue;
        double v = [ModelCatalog numericAccuracyForModel:m];
        assert(v >= 0.0 && v <= 100.0);
    }

    assert(speaky_moonshine_load("/nonexistent/moonshine-model-dir") == NULL);

    assert([[ASRModelDescriptor formatBytes:32201841] isEqualToString:@"32.2 MB"]);
    assert([[ASRModelDescriptor formatBytes:487601967] isEqualToString:@"488 MB"]);
    assert([[ASRModelDescriptor formatSpeedWithMeasuredRTF:0 estimatedRTF:16.0 tierLabel:@"Very Fast"]
            isEqualToString:@"~16× RT • Very Fast"]);
    assert([[ASRModelDescriptor formatSpeedWithMeasuredRTF:24.35 estimatedRTF:16.0 tierLabel:@"Very Fast"]
            isEqualToString:@"24.4× RT (measured)"]);

    NSUserDefaults *suite = [[NSUserDefaults alloc] initWithSuiteName:@"com.tinyasr.handy.tests"];
    [suite removePersistentDomainForName:@"com.tinyasr.handy.tests"];
    AppSettings *settings = [[AppSettings alloc] initWithUserDefaults:suite];
    assert([settings.selectedModelID isEqualToString:[ModelCatalog defaultModelID]]);
    settings.selectedModelID = @"whisper-tiny-en-q5_1";
    assert([settings.selectedModelID isEqualToString:@"whisper-tiny-en-q5_1"]);
    [settings setMeasuredRealtimeFactor:15.0 forModelID:@"whisper-tiny-en-q5_1"];
    assert(fabs([settings measuredRealtimeFactorForModelID:@"whisper-tiny-en-q5_1"] - 15.0) < 0.001);
    [suite removePersistentDomainForName:@"com.tinyasr.handy.tests"];

    // Verify libwhisper.a links cleanly
    assert(whisper_version() != NULL);

    printf("[PASS] ModelCatalog, AppSettings & whisper.cpp FFI tests (whisper %s)\n", whisper_version());
}

static void TestAudioGainProcessor(void) {
    AudioGainProcessor *agc = [[AudioGainProcessor alloc] initWithMode:MicGainModeAuto];
    const size_t n = 1600;
    NSMutableData *quiet = [NSMutableData dataWithLength:n * sizeof(float)];
    float *q = (float *)quiet.mutableBytes;
    for (size_t i = 0; i < n; i++) {
        q[i] = 0.006f * sinf((float)i * 0.15f);
    }

    NSData *boosted = nil;
    for (int pass = 0; pass < 6; pass++) {
        boosted = [agc processFloat32Data:quiet];
    }
    const float *b = (const float *)boosted.bytes;
    float maxBoosted = 0.0f;
    for (size_t i = 0; i < n; i++) {
        if (fabsf(b[i]) > maxBoosted) maxBoosted = fabsf(b[i]);
    }
    assert(maxBoosted > 0.03f && maxBoosted <= 0.92f);

    // Silence must remain near zero
    [agc reset];
    NSMutableData *silence = [NSMutableData dataWithLength:n * sizeof(float)];
    float *sil = (float *)silence.mutableBytes;
    for (size_t i = 0; i < n; i++) sil[i] = 0.0001f * sinf((float)i * 0.1f);
    NSData *silOut = [agc processFloat32Data:silence];
    float silLevel = [AudioResampler normalizedLevelForFloat32Data:silOut];
    assert(silLevel < 0.02f);

    printf("[PASS] AudioGainProcessor tests (0.006 peak -> %.3f)\n", maxBoosted);
}

static void TestWordDictionary(void) {
    NSArray<DictionaryEntry *> *entries = @[
        [[DictionaryEntry alloc] initWithSpokenPattern:@"Tinaiasur" replacement:@"tinyasr"],
        [[DictionaryEntry alloc] initWithSpokenPattern:@"pie torch" replacement:@"PyTorch"],
        [[DictionaryEntry alloc] initWithSpokenPattern:@"c plus plus" replacement:@"C++"],
        [[DictionaryEntry alloc] initWithSpokenPattern:@"" replacement:@"Speaky"],
        [[DictionaryEntry alloc] initWithSpokenPattern:@"" replacement:@"PostgreSQL"],
    ];

    NSString *bias = [WordDictionary contextBiasTextFromEntries:entries];
    assert([bias isEqualToString:@"tinyasr, PyTorch, C++, Speaky, PostgreSQL"]);

    // Whole-word matching + substring preservation ("unspeakable" must stay intact!)
    NSString *in = @"I love speaky and Tinaiasur with pie torch, c plus plus, and postgresql. This is unspeakable.";
    NSString *out = [WordDictionary applyEntries:entries toText:in];
    assert([out isEqualToString:@"I love Speaky and tinyasr with PyTorch, C++, and PostgreSQL. This is unspeakable."]);

    // Persistence round-trip in AppSettings
    NSUserDefaults *suite = [[NSUserDefaults alloc] initWithSuiteName:@"com.speaky.dict.tests"];
    [suite removePersistentDomainForName:@"com.speaky.dict.tests"];
    AppSettings *settings = [[AppSettings alloc] initWithUserDefaults:suite];
    assert(settings.dictionaryEntries.count == 0);
    [settings addDictionaryEntry:entries[0]];
    [settings addDictionaryEntry:entries[3]];
    assert(settings.dictionaryEntries.count == 2);
    assert([settings.dictionaryEntries[0].replacement isEqualToString:@"Speaky"]);
    [settings removeDictionaryEntryAtIndex:0];
    assert(settings.dictionaryEntries.count == 1);
    assert([settings.dictionaryEntries[0].replacement isEqualToString:@"tinyasr"]);
    [suite removePersistentDomainForName:@"com.speaky.dict.tests"];

    printf("[PASS] WordDictionary & AppSettings dictionary persistence tests\n");
}

static void TestGrammarCleanupAndSettings(void) {
    NSUserDefaults *suite = [[NSUserDefaults alloc] initWithSuiteName:@"com.speaky.grammar.tests"];
    [suite removePersistentDomainForName:@"com.speaky.grammar.tests"];
    AppSettings *settings = [[AppSettings alloc] initWithUserDefaults:suite];
    assert(settings.grammarCleanupMode == GrammarCleanupModeNone);
    settings.grammarCleanupMode = GrammarCleanupModeHarper;
    assert(settings.grammarCleanupMode == GrammarCleanupModeHarper);
    settings.grammarCleanupMode = GrammarCleanupModeT5Tiny;
    assert(settings.grammarCleanupMode == GrammarCleanupModeT5Tiny);
    settings.grammarCleanupMode = GrammarCleanupModeCoeditSmall;
    assert(settings.grammarCleanupMode == GrammarCleanupModeCoeditSmall);
    GrammarCleanupMode allModes[] = {
        GrammarCleanupModeNone, GrammarCleanupModeHarper, GrammarCleanupModeT5Tiny, GrammarCleanupModeCoeditSmall
    };
    for (size_t i = 0; i < 4; i++) {
        assert([AppSettings displayNameForGrammarCleanupMode:allModes[i]].length > 0);
        assert([AppSettings summaryForGrammarCleanupMode:allModes[i]].length > 0);
    }
    [suite removePersistentDomainForName:@"com.speaky.grammar.tests"];

    GrammarCleanupEngine *engine = [[GrammarCleanupEngine alloc] init];
    ModelStore *store = [[ModelStore alloc] initWithModelsDirectory:[NSURL fileURLWithPath:@"/tmp/nonexistent-speaky-models" isDirectory:YES]];

    // Mode None must pass text through unchanged.
    NSString *noneOut = [engine cleanupSync:@"she dont have a apple" mode:GrammarCleanupModeNone modelStore:store elapsedMs:NULL];
    assert([noneOut isEqualToString:@"she dont have a apple"]);

    // Mode Harper must apply offline rule & spelling corrections.
    NSString *harperOut = [engine cleanupSync:@"she dont know where they is going" mode:GrammarCleanupModeHarper modelStore:store elapsedMs:NULL];
    assert([harperOut isEqualToString:@"She don't know where they are going"]);

    NSString *articleOut = [GrammarCleanupEngine cleanupWithHarper:@"i have an apple and a orange"];
    assert([articleOut isEqualToString:@"I have an apple and an orange"]);

    // Missing generative models gracefully fall back without losing text.
    NSString *fallbackOut = [engine cleanupSync:@"i goes to store" mode:GrammarCleanupModeT5Tiny modelStore:store elapsedMs:NULL];
    assert([fallbackOut isEqualToString:@"i goes to store"]);
    NSString *coeditFallback = [engine cleanupSync:@"she dont likes apples" mode:GrammarCleanupModeCoeditSmall modelStore:store elapsedMs:NULL];
    assert([coeditFallback isEqualToString:@"she dont likes apples"]);

    // If staged /tmp/probe_coedit exists, test CoEdIT-Small end-to-end via FFI too.
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *coeditProbeDir = @"/tmp/probe_coedit";
    if ([fm fileExistsAtPath:[coeditProbeDir stringByAppendingPathComponent:@"encoder_model_quantized.onnx"]]) {
        ModelStore *stagedCoeditStore = [[ModelStore alloc] initWithModelsDirectory:[NSURL fileURLWithPath:@"/tmp/coedit_stage_root" isDirectory:YES]];
        [fm createDirectoryAtPath:@"/tmp/coedit_stage_root" withIntermediateDirectories:YES attributes:nil error:nil];
        [fm removeItemAtPath:stagedCoeditStore.coeditGrammarDirectory.path error:nil];
        [fm createSymbolicLinkAtPath:stagedCoeditStore.coeditGrammarDirectory.path
                 withDestinationPath:coeditProbeDir error:nil];
        assert([stagedCoeditStore isGrammarModelDownloadedForMode:GrammarCleanupModeCoeditSmall]);

        double ms = 0.0;
        NSString *coeditOut = [engine cleanupSync:@"She don't likes to going to the market."
                                             mode:GrammarCleanupModeCoeditSmall
                                       vocabTerms:nil
                                       modelStore:stagedCoeditStore
                                        elapsedMs:&ms];
        printf("  CoEdIT-Small FFI output (%.0f ms): \"%s\"\n", ms, coeditOut.UTF8String);
        assert([coeditOut isEqualToString:@"She doesn't like going to the market."] ||
               [coeditOut isEqualToString:@"She doesn't like to go to the market."]);
        [fm removeItemAtPath:@"/tmp/coedit_stage_root" error:nil];
    }

    // If probe T5 models exist on disk, exercise real end-to-end T5 inference through FFI too.
    NSString *probeDir = @"/tmp/probe_cleanup/models";
    if ([fm fileExistsAtPath:[probeDir stringByAppendingPathComponent:@"enc.onnx"]]) {
        // Note: ModelStore expects HuggingFace filenames; run direct C FFI via staged symlinks if present
        NSString *stagedDir = @"/tmp/speaky_t5_test_stage";
        [fm createDirectoryAtPath:stagedDir withIntermediateDirectories:YES attributes:nil error:nil];
        [fm removeItemAtPath:[stagedDir stringByAppendingPathComponent:@"encoder_model_quant.onnx"] error:nil];
        [fm removeItemAtPath:[stagedDir stringByAppendingPathComponent:@"init_decoder_quant.onnx"] error:nil];
        [fm removeItemAtPath:[stagedDir stringByAppendingPathComponent:@"tokenizer.json"] error:nil];
        [fm createSymbolicLinkAtPath:[stagedDir stringByAppendingPathComponent:@"encoder_model_quant.onnx"]
                 withDestinationPath:[probeDir stringByAppendingPathComponent:@"enc.onnx"] error:nil];
        [fm createSymbolicLinkAtPath:[stagedDir stringByAppendingPathComponent:@"init_decoder_quant.onnx"]
                 withDestinationPath:[probeDir stringByAppendingPathComponent:@"dec.onnx"] error:nil];
        [fm createSymbolicLinkAtPath:[stagedDir stringByAppendingPathComponent:@"tokenizer.json"]
                 withDestinationPath:[probeDir stringByAppendingPathComponent:@"tok.json"] error:nil];

        ModelStore *stagedStore = [[ModelStore alloc] initWithModelsDirectory:[NSURL fileURLWithPath:@"/tmp" isDirectory:YES]];
        // stagedStore t5GrammarDirectory = /tmp/t5-gec
        [fm removeItemAtPath:stagedStore.t5GrammarDirectory.path error:nil];
        [fm moveItemAtPath:stagedDir toPath:stagedStore.t5GrammarDirectory.path error:nil];
        assert([stagedStore isT5GrammarDownloaded]);

        double ms = 0.0;
        NSString *t5Out = [engine cleanupSync:@"i goes to the store yesterday and buyed an apple"
                                         mode:GrammarCleanupModeT5Tiny
                                   modelStore:stagedStore
                                    elapsedMs:&ms];
        printf("  T5 GEC probe output (%.0f ms): \"%s\"\n", ms, t5Out.UTF8String);
        assert([t5Out isEqualToString:@"I went to the store yesterday and bought an apple."]);
        [fm removeItemAtPath:stagedStore.t5GrammarDirectory.path error:nil];
    }

    printf("[PASS] GrammarCleanupEngine & AppSettings grammar mode tests\n");
}

static void TestFillerWordRemoverAndSettings(void) {
    NSUserDefaults *suite = [[NSUserDefaults alloc] initWithSuiteName:@"com.speaky.filler.tests"];
    [suite removePersistentDomainForName:@"com.speaky.filler.tests"];
    AppSettings *settings = [[AppSettings alloc] initWithUserDefaults:suite];
    assert(settings.removeFillerWords == NO); // Default must be OFF
    settings.removeFillerWords = YES;
    assert(settings.removeFillerWords == YES);
    [suite removePersistentDomainForName:@"com.speaky.filler.tests"];

    assert([[FillerWordRemover removeFillersFromText:@"Um, hello, my name is Niteen."] isEqualToString:@"Hello, my name is Niteen."]);
    assert([[FillerWordRemover removeFillersFromText:@"I went to, uh, the store, um, yesterday."] isEqualToString:@"I went to the store yesterday."]);
    assert([[FillerWordRemover removeFillersFromText:@"Hmm, let me, like, check that."] isEqualToString:@"Let me check that."]);
    assert([[FillerWordRemover removeFillersFromText:@"You know, this actually works, uh-huh."] isEqualToString:@"This actually works."]);

    // Non-destructive on meaningful words & uppercase acronyms
    assert([[FillerWordRemover removeFillersFromText:@"I like apples and do you know why?"] isEqualToString:@"I like apples and do you know why?"]);
    assert([[FillerWordRemover removeFillersFromText:@"She went to the ER today."] isEqualToString:@"She went to the ER today."]);
    assert([[FillerWordRemover removeFillersFromText:@"Uh..."] isEqualToString:@""]);

    printf("[PASS] FillerWordRemover & AppSettings toggle tests\n");
}

static void TestTextFormatterAndNameCorrection(void) {
    // 1. Settings defaults
    NSUserDefaults *suite = [[NSUserDefaults alloc] initWithSuiteName:@"com.speaky.formatter.tests"];
    [suite removePersistentDomainForName:@"com.speaky.formatter.tests"];
    AppSettings *settings = [[AppSettings alloc] initWithUserDefaults:suite];
    assert(settings.autoPunctuateEnabled == YES);
    assert(settings.autoCapitalizeEnabled == YES);
    assert(settings.nameCorrectionEnabled == YES);
    settings.autoPunctuateEnabled = NO;
    settings.autoCapitalizeEnabled = NO;
    settings.nameCorrectionEnabled = NO;
    assert(settings.autoPunctuateEnabled == NO);
    assert(settings.autoCapitalizeEnabled == NO);
    assert(settings.nameCorrectionEnabled == NO);
    [suite removePersistentDomainForName:@"com.speaky.formatter.tests"];

    // 2. Spoken punctuation + capitalization + question/statement terminal punctuation
    NSString *p1 = [TextFormatter formatText:@"hello comma how are you question mark"
                             spokenCuesPunct:YES
                               terminalPunct:YES
                              autoCapitalize:YES];
    assert([p1 isEqualToString:@"Hello, how are you?"]);

    NSString *p2 = [TextFormatter formatText:@"i'm going to check line one new line line two new paragraph next thought period"
                             spokenCuesPunct:YES
                               terminalPunct:YES
                              autoCapitalize:YES];
    assert([p2 isEqualToString:@"I'm going to check line one\nLine two\n\nNext thought."]);

    // "time period" must NOT turn into "time ."
    NSString *p3 = [TextFormatter formatText:@"in this time period we shipped fast"
                             spokenCuesPunct:YES
                               terminalPunct:YES
                              autoCapitalize:YES];
    assert([p3 isEqualToString:@"In this time period we shipped fast."]);

    NSString *p4 = [TextFormatter formatText:@"can you review this build"
                             spokenCuesPunct:YES
                               terminalPunct:YES
                              autoCapitalize:YES];
    assert([p4 isEqualToString:@"Can you review this build?"]);

    // Preserve intentionally mixed-case tokens (e.g. iPhone)
    NSString *p5 = [TextFormatter formatText:@"iPhone works great today"
                             spokenCuesPunct:YES
                               terminalPunct:YES
                              autoCapitalize:YES];
    assert([p5 isEqualToString:@"iPhone works great today."]);

    // 3. Phonetic / fuzzy personal vocabulary name correction
    NSArray<DictionaryEntry *> *personalNames = @[
        [[DictionaryEntry alloc] initWithSpokenPattern:@"" replacement:@"Niteen"],
        [[DictionaryEntry alloc] initWithSpokenPattern:@"" replacement:@"Autade"],
        [[DictionaryEntry alloc] initWithSpokenPattern:@"" replacement:@"Shreya"],
    ];
    NSString *nameFixed = [WordDictionary applyEntries:personalNames
                                                toText:@"hi nitin autode and shria see you tonight"
                                     fuzzyNameMatching:YES];
    assert([nameFixed isEqualToString:@"hi Niteen Autade and Shreya see you tonight"]);

    // 4. Harper preserves personal vocabulary names instead of overwriting with English dictionary typos
    NSString *harperVocab = [WordDictionary contextBiasTextFromEntries:personalNames];
    NSString *harperSafe = [GrammarCleanupEngine cleanupWithHarper:@"Please tell Niteen and Autade that she dont know"
                                                        vocabTerms:harperVocab];
    assert([harperSafe isEqualToString:@"Please tell Niteen and Autade that she don't know"]);

    printf("[PASS] TextFormatter, personal-vocab name correction & Harper preservation tests\n");
}

static void TestSmartFormattingAndSettings(void) {
    NSUserDefaults *suite = [[NSUserDefaults alloc] initWithSuiteName:@"com.speaky.smartformat.tests"];
    [suite removePersistentDomainForName:@"com.speaky.smartformat.tests"];
    AppSettings *settings = [[AppSettings alloc] initWithUserDefaults:suite];
    assert(settings.smartFormattingEnabled == YES);
    settings.smartFormattingEnabled = NO;
    assert(settings.smartFormattingEnabled == NO);
    [suite removePersistentDomainForName:@"com.speaky.smartformat.tests"];

    NSString *legacy = [TextFormatter formatText:@"meet at three thirty pm and save fifty percent"
                                  spokenCuesPunct:NO
                                    terminalPunct:NO
                                   autoCapitalize:NO];
    assert([legacy isEqualToString:@"meet at three thirty pm and save fifty percent"]);

    NSString *disabled = [TextFormatter formatText:@"meet at three thirty pm and save fifty percent"
                                   spokenCuesPunct:NO
                                     terminalPunct:NO
                                    autoCapitalize:NO
                                   smartFormatting:NO];
    assert([disabled isEqualToString:@"meet at three thirty pm and save fifty percent"]);

    NSString *paragraphBreak = [TextFormatter formatText:@"first thought paragraph break second thought"
                                          spokenCuesPunct:NO
                                            terminalPunct:NO
                                           autoCapitalize:YES
                                          smartFormatting:YES];
    assert([paragraphBreak isEqualToString:@"First thought\n\nSecond thought"]);

    NSString *newLine = [TextFormatter formatText:@"alpha line new line beta line"
                                  spokenCuesPunct:NO
                                    terminalPunct:NO
                                   autoCapitalize:YES
                                  smartFormatting:YES];
    assert([newLine isEqualToString:@"Alpha line\nBeta line"]);

    NSString *newParagraph = [TextFormatter formatText:@"alpha new paragraph beta"
                                        spokenCuesPunct:NO
                                          terminalPunct:NO
                                         autoCapitalize:YES
                                        smartFormatting:YES];
    assert([newParagraph isEqualToString:@"Alpha\n\nBeta"]);

    NSString *bullet = [TextFormatter formatText:@"bullet point milk"
                                 spokenCuesPunct:NO
                                   terminalPunct:NO
                                  autoCapitalize:NO
                                 smartFormatting:YES];
    assert([bullet isEqualToString:@"• milk"]);

    NSString *bullets = [TextFormatter formatText:@"bullet point milk bullet point eggs"
                                  spokenCuesPunct:NO
                                    terminalPunct:NO
                                   autoCapitalize:YES
                                  smartFormatting:YES];
    assert([bullets isEqualToString:@"• Milk\n• Eggs"]);

    NSString *numbered = [TextFormatter formatText:@"numbered list number one buy milk number two walk the dog"
                                   spokenCuesPunct:NO
                                     terminalPunct:NO
                                    autoCapitalize:YES
                                   smartFormatting:YES];
    assert([numbered isEqualToString:@"1. Buy milk\n2. Walk the dog"]);

    NSString *ordinary = [TextFormatter formatText:@"the first time and the second time"
                                   spokenCuesPunct:NO
                                     terminalPunct:NO
                                    autoCapitalize:NO
                                   smartFormatting:YES];
    assert([ordinary isEqualToString:@"the first time and the second time"]);

    NSString *numberOneProse = [TextFormatter formatText:@"this is number one on the chart"
                                         spokenCuesPunct:NO
                                           terminalPunct:NO
                                          autoCapitalize:NO
                                         smartFormatting:YES];
    assert([numberOneProse isEqualToString:@"this is number one on the chart"]);

    NSString *dateMonthDayYear = [TextFormatter formatText:@"January fifth twenty twenty six"
                                            spokenCuesPunct:NO
                                              terminalPunct:NO
                                             autoCapitalize:YES
                                            smartFormatting:YES];
    assert([dateMonthDayYear isEqualToString:@"January 5, 2026"]);

    NSString *dateDayOfMonth = [TextFormatter formatText:@"the fifth of January"
                                         spokenCuesPunct:NO
                                           terminalPunct:NO
                                          autoCapitalize:YES
                                         smartFormatting:YES];
    assert([dateDayOfMonth isEqualToString:@"January 5"]);

    NSString *dateCardinalDay = [TextFormatter formatText:@"January five"
                                          spokenCuesPunct:NO
                                            terminalPunct:NO
                                           autoCapitalize:YES
                                          smartFormatting:YES];
    assert([dateCardinalDay isEqualToString:@"January 5"]);

    NSString *dateDayOfMonthYear = [TextFormatter formatText:@"the fifth of January twenty twenty six"
                                             spokenCuesPunct:NO
                                               terminalPunct:NO
                                              autoCapitalize:YES
                                             smartFormatting:YES];
    assert([dateDayOfMonthYear isEqualToString:@"January 5, 2026"]);

    NSString *mayAsModal = [TextFormatter formatText:@"i may one day go"
                                     spokenCuesPunct:NO
                                       terminalPunct:NO
                                      autoCapitalize:YES
                                     smartFormatting:YES];
    assert([mayAsModal isEqualToString:@"I may one day go"]);

    NSString *mayAsMonth = [TextFormatter formatText:@"on may fifth"
                                     spokenCuesPunct:NO
                                       terminalPunct:NO
                                      autoCapitalize:YES
                                     smartFormatting:YES];
    assert([mayAsMonth isEqualToString:@"On May 5"]);

    NSString *timeClock = [TextFormatter formatText:@"three thirty pm"
                                           spokenCuesPunct:NO
                                             terminalPunct:NO
                                            autoCapitalize:YES
                                           smartFormatting:YES];
    assert([timeClock isEqualToString:@"3:30 PM"]);

    NSString *timeHour = [TextFormatter formatText:@"three pm"
                                   spokenCuesPunct:NO
                                     terminalPunct:NO
                                    autoCapitalize:YES
                                   smartFormatting:YES];
    assert([timeHour isEqualToString:@"3 PM"]);

    NSString *timeHalfPast = [TextFormatter formatText:@"half past three"
                                       spokenCuesPunct:NO
                                         terminalPunct:NO
                                        autoCapitalize:YES
                                       smartFormatting:YES];
    assert([timeHalfPast isEqualToString:@"3:30"]);

    NSString *timeQuarterTo = [TextFormatter formatText:@"quarter to four"
                                        spokenCuesPunct:NO
                                          terminalPunct:NO
                                         autoCapitalize:YES
                                        smartFormatting:YES];
    assert([timeQuarterTo isEqualToString:@"3:45"]);

    NSString *timeOClock = [TextFormatter formatText:@"three o'clock"
                                     spokenCuesPunct:NO
                                       terminalPunct:NO
                                      autoCapitalize:YES
                                     smartFormatting:YES];
    assert([timeOClock isEqualToString:@"3:00"]);

    NSString *cardinal = [TextFormatter formatText:@"twenty five"
                                   spokenCuesPunct:NO
                                     terminalPunct:NO
                                    autoCapitalize:NO
                                   smartFormatting:YES];
    assert([cardinal isEqualToString:@"25"]);

    NSString *decimal = [TextFormatter formatText:@"three point five"
                                  spokenCuesPunct:NO
                                    terminalPunct:NO
                                   autoCapitalize:NO
                                  smartFormatting:YES];
    assert([decimal isEqualToString:@"3.5"]);

    NSString *percent = [TextFormatter formatText:@"fifty percent"
                                  spokenCuesPunct:NO
                                    terminalPunct:NO
                                   autoCapitalize:NO
                                  smartFormatting:YES];
    assert([percent isEqualToString:@"50%"]);

    NSString *loneOne = [TextFormatter formatText:@"one of the best"
                                 spokenCuesPunct:NO
                                   terminalPunct:NO
                                  autoCapitalize:NO
                                 smartFormatting:YES];
    assert([loneOne isEqualToString:@"one of the best"]);

    NSString *compoundOne = [TextFormatter formatText:@"twenty one"
                                      spokenCuesPunct:NO
                                        terminalPunct:NO
                                       autoCapitalize:NO
                                      smartFormatting:YES];
    assert([compoundOne isEqualToString:@"21"]);

    printf("[PASS] Smart formatting & AppSettings toggle tests\n");
}

static NSURL *MakeHistoryTestRoot(NSString *label) {
    NSURL *base = [NSURL fileURLWithPath:NSTemporaryDirectory() isDirectory:YES];
    return [base URLByAppendingPathComponent:[NSString stringWithFormat:@"speaky-history-%@-%@", label, NSUUID.UUID.UUIDString]
                                isDirectory:YES];
}

static NSData *MakeHistoryTestPCM(NSUInteger frames) {
    NSMutableData *data = [NSMutableData dataWithLength:frames * sizeof(float)];
    float *samples = (float *)data.mutableBytes;
    for (NSUInteger i = 0; i < frames; i++) {
        samples[i] = 0.5f * sinf((float)i * 0.1f);
    }
    return data;
}

static TranscriptHistoryEntry *AddHistoryTestEntry(TranscriptHistoryStore *store,
                                                   NSString *rawText,
                                                   NSString *correctedText,
                                                   NSData *pcm,
                                                   NSString *appName,
                                                   NSString *bundleID,
                                                   TranscriptDeliveryOutcome outcome) {
    __block TranscriptHistoryEntry *created = nil;
    [store addEntryWithRawText:rawText
                 correctedText:correctedText
               floatPCM16kMono:pcm
                 targetAppName:appName
              targetAppBundleID:bundleID
               deliveryOutcome:outcome
                    completion:^(TranscriptHistoryEntry *entry) {
        created = entry;
    }];
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:5.0];
    while (!created && [deadline timeIntervalSinceNow] > 0.0) {
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                                 beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    }
    assert(created != nil);
    return created;
}

static uint16_t ReadUInt16LE(const uint8_t *bytes) {
    return (uint16_t)(bytes[0] | ((uint16_t)bytes[1] << 8));
}

static uint32_t ReadUInt32LE(const uint8_t *bytes) {
    return (uint32_t)bytes[0] |
           ((uint32_t)bytes[1] << 8) |
           ((uint32_t)bytes[2] << 16) |
           ((uint32_t)bytes[3] << 24);
}

static void TestTranscriptHistoryStore(void) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSURL *root = MakeHistoryTestRoot(@"main");
    [fm removeItemAtURL:root error:nil];

    TranscriptHistoryStore *store = [[TranscriptHistoryStore alloc] initWithRootDirectory:root];
    assert(store.entries.count == 0);

    NSData *pcm = MakeHistoryTestPCM(1600);
    TranscriptHistoryEntry *first = AddHistoryTestEntry(store,
                                                        @"hello uh world",
                                                        @"Hello world.",
                                                        pcm,
                                                        @"Safari",
                                                        @"com.apple.Safari",
                                                        TranscriptDeliveryOutcomePasted);
    assert([first.rawText isEqualToString:@"hello uh world"]);
    assert([first.correctedText isEqualToString:@"Hello world."]);
    assert([first.targetAppName isEqualToString:@"Safari"]);
    assert([first.targetAppBundleID isEqualToString:@"com.apple.Safari"]);
    assert(first.deliveryOutcome == TranscriptDeliveryOutcomePasted);
    assert(first.audioFileName.length > 0);
    assert(fabs(first.audioDurationSeconds - 0.1) < 0.001);
    assert(store.entries.count == 1);
    assert([store hasAudioForEntry:first]);

    NSURL *audioURL = [store audioURLForEntry:first];
    assert(audioURL != nil);
    NSData *wav = [NSData dataWithContentsOfURL:audioURL];
    assert(wav.length == 44 + 1600 * 2);
    const uint8_t *wavBytes = (const uint8_t *)wav.bytes;
    assert(memcmp(wavBytes, "RIFF", 4) == 0);
    assert(memcmp(wavBytes + 8, "WAVE", 4) == 0);
    assert(memcmp(wavBytes + 12, "fmt ", 4) == 0);
    assert(ReadUInt16LE(wavBytes + 20) == 1);
    assert(ReadUInt16LE(wavBytes + 22) == 1);
    assert(ReadUInt32LE(wavBytes + 24) == 16000);
    assert(ReadUInt16LE(wavBytes + 34) == 16);
    assert(memcmp(wavBytes + 36, "data", 4) == 0);
    assert(ReadUInt32LE(wavBytes + 40) == 3200);

    TranscriptHistoryStore *reloaded = [[TranscriptHistoryStore alloc] initWithRootDirectory:root];
    assert(reloaded.entries.count == 1);
    TranscriptHistoryEntry *reloadedEntry = reloaded.entries.firstObject;
    assert([reloadedEntry.entryID isEqualToString:first.entryID]);
    assert([reloadedEntry.rawText isEqualToString:@"hello uh world"]);
    assert([reloadedEntry.correctedText isEqualToString:@"Hello world."]);
    assert([reloadedEntry.targetAppName isEqualToString:@"Safari"]);
    assert([reloadedEntry.targetAppBundleID isEqualToString:@"com.apple.Safari"]);
    assert(reloadedEntry.deliveryOutcome == TranscriptDeliveryOutcomePasted);
    assert(fabs(reloadedEntry.audioDurationSeconds - 0.1) < 0.001);
    assert([reloaded hasAudioForEntry:reloadedEntry]);

    TranscriptHistoryEntry *copied = AddHistoryTestEntry(store,
                                                         @"copied raw",
                                                         @"Copied corrected",
                                                         nil,
                                                         @"Mail",
                                                         @"com.apple.mail",
                                                         TranscriptDeliveryOutcomeCopiedToClipboard);
    assert(copied.audioFileName == nil);
    assert(copied.audioDurationSeconds == 0.0);
    assert(copied.deliveryOutcome == TranscriptDeliveryOutcomeCopiedToClipboard);
    assert(![store hasAudioForEntry:copied]);
    TranscriptHistoryStore *reloadedCopied = [[TranscriptHistoryStore alloc] initWithRootDirectory:root];
    assert(reloadedCopied.entries.count == 2);
    TranscriptHistoryEntry *newest = reloadedCopied.entries.firstObject;
    assert([newest.entryID isEqualToString:copied.entryID]);
    assert(newest.deliveryOutcome == TranscriptDeliveryOutcomeCopiedToClipboard);
    assert([reloadedCopied.entries.lastObject.correctedText isEqualToString:@"Hello world."]);

    NSURL *capRoot = MakeHistoryTestRoot(@"cap");
    [fm removeItemAtURL:capRoot error:nil];
    TranscriptHistoryStore *capStore = [[TranscriptHistoryStore alloc] initWithRootDirectory:capRoot];
    NSString *firstID = nil;
    NSString *firstAudioPath = nil;
    for (NSUInteger i = 0; i < 21; i++) {
        NSString *raw = [NSString stringWithFormat:@"raw %lu", (unsigned long)i];
        NSString *corrected = [NSString stringWithFormat:@"Corrected %lu", (unsigned long)i];
        TranscriptHistoryEntry *entry = AddHistoryTestEntry(capStore, raw, corrected, MakeHistoryTestPCM(160),
                                                            @"Notes", @"com.apple.TextEdit",
                                                            TranscriptDeliveryOutcomePasted);
        if (i == 0) {
            firstID = entry.entryID;
            firstAudioPath = [capStore audioURLForEntry:entry].path;
        }
    }
    assert(capStore.entries.count == 20);
    assert([capStore.entries.firstObject.correctedText isEqualToString:@"Corrected 20"]);
    assert([capStore.entries.lastObject.correctedText isEqualToString:@"Corrected 1"]);
    for (TranscriptHistoryEntry *entry in capStore.entries) {
        assert(![entry.entryID isEqualToString:firstID]);
    }
    assert(![fm fileExistsAtPath:firstAudioPath]);

    TranscriptHistoryEntry *toRemove = capStore.entries[5];
    NSString *removePath = [capStore audioURLForEntry:toRemove].path;
    [capStore removeEntryWithID:toRemove.entryID];
    assert(capStore.entries.count == 19);
    assert(![fm fileExistsAtPath:removePath]);

    [capStore clearAllEntries];
    assert(capStore.entries.count == 0);
    NSURL *capAudioDir = [capRoot URLByAppendingPathComponent:@"audio" isDirectory:YES];
    NSArray<NSString *> *remainingAudio = [fm contentsOfDirectoryAtPath:capAudioDir.path error:nil] ?: @[];
    for (NSString *name in remainingAudio) {
        assert(![name.pathExtension.lowercaseString isEqualToString:@"wav"]);
    }
    assert([[[TranscriptHistoryStore alloc] initWithRootDirectory:capRoot] entries].count == 0);

    NSURL *missingRoot = MakeHistoryTestRoot(@"missing");
    [fm removeItemAtURL:missingRoot error:nil];
    TranscriptHistoryStore *missingStore = [[TranscriptHistoryStore alloc] initWithRootDirectory:missingRoot];
    TranscriptHistoryEntry *missingEntry = AddHistoryTestEntry(missingStore, @"raw", @"corrected", MakeHistoryTestPCM(160),
                                                               @"Safari", @"com.apple.Safari",
                                                               TranscriptDeliveryOutcomePasted);
    NSURL *missingAudioURL = [missingStore audioURLForEntry:missingEntry];
    assert(missingAudioURL != nil);
    [fm removeItemAtURL:missingAudioURL error:nil];
    assert(![missingStore hasAudioForEntry:missingEntry]);
    assert([missingStore audioURLForEntry:missingEntry] != nil);
    TranscriptHistoryStore *missingReload = [[TranscriptHistoryStore alloc] initWithRootDirectory:missingRoot];
    assert(missingReload.entries.count == 1);
    assert(![missingReload hasAudioForEntry:missingReload.entries.firstObject]);

    NSURL *corruptRoot = MakeHistoryTestRoot(@"corrupt");
    [fm removeItemAtURL:corruptRoot error:nil];
    [fm createDirectoryAtURL:corruptRoot withIntermediateDirectories:YES attributes:nil error:nil];
    [[@"not json" dataUsingEncoding:NSUTF8StringEncoding] writeToURL:[corruptRoot URLByAppendingPathComponent:@"history.json"]
                                                       atomically:YES];
    assert([[[TranscriptHistoryStore alloc] initWithRootDirectory:corruptRoot] entries].count == 0);

    NSURL *traversalRoot = MakeHistoryTestRoot(@"traversal");
    [fm removeItemAtURL:traversalRoot error:nil];
    [fm createDirectoryAtURL:traversalRoot withIntermediateDirectories:YES attributes:nil error:nil];
    [@"escape" writeToURL:[traversalRoot URLByAppendingPathComponent:@"escape.wav"]
               atomically:YES
                 encoding:NSUTF8StringEncoding
                    error:nil];
    NSDictionary *malicious = @{
        @"version": @1,
        @"entries": @[@{
            @"entryID": @"traversal-id",
            @"createdAt": @1700000000.0,
            @"rawText": @"raw",
            @"correctedText": @"corrected",
            @"audioFileName": @"../escape.wav",
            @"audioDurationSeconds": @1.0,
            @"deliveryOutcome": @"pasted"
        }]
    };
    NSData *maliciousJSON = [NSJSONSerialization dataWithJSONObject:malicious options:0 error:nil];
    [maliciousJSON writeToURL:[traversalRoot URLByAppendingPathComponent:@"history.json"] atomically:YES];
    TranscriptHistoryStore *traversalStore = [[TranscriptHistoryStore alloc] initWithRootDirectory:traversalRoot];
    assert(traversalStore.entries.count == 1);
    TranscriptHistoryEntry *traversalEntry = traversalStore.entries.firstObject;
    assert(traversalEntry.audioFileName == nil);
    assert(traversalEntry.audioDurationSeconds == 0.0);
    assert(![traversalStore hasAudioForEntry:traversalEntry]);
    assert([traversalStore audioURLForEntry:traversalEntry] == nil);

    [fm removeItemAtURL:root error:nil];
    [fm removeItemAtURL:capRoot error:nil];
    [fm removeItemAtURL:missingRoot error:nil];
    [fm removeItemAtURL:corruptRoot error:nil];
    [fm removeItemAtURL:traversalRoot error:nil];

    printf("[PASS] TranscriptHistoryStore tests\n");
}

static void TestSelfCorrectionDetectorAndSettings(void) {
    NSUserDefaults *suite = [[NSUserDefaults alloc] initWithSuiteName:@"com.speaky.selfcorr.tests"];
    [suite removePersistentDomainForName:@"com.speaky.selfcorr.tests"];
    AppSettings *settings = [[AppSettings alloc] initWithUserDefaults:suite];
    assert(settings.selfCorrectionEnabled == YES);
    settings.selfCorrectionEnabled = NO;
    assert(settings.selfCorrectionEnabled == NO);
    [suite removePersistentDomainForName:@"com.speaky.selfcorr.tests"];

    assert([[SelfCorrectionDetector applySelfCorrectionsToText:@"Meet at 3pm wait no 4pm"] isEqualToString:@"Meet at 4pm"]);
    assert([[SelfCorrectionDetector applySelfCorrectionsToText:@"Let's meet on Tuesday, actually make that Thursday"] isEqualToString:@"Let's meet on Thursday"]);
    assert([[SelfCorrectionDetector applySelfCorrectionsToText:@"Send it to John, I mean to Sarah"] isEqualToString:@"Send it to Sarah"]);
    assert([[SelfCorrectionDetector applySelfCorrectionsToText:@"Order three boxes, sorry, four boxes"] isEqualToString:@"Order four boxes"]);
    assert([[SelfCorrectionDetector applySelfCorrectionsToText:@"I will arrive at five, scratch that, I'm running late"] isEqualToString:@"I'm running late"]);
    assert([[SelfCorrectionDetector applySelfCorrectionsToText:@"First sentence. Send it tomorrow. Scratch that, send it today."] isEqualToString:@"First sentence. Send it today."]);
    assert([[SelfCorrectionDetector applySelfCorrectionsToText:@"Let us meet at 5pm tomorrow. Actually, let's meet up at 7 pm instead."] isEqualToString:@"Let's meet up at 7 pm."]);
    assert([[SelfCorrectionDetector applySelfCorrectionsToText:@"Call me at 3. Wait no, 4."] isEqualToString:@"Call me at 4."]);

    // False-positive safety on everyday conversational uses of "actually", "sorry", and "I mean"
    assert([[SelfCorrectionDetector applySelfCorrectionsToText:@"I actually liked the movie."] isEqualToString:@"I actually liked the movie."]);
    assert([[SelfCorrectionDetector applySelfCorrectionsToText:@"It was raining all morning. Actually, I liked the weather."] isEqualToString:@"It was raining all morning. Actually, I liked the weather."]);
    assert([[SelfCorrectionDetector applySelfCorrectionsToText:@"I didn't order pizza. Actually, I ordered pasta instead."] isEqualToString:@"I didn't order pizza. Actually, I ordered pasta instead."]);
    assert([[SelfCorrectionDetector applySelfCorrectionsToText:@"Sorry I missed your call."] isEqualToString:@"Sorry I missed your call."]);
    assert([[SelfCorrectionDetector applySelfCorrectionsToText:@"Do you see what I mean?"] isEqualToString:@"Do you see what I mean?"]);

    printf("[PASS] SelfCorrectionDetector & AppSettings toggle tests\n");
}

static void TestParakeetRuntimeAvailability(void) {
    if (@available(macOS 13.0, *)) {
        assert([ParakeetASREngine isRuntimeAvailable]);
    }
    printf("[PASS] Parakeet runtime availability tests\n");
}

static void TestShrutiRuntimeAvailability(void) {
    NSURL *emptyDir = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:@"speaky-shruti-empty"]];
    [[NSFileManager defaultManager] createDirectoryAtURL:emptyDir withIntermediateDirectories:YES attributes:nil error:nil];
    NSError *err = nil;
    ShrutiASREngine *engine = [[ShrutiASREngine alloc] initWithModelDirectoryURL:emptyDir
                                                                       modelID:@"shruti-smoke"
                                                                         error:&err];
    assert(engine == nil);
    assert(err != nil);
    assert(![err.localizedDescription containsString:@"ONNX Runtime is not available"]);
    printf("[PASS] Shruti ONNX Runtime lazy-load test\n");
}

static void TestParakeetEngineSmokeIfRequested(void) {
    NSDictionary<NSString *, NSString *> *env = [NSProcessInfo processInfo].environment;
    NSString *ggufPath = env[@"SPEAKY_PARAKEET_SMOKE_GGUF"];
    NSString *wavPath = env[@"SPEAKY_PARAKEET_SMOKE_WAV"];
    if (ggufPath.length == 0 || wavPath.length == 0) return;

    NSError *err = nil;
    ParakeetASREngine *engine = [[ParakeetASREngine alloc] initWithModelURL:[NSURL fileURLWithPath:ggufPath]
                                                                   modelID:@"parakeet-smoke"
                                                                     error:&err];
    assert(engine != nil);
    assert([engine startSessionWithLanguage:@"en" beamWidth:1 contextWords:nil error:&err]);

    AVAudioFile *af = [[AVAudioFile alloc] initForReading:[NSURL fileURLWithPath:wavPath] error:&err];
    assert(af != nil);
    AVAudioPCMBuffer *buf = [[AVAudioPCMBuffer alloc] initWithPCMFormat:af.processingFormat
                                                           frameCapacity:(AVAudioFrameCount)af.length];
    assert([af readIntoBuffer:buf error:&err]);
    assert(buf.frameLength > 0 && buf.floatChannelData != NULL);
    NSData *pcm = [NSData dataWithBytes:buf.floatChannelData[0]
                                 length:(NSUInteger)buf.frameLength * sizeof(float)];
    const size_t chunkBytes = 3200 * sizeof(float);
    for (size_t off = 0; off < pcm.length; off += chunkBytes) {
        size_t len = MIN(chunkBytes, pcm.length - off);
        [engine pushFloatSamplesData:[pcm subdataWithRange:NSMakeRange(off, len)] onPreview:nil];
    }

    __block NSString *text = nil;
    __block BOOL done = NO;
    [engine finishSessionWithCompletion:^(NSString *finalText, double audioSeconds, double decodeSeconds) {
        (void)audioSeconds;
        (void)decodeSeconds;
        text = finalText;
        done = YES;
    }];
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:120.0];
    while (!done && deadline.timeIntervalSinceNow > 0.0) {
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
    }
    assert(done);
    assert(text.length > 0);
    assert([[text lowercaseString] containsString:@"parakeet"]);
    printf("[PASS] Parakeet engine smoke: %s\n", text.UTF8String);
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        TestOptionKeyStateMachine();
        TestTranscriptParser();
        TestGzipDecoder();
        TestAudioResamplerAndFFI();
        TestModelCatalogAndWhisperLinkage();
        TestAudioGainProcessor();
        TestWordDictionary();
        TestGrammarCleanupAndSettings();
        TestFillerWordRemoverAndSettings();
        TestTextFormatterAndNameCorrection();
        TestSmartFormattingAndSettings();
        TestTranscriptHistoryStore();
        TestSelfCorrectionDetectorAndSettings();
        TestParakeetRuntimeAvailability();
        TestShrutiRuntimeAvailability();
        TestParakeetEngineSmokeIfRequested();
        printf("All tests passed.\n");
    }
    return 0;
}
