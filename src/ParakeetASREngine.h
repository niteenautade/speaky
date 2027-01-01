#import <Foundation/Foundation.h>
#import "ASREngine.h"

NS_ASSUME_NONNULL_BEGIN

/// Runs Parakeet GGUF models through the vendored transcribe.cpp runtime.
/// The runtime dylib is loaded on first use, so other engines do not pay
/// for it at launch. The runtime needs macOS 13 or later.
@interface ParakeetASREngine : NSObject <ASREngine>

- (nullable instancetype)initWithModelURL:(NSURL *)modelURL
                                  modelID:(NSString *)modelID
                                    error:(NSError * _Nullable * _Nullable)error;

/// YES when the transcribe.cpp runtime can load on this system.
+ (BOOL)isRuntimeAvailable;

@end

NS_ASSUME_NONNULL_END
