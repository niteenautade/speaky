#import <Foundation/Foundation.h>
#import "AppSettings.h"
#import "ModelCatalog.h"

NS_ASSUME_NONNULL_BEGIN

@interface ModelFiles : NSObject
@property (nonatomic, strong, readonly) NSURL *asrURL;
@property (nonatomic, strong, readonly, nullable) NSURL *vadURL;
@property (nonatomic, strong, readonly, nullable) NSURL *paraURL;
@property (nonatomic, strong, readonly, nullable) NSURL *modelDirectoryURL;
@property (nonatomic, assign, readonly) BOOL allExist;

- (instancetype)initWithAsrURL:(NSURL *)asrURL
                        vadURL:(nullable NSURL *)vadURL
                       paraURL:(nullable NSURL *)paraURL;
- (instancetype)initWithModelDirectoryURL:(NSURL *)modelDirectoryURL
                         requiredFileURLs:(NSArray<NSURL *> *)requiredFileURLs;
@end

typedef void (^ModelDownloadProgressBlock)(double fraction, NSString *status);
typedef void (^ModelDownloadCompletionBlock)(ModelFiles * _Nullable files, NSError * _Nullable error);

@interface ModelStore : NSObject

@property (nonatomic, strong, readonly) NSURL *modelsDirectory;
@property (nonatomic, strong, readonly) ModelFiles *modelFiles;

- (instancetype)initWithModelsDirectory:(nullable NSURL *)modelsDirectory;
- (BOOL)isModelDownloaded:(ASRModelDescriptor *)model;
- (NSURL *)localURLForModel:(ASRModelDescriptor *)model;
- (ModelFiles *)modelFilesForDescriptor:(ASRModelDescriptor *)model;
- (BOOL)deleteModel:(ASRModelDescriptor *)model error:(NSError * _Nullable * _Nullable)error;

- (void)ensureModelsAvailableWithProgress:(ModelDownloadProgressBlock)progress
                               completion:(ModelDownloadCompletionBlock)completion;

- (void)ensureModelAvailable:(ASRModelDescriptor *)model
                    progress:(ModelDownloadProgressBlock)progress
                  completion:(ModelDownloadCompletionBlock)completion;

- (NSURL *)t5GrammarDirectory;
- (BOOL)isT5GrammarDownloaded;
- (void)ensureT5GrammarAvailableWithProgress:(ModelDownloadProgressBlock)progress
                                  completion:(void (^)(NSURL * _Nullable modelDir, NSError * _Nullable error))completion;
- (BOOL)deleteT5GrammarWithError:(NSError * _Nullable * _Nullable)error;

- (NSURL *)coeditGrammarDirectory;
- (NSURL *)grammarDirectoryForMode:(GrammarCleanupMode)mode;
- (BOOL)isGrammarModelDownloadedForMode:(GrammarCleanupMode)mode;
- (void)ensureGrammarModelAvailableForMode:(GrammarCleanupMode)mode
                                  progress:(ModelDownloadProgressBlock)progress
                                completion:(void (^)(NSURL * _Nullable modelDir, NSError * _Nullable error))completion;
- (BOOL)deleteGrammarModelForMode:(GrammarCleanupMode)mode
                            error:(NSError * _Nullable * _Nullable)error;

@end

NS_ASSUME_NONNULL_END
