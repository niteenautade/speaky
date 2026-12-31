#import "SettingsWindowController.h"
#import "ModelCatalog.h"
#import <AVFoundation/AVFoundation.h>
#import <ServiceManagement/ServiceManagement.h>

@interface SettingsWindowController () <NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate>
@end

@implementation SettingsWindowController {
    AppSettings *_settings;
    ModelStore *_modelStore;
    NSArray<ASRModelDescriptor *> *_allModels;
    NSArray<ASRModelDescriptor *> *_filteredModels;

    NSTabView *_tabView;

    // General tab
    NSPopUpButton *_optionKeyPopup;
    NSButton *_doubleTapLockCheckbox;
    NSPopUpButton *_micPopup;
    NSPopUpButton *_micGainPopup;
    NSPopUpButton *_insertModePopup;
    NSSegmentedControl *_beamControl;
    NSPopUpButton *_grammarCleanupPopup;
    NSButton *_t5ActionButton;
    NSTextField *_t5StatusLabel;
    NSButton *_autoPunctuateCheckbox;
    NSButton *_autoCapitalizeCheckbox;
    NSButton *_nameCorrectionCheckbox;
    NSButton *_selfCorrectionCheckbox;
    NSButton *_removeFillerWordsCheckbox;
    NSButton *_hudCheckbox;
    NSButton *_soundCheckbox;
    NSButton *_loginItemCheckbox;

    NSTextField *_micStatusLabel;
    NSTextField *_axStatusLabel;
    NSTextField *_modelStatusLabel;
    NSButton *_grantPermsButton;
    NSButton *_reloadModelsButton;

    // Models tab
    NSSearchField *_modelSearchField;
    NSTableView *_modelsTable;
    NSTextField *_modelsFooterLabel;
    NSButton *_benchmarkButton;

    // Dictionary tab
    NSTextField *_dictSpokenField;
    NSTextField *_dictReplaceField;
    NSTableView *_dictTable;
    NSArray<DictionaryEntry *> *_dictEntries;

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

- (instancetype)initWithSettings:(AppSettings *)settings modelStore:(ModelStore *)modelStore {
    NSWindow *window = [[NSWindow alloc]
        initWithContentRect:NSMakeRect(0, 0, 620, 680)
                  styleMask:(NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable)
                    backing:NSBackingStoreBuffered
                      defer:NO];
    window.title = @"Speaky Settings";
    window.releasedWhenClosed = NO;

    self = [super initWithWindow:window];
    if (self) {
        _settings = settings;
        _modelStore = modelStore;
        _allModels = [ModelCatalog allModels];
        _filteredModels = _allModels;
        _dictEntries = settings.dictionaryEntries;
        _activeModelID = settings.selectedModelID;
        window.delegate = self;
        [self buildUI];
        [self syncFromSettings];
    }
    return self;
}

- (void)showAndFocus {
    [self populateMicrophones];
    [self syncFromSettings];
    _dictEntries = _settings.dictionaryEntries;
    [_modelsTable reloadData];
    [_dictTable reloadData];
    if (!self.window.isVisible) {
        [self.window center];
    }
    [NSApp activateIgnoringOtherApps:YES];
    [self showWindow:nil];
    [self.window makeKeyAndOrderFront:nil];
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
    NSView *content = self.window.contentView;

    NSImage *appIcon = [[NSBundle mainBundle] imageForResource:@"AppIcon"] ?: [NSApp applicationIconImage];
    NSImageView *iconView = [[NSImageView alloc] initWithFrame:NSMakeRect(0, 0, 48, 48)];
    iconView.image = appIcon;
    iconView.imageScaling = NSImageScaleProportionallyUpOrDown;
    iconView.translatesAutoresizingMaskIntoConstraints = NO;
    [content addSubview:iconView];

    NSTextField *appNameLabel = [NSTextField labelWithString:@"Speaky"];
    appNameLabel.font = [NSFont systemFontOfSize:17 weight:NSFontWeightBold];
    appNameLabel.translatesAutoresizingMaskIntoConstraints = NO;

    NSString *version = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"1.0.0";
    NSTextField *appSubLabel = [NSTextField labelWithString:[NSString stringWithFormat:@"Offline push-to-talk dictation  •  v%@", version]];
    appSubLabel.font = [NSFont systemFontOfSize:12];
    appSubLabel.textColor = [NSColor secondaryLabelColor];
    appSubLabel.translatesAutoresizingMaskIntoConstraints = NO;

    NSStackView *titleStack = [[NSStackView alloc] init];
    titleStack.orientation = NSUserInterfaceLayoutOrientationVertical;
    titleStack.alignment = NSLayoutAttributeLeading;
    titleStack.spacing = 2;
    titleStack.translatesAutoresizingMaskIntoConstraints = NO;
    [titleStack addArrangedSubview:appNameLabel];
    [titleStack addArrangedSubview:appSubLabel];
    [content addSubview:titleStack];

    _tabView = [[NSTabView alloc] initWithFrame:content.bounds];
    _tabView.translatesAutoresizingMaskIntoConstraints = NO;
    [content addSubview:_tabView];

    [NSLayoutConstraint activateConstraints:@[
        [iconView.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:18],
        [iconView.topAnchor constraintEqualToAnchor:content.topAnchor constant:14],
        [iconView.widthAnchor constraintEqualToConstant:48],
        [iconView.heightAnchor constraintEqualToConstant:48],

        [titleStack.leadingAnchor constraintEqualToAnchor:iconView.trailingAnchor constant:12],
        [titleStack.centerYAnchor constraintEqualToAnchor:iconView.centerYAnchor],
        [titleStack.trailingAnchor constraintLessThanOrEqualToAnchor:content.trailingAnchor constant:-18],

        [_tabView.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:14],
        [_tabView.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-14],
        [_tabView.topAnchor constraintEqualToAnchor:iconView.bottomAnchor constant:12],
        [_tabView.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-14],
    ]];

    NSTabViewItem *generalItem = [[NSTabViewItem alloc] initWithIdentifier:@"general"];
    generalItem.label = @"General";
    [self buildGeneralTabInView:generalItem.view];
    [_tabView addTabViewItem:generalItem];

    NSTabViewItem *modelsItem = [[NSTabViewItem alloc] initWithIdentifier:@"models"];
    modelsItem.label = @"Models";
    [self buildModelsTabInView:modelsItem.view];
    [_tabView addTabViewItem:modelsItem];

    NSTabViewItem *dictItem = [[NSTabViewItem alloc] initWithIdentifier:@"dictionary"];
    dictItem.label = @"Dictionary";
    [self buildDictionaryTabInView:dictItem.view];
    [_tabView addTabViewItem:dictItem];
}

- (void)buildGeneralTabInView:(NSView *)container {
    NSStackView *root = [[NSStackView alloc] init];
    root.orientation = NSUserInterfaceLayoutOrientationVertical;
    root.alignment = NSLayoutAttributeLeading;
    root.spacing = 14;
    root.edgeInsets = NSEdgeInsetsMake(16, 18, 16, 18);
    root.translatesAutoresizingMaskIntoConstraints = NO;
    [container addSubview:root];

    [NSLayoutConstraint activateConstraints:@[
        [root.leadingAnchor constraintEqualToAnchor:container.leadingAnchor],
        [root.trailingAnchor constraintEqualToAnchor:container.trailingAnchor],
        [root.topAnchor constraintEqualToAnchor:container.topAnchor],
        [root.bottomAnchor constraintEqualToAnchor:container.bottomAnchor],
    ]];

    [root addArrangedSubview:[self sectionTitle:@"Push-to-Talk & Audio"]];

    _optionKeyPopup = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    OptionKeyChoice choices[] = {OptionKeyChoiceEither, OptionKeyChoiceRightOnly, OptionKeyChoiceLeftOnly};
    for (size_t i = 0; i < 3; i++) {
        [_optionKeyPopup addItemWithTitle:[AppSettings displayNameForOptionKeyChoice:choices[i]]];
        _optionKeyPopup.lastItem.tag = choices[i];
    }
    _optionKeyPopup.target = self;
    _optionKeyPopup.action = @selector(optionKeyChanged:);

    _doubleTapLockCheckbox = [NSButton checkboxWithTitle:@"Double-tap Option (⌥) to lock hands-free dictation"
                                                  target:self
                                                  action:@selector(doubleTapLockToggled:)];

    _micPopup = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    _micPopup.target = self;
    _micPopup.action = @selector(microphoneChanged:);
    [self populateMicrophones];

    _micGainPopup = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    MicGainMode gainModes[] = {MicGainModeAuto, MicGainModeHighBoost, MicGainModeOff};
    for (size_t i = 0; i < 3; i++) {
        [_micGainPopup addItemWithTitle:[AppSettings displayNameForMicGainMode:gainModes[i]]];
        _micGainPopup.lastItem.tag = gainModes[i];
    }
    _micGainPopup.target = self;
    _micGainPopup.action = @selector(micGainChanged:);

    NSGridView *inputGrid = [NSGridView gridViewWithViews:@[
        @[[self fieldLabel:@"Trigger Key:"], _optionKeyPopup],
        @[[self fieldLabel:@""], _doubleTapLockCheckbox],
        @[[self fieldLabel:@"Microphone:"], _micPopup],
        @[[self fieldLabel:@"Mic Sensitivity:"], _micGainPopup]
    ]];
    inputGrid.columnSpacing = 12;
    inputGrid.rowSpacing = 10;
    [inputGrid columnAtIndex:0].xPlacement = NSGridCellPlacementTrailing;
    [inputGrid columnAtIndex:0].width = 125;
    [root addArrangedSubview:inputGrid];

    [root addArrangedSubview:[self separatorLine]];
    [root addArrangedSubview:[self sectionTitle:@"Dictation & Feedback"]];

    _insertModePopup = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    TextInsertMode modes[] = {TextInsertModeDirectTyping, TextInsertModeClipboardPaste};
    for (size_t i = 0; i < 2; i++) {
        [_insertModePopup addItemWithTitle:[AppSettings displayNameForTextInsertMode:modes[i]]];
        _insertModePopup.lastItem.tag = modes[i];
    }
    _insertModePopup.target = self;
    _insertModePopup.action = @selector(insertModeChanged:);

    _beamControl = [NSSegmentedControl segmentedControlWithLabels:@[@"Balanced (Beam 4)", @"Fastest (Greedy)"]
                                                     trackingMode:NSSegmentSwitchTrackingSelectOne
                                                           target:self
                                                           action:@selector(beamChanged:)];

    _grammarCleanupPopup = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    GrammarCleanupMode cleanupModes[] = {
        GrammarCleanupModeNone,
        GrammarCleanupModeHarper,
        GrammarCleanupModeT5Tiny,
    };
    for (size_t i = 0; i < 3; i++) {
        [_grammarCleanupPopup addItemWithTitle:[AppSettings displayNameForGrammarCleanupMode:cleanupModes[i]]];
        _grammarCleanupPopup.lastItem.tag = cleanupModes[i];
    }
    _grammarCleanupPopup.target = self;
    _grammarCleanupPopup.action = @selector(grammarCleanupChanged:);

    _t5StatusLabel = [NSTextField labelWithString:@""];
    _t5StatusLabel.font = [NSFont systemFontOfSize:11];
    _t5StatusLabel.textColor = [NSColor secondaryLabelColor];

    _t5ActionButton = [NSButton buttonWithTitle:@"Download T5 Model" target:self action:@selector(t5ActionClicked:)];
    _t5ActionButton.controlSize = NSControlSizeSmall;
    _t5ActionButton.bezelStyle = NSBezelStyleRounded;

    NSStackView *t5Row = [[NSStackView alloc] init];
    t5Row.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    t5Row.spacing = 8;
    [t5Row addArrangedSubview:_t5StatusLabel];
    [t5Row addArrangedSubview:_t5ActionButton];

    _autoPunctuateCheckbox = [NSButton checkboxWithTitle:@"Insert punctuation (spoken cues & sentence endings)"
                                                  target:self
                                                  action:@selector(autoPunctuateToggled:)];
    _autoCapitalizeCheckbox = [NSButton checkboxWithTitle:@"Auto-capitalize sentences and \"I\""
                                                   target:self
                                                   action:@selector(autoCapitalizeToggled:)];
    _nameCorrectionCheckbox = [NSButton checkboxWithTitle:@"Correct names using personal vocabulary (Dictionary)"
                                                   target:self
                                                   action:@selector(nameCorrectionToggled:)];
    _selfCorrectionCheckbox = [NSButton checkboxWithTitle:@"Detect spoken self-corrections (scratch that, wait no…)"
                                                   target:self
                                                   action:@selector(selfCorrectionToggled:)];
    _removeFillerWordsCheckbox = [NSButton checkboxWithTitle:@"Remove filler words (um, uh, er, hmm, you know…)"
                                                      target:self
                                                      action:@selector(removeFillerWordsToggled:)];
    _hudCheckbox = [NSButton checkboxWithTitle:@"Show floating pill HUD while dictating"
                                        target:self
                                        action:@selector(hudToggled:)];
    _soundCheckbox = [NSButton checkboxWithTitle:@"Play start and completion sounds"
                                          target:self
                                          action:@selector(soundToggled:)];
    _loginItemCheckbox = [NSButton checkboxWithTitle:@"Launch Speaky automatically at login"
                                              target:self
                                              action:@selector(loginItemToggled:)];

    NSGridView *outputGrid = [NSGridView gridViewWithViews:@[
        @[[self fieldLabel:@"Text Insertion:"], _insertModePopup],
        @[[self fieldLabel:@"Decoding Speed:"], _beamControl],
        @[[self fieldLabel:@"Grammar Cleanup:"], _grammarCleanupPopup],
        @[[self fieldLabel:@""], t5Row],
        @[[self fieldLabel:@""], _autoPunctuateCheckbox],
        @[[self fieldLabel:@""], _autoCapitalizeCheckbox],
        @[[self fieldLabel:@""], _nameCorrectionCheckbox],
        @[[self fieldLabel:@""], _selfCorrectionCheckbox],
        @[[self fieldLabel:@""], _removeFillerWordsCheckbox],
        @[[self fieldLabel:@""], _hudCheckbox],
        @[[self fieldLabel:@""], _soundCheckbox],
        @[[self fieldLabel:@""], _loginItemCheckbox]
    ]];
    outputGrid.columnSpacing = 12;
    outputGrid.rowSpacing = 10;
    [outputGrid columnAtIndex:0].xPlacement = NSGridCellPlacementTrailing;
    [outputGrid columnAtIndex:0].width = 125;
    [root addArrangedSubview:outputGrid];

    [root addArrangedSubview:[self separatorLine]];
    [root addArrangedSubview:[self sectionTitle:@"System & Models"]];

    _micStatusLabel = [NSTextField labelWithString:@"Checking…"];
    _axStatusLabel = [NSTextField labelWithString:@"Checking…"];
    _modelStatusLabel = [NSTextField labelWithString:@"Checking…"];

    _grantPermsButton = [NSButton buttonWithTitle:@"Grant Permissions…" target:self action:@selector(grantPermissionsClicked:)];
    _reloadModelsButton = [NSButton buttonWithTitle:@"Reload Active Model" target:self action:@selector(reloadModelsClicked:)];
    NSButton *openFolderButton = [NSButton buttonWithTitle:@"Open Models Folder" target:self action:@selector(openModelsFolderClicked:)];

    NSStackView *actionRow = [[NSStackView alloc] init];
    actionRow.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    actionRow.spacing = 8;
    [actionRow addArrangedSubview:_grantPermsButton];
    [actionRow addArrangedSubview:_reloadModelsButton];
    [actionRow addArrangedSubview:openFolderButton];

    NSGridView *statusGrid = [NSGridView gridViewWithViews:@[
        @[[self fieldLabel:@"Microphone:"], _micStatusLabel],
        @[[self fieldLabel:@"Accessibility:"], _axStatusLabel],
        @[[self fieldLabel:@"Active Model:"], _modelStatusLabel],
        @[[self fieldLabel:@""], actionRow]
    ]];
    statusGrid.columnSpacing = 12;
    statusGrid.rowSpacing = 8;
    [statusGrid columnAtIndex:0].xPlacement = NSGridCellPlacementTrailing;
    [statusGrid columnAtIndex:0].width = 125;
    [root addArrangedSubview:statusGrid];
}

- (void)buildModelsTabInView:(NSView *)container {
    NSTextField *hint = [NSTextField wrappingLabelWithString:@"Download open-source ASR models (tinyasr & whisper.cpp) and switch anytime. Speed updates with real measured × realtime (RT) on your Mac as you dictate or test."];
    hint.font = [NSFont systemFontOfSize:12];
    hint.textColor = [NSColor secondaryLabelColor];
    hint.translatesAutoresizingMaskIntoConstraints = NO;
    [container addSubview:hint];

    _modelSearchField = [[NSSearchField alloc] initWithFrame:NSZeroRect];
    _modelSearchField.placeholderString = @"Search models by name, engine, language, or speed…";
    _modelSearchField.delegate = self;
    _modelSearchField.target = self;
    _modelSearchField.action = @selector(searchChanged:);
    _modelSearchField.translatesAutoresizingMaskIntoConstraints = NO;
    [container addSubview:_modelSearchField];

    _modelsTable = [[NSTableView alloc] initWithFrame:NSZeroRect];
    _modelsTable.dataSource = self;
    _modelsTable.delegate = self;
    _modelsTable.rowHeight = 42.0;
    _modelsTable.usesAlternatingRowBackgroundColors = YES;
    _modelsTable.selectionHighlightStyle = NSTableViewSelectionHighlightStyleNone;
    _modelsTable.intercellSpacing = NSMakeSize(8, 2);

    NSTableColumn *nameCol = [[NSTableColumn alloc] initWithIdentifier:@"model"];
    nameCol.title = @"Model";
    nameCol.width = 225;
    [_modelsTable addTableColumn:nameCol];

    NSTableColumn *sizeCol = [[NSTableColumn alloc] initWithIdentifier:@"size"];
    sizeCol.title = @"Size";
    sizeCol.width = 68;
    [_modelsTable addTableColumn:sizeCol];

    NSTableColumn *speedCol = [[NSTableColumn alloc] initWithIdentifier:@"speed"];
    speedCol.title = @"Speed";
    speedCol.width = 148;
    [_modelsTable addTableColumn:speedCol];

    NSTableColumn *actionCol = [[NSTableColumn alloc] initWithIdentifier:@"action"];
    actionCol.title = @"Action";
    actionCol.width = 115;
    [_modelsTable addTableColumn:actionCol];

    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSZeroRect];
    scroll.documentView = _modelsTable;
    scroll.hasVerticalScroller = YES;
    scroll.borderType = NSBezelBorder;
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [container addSubview:scroll];

    _benchmarkButton = [NSButton buttonWithTitle:@"Test Active Model Speed" target:self action:@selector(benchmarkClicked:)];
    _benchmarkButton.translatesAutoresizingMaskIntoConstraints = NO;
    [container addSubview:_benchmarkButton];

    _modelsFooterLabel = [NSTextField labelWithString:@""];
    _modelsFooterLabel.font = [NSFont systemFontOfSize:11.5];
    _modelsFooterLabel.textColor = [NSColor secondaryLabelColor];
    _modelsFooterLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    _modelsFooterLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [container addSubview:_modelsFooterLabel];

    [NSLayoutConstraint activateConstraints:@[
        [hint.leadingAnchor constraintEqualToAnchor:container.leadingAnchor constant:14],
        [hint.trailingAnchor constraintEqualToAnchor:container.trailingAnchor constant:-14],
        [hint.topAnchor constraintEqualToAnchor:container.topAnchor constant:12],

        [_modelSearchField.leadingAnchor constraintEqualToAnchor:container.leadingAnchor constant:14],
        [_modelSearchField.trailingAnchor constraintEqualToAnchor:container.trailingAnchor constant:-14],
        [_modelSearchField.topAnchor constraintEqualToAnchor:hint.bottomAnchor constant:8],

        [scroll.leadingAnchor constraintEqualToAnchor:container.leadingAnchor constant:14],
        [scroll.trailingAnchor constraintEqualToAnchor:container.trailingAnchor constant:-14],
        [scroll.topAnchor constraintEqualToAnchor:_modelSearchField.bottomAnchor constant:8],
        [scroll.bottomAnchor constraintEqualToAnchor:_benchmarkButton.topAnchor constant:-12],

        [_benchmarkButton.leadingAnchor constraintEqualToAnchor:container.leadingAnchor constant:14],
        [_benchmarkButton.bottomAnchor constraintEqualToAnchor:container.bottomAnchor constant:-12],

        [_modelsFooterLabel.leadingAnchor constraintEqualToAnchor:_benchmarkButton.trailingAnchor constant:12],
        [_modelsFooterLabel.trailingAnchor constraintEqualToAnchor:container.trailingAnchor constant:-14],
        [_modelsFooterLabel.centerYAnchor constraintEqualToAnchor:_benchmarkButton.centerYAnchor],
    ]];
}

- (void)buildDictionaryTabInView:(NSView *)container {
    NSTextField *hint = [NSTextField wrappingLabelWithString:@"Add names, technical terms, or misheard phrases. Exact matches and close phonetic name spellings (e.g. \"nitin\" → \"Niteen\") are corrected automatically using your personal vocabulary."];
    hint.font = [NSFont systemFontOfSize:12];
    hint.textColor = [NSColor secondaryLabelColor];
    hint.translatesAutoresizingMaskIntoConstraints = NO;
    [container addSubview:hint];

    _dictSpokenField = [[NSTextField alloc] initWithFrame:NSZeroRect];
    _dictSpokenField.placeholderString = @"Misheard (optional, e.g. Tinaiasur)";
    _dictSpokenField.target = self;
    _dictSpokenField.action = @selector(addDictionaryEntryClicked:);
    _dictSpokenField.translatesAutoresizingMaskIntoConstraints = NO;

    _dictReplaceField = [[NSTextField alloc] initWithFrame:NSZeroRect];
    _dictReplaceField.placeholderString = @"Correct word (e.g. tinyasr)";
    _dictReplaceField.target = self;
    _dictReplaceField.action = @selector(addDictionaryEntryClicked:);
    _dictReplaceField.translatesAutoresizingMaskIntoConstraints = NO;

    NSButton *addBtn = [NSButton buttonWithTitle:@"Add" target:self action:@selector(addDictionaryEntryClicked:)];
    addBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [addBtn setContentHuggingPriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];

    NSStackView *inputRow = [[NSStackView alloc] init];
    inputRow.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    inputRow.spacing = 8;
    inputRow.translatesAutoresizingMaskIntoConstraints = NO;
    [inputRow addArrangedSubview:_dictSpokenField];
    [inputRow addArrangedSubview:_dictReplaceField];
    [inputRow addArrangedSubview:addBtn];
    [container addSubview:inputRow];

    _dictTable = [[NSTableView alloc] initWithFrame:NSZeroRect];
    _dictTable.dataSource = self;
    _dictTable.delegate = self;
    _dictTable.rowHeight = 30.0;
    _dictTable.usesAlternatingRowBackgroundColors = YES;
    _dictTable.selectionHighlightStyle = NSTableViewSelectionHighlightStyleNone;

    NSTableColumn *spokenCol = [[NSTableColumn alloc] initWithIdentifier:@"dictSpoken"];
    spokenCol.title = @"When Heard / Match";
    spokenCol.width = 230;
    [_dictTable addTableColumn:spokenCol];

    NSTableColumn *replaceCol = [[NSTableColumn alloc] initWithIdentifier:@"dictReplace"];
    replaceCol.title = @"Correct Word / Bias";
    replaceCol.width = 250;
    [_dictTable addTableColumn:replaceCol];

    NSTableColumn *delCol = [[NSTableColumn alloc] initWithIdentifier:@"dictAction"];
    delCol.title = @"";
    delCol.width = 50;
    [_dictTable addTableColumn:delCol];

    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSZeroRect];
    scroll.documentView = _dictTable;
    scroll.hasVerticalScroller = YES;
    scroll.borderType = NSBezelBorder;
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [container addSubview:scroll];

    [NSLayoutConstraint activateConstraints:@[
        [hint.leadingAnchor constraintEqualToAnchor:container.leadingAnchor constant:14],
        [hint.trailingAnchor constraintEqualToAnchor:container.trailingAnchor constant:-14],
        [hint.topAnchor constraintEqualToAnchor:container.topAnchor constant:12],

        [inputRow.leadingAnchor constraintEqualToAnchor:container.leadingAnchor constant:14],
        [inputRow.trailingAnchor constraintEqualToAnchor:container.trailingAnchor constant:-14],
        [inputRow.topAnchor constraintEqualToAnchor:hint.bottomAnchor constant:10],
        [_dictSpokenField.widthAnchor constraintEqualToAnchor:_dictReplaceField.widthAnchor],

        [scroll.leadingAnchor constraintEqualToAnchor:container.leadingAnchor constant:14],
        [scroll.trailingAnchor constraintEqualToAnchor:container.trailingAnchor constant:-14],
        [scroll.topAnchor constraintEqualToAnchor:inputRow.bottomAnchor constant:10],
        [scroll.bottomAnchor constraintEqualToAnchor:container.bottomAnchor constant:-14],
    ]];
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

- (void)applyModelFilter {
    NSString *query = [_modelSearchField.stringValue stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (query.length == 0) {
        _filteredModels = _allModels;
    } else {
        NSMutableArray<ASRModelDescriptor *> *matches = [NSMutableArray array];
        for (ASRModelDescriptor *m in _allModels) {
            if ([m.displayName localizedCaseInsensitiveContainsString:query] ||
                [m.engineLabel localizedCaseInsensitiveContainsString:query] ||
                [m.languageSummary localizedCaseInsensitiveContainsString:query] ||
                [m.languageCode localizedCaseInsensitiveContainsString:query] ||
                [m.speedTierSummary localizedCaseInsensitiveContainsString:query] ||
                [m.modelID localizedCaseInsensitiveContainsString:query]) {
                [matches addObject:m];
            }
        }
        _filteredModels = matches;
    }
    [_modelsTable reloadData];
}

#pragma mark - NSTableViewDataSource / NSTableViewDelegate

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView {
    if (tableView == _dictTable) {
        return (NSInteger)_dictEntries.count;
    }
    return (NSInteger)_filteredModels.count;
}

- (nullable NSView *)tableView:(NSTableView *)tableView viewForTableColumn:(nullable NSTableColumn *)tableColumn row:(NSInteger)row {
    NSString *colID = tableColumn.identifier;

    if (tableView == _dictTable) {
        DictionaryEntry *entry = _dictEntries[(NSUInteger)row];
        if ([colID isEqualToString:@"dictSpoken"]) {
            BOOL hasSpoken = (entry.spokenPattern.length > 0);
            NSTextField *label = [NSTextField labelWithString:(hasSpoken ? entry.spokenPattern : @"(exact word / bias)")];
            label.font = [NSFont systemFontOfSize:12];
            label.textColor = hasSpoken ? [NSColor labelColor] : [NSColor secondaryLabelColor];
            return label;
        }
        if ([colID isEqualToString:@"dictReplace"]) {
            NSTextField *label = [NSTextField labelWithString:entry.replacement];
            label.font = [NSFont systemFontOfSize:12.5 weight:NSFontWeightMedium];
            return label;
        }
        if ([colID isEqualToString:@"dictAction"]) {
            NSButton *delBtn = [NSButton buttonWithTitle:@"✕" target:self action:@selector(deleteDictionaryEntryClicked:)];
            delBtn.tag = row;
            delBtn.controlSize = NSControlSizeSmall;
            delBtn.bezelStyle = NSBezelStyleRounded;
            return delBtn;
        }
        return nil;
    }

    ASRModelDescriptor *model = _filteredModels[(NSUInteger)row];

    if ([colID isEqualToString:@"model"]) {
        NSView *cell = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 220, 40)];
        NSTextField *title = [NSTextField labelWithString:model.displayName];
        title.font = [NSFont systemFontOfSize:12.5 weight:NSFontWeightSemibold];
        title.translatesAutoresizingMaskIntoConstraints = NO;

        NSString *sub = [NSString stringWithFormat:@"%@  •  %@", model.engineLabel, model.languageSummary];
        NSTextField *subtitle = [NSTextField labelWithString:sub];
        subtitle.font = [NSFont systemFontOfSize:11];
        subtitle.textColor = [NSColor secondaryLabelColor];
        subtitle.translatesAutoresizingMaskIntoConstraints = NO;

        [cell addSubview:title];
        [cell addSubview:subtitle];
        [NSLayoutConstraint activateConstraints:@[
            [title.leadingAnchor constraintEqualToAnchor:cell.leadingAnchor constant:4],
            [title.trailingAnchor constraintLessThanOrEqualToAnchor:cell.trailingAnchor constant:-4],
            [title.topAnchor constraintEqualToAnchor:cell.topAnchor constant:4],
            [subtitle.leadingAnchor constraintEqualToAnchor:title.leadingAnchor],
            [subtitle.trailingAnchor constraintLessThanOrEqualToAnchor:cell.trailingAnchor constant:-4],
            [subtitle.topAnchor constraintEqualToAnchor:title.bottomAnchor constant:1],
        ]];
        return cell;
    }

    if ([colID isEqualToString:@"size"]) {
        NSTextField *label = [NSTextField labelWithString:[ASRModelDescriptor formatBytes:model.sizeBytes]];
        label.font = [NSFont monospacedDigitSystemFontOfSize:12 weight:NSFontWeightRegular];
        label.alignment = NSTextAlignmentLeft;
        return label;
    }

    if ([colID isEqualToString:@"speed"]) {
        double measured = [_settings measuredRealtimeFactorForModelID:model.modelID];
        NSString *speedText = [ASRModelDescriptor formatSpeedWithMeasuredRTF:measured
                                                                estimatedRTF:model.estimatedRealtimeFactor
                                                                   tierLabel:model.speedTierSummary];
        NSTextField *label = [NSTextField labelWithString:speedText];
        label.font = [NSFont monospacedDigitSystemFontOfSize:11.5 weight:(measured > 0.0 ? NSFontWeightMedium : NSFontWeightRegular)];
        label.textColor = (measured > 0.0) ? [NSColor systemGreenColor] : [NSColor secondaryLabelColor];
        label.lineBreakMode = NSLineBreakByTruncatingTail;
        return label;
    }

    if ([colID isEqualToString:@"action"]) {
        NSView *box = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 115, 40)];
        BOOL isActive = [model.modelID isEqualToString:_activeModelID];
        BOOL isDownloading = [model.modelID isEqualToString:_downloadingModelID];
        BOOL isDownloaded = [_modelStore isModelDownloaded:model];

        if (isDownloading) {
            int pct = (int)llround(_downloadFraction * 100.0);
            NSTextField *dlLabel = [NSTextField labelWithString:[NSString stringWithFormat:@"%d%%…", pct]];
            dlLabel.font = [NSFont monospacedDigitSystemFontOfSize:11.5 weight:NSFontWeightMedium];
            dlLabel.textColor = [NSColor systemBlueColor];
            dlLabel.translatesAutoresizingMaskIntoConstraints = NO;
            [box addSubview:dlLabel];
            [NSLayoutConstraint activateConstraints:@[
                [dlLabel.leadingAnchor constraintEqualToAnchor:box.leadingAnchor constant:4],
                [dlLabel.centerYAnchor constraintEqualToAnchor:box.centerYAnchor],
            ]];
            return box;
        }

        if (isActive) {
            NSTextField *activeBadge = [NSTextField labelWithString:_modelsLoaded ? @"● Active" : @"Loading…"];
            activeBadge.font = [NSFont systemFontOfSize:12 weight:NSFontWeightSemibold];
            activeBadge.textColor = _modelsLoaded ? [NSColor systemGreenColor] : [NSColor secondaryLabelColor];
            activeBadge.translatesAutoresizingMaskIntoConstraints = NO;
            [box addSubview:activeBadge];
            [NSLayoutConstraint activateConstraints:@[
                [activeBadge.leadingAnchor constraintEqualToAnchor:box.leadingAnchor constant:4],
                [activeBadge.centerYAnchor constraintEqualToAnchor:box.centerYAnchor],
            ]];
            return box;
        }

        if (isDownloaded) {
            NSButton *useBtn = [NSButton buttonWithTitle:@"Use" target:self action:@selector(useModelClicked:)];
            useBtn.tag = row;
            useBtn.controlSize = NSControlSizeSmall;
            useBtn.bezelStyle = NSBezelStyleRounded;
            useBtn.translatesAutoresizingMaskIntoConstraints = NO;

            NSButton *delBtn = [NSButton buttonWithTitle:@"✕" target:self action:@selector(deleteModelClicked:)];
            delBtn.tag = row;
            delBtn.controlSize = NSControlSizeSmall;
            delBtn.bezelStyle = NSBezelStyleRounded;
            delBtn.toolTip = @"Delete downloaded model";
            delBtn.translatesAutoresizingMaskIntoConstraints = NO;

            [box addSubview:useBtn];
            [box addSubview:delBtn];
            [NSLayoutConstraint activateConstraints:@[
                [useBtn.leadingAnchor constraintEqualToAnchor:box.leadingAnchor constant:2],
                [useBtn.centerYAnchor constraintEqualToAnchor:box.centerYAnchor],
                [delBtn.leadingAnchor constraintEqualToAnchor:useBtn.trailingAnchor constant:4],
                [delBtn.centerYAnchor constraintEqualToAnchor:box.centerYAnchor],
            ]];
            return box;
        }

        NSButton *dlBtn = [NSButton buttonWithTitle:@"Download" target:self action:@selector(downloadModelClicked:)];
        dlBtn.tag = row;
        dlBtn.controlSize = NSControlSizeSmall;
        dlBtn.bezelStyle = NSBezelStyleRounded;
        dlBtn.translatesAutoresizingMaskIntoConstraints = NO;
        [box addSubview:dlBtn];
        [NSLayoutConstraint activateConstraints:@[
            [dlBtn.leadingAnchor constraintEqualToAnchor:box.leadingAnchor constant:2],
            [dlBtn.centerYAnchor constraintEqualToAnchor:box.centerYAnchor],
        ]];
        return box;
    }

    return nil;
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
    _nameCorrectionCheckbox.state = _settings.nameCorrectionEnabled ? NSControlStateValueOn : NSControlStateValueOff;
    _selfCorrectionCheckbox.state = _settings.selfCorrectionEnabled ? NSControlStateValueOn : NSControlStateValueOff;
    _removeFillerWordsCheckbox.state = _settings.removeFillerWords ? NSControlStateValueOn : NSControlStateValueOff;
    _hudCheckbox.state = _settings.showFloatingHUD ? NSControlStateValueOn : NSControlStateValueOff;
    _soundCheckbox.state = _settings.playFeedbackSounds ? NSControlStateValueOn : NSControlStateValueOff;
    if (@available(macOS 13.0, *)) {
        _loginItemCheckbox.hidden = NO;
        _loginItemCheckbox.state = ([SMAppService mainAppService].status == SMAppServiceStatusEnabled)
            ? NSControlStateValueOn : NSControlStateValueOff;
    } else {
        _loginItemCheckbox.hidden = YES;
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
    _micStatusLabel.textColor = _micGranted ? [NSColor systemGreenColor] : [NSColor systemOrangeColor];

    _axStatusLabel.stringValue = _axGranted ? @"Granted (Cursor Typing Active)" : @"Not Granted (Clipboard Fallback)";
    _axStatusLabel.textColor = _axGranted ? [NSColor systemGreenColor] : [NSColor systemOrangeColor];

    ASRModelDescriptor *active = [ModelCatalog modelWithID:_activeModelID];
    NSString *modelTitle = active ? active.displayName : (_activeModelID ?: @"Default");
    _modelStatusLabel.stringValue = _modelsLoaded
        ? [NSString stringWithFormat:@"%@ (Loaded)", modelTitle]
        : [NSString stringWithFormat:@"%@ (Loading…)", modelTitle];
    _modelStatusLabel.textColor = _modelsLoaded ? [NSColor labelColor] : [NSColor secondaryLabelColor];

    _grantPermsButton.hidden = (_micGranted && _axGranted);
    _benchmarkButton.enabled = (_modelsLoaded && !_benchmarkRunning);

    BOOL t5Ready = [_modelStore isT5GrammarDownloaded];
    if (_t5Downloading) {
        _t5StatusLabel.stringValue = _t5StatusMessage.length > 0 ? _t5StatusMessage : @"Downloading T5 grammar model…";
        _t5StatusLabel.textColor = [NSColor systemBlueColor];
        _t5ActionButton.title = @"Downloading…";
        _t5ActionButton.enabled = NO;
    } else if (t5Ready) {
        _t5StatusLabel.stringValue = @"T5 AI model downloaded (34.9 MB offline)";
        _t5StatusLabel.textColor = [NSColor systemGreenColor];
        _t5ActionButton.title = @"Remove T5 Model";
        _t5ActionButton.enabled = YES;
    } else if (_t5StatusMessage.length > 0) {
        _t5StatusLabel.stringValue = _t5StatusMessage;
        _t5StatusLabel.textColor = [NSColor secondaryLabelColor];
        _t5ActionButton.title = @"Download T5 Model (~35 MB)";
        _t5ActionButton.enabled = YES;
    } else {
        _t5StatusLabel.stringValue = (_settings.grammarCleanupMode == GrammarCleanupModeT5Tiny)
            ? @"T5 model not downloaded yet — click Download"
            : @"Harper is built in; T5 AI (~35 MB) downloads on demand";
        _t5StatusLabel.textColor = (_settings.grammarCleanupMode == GrammarCleanupModeT5Tiny)
            ? [NSColor systemOrangeColor] : [NSColor secondaryLabelColor];
        _t5ActionButton.title = @"Download T5 Model (~35 MB)";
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

- (void)beamChanged:(NSSegmentedControl *)sender {
    _settings.beamWidth = (sender.selectedSegment == 1) ? 1 : 4;
    if (self.onSettingsChanged) self.onSettingsChanged();
}

- (void)grammarCleanupChanged:(NSPopUpButton *)sender {
    GrammarCleanupMode mode = (GrammarCleanupMode)sender.selectedTag;
    _settings.grammarCleanupMode = mode;
    _t5StatusMessage = nil;
    [self updateStatusLabels];
    if (mode == GrammarCleanupModeT5Tiny && ![_modelStore isT5GrammarDownloaded] && !_t5Downloading) {
        if (self.onDownloadT5Grammar) self.onDownloadT5Grammar();
    }
    if (self.onSettingsChanged) self.onSettingsChanged();
}

- (void)t5ActionClicked:(id)sender {
    if (_t5Downloading) return;
    if ([_modelStore isT5GrammarDownloaded]) {
        if (self.onDeleteT5Grammar) self.onDeleteT5Grammar();
    } else {
        if (self.onDownloadT5Grammar) self.onDownloadT5Grammar();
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

- (NSTextField *)sectionTitle:(NSString *)title {
    NSTextField *label = [NSTextField labelWithString:title];
    label.font = [NSFont systemFontOfSize:13 weight:NSFontWeightSemibold];
    return label;
}

- (NSTextField *)fieldLabel:(NSString *)title {
    NSTextField *label = [NSTextField labelWithString:title];
    label.font = [NSFont systemFontOfSize:12.5];
    label.textColor = [NSColor secondaryLabelColor];
    label.alignment = NSTextAlignmentRight;
    return label;
}

- (NSBox *)separatorLine {
    NSBox *sep = [[NSBox alloc] init];
    sep.boxType = NSBoxSeparator;
    sep.translatesAutoresizingMaskIntoConstraints = NO;
    [sep.widthAnchor constraintEqualToConstant:550].active = YES;
    return sep;
}

@end
