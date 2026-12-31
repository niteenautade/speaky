#import <Foundation/Foundation.h>
#import "WordDictionary.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, OptionKeyChoice) {
    OptionKeyChoiceEither = 0,
    OptionKeyChoiceRightOnly = 1,
    OptionKeyChoiceLeftOnly = 2,
};

typedef NS_ENUM(NSInteger, TextInsertMode) {
    TextInsertModeDirectTyping = 0,
    TextInsertModeClipboardPaste = 1,
};

typedef NS_ENUM(NSInteger, MicGainMode) {
    MicGainModeAuto = 0,
    MicGainModeHighBoost = 1,
    MicGainModeOff = 2,
};

typedef NS_ENUM(NSInteger, GrammarCleanupMode) {
    GrammarCleanupModeNone = 0,
    GrammarCleanupModeHarper = 1,
    GrammarCleanupModeT5Tiny = 2,
    GrammarCleanupModeCoeditSmall = 3,
};

@interface AppSettings : NSObject

@property (nonatomic, assign) OptionKeyChoice optionKeyChoice;
@property (nonatomic, assign) BOOL doubleTapLockEnabled;
@property (nonatomic, assign) TextInsertMode textInsertMode;
@property (nonatomic, assign) BOOL showFloatingHUD;
@property (nonatomic, assign) BOOL playFeedbackSounds;
@property (nonatomic, assign) uint32_t beamWidth;
@property (nonatomic, assign) MicGainMode micGainMode;
@property (nonatomic, copy, nullable) NSString *preferredInputDeviceUID;
@property (nonatomic, copy) NSString *selectedModelID;
@property (nonatomic, assign) GrammarCleanupMode grammarCleanupMode;
@property (nonatomic, assign) BOOL removeFillerWords;
@property (nonatomic, assign) BOOL autoPunctuateEnabled;
@property (nonatomic, assign) BOOL autoCapitalizeEnabled;
@property (nonatomic, assign) BOOL smartFormattingEnabled;
@property (nonatomic, assign) BOOL nameCorrectionEnabled;
@property (nonatomic, assign) BOOL selfCorrectionEnabled;
@property (nonatomic, copy) NSArray<DictionaryEntry *> *dictionaryEntries;

- (double)measuredRealtimeFactorForModelID:(NSString *)modelID;
- (void)setMeasuredRealtimeFactor:(double)rtf forModelID:(NSString *)modelID;
- (void)addDictionaryEntry:(DictionaryEntry *)entry;
- (void)removeDictionaryEntryAtIndex:(NSUInteger)index;

- (instancetype)initWithUserDefaults:(NSUserDefaults *)defaults;
+ (NSString *)displayNameForOptionKeyChoice:(OptionKeyChoice)choice;
+ (NSString *)displayNameForTextInsertMode:(TextInsertMode)mode;
+ (NSString *)displayNameForMicGainMode:(MicGainMode)mode;
+ (NSString *)displayNameForGrammarCleanupMode:(GrammarCleanupMode)mode;
+ (NSString *)summaryForGrammarCleanupMode:(GrammarCleanupMode)mode;

@end

NS_ASSUME_NONNULL_END
