#import "OptionKeyStateMachine.h"

@implementation OptionKeyStateMachine {
    uint16_t _activeKeyCode;
    NSTimeInterval _startedAt;
    NSTimeInterval _lastQuickTapReleaseAt;
    uint16_t _lastQuickTapKeyCode;
}

- (instancetype)init {
    return [self initWithChoice:OptionKeyChoiceEither minimumHoldDuration:0.18];
}

- (instancetype)initWithChoice:(OptionKeyChoice)choice minimumHoldDuration:(NSTimeInterval)minimumHoldDuration {
    self = [super init];
    if (self) {
        _choice = choice;
        _doubleTapEnabled = YES;
        _minimumHoldDuration = minimumHoldDuration;
        _doubleTapMaxInterval = 0.35;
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
            BOOL isDoubleTap = _doubleTapEnabled &&
                _lastQuickTapReleaseAt > 0.0 &&
                (timestamp - _lastQuickTapReleaseAt) <= _doubleTapMaxInterval &&
                (_choice != OptionKeyChoiceEither || keyCode == _lastQuickTapKeyCode);
            _lastQuickTapReleaseAt = 0.0;
            _lastQuickTapKeyCode = 0;
            _activeKeyCode = keyCode;
            _startedAt = timestamp;
            if (isDoubleTap) {
                _state = OptionPTTStateLockedPendingRelease;
                return OptionPTTActionStartLockedRecording;
            }
            _state = OptionPTTStateRecording;
            return OptionPTTActionStartRecording;
        }
        case OptionPTTStateRecording: {
            if (hasOtherModifiers) {
                _lastQuickTapReleaseAt = 0.0;
                _lastQuickTapKeyCode = 0;
                _state = OptionPTTStateSuppressedUntilRelease;
                return OptionPTTActionCancelRecording;
            }
            if (!isOptionDown || keyCode == _activeKeyCode) {
                _state = OptionPTTStateIdle;
                if ((timestamp - _startedAt) < _minimumHoldDuration) {
                    _lastQuickTapReleaseAt = timestamp;
                    _lastQuickTapKeyCode = _activeKeyCode;
                    return OptionPTTActionCancelRecording;
                }
                _lastQuickTapReleaseAt = 0.0;
                _lastQuickTapKeyCode = 0;
                return OptionPTTActionStopRecording;
            }
            return OptionPTTActionNone;
        }
        case OptionPTTStateLockedPendingRelease: {
            if (hasOtherModifiers) {
                _state = OptionPTTStateSuppressedUntilRelease;
                return OptionPTTActionCancelRecording;
            }
            if (!isOptionDown || keyCode == _activeKeyCode) {
                _state = OptionPTTStateLocked;
            }
            return OptionPTTActionNone;
        }
        case OptionPTTStateLocked: {
            if (!hasOtherModifiers && isOptionDown && [self matchesChoice:keyCode]) {
                _state = OptionPTTStateSuppressedUntilRelease;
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
    return [self handleKeyDownWithKeyCode:0];
}

- (OptionPTTAction)handleKeyDownWithKeyCode:(uint16_t)keyCode {
    if (_state == OptionPTTStateRecording) {
        _lastQuickTapReleaseAt = 0.0;
        _lastQuickTapKeyCode = 0;
        _state = OptionPTTStateSuppressedUntilRelease;
        return OptionPTTActionCancelRecording;
    }
    if (_state == OptionPTTStateLockedPendingRelease && keyCode == kMacKeyCodeEscape) {
        _state = OptionPTTStateSuppressedUntilRelease;
        return OptionPTTActionCancelRecording;
    }
    if (_state == OptionPTTStateLocked && keyCode == kMacKeyCodeEscape) {
        _state = OptionPTTStateIdle;
        return OptionPTTActionCancelRecording;
    }
    return OptionPTTActionNone;
}

- (void)reset {
    _state = OptionPTTStateIdle;
    _activeKeyCode = 0;
    _startedAt = 0;
    _lastQuickTapReleaseAt = 0;
    _lastQuickTapKeyCode = 0;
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
