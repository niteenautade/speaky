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
#import "SelfCorrectionDetector.h"
#import "TextFormatter.h"
#import "TinyASREngine.h"
#import "TranscriptParser.h"
#import "WordDictionary.h"
#import "whisper.h"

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

    BOOL sawTinyASR = NO;
    BOOL sawWhisper = NO;
    for (ASRModelDescriptor *m in models) {
        assert(m.modelID.length > 0);
        assert(m.displayName.length > 0);
        assert(m.sizeBytes > 0);
        assert(m.estimatedRealtimeFactor > 0.0);
        if (m.engineKind == ASREngineKindTinyASR) sawTinyASR = YES;
        if (m.engineKind == ASREngineKindWhisperCpp) sawWhisper = YES;
    }
    assert(sawTinyASR && sawWhisper);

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

    // Mode T5 with missing model directory gracefully falls back without losing text.
    NSString *fallbackOut = [engine cleanupSync:@"i goes to store" mode:GrammarCleanupModeT5Tiny modelStore:store elapsedMs:NULL];
    assert([fallbackOut isEqualToString:@"i goes to store"]);

    // If probe T5 models exist on disk, exercise real end-to-end T5 inference through FFI too.
    NSString *probeDir = @"/tmp/probe_cleanup/models";
    NSFileManager *fm = [NSFileManager defaultManager];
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
        TestSelfCorrectionDetectorAndSettings();
        printf("All tests passed.\n");
    }
    return 0;
}
