#import <Foundation/Foundation.h>
#import "ASREngine.h"

NS_ASSUME_NONNULL_BEGIN

@interface MoonshineASREngine : NSObject <ASREngine>

- (nullable instancetype)initWithModelDirectoryURL:(NSURL *)modelDirectoryURL
                                           modelID:(NSString *)modelID
                                             error:(NSError * _Nullable * _Nullable)error;

@end

NS_ASSUME_NONNULL_END
