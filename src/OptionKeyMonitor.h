#import <Foundation/Foundation.h>
#import "AppSettings.h"
#import "OptionKeyStateMachine.h"

NS_ASSUME_NONNULL_BEGIN

@interface OptionKeyMonitor : NSObject

@property (nonatomic, assign) OptionKeyChoice optionKeyChoice;
@property (nonatomic, assign) BOOL doubleTapLockEnabled;
@property (nonatomic, assign, readonly) BOOL isActive;
@property (nonatomic, assign, readonly) BOOL hasFullTap;
@property (nonatomic, copy, nullable) void (^onAction)(OptionPTTAction action);

- (instancetype)initWithChoice:(OptionKeyChoice)choice;
- (BOOL)start;
- (void)stop;

@end

NS_ASSUME_NONNULL_END
