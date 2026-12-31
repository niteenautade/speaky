#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, TranscriptDeliveryOutcome) {
    TranscriptDeliveryOutcomePasted = 0,
    TranscriptDeliveryOutcomeCopiedToClipboard = 1,
};

@interface TranscriptHistoryEntry : NSObject

@property (nonatomic, copy, readonly) NSString *entryID;
@property (nonatomic, strong, readonly) NSDate *createdAt;
@property (nonatomic, copy, readonly) NSString *rawText;
@property (nonatomic, copy, readonly) NSString *correctedText;
@property (nonatomic, copy, readonly, nullable) NSString *audioFileName;
@property (nonatomic, assign, readonly) double audioDurationSeconds;
@property (nonatomic, copy, readonly, nullable) NSString *targetAppName;
@property (nonatomic, copy, readonly, nullable) NSString *targetAppBundleID;
@property (nonatomic, assign, readonly) TranscriptDeliveryOutcome deliveryOutcome;

- (instancetype)init NS_UNAVAILABLE;

@end

@interface TranscriptHistoryStore : NSObject

@property (nonatomic, copy, readonly) NSArray<TranscriptHistoryEntry *> *entries;

- (instancetype)initWithRootDirectory:(nullable NSURL *)rootDirectory NS_DESIGNATED_INITIALIZER;
- (instancetype)init;

- (nullable NSURL *)audioURLForEntry:(TranscriptHistoryEntry *)entry;
- (BOOL)hasAudioForEntry:(TranscriptHistoryEntry *)entry;

- (void)addEntryWithRawText:(NSString *)rawText
              correctedText:(NSString *)correctedText
            floatPCM16kMono:(nullable NSData *)pcm
             targetAppName:(nullable NSString *)targetAppName
          targetAppBundleID:(nullable NSString *)targetAppBundleID
           deliveryOutcome:(TranscriptDeliveryOutcome)outcome
                 completion:(nullable void (^)(TranscriptHistoryEntry * _Nullable entry))completion;

- (void)removeEntryWithID:(NSString *)entryID;
- (void)clearAllEntries;

@end

NS_ASSUME_NONNULL_END
