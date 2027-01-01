#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, ASREngineKind) {
    ASREngineKindTinyASR = 0,
    ASREngineKindWhisperCpp = 1,
    ASREngineKindMoonshine = 2,
    ASREngineKindShruti = 3,
    ASREngineKindParakeet = 4, // Parakeet GGUF via vendored transcribe.cpp runtime
};

@interface ASRModelDescriptor : NSObject

@property (nonatomic, copy, readonly) NSString *modelID;
@property (nonatomic, copy, readonly) NSString *displayName;
@property (nonatomic, copy, readonly) NSString *engineLabel;
@property (nonatomic, assign, readonly) ASREngineKind engineKind;
@property (nonatomic, copy, readonly) NSString *languageCode;
@property (nonatomic, copy, readonly) NSString *languageSummary;
@property (nonatomic, copy, readonly) NSString *remoteURLString;
@property (nonatomic, copy, readonly) NSString *localFilename;
@property (nonatomic, assign, readonly) BOOL isGzipped;
@property (nonatomic, assign, readonly) int64_t sizeBytes;
@property (nonatomic, assign, readonly) double estimatedRealtimeFactor;
@property (nonatomic, copy, readonly) NSString *speedTierSummary;
@property (nonatomic, copy, readonly) NSString *accuracySummary;
@property (nonatomic, copy, readonly) NSString *accuracyDetail;

+ (NSString *)formatBytes:(int64_t)bytes;
+ (NSString *)formatSpeedWithMeasuredRTF:(double)measuredRTF
                            estimatedRTF:(double)estimatedRTF
                               tierLabel:(NSString *)tierLabel;

@end

@interface ModelCatalog : NSObject

+ (NSString *)defaultModelID;
+ (NSArray<ASRModelDescriptor *> *)allModels;
+ (nullable ASRModelDescriptor *)modelWithID:(NSString *)modelID;

/// Distinct language codes in the catalog, sorted by display name.
+ (NSArray<NSString *> *)availableLanguageCodes;

/// Display name for a language filter value. "all" means no language filter.
+ (NSString *)displayNameForLanguageFilter:(NSString *)languageCode;

/// Models matching a language filter value. "all" returns every model.
/// A model matches when its primary languageCode equals the filter, or when
/// any token in its languageSummary equals it (for multi-language checkpoints
/// such as "TinyASR English+", whose code is "en" but also speaks ES/IT/PT).
+ (NSArray<ASRModelDescriptor *> *)modelsInLanguageFilter:(NSString *)languageCode;

/// Numeric accuracy score 0-100 parsed from accuracySummary, for sorting.
/// "~95.5% (High)" -> 95.5, "~91-92% (Good)" -> 91.5, "Good (Hindi)" -> 94.
+ (double)numericAccuracyForModel:(ASRModelDescriptor *)model;

@end

NS_ASSUME_NONNULL_END
