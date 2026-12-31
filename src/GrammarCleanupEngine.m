#import "GrammarCleanupEngine.h"
#import "AppLogger.h"
#import "speaky_cleanup.h"
#import <QuartzCore/QuartzCore.h>

@implementation GrammarCleanupEngine {
    dispatch_queue_t _queue;
    SpeakyT5Model *_t5Model;
    GrammarCleanupMode _loadedMode;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _queue = dispatch_queue_create("com.speaky.grammarcleanup", DISPATCH_QUEUE_SERIAL);
    }
    return self;
}

- (void)dealloc {
    if (_t5Model) {
        speaky_t5_free(_t5Model);
        _t5Model = NULL;
    }
}

+ (NSString *)cleanupWithHarper:(NSString *)text {
    return [self cleanupWithHarper:text vocabTerms:nil];
}

+ (NSString *)cleanupWithHarper:(NSString *)text vocabTerms:(nullable NSString *)vocabTerms {
    if (text.length == 0) return @"";
    char *raw = (vocabTerms.length > 0)
        ? speaky_harper_cleanup_with_vocab(text.UTF8String, vocabTerms.UTF8String)
        : speaky_harper_cleanup(text.UTF8String);
    if (!raw) return text;
    NSString *result = [NSString stringWithUTF8String:raw] ?: text;
    speaky_cleanup_free_str(raw);
    return result;
}

- (BOOL)ensureGenerativeModelLoadedLocked:(GrammarCleanupMode)mode modelStore:(ModelStore *)modelStore {
    if (mode != GrammarCleanupModeT5Tiny && mode != GrammarCleanupModeCoeditSmall) {
        return NO;
    }
    if (_t5Model && _loadedMode == mode) return YES;
    if (!modelStore || ![modelStore isGrammarModelDownloadedForMode:mode]) return NO;

    if (_t5Model) {
        speaky_t5_free(_t5Model);
        _t5Model = NULL;
        _loadedMode = GrammarCleanupModeNone;
    }

    NSString *dirPath = [modelStore grammarDirectoryForMode:mode].path;
    CFTimeInterval t0 = CACurrentMediaTime();
    _t5Model = speaky_t5_load(dirPath.UTF8String);
    double ms = (CACurrentMediaTime() - t0) * 1000.0;
    if (_t5Model) {
        _loadedMode = mode;
        TinyLog(@"Loaded %@ grammar model in %.0f ms",
                [AppSettings displayNameForGrammarCleanupMode:mode], ms);
        return YES;
    }
    TinyLog(@"Failed to load grammar model from %@", dirPath);
    return NO;
}

- (void)preloadT5IfAvailableWithModelStore:(ModelStore *)modelStore {
    [self preloadModelForMode:GrammarCleanupModeT5Tiny modelStore:modelStore];
}

- (void)preloadModelForMode:(GrammarCleanupMode)mode modelStore:(ModelStore *)modelStore {
    dispatch_async(_queue, ^{
        [self ensureGenerativeModelLoadedLocked:mode modelStore:modelStore];
    });
}

- (void)unloadT5Model {
    dispatch_sync(_queue, ^{
        if (self->_t5Model) {
            speaky_t5_free(self->_t5Model);
            self->_t5Model = NULL;
            self->_loadedMode = GrammarCleanupModeNone;
        }
    });
}

- (NSString *)cleanupSync:(NSString *)text
                     mode:(GrammarCleanupMode)mode
               modelStore:(nullable ModelStore *)modelStore
                elapsedMs:(double * _Nullable)elapsedMs {
    return [self cleanupSync:text mode:mode vocabTerms:nil modelStore:modelStore elapsedMs:elapsedMs];
}

- (NSString *)cleanupSync:(NSString *)text
                     mode:(GrammarCleanupMode)mode
               vocabTerms:(nullable NSString *)vocabTerms
               modelStore:(nullable ModelStore *)modelStore
                elapsedMs:(double * _Nullable)elapsedMs {
    if (text.length == 0 || mode == GrammarCleanupModeNone) {
        if (elapsedMs) *elapsedMs = 0.0;
        return text ?: @"";
    }

    __block NSString *result = text;
    __block double ms = 0.0;
    dispatch_sync(_queue, ^{
        CFTimeInterval t0 = CACurrentMediaTime();
        if (mode == GrammarCleanupModeHarper) {
            result = [GrammarCleanupEngine cleanupWithHarper:text vocabTerms:vocabTerms];
        } else if (mode == GrammarCleanupModeT5Tiny || mode == GrammarCleanupModeCoeditSmall) {
            if ([self ensureGenerativeModelLoadedLocked:mode modelStore:modelStore] && self->_t5Model) {
                char *raw = speaky_t5_cleanup(self->_t5Model, text.UTF8String);
                if (raw) {
                    NSString *decoded = [NSString stringWithUTF8String:raw];
                    speaky_cleanup_free_str(raw);
                    if (decoded.length > 0) {
                        result = decoded;
                    }
                }
            }
        }
        ms = (CACurrentMediaTime() - t0) * 1000.0;
    });
    if (elapsedMs) *elapsedMs = ms;
    return result;
}

- (void)cleanupText:(NSString *)text
               mode:(GrammarCleanupMode)mode
         vocabTerms:(nullable NSString *)vocabTerms
         modelStore:(nullable ModelStore *)modelStore
         completion:(void (^)(NSString *cleanedText, double elapsedMs))completion {
    if (text.length == 0 || mode == GrammarCleanupModeNone) {
        completion(text ?: @"", 0.0);
        return;
    }

    dispatch_async(_queue, ^{
        CFTimeInterval t0 = CACurrentMediaTime();
        NSString *result = text;
        if (mode == GrammarCleanupModeHarper) {
            result = [GrammarCleanupEngine cleanupWithHarper:text vocabTerms:vocabTerms];
        } else if (mode == GrammarCleanupModeT5Tiny || mode == GrammarCleanupModeCoeditSmall) {
            if ([self ensureGenerativeModelLoadedLocked:mode modelStore:modelStore] && self->_t5Model) {
                char *raw = speaky_t5_cleanup(self->_t5Model, text.UTF8String);
                if (raw) {
                    NSString *decoded = [NSString stringWithUTF8String:raw];
                    speaky_cleanup_free_str(raw);
                    if (decoded.length > 0) {
                        result = decoded;
                    }
                }
            }
        }
        double ms = (CACurrentMediaTime() - t0) * 1000.0;
        completion(result, ms);
    });
}

@end
