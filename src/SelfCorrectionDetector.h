#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface SelfCorrectionDetector : NSObject

+ (NSString *)applySelfCorrectionsToText:(NSString *)text;

@end

NS_ASSUME_NONNULL_END
