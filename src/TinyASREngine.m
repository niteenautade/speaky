#import "TinyASREngine.h"
#import "TranscriptParser.h"
#import "tinyasr.h"
#import <QuartzCore/QuartzCore.h>
#import <sys/sysctl.h>

static NSString *const kTinyASRErrorDomain = @"com.tinyasr.handy.asr";

@implementation TinyASREngine {
    tinyasr_models *_models;
    tinyasr_session *_session;
    dispatch_queue_t _queue;
    TranscriptAccumulator *_accumulator;
    NSString *_modelID;
    size_t _totalSamples;
    double _accumulatedDecodeSeconds;
}

@synthesize modelID = _modelID;

+ (uint32_t)libraryVersion {
    return tinyasr_version();
}

+ (uint32_t)recommendedThreadCount {
    int32_t count = 0;
    size_t size = sizeof(count);
    if (sysctlbyname("hw.perflevel0.physicalcpu", &count, &size, NULL, 0) == 0 && count > 0) {
        return (uint32_t)MIN(count, 4);
    }
    size = sizeof(count);
    if (sysctlbyname("hw.physicalcpu", &count, &size, NULL, 0) == 0 && count > 0) {
        return (uint32_t)MIN(count, 4);
    }
    NSUInteger active = [[NSProcessInfo processInfo] activeProcessorCount];
    return (uint32_t)MAX(1, MIN((int)active, 4));
}

- (nullable instancetype)initWithModelFiles:(ModelFiles *)files error:(NSError **)error {
    return [self initWithModelFiles:files modelID:@"tinyasr-en" error:error];
}

- (nullable instancetype)initWithModelFiles:(ModelFiles *)files
                                    modelID:(NSString *)modelID
                                      error:(NSError **)error {
    self = [super init];
    if (self) {
        _modelID = [modelID copy];
        char errBuf[512] = {0};
        const char *vadPath = files.vadURL ? files.vadURL.path.UTF8String : "";
        _models = tinyasr_load_file(files.asrURL.path.UTF8String, vadPath, errBuf, sizeof(errBuf));
        if (!_models) {
            if (error) {
                NSString *msg = [NSString stringWithUTF8String:errBuf] ?: @"Unknown error";
                *error = [NSError errorWithDomain:kTinyASRErrorDomain code:1 userInfo:@{
                    NSLocalizedDescriptionKey: [NSString stringWithFormat:@"Failed to load tinyasr models: %@", msg]
                }];
            }
            return nil;
        }

        if (files.paraURL && [[NSFileManager defaultManager] fileExistsAtPath:files.paraURL.path]) {
            char paraErr[512] = {0};
            tinyasr_set_para_file(_models, files.paraURL.path.UTF8String, paraErr, sizeof(paraErr));
        }

        tinyasr_set_threads(_models, [TinyASREngine recommendedThreadCount]);

        dispatch_queue_attr_t attr = dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INTERACTIVE, 0);
        _queue = dispatch_queue_create("com.tinyasr.handy.asr", attr);
        _accumulator = [[TranscriptAccumulator alloc] init];
    }
    return self;
}

- (void)dealloc {
    if (_session) {
        tinyasr_session_free(_session);
        _session = NULL;
    }
    if (_models) {
        tinyasr_free(_models);
        _models = NULL;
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
    __block BOOL ok = NO;
    __block NSError *outErr = nil;

    dispatch_sync(_queue, ^{
        if (self->_session) {
            tinyasr_session_free(self->_session);
            self->_session = NULL;
        }
        [self->_accumulator reset];
        self->_totalSamples = 0;
        self->_accumulatedDecodeSeconds = 0.0;

        char errBuf[512] = {0};
        self->_session = tinyasr_session_new(
            self->_models,
            language.UTF8String,
            NULL,
            beamWidth,
            0,
            errBuf,
            sizeof(errBuf)
        );
        if (!self->_session) {
            NSString *msg = [NSString stringWithUTF8String:errBuf] ?: @"Unknown error";
            outErr = [NSError errorWithDomain:kTinyASRErrorDomain code:2 userInfo:@{
                NSLocalizedDescriptionKey: [NSString stringWithFormat:@"Failed to start tinyasr session: %@", msg]
            }];
            ok = NO;
        } else {
            if (contextWords.length > 0) {
                tinyasr_session_set_context(self->_session, contextWords.UTF8String, NULL, NULL, 2.0f);
            }
            ok = YES;
        }
    });

    if (!ok && error) {
        *error = outErr;
    }
    return ok;
}

- (void)pushFloatSamplesData:(NSData *)pcmFloat32Data
                   onPreview:(nullable ASRPreviewBlock)onPreview {
    if (pcmFloat32Data.length < sizeof(float)) return;

    __weak typeof(self) weakSelf = self;
    dispatch_async(_queue, ^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf || !strongSelf->_session) return;

        size_t count = pcmFloat32Data.length / sizeof(float);
        strongSelf->_totalSamples += count;
        const float *samples = (const float *)pcmFloat32Data.bytes;
        CFTimeInterval t0 = CACurrentMediaTime();
        const char *jsonPtr = tinyasr_session_push(strongSelf->_session, samples, count);
        strongSelf->_accumulatedDecodeSeconds += (CACurrentMediaTime() - t0);

        if (jsonPtr) {
            NSString *json = [NSString stringWithUTF8String:jsonPtr];
            if (json) {
                [strongSelf->_accumulator applyEventsJSON:json error:nil];
                if (onPreview) {
                    onPreview(strongSelf->_accumulator.previewText);
                }
            }
        }
    });
}

- (void)finishSessionWithCompletion:(ASRCompletionBlock)completion {
    __weak typeof(self) weakSelf = self;
    dispatch_async(_queue, ^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf || !strongSelf->_session) {
            if (completion) completion(@"", 0.0, 0.0);
            return;
        }

        CFTimeInterval t0 = CACurrentMediaTime();
        const char *jsonPtr = tinyasr_session_finish(strongSelf->_session);
        strongSelf->_accumulatedDecodeSeconds += (CACurrentMediaTime() - t0);

        if (jsonPtr) {
            NSString *json = [NSString stringWithUTF8String:jsonPtr];
            if (json) {
                [strongSelf->_accumulator applyEventsJSON:json error:nil];
            }
        }
        NSString *finalText = strongSelf->_accumulator.committedText ?: @"";
        double audioSeconds = (double)strongSelf->_totalSamples / 16000.0;
        double decodeSeconds = strongSelf->_accumulatedDecodeSeconds;

        tinyasr_session_free(strongSelf->_session);
        strongSelf->_session = NULL;
        [strongSelf->_accumulator reset];
        strongSelf->_totalSamples = 0;
        strongSelf->_accumulatedDecodeSeconds = 0.0;

        if (completion) completion(finalText, audioSeconds, decodeSeconds);
    });
}

- (void)cancelSession {
    __weak typeof(self) weakSelf = self;
    dispatch_async(_queue, ^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        if (strongSelf->_session) {
            tinyasr_session_free(strongSelf->_session);
            strongSelf->_session = NULL;
        }
        [strongSelf->_accumulator reset];
        strongSelf->_totalSamples = 0;
        strongSelf->_accumulatedDecodeSeconds = 0.0;
    });
}

@end
