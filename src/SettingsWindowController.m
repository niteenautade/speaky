#import "SettingsWindowController.h"
#import "AppLogger.h"
#import "ModelCatalog.h"
#import "TranscriptHistoryStore.h"
#import "SettingsTheme.h"
#import "SettingsControls.h"
#import <AVFoundation/AVFoundation.h>
#import <ServiceManagement/ServiceManagement.h>

@interface SpeakyFlippedView : NSView
@end

@implementation SpeakyFlippedView
- (BOOL)isFlipped {
    return YES;
}
@end

@interface SettingsSidebarScrollView : NSScrollView
@end

@implementation SettingsSidebarScrollView

- (void)fitDocumentViewToClip {
    NSView *document = self.documentView;
    if (!document) return;
    NSRect documentFrame = document.frame;
    CGFloat width = NSWidth(self.contentView.bounds);
    CGFloat height = NSHeight(self.contentView.bounds);
    if (fabs(NSWidth(documentFrame) - width) > 0.5 || fabs(NSHeight(documentFrame) - height) > 0.5) {
        documentFrame.size = NSMakeSize(width, height);
        document.frame = documentFrame;
    }
}

- (void)layout {
    [super layout];
    [self fitDocumentViewToClip];
}

- (void)tile {
    [super tile];
    [self fitDocumentViewToClip];
}

@end

@interface SettingsWindowController () <NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate, AVAudioPlayerDelegate>
@end

@implementation SettingsWindowController {
    AppSettings *_settings;
    ModelStore *_modelStore;
    TranscriptHistoryStore *_historyStore;
    NSArray<ASRModelDescriptor *> *_allModels;
    NSArray<ASRModelDescriptor *> *_filteredModels;

    SettingsSidebarBackgroundView *_sidebarView;
    NSTableView *_sidebarTable;
    NSInteger _selectedSidebarRow;
    NSView *_contentContainer;
    NSArray<NSView *> *_paneViews;

    // General tab
    SettingsPopupButton *_optionKeyPopup;
    NSButton *_doubleTapLockCheckbox;
    SettingsPopupButton *_micPopup;
    SettingsPopupButton *_micGainPopup;
    SettingsPopupButton *_insertModePopup;
    SettingsSegmentedControl *_beamControl;
    SettingsPopupButton *_grammarCleanupPopup;
    NSButton *_t5ActionButton;
    NSTextField *_t5StatusLabel;
    NSButton *_autoPunctuateCheckbox;
    NSButton *_autoCapitalizeCheckbox;
    NSButton *_smartFormattingCheckbox;
    NSButton *_nameCorrectionCheckbox;
    NSButton *_selfCorrectionCheckbox;
    NSButton *_removeFillerWordsCheckbox;
    NSButton *_hudCheckbox;
    NSButton *_soundCheckbox;
    NSButton *_loginItemCheckbox;
    NSView *_loginItemRow;

    NSTextField *_micStatusLabel;
    NSTextField *_axStatusLabel;
    NSTextField *_modelStatusLabel;
    NSView *_micStatusDot;
    NSView *_axStatusDot;
    NSView *_modelStatusDot;
    NSButton *_grantPermsButton;
    NSButton *_reloadModelsButton;

    // Models tab
    NSSearchField *_modelSearchField;
    SettingsPopupButton *_modelLanguagePopup;
    NSString *_modelLanguageFilter;
    NSString *_modelSortKey;      // @"size" | @"accuracy" | @"speed" | nil
    BOOL _modelSortAscending;
    NSTableView *_modelsTable;
    NSTextField *_modelsFooterLabel;
    NSButton *_benchmarkButton;

    // Dictionary tab
    NSTextField *_dictSpokenField;
    NSTextField *_dictReplaceField;
    NSTableView *_dictTable;
    NSArray<DictionaryEntry *> *_dictEntries;

    // History pane
    NSArray<TranscriptHistoryEntry *> *_historyEntries;
    NSTableView *_historyTable;
    NSTextField *_historyEmptyLabel;
    NSTextField *_historyCountLabel;
    NSTextField *_historyTimeLabel;
    NSTextField *_historyDeliveryLabel;
    NSTextField *_historyAudioLabel;
    SettingsSegmentedControl *_historyToggle;
    NSTextView *_historyTextView;
    NSButton *_historyPlayButton;
    NSButton *_historyDeleteButton;
    NSButton *_historyClearButton;
    AVAudioPlayer *_historyPlayer;
    TranscriptHistoryEntry *_historySelectedEntry;

    NSString *_activeModelID;
    NSString *_downloadingModelID;
    double _downloadFraction;
    NSString *_downloadStatus;
    BOOL _modelsLoaded;
    BOOL _micGranted;
    BOOL _axGranted;
    BOOL _benchmarkRunning;
    BOOL _t5Downloading;
    NSString *_t5StatusMessage;
}

- (instancetype)initWithSettings:(AppSettings *)settings
                      modelStore:(ModelStore *)modelStore
                    historyStore:(TranscriptHistoryStore *)historyStore {
    NSWindow *window = [[NSWindow alloc]
        initWithContentRect:NSMakeRect(0, 0, 840, 620)
                  styleMask:(NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable | NSWindowStyleMaskFullSizeContentView)
                    backing:NSBackingStoreBuffered
                      defer:NO];
    window.title = @"Speaky Settings";
    window.titleVisibility = NSWindowTitleHidden;
    window.titlebarAppearsTransparent = YES;
    window.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    window.backgroundColor = [SettingsTheme backgroundBottom];
    window.releasedWhenClosed = NO;
    window.contentMinSize = NSMakeSize(760, 560);
    window.movableByWindowBackground = YES;

    self = [super initWithWindow:window];
    if (self) {
        _settings = settings;
        _modelStore = modelStore;
        _historyStore = historyStore;
        _allModels = [ModelCatalog allModels];
        _filteredModels = _allModels;
        _modelLanguageFilter = @"en";
        _modelSortKey = nil;
        _modelSortAscending = YES;
        _dictEntries = settings.dictionaryEntries;
        _activeModelID = settings.selectedModelID;
        _selectedSidebarRow = -1;
        window.delegate = self;
        [self buildUI];
        [self syncFromSettings];
    }
    return self;
}

- (void)dealloc {
    [_historyPlayer stop];
    _historyPlayer.delegate = nil;
}

- (void)showAndFocus {
    [self populateMicrophones];
    [self syncFromSettings];
    _dictEntries = _settings.dictionaryEntries;
    [self applyModelFilter];
    [_dictTable reloadData];
    [self reloadHistory];
    if (!self.window.isVisible) {
        [self.window center];
    }
    [NSApp activateIgnoringOtherApps:YES];
    [self showWindow:nil];
    [self.window makeKeyAndOrderFront:nil];
}

- (void)windowWillClose:(NSNotification *)notification {
    [self stopHistoryPlayback];
}

- (void)refreshStateWithActiveModelID:(nullable NSString *)activeModelID
                         modelsLoaded:(BOOL)modelsLoaded
                        micPermission:(BOOL)micGranted
                         axPermission:(BOOL)axGranted {
    if (activeModelID.length > 0) {
        _activeModelID = [activeModelID copy];
    }
    _modelsLoaded = modelsLoaded;
    _micGranted = micGranted;
    _axGranted = axGranted;
    [self updateStatusLabels];
    [_modelsTable reloadData];
}

- (void)setDownloadProgress:(double)fraction status:(NSString *)status forModelID:(nullable NSString *)modelID {
    _downloadingModelID = [modelID copy];
    _downloadFraction = fraction;
    _downloadStatus = [status copy];
    if (modelID && status.length > 0) {
        int pct = (int)llround(fraction * 100.0);
        _modelsFooterLabel.stringValue = [NSString stringWithFormat:@"%@ (%d%%)", status, pct];
    } else if (!modelID && !_benchmarkRunning) {
        _modelsFooterLabel.stringValue = status.length > 0 ? status : @"";
    }
    [_modelsTable reloadData];
}

- (void)setT5GrammarProgress:(double)fraction status:(nullable NSString *)status downloading:(BOOL)downloading {
    _t5Downloading = downloading;
    if (downloading && status.length > 0) {
        int pct = (int)llround(fraction * 100.0);
        _t5StatusMessage = [NSString stringWithFormat:@"%@ (%d%%)", status, pct];
    } else {
        _t5StatusMessage = [status copy];
    }
    [self updateStatusLabels];
}

- (void)setBenchmarkStatus:(nullable NSString *)status running:(BOOL)running {
    _benchmarkRunning = running;
    _benchmarkButton.enabled = !running;
    _benchmarkButton.title = running ? @"Testing Speed…" : @"Test Active Model Speed";
    if (status.length > 0) {
        _modelsFooterLabel.stringValue = status;
    }
    [_modelsTable reloadData];
}

- (void)buildUI {
    NSView *oldContent = self.window.contentView;
    SettingsBackgroundView *background = [[SettingsBackgroundView alloc] initWithFrame:oldContent.bounds];
    background.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    self.window.contentView = background;
    NSView *content = background;

    _sidebarView = [[SettingsSidebarBackgroundView alloc] initWithFrame:NSZeroRect];
    _sidebarView.translatesAutoresizingMaskIntoConstraints = NO;
    [content addSubview:_sidebarView];

    NSImage *appIcon = [[NSBundle mainBundle] imageForResource:@"AppIcon"] ?: [NSApp applicationIconImage];
    NSImageView *iconView = [[NSImageView alloc] initWithFrame:NSZeroRect];
    iconView.image = appIcon;
    iconView.imageScaling = NSImageScaleProportionallyUpOrDown;
    iconView.translatesAutoresizingMaskIntoConstraints = NO;
    iconView.wantsLayer = YES;
    iconView.layer.cornerRadius = 9.0;
    iconView.layer.masksToBounds = YES;

    NSTextField *appNameLabel = [SettingsTheme labelWithString:@"Speaky"
                                                           font:[SettingsTheme fontOfSize:16.0 weight:NSFontWeightSemibold]
                                                          color:[SettingsTheme textPrimary]];

    NSString *version = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"1.0.0";
    NSTextField *versionLabel = [SettingsTheme labelWithString:[NSString stringWithFormat:@"v%@", version]
                                                          font:[SettingsTheme fontOfSize:10.5 weight:NSFontWeightMedium]
                                                         color:[SettingsTheme textMuted]];

    NSStackView *titleStack = [[NSStackView alloc] init];
    titleStack.orientation = NSUserInterfaceLayoutOrientationVertical;
    titleStack.alignment = NSLayoutAttributeLeading;
    titleStack.spacing = 1;
    titleStack.translatesAutoresizingMaskIntoConstraints = NO;
    [titleStack addArrangedSubview:appNameLabel];
    [titleStack addArrangedSubview:versionLabel];

    NSStackView *headerStack = [[NSStackView alloc] init];
    headerStack.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    headerStack.alignment = NSLayoutAttributeCenterY;
    headerStack.spacing = 10;
    headerStack.translatesAutoresizingMaskIntoConstraints = NO;
    [headerStack addArrangedSubview:iconView];
    [headerStack addArrangedSubview:titleStack];
    [_sidebarView addSubview:headerStack];

    _sidebarTable = [[NSTableView alloc] initWithFrame:NSZeroRect];
    _sidebarTable.style = NSTableViewStylePlain;
    _sidebarTable.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    _sidebarTable.dataSource = self;
    _sidebarTable.delegate = self;
    _sidebarTable.headerView = nil;
    _sidebarTable.rowHeight = 44.0;
    _sidebarTable.intercellSpacing = NSMakeSize(0, 2);
    _sidebarTable.allowsMultipleSelection = NO;
    _sidebarTable.allowsEmptySelection = NO;
    _sidebarTable.usesAlternatingRowBackgroundColors = NO;
    _sidebarTable.selectionHighlightStyle = NSTableViewSelectionHighlightStyleNone;
    _sidebarTable.backgroundColor = [NSColor clearColor];
    _sidebarTable.focusRingType = NSFocusRingTypeNone;
    _sidebarTable.columnAutoresizingStyle = NSTableViewUniformColumnAutoresizingStyle;
    NSTableColumn *sidebarColumn = [[NSTableColumn alloc] initWithIdentifier:@"sidebar"];
    sidebarColumn.resizingMask = NSTableColumnAutoresizingMask;
    sidebarColumn.width = 200;
    [_sidebarTable addTableColumn:sidebarColumn];

    SettingsSidebarScrollView *sidebarScroll = [[SettingsSidebarScrollView alloc] initWithFrame:NSZeroRect];
    sidebarScroll.documentView = _sidebarTable;
    sidebarScroll.automaticallyAdjustsContentInsets = NO;
    sidebarScroll.contentInsets = NSEdgeInsetsZero;
    sidebarScroll.drawsBackground = NO;
    sidebarScroll.hasVerticalScroller = YES;
    sidebarScroll.hasHorizontalScroller = NO;
    sidebarScroll.autohidesScrollers = YES;
    sidebarScroll.borderType = NSNoBorder;
    sidebarScroll.translatesAutoresizingMaskIntoConstraints = NO;
    [_sidebarView addSubview:sidebarScroll];

    _contentContainer = [[NSView alloc] initWithFrame:NSZeroRect];
    _contentContainer.translatesAutoresizingMaskIntoConstraints = NO;
    [content addSubview:_contentContainer];

    _paneViews = @[
        [self buildGeneralPane],
        [self buildModelsPane],
        [self buildDictionaryPane],
        [self buildHistoryPane],
    ];
    for (NSView *pane in _paneViews) {
        pane.translatesAutoresizingMaskIntoConstraints = NO;
        [_contentContainer addSubview:pane];
        [NSLayoutConstraint activateConstraints:@[
            [pane.leadingAnchor constraintEqualToAnchor:_contentContainer.leadingAnchor],
            [pane.trailingAnchor constraintEqualToAnchor:_contentContainer.trailingAnchor],
            [pane.topAnchor constraintEqualToAnchor:_contentContainer.topAnchor],
            [pane.bottomAnchor constraintEqualToAnchor:_contentContainer.bottomAnchor],
        ]];
        pane.hidden = YES;
    }

    [NSLayoutConstraint activateConstraints:@[
        [_sidebarView.leadingAnchor constraintEqualToAnchor:content.leadingAnchor],
        [_sidebarView.topAnchor constraintEqualToAnchor:content.topAnchor],
        [_sidebarView.bottomAnchor constraintEqualToAnchor:content.bottomAnchor],
        [_sidebarView.widthAnchor constraintEqualToConstant:200.0],

        [_contentContainer.leadingAnchor constraintEqualToAnchor:_sidebarView.trailingAnchor],
        [_contentContainer.trailingAnchor constraintEqualToAnchor:content.trailingAnchor],
        [_contentContainer.topAnchor constraintEqualToAnchor:content.topAnchor],
        [_contentContainer.bottomAnchor constraintEqualToAnchor:content.bottomAnchor],

        [iconView.widthAnchor constraintEqualToConstant:34.0],
        [iconView.heightAnchor constraintEqualToConstant:34.0],
        [headerStack.leadingAnchor constraintEqualToAnchor:_sidebarView.leadingAnchor constant:18.0],
        [headerStack.trailingAnchor constraintLessThanOrEqualToAnchor:_sidebarView.trailingAnchor constant:-12.0],
        [headerStack.topAnchor constraintEqualToAnchor:_sidebarView.topAnchor constant:52.0],

        [sidebarScroll.leadingAnchor constraintEqualToAnchor:_sidebarView.leadingAnchor],
        [sidebarScroll.trailingAnchor constraintEqualToAnchor:_sidebarView.trailingAnchor],
        [sidebarScroll.topAnchor constraintEqualToAnchor:headerStack.bottomAnchor constant:18.0],
        [sidebarScroll.bottomAnchor constraintEqualToAnchor:_sidebarView.bottomAnchor constant:-10.0],
    ]];

    [_sidebarTable reloadData];
    [self selectSidebarRow:0];
}

- (NSView *)buildGeneralPane {
    NSView *pane = [[NSView alloc] initWithFrame:NSZeroRect];
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSZeroRect];
    scroll.automaticallyAdjustsContentInsets = NO;
    scroll.contentInsets = NSEdgeInsetsZero;
    scroll.drawsBackground = NO;
    scroll.hasVerticalScroller = YES;
    scroll.autohidesScrollers = YES;
    scroll.borderType = NSNoBorder;
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [pane addSubview:scroll];

    SpeakyFlippedView *documentView = [[SpeakyFlippedView alloc] initWithFrame:NSZeroRect];
    documentView.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.documentView = documentView;

    [NSLayoutConstraint activateConstraints:@[
        [scroll.leadingAnchor constraintEqualToAnchor:pane.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:pane.trailingAnchor],
        [scroll.topAnchor constraintEqualToAnchor:pane.topAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:pane.bottomAnchor],

        [documentView.leadingAnchor constraintEqualToAnchor:scroll.contentView.leadingAnchor],
        [documentView.trailingAnchor constraintEqualToAnchor:scroll.contentView.trailingAnchor],
        [documentView.topAnchor constraintEqualToAnchor:scroll.contentView.topAnchor],
        [documentView.heightAnchor constraintGreaterThanOrEqualToAnchor:scroll.contentView.heightAnchor],
    ]];

    [self buildGeneralTabInView:documentView];
    return pane;
}

- (NSView *)buildModelsPane {
    NSView *pane = [[NSView alloc] initWithFrame:NSZeroRect];
    [self buildModelsTabInView:pane];
    return pane;
}

- (NSView *)buildDictionaryPane {
    NSView *pane = [[NSView alloc] initWithFrame:NSZeroRect];
    [self buildDictionaryTabInView:pane];
    return pane;
}

- (void)refreshSidebarSelectionAppearance {
    if (!_sidebarTable) return;
    for (NSInteger row = 0; row < (NSInteger)_sidebarTable.numberOfRows; row++) {
        NSView *view = [_sidebarTable viewAtColumn:0 row:row makeIfNecessary:NO];
        if (![view isKindOfClass:[SettingsSidebarItemView class]]) continue;
        SettingsSidebarItemView *cell = (SettingsSidebarItemView *)view;
        [cell configureWithTitle:[self sidebarTitleForRow:row]
                      symbolName:[self sidebarSymbolNameForRow:row]
                        selected:(row == _selectedSidebarRow)];
    }
}

- (void)selectSidebarRow:(NSInteger)row {
    if (row < 0 || row >= (NSInteger)_sidebarTable.numberOfRows) return;
    _selectedSidebarRow = row;
    if (_sidebarTable.selectedRow != row) {
        [_sidebarTable selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)row] byExtendingSelection:NO];
    }
    [self refreshSidebarSelectionAppearance];
    [self showSidebarPaneAtIndex:row];
}

- (void)showSidebarPaneAtIndex:(NSInteger)index {
    if (index < 0 || index >= (NSInteger)_paneViews.count) return;
    for (NSInteger i = 0; i < (NSInteger)_paneViews.count; i++) {
        _paneViews[(NSUInteger)i].hidden = (i != index);
    }
    if (index != 3) {
        [self stopHistoryPlayback];
    } else {
        [self reloadHistory];
    }
}

- (void)buildGeneralTabInView:(NSView *)container {
    NSStackView *root = [[NSStackView alloc] init];
    root.orientation = NSUserInterfaceLayoutOrientationVertical;
    root.alignment = NSLayoutAttributeLeading;
    root.spacing = 16;
    root.translatesAutoresizingMaskIntoConstraints = NO;
    [container addSubview:root];

    [NSLayoutConstraint activateConstraints:@[
        [root.leadingAnchor constraintEqualToAnchor:container.leadingAnchor constant:22.0],
        [root.trailingAnchor constraintEqualToAnchor:container.trailingAnchor constant:-22.0],
        [root.topAnchor constraintEqualToAnchor:container.topAnchor constant:22.0],
        [root.bottomAnchor constraintEqualToAnchor:container.bottomAnchor constant:-24.0],
    ]];

    NSView *pageHeader = [self pageHeaderWithTitle:@"General"
                                         subtitle:@"Audio, formatting, delivery, and system behavior."];
    [self addFullWidthView:pageHeader toStack:root];

    _optionKeyPopup = [[SettingsPopupButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    OptionKeyChoice choices[] = {OptionKeyChoiceEither, OptionKeyChoiceRightOnly, OptionKeyChoiceLeftOnly};
    for (size_t i = 0; i < 3; i++) {
        [_optionKeyPopup addItemWithTitle:[AppSettings displayNameForOptionKeyChoice:choices[i]]];
        _optionKeyPopup.lastItem.tag = choices[i];
    }
    _optionKeyPopup.target = self;
    _optionKeyPopup.action = @selector(optionKeyChanged:);

    _doubleTapLockCheckbox = [SettingsToggleSwitch toggleWithTarget:self action:@selector(doubleTapLockToggled:)];

    _micPopup = [[SettingsPopupButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    _micPopup.target = self;
    _micPopup.action = @selector(microphoneChanged:);
    [self populateMicrophones];

    _micGainPopup = [[SettingsPopupButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    MicGainMode gainModes[] = {MicGainModeAuto, MicGainModeHighBoost, MicGainModeOff};
    for (size_t i = 0; i < 3; i++) {
        [_micGainPopup addItemWithTitle:[AppSettings displayNameForMicGainMode:gainModes[i]]];
        _micGainPopup.lastItem.tag = gainModes[i];
    }
    _micGainPopup.target = self;
    _micGainPopup.action = @selector(micGainChanged:);

    SettingsCardView *audioCard = [self cardWithTitle:@"Audio & Trigger"
                                             subtitle:@"How Speaky listens and starts dictating."
                                               symbol:@"mic.fill"
                                         contentViews:@[
        [self rowWithTitle:@"Trigger Key"
                  subtitle:@"Choose which Option key starts dictation."
                   control:_optionKeyPopup
              controlWidth:236.0],
        [self rowWithTitle:@"Double-tap ⌥ to lock"
                  subtitle:@"Hands-free dictation until you press again."
                   control:_doubleTapLockCheckbox
              controlWidth:0.0],
        [self rowWithTitle:@"Microphone"
                  subtitle:@"The input device used for transcription."
                   control:_micPopup
              controlWidth:236.0],
        [self rowWithTitle:@"Mic Sensitivity"
                  subtitle:@"Automatic boost adapts to quiet speech."
                   control:_micGainPopup
              controlWidth:236.0],
    ]];
    [self addFullWidthView:audioCard toStack:root];

    _insertModePopup = [[SettingsPopupButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    TextInsertMode modes[] = {TextInsertModeDirectTyping, TextInsertModeClipboardPaste};
    for (size_t i = 0; i < 2; i++) {
        [_insertModePopup addItemWithTitle:[AppSettings displayNameForTextInsertMode:modes[i]]];
        _insertModePopup.lastItem.tag = modes[i];
    }
    _insertModePopup.target = self;
    _insertModePopup.action = @selector(insertModeChanged:);

    _beamControl = [[SettingsSegmentedControl alloc] initWithLabels:@[@"Balanced (Beam 4)", @"Fastest (Greedy)"]];
    _beamControl.target = self;
    _beamControl.action = @selector(beamChanged:);
    _beamControl.selectedSegment = 0;

    _grammarCleanupPopup = [[SettingsPopupButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    GrammarCleanupMode cleanupModes[] = {
        GrammarCleanupModeNone,
        GrammarCleanupModeHarper,
        GrammarCleanupModeT5Tiny,
        GrammarCleanupModeCoeditSmall,
    };
    for (size_t i = 0; i < 4; i++) {
        [_grammarCleanupPopup addItemWithTitle:[AppSettings displayNameForGrammarCleanupMode:cleanupModes[i]]];
        _grammarCleanupPopup.lastItem.tag = cleanupModes[i];
    }
    _grammarCleanupPopup.target = self;
    _grammarCleanupPopup.action = @selector(grammarCleanupChanged:);

    _t5StatusLabel = [SettingsTheme labelWithString:@""
                                               font:[SettingsTheme fontOfSize:11.5 weight:NSFontWeightRegular]
                                              color:[SettingsTheme textSecondary]];
    _t5StatusLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [_t5StatusLabel setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow
                                            forOrientation:NSLayoutConstraintOrientationHorizontal];

    _t5ActionButton = [SettingsButton buttonWithTitle:@"Download T5 Model"
                                                style:SettingsButtonStyleSecondary
                                               target:self
                                               action:@selector(t5ActionClicked:)];

    NSStackView *t5TextStack = [[NSStackView alloc] init];
    t5TextStack.orientation = NSUserInterfaceLayoutOrientationVertical;
    t5TextStack.alignment = NSLayoutAttributeLeading;
    t5TextStack.spacing = 2;
    t5TextStack.translatesAutoresizingMaskIntoConstraints = NO;
    [t5TextStack addArrangedSubview:[SettingsTheme labelWithString:@"Grammar Model"
                                                              font:[SettingsTheme fontOfSize:12.5 weight:NSFontWeightMedium]
                                                             color:[SettingsTheme textPrimary]]];
    [t5TextStack addArrangedSubview:_t5StatusLabel];
    [t5TextStack setContentHuggingPriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    [t5TextStack setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];

    NSStackView *t5Row = [[NSStackView alloc] init];
    t5Row.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    t5Row.alignment = NSLayoutAttributeCenterY;
    t5Row.spacing = 16;
    t5Row.translatesAutoresizingMaskIntoConstraints = NO;
    [t5Row addArrangedSubview:t5TextStack];
    [t5Row addArrangedSubview:_t5ActionButton];
    [_t5ActionButton setContentHuggingPriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
    [_t5ActionButton setContentCompressionResistancePriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];

    _autoPunctuateCheckbox = [SettingsToggleSwitch toggleWithTarget:self action:@selector(autoPunctuateToggled:)];
    _autoCapitalizeCheckbox = [SettingsToggleSwitch toggleWithTarget:self action:@selector(autoCapitalizeToggled:)];
    _smartFormattingCheckbox = [SettingsToggleSwitch toggleWithTarget:self action:@selector(smartFormattingToggled:)];
    _nameCorrectionCheckbox = [SettingsToggleSwitch toggleWithTarget:self action:@selector(nameCorrectionToggled:)];
    _selfCorrectionCheckbox = [SettingsToggleSwitch toggleWithTarget:self action:@selector(selfCorrectionToggled:)];
    _removeFillerWordsCheckbox = [SettingsToggleSwitch toggleWithTarget:self action:@selector(removeFillerWordsToggled:)];
    _hudCheckbox = [SettingsToggleSwitch toggleWithTarget:self action:@selector(hudToggled:)];
    _soundCheckbox = [SettingsToggleSwitch toggleWithTarget:self action:@selector(soundToggled:)];
    _loginItemCheckbox = [SettingsToggleSwitch toggleWithTarget:self action:@selector(loginItemToggled:)];

    SettingsCardView *dictationCard = [self cardWithTitle:@"Dictation & Formatting"
                                                 subtitle:@"Recognition speed, cleanup, and text formatting."
                                                   symbol:@"wand.and.stars"
                                             contentViews:@[
        [self rowWithTitle:@"Decoding Speed"
                  subtitle:@"Balanced beam search or fastest greedy decoding."
                   control:_beamControl
              controlWidth:0.0],
        [self rowWithTitle:@"Grammar Cleanup"
                  subtitle:@"Choose an optional grammar and cleanup engine."
                   control:_grammarCleanupPopup
              controlWidth:236.0],
        t5Row,
        [self rowWithTitle:@"Insert punctuation"
                  subtitle:@"Spoken cues and sentence endings."
                   control:_autoPunctuateCheckbox
              controlWidth:0.0],
        [self rowWithTitle:@"Auto-capitalize sentences"
                  subtitle:@"Capitalize sentence starts and “I”."
                   control:_autoCapitalizeCheckbox
              controlWidth:0.0],
        [self rowWithTitle:@"Smart formatting"
                  subtitle:@"Lists, paragraphs, numbers, dates, and times."
                   control:_smartFormattingCheckbox
              controlWidth:0.0],
        [self rowWithTitle:@"Correct names from Dictionary"
                  subtitle:@"Use your personal vocabulary for names and terms."
                   control:_nameCorrectionCheckbox
              controlWidth:0.0],
        [self rowWithTitle:@"Detect spoken self-corrections"
                  subtitle:@"Handles phrases like “scratch that” or “wait no”."
                   control:_selfCorrectionCheckbox
              controlWidth:0.0],
        [self rowWithTitle:@"Remove filler words"
                  subtitle:@"Drops “um”, “uh”, “er”, “hmm”, and similar fillers."
                   control:_removeFillerWordsCheckbox
              controlWidth:0.0],
    ]];
    [self addFullWidthView:dictationCard toStack:root];

    _loginItemRow = [self rowWithTitle:@"Launch at login"
                              subtitle:@"Start Speaky automatically when you sign in."
                               control:_loginItemCheckbox
                          controlWidth:0.0];
    SettingsCardView *deliveryCard = [self cardWithTitle:@"Delivery & Experience"
                                                subtitle:@"How text is inserted and how Speaky responds."
                                                  symbol:@"paperplane.fill"
                                            contentViews:@[
        [self rowWithTitle:@"Text Insertion"
                  subtitle:@"Type directly into the focused app or paste from clipboard."
                   control:_insertModePopup
              controlWidth:236.0],
        [self rowWithTitle:@"Show floating dictation HUD"
                  subtitle:@"A compact pill while Speaky is listening."
                   control:_hudCheckbox
              controlWidth:0.0],
        [self rowWithTitle:@"Play start and completion sounds"
                  subtitle:@"Audio cues for recording and delivery."
                   control:_soundCheckbox
              controlWidth:0.0],
        _loginItemRow,
    ]];
    [self addFullWidthView:deliveryCard toStack:root];

    _micStatusLabel = [SettingsTheme labelWithString:@"Checking…" font:[SettingsTheme fontOfSize:12.0 weight:NSFontWeightMedium] color:[SettingsTheme textSecondary]];
    _axStatusLabel = [SettingsTheme labelWithString:@"Checking…" font:[SettingsTheme fontOfSize:12.0 weight:NSFontWeightMedium] color:[SettingsTheme textSecondary]];
    _modelStatusLabel = [SettingsTheme labelWithString:@"Checking…" font:[SettingsTheme fontOfSize:12.0 weight:NSFontWeightMedium] color:[SettingsTheme textSecondary]];
    _micStatusLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    _axStatusLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    _modelStatusLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [_micStatusLabel setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    [_axStatusLabel setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    [_modelStatusLabel setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    _micStatusDot = [self statusDot];
    _axStatusDot = [self statusDot];
    _modelStatusDot = [self statusDot];

    _grantPermsButton = [SettingsButton buttonWithTitle:@"Grant Permissions…"
                                                  style:SettingsButtonStylePrimary
                                                 target:self
                                                 action:@selector(grantPermissionsClicked:)];
    _reloadModelsButton = [SettingsButton buttonWithTitle:@"Reload Active Model"
                                                    style:SettingsButtonStyleSecondary
                                                   target:self
                                                   action:@selector(reloadModelsClicked:)];
    NSButton *openFolderButton = [SettingsButton buttonWithTitle:@"Open Models Folder"
                                                           style:SettingsButtonStyleSecondary
                                                          target:self
                                                          action:@selector(openModelsFolderClicked:)];

    NSStackView *actionRow = [[NSStackView alloc] init];
    actionRow.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    actionRow.alignment = NSLayoutAttributeCenterY;
    actionRow.spacing = 8;
    actionRow.translatesAutoresizingMaskIntoConstraints = NO;
    [actionRow addArrangedSubview:_grantPermsButton];
    [actionRow addArrangedSubview:_reloadModelsButton];
    [actionRow addArrangedSubview:openFolderButton];

    SettingsCardView *systemCard = [self cardWithTitle:@"System & Models"
                                              subtitle:@"Permissions, active model, and model storage."
                                                symbol:@"checkmark.shield.fill"
                                          contentViews:@[
        [self statusRowWithTitle:@"Microphone" label:_micStatusLabel dot:_micStatusDot],
        [self statusRowWithTitle:@"Accessibility" label:_axStatusLabel dot:_axStatusDot],
        [self statusRowWithTitle:@"Active Model" label:_modelStatusLabel dot:_modelStatusDot],
        [self leadingAlignedContainerForView:actionRow],
    ]];
    [self addFullWidthView:systemCard toStack:root];

    NSView *spacer = [[NSView alloc] initWithFrame:NSZeroRect];
    spacer.translatesAutoresizingMaskIntoConstraints = NO;
    [spacer setContentHuggingPriority:1 forOrientation:NSLayoutConstraintOrientationVertical];
    [spacer setContentCompressionResistancePriority:1 forOrientation:NSLayoutConstraintOrientationVertical];
    [self addFullWidthView:spacer toStack:root];
}

- (void)buildModelsTabInView:(NSView *)container {
    NSStackView *root = [[NSStackView alloc] init];
    root.orientation = NSUserInterfaceLayoutOrientationVertical;
    root.alignment = NSLayoutAttributeLeading;
    root.spacing = 14;
    root.translatesAutoresizingMaskIntoConstraints = NO;
    [container addSubview:root];
    [NSLayoutConstraint activateConstraints:@[
        [root.leadingAnchor constraintEqualToAnchor:container.leadingAnchor constant:22.0],
        [root.trailingAnchor constraintEqualToAnchor:container.trailingAnchor constant:-22.0],
        [root.topAnchor constraintEqualToAnchor:container.topAnchor constant:20.0],
        [root.bottomAnchor constraintEqualToAnchor:container.bottomAnchor constant:-20.0],
    ]];

    NSView *pageHeader = [self pageHeaderWithTitle:@"Models"
                                         subtitle:@"Download open-source ASR models and switch anytime. Speed updates with measured realtime (RT) as you dictate or test."];
    [self addFullWidthView:pageHeader toStack:root];

    NSStackView *filterRow = [[NSStackView alloc] init];
    filterRow.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    filterRow.alignment = NSLayoutAttributeCenterY;
    filterRow.spacing = 10.0;
    filterRow.translatesAutoresizingMaskIntoConstraints = NO;

    _modelLanguagePopup = [[SettingsPopupButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    _modelLanguagePopup.target = self;
    _modelLanguagePopup.action = @selector(modelLanguageChanged:);
    for (NSString *code in [ModelCatalog availableLanguageCodes]) {
        [_modelLanguagePopup addItemWithTitle:[ModelCatalog displayNameForLanguageFilter:code]];
        _modelLanguagePopup.lastItem.representedObject = code;
    }
    [_modelLanguagePopup selectItemAtIndex:
        MAX(0, (NSInteger)[[ModelCatalog availableLanguageCodes] indexOfObject:_modelLanguageFilter])];
    [filterRow addArrangedSubview:_modelLanguagePopup];
    [_modelLanguagePopup.widthAnchor constraintEqualToConstant:150.0].active = YES;
    [_modelLanguagePopup.heightAnchor constraintEqualToConstant:38.0].active = YES;
    [_modelLanguagePopup setContentHuggingPriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];

    SettingsInputContainerView *searchContainer = [[SettingsInputContainerView alloc] initWithFrame:NSZeroRect];
    searchContainer.cornerRadius = 10.0;
    searchContainer.translatesAutoresizingMaskIntoConstraints = NO;
    [filterRow addArrangedSubview:searchContainer];
    [searchContainer.heightAnchor constraintEqualToConstant:38.0].active = YES;
    [root addArrangedSubview:filterRow];
    [filterRow.widthAnchor constraintEqualToAnchor:root.widthAnchor].active = YES;

    NSImage *searchSymbol = [NSImage imageWithSystemSymbolName:@"magnifyingglass" accessibilityDescription:@"Search models"];
    NSImageSymbolConfiguration *searchConfig = [NSImageSymbolConfiguration configurationWithPointSize:13.0 weight:NSFontWeightMedium];
    NSImageView *searchIcon = [[NSImageView alloc] initWithFrame:NSZeroRect];
    searchIcon.image = searchSymbol ? [searchSymbol imageWithSymbolConfiguration:searchConfig] : nil;
    searchIcon.contentTintColor = [SettingsTheme textMuted];
    searchIcon.imageScaling = NSImageScaleProportionallyDown;
    searchIcon.translatesAutoresizingMaskIntoConstraints = NO;
    [searchContainer addSubview:searchIcon];

    _modelSearchField = [[NSSearchField alloc] initWithFrame:NSZeroRect];
    _modelSearchField.bezeled = NO;
    _modelSearchField.drawsBackground = NO;
    _modelSearchField.focusRingType = NSFocusRingTypeNone;
    _modelSearchField.font = [SettingsTheme fontOfSize:12.5 weight:NSFontWeightRegular];
    _modelSearchField.textColor = [SettingsTheme textPrimary];
    _modelSearchField.delegate = self;
    _modelSearchField.target = self;
    _modelSearchField.action = @selector(searchChanged:);
    _modelSearchField.translatesAutoresizingMaskIntoConstraints = NO;
    NSSearchFieldCell *searchCell = (NSSearchFieldCell *)_modelSearchField.cell;
    if ([searchCell isKindOfClass:[NSSearchFieldCell class]]) {
        searchCell.searchButtonCell = nil;
        searchCell.cancelButtonCell = nil;
    }
    NSString *searchPlaceholder = @"Search models by name, engine, language, accuracy, or speed…";
    _modelSearchField.placeholderAttributedString = [[NSAttributedString alloc] initWithString:searchPlaceholder attributes:@{
        NSFontAttributeName: [SettingsTheme fontOfSize:12.5 weight:NSFontWeightRegular],
        NSForegroundColorAttributeName: [SettingsTheme textMuted],
    }];
    [searchContainer addSubview:_modelSearchField];
    [NSLayoutConstraint activateConstraints:@[
        [searchIcon.leadingAnchor constraintEqualToAnchor:searchContainer.leadingAnchor constant:12.0],
        [searchIcon.centerYAnchor constraintEqualToAnchor:searchContainer.centerYAnchor],
        [searchIcon.widthAnchor constraintEqualToConstant:15.0],
        [searchIcon.heightAnchor constraintEqualToConstant:15.0],
        [_modelSearchField.leadingAnchor constraintEqualToAnchor:searchIcon.trailingAnchor constant:9.0],
        [_modelSearchField.trailingAnchor constraintEqualToAnchor:searchContainer.trailingAnchor constant:-10.0],
        [_modelSearchField.centerYAnchor constraintEqualToAnchor:searchContainer.centerYAnchor],
    ]];

    _modelsTable = [[NSTableView alloc] initWithFrame:NSZeroRect];
    _modelsTable.style = NSTableViewStylePlain;
    _modelsTable.autoresizingMask = NSViewWidthSizable;
    _modelsTable.dataSource = self;
    _modelsTable.delegate = self;
    _modelsTable.rowHeight = 52.0;
    _modelsTable.usesAlternatingRowBackgroundColors = NO;
    _modelsTable.backgroundColor = [NSColor clearColor];
    _modelsTable.selectionHighlightStyle = NSTableViewSelectionHighlightStyleNone;
    _modelsTable.intercellSpacing = NSMakeSize(4, 0);
    _modelsTable.columnAutoresizingStyle = NSTableViewUniformColumnAutoresizingStyle;
    _modelsTable.focusRingType = NSFocusRingTypeNone;

    NSArray<NSString *> *modelHeaders = @[@"Model", @"Size", @"Accuracy", @"Speed", @"Action"];
    NSArray<NSString *> *modelIdentifiers = @[@"model", @"size", @"accuracy", @"speed", @"action"];
    CGFloat modelWidths[] = {178.0, 60.0, 126.0, 94.0, 90.0};
    CGFloat modelMinWidths[] = {126.0, 58.0, 112.0, 84.0, 88.0};
    for (NSUInteger i = 0; i < modelIdentifiers.count; i++) {
        NSTableColumn *column = [[NSTableColumn alloc] initWithIdentifier:modelIdentifiers[i]];
        column.title = modelHeaders[i];
        column.headerCell = [[SettingsHeaderCell alloc] initTextCell:modelHeaders[i]];
        column.width = modelWidths[i];
        column.minWidth = modelMinWidths[i];
        BOOL sortable = [@[@"model", @"size", @"accuracy", @"speed"] containsObject:modelIdentifiers[i]];
        if (sortable) {
            // The column keeps its own sort descriptor so AppKit draws the
            // header arrow; the actual row order is applied by our comparator.
            NSSortDescriptor *sd = [NSSortDescriptor sortDescriptorWithKey:modelIdentifiers[i]
                                                                ascending:YES];
            column.sortDescriptorPrototype = sd;
        }
        [_modelsTable addTableColumn:column];
    }

    NSScrollView *tableScroll = [[NSScrollView alloc] initWithFrame:NSZeroRect];
    tableScroll.documentView = _modelsTable;
    tableScroll.automaticallyAdjustsContentInsets = NO;
    tableScroll.contentInsets = NSEdgeInsetsZero;
    tableScroll.drawsBackground = NO;
    tableScroll.contentView.drawsBackground = NO;
    tableScroll.hasVerticalScroller = YES;
    tableScroll.hasHorizontalScroller = NO;
    tableScroll.autohidesScrollers = YES;
    tableScroll.borderType = NSNoBorder;
    tableScroll.translatesAutoresizingMaskIntoConstraints = NO;

    SettingsCardView *tableCard = [[SettingsCardView alloc] initWithFrame:NSZeroRect];
    tableCard.translatesAutoresizingMaskIntoConstraints = NO;
    [tableCard addSubview:tableScroll];
    [NSLayoutConstraint activateConstraints:@[
        [tableScroll.leadingAnchor constraintEqualToAnchor:tableCard.leadingAnchor],
        [tableScroll.trailingAnchor constraintEqualToAnchor:tableCard.trailingAnchor],
        [tableScroll.topAnchor constraintEqualToAnchor:tableCard.topAnchor],
        [tableScroll.bottomAnchor constraintEqualToAnchor:tableCard.bottomAnchor],
    ]];
    [root addArrangedSubview:tableCard];
    [tableCard.widthAnchor constraintEqualToAnchor:root.widthAnchor].active = YES;
    [tableCard.heightAnchor constraintGreaterThanOrEqualToConstant:180.0].active = YES;
    [tableCard setContentHuggingPriority:1 forOrientation:NSLayoutConstraintOrientationVertical];
    [tableCard setContentCompressionResistancePriority:1 forOrientation:NSLayoutConstraintOrientationVertical];

    _benchmarkButton = [SettingsButton buttonWithTitle:@"Test Active Model Speed"
                                                 style:SettingsButtonStyleSecondary
                                                target:self
                                                action:@selector(benchmarkClicked:)];
    _modelsFooterLabel = [SettingsTheme labelWithString:@""
                                                   font:[SettingsTheme fontOfSize:11.5 weight:NSFontWeightRegular]
                                                  color:[SettingsTheme textSecondary]];
    _modelsFooterLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [_modelsFooterLabel setContentHuggingPriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    [_modelsFooterLabel setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];

    NSStackView *footer = [[NSStackView alloc] init];
    footer.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    footer.alignment = NSLayoutAttributeCenterY;
    footer.spacing = 12;
    footer.translatesAutoresizingMaskIntoConstraints = NO;
    [footer addArrangedSubview:_benchmarkButton];
    [footer addArrangedSubview:_modelsFooterLabel];
    [_benchmarkButton setContentHuggingPriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
    [_benchmarkButton setContentCompressionResistancePriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
    [self addFullWidthView:footer toStack:root];
}

- (void)buildDictionaryTabInView:(NSView *)container {
    NSStackView *root = [[NSStackView alloc] init];
    root.orientation = NSUserInterfaceLayoutOrientationVertical;
    root.alignment = NSLayoutAttributeLeading;
    root.spacing = 14;
    root.translatesAutoresizingMaskIntoConstraints = NO;
    [container addSubview:root];
    [NSLayoutConstraint activateConstraints:@[
        [root.leadingAnchor constraintEqualToAnchor:container.leadingAnchor constant:22.0],
        [root.trailingAnchor constraintEqualToAnchor:container.trailingAnchor constant:-22.0],
        [root.topAnchor constraintEqualToAnchor:container.topAnchor constant:20.0],
        [root.bottomAnchor constraintEqualToAnchor:container.bottomAnchor constant:-20.0],
    ]];

    NSView *pageHeader = [self pageHeaderWithTitle:@"Dictionary"
                                         subtitle:@"Add names, technical terms, or misheard phrases. Exact matches and close phonetic name spellings are corrected automatically."];
    [self addFullWidthView:pageHeader toStack:root];

    _dictSpokenField = [[NSTextField alloc] initWithFrame:NSZeroRect];
    [self configureTextField:_dictSpokenField
                 placeholder:@"Misheard (optional, e.g. Tinaiasur)"];
    _dictSpokenField.target = self;
    _dictSpokenField.action = @selector(addDictionaryEntryClicked:);

    _dictReplaceField = [[NSTextField alloc] initWithFrame:NSZeroRect];
    [self configureTextField:_dictReplaceField
                 placeholder:@"Correct word (e.g. tinyasr)"];
    _dictReplaceField.target = self;
    _dictReplaceField.action = @selector(addDictionaryEntryClicked:);

    SettingsInputContainerView *spokenContainer = [[SettingsInputContainerView alloc] initWithFrame:NSZeroRect];
    spokenContainer.translatesAutoresizingMaskIntoConstraints = NO;
    [spokenContainer addSubview:_dictSpokenField];
    SettingsInputContainerView *replaceContainer = [[SettingsInputContainerView alloc] initWithFrame:NSZeroRect];
    replaceContainer.translatesAutoresizingMaskIntoConstraints = NO;
    [replaceContainer addSubview:_dictReplaceField];

    [NSLayoutConstraint activateConstraints:@[
        [spokenContainer.heightAnchor constraintEqualToConstant:36.0],
        [replaceContainer.heightAnchor constraintEqualToConstant:36.0],
        [_dictSpokenField.leadingAnchor constraintEqualToAnchor:spokenContainer.leadingAnchor constant:12.0],
        [_dictSpokenField.trailingAnchor constraintEqualToAnchor:spokenContainer.trailingAnchor constant:-12.0],
        [_dictSpokenField.centerYAnchor constraintEqualToAnchor:spokenContainer.centerYAnchor],
        [_dictReplaceField.leadingAnchor constraintEqualToAnchor:replaceContainer.leadingAnchor constant:12.0],
        [_dictReplaceField.trailingAnchor constraintEqualToAnchor:replaceContainer.trailingAnchor constant:-12.0],
        [_dictReplaceField.centerYAnchor constraintEqualToAnchor:replaceContainer.centerYAnchor],
    ]];

    SettingsButton *addBtn = [SettingsButton buttonWithTitle:@"Add"
                                                       style:SettingsButtonStylePrimary
                                                      target:self
                                                      action:@selector(addDictionaryEntryClicked:)];
    [addBtn.heightAnchor constraintEqualToConstant:36.0].active = YES;
    [addBtn setContentHuggingPriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
    [addBtn setContentCompressionResistancePriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];

    NSStackView *inputRow = [[NSStackView alloc] init];
    inputRow.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    inputRow.alignment = NSLayoutAttributeCenterY;
    inputRow.spacing = 8;
    inputRow.translatesAutoresizingMaskIntoConstraints = NO;
    [inputRow addArrangedSubview:spokenContainer];
    [inputRow addArrangedSubview:replaceContainer];
    [inputRow addArrangedSubview:addBtn];
    [spokenContainer.widthAnchor constraintEqualToAnchor:replaceContainer.widthAnchor].active = YES;

    SettingsCardView *inputCard = [[SettingsCardView alloc] initWithFrame:NSZeroRect];
    inputCard.cornerRadius = 12.0;
    inputCard.translatesAutoresizingMaskIntoConstraints = NO;
    [inputCard addSubview:inputRow];
    [NSLayoutConstraint activateConstraints:@[
        [inputRow.leadingAnchor constraintEqualToAnchor:inputCard.leadingAnchor constant:12.0],
        [inputRow.trailingAnchor constraintEqualToAnchor:inputCard.trailingAnchor constant:-12.0],
        [inputRow.topAnchor constraintEqualToAnchor:inputCard.topAnchor constant:11.0],
        [inputRow.bottomAnchor constraintEqualToAnchor:inputCard.bottomAnchor constant:-11.0],
    ]];
    [self addFullWidthView:inputCard toStack:root];

    _dictTable = [[NSTableView alloc] initWithFrame:NSZeroRect];
    _dictTable.style = NSTableViewStylePlain;
    _dictTable.autoresizingMask = NSViewWidthSizable;
    _dictTable.dataSource = self;
    _dictTable.delegate = self;
    _dictTable.rowHeight = 40.0;
    _dictTable.usesAlternatingRowBackgroundColors = NO;
    _dictTable.backgroundColor = [NSColor clearColor];
    _dictTable.selectionHighlightStyle = NSTableViewSelectionHighlightStyleNone;
    _dictTable.intercellSpacing = NSMakeSize(4, 0);
    _dictTable.columnAutoresizingStyle = NSTableViewUniformColumnAutoresizingStyle;
    _dictTable.focusRingType = NSFocusRingTypeNone;

    NSTableColumn *spokenCol = [[NSTableColumn alloc] initWithIdentifier:@"dictSpoken"];
    spokenCol.title = @"When Heard / Match";
    spokenCol.headerCell = [[SettingsHeaderCell alloc] initTextCell:@"When Heard / Match"];
    spokenCol.width = 220;
    [_dictTable addTableColumn:spokenCol];

    NSTableColumn *replaceCol = [[NSTableColumn alloc] initWithIdentifier:@"dictReplace"];
    replaceCol.title = @"Correct Word / Bias";
    replaceCol.headerCell = [[SettingsHeaderCell alloc] initTextCell:@"Correct Word / Bias"];
    replaceCol.width = 220;
    [_dictTable addTableColumn:replaceCol];

    NSTableColumn *delCol = [[NSTableColumn alloc] initWithIdentifier:@"dictAction"];
    delCol.title = @"";
    delCol.headerCell = [[SettingsHeaderCell alloc] initTextCell:@""];
    delCol.width = 48;
    [_dictTable addTableColumn:delCol];

    NSScrollView *dictScroll = [[NSScrollView alloc] initWithFrame:NSZeroRect];
    dictScroll.documentView = _dictTable;
    dictScroll.automaticallyAdjustsContentInsets = NO;
    dictScroll.contentInsets = NSEdgeInsetsZero;
    dictScroll.drawsBackground = NO;
    dictScroll.contentView.drawsBackground = NO;
    dictScroll.hasVerticalScroller = YES;
    dictScroll.hasHorizontalScroller = NO;
    dictScroll.autohidesScrollers = YES;
    dictScroll.borderType = NSNoBorder;
    dictScroll.translatesAutoresizingMaskIntoConstraints = NO;

    SettingsCardView *tableCard = [[SettingsCardView alloc] initWithFrame:NSZeroRect];
    tableCard.translatesAutoresizingMaskIntoConstraints = NO;
    [tableCard addSubview:dictScroll];
    [NSLayoutConstraint activateConstraints:@[
        [dictScroll.leadingAnchor constraintEqualToAnchor:tableCard.leadingAnchor],
        [dictScroll.trailingAnchor constraintEqualToAnchor:tableCard.trailingAnchor],
        [dictScroll.topAnchor constraintEqualToAnchor:tableCard.topAnchor],
        [dictScroll.bottomAnchor constraintEqualToAnchor:tableCard.bottomAnchor],
    ]];
    [root addArrangedSubview:tableCard];
    [tableCard.widthAnchor constraintEqualToAnchor:root.widthAnchor].active = YES;
    [tableCard.heightAnchor constraintGreaterThanOrEqualToConstant:150.0].active = YES;
    [tableCard setContentHuggingPriority:1 forOrientation:NSLayoutConstraintOrientationVertical];
    [tableCard setContentCompressionResistancePriority:1 forOrientation:NSLayoutConstraintOrientationVertical];
}

- (NSView *)buildHistoryPane {
    NSView *pane = [[NSView alloc] initWithFrame:NSZeroRect];

    NSStackView *root = [[NSStackView alloc] init];
    root.orientation = NSUserInterfaceLayoutOrientationVertical;
    root.alignment = NSLayoutAttributeLeading;
    root.spacing = 14;
    root.translatesAutoresizingMaskIntoConstraints = NO;
    [pane addSubview:root];
    [NSLayoutConstraint activateConstraints:@[
        [root.leadingAnchor constraintEqualToAnchor:pane.leadingAnchor constant:22.0],
        [root.trailingAnchor constraintEqualToAnchor:pane.trailingAnchor constant:-22.0],
        [root.topAnchor constraintEqualToAnchor:pane.topAnchor constant:20.0],
        [root.bottomAnchor constraintEqualToAnchor:pane.bottomAnchor constant:-20.0],
    ]];

    NSView *pageHeader = [self pageHeaderWithTitle:@"History"
                                         subtitle:@"Your last 20 dictations, saved locally. Play recordings or compare original and corrected text."];
    [self addFullWidthView:pageHeader toStack:root];

    SettingsCardView *card = [[SettingsCardView alloc] initWithFrame:NSZeroRect];
    card.translatesAutoresizingMaskIntoConstraints = NO;
    [root addArrangedSubview:card];
    [card.widthAnchor constraintEqualToAnchor:root.widthAnchor].active = YES;
    [card.heightAnchor constraintGreaterThanOrEqualToConstant:260.0].active = YES;
    [card setContentHuggingPriority:1 forOrientation:NSLayoutConstraintOrientationVertical];
    [card setContentCompressionResistancePriority:1 forOrientation:NSLayoutConstraintOrientationVertical];

    SettingsSplitView *splitView = [[SettingsSplitView alloc] initWithFrame:NSZeroRect];
    splitView.vertical = YES;
    splitView.dividerStyle = NSSplitViewDividerStyleThin;
    splitView.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:splitView];
    [NSLayoutConstraint activateConstraints:@[
        [splitView.leadingAnchor constraintEqualToAnchor:card.leadingAnchor],
        [splitView.trailingAnchor constraintEqualToAnchor:card.trailingAnchor],
        [splitView.topAnchor constraintEqualToAnchor:card.topAnchor],
        [splitView.bottomAnchor constraintEqualToAnchor:card.bottomAnchor],
    ]];

    NSView *listPane = [[NSView alloc] initWithFrame:NSZeroRect];
    NSView *detailPane = [[NSView alloc] initWithFrame:NSZeroRect];
    listPane.translatesAutoresizingMaskIntoConstraints = NO;
    detailPane.translatesAutoresizingMaskIntoConstraints = NO;
    [splitView addArrangedSubview:listPane];
    [splitView addArrangedSubview:detailPane];

    [NSLayoutConstraint activateConstraints:@[
        [listPane.widthAnchor constraintEqualToConstant:236.0],
        [detailPane.widthAnchor constraintGreaterThanOrEqualToConstant:260.0],
    ]];

    _historyTable = [[NSTableView alloc] initWithFrame:NSZeroRect];
    _historyTable.style = NSTableViewStylePlain;
    _historyTable.autoresizingMask = NSViewWidthSizable;
    _historyTable.dataSource = self;
    _historyTable.delegate = self;
    _historyTable.headerView = nil;
    _historyTable.rowHeight = 62.0;
    _historyTable.intercellSpacing = NSMakeSize(0, 2);
    _historyTable.usesAlternatingRowBackgroundColors = NO;
    _historyTable.backgroundColor = [NSColor clearColor];
    _historyTable.selectionHighlightStyle = NSTableViewSelectionHighlightStyleRegular;
    _historyTable.allowsMultipleSelection = NO;
    _historyTable.allowsEmptySelection = YES;
    _historyTable.columnAutoresizingStyle = NSTableViewUniformColumnAutoresizingStyle;
    _historyTable.focusRingType = NSFocusRingTypeNone;
    NSTableColumn *historyColumn = [[NSTableColumn alloc] initWithIdentifier:@"history"];
    historyColumn.resizingMask = NSTableColumnAutoresizingMask;
    historyColumn.width = 220.0;
    [_historyTable addTableColumn:historyColumn];

    NSScrollView *listScroll = [[NSScrollView alloc] initWithFrame:NSZeroRect];
    listScroll.automaticallyAdjustsContentInsets = NO;
    listScroll.contentInsets = NSEdgeInsetsZero;
    listScroll.documentView = _historyTable;
    listScroll.drawsBackground = NO;
    listScroll.contentView.drawsBackground = NO;
    listScroll.hasVerticalScroller = YES;
    listScroll.autohidesScrollers = YES;
    listScroll.borderType = NSNoBorder;
    listScroll.translatesAutoresizingMaskIntoConstraints = NO;
    [listPane addSubview:listScroll];

    _historyEmptyLabel = [SettingsTheme wrappingLabelWithString:@"No transcriptions yet\nStart dictating and your last 20 recordings will appear here."
                                                            font:[SettingsTheme fontOfSize:12.5 weight:NSFontWeightMedium]
                                                           color:[SettingsTheme textSecondary]];
    _historyEmptyLabel.alignment = NSTextAlignmentCenter;
    _historyEmptyLabel.maximumNumberOfLines = 0;
    _historyEmptyLabel.lineBreakMode = NSLineBreakByWordWrapping;
    [listPane addSubview:_historyEmptyLabel];

    _historyCountLabel = [SettingsTheme labelWithString:@"0 recordings"
                                                   font:[SettingsTheme fontOfSize:11.5 weight:NSFontWeightMedium]
                                                  color:[SettingsTheme textMuted]];
    _historyCountLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [listPane addSubview:_historyCountLabel];

    _historyClearButton = [SettingsButton buttonWithTitle:@"Clear History"
                                                    style:SettingsButtonStyleDanger
                                                   target:self
                                                   action:@selector(historyClearClicked:)];
    _historyClearButton.enabled = NO;
    [listPane addSubview:_historyClearButton];

    [NSLayoutConstraint activateConstraints:@[
        [listScroll.leadingAnchor constraintEqualToAnchor:listPane.leadingAnchor constant:8.0],
        [listScroll.trailingAnchor constraintEqualToAnchor:listPane.trailingAnchor constant:-8.0],
        [listScroll.topAnchor constraintEqualToAnchor:listPane.topAnchor constant:8.0],
        [listScroll.bottomAnchor constraintEqualToAnchor:_historyClearButton.topAnchor constant:-8.0],

        [_historyEmptyLabel.centerXAnchor constraintEqualToAnchor:listScroll.centerXAnchor],
        [_historyEmptyLabel.centerYAnchor constraintEqualToAnchor:listScroll.centerYAnchor],
        [_historyEmptyLabel.leadingAnchor constraintGreaterThanOrEqualToAnchor:listPane.leadingAnchor constant:22.0],
        [_historyEmptyLabel.trailingAnchor constraintLessThanOrEqualToAnchor:listPane.trailingAnchor constant:-22.0],

        [_historyClearButton.trailingAnchor constraintEqualToAnchor:listPane.trailingAnchor constant:-10.0],
        [_historyClearButton.bottomAnchor constraintEqualToAnchor:listPane.bottomAnchor constant:-10.0],

        [_historyCountLabel.leadingAnchor constraintEqualToAnchor:listPane.leadingAnchor constant:14.0],
        [_historyCountLabel.centerYAnchor constraintEqualToAnchor:_historyClearButton.centerYAnchor],
        [_historyCountLabel.trailingAnchor constraintLessThanOrEqualToAnchor:_historyClearButton.leadingAnchor constant:-8.0],
    ]];

    _historyTimeLabel = [SettingsTheme labelWithString:@""
                                                  font:[SettingsTheme fontOfSize:16.5 weight:NSFontWeightSemibold]
                                                 color:[SettingsTheme textPrimary]];
    _historyTimeLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [detailPane addSubview:_historyTimeLabel];

    _historyDeliveryLabel = [SettingsTheme labelWithString:@""
                                                      font:[SettingsTheme fontOfSize:11.5 weight:NSFontWeightRegular]
                                                     color:[SettingsTheme textSecondary]];
    _historyDeliveryLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [detailPane addSubview:_historyDeliveryLabel];

    _historyToggle = [[SettingsSegmentedControl alloc] initWithLabels:@[@"Original", @"Corrected"]];
    _historyToggle.target = self;
    _historyToggle.action = @selector(historyToggleChanged:);
    _historyToggle.selectedSegment = 1;
    _historyToggle.enabled = NO;
    [detailPane addSubview:_historyToggle];

    _historyTextView = [[NSTextView alloc] initWithFrame:NSZeroRect];
    _historyTextView.editable = NO;
    _historyTextView.selectable = NO;
    _historyTextView.richText = NO;
    _historyTextView.drawsBackground = NO;
    _historyTextView.backgroundColor = [NSColor clearColor];
    _historyTextView.font = [SettingsTheme fontOfSize:13.0 weight:NSFontWeightRegular];
    _historyTextView.textColor = [SettingsTheme textPrimary];
    _historyTextView.insertionPointColor = [SettingsTheme accent];
    _historyTextView.textContainerInset = NSMakeSize(12.0, 12.0);
    _historyTextView.minSize = NSMakeSize(0, 0);
    _historyTextView.maxSize = NSMakeSize(CGFLOAT_MAX, CGFLOAT_MAX);
    _historyTextView.verticallyResizable = YES;
    _historyTextView.horizontallyResizable = NO;
    _historyTextView.translatesAutoresizingMaskIntoConstraints = NO;
    _historyTextView.textContainer.widthTracksTextView = YES;
    _historyTextView.string = @"";

    SettingsInputContainerView *textContainer = [[SettingsInputContainerView alloc] initWithFrame:NSZeroRect];
    textContainer.cornerRadius = 10.0;
    textContainer.translatesAutoresizingMaskIntoConstraints = NO;
    [detailPane addSubview:textContainer];

    NSScrollView *textScroll = [[NSScrollView alloc] initWithFrame:NSZeroRect];
    textScroll.automaticallyAdjustsContentInsets = NO;
    textScroll.contentInsets = NSEdgeInsetsZero;
    textScroll.documentView = _historyTextView;
    textScroll.drawsBackground = NO;
    textScroll.contentView.drawsBackground = NO;
    textScroll.hasVerticalScroller = YES;
    textScroll.autohidesScrollers = YES;
    textScroll.borderType = NSNoBorder;
    textScroll.translatesAutoresizingMaskIntoConstraints = NO;
    [textContainer addSubview:textScroll];
    [NSLayoutConstraint activateConstraints:@[
        [textScroll.leadingAnchor constraintEqualToAnchor:textContainer.leadingAnchor constant:1.0],
        [textScroll.trailingAnchor constraintEqualToAnchor:textContainer.trailingAnchor constant:-1.0],
        [textScroll.topAnchor constraintEqualToAnchor:textContainer.topAnchor constant:1.0],
        [textScroll.bottomAnchor constraintEqualToAnchor:textContainer.bottomAnchor constant:-1.0],
        [_historyTextView.leadingAnchor constraintEqualToAnchor:textScroll.contentView.leadingAnchor],
        [_historyTextView.trailingAnchor constraintEqualToAnchor:textScroll.contentView.trailingAnchor],
        [_historyTextView.topAnchor constraintEqualToAnchor:textScroll.contentView.topAnchor],
        [_historyTextView.heightAnchor constraintGreaterThanOrEqualToAnchor:textScroll.contentView.heightAnchor],
    ]];

    _historyAudioLabel = [SettingsTheme labelWithString:@"No recording available"
                                                   font:[SettingsTheme fontOfSize:11.5 weight:NSFontWeightRegular]
                                                  color:[SettingsTheme textSecondary]];
    _historyAudioLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [_historyAudioLabel setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    [detailPane addSubview:_historyAudioLabel];

    _historyPlayButton = [SettingsButton buttonWithTitle:@"Play"
                                                   style:SettingsButtonStylePrimary
                                                  target:self
                                                  action:@selector(historyPlayClicked:)];
    _historyPlayButton.enabled = NO;
    [detailPane addSubview:_historyPlayButton];

    _historyDeleteButton = [SettingsButton buttonWithTitle:@"Delete"
                                                      style:SettingsButtonStyleDanger
                                                     target:self
                                                     action:@selector(historyDeleteClicked:)];
    _historyDeleteButton.enabled = NO;
    [detailPane addSubview:_historyDeleteButton];

    [NSLayoutConstraint activateConstraints:@[
        [_historyTimeLabel.leadingAnchor constraintEqualToAnchor:detailPane.leadingAnchor constant:18.0],
        [_historyTimeLabel.trailingAnchor constraintEqualToAnchor:detailPane.trailingAnchor constant:-18.0],
        [_historyTimeLabel.topAnchor constraintEqualToAnchor:detailPane.topAnchor constant:16.0],

        [_historyDeliveryLabel.leadingAnchor constraintEqualToAnchor:_historyTimeLabel.leadingAnchor],
        [_historyDeliveryLabel.trailingAnchor constraintEqualToAnchor:_historyTimeLabel.trailingAnchor],
        [_historyDeliveryLabel.topAnchor constraintEqualToAnchor:_historyTimeLabel.bottomAnchor constant:4.0],

        [_historyToggle.leadingAnchor constraintEqualToAnchor:_historyTimeLabel.leadingAnchor],
        [_historyToggle.topAnchor constraintEqualToAnchor:_historyDeliveryLabel.bottomAnchor constant:14.0],

        [textContainer.leadingAnchor constraintEqualToAnchor:_historyTimeLabel.leadingAnchor],
        [textContainer.trailingAnchor constraintEqualToAnchor:_historyTimeLabel.trailingAnchor],
        [textContainer.topAnchor constraintEqualToAnchor:_historyToggle.bottomAnchor constant:12.0],
        [textContainer.bottomAnchor constraintEqualToAnchor:_historyAudioLabel.topAnchor constant:-12.0],

        [_historyAudioLabel.leadingAnchor constraintEqualToAnchor:_historyTimeLabel.leadingAnchor],
        [_historyAudioLabel.centerYAnchor constraintEqualToAnchor:_historyDeleteButton.centerYAnchor],
        [_historyAudioLabel.trailingAnchor constraintLessThanOrEqualToAnchor:_historyPlayButton.leadingAnchor constant:-10.0],

        [_historyPlayButton.trailingAnchor constraintEqualToAnchor:_historyDeleteButton.leadingAnchor constant:-8.0],
        [_historyPlayButton.centerYAnchor constraintEqualToAnchor:_historyDeleteButton.centerYAnchor],
        [_historyDeleteButton.trailingAnchor constraintEqualToAnchor:detailPane.trailingAnchor constant:-18.0],
        [_historyDeleteButton.bottomAnchor constraintEqualToAnchor:detailPane.bottomAnchor constant:-14.0],
    ]];

    return pane;
}

- (NSString *)sidebarTitleForRow:(NSInteger)row {
    switch (row) {
        case 0: return @"General";
        case 1: return @"Models";
        case 2: return @"Dictionary";
        case 3: return @"History";
        default: return @"";
    }
}

- (NSString *)sidebarSymbolNameForRow:(NSInteger)row {
    switch (row) {
        case 0: return @"gearshape";
        case 1: return @"cpu";
        case 2: return @"book";
        case 3: return @"clock";
        default: return nil;
    }
}

- (NSView *)sidebarCellForRow:(NSInteger)row {
    NSString *title = [self sidebarTitleForRow:row];
    BOOL selected = (_selectedSidebarRow == row);
    SettingsSidebarItemView *cell = [[SettingsSidebarItemView alloc] initWithFrame:NSMakeRect(0, 0, 200.0, 44.0)];
    [cell configureWithTitle:title symbolName:[self sidebarSymbolNameForRow:row] selected:selected];
    return cell;
}

- (NSView *)historyCellForRow:(NSInteger)row {
    if (row < 0 || row >= (NSInteger)_historyEntries.count) return nil;
    TranscriptHistoryEntry *entry = _historyEntries[(NSUInteger)row];

    NSString *previewText = entry.correctedText.length > 0 ? entry.correctedText : entry.rawText;
    NSArray<NSString *> *lines = [previewText componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]];
    previewText = [[lines componentsJoinedByString:@" "] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];

    NSTableCellView *cell = [[NSTableCellView alloc] initWithFrame:NSMakeRect(0, 0, 220.0, 62.0)];
    NSTextField *preview = [SettingsTheme labelWithString:previewText
                                                     font:[SettingsTheme fontOfSize:12.5 weight:NSFontWeightMedium]
                                                    color:[SettingsTheme textPrimary]];
    preview.lineBreakMode = NSLineBreakByTruncatingTail;
    [cell addSubview:preview];
    cell.textField = preview;

    NSString *dateText = [NSDateFormatter localizedStringFromDate:entry.createdAt
                                                        dateStyle:NSDateFormatterMediumStyle
                                                        timeStyle:NSDateFormatterShortStyle];
    NSString *appName = entry.targetAppName.length > 0 ? entry.targetAppName : @"Unknown app";
    NSTextField *metadata = [SettingsTheme labelWithString:[NSString stringWithFormat:@"%@  •  %@", dateText, appName]
                                                      font:[SettingsTheme fontOfSize:11.0 weight:NSFontWeightRegular]
                                                     color:[SettingsTheme textSecondary]];
    metadata.lineBreakMode = NSLineBreakByTruncatingTail;
    [cell addSubview:metadata];

    [NSLayoutConstraint activateConstraints:@[
        [preview.leadingAnchor constraintEqualToAnchor:cell.leadingAnchor constant:16.0],
        [preview.trailingAnchor constraintEqualToAnchor:cell.trailingAnchor constant:-14.0],
        [preview.topAnchor constraintEqualToAnchor:cell.topAnchor constant:11.0],
        [metadata.leadingAnchor constraintEqualToAnchor:preview.leadingAnchor],
        [metadata.trailingAnchor constraintEqualToAnchor:preview.trailingAnchor],
        [metadata.topAnchor constraintEqualToAnchor:preview.bottomAnchor constant:4.0],
    ]];
    return cell;
}

#pragma mark - Search

- (void)controlTextDidChange:(NSNotification *)obj {
    if (obj.object == _modelSearchField) {
        [self applyModelFilter];
    }
}

- (void)searchChanged:(id)sender {
    [self applyModelFilter];
}

- (void)modelLanguageChanged:(id)sender {
    NSString *code = _modelLanguagePopup.selectedItem.representedObject;
    _modelLanguageFilter = code.length > 0 ? code : @"all";
    [self applyModelFilter];
}

- (void)applyModelFilter {
    NSArray<ASRModelDescriptor *> *languageScoped = [ModelCatalog modelsInLanguageFilter:_modelLanguageFilter ?: @"all"];
    NSString *query = [_modelSearchField.stringValue stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (query.length == 0) {
        _filteredModels = languageScoped;
    } else {
        NSMutableArray<ASRModelDescriptor *> *matches = [NSMutableArray array];
        for (ASRModelDescriptor *m in languageScoped) {
            if ([m.displayName localizedCaseInsensitiveContainsString:query] ||
                [m.engineLabel localizedCaseInsensitiveContainsString:query] ||
                [m.languageSummary localizedCaseInsensitiveContainsString:query] ||
                [m.languageCode localizedCaseInsensitiveContainsString:query] ||
                [m.speedTierSummary localizedCaseInsensitiveContainsString:query] ||
                [m.accuracySummary localizedCaseInsensitiveContainsString:query] ||
                [m.accuracyDetail localizedCaseInsensitiveContainsString:query] ||
                [m.modelID localizedCaseInsensitiveContainsString:query]) {
                [matches addObject:m];
            }
        }
        _filteredModels = matches;
    }
    _filteredModels = [self modelsSortedByCurrentSort:_filteredModels];
    [self updateSortIndicators];
    [_modelsTable reloadData];
}

#pragma mark - Model sorting

- (NSArray<ASRModelDescriptor *> *)modelsSortedByCurrentSort:(NSArray<ASRModelDescriptor *> *)models {
    if (_modelSortKey.length == 0) return models;
    NSString *key = _modelSortKey;
    BOOL ascending = _modelSortAscending;
    NSArray<ASRModelDescriptor *> *sorted = [models sortedArrayUsingComparator:^NSComparisonResult(ASRModelDescriptor *a, ASRModelDescriptor *b) {
        NSComparisonResult r = NSOrderedSame;
        if ([key isEqualToString:@"model"]) {
            r = [a.displayName localizedCaseInsensitiveCompare:b.displayName];
        } else if ([key isEqualToString:@"size"]) {
            if (a.sizeBytes < b.sizeBytes) r = NSOrderedAscending;
            else if (a.sizeBytes > b.sizeBytes) r = NSOrderedDescending;
        } else if ([key isEqualToString:@"accuracy"]) {
            double av = [ModelCatalog numericAccuracyForModel:a];
            double bv = [ModelCatalog numericAccuracyForModel:b];
            if (av < bv) r = NSOrderedAscending;
            else if (av > bv) r = NSOrderedDescending;
        } else if ([key isEqualToString:@"speed"]) {
            double av = [self effectiveSpeedForModel:a];
            double bv = [self effectiveSpeedForModel:b];
            if (av < bv) r = NSOrderedAscending;
            else if (av > bv) r = NSOrderedDescending;
        }
        if (r == NSOrderedSame) {
            // Model is already sorted by name; other columns break ties on the
            // display name, then the id so the order is always total.
            r = [a.displayName localizedCaseInsensitiveCompare:b.displayName];
            if (r == NSOrderedSame) r = [a.modelID localizedCaseInsensitiveCompare:b.modelID];
        }
        return ascending ? r : (NSComparisonResult)(-r);
    }];
    return sorted;
}

- (double)effectiveSpeedForModel:(ASRModelDescriptor *)model {
    double measured = [_settings measuredRealtimeFactorForModelID:model.modelID];
    return measured > 0.0 ? measured : model.estimatedRealtimeFactor;
}

- (void)updateSortIndicators {
    for (NSTableColumn *column in _modelsTable.tableColumns) {
        if ([column.headerCell isKindOfClass:[SettingsHeaderCell class]]) {
            SettingsHeaderCell *cell = (SettingsHeaderCell *)column.headerCell;
            if ([column.identifier isEqualToString:_modelSortKey]) {
                cell.sortArrowDirection = _modelSortAscending ? 1 : -1;
            } else {
                cell.sortArrowDirection = 0;
            }
        }
    }
    [_modelsTable.headerView setNeedsDisplay:YES];
}

#pragma mark - NSTableViewDataSource / NSTableViewDelegate

- (void)tableView:(NSTableView *)tableView sortDescriptorsDidChange:(NSArray<NSSortDescriptor *> *)oldDescriptors {
    if (tableView != _modelsTable) return;
    NSSortDescriptor *sd = tableView.sortDescriptors.firstObject;
    if (!sd) {
        _modelSortKey = nil;
        _modelSortAscending = YES;
    } else {
        _modelSortKey = sd.key;
        _modelSortAscending = sd.ascending;
    }
    [self applyModelFilter];
}

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView {
    if (tableView == _sidebarTable) {
        return 4;
    }
    if (tableView == _historyTable) {
        return (NSInteger)_historyEntries.count;
    }
    if (tableView == _dictTable) {
        return (NSInteger)_dictEntries.count;
    }
    return (NSInteger)_filteredModels.count;
}

- (nullable NSView *)tableView:(NSTableView *)tableView viewForTableColumn:(nullable NSTableColumn *)tableColumn row:(NSInteger)row {
    if (tableView == _sidebarTable) {
        return [self sidebarCellForRow:row];
    }
    if (tableView == _historyTable) {
        return [self historyCellForRow:row];
    }

    NSString *colID = tableColumn.identifier;

    if (tableView == _dictTable) {
        DictionaryEntry *entry = _dictEntries[(NSUInteger)row];
        if ([colID isEqualToString:@"dictSpoken"]) {
            BOOL hasSpoken = (entry.spokenPattern.length > 0);
            NSTextField *label = [SettingsTheme labelWithString:(hasSpoken ? entry.spokenPattern : @"(exact word / bias)")
                                                           font:[SettingsTheme fontOfSize:12.0 weight:NSFontWeightRegular]
                                                          color:hasSpoken ? [SettingsTheme textPrimary] : [SettingsTheme textMuted]];
            label.lineBreakMode = NSLineBreakByTruncatingTail;
            return [self tableCellContainerWithView:label leading:12.0 trailing:6.0];
        }
        if ([colID isEqualToString:@"dictReplace"]) {
            NSTextField *label = [SettingsTheme labelWithString:entry.replacement
                                                           font:[SettingsTheme fontOfSize:12.5 weight:NSFontWeightMedium]
                                                          color:[SettingsTheme textPrimary]];
            label.lineBreakMode = NSLineBreakByTruncatingTail;
            return [self tableCellContainerWithView:label leading:12.0 trailing:6.0];
        }
        if ([colID isEqualToString:@"dictAction"]) {
            SettingsButton *delBtn = [SettingsButton buttonWithTitle:@"✕"
                                                               style:SettingsButtonStyleIconDanger
                                                              target:self
                                                              action:@selector(deleteDictionaryEntryClicked:)];
            delBtn.tag = row;
            delBtn.toolTip = @"Delete dictionary entry";
            NSView *box = [[NSView alloc] initWithFrame:NSZeroRect];
            [box addSubview:delBtn];
            [NSLayoutConstraint activateConstraints:@[
                [delBtn.centerXAnchor constraintEqualToAnchor:box.centerXAnchor],
                [delBtn.centerYAnchor constraintEqualToAnchor:box.centerYAnchor],
            ]];
            return box;
        }
        return nil;
    }

    ASRModelDescriptor *model = _filteredModels[(NSUInteger)row];

    if ([colID isEqualToString:@"model"]) {
        NSView *cell = [[NSView alloc] initWithFrame:NSZeroRect];
        NSTextField *title = [SettingsTheme labelWithString:model.displayName
                                                       font:[SettingsTheme fontOfSize:12.0 weight:NSFontWeightSemibold]
                                                      color:[SettingsTheme textPrimary]];
        title.lineBreakMode = NSLineBreakByTruncatingTail;
        title.toolTip = model.displayName;

        NSString *sub = [NSString stringWithFormat:@"%@  •  %@", model.engineLabel, model.languageSummary];
        NSTextField *subtitle = [SettingsTheme labelWithString:sub
                                                          font:[SettingsTheme fontOfSize:11.0 weight:NSFontWeightRegular]
                                                         color:[SettingsTheme textSecondary]];
        subtitle.lineBreakMode = NSLineBreakByTruncatingTail;
        subtitle.toolTip = sub;

        [cell addSubview:title];
        [cell addSubview:subtitle];
        [NSLayoutConstraint activateConstraints:@[
            [title.leadingAnchor constraintEqualToAnchor:cell.leadingAnchor constant:12.0],
            [title.trailingAnchor constraintLessThanOrEqualToAnchor:cell.trailingAnchor constant:-4.0],
            [title.topAnchor constraintEqualToAnchor:cell.topAnchor constant:9.0],
            [subtitle.leadingAnchor constraintEqualToAnchor:title.leadingAnchor],
            [subtitle.trailingAnchor constraintLessThanOrEqualToAnchor:cell.trailingAnchor constant:-4.0],
            [subtitle.topAnchor constraintEqualToAnchor:title.bottomAnchor constant:2.0],
        ]];
        return cell;
    }

    if ([colID isEqualToString:@"size"]) {
        NSTextField *label = [SettingsTheme labelWithString:[ASRModelDescriptor formatBytes:model.sizeBytes]
                                                       font:[SettingsTheme monoFontOfSize:10.5 weight:NSFontWeightRegular]
                                                      color:[SettingsTheme textSecondary]];
        label.alignment = NSTextAlignmentLeft;
        label.lineBreakMode = NSLineBreakByTruncatingTail;
        return [self tableCellContainerWithView:label leading:10.0 trailing:2.0];
    }

    if ([colID isEqualToString:@"accuracy"]) {
        NSColor *pillText = [SettingsTheme textSecondary];
        NSColor *pillFill = [[SettingsTheme controlBackground] colorWithAlphaComponent:0.75];
        if ([model.accuracySummary containsString:@"Highest"] || [model.accuracySummary containsString:@"High"]) {
            pillText = [SettingsTheme accentHover];
            pillFill = [SettingsTheme accentSoft];
        } else if ([model.accuracySummary containsString:@"Good"]) {
            pillText = [SettingsTheme success];
            pillFill = [[SettingsTheme success] colorWithAlphaComponent:0.13];
        }
        SettingsPillView *pill = [[SettingsPillView alloc] initWithString:model.accuracySummary
                                                               textColor:pillText
                                                               fillColor:pillFill];
        pill.toolTip = model.accuracyDetail;
        [pill setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
        return [self tableCellContainerWithView:pill leading:12.0 trailing:4.0];
    }

    if ([colID isEqualToString:@"speed"]) {
        double measured = [_settings measuredRealtimeFactorForModelID:model.modelID];
        NSString *fullSpeedText = [ASRModelDescriptor formatSpeedWithMeasuredRTF:measured
                                                                   estimatedRTF:model.estimatedRealtimeFactor
                                                                      tierLabel:model.speedTierSummary];
        NSString *speedValue = (measured > 0.0)
            ? [NSString stringWithFormat:@"%.1f× RT", measured]
            : [NSString stringWithFormat:@"~%.0f× RT", model.estimatedRealtimeFactor];
        NSString *speedDetail = (measured > 0.0) ? @"Measured" : model.speedTierSummary;

        NSView *cell = [[NSView alloc] initWithFrame:NSZeroRect];
        NSTextField *valueLabel = [SettingsTheme labelWithString:speedValue
                                                            font:[SettingsTheme monoFontOfSize:11.0 weight:(measured > 0.0 ? NSFontWeightMedium : NSFontWeightRegular)]
                                                           color:(measured > 0.0) ? [SettingsTheme success] : [SettingsTheme textSecondary]];
        valueLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        NSTextField *detailLabel = [SettingsTheme labelWithString:speedDetail
                                                            font:[SettingsTheme fontOfSize:10.0 weight:NSFontWeightRegular]
                                                           color:[SettingsTheme textMuted]];
        detailLabel.lineBreakMode = NSLineBreakByTruncatingTail;

        [cell addSubview:valueLabel];
        [cell addSubview:detailLabel];
        valueLabel.toolTip = fullSpeedText;
        detailLabel.toolTip = fullSpeedText;
        [NSLayoutConstraint activateConstraints:@[
            [valueLabel.leadingAnchor constraintEqualToAnchor:cell.leadingAnchor constant:12.0],
            [valueLabel.trailingAnchor constraintLessThanOrEqualToAnchor:cell.trailingAnchor constant:-4.0],
            [valueLabel.topAnchor constraintEqualToAnchor:cell.topAnchor constant:10.0],
            [detailLabel.leadingAnchor constraintEqualToAnchor:valueLabel.leadingAnchor],
            [detailLabel.trailingAnchor constraintLessThanOrEqualToAnchor:cell.trailingAnchor constant:-4.0],
            [detailLabel.topAnchor constraintEqualToAnchor:valueLabel.bottomAnchor constant:1.0],
        ]];
        return cell;
    }

    if ([colID isEqualToString:@"action"]) {
        BOOL isActive = [model.modelID isEqualToString:_activeModelID];
        BOOL isDownloading = [model.modelID isEqualToString:_downloadingModelID];
        BOOL isDownloaded = [_modelStore isModelDownloaded:model];

        if (isDownloading) {
            int pct = (int)llround(_downloadFraction * 100.0);
            SettingsPillView *pill = [[SettingsPillView alloc] initWithString:[NSString stringWithFormat:@"%d%%…", pct]
                                                                    textColor:[SettingsTheme accentHover]
                                                                    fillColor:[SettingsTheme accentSoft]];
            return [self tableCellContainerWithView:pill leading:8.0 trailing:2.0];
        }

        if (isActive) {
            NSString *text = _modelsLoaded ? @"● Active" : @"Loading…";
            SettingsPillView *pill = [[SettingsPillView alloc] initWithString:text
                                                                    textColor:_modelsLoaded ? [SettingsTheme success] : [SettingsTheme textSecondary]
                                                                    fillColor:_modelsLoaded ? [[SettingsTheme success] colorWithAlphaComponent:0.13] : [[SettingsTheme controlBackground] colorWithAlphaComponent:0.75]];
            return [self tableCellContainerWithView:pill leading:8.0 trailing:2.0];
        }

        if (isDownloaded) {
            SettingsButton *useBtn = [SettingsButton buttonWithTitle:@"Use"
                                                               style:SettingsButtonStylePrimary
                                                              target:self
                                                              action:@selector(useModelClicked:)];
            useBtn.tag = row;

            SettingsButton *delBtn = [SettingsButton buttonWithTitle:@"✕"
                                                               style:SettingsButtonStyleIconDanger
                                                              target:self
                                                              action:@selector(deleteModelClicked:)];
            delBtn.tag = row;
            delBtn.toolTip = @"Delete downloaded model";

            NSStackView *buttons = [[NSStackView alloc] init];
            buttons.orientation = NSUserInterfaceLayoutOrientationHorizontal;
            buttons.alignment = NSLayoutAttributeCenterY;
            buttons.spacing = 4.0;
            buttons.translatesAutoresizingMaskIntoConstraints = NO;
            [buttons addArrangedSubview:useBtn];
            [buttons addArrangedSubview:delBtn];

            NSView *box = [[NSView alloc] initWithFrame:NSZeroRect];
            [box addSubview:buttons];
            [NSLayoutConstraint activateConstraints:@[
                [buttons.leadingAnchor constraintEqualToAnchor:box.leadingAnchor constant:4.0],
                [buttons.centerYAnchor constraintEqualToAnchor:box.centerYAnchor],
                [buttons.trailingAnchor constraintLessThanOrEqualToAnchor:box.trailingAnchor constant:-2.0],
            ]];
            return box;
        }

        SettingsButton *dlBtn = [SettingsButton buttonWithTitle:@"Download"
                                                          style:SettingsButtonStylePrimary
                                                         target:self
                                                         action:@selector(downloadModelClicked:)];
        dlBtn.tag = row;
        return [self tableCellContainerWithView:dlBtn leading:4.0 trailing:2.0];
    }

    return nil;
}

- (nullable NSTableRowView *)tableView:(NSTableView *)tableView rowViewForRow:(NSInteger)row {
    if (tableView == _sidebarTable) {
        return nil;
    }
    SettingsTableRowView *rowView = [[SettingsTableRowView alloc] initWithFrame:NSZeroRect];
    rowView.drawSeparator = (tableView != _historyTable);
    return rowView;
}

- (NSView *)tableCellContainerWithView:(NSView *)view leading:(CGFloat)leading trailing:(CGFloat)trailing {
    NSView *container = [[NSView alloc] initWithFrame:NSZeroRect];
    view.translatesAutoresizingMaskIntoConstraints = NO;
    [container addSubview:view];
    [NSLayoutConstraint activateConstraints:@[
        [view.leadingAnchor constraintEqualToAnchor:container.leadingAnchor constant:leading],
        [view.centerYAnchor constraintEqualToAnchor:container.centerYAnchor],
        [view.trailingAnchor constraintLessThanOrEqualToAnchor:container.trailingAnchor constant:-trailing],
    ]];
    return container;
}

- (void)tableViewSelectionDidChange:(NSNotification *)notification {
    if (notification.object == _sidebarTable) {
        NSInteger row = _sidebarTable.selectedRow;
        if (row >= 0) {
            _selectedSidebarRow = row;
            [self refreshSidebarSelectionAppearance];
            [self showSidebarPaneAtIndex:row];
        }
        return;
    }
    if (notification.object == _historyTable) {
        [self updateHistorySelectionFromTable];
    }
}

#pragma mark - History

- (void)reloadHistory {
    if (!_historyTable) return;
    TranscriptHistoryEntry *previous = _historySelectedEntry;
    _historyEntries = _historyStore.entries ?: @[];
    [_historyTable reloadData];
    [_historyTable deselectAll:nil];

    NSUInteger count = _historyEntries.count;
    _historyCountLabel.stringValue = [NSString stringWithFormat:@"%lu %@", (unsigned long)count, count == 1 ? @"recording" : @"recordings"];
    _historyClearButton.enabled = (count > 0);
    _historyEmptyLabel.hidden = (count > 0);

    if (count == 0) {
        [self updateHistorySelectionWithEntry:nil];
        return;
    }

    NSInteger row = 0;
    if (previous.entryID.length > 0) {
        for (NSUInteger i = 0; i < count; i++) {
            if ([_historyEntries[i].entryID isEqualToString:previous.entryID]) {
                row = (NSInteger)i;
                break;
            }
        }
    }
    [_historyTable selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)row] byExtendingSelection:NO];
    [self updateHistorySelectionWithEntry:_historyEntries[(NSUInteger)row]];
}

- (void)updateHistorySelectionFromTable {
    NSInteger row = _historyTable.selectedRow;
    TranscriptHistoryEntry *entry = nil;
    if (row >= 0 && row < (NSInteger)_historyEntries.count) {
        entry = _historyEntries[(NSUInteger)row];
    }
    [self updateHistorySelectionWithEntry:entry];
}

- (void)updateHistorySelectionWithEntry:(nullable TranscriptHistoryEntry *)entry {
    [self stopHistoryPlayback];
    _historySelectedEntry = entry;

    if (!entry) {
        BOOL empty = (_historyEntries.count == 0);
        _historyTimeLabel.stringValue = empty ? @"" : @"Select a transcription";
        _historyTimeLabel.toolTip = nil;
        _historyDeliveryLabel.stringValue = @"";
        _historyTextView.string = @"";
        _historyTextView.selectable = NO;
        _historyToggle.enabled = NO;
        _historyToggle.selectedSegment = 1;
        _historyDeleteButton.enabled = NO;
        [self updateHistoryAudioControls];
        return;
    }

    _historyTimeLabel.stringValue = [NSDateFormatter localizedStringFromDate:entry.createdAt
                                                                  dateStyle:NSDateFormatterLongStyle
                                                                  timeStyle:NSDateFormatterShortStyle];
    _historyTimeLabel.toolTip = _historyTimeLabel.stringValue;
    _historyDeliveryLabel.stringValue = [self historyDeliveryDescriptionForEntry:entry];
    _historyDeliveryLabel.toolTip = _historyDeliveryLabel.stringValue;
    _historyToggle.enabled = YES;
    _historyToggle.selectedSegment = 1;
    _historyTextView.selectable = YES;
    _historyTextView.string = entry.correctedText ?: @"";
    [_historyTextView scrollRangeToVisible:NSMakeRange(0, 0)];
    _historyDeleteButton.enabled = YES;
    [self updateHistoryAudioControls];
}

- (NSString *)historyDeliveryDescriptionForEntry:(TranscriptHistoryEntry *)entry {
    NSString *base;
    if (entry.deliveryOutcome == TranscriptDeliveryOutcomeCopiedToClipboard) {
        base = @"Copied to clipboard";
    } else {
        NSString *appName = entry.targetAppName.length > 0 ? entry.targetAppName : @"Unknown app";
        base = [NSString stringWithFormat:@"Pasted into %@", appName];
    }
    if (entry.targetAppBundleID.length > 0) {
        base = [base stringByAppendingFormat:@"  •  %@", entry.targetAppBundleID];
    }
    return base;
}

- (void)updateHistoryAudioControls {
    TranscriptHistoryEntry *entry = _historySelectedEntry;
    BOOL hasAudio = (entry != nil) && [_historyStore hasAudioForEntry:entry];
    BOOL playing = (_historyPlayer != nil);

    _historyPlayButton.title = playing ? @"Stop" : @"Play";
    _historyPlayButton.enabled = hasAudio;

    if (!entry || !hasAudio) {
        _historyAudioLabel.stringValue = @"No recording available";
        _historyAudioLabel.toolTip = _historyAudioLabel.stringValue;
        return;
    }
    if (entry.audioDurationSeconds > 0.0) {
        _historyAudioLabel.stringValue = playing
            ? [NSString stringWithFormat:@"Playing… • %.1fs", entry.audioDurationSeconds]
            : [NSString stringWithFormat:@"Recording • %.1fs", entry.audioDurationSeconds];
    } else {
        _historyAudioLabel.stringValue = playing ? @"Playing…" : @"Recording available";
    }
    _historyAudioLabel.toolTip = _historyAudioLabel.stringValue;
}

- (void)historyToggleChanged:(SettingsSegmentedControl *)sender {
    TranscriptHistoryEntry *entry = _historySelectedEntry;
    if (!entry) return;
    NSString *text = (sender.selectedSegment == 0) ? entry.rawText : entry.correctedText;
    _historyTextView.string = text ?: @"";
    [_historyTextView scrollRangeToVisible:NSMakeRange(0, 0)];
}

- (void)stopHistoryPlayback {
    if (_historyPlayer) {
        _historyPlayer.delegate = nil;
        [_historyPlayer stop];
        _historyPlayer = nil;
    }
    _historyPlayButton.title = @"Play";
}

- (void)historyPlayClicked:(id)sender {
    if (_historyPlayer) {
        [self stopHistoryPlayback];
        [self updateHistoryAudioControls];
        return;
    }

    TranscriptHistoryEntry *entry = _historySelectedEntry;
    if (!entry) return;
    if (![_historyStore hasAudioForEntry:entry]) {
        [self updateHistoryAudioControls];
        return;
    }
    NSURL *url = [_historyStore audioURLForEntry:entry];
    if (!url) {
        [self updateHistoryAudioControls];
        return;
    }

    NSError *error = nil;
    AVAudioPlayer *player = [[AVAudioPlayer alloc] initWithContentsOfURL:url error:&error];
    if (!player) {
        TinyLog(@"History playback failed to open %@: %@", url.lastPathComponent, error.localizedDescription ?: @"unknown error");
        [self updateHistoryAudioControls];
        return;
    }
    player.delegate = self;
    if (![player prepareToPlay]) {
        TinyLog(@"History playback failed to prepare %@", url.lastPathComponent);
        player.delegate = nil;
        [self updateHistoryAudioControls];
        return;
    }
    _historyPlayer = player;
    if (![player play]) {
        TinyLog(@"History playback failed to start %@", url.lastPathComponent);
        player.delegate = nil;
        _historyPlayer = nil;
        [self updateHistoryAudioControls];
        return;
    }
    [self updateHistoryAudioControls];
}

- (void)audioPlayerDidFinishPlaying:(AVAudioPlayer *)player successfully:(BOOL)flag {
    if (player != _historyPlayer) return;
    player.delegate = nil;
    _historyPlayer = nil;
    if (!flag) {
        TinyLog(@"History playback did not finish successfully");
    }
    [self updateHistoryAudioControls];
}

- (void)audioPlayerDecodeErrorDidOccur:(AVAudioPlayer *)player error:(nullable NSError *)error {
    if (player != _historyPlayer) return;
    player.delegate = nil;
    _historyPlayer = nil;
    TinyLog(@"History playback decode error: %@", error.localizedDescription ?: @"unknown error");
    [self updateHistoryAudioControls];
}

- (void)historyDeleteClicked:(id)sender {
    TranscriptHistoryEntry *entry = _historySelectedEntry;
    if (!entry) return;
    [self stopHistoryPlayback];
    [_historyStore removeEntryWithID:entry.entryID];
    _historySelectedEntry = nil;
    [self reloadHistory];
}

- (void)historyClearClicked:(id)sender {
    if (_historyEntries.count == 0) return;
    NSAlert *alert = [[NSAlert alloc] init];
    alert.messageText = @"Clear all transcriptions?";
    alert.informativeText = @"This permanently deletes all saved transcripts and recordings.";
    [alert addButtonWithTitle:@"Clear History"];
    [alert addButtonWithTitle:@"Cancel"];
    if (alert.buttons.count > 0) {
        alert.buttons[0].hasDestructiveAction = YES;
    }
    if ([alert runModal] != NSAlertFirstButtonReturn) return;
    [self stopHistoryPlayback];
    [_historyStore clearAllEntries];
    _historySelectedEntry = nil;
    [self reloadHistory];
}

#pragma mark - Sync & Status

- (void)populateMicrophones {
    [_micPopup removeAllItems];
    [_micPopup addItemWithTitle:@"System Default"];
    _micPopup.lastItem.representedObject = @"";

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
        [_micPopup addItemWithTitle:dev.localizedName];
        _micPopup.lastItem.representedObject = dev.uniqueID;
    }
}

- (void)syncFromSettings {
    [_optionKeyPopup selectItemWithTag:_settings.optionKeyChoice];
    _doubleTapLockCheckbox.state = _settings.doubleTapLockEnabled ? NSControlStateValueOn : NSControlStateValueOff;
    [_micGainPopup selectItemWithTag:_settings.micGainMode];
    [_insertModePopup selectItemWithTag:_settings.textInsertMode];
    [_grammarCleanupPopup selectItemWithTag:_settings.grammarCleanupMode];
    _beamControl.selectedSegment = (_settings.beamWidth <= 1) ? 1 : 0;
    _autoPunctuateCheckbox.state = _settings.autoPunctuateEnabled ? NSControlStateValueOn : NSControlStateValueOff;
    _autoCapitalizeCheckbox.state = _settings.autoCapitalizeEnabled ? NSControlStateValueOn : NSControlStateValueOff;
    _smartFormattingCheckbox.state = _settings.smartFormattingEnabled ? NSControlStateValueOn : NSControlStateValueOff;
    _nameCorrectionCheckbox.state = _settings.nameCorrectionEnabled ? NSControlStateValueOn : NSControlStateValueOff;
    _selfCorrectionCheckbox.state = _settings.selfCorrectionEnabled ? NSControlStateValueOn : NSControlStateValueOff;
    _removeFillerWordsCheckbox.state = _settings.removeFillerWords ? NSControlStateValueOn : NSControlStateValueOff;
    _hudCheckbox.state = _settings.showFloatingHUD ? NSControlStateValueOn : NSControlStateValueOff;
    _soundCheckbox.state = _settings.playFeedbackSounds ? NSControlStateValueOn : NSControlStateValueOff;
    if (@available(macOS 13.0, *)) {
        _loginItemCheckbox.hidden = NO;
        _loginItemRow.hidden = NO;
        _loginItemCheckbox.state = ([SMAppService mainAppService].status == SMAppServiceStatusEnabled)
            ? NSControlStateValueOn : NSControlStateValueOff;
    } else {
        _loginItemCheckbox.hidden = YES;
        _loginItemRow.hidden = YES;
    }

    NSString *uid = _settings.preferredInputDeviceUID;
    NSInteger matched = 0;
    if (uid.length > 0) {
        for (NSInteger i = 0; i < _micPopup.numberOfItems; i++) {
            NSString *itemUID = [_micPopup itemAtIndex:i].representedObject;
            if ([itemUID isKindOfClass:[NSString class]] && [itemUID isEqualToString:uid]) {
                matched = i;
                break;
            }
        }
    }
    [_micPopup selectItemAtIndex:matched];
    [self updateStatusLabels];
}

- (void)updateStatusLabels {
    _micStatusLabel.stringValue = _micGranted ? @"Granted" : @"Not Granted";
    _micStatusLabel.textColor = _micGranted ? [SettingsTheme success] : [SettingsTheme warning];
    _micStatusDot.layer.backgroundColor = (_micGranted ? [SettingsTheme success] : [SettingsTheme warning]).CGColor;

    _axStatusLabel.stringValue = _axGranted ? @"Granted (Cursor Typing Active)" : @"Not Granted (Clipboard Fallback)";
    _axStatusLabel.textColor = _axGranted ? [SettingsTheme success] : [SettingsTheme warning];
    _axStatusDot.layer.backgroundColor = (_axGranted ? [SettingsTheme success] : [SettingsTheme warning]).CGColor;

    ASRModelDescriptor *active = [ModelCatalog modelWithID:_activeModelID];
    NSString *modelTitle = active ? active.displayName : (_activeModelID ?: @"Default");
    _modelStatusLabel.stringValue = _modelsLoaded
        ? [NSString stringWithFormat:@"%@ (Loaded)", modelTitle]
        : [NSString stringWithFormat:@"%@ (Loading…)", modelTitle];
    _modelStatusLabel.textColor = _modelsLoaded ? [SettingsTheme textPrimary] : [SettingsTheme textSecondary];
    _modelStatusDot.layer.backgroundColor = (_modelsLoaded ? [SettingsTheme success] : [SettingsTheme warning]).CGColor;

    _grantPermsButton.hidden = (_micGranted && _axGranted);
    _benchmarkButton.enabled = (_modelsLoaded && !_benchmarkRunning);

    GrammarCleanupMode selectedGenMode = (_settings.grammarCleanupMode == GrammarCleanupModeCoeditSmall)
        ? GrammarCleanupModeCoeditSmall
        : GrammarCleanupModeT5Tiny;
    BOOL isGenSelected = (_settings.grammarCleanupMode == GrammarCleanupModeT5Tiny ||
                          _settings.grammarCleanupMode == GrammarCleanupModeCoeditSmall);
    NSString *shortName = (selectedGenMode == GrammarCleanupModeCoeditSmall) ? @"CoEdIT-Small" : @"T5-Tiny";
    NSString *sizeLabel = (selectedGenMode == GrammarCleanupModeCoeditSmall) ? @"~93 MB" : @"~35 MB";
    NSString *perfLabel = (selectedGenMode == GrammarCleanupModeCoeditSmall)
        ? @"~0.8s • High Accuracy"
        : @"~0.2s • Good Accuracy";
    BOOL genReady = [_modelStore isGrammarModelDownloadedForMode:selectedGenMode];
    _grammarCleanupPopup.toolTip = [AppSettings summaryForGrammarCleanupMode:_settings.grammarCleanupMode];

    if (_t5Downloading) {
        _t5StatusLabel.stringValue = _t5StatusMessage.length > 0 ? _t5StatusMessage : @"Downloading grammar model…";
        _t5StatusLabel.textColor = [SettingsTheme accentHover];
        _t5ActionButton.title = @"Downloading…";
        _t5ActionButton.enabled = NO;
    } else if (_t5StatusMessage.length > 0) {
        _t5StatusLabel.stringValue = _t5StatusMessage;
        _t5StatusLabel.textColor = [SettingsTheme textSecondary];
        _t5ActionButton.title = genReady
            ? [NSString stringWithFormat:@"Remove %@", shortName]
            : [NSString stringWithFormat:@"Download %@ (%@)", shortName, sizeLabel];
        _t5ActionButton.enabled = YES;
    } else if (!isGenSelected) {
        _t5StatusLabel.stringValue = [AppSettings summaryForGrammarCleanupMode:_settings.grammarCleanupMode];
        _t5StatusLabel.textColor = [SettingsTheme textSecondary];
        _t5ActionButton.title = genReady
            ? [NSString stringWithFormat:@"Remove %@", shortName]
            : [NSString stringWithFormat:@"Download %@ (%@)", shortName, sizeLabel];
        _t5ActionButton.enabled = YES;
    } else if (genReady) {
        _t5StatusLabel.stringValue = [NSString stringWithFormat:@"%@ ready (%@ • %@)", shortName, sizeLabel, perfLabel];
        _t5StatusLabel.textColor = [SettingsTheme success];
        _t5ActionButton.title = [NSString stringWithFormat:@"Remove %@", shortName];
        _t5ActionButton.enabled = YES;
    } else {
        _t5StatusLabel.stringValue = [NSString stringWithFormat:@"%@ not downloaded (%@ • %@)", shortName, sizeLabel, perfLabel];
        _t5StatusLabel.textColor = [SettingsTheme warning];
        _t5ActionButton.title = [NSString stringWithFormat:@"Download %@ (%@)", shortName, sizeLabel];
        _t5ActionButton.enabled = YES;
    }
}

#pragma mark - Actions

- (void)optionKeyChanged:(NSPopUpButton *)sender {
    _settings.optionKeyChoice = (OptionKeyChoice)sender.selectedTag;
    if (self.onSettingsChanged) self.onSettingsChanged();
}

- (void)doubleTapLockToggled:(NSButton *)sender {
    _settings.doubleTapLockEnabled = (sender.state == NSControlStateValueOn);
    if (self.onSettingsChanged) self.onSettingsChanged();
}

- (void)microphoneChanged:(NSPopUpButton *)sender {
    NSString *uid = [sender.selectedItem.representedObject isKindOfClass:[NSString class]]
        ? (NSString *)sender.selectedItem.representedObject : @"";
    _settings.preferredInputDeviceUID = uid.length > 0 ? uid : nil;
    if (self.onSettingsChanged) self.onSettingsChanged();
}

- (void)micGainChanged:(NSPopUpButton *)sender {
    _settings.micGainMode = (MicGainMode)sender.selectedTag;
    if (self.onSettingsChanged) self.onSettingsChanged();
}

- (void)insertModeChanged:(NSPopUpButton *)sender {
    _settings.textInsertMode = (TextInsertMode)sender.selectedTag;
    if (self.onSettingsChanged) self.onSettingsChanged();
}

- (void)beamChanged:(SettingsSegmentedControl *)sender {
    _settings.beamWidth = (sender.selectedSegment == 1) ? 1 : 4;
    if (self.onSettingsChanged) self.onSettingsChanged();
}

- (void)grammarCleanupChanged:(NSPopUpButton *)sender {
    GrammarCleanupMode mode = (GrammarCleanupMode)sender.selectedTag;
    _settings.grammarCleanupMode = mode;
    _t5StatusMessage = nil;
    [self updateStatusLabels];
    BOOL isGen = (mode == GrammarCleanupModeT5Tiny || mode == GrammarCleanupModeCoeditSmall);
    if (isGen && ![_modelStore isGrammarModelDownloadedForMode:mode] && !_t5Downloading) {
        if (self.onDownloadGrammarModel) {
            self.onDownloadGrammarModel(mode);
        } else if (mode == GrammarCleanupModeT5Tiny && self.onDownloadT5Grammar) {
            self.onDownloadT5Grammar();
        }
    }
    if (self.onSettingsChanged) self.onSettingsChanged();
}

- (void)t5ActionClicked:(id)sender {
    if (_t5Downloading) return;
    GrammarCleanupMode targetMode = (_settings.grammarCleanupMode == GrammarCleanupModeCoeditSmall)
        ? GrammarCleanupModeCoeditSmall
        : GrammarCleanupModeT5Tiny;
    if ([_modelStore isGrammarModelDownloadedForMode:targetMode]) {
        if (self.onDeleteGrammarModel) {
            self.onDeleteGrammarModel(targetMode);
        } else if (self.onDeleteT5Grammar) {
            self.onDeleteT5Grammar();
        }
    } else {
        if (self.onDownloadGrammarModel) {
            self.onDownloadGrammarModel(targetMode);
        } else if (self.onDownloadT5Grammar) {
            self.onDownloadT5Grammar();
        }
    }
}

- (void)removeFillerWordsToggled:(NSButton *)sender {
    _settings.removeFillerWords = (sender.state == NSControlStateValueOn);
    if (self.onSettingsChanged) self.onSettingsChanged();
}

- (void)autoPunctuateToggled:(NSButton *)sender {
    _settings.autoPunctuateEnabled = (sender.state == NSControlStateValueOn);
    if (self.onSettingsChanged) self.onSettingsChanged();
}

- (void)autoCapitalizeToggled:(NSButton *)sender {
    _settings.autoCapitalizeEnabled = (sender.state == NSControlStateValueOn);
    if (self.onSettingsChanged) self.onSettingsChanged();
}

- (void)smartFormattingToggled:(NSButton *)sender {
    _settings.smartFormattingEnabled = (sender.state == NSControlStateValueOn);
    if (self.onSettingsChanged) self.onSettingsChanged();
}

- (void)nameCorrectionToggled:(NSButton *)sender {
    _settings.nameCorrectionEnabled = (sender.state == NSControlStateValueOn);
    if (self.onSettingsChanged) self.onSettingsChanged();
}

- (void)selfCorrectionToggled:(NSButton *)sender {
    _settings.selfCorrectionEnabled = (sender.state == NSControlStateValueOn);
    if (self.onSettingsChanged) self.onSettingsChanged();
}

- (void)hudToggled:(NSButton *)sender {
    _settings.showFloatingHUD = (sender.state == NSControlStateValueOn);
    if (self.onSettingsChanged) self.onSettingsChanged();
}

- (void)soundToggled:(NSButton *)sender {
    _settings.playFeedbackSounds = (sender.state == NSControlStateValueOn);
    if (self.onSettingsChanged) self.onSettingsChanged();
}

- (void)loginItemToggled:(NSButton *)sender {
    if (@available(macOS 13.0, *)) {
        SMAppService *service = [SMAppService mainAppService];
        NSError *err = nil;
        BOOL ok = (sender.state == NSControlStateValueOn)
            ? [service registerAndReturnError:&err]
            : [service unregisterAndReturnError:&err];
        if (!ok) {
            sender.state = (service.status == SMAppServiceStatusEnabled) ? NSControlStateValueOn : NSControlStateValueOff;
        }
    }
}

- (void)grantPermissionsClicked:(id)sender {
    if (self.onRequestPermissions) self.onRequestPermissions();
}

- (void)reloadModelsClicked:(id)sender {
    if (self.onReloadModels) self.onReloadModels();
}

- (void)openModelsFolderClicked:(id)sender {
    [[NSFileManager defaultManager] createDirectoryAtURL:_modelStore.modelsDirectory withIntermediateDirectories:YES attributes:nil error:nil];
    [[NSWorkspace sharedWorkspace] openURL:_modelStore.modelsDirectory];
}

- (void)downloadModelClicked:(NSButton *)sender {
    NSInteger idx = sender.tag;
    if (idx < 0 || idx >= (NSInteger)_filteredModels.count) return;
    if (self.onDownloadModel) self.onDownloadModel(_filteredModels[(NSUInteger)idx]);
}

- (void)useModelClicked:(NSButton *)sender {
    NSInteger idx = sender.tag;
    if (idx < 0 || idx >= (NSInteger)_filteredModels.count) return;
    if (self.onSelectModel) self.onSelectModel(_filteredModels[(NSUInteger)idx]);
}

- (void)deleteModelClicked:(NSButton *)sender {
    NSInteger idx = sender.tag;
    if (idx < 0 || idx >= (NSInteger)_filteredModels.count) return;
    if (self.onDeleteModel) self.onDeleteModel(_filteredModels[(NSUInteger)idx]);
}

- (void)benchmarkClicked:(id)sender {
    if (self.onBenchmarkActiveModel) self.onBenchmarkActiveModel();
}

- (void)addDictionaryEntryClicked:(id)sender {
    NSString *rep = [_dictReplaceField.stringValue stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (rep.length == 0) return;
    NSString *spoken = [_dictSpokenField.stringValue stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    DictionaryEntry *entry = [[DictionaryEntry alloc] initWithSpokenPattern:spoken replacement:rep];
    [_settings addDictionaryEntry:entry];
    _dictEntries = _settings.dictionaryEntries;
    _dictSpokenField.stringValue = @"";
    _dictReplaceField.stringValue = @"";
    [_dictTable reloadData];
    if (self.onSettingsChanged) self.onSettingsChanged();
}

- (void)deleteDictionaryEntryClicked:(NSButton *)sender {
    NSInteger idx = sender.tag;
    if (idx < 0 || idx >= (NSInteger)_dictEntries.count) return;
    [_settings removeDictionaryEntryAtIndex:(NSUInteger)idx];
    _dictEntries = _settings.dictionaryEntries;
    [_dictTable reloadData];
    if (self.onSettingsChanged) self.onSettingsChanged();
}

#pragma mark - UI Helpers

- (void)addFullWidthView:(NSView *)view toStack:(NSStackView *)stack {
    [stack addArrangedSubview:view];
    [view.widthAnchor constraintEqualToAnchor:stack.widthAnchor].active = YES;
}

- (NSView *)pageHeaderWithTitle:(NSString *)title subtitle:(NSString *)subtitle {
    NSView *header = [[NSView alloc] initWithFrame:NSZeroRect];
    header.translatesAutoresizingMaskIntoConstraints = NO;

    NSTextField *titleLabel = [SettingsTheme labelWithString:title
                                                        font:[SettingsTheme fontOfSize:22.0 weight:NSFontWeightSemibold]
                                                       color:[SettingsTheme textPrimary]];
    titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;

    NSTextField *subtitleLabel = [SettingsTheme wrappingLabelWithString:subtitle
                                                                   font:[SettingsTheme fontOfSize:12.0 weight:NSFontWeightRegular]
                                                                  color:[SettingsTheme textSecondary]];
    subtitleLabel.maximumNumberOfLines = 0;
    subtitleLabel.lineBreakMode = NSLineBreakByWordWrapping;

    [header addSubview:titleLabel];
    [header addSubview:subtitleLabel];
    [NSLayoutConstraint activateConstraints:@[
        [titleLabel.leadingAnchor constraintEqualToAnchor:header.leadingAnchor],
        [titleLabel.trailingAnchor constraintLessThanOrEqualToAnchor:header.trailingAnchor],
        [titleLabel.topAnchor constraintEqualToAnchor:header.topAnchor],

        [subtitleLabel.leadingAnchor constraintEqualToAnchor:header.leadingAnchor],
        [subtitleLabel.trailingAnchor constraintEqualToAnchor:header.trailingAnchor],
        [subtitleLabel.topAnchor constraintEqualToAnchor:titleLabel.bottomAnchor constant:4.0],
        [subtitleLabel.bottomAnchor constraintEqualToAnchor:header.bottomAnchor],
    ]];
    return header;
}

- (SettingsCardView *)cardWithTitle:(NSString *)title
                           subtitle:(NSString *)subtitle
                             symbol:(NSString *)symbol
                       contentViews:(NSArray<NSView *> *)contentViews {
    SettingsCardView *card = [[SettingsCardView alloc] initWithFrame:NSZeroRect];
    card.translatesAutoresizingMaskIntoConstraints = NO;

    NSStackView *contentStack = [[NSStackView alloc] init];
    contentStack.orientation = NSUserInterfaceLayoutOrientationVertical;
    contentStack.alignment = NSLayoutAttributeLeading;
    contentStack.spacing = 12;
    contentStack.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:contentStack];
    [NSLayoutConstraint activateConstraints:@[
        [contentStack.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:16.0],
        [contentStack.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-16.0],
        [contentStack.topAnchor constraintEqualToAnchor:card.topAnchor constant:16.0],
        [contentStack.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-16.0],
    ]];

    NSView *header = [[NSView alloc] initWithFrame:NSZeroRect];
    header.translatesAutoresizingMaskIntoConstraints = NO;

    SettingsSymbolTileView *tile = [[SettingsSymbolTileView alloc] initWithSymbolName:symbol];
    NSTextField *titleLabel = [SettingsTheme labelWithString:title
                                                        font:[SettingsTheme fontOfSize:13.5 weight:NSFontWeightSemibold]
                                                       color:[SettingsTheme textPrimary]];
    titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    NSTextField *subtitleLabel = [SettingsTheme wrappingLabelWithString:subtitle
                                                                   font:[SettingsTheme fontOfSize:11.5 weight:NSFontWeightRegular]
                                                                  color:[SettingsTheme textSecondary]];
    subtitleLabel.maximumNumberOfLines = 0;
    subtitleLabel.lineBreakMode = NSLineBreakByWordWrapping;

    [header addSubview:tile];
    [header addSubview:titleLabel];
    [header addSubview:subtitleLabel];
    [NSLayoutConstraint activateConstraints:@[
        [header.heightAnchor constraintGreaterThanOrEqualToConstant:28.0],

        [tile.leadingAnchor constraintEqualToAnchor:header.leadingAnchor],
        [tile.centerYAnchor constraintEqualToAnchor:header.centerYAnchor],
        [tile.topAnchor constraintGreaterThanOrEqualToAnchor:header.topAnchor],

        [titleLabel.leadingAnchor constraintEqualToAnchor:tile.trailingAnchor constant:11.0],
        [titleLabel.trailingAnchor constraintLessThanOrEqualToAnchor:header.trailingAnchor],
        [titleLabel.topAnchor constraintEqualToAnchor:header.topAnchor],

        [subtitleLabel.leadingAnchor constraintEqualToAnchor:titleLabel.leadingAnchor],
        [subtitleLabel.trailingAnchor constraintEqualToAnchor:header.trailingAnchor],
        [subtitleLabel.topAnchor constraintEqualToAnchor:titleLabel.bottomAnchor constant:2.0],
        [subtitleLabel.bottomAnchor constraintEqualToAnchor:header.bottomAnchor],
    ]];

    [self addFullWidthView:header toStack:contentStack];
    for (NSView *view in contentViews) {
        [self addFullWidthView:view toStack:contentStack];
    }
    return card;
}

- (NSView *)rowWithTitle:(NSString *)title
                subtitle:(nullable NSString *)subtitle
                 control:(NSView *)control
            controlWidth:(CGFloat)controlWidth {
    NSStackView *textStack = [[NSStackView alloc] init];
    textStack.orientation = NSUserInterfaceLayoutOrientationVertical;
    textStack.alignment = NSLayoutAttributeLeading;
    textStack.spacing = 2;
    textStack.translatesAutoresizingMaskIntoConstraints = NO;

    NSTextField *titleLabel = [SettingsTheme labelWithString:title
                                                        font:[SettingsTheme fontOfSize:12.5 weight:NSFontWeightMedium]
                                                       color:[SettingsTheme textPrimary]];
    titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    titleLabel.toolTip = title;
    [textStack addArrangedSubview:titleLabel];

    if (subtitle.length > 0) {
        NSTextField *subtitleLabel = [SettingsTheme labelWithString:subtitle
                                                               font:[SettingsTheme fontOfSize:11.5 weight:NSFontWeightRegular]
                                                              color:[SettingsTheme textSecondary]];
        subtitleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        subtitleLabel.toolTip = subtitle;
        [subtitleLabel setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow
                                               forOrientation:NSLayoutConstraintOrientationHorizontal];
        [textStack addArrangedSubview:subtitleLabel];
    }

    [textStack setContentHuggingPriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    [textStack setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];

    NSStackView *row = [[NSStackView alloc] init];
    row.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    row.alignment = NSLayoutAttributeCenterY;
    row.spacing = 16.0;
    row.translatesAutoresizingMaskIntoConstraints = NO;
    [row addArrangedSubview:textStack];
    [row addArrangedSubview:control];

    [control setContentHuggingPriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
    [control setContentCompressionResistancePriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
    if (controlWidth > 0.0) {
        [control.widthAnchor constraintEqualToConstant:controlWidth].active = YES;
    }
    return row;
}

- (NSView *)statusRowWithTitle:(NSString *)title label:(NSTextField *)label dot:(NSView *)dot {
    NSStackView *value = [[NSStackView alloc] init];
    value.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    value.alignment = NSLayoutAttributeCenterY;
    value.spacing = 7.0;
    value.translatesAutoresizingMaskIntoConstraints = NO;
    [value addArrangedSubview:dot];
    [value addArrangedSubview:label];
    [label setContentHuggingPriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    [label setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    return [self rowWithTitle:title subtitle:nil control:value controlWidth:0.0];
}

- (NSView *)statusDot {
    NSView *dot = [[NSView alloc] initWithFrame:NSZeroRect];
    dot.translatesAutoresizingMaskIntoConstraints = NO;
    dot.wantsLayer = YES;
    dot.layer.cornerRadius = 4.0;
    dot.layer.backgroundColor = [SettingsTheme textMuted].CGColor;
    [dot.widthAnchor constraintEqualToConstant:8.0].active = YES;
    [dot.heightAnchor constraintEqualToConstant:8.0].active = YES;
    return dot;
}

- (NSView *)leadingAlignedContainerForView:(NSView *)view {
    NSView *container = [[NSView alloc] initWithFrame:NSZeroRect];
    container.translatesAutoresizingMaskIntoConstraints = NO;
    view.translatesAutoresizingMaskIntoConstraints = NO;
    [container addSubview:view];
    [NSLayoutConstraint activateConstraints:@[
        [view.leadingAnchor constraintEqualToAnchor:container.leadingAnchor],
        [view.topAnchor constraintEqualToAnchor:container.topAnchor],
        [view.bottomAnchor constraintEqualToAnchor:container.bottomAnchor],
        [view.trailingAnchor constraintLessThanOrEqualToAnchor:container.trailingAnchor],
    ]];
    return container;
}

- (void)configureTextField:(NSTextField *)field placeholder:(NSString *)placeholder {
    field.bezeled = NO;
    field.bordered = NO;
    field.drawsBackground = NO;
    field.focusRingType = NSFocusRingTypeNone;
    field.font = [SettingsTheme fontOfSize:12.5 weight:NSFontWeightRegular];
    field.textColor = [SettingsTheme textPrimary];
    field.translatesAutoresizingMaskIntoConstraints = NO;
    field.placeholderAttributedString = [[NSAttributedString alloc] initWithString:placeholder attributes:@{
        NSFontAttributeName: [SettingsTheme fontOfSize:12.5 weight:NSFontWeightRegular],
        NSForegroundColorAttributeName: [SettingsTheme textMuted],
    }];
    field.cell.scrollable = YES;
    field.cell.wraps = NO;
    field.cell.usesSingleLineMode = YES;
}

@end
