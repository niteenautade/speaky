#import "AppSettings.h"
#import "ModelCatalog.h"

static NSString *const kOptionKeyChoiceKey = @"optionKeyChoice";
static NSString *const kTextInsertModeKey = @"textInsertMode";
static NSString *const kShowFloatingHUDKey = @"showFloatingHUD";
static NSString *const kPlayFeedbackSoundsKey = @"playFeedbackSounds";
static NSString *const kBeamWidthKey = @"beamWidth";
static NSString *const kMicGainModeKey = @"micGainMode";
static NSString *const kPreferredInputDeviceUIDKey = @"preferredInputDeviceUID";
static NSString *const kSelectedModelIDKey = @"selectedModelID";
static NSString *const kMeasuredRTFKey = @"measuredRTFByModel";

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

@end
