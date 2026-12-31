#import "OptionKeyMonitor.h"
#import "AppLogger.h"
#import <AppKit/AppKit.h>
#import <CoreGraphics/CoreGraphics.h>

@interface OptionKeyMonitor ()
- (void)handleCGEventType:(CGEventType)type event:(CGEventRef)event;
@end

static CGEventRef OptionEventTapCallback(CGEventTapProxy proxy, CGEventType type, CGEventRef event, void *refcon) {
    if (refcon) {
        OptionKeyMonitor *monitor = (__bridge OptionKeyMonitor *)refcon;
        [monitor handleCGEventType:type event:event];
    }
    return event;
}

@implementation OptionKeyMonitor {
    CFMachPortRef _eventTap;
    CFRunLoopSourceRef _runLoopSource;
    id _globalMonitor;
    id _localMonitor;
    OptionKeyStateMachine *_stateMachine;
    NSLock *_lock;
}

- (instancetype)init {
    return [self initWithChoice:OptionKeyChoiceEither];
}

- (instancetype)initWithChoice:(OptionKeyChoice)choice {
    self = [super init];
    if (self) {
        _stateMachine = [[OptionKeyStateMachine alloc] initWithChoice:choice minimumHoldDuration:0.18];
        _lock = [[NSLock alloc] init];
    }
    return self;
}

- (void)dealloc {
    [self stop];
}

- (BOOL)hasFullTap {
    [_lock lock];
    BOOL active = (_eventTap != NULL);
    [_lock unlock];
    return active;
}

- (BOOL)isActive {
    [_lock lock];
    BOOL active = (_eventTap != NULL) || (_globalMonitor != nil);
    [_lock unlock];
    return active;
}

- (OptionKeyChoice)optionKeyChoice {
    [_lock lock];
    OptionKeyChoice c = _stateMachine.choice;
    [_lock unlock];
    return c;
}

- (void)setOptionKeyChoice:(OptionKeyChoice)optionKeyChoice {
    [_lock lock];
    _stateMachine.choice = optionKeyChoice;
    [_stateMachine reset];
    [_lock unlock];
}

- (BOOL)doubleTapLockEnabled {
    [_lock lock];
    BOOL enabled = _stateMachine.doubleTapEnabled;
    [_lock unlock];
    return enabled;
}

- (void)setDoubleTapLockEnabled:(BOOL)doubleTapLockEnabled {
    [_lock lock];
    _stateMachine.doubleTapEnabled = doubleTapLockEnabled;
    [_lock unlock];
}

- (BOOL)start {
    [self stop];

    CGEventMask mask = CGEventMaskBit(kCGEventFlagsChanged) | CGEventMaskBit(kCGEventKeyDown);
    CFMachPortRef tap = CGEventTapCreate(
        kCGSessionEventTap,
        kCGHeadInsertEventTap,
        kCGEventTapOptionListenOnly,
        mask,
        OptionEventTapCallback,
        (__bridge void *)self
    );

    if (tap) {
        CFRunLoopSourceRef source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0);
        CFRunLoopAddSource(CFRunLoopGetMain(), source, kCFRunLoopCommonModes);
        CGEventTapEnable(tap, true);

        [_lock lock];
        _eventTap = tap;
        _runLoopSource = source;
        [_lock unlock];
        TinyLog(@"OptionKeyMonitor started via CGEventTap");
        return YES;
    }

    // Fallback when Accessibility/Input Monitoring is not yet granted:
    // NSEvent global monitor for flagsChanged still detects Option press/release!
    __weak typeof(self) weakSelf = self;
    NSEventMask nsMask = NSEventMaskFlagsChanged | NSEventMaskKeyDown;
    id globalMon = [NSEvent addGlobalMonitorForEventsMatchingMask:nsMask handler:^(NSEvent * _Nonnull event) {
        [weakSelf handleNSEvent:event];
    }];
    id localMon = [NSEvent addLocalMonitorForEventsMatchingMask:nsMask handler:^NSEvent * _Nullable(NSEvent * _Nonnull event) {
        [weakSelf handleNSEvent:event];
        return event;
    }];

    [_lock lock];
    _globalMonitor = globalMon;
    _localMonitor = localMon;
    [_lock unlock];
    TinyLog(@"OptionKeyMonitor started via NSEvent fallback (global=%d)", globalMon != nil);
    return (globalMon != nil);
}

- (void)stop {
    [_lock lock];
    CFMachPortRef tap = _eventTap;
    CFRunLoopSourceRef source = _runLoopSource;
    id globalMon = _globalMonitor;
    id localMon = _localMonitor;
    _eventTap = NULL;
    _runLoopSource = NULL;
    _globalMonitor = nil;
    _localMonitor = nil;
    [_stateMachine reset];
    [_lock unlock];

    if (tap) {
        CGEventTapEnable(tap, false);
    }
    if (source) {
        CFRunLoopRemoveSource(CFRunLoopGetMain(), source, kCFRunLoopCommonModes);
        CFRelease(source);
    }
    if (tap) {
        CFMachPortInvalidate(tap);
        CFRelease(tap);
    }
    if (globalMon) {
        [NSEvent removeMonitor:globalMon];
    }
    if (localMon) {
        [NSEvent removeMonitor:localMon];
    }
}

- (void)handleNSEvent:(NSEvent *)event {
    OptionPTTAction action = OptionPTTActionNone;
    NSTimeInterval now = [[NSProcessInfo processInfo] systemUptime];

    [_lock lock];
    if (event.type == NSEventTypeFlagsChanged) {
        ModifierSnapshot mods = [OptionKeyMonitor snapshotFromNSEventFlags:event.modifierFlags];
        action = [_stateMachine handleFlagsChangedWithKeyCode:event.keyCode modifiers:mods timestamp:now];
    } else if (event.type == NSEventTypeKeyDown) {
        action = [_stateMachine handleKeyDownWithKeyCode:event.keyCode];
    }
    [_lock unlock];

    if (action != OptionPTTActionNone && self.onAction) {
        void (^cb)(OptionPTTAction) = self.onAction;
        dispatch_async(dispatch_get_main_queue(), ^{
            cb(action);
        });
    }
}

- (void)handleCGEventType:(CGEventType)type event:(CGEventRef)event {
    if (type == kCGEventTapDisabledByTimeout || type == kCGEventTapDisabledByUserInput) {
        [_lock lock];
        CFMachPortRef tap = _eventTap;
        [_lock unlock];
        if (tap) {
            CGEventTapEnable(tap, true);
        }
        return;
    }

    OptionPTTAction action = OptionPTTActionNone;
    NSTimeInterval now = [[NSProcessInfo processInfo] systemUptime];

    [_lock lock];
    if (type == kCGEventFlagsChanged) {
        uint16_t keyCode = (uint16_t)CGEventGetIntegerValueField(event, kCGKeyboardEventKeycode);
        ModifierSnapshot mods = [OptionKeyMonitor snapshotFromFlags:CGEventGetFlags(event)];
        action = [_stateMachine handleFlagsChangedWithKeyCode:keyCode modifiers:mods timestamp:now];
    } else if (type == kCGEventKeyDown) {
        uint16_t keyCode = (uint16_t)CGEventGetIntegerValueField(event, kCGKeyboardEventKeycode);
        action = [_stateMachine handleKeyDownWithKeyCode:keyCode];
    }
    [_lock unlock];

    if (action != OptionPTTActionNone && self.onAction) {
        void (^cb)(OptionPTTAction) = self.onAction;
        dispatch_async(dispatch_get_main_queue(), ^{
            cb(action);
        });
    }
}

+ (ModifierSnapshot)snapshotFromFlags:(CGEventFlags)flags {
    ModifierSnapshot mods = ModifierSnapshotNone;
    if (flags & kCGEventFlagMaskAlternate) mods |= ModifierSnapshotOption;
    if (flags & kCGEventFlagMaskCommand) mods |= ModifierSnapshotCommand;
    if (flags & kCGEventFlagMaskControl) mods |= ModifierSnapshotControl;
    if (flags & kCGEventFlagMaskShift) mods |= ModifierSnapshotShift;
    if (flags & kCGEventFlagMaskSecondaryFn) mods |= ModifierSnapshotFunction;
    return mods;
}

+ (ModifierSnapshot)snapshotFromNSEventFlags:(NSEventModifierFlags)flags {
    ModifierSnapshot mods = ModifierSnapshotNone;
    if (flags & NSEventModifierFlagOption) mods |= ModifierSnapshotOption;
    if (flags & NSEventModifierFlagCommand) mods |= ModifierSnapshotCommand;
    if (flags & NSEventModifierFlagControl) mods |= ModifierSnapshotControl;
    if (flags & NSEventModifierFlagShift) mods |= ModifierSnapshotShift;
    if (flags & NSEventModifierFlagFunction) mods |= ModifierSnapshotFunction;
    return mods;
}

@end
