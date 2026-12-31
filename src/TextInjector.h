#import <Foundation/Foundation.h>
#import "AppSettings.h"

NS_ASSUME_NONNULL_BEGIN

@interface TextInjector : NSObject

+ (void)insertText:(NSString *)text mode:(TextInsertMode)mode;

@end

NS_ASSUME_NONNULL_END
