#import "OptionKeyStateMachine.h"

@implementation OptionKeyStateMachine {
    uint16_t _activeKeyCode;
    NSTimeInterval _startedAt;
}

- (instancetype)init {
    return [self initWithChoice:OptionKeyChoiceEither minimumHoldDuration:0.18];
}

- (instancetype)initWithChoice:(OptionKeyChoice)choice minimumHoldDuration:(NSTimeInterval)minimumHoldDuration {
    self = [super init];
    if (self) {
        _choice = choice;
        _minimumHoldDuration = minimumHoldDuration;
        _state = OptionPTTStateIdle;
    }
    return self;
}

- (OptionPTTAction)handleFlagsChangedWithKeyCode:(uint16_t)keyCode
                                       modifiers:(ModifierSnapshot)modifiers
                                       timestamp:(NSTimeInterval)timestamp {
    BOOL isOptionDown = (modifiers & ModifierSnapshotOption) != 0;
    BOOL hasOtherModifiers = (modifiers & (ModifierSnapshotCommand | ModifierSnapshotControl | ModifierSnapshotShift | ModifierSnapshotFunction)) != 0;

    switch (_state) {
        case OptionPTTStateIdle: {
            if (!isOptionDown || hasOtherModifiers || ![self matchesChoice:keyCode]) {
                return OptionPTTActionNone;
            }
            _state = OptionPTTStateRecording;
            _activeKeyCode = keyCode;
            _startedAt = timestamp;
            return OptionPTTActionStartRecording;
        }
        case OptionPTTStateRecording: {
            if (hasOtherModifiers) {
                _state = OptionPTTStateSuppressedUntilRelease;
                return OptionPTTActionCancelRecording;
            }
            if (!isOptionDown || keyCode == _activeKeyCode) {
                _state = OptionPTTStateIdle;
                if ((timestamp - _startedAt) < _minimumHoldDuration) {
                    return OptionPTTActionCancelRecording;
                }
                return OptionPTTActionStopRecording;
            }
            return OptionPTTActionNone;
        }
        case OptionPTTStateSuppressedUntilRelease: {
            if (!isOptionDown) {
                _state = OptionPTTStateIdle;
            }
            return OptionPTTActionNone;
        }
    }
}

- (OptionPTTAction)handleKeyDown {
    if (_state == OptionPTTStateRecording) {
        _state = OptionPTTStateSuppressedUntilRelease;
        return OptionPTTActionCancelRecording;
    }
    return OptionPTTActionNone;
}

- (void)reset {
    _state = OptionPTTStateIdle;
    _activeKeyCode = 0;
    _startedAt = 0;
}

- (BOOL)matchesChoice:(uint16_t)keyCode {
    switch (_choice) {
        case OptionKeyChoiceEither:
            return keyCode == kMacKeyCodeLeftOption || keyCode == kMacKeyCodeRightOption;
        case OptionKeyChoiceRightOnly:
            return keyCode == kMacKeyCodeRightOption;
        case OptionKeyChoiceLeftOnly:
            return keyCode == kMacKeyCodeLeftOption;
    }
}

@end
