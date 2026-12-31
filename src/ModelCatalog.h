#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, ASREngineKind) {
    ASREngineKindTinyASR = 0,
    ASREngineKindWhisperCpp = 1,
    ASREngineKindMoonshine = 2,
    ASREngineKindShruti = 3,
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

@end

NS_ASSUME_NONNULL_END
