#import "AppSettings.h"
#import "ModelCatalog.h"

static NSString *const kOptionKeyChoiceKey = @"optionKeyChoice";
static NSString *const kDoubleTapLockEnabledKey = @"doubleTapLockEnabled";
static NSString *const kTextInsertModeKey = @"textInsertMode";
static NSString *const kShowFloatingHUDKey = @"showFloatingHUD";
static NSString *const kPlayFeedbackSoundsKey = @"playFeedbackSounds";
static NSString *const kBeamWidthKey = @"beamWidth";
static NSString *const kMicGainModeKey = @"micGainMode";
static NSString *const kPreferredInputDeviceUIDKey = @"preferredInputDeviceUID";
static NSString *const kSelectedModelIDKey = @"selectedModelID";
static NSString *const kMeasuredRTFKey = @"measuredRTFByModel";
static NSString *const kGrammarCleanupModeKey = @"grammarCleanupMode";
static NSString *const kRemoveFillerWordsKey = @"removeFillerWords";
static NSString *const kAutoPunctuateEnabledKey = @"autoPunctuateEnabled";
static NSString *const kAutoCapitalizeEnabledKey = @"autoCapitalizeEnabled";
static NSString *const kSmartFormattingEnabledKey = @"smartFormattingEnabled";
static NSString *const kNameCorrectionEnabledKey = @"nameCorrectionEnabled";
static NSString *const kSelfCorrectionEnabledKey = @"selfCorrectionEnabled";
static NSString *const kDictionaryEntriesKey = @"dictionaryEntries";

@implementation AppSettings {
    NSUserDefaults *_defaults;
}

- (instancetype)init {
    return [self initWithUserDefaults:[NSUserDefaults standardUserDefaults]];
}

- (instancetype)initWithUserDefaults:(NSUserDefaults *)defaults {
    self = [super init];
    if (self) {
        _defaults = defaults;
    }
    return self;
}

- (OptionKeyChoice)optionKeyChoice {
    if ([_defaults objectForKey:kOptionKeyChoiceKey] == nil) {
        return OptionKeyChoiceEither;
    }
    NSInteger val = [_defaults integerForKey:kOptionKeyChoiceKey];
    if (val < OptionKeyChoiceEither || val > OptionKeyChoiceLeftOnly) {
        return OptionKeyChoiceEither;
    }
    return (OptionKeyChoice)val;
}

- (void)setOptionKeyChoice:(OptionKeyChoice)optionKeyChoice {
    [_defaults setInteger:optionKeyChoice forKey:kOptionKeyChoiceKey];
}

- (BOOL)doubleTapLockEnabled {
    if ([_defaults objectForKey:kDoubleTapLockEnabledKey] == nil) {
        return YES;
    }
    return [_defaults boolForKey:kDoubleTapLockEnabledKey];
}

- (void)setDoubleTapLockEnabled:(BOOL)doubleTapLockEnabled {
    [_defaults setBool:doubleTapLockEnabled forKey:kDoubleTapLockEnabledKey];
}

- (TextInsertMode)textInsertMode {
    if ([_defaults objectForKey:kTextInsertModeKey] == nil) {
        return TextInsertModeDirectTyping;
    }
    NSInteger val = [_defaults integerForKey:kTextInsertModeKey];
    if (val < TextInsertModeDirectTyping || val > TextInsertModeClipboardPaste) {
        return TextInsertModeDirectTyping;
    }
    return (TextInsertMode)val;
}

- (void)setTextInsertMode:(TextInsertMode)textInsertMode {
    [_defaults setInteger:textInsertMode forKey:kTextInsertModeKey];
}

- (BOOL)showFloatingHUD {
    if ([_defaults objectForKey:kShowFloatingHUDKey] == nil) {
        return YES;
    }
    return [_defaults boolForKey:kShowFloatingHUDKey];
}

- (void)setShowFloatingHUD:(BOOL)showFloatingHUD {
    [_defaults setBool:showFloatingHUD forKey:kShowFloatingHUDKey];
}

- (BOOL)playFeedbackSounds {
    if ([_defaults objectForKey:kPlayFeedbackSoundsKey] == nil) {
        return YES;
    }
    return [_defaults boolForKey:kPlayFeedbackSoundsKey];
}

- (void)setPlayFeedbackSounds:(BOOL)playFeedbackSounds {
    [_defaults setBool:playFeedbackSounds forKey:kPlayFeedbackSoundsKey];
}

- (uint32_t)beamWidth {
    if ([_defaults objectForKey:kBeamWidthKey] == nil) {
        return 4;
    }
    NSInteger v = [_defaults integerForKey:kBeamWidthKey];
    return (uint32_t)MAX(1, v);
}

- (void)setBeamWidth:(uint32_t)beamWidth {
    [_defaults setInteger:MAX((uint32_t)1, beamWidth) forKey:kBeamWidthKey];
}

- (MicGainMode)micGainMode {
    if ([_defaults objectForKey:kMicGainModeKey] == nil) {
        return MicGainModeAuto;
    }
    NSInteger v = [_defaults integerForKey:kMicGainModeKey];
    if (v < MicGainModeAuto || v > MicGainModeOff) {
        return MicGainModeAuto;
    }
    return (MicGainMode)v;
}

- (void)setMicGainMode:(MicGainMode)micGainMode {
    [_defaults setInteger:micGainMode forKey:kMicGainModeKey];
}

- (nullable NSString *)preferredInputDeviceUID {
    NSString *uid = [_defaults stringForKey:kPreferredInputDeviceUIDKey];
    return uid.length > 0 ? uid : nil;
}

- (void)setPreferredInputDeviceUID:(nullable NSString *)preferredInputDeviceUID {
    if (preferredInputDeviceUID.length > 0) {
        [_defaults setObject:preferredInputDeviceUID forKey:kPreferredInputDeviceUIDKey];
    } else {
        [_defaults removeObjectForKey:kPreferredInputDeviceUIDKey];
    }
}

- (NSString *)selectedModelID {
    NSString *val = [_defaults stringForKey:kSelectedModelIDKey];
    if (val.length > 0 && [ModelCatalog modelWithID:val] != nil) {
        return val;
    }
    return [ModelCatalog defaultModelID];
}

- (void)setSelectedModelID:(NSString *)selectedModelID {
    [_defaults setObject:selectedModelID forKey:kSelectedModelIDKey];
}

- (GrammarCleanupMode)grammarCleanupMode {
    if ([_defaults objectForKey:kGrammarCleanupModeKey] == nil) {
        return GrammarCleanupModeNone;
    }
    NSInteger v = [_defaults integerForKey:kGrammarCleanupModeKey];
    if (v < GrammarCleanupModeNone || v > GrammarCleanupModeCoeditSmall) {
        return GrammarCleanupModeNone;
    }
    return (GrammarCleanupMode)v;
}

- (void)setGrammarCleanupMode:(GrammarCleanupMode)grammarCleanupMode {
    [_defaults setInteger:grammarCleanupMode forKey:kGrammarCleanupModeKey];
}

- (BOOL)removeFillerWords {
    if ([_defaults objectForKey:kRemoveFillerWordsKey] == nil) {
        return NO;
    }
    return [_defaults boolForKey:kRemoveFillerWordsKey];
}

- (void)setRemoveFillerWords:(BOOL)removeFillerWords {
    [_defaults setBool:removeFillerWords forKey:kRemoveFillerWordsKey];
}

- (BOOL)autoPunctuateEnabled {
    if ([_defaults objectForKey:kAutoPunctuateEnabledKey] == nil) {
        return YES;
    }
    return [_defaults boolForKey:kAutoPunctuateEnabledKey];
}

- (void)setAutoPunctuateEnabled:(BOOL)autoPunctuateEnabled {
    [_defaults setBool:autoPunctuateEnabled forKey:kAutoPunctuateEnabledKey];
}

- (BOOL)autoCapitalizeEnabled {
    if ([_defaults objectForKey:kAutoCapitalizeEnabledKey] == nil) {
        return YES;
    }
    return [_defaults boolForKey:kAutoCapitalizeEnabledKey];
}

- (void)setAutoCapitalizeEnabled:(BOOL)autoCapitalizeEnabled {
    [_defaults setBool:autoCapitalizeEnabled forKey:kAutoCapitalizeEnabledKey];
}

- (BOOL)smartFormattingEnabled {
    if ([_defaults objectForKey:kSmartFormattingEnabledKey] == nil) {
        return YES;
    }
    return [_defaults boolForKey:kSmartFormattingEnabledKey];
}

- (void)setSmartFormattingEnabled:(BOOL)smartFormattingEnabled {
    [_defaults setBool:smartFormattingEnabled forKey:kSmartFormattingEnabledKey];
}

- (BOOL)nameCorrectionEnabled {
    if ([_defaults objectForKey:kNameCorrectionEnabledKey] == nil) {
        return YES;
    }
    return [_defaults boolForKey:kNameCorrectionEnabledKey];
}

- (void)setNameCorrectionEnabled:(BOOL)nameCorrectionEnabled {
    [_defaults setBool:nameCorrectionEnabled forKey:kNameCorrectionEnabledKey];
}

- (BOOL)selfCorrectionEnabled {
    if ([_defaults objectForKey:kSelfCorrectionEnabledKey] == nil) {
        return YES;
    }
    return [_defaults boolForKey:kSelfCorrectionEnabledKey];
}

- (void)setSelfCorrectionEnabled:(BOOL)selfCorrectionEnabled {
    [_defaults setBool:selfCorrectionEnabled forKey:kSelfCorrectionEnabledKey];
}

- (double)measuredRealtimeFactorForModelID:(NSString *)modelID {
    NSDictionary *dict = [_defaults dictionaryForKey:kMeasuredRTFKey];
    NSNumber *num = dict[modelID];
    return [num isKindOfClass:[NSNumber class]] ? num.doubleValue : 0.0;
}

- (void)setMeasuredRealtimeFactor:(double)rtf forModelID:(NSString *)modelID {
    if (rtf <= 0.0 || modelID.length == 0) return;
    NSMutableDictionary *dict = [[_defaults dictionaryForKey:kMeasuredRTFKey] mutableCopy] ?: [NSMutableDictionary dictionary];
    // Smooth EMA so occasional short blips don't wildly skew the displayed speed.
    NSNumber *prev = dict[modelID];
    double updated = ([prev isKindOfClass:[NSNumber class]] && prev.doubleValue > 0.0)
        ? (prev.doubleValue * 0.6 + rtf * 0.4)
        : rtf;
    dict[modelID] = @(updated);
    [_defaults setObject:dict forKey:kMeasuredRTFKey];
}

- (NSArray<DictionaryEntry *> *)dictionaryEntries {
    NSArray *raw = [_defaults arrayForKey:kDictionaryEntriesKey];
    if (![raw isKindOfClass:[NSArray class]]) return @[];
    NSMutableArray<DictionaryEntry *> *entries = [NSMutableArray array];
    for (id item in raw) {
        DictionaryEntry *entry = [DictionaryEntry fromDictionary:item];
        if (entry) [entries addObject:entry];
    }
    return entries;
}

- (void)setDictionaryEntries:(NSArray<DictionaryEntry *> *)dictionaryEntries {
    NSMutableArray<NSDictionary<NSString *, NSString *> *> *serialized = [NSMutableArray arrayWithCapacity:dictionaryEntries.count];
    for (DictionaryEntry *entry in dictionaryEntries) {
        if (entry.replacement.length > 0) {
            [serialized addObject:[entry toDictionary]];
        }
    }
    [_defaults setObject:serialized forKey:kDictionaryEntriesKey];
}

- (void)addDictionaryEntry:(DictionaryEntry *)entry {
    if (entry.replacement.length == 0) return;
    NSMutableArray<DictionaryEntry *> *list = [self.dictionaryEntries mutableCopy];
    // Replace existing rule if same spoken pattern + replacement target exists.
    NSString *keyA = entry.spokenPattern.lowercaseString;
    NSString *keyB = entry.replacement.lowercaseString;
    for (NSInteger i = (NSInteger)list.count - 1; i >= 0; i--) {
        DictionaryEntry *existing = list[(NSUInteger)i];
        if ([existing.spokenPattern.lowercaseString isEqualToString:keyA] &&
            (keyA.length > 0 || [existing.replacement.lowercaseString isEqualToString:keyB])) {
            [list removeObjectAtIndex:(NSUInteger)i];
        }
    }
    [list insertObject:entry atIndex:0];
    self.dictionaryEntries = list;
}

- (void)removeDictionaryEntryAtIndex:(NSUInteger)index {
    NSMutableArray<DictionaryEntry *> *list = [self.dictionaryEntries mutableCopy];
    if (index >= list.count) return;
    [list removeObjectAtIndex:index];
    self.dictionaryEntries = list;
}

+ (NSString *)displayNameForOptionKeyChoice:(OptionKeyChoice)choice {
    switch (choice) {
        case OptionKeyChoiceEither: return @"Either Option (⌥)";
        case OptionKeyChoiceRightOnly: return @"Right Option (⌥)";
        case OptionKeyChoiceLeftOnly: return @"Left Option (⌥)";
    }
}

+ (NSString *)displayNameForTextInsertMode:(TextInsertMode)mode {
    switch (mode) {
        case TextInsertModeDirectTyping: return @"Direct Typing (CGEvent)";
        case TextInsertModeClipboardPaste: return @"Paste via Clipboard (⌘V)";
    }
}

+ (NSString *)displayNameForMicGainMode:(MicGainMode)mode {
    switch (mode) {
        case MicGainModeAuto: return @"Auto Gain (Recommended)";
        case MicGainModeHighBoost: return @"Extra Boost (+26 dB)";
        case MicGainModeOff: return @"Off (Raw Mic)";
    }
}

+ (NSString *)displayNameForGrammarCleanupMode:(GrammarCleanupMode)mode {
    switch (mode) {
        case GrammarCleanupModeNone: return @"None (Off — Instant, Raw ASR)";
        case GrammarCleanupModeHarper: return @"Harper (Built-in • ~1 ms • Good Accuracy)";
        case GrammarCleanupModeT5Tiny: return @"T5-Efficient-Tiny (~35 MB • ~0.2s • Good Accuracy)";
        case GrammarCleanupModeCoeditSmall: return @"CoEdIT-Small (~93 MB • ~0.8s • High Accuracy)";
    }
}

+ (NSString *)summaryForGrammarCleanupMode:(GrammarCleanupMode)mode {
    switch (mode) {
        case GrammarCleanupModeNone:
            return @"Instant (0 ms) • Keeps raw speech output + rules/dictionary";
        case GrammarCleanupModeHarper:
            return @"Built-in offline rules • Speed: ~1 ms • Accuracy: Good (spelling, articles, agreement)";
        case GrammarCleanupModeT5Tiny:
            return @"~34.9 MB AI model • Speed: ~0.2s • Accuracy: Good (tense & grammar fixes)";
        case GrammarCleanupModeCoeditSmall:
            return @"~92.6 MB AI model • Speed: ~0.8s • Accuracy: High (faithful CoEdIT edits)";
    }
}

@end
