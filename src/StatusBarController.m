#import "StatusBarController.h"
#import <AVFoundation/AVFoundation.h>

@interface StatusBarController () <NSMenuDelegate>
@end

@implementation StatusBarController {
    NSStatusItem *_statusItem;
    AppSettings *_settings;

    NSMenuItem *_statusMenuItem;
    NSMenuItem *_permissionMenuItem;
    NSMenuItem *_lastTranscriptItem;
    NSMenuItem *_micSubmenuItem;
    NSMenu *_micMenu;
    NSMenuItem *_hudToggleItem;
    NSMenuItem *_soundToggleItem;

    NSMutableDictionary<NSNumber *, NSMenuItem *> *_optionItems;
    NSMutableDictionary<NSNumber *, NSMenuItem *> *_insertModeItems;
    NSString *_lastTranscript;
}

- (instancetype)initWithSettings:(AppSettings *)settings {
    self = [super init];
    if (self) {
        _settings = settings;
        _statusItem = [[NSStatusBar systemStatusBar] statusItemWithLength:NSVariableStatusItemLength];
        _optionItems = [NSMutableDictionary dictionary];
        _insertModeItems = [NSMutableDictionary dictionary];
        _lastTranscript = @"";
        [self configureMenu];
        [self setStatusIconRecording:NO ready:NO];
    }
    return self;
}

- (void)setStatusText:(NSString *)text ready:(BOOL)ready recording:(BOOL)recording {
    _statusMenuItem.title = text;
    [self setStatusIconRecording:recording ready:ready];
}

- (void)setPermissionsGranted:(BOOL)granted {
    _permissionMenuItem.hidden = granted;
}

- (void)setLastTranscript:(NSString *)text {
    _lastTranscript = [text copy];
    NSString *preview = text.length > 36 ? [[text substringToIndex:36] stringByAppendingString:@"…"] : text;
    _lastTranscriptItem.title = [NSString stringWithFormat:@"Copy Last: \"%@\"", preview];
    _lastTranscriptItem.enabled = (text.length > 0);
}

- (void)configureMenu {
    NSMenu *menu = [[NSMenu alloc] init];

    _statusMenuItem = [[NSMenuItem alloc] initWithTitle:@"Status: Initializing…" action:nil keyEquivalent:@""];
    _statusMenuItem.enabled = NO;
    [menu addItem:_statusMenuItem];

    _permissionMenuItem = [[NSMenuItem alloc] initWithTitle:@"Grant Permissions…" action:@selector(requestPermissions) keyEquivalent:@""];
    _permissionMenuItem.target = self;
    [menu addItem:_permissionMenuItem];

    _lastTranscriptItem = [[NSMenuItem alloc] initWithTitle:@"Last: (none)" action:@selector(copyLastTranscript) keyEquivalent:@""];
    _lastTranscriptItem.target = self;
    _lastTranscriptItem.enabled = NO;
    [menu addItem:_lastTranscriptItem];

    [menu addItem:[NSMenuItem separatorItem]];

    NSMenuItem *settingsItem = [[NSMenuItem alloc] initWithTitle:@"Settings…" action:@selector(openSettings) keyEquivalent:@","];
    settingsItem.target = self;
    [menu addItem:settingsItem];

    [menu addItem:[NSMenuItem separatorItem]];

    NSMenuItem *pttHeader = [[NSMenuItem alloc] initWithTitle:@"Push-to-Talk Key" action:nil keyEquivalent:@""];
    pttHeader.enabled = NO;
    [menu addItem:pttHeader];

    OptionKeyChoice choices[] = {OptionKeyChoiceEither, OptionKeyChoiceRightOnly, OptionKeyChoiceLeftOnly};
    for (size_t i = 0; i < 3; i++) {
        OptionKeyChoice c = choices[i];
        NSString *title = [@"  " stringByAppendingString:[AppSettings displayNameForOptionKeyChoice:c]];
        NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:title action:@selector(selectOptionKey:) keyEquivalent:@""];
        item.target = self;
        item.tag = c;
        _optionItems[@(c)] = item;
        [menu addItem:item];
    }

    [menu addItem:[NSMenuItem separatorItem]];

    NSMenuItem *insertHeader = [[NSMenuItem alloc] initWithTitle:@"Text Insertion" action:nil keyEquivalent:@""];
    insertHeader.enabled = NO;
    [menu addItem:insertHeader];

    TextInsertMode modes[] = {TextInsertModeDirectTyping, TextInsertModeClipboardPaste};
    for (size_t i = 0; i < 2; i++) {
        TextInsertMode m = modes[i];
        NSString *title = [@"  " stringByAppendingString:[AppSettings displayNameForTextInsertMode:m]];
        NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:title action:@selector(selectInsertMode:) keyEquivalent:@""];
        item.target = self;
        item.tag = m;
        _insertModeItems[@(m)] = item;
        [menu addItem:item];
    }

    [menu addItem:[NSMenuItem separatorItem]];

    _hudToggleItem = [[NSMenuItem alloc] initWithTitle:@"Show Floating Pill" action:@selector(toggleHUD) keyEquivalent:@""];
    _hudToggleItem.target = self;
    [menu addItem:_hudToggleItem];

    _soundToggleItem = [[NSMenuItem alloc] initWithTitle:@"Play Feedback Sounds" action:@selector(toggleSounds) keyEquivalent:@""];
    _soundToggleItem.target = self;
    [menu addItem:_soundToggleItem];

    _micMenu = [[NSMenu alloc] init];
    _micMenu.delegate = self;
    _micSubmenuItem = [[NSMenuItem alloc] initWithTitle:@"Microphone" action:nil keyEquivalent:@""];
    _micSubmenuItem.submenu = _micMenu;
    [menu addItem:_micSubmenuItem];

    NSMenuItem *retryItem = [[NSMenuItem alloc] initWithTitle:@"Reload / Check Models" action:@selector(retryModels) keyEquivalent:@""];
    retryItem.target = self;
    [menu addItem:retryItem];

    [menu addItem:[NSMenuItem separatorItem]];

    NSMenuItem *quitItem = [[NSMenuItem alloc] initWithTitle:@"Quit Speaky" action:@selector(quitApp) keyEquivalent:@"q"];
    quitItem.target = self;
    [menu addItem:quitItem];

    _statusItem.menu = menu;
    [self syncCheckmarks];
}

- (void)syncSettingsUI {
    [self syncCheckmarks];
}

- (void)syncCheckmarks {
    OptionKeyChoice currentChoice = _settings.optionKeyChoice;
    for (NSNumber *key in _optionItems) {
        _optionItems[key].state = (key.integerValue == currentChoice) ? NSControlStateValueOn : NSControlStateValueOff;
    }
    TextInsertMode currentMode = _settings.textInsertMode;
    for (NSNumber *key in _insertModeItems) {
        _insertModeItems[key].state = (key.integerValue == currentMode) ? NSControlStateValueOn : NSControlStateValueOff;
    }
    _hudToggleItem.state = _settings.showFloatingHUD ? NSControlStateValueOn : NSControlStateValueOff;
    _soundToggleItem.state = _settings.playFeedbackSounds ? NSControlStateValueOn : NSControlStateValueOff;
}

- (void)setStatusIconRecording:(BOOL)recording ready:(BOOL)ready {
    NSStatusBarButton *button = _statusItem.button;
    if (!button) return;
    NSString *symbolName = recording ? @"waveform.circle.fill" : (ready ? @"mic.fill" : @"mic.slash");
    NSImage *image = [NSImage imageWithSystemSymbolName:symbolName accessibilityDescription:@"Speaky"];
    if (image) {
        image.template = !recording;
        button.image = image;
        button.contentTintColor = recording ? [NSColor systemRedColor] : nil;
    } else {
        button.title = recording ? @"●" : @"⌥";
    }
}

- (void)selectOptionKey:(NSMenuItem *)sender {
    _settings.optionKeyChoice = (OptionKeyChoice)sender.tag;
    [self syncCheckmarks];
    if (self.onSettingsChanged) self.onSettingsChanged();
}

- (void)selectInsertMode:(NSMenuItem *)sender {
    _settings.textInsertMode = (TextInsertMode)sender.tag;
    [self syncCheckmarks];
    if (self.onSettingsChanged) self.onSettingsChanged();
}

- (void)toggleHUD {
    _settings.showFloatingHUD = !_settings.showFloatingHUD;
    [self syncCheckmarks];
    if (self.onSettingsChanged) self.onSettingsChanged();
}

- (void)toggleSounds {
    _settings.playFeedbackSounds = !_settings.playFeedbackSounds;
    [self syncCheckmarks];
    if (self.onSettingsChanged) self.onSettingsChanged();
}

- (void)requestPermissions {
    if (self.onRequestPermissions) self.onRequestPermissions();
}

- (void)retryModels {
    if (self.onRetryModelDownload) self.onRetryModelDownload();
}

- (void)copyLastTranscript {
    if (_lastTranscript.length == 0) return;
    NSPasteboard *pb = [NSPasteboard generalPasteboard];
    [pb clearContents];
    [pb setString:_lastTranscript forType:NSPasteboardTypeString];
}

- (void)menuNeedsUpdate:(NSMenu *)menu {
    if (menu != _micMenu) return;
    [_micMenu removeAllItems];

    NSString *currentUID = _settings.preferredInputDeviceUID;
    NSMenuItem *defaultItem = [[NSMenuItem alloc] initWithTitle:@"System Default" action:@selector(selectMicrophone:) keyEquivalent:@""];
    defaultItem.target = self;
    defaultItem.representedObject = @"";
    defaultItem.state = (currentUID == nil) ? NSControlStateValueOn : NSControlStateValueOff;
    [_micMenu addItem:defaultItem];
    [_micMenu addItem:[NSMenuItem separatorItem]];

    NSArray<AVCaptureDeviceType> *types;
    if (@available(macOS 14.0, *)) {
        types = @[AVCaptureDeviceTypeMicrophone];
    } else {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
        types = @[AVCaptureDeviceTypeBuiltInMicrophone, AVCaptureDeviceTypeExternalUnknown];
#pragma clang diagnostic pop
    }
    AVCaptureDeviceDiscoverySession *session = [AVCaptureDeviceDiscoverySession
        discoverySessionWithDeviceTypes:types
                              mediaType:AVMediaTypeAudio
                               position:AVCaptureDevicePositionUnspecified];
    for (AVCaptureDevice *dev in session.devices) {
        NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:dev.localizedName action:@selector(selectMicrophone:) keyEquivalent:@""];
        item.target = self;
        item.representedObject = dev.uniqueID;
        item.state = ([dev.uniqueID isEqualToString:currentUID]) ? NSControlStateValueOn : NSControlStateValueOff;
        [_micMenu addItem:item];
    }
}

- (void)selectMicrophone:(NSMenuItem *)sender {
    NSString *uid = [sender.representedObject isKindOfClass:[NSString class]] ? (NSString *)sender.representedObject : @"";
    _settings.preferredInputDeviceUID = uid.length > 0 ? uid : nil;
    if (self.onSettingsChanged) self.onSettingsChanged();
}

- (void)openSettings {
    if (self.onOpenSettings) self.onOpenSettings();
}

- (void)quitApp {
    [NSApp terminate:nil];
}

@end
