#import <Foundation/Foundation.h>
#import "AppSettings.h"

NS_ASSUME_NONNULL_BEGIN

static const uint16_t kMacKeyCodeLeftOption = 58;
static const uint16_t kMacKeyCodeRightOption = 61;
static const uint16_t kMacKeyCodeEscape = 53;

typedef NS_OPTIONS(NSUInteger, ModifierSnapshot) {
    ModifierSnapshotNone     = 0,
    ModifierSnapshotOption   = 1 << 0,
    ModifierSnapshotCommand  = 1 << 1,
    ModifierSnapshotControl  = 1 << 2,
    ModifierSnapshotShift    = 1 << 3,
    ModifierSnapshotFunction = 1 << 4,
};

typedef NS_ENUM(NSInteger, OptionPTTAction) {
    OptionPTTActionNone = 0,
    OptionPTTActionStartRecording,
    OptionPTTActionStartLockedRecording,
    OptionPTTActionStopRecording,
    OptionPTTActionCancelRecording,
};

typedef NS_ENUM(NSInteger, OptionPTTState) {
    OptionPTTStateIdle = 0,
    OptionPTTStateRecording,
    OptionPTTStateLockedPendingRelease,
    OptionPTTStateLocked,
    OptionPTTStateSuppressedUntilRelease,
};

@interface OptionKeyStateMachine : NSObject

@property (nonatomic, assign) OptionKeyChoice choice;
@property (nonatomic, assign) BOOL doubleTapEnabled;
@property (nonatomic, assign) NSTimeInterval minimumHoldDuration;
@property (nonatomic, assign) NSTimeInterval doubleTapMaxInterval;
@property (nonatomic, assign, readonly) OptionPTTState state;

- (instancetype)initWithChoice:(OptionKeyChoice)choice minimumHoldDuration:(NSTimeInterval)minimumHoldDuration;
- (OptionPTTAction)handleFlagsChangedWithKeyCode:(uint16_t)keyCode
                                       modifiers:(ModifierSnapshot)modifiers
                                       timestamp:(NSTimeInterval)timestamp;
- (OptionPTTAction)handleKeyDown;
- (OptionPTTAction)handleKeyDownWithKeyCode:(uint16_t)keyCode;
- (void)reset;

@end

NS_ASSUME_NONNULL_END
