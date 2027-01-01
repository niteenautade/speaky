#import "MoonshineASREngine.h"
#import "speaky_cleanup.h"
#import <QuartzCore/QuartzCore.h>

static NSString *const kMoonshineErrorDomain = @"com.tinyasr.handy.moonshine";

@implementation MoonshineASREngine {
    SpeakyMoonshineModel *_model;
    dispatch_queue_t _queue;
    NSString *_modelID;
    uint32_t _beamWidth;
    BOOL _sessionActive;
    NSMutableData *_samplesData;
    double _accumulatedDecodeSeconds;
}

@synthesize modelID = _modelID;

- (nullable instancetype)initWithModelDirectoryURL:(NSURL *)modelDirectoryURL
                                           modelID:(NSString *)modelID
                                             error:(NSError **)error {
    self = [super init];
    if (self) {
        _modelID = [modelID copy];
        _model = speaky_moonshine_load(modelDirectoryURL.path.UTF8String);
        if (!_model) {
            if (error) {
                *error = [NSError errorWithDomain:kMoonshineErrorDomain code:1 userInfo:@{
                    NSLocalizedDescriptionKey: [NSString stringWithFormat:@"Failed to load Moonshine model at %@", modelDirectoryURL.path]
                }];
            }
            return nil;
        }
        dispatch_queue_attr_t attr = dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INTERACTIVE, 0);
        _queue = dispatch_queue_create("com.tinyasr.handy.moonshine", attr);
    }
    return self;
}

- (void)dealloc {
    if (_model) {
        speaky_moonshine_free(_model);
        _model = NULL;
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
        self->_samplesData = [NSMutableData data];
        self->_accumulatedDecodeSeconds = 0.0;
        // The beam width now reaches the decoder: 1 is greedy, >1 is beam
        // search. It used to be accepted and silently dropped.
        self->_beamWidth = beamWidth > 0 ? beamWidth : 1;
        self->_sessionActive = YES;
    });
    return YES;
}

- (void)pushFloatSamplesData:(NSData *)pcmFloat32Data
                   onPreview:(nullable ASRPreviewBlock)onPreview {
    if (pcmFloat32Data.length < sizeof(float)) return;

    __weak typeof(self) weakSelf = self;
    dispatch_async(_queue, ^{
        __strong typeof(weakSelf) s = weakSelf;
        if (!s || !s->_sessionActive || !s->_model) return;
        if (!s->_samplesData) s->_samplesData = [NSMutableData data];
        [s->_samplesData appendData:pcmFloat32Data];
    });
}

- (void)finishSessionWithCompletion:(ASRCompletionBlock)completion {
    __weak typeof(self) weakSelf = self;
    dispatch_async(_queue, ^{
        __strong typeof(weakSelf) s = weakSelf;
        if (!s || !s->_sessionActive || !s->_model) {
            if (completion) completion(@"", 0.0, 0.0);
            return;
        }
        s->_sessionActive = NO;
        size_t sampleCount = s->_samplesData.length / sizeof(float);
        double audioSeconds = (double)sampleCount / 16000.0;
        if (sampleCount < 1600) {
            s->_samplesData = nil;
            if (completion) completion(@"", audioSeconds, 0.0);
            return;
        }

        CFTimeInterval t0 = CACurrentMediaTime();
        char *raw = speaky_moonshine_transcribe_beam(s->_model, (const float *)s->_samplesData.bytes, sampleCount, s->_beamWidth);
        double decodeSeconds = CACurrentMediaTime() - t0;
        s->_accumulatedDecodeSeconds += decodeSeconds;

        NSString *text = @"";
        if (raw) {
            text = [NSString stringWithUTF8String:raw] ?: @"";
            speaky_cleanup_free_str(raw);
        }
        text = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        s->_samplesData = nil;
        if (completion) completion(text, audioSeconds, s->_accumulatedDecodeSeconds);
    });
}

- (void)cancelSession {
    __weak typeof(self) weakSelf = self;
    dispatch_async(_queue, ^{
        __strong typeof(weakSelf) s = weakSelf;
        if (!s) return;
        s->_sessionActive = NO;
        s->_samplesData = nil;
    });
}

@end
