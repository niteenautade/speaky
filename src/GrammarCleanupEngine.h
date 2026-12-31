#import <Foundation/Foundation.h>
#import "AppSettings.h"
#import "ModelStore.h"

NS_ASSUME_NONNULL_BEGIN

@interface GrammarCleanupEngine : NSObject

+ (NSString *)cleanupWithHarper:(NSString *)text;

- (void)preloadT5IfAvailableWithModelStore:(ModelStore *)modelStore;
- (void)unloadT5Model;

- (NSString *)cleanupSync:(NSString *)text
                     mode:(GrammarCleanupMode)mode
               modelStore:(nullable ModelStore *)modelStore
                elapsedMs:(double * _Nullable)elapsedMs;

- (void)cleanupText:(NSString *)text
               mode:(GrammarCleanupMode)mode
         modelStore:(nullable ModelStore *)modelStore
         completion:(void (^)(NSString *cleanedText, double elapsedMs))completion;

@end

NS_ASSUME_NONNULL_END
