#import "WhisperASREngine.h"
#import "TinyASREngine.h"
#import "whisper.h"
#import <QuartzCore/QuartzCore.h>
#include <vector>
#include <string>

static NSString *const kWhisperErrorDomain = @"com.tinyasr.handy.whisper";

@implementation WhisperASREngine {
    struct whisper_context *_ctx;
    dispatch_queue_t _queue;
    NSString *_modelID;
    NSString *_language;
    NSString *_initialPrompt;
    uint32_t _beamWidth;
    BOOL _enableLivePreviews;
    BOOL _sessionActive;
    std::vector<float> _samples;
    size_t _lastPreviewSampleCount;
}

@synthesize modelID = _modelID;

- (nullable instancetype)initWithModelURL:(NSURL *)modelURL
                                  modelID:(NSString *)modelID
                      enableLivePreviews:(BOOL)enableLivePreviews
                                    error:(NSError **)error {
    self = [super init];
    if (self) {
        _modelID = [modelID copy];
        _enableLivePreviews = enableLivePreviews;

        struct whisper_context_params cparams = whisper_context_default_params();
        cparams.use_gpu = false;
        cparams.flash_attn = false;

        _ctx = whisper_init_from_file_with_params(modelURL.path.UTF8String, cparams);
        if (!_ctx) {
            if (error) {
                *error = [NSError errorWithDomain:kWhisperErrorDomain code:1 userInfo:@{
                    NSLocalizedDescriptionKey: [NSString stringWithFormat:@"Failed to load Whisper model at %@", modelURL.lastPathComponent]
                }];
            }
            return nil;
        }

        dispatch_queue_attr_t attr = dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INTERACTIVE, 0);
        _queue = dispatch_queue_create("com.tinyasr.handy.whisper", attr);
    }
    return self;
}

- (void)dealloc {
    if (_ctx) {
        whisper_free(_ctx);
        _ctx = NULL;
    }
}

- (BOOL)startSessionWithLanguage:(NSString *)language
                       beamWidth:(uint32_t)beamWidth
                           error:(NSError **)error {
    return [self startSessionWithLanguage:language beamWidth:beamWidth contextWords:nil error:error];
}

- (BOOL)startSessionWithLanguage:(NSString *)language
                       beamWidth:(uint32_t)beamWidth
                    contextWords:(nullable NSString *)contextWords
                           error:(NSError **)error {
    dispatch_sync(_queue, ^{
        self->_samples.clear();
        self->_lastPreviewSampleCount = 0;
        self->_language = [language copy] ?: @"en";
        self->_initialPrompt = (contextWords.length > 0)
            ? [NSString stringWithFormat:@"Vocabulary: %@.", contextWords]
            : nil;
        self->_beamWidth = beamWidth;
        self->_sessionActive = YES;
    });
    return YES;
}

- (void)pushFloatSamplesData:(NSData *)pcmFloat32Data
                   onPreview:(nullable ASRPreviewBlock)onPreview {
    if (pcmFloat32Data.length < sizeof(float)) return;

    __weak WhisperASREngine *weakSelf = self;
    dispatch_async(_queue, ^{
        WhisperASREngine *s = weakSelf;
        if (!s || !s->_sessionActive || !s->_ctx) return;

        size_t count = pcmFloat32Data.length / sizeof(float);
        const float *ptr = (const float *)pcmFloat32Data.bytes;
        s->_samples.insert(s->_samples.end(), ptr, ptr + count);

        // Run lightweight greedy snapshot every ~2.0s of new audio for fast Whisper models
        // so the user sees live multi-line text while speaking without pegging CPU.
        if (s->_enableLivePreviews && onPreview &&
            s->_samples.size() >= 16000 &&
            (s->_samples.size() - s->_lastPreviewSampleCount) >= 32000) {
            s->_lastPreviewSampleCount = s->_samples.size();
            NSString *preview = [s decodeSamples:s->_samples beamWidth:1];
            if (preview.length > 0) {
                onPreview(preview);
            }
        }
    });
}

- (void)finishSessionWithCompletion:(ASRCompletionBlock)completion {
    __weak WhisperASREngine *weakSelf = self;
    dispatch_async(_queue, ^{
        WhisperASREngine *s = weakSelf;
        if (!s || !s->_sessionActive || !s->_ctx) {
            if (completion) completion(@"", 0.0, 0.0);
            return;
        }

        s->_sessionActive = NO;
        double audioSeconds = (double)s->_samples.size() / 16000.0;
        if (s->_samples.size() < 3200) { // < 0.2s
            s->_samples.clear();
            if (completion) completion(@"", audioSeconds, 0.0);
            return;
        }

        // Pad short utterances slightly to >= 1.0s as Whisper expects >= 1s audio.
        if (s->_samples.size() < 16000) {
            s->_samples.resize(16000, 0.0f);
        }

        CFTimeInterval t0 = CACurrentMediaTime();
        NSString *text = [s decodeSamples:s->_samples beamWidth:s->_beamWidth];
        double decodeSeconds = CACurrentMediaTime() - t0;

        s->_samples.clear();
        s->_lastPreviewSampleCount = 0;
        if (completion) completion(text ?: @"", audioSeconds, decodeSeconds);
    });
}

- (void)cancelSession {
    __weak WhisperASREngine *weakSelf = self;
    dispatch_async(_queue, ^{
        WhisperASREngine *s = weakSelf;
        if (!s) return;
        s->_sessionActive = NO;
        s->_samples.clear();
        s->_lastPreviewSampleCount = 0;
    });
}

- (NSString *)decodeSamples:(const std::vector<float> &)samples beamWidth:(uint32_t)beamWidth {
    if (!_ctx || samples.empty()) return @"";

    enum whisper_sampling_strategy strategy = (beamWidth > 1)
        ? WHISPER_SAMPLING_BEAM_SEARCH
        : WHISPER_SAMPLING_GREEDY;
    struct whisper_full_params params = whisper_full_default_params(strategy);
    params.n_threads = (int)[TinyASREngine recommendedThreadCount];
    params.translate = false;
    params.no_context = true;
    params.single_segment = false;
    params.print_progress = false;
    params.print_realtime = false;
    params.print_special = false;
    params.print_timestamps = false;
    params.suppress_blank = true;
    params.suppress_nst = true;
    params.language = _language.UTF8String;
    if (_initialPrompt.length > 0) {
        params.initial_prompt = _initialPrompt.UTF8String;
    }
    if (strategy == WHISPER_SAMPLING_BEAM_SEARCH) {
        params.beam_search.beam_size = (int)MIN(beamWidth, (uint32_t)4);
    }

    if (whisper_full(_ctx, params, samples.data(), (int)samples.size()) != 0) {
        return @"";
    }

    int n = whisper_full_n_segments(_ctx);
    std::string combined;
    for (int i = 0; i < n; i++) {
        const char *seg = whisper_full_get_segment_text(_ctx, i);
        if (seg) {
            combined.append(seg);
        }
    }
    NSString *raw = [NSString stringWithUTF8String:combined.c_str()] ?: @"";
    return [raw stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

@end
