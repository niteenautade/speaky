#import <Foundation/Foundation.h>
#import "ASREngine.h"
#import "ModelStore.h"

NS_ASSUME_NONNULL_BEGIN

@interface WhisperASREngine : NSObject <ASREngine>

- (nullable instancetype)initWithModelURL:(NSURL *)modelURL
                                  modelID:(NSString *)modelID
                      enableLivePreviews:(BOOL)enableLivePreviews
                                    error:(NSError * _Nullable * _Nullable)error;

@end

NS_ASSUME_NONNULL_END
