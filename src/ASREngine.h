#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef void (^ASRPreviewBlock)(NSString *previewText);
typedef void (^ASRCompletionBlock)(NSString *finalText, double audioDurationSeconds, double decodeDurationSeconds);

@protocol ASREngine <NSObject>

@property (nonatomic, copy, readonly) NSString *modelID;

- (BOOL)startSessionWithLanguage:(NSString *)language
                       beamWidth:(uint32_t)beamWidth
                           error:(NSError * _Nullable * _Nullable)error;

- (BOOL)startSessionWithLanguage:(NSString *)language
                       beamWidth:(uint32_t)beamWidth
                    contextWords:(nullable NSString *)contextWords
                           error:(NSError * _Nullable * _Nullable)error;

- (void)pushFloatSamplesData:(NSData *)pcmFloat32Data
                   onPreview:(nullable ASRPreviewBlock)onPreview;

- (void)finishSessionWithCompletion:(ASRCompletionBlock)completion;

- (void)cancelSession;

@end

NS_ASSUME_NONNULL_END
