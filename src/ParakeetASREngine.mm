#import "ParakeetASREngine.h"
#import "AppLogger.h"
#import "GzipDecoder.h"
#import "TinyASREngine.h"
#import "transcribe.h"
#import <QuartzCore/QuartzCore.h>
#import <dlfcn.h>
#include <sys/stat.h>
#include <vector>

static NSString *const kParakeetErrorDomain = @"com.speaky.parakeet";

namespace {

struct TranscribeAPI {
    void *lib = nullptr;
    const char *(*version)(void) = nullptr;
    void (*session_params_init)(struct transcribe_session_params *) = nullptr;
    void (*run_params_init)(struct transcribe_run_params *) = nullptr;
    transcribe_status (*open)(const char *,
                              const struct transcribe_model_load_params *,
                              const struct transcribe_session_params *,
                              struct transcribe_session **) = nullptr;
    transcribe_status (*run)(struct transcribe_session *,
                             const float *,
                             int,
                             const struct transcribe_run_params *) = nullptr;
    const char *(*full_text)(const struct transcribe_session *) = nullptr;
    void (*session_free)(struct transcribe_session *) = nullptr;
    const char *(*status_string)(int) = nullptr;
};

static void UnloadTranscribeAPI(TranscribeAPI &api) {
    if (api.lib) {
        dlclose(api.lib);
        api.lib = nullptr;
    }
}

static TranscribeAPI LoadTranscribeAPI(NSString * _Nullable * _Nullable errMsg) {
    TranscribeAPI api;
    if (@available(macOS 13.0, *)) {
        // The runtime is loaded only when a Parakeet model is used.
    } else {
        if (errMsg) *errMsg = @"Parakeet models need macOS 13 or later.";
        return api;
    }

    NSMutableArray<NSString *> *candidates = [NSMutableArray array];
    NSFileManager *fm = [NSFileManager defaultManager];
    NSURL *appSupport = [fm URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject;
    NSURL *runtimeDir = [[appSupport URLByAppendingPathComponent:@"Speaky" isDirectory:YES]
                         URLByAppendingPathComponent:@"runtime" isDirectory:YES];
    NSURL *unpacked = [runtimeDir URLByAppendingPathComponent:@"libCTranscribe.dylib"];
    if (![fm fileExistsAtPath:unpacked.path]) {
        NSString *resourceDir = [NSBundle mainBundle].resourceURL.path;
        NSURL *gz = resourceDir ? [NSURL fileURLWithPath:[resourceDir stringByAppendingPathComponent:@"libCTranscribe.dylib.gz"]] : nil;
        if (gz && [fm fileExistsAtPath:gz.path]) {
            NSURL *tmp = [unpacked URLByAppendingPathExtension:@"tmp"];
            [fm removeItemAtURL:tmp error:nil];
            NSError *err = nil;
            if ([GzipDecoder decompressFileAtURL:gz toURL:tmp error:&err]) {
                [fm removeItemAtURL:unpacked error:nil];
                if ([fm moveItemAtURL:tmp toURL:unpacked error:&err]) {
                    chmod(unpacked.path.fileSystemRepresentation, 0755);
                } else {
                    [fm removeItemAtURL:unpacked error:nil];
                }
            }
        }
    }
    if ([fm fileExistsAtPath:unpacked.path]) {
        [candidates addObject:unpacked.path];
    }
    NSURL *frameworks = [NSBundle mainBundle].privateFrameworksURL;
    if (frameworks) {
        [candidates addObject:[frameworks URLByAppendingPathComponent:@"libCTranscribe.dylib"].path];
    }
    NSString *exeDir = [[NSBundle mainBundle].executableURL URLByDeletingLastPathComponent].path;
    if (exeDir.length > 0) {
        [candidates addObject:[exeDir stringByAppendingPathComponent:@"../Frameworks/libCTranscribe.dylib"]];
        [candidates addObject:[exeDir stringByAppendingPathComponent:@"../vendor/transcribe/lib/libCTranscribe.dylib"]];
        [candidates addObject:[exeDir stringByAppendingPathComponent:@"../../vendor/transcribe/lib/libCTranscribe.dylib"]];
    }
    [candidates addObject:@"vendor/transcribe/lib/libCTranscribe.dylib"];

    for (NSString *path in candidates) {
        if (![fm fileExistsAtPath:path]) continue;
        void *lib = dlopen(path.fileSystemRepresentation, RTLD_NOW | RTLD_LOCAL);
        if (lib) {
            api.lib = lib;
            break;
        }
    }
    if (!api.lib) {
        if (errMsg) *errMsg = @"Failed to load the Parakeet runtime library.";
        return api;
    }

#define SPEAKY_LOAD_SYM(field, name) \
    api.field = reinterpret_cast<decltype(api.field)>(dlsym(api.lib, name)); \
    if (!api.field) { \
        if (errMsg) *errMsg = @"The Parakeet runtime library is incomplete."; \
        UnloadTranscribeAPI(api); \
        return api; \
    }
    SPEAKY_LOAD_SYM(version, "transcribe_version");
    SPEAKY_LOAD_SYM(session_params_init, "transcribe_session_params_init");
    SPEAKY_LOAD_SYM(run_params_init, "transcribe_run_params_init");
    SPEAKY_LOAD_SYM(open, "transcribe_open");
    SPEAKY_LOAD_SYM(run, "transcribe_run");
    SPEAKY_LOAD_SYM(full_text, "transcribe_full_text");
    SPEAKY_LOAD_SYM(session_free, "transcribe_session_free");
    SPEAKY_LOAD_SYM(status_string, "transcribe_status_string");
#undef SPEAKY_LOAD_SYM

    return api;
}

} // namespace

@implementation ParakeetASREngine {
    TranscribeAPI _api;
    struct transcribe_session *_session;
    dispatch_queue_t _queue;
    NSString *_modelID;
    BOOL _sessionActive;
    std::vector<float> _samples;
}

@synthesize modelID = _modelID;

+ (BOOL)isRuntimeAvailable {
    if (@available(macOS 13.0, *)) {
        NSString *err = nil;
        TranscribeAPI api = LoadTranscribeAPI(&err);
        if (api.lib) {
            UnloadTranscribeAPI(api);
            return YES;
        }
    }
    return NO;
}

- (nullable instancetype)initWithModelURL:(NSURL *)modelURL
                                  modelID:(NSString *)modelID
                                    error:(NSError **)error {
    self = [super init];
    if (!self) return nil;

    _modelID = [modelID copy];
    NSString *errMsg = nil;
    _api = LoadTranscribeAPI(&errMsg);
    if (!_api.lib) {
        if (error) {
            *error = [NSError errorWithDomain:kParakeetErrorDomain code:1 userInfo:@{
                NSLocalizedDescriptionKey: errMsg ?: @"Failed to load the Parakeet runtime."
            }];
        }
        return nil;
    }

    struct transcribe_session_params sp;
    _api.session_params_init(&sp);
    sp.n_threads = (int)MAX(1, MIN((int)[TinyASREngine recommendedThreadCount], 8));

    transcribe_status st = _api.open(modelURL.path.UTF8String, NULL, &sp, &_session);
    if (st != TRANSCRIBE_OK || _session == NULL) {
        const char *detail = _api.status_string ? _api.status_string(st) : NULL;
        NSString *msg = [NSString stringWithFormat:@"Failed to load Parakeet model at %@: %s",
                         modelURL.lastPathComponent, detail ?: "unknown error"];
        TinyLog(@"%@", msg);
        UnloadTranscribeAPI(_api);
        if (error) {
            *error = [NSError errorWithDomain:kParakeetErrorDomain code:1 userInfo:@{
                NSLocalizedDescriptionKey: msg
            }];
        }
        return nil;
    }

    dispatch_queue_attr_t attr = dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INTERACTIVE, 0);
    _queue = dispatch_queue_create("com.speaky.parakeet", attr);
    return self;
}

- (void)dealloc {
    if (_session && _api.session_free) {
        _api.session_free(_session);
        _session = NULL;
    }
    UnloadTranscribeAPI(_api);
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
    (void)beamWidth;
    (void)contextWords;
    (void)language;
    dispatch_sync(_queue, ^{
        self->_samples.clear();
        self->_sessionActive = YES;
    });
    return YES;
}

- (void)pushFloatSamplesData:(NSData *)pcmFloat32Data
                   onPreview:(nullable ASRPreviewBlock)onPreview {
    (void)onPreview;
    if (pcmFloat32Data.length < sizeof(float)) return;

    __weak ParakeetASREngine *weakSelf = self;
    dispatch_async(_queue, ^{
        ParakeetASREngine *s = weakSelf;
        if (!s || !s->_sessionActive || !s->_session) return;
        size_t count = pcmFloat32Data.length / sizeof(float);
        const float *ptr = (const float *)pcmFloat32Data.bytes;
        s->_samples.insert(s->_samples.end(), ptr, ptr + count);
    });
}

- (void)finishSessionWithCompletion:(ASRCompletionBlock)completion {
    __weak ParakeetASREngine *weakSelf = self;
    dispatch_async(_queue, ^{
        ParakeetASREngine *s = weakSelf;
        if (!s || !s->_sessionActive || !s->_session) {
            if (completion) completion(@"", 0.0, 0.0);
            return;
        }
        s->_sessionActive = NO;

        double audioSeconds = (double)s->_samples.size() / 16000.0;
        if (s->_samples.size() < 1600) {
            s->_samples.clear();
            if (completion) completion(@"", audioSeconds, 0.0);
            return;
        }

        struct transcribe_run_params rp;
        s->_api.run_params_init(&rp);
        rp.language = "en";

        CFTimeInterval t0 = CACurrentMediaTime();
        transcribe_status st = s->_api.run(s->_session,
                                           s->_samples.data(),
                                           (int)s->_samples.size(),
                                           &rp);
        double decodeSeconds = CACurrentMediaTime() - t0;

        NSString *text = @"";
        const char *raw = s->_api.full_text(s->_session);
        if (raw && raw[0] != '\0') {
            text = [NSString stringWithUTF8String:raw] ?: @"";
        }
        text = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];

        if (st != TRANSCRIBE_OK && st != TRANSCRIBE_ERR_OUTPUT_TRUNCATED) {
            const char *detail = s->_api.status_string ? s->_api.status_string(st) : NULL;
            TinyLog(@"Parakeet decode failed: %s", detail ?: "unknown error");
        }

        s->_samples.clear();
        if (completion) completion(text, audioSeconds, decodeSeconds);
    });
}

- (void)cancelSession {
    __weak ParakeetASREngine *weakSelf = self;
    dispatch_async(_queue, ^{
        ParakeetASREngine *s = weakSelf;
        if (!s) return;
        s->_sessionActive = NO;
        s->_samples.clear();
    });
}

@end
