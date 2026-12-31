#import <Foundation/Foundation.h>
#import "ASREngine.h"
#import "ModelStore.h"

NS_ASSUME_NONNULL_BEGIN

@interface TinyASREngine : NSObject <ASREngine>

+ (uint32_t)libraryVersion;
+ (uint32_t)recommendedThreadCount;

- (nullable instancetype)initWithModelFiles:(ModelFiles *)files
                                    modelID:(NSString *)modelID
                                      error:(NSError * _Nullable * _Nullable)error;
- (nullable instancetype)initWithModelFiles:(ModelFiles *)files
                                      error:(NSError * _Nullable * _Nullable)error;

@end

NS_ASSUME_NONNULL_END
