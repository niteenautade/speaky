#import "ModelStore.h"
#import "GzipDecoder.h"

static NSString *const kModelStoreErrorDomain = @"com.tinyasr.handy.models";

@interface ModelArtifactSpec : NSObject
@property (nonatomic, copy) NSString *remoteURLString;
@property (nonatomic, copy) NSString *localFilename;
@property (nonatomic, assign) BOOL isGzipped;
@property (nonatomic, assign) int64_t expectedBytes;
@end

@implementation ModelArtifactSpec
@end

@interface ModelFiles ()
@property (nonatomic, copy) NSArray<NSURL *> *requiredURLs;
@end

@implementation ModelFiles

- (instancetype)initWithAsrURL:(NSURL *)asrURL
                        vadURL:(nullable NSURL *)vadURL
                       paraURL:(nullable NSURL *)paraURL {
    self = [super init];
    if (self) {
        _asrURL = asrURL;
        _vadURL = vadURL;
        _paraURL = paraURL;
        NSMutableArray<NSURL *> *urls = [NSMutableArray arrayWithObject:asrURL];
        if (vadURL) [urls addObject:vadURL];
        if (paraURL) [urls addObject:paraURL];
        _requiredURLs = urls;
    }
    return self;
}

- (instancetype)initWithModelDirectoryURL:(NSURL *)modelDirectoryURL
                         requiredFileURLs:(NSArray<NSURL *> *)requiredFileURLs {
    self = [super init];
    if (self) {
        _modelDirectoryURL = modelDirectoryURL;
        _asrURL = modelDirectoryURL;
        _requiredURLs = requiredFileURLs ?: @[];
    }
    return self;
}

- (BOOL)allExist {
    NSFileManager *fm = [NSFileManager defaultManager];
    if (_requiredURLs.count == 0) return NO;
    for (NSURL *url in _requiredURLs) {
        BOOL isDir = NO;
        if (![fm fileExistsAtPath:url.path isDirectory:&isDir] || isDir) return NO;
    }
    return YES;
}

@end

@interface SingleDownloadTask : NSObject <NSURLSessionDownloadDelegate>
@property (nonatomic, strong) NSURL *destinationURL;
@property (nonatomic, copy) NSString *label;
@property (nonatomic, copy) void (^onProgress)(int64_t received, int64_t expected);
@property (nonatomic, copy) void (^onComplete)(NSError * _Nullable error);
@end

@implementation SingleDownloadTask {
    NSURLSession *_session;
    BOOL _completed;
}

- (void)startWithURL:(NSURL *)url {
    NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration ephemeralSessionConfiguration];
    _session = [NSURLSession sessionWithConfiguration:cfg delegate:self delegateQueue:nil];
    NSURLSessionDownloadTask *task = [_session downloadTaskWithURL:url];
    [task resume];
}

- (void)URLSession:(NSURLSession *)session
      downloadTask:(NSURLSessionDownloadTask *)downloadTask
      didWriteData:(int64_t)bytesWritten
 totalBytesWritten:(int64_t)totalBytesWritten
totalBytesExpectedToWrite:(int64_t)totalBytesExpectedToWrite {
    if (self.onProgress) {
        self.onProgress(totalBytesWritten, totalBytesExpectedToWrite);
    }
}

- (void)URLSession:(NSURLSession *)session
      downloadTask:(NSURLSessionDownloadTask *)downloadTask
didFinishDownloadingToURL:(NSURL *)location {
    if (_completed) return;
    _completed = YES;

    NSHTTPURLResponse *http = [downloadTask.response isKindOfClass:[NSHTTPURLResponse class]]
        ? (NSHTTPURLResponse *)downloadTask.response : nil;
    if (http && (http.statusCode < 200 || http.statusCode >= 300)) {
        NSError *err = [NSError errorWithDomain:kModelStoreErrorDomain code:http.statusCode userInfo:@{
            NSLocalizedDescriptionKey: [NSString stringWithFormat:@"Download failed for %@ (HTTP %ld)", self.label, (long)http.statusCode]
        }];
        [_session finishTasksAndInvalidate];
        if (self.onComplete) self.onComplete(err);
        return;
    }

    NSError *moveErr = nil;
    NSFileManager *fm = [NSFileManager defaultManager];
    [fm removeItemAtURL:self.destinationURL error:nil];
    [fm moveItemAtURL:location toURL:self.destinationURL error:&moveErr];
    [_session finishTasksAndInvalidate];
    if (self.onComplete) self.onComplete(moveErr);
}

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    if (_completed || !error) return;
    _completed = YES;
    [_session finishTasksAndInvalidate];
    if (self.onComplete) self.onComplete(error);
}

@end

@implementation ModelStore {
    dispatch_queue_t _workQueue;
}

- (instancetype)init {
    return [self initWithModelsDirectory:nil];
}

- (instancetype)initWithModelsDirectory:(NSURL *)modelsDirectory {
    self = [super init];
    if (self) {
        if (modelsDirectory) {
            _modelsDirectory = modelsDirectory;
        } else {
            NSURL *appSupport = [[NSFileManager defaultManager] URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject;
            _modelsDirectory = [[appSupport URLByAppendingPathComponent:@"Speaky" isDirectory:YES]
                                URLByAppendingPathComponent:@"models" isDirectory:YES];
            // Migrate cached models from previous TinyASRHandy folder if present.
            NSFileManager *fm = [NSFileManager defaultManager];
            NSURL *legacyDir = [[appSupport URLByAppendingPathComponent:@"TinyASRHandy" isDirectory:YES]
                                URLByAppendingPathComponent:@"models" isDirectory:YES];
            if (![fm fileExistsAtPath:_modelsDirectory.path] && [fm fileExistsAtPath:legacyDir.path]) {
                NSURL *speakyParent = [_modelsDirectory URLByDeletingLastPathComponent];
                [fm createDirectoryAtURL:speakyParent withIntermediateDirectories:YES attributes:nil error:nil];
                [fm moveItemAtURL:legacyDir toURL:_modelsDirectory error:nil];
            }
        }
        _workQueue = dispatch_queue_create("com.tinyasr.handy.modelstore", DISPATCH_QUEUE_SERIAL);
    }
    return self;
}

- (NSURL *)localURLForModel:(ASRModelDescriptor *)model {
    return [_modelsDirectory URLByAppendingPathComponent:model.localFilename];
}

- (BOOL)isModelDownloaded:(ASRModelDescriptor *)model {
    return [self modelFilesForDescriptor:model].allExist;
}

- (ModelFiles *)modelFiles {
    ASRModelDescriptor *def = [ModelCatalog modelWithID:[ModelCatalog defaultModelID]];
    return [self modelFilesForDescriptor:def];
}

- (BOOL)modelUsesDirectory:(ASRModelDescriptor *)model {
    return model.engineKind == ASREngineKindMoonshine || model.engineKind == ASREngineKindShruti;
}

- (ModelFiles *)modelFilesForDescriptor:(ASRModelDescriptor *)model {
    NSURL *asrURL = [self localURLForModel:model];
    if (model.engineKind == ASREngineKindTinyASR) {
        NSURL *vadURL = [_modelsDirectory URLByAppendingPathComponent:@"silero_vad.onnx"];
        NSURL *paraURL = [_modelsDirectory URLByAppendingPathComponent:@"tinypar.tpar"];
        return [[ModelFiles alloc] initWithAsrURL:asrURL vadURL:vadURL paraURL:paraURL];
    }
    if (model.engineKind == ASREngineKindMoonshine) {
        NSArray<NSString *> *names = @[@"encoder_model_quantized.onnx", @"decoder_model_quantized.onnx", @"tokenizer.json"];
        NSMutableArray<NSURL *> *urls = [NSMutableArray array];
        for (NSString *name in names) [urls addObject:[asrURL URLByAppendingPathComponent:name]];
        return [[ModelFiles alloc] initWithModelDirectoryURL:asrURL requiredFileURLs:urls];
    }
    if (model.engineKind == ASREngineKindShruti) {
        NSArray<NSString *> *names = @[@"frontend.onnx", @"encoder.onnx", @"decoder.onnx", @"shruti.json"];
        NSMutableArray<NSURL *> *urls = [NSMutableArray array];
        for (NSString *name in names) [urls addObject:[asrURL URLByAppendingPathComponent:name]];
        return [[ModelFiles alloc] initWithModelDirectoryURL:asrURL requiredFileURLs:urls];
    }
    return [[ModelFiles alloc] initWithAsrURL:asrURL vadURL:nil paraURL:nil];
}

- (BOOL)deleteModel:(ASRModelDescriptor *)model error:(NSError **)error {
    NSURL *url = [self localURLForModel:model];
    if (![[NSFileManager defaultManager] fileExistsAtPath:url.path]) {
        return YES;
    }
    return [[NSFileManager defaultManager] removeItemAtURL:url error:error];
}

- (NSArray<ModelArtifactSpec *> *)artifactSpecsForModel:(ASRModelDescriptor *)model {
    if (model.engineKind == ASREngineKindMoonshine) {
        // Moonshine sizes differ per checkpoint (English Tiny is 31.5 MB,
        // English Base 66 MB, the non-English Tiny models 31-41 MB). The
        // descriptor carries the true total; split it in the same proportions
        // as the English Tiny reference so progress and the reported size match.
        // The remote files are probed for exact lengths on first download.
        NSString *base = model.remoteURLString;
        NSArray<NSString *> *names = @[@"encoder_model_quantized.onnx", @"decoder_model_quantized.onnx", @"tokenizer.json"];
        double const refTotal = 7937661.0 + 19808496.0 + 3761754.0;
        double const refShare[3] = {7937661.0, 19808496.0, 3761754.0};
        NSMutableArray<ModelArtifactSpec *> *specs = [NSMutableArray array];
        for (NSUInteger i = 0; i < names.count; i++) {
            NSString *remote = [base stringByAppendingFormat:@"/%@%@", (i < 2 ? @"onnx/" : @""), names[i]];
            int64_t bytes = (int64_t)((double)model.sizeBytes * (refShare[i] / refTotal));
            [specs addObject:[self specWithURL:remote filename:names[i] bytes:bytes]];
        }
        return specs;
    }
    if (model.engineKind == ASREngineKindShruti) {
        NSString *base = model.remoteURLString;
        NSArray<NSString *> *names = @[@"frontend.onnx", @"encoder.onnx", @"decoder.onnx", @"shruti.json"];
        NSArray<NSNumber *> *sizes = @[@911143, @10604825, @20480122, @94153];
        NSMutableArray<ModelArtifactSpec *> *specs = [NSMutableArray array];
        for (NSUInteger i = 0; i < names.count; i++) {
            NSString *remote = [base stringByAppendingFormat:@"/%@", names[i]];
            [specs addObject:[self specWithURL:remote filename:names[i] bytes:sizes[i].longLongValue]];
        }
        return specs;
    }

    ModelArtifactSpec *mainSpec = [[ModelArtifactSpec alloc] init];
    mainSpec.remoteURLString = model.remoteURLString;
    mainSpec.localFilename = model.localFilename;
    mainSpec.isGzipped = model.isGzipped;
    mainSpec.expectedBytes = model.sizeBytes;

    if (model.engineKind == ASREngineKindWhisperCpp || model.engineKind == ASREngineKindParakeet) {
        return @[mainSpec];
    }

    ModelArtifactSpec *vad = [[ModelArtifactSpec alloc] init];
    vad.remoteURLString = @"https://raw.githubusercontent.com/dkaraush/tinyasr/main/models/silero_vad.onnx.gz";
    vad.localFilename = @"silero_vad.onnx";
    vad.isGzipped = YES;
    vad.expectedBytes = 1936861;

    ModelArtifactSpec *para = [[ModelArtifactSpec alloc] init];
    para.remoteURLString = @"https://raw.githubusercontent.com/dkaraush/tinyasr/main/models/tinypar.tpar.gz";
    para.localFilename = @"tinypar.tpar";
    para.isGzipped = YES;
    para.expectedBytes = 714848;

    return @[mainSpec, vad, para];
}

- (NSURL *)t5GrammarDirectory {
    return [_modelsDirectory URLByAppendingPathComponent:@"t5-gec" isDirectory:YES];
}

- (NSURL *)coeditGrammarDirectory {
    return [_modelsDirectory URLByAppendingPathComponent:@"coedit-small" isDirectory:YES];
}

- (NSURL *)grammarDirectoryForMode:(GrammarCleanupMode)mode {
    if (mode == GrammarCleanupModeCoeditSmall) {
        return [self coeditGrammarDirectory];
    }
    return [self t5GrammarDirectory];
}

- (ModelArtifactSpec *)specWithURL:(NSString *)url filename:(NSString *)filename bytes:(int64_t)bytes {
    ModelArtifactSpec *spec = [[ModelArtifactSpec alloc] init];
    spec.remoteURLString = url;
    spec.localFilename = filename;
    spec.isGzipped = NO;
    spec.expectedBytes = bytes;
    return spec;
}

- (NSArray<ModelArtifactSpec *> *)grammarArtifactSpecsForMode:(GrammarCleanupMode)mode {
    if (mode == GrammarCleanupModeCoeditSmall) {
        return @[
            [self specWithURL:@"https://huggingface.co/vikasghodke/quietchip-grammar-coedit-small-onnx/resolve/main/onnx/encoder_model_quantized.onnx"
                     filename:@"encoder_model_quantized.onnx"
                        bytes:35612462],
            [self specWithURL:@"https://huggingface.co/vikasghodke/quietchip-grammar-coedit-small-onnx/resolve/main/onnx/decoder_model_merged_quantized.onnx"
                     filename:@"decoder_model_merged_quantized.onnx"
                        bytes:59041810],
            [self specWithURL:@"https://huggingface.co/vikasghodke/quietchip-grammar-coedit-small-onnx/resolve/main/tokenizer.json"
                     filename:@"tokenizer.json"
                        bytes:2422234],
        ];
    }
    return @[
        [self specWithURL:@"https://huggingface.co/visheratin/t5-efficient-tiny-grammar-correction/resolve/main/encoder_model_quant.onnx"
                 filename:@"encoder_model_quant.onnx"
                    bytes:11477401],
        [self specWithURL:@"https://huggingface.co/visheratin/t5-efficient-tiny-grammar-correction/resolve/main/init_decoder_quant.onnx"
                 filename:@"init_decoder_quant.onnx"
                    bytes:20977764],
        [self specWithURL:@"https://huggingface.co/visheratin/t5-efficient-tiny-grammar-correction/resolve/main/tokenizer.json"
                 filename:@"tokenizer.json"
                    bytes:2422164],
    ];
}

- (BOOL)isGrammarModelDownloadedForMode:(GrammarCleanupMode)mode {
    if (mode != GrammarCleanupModeT5Tiny && mode != GrammarCleanupModeCoeditSmall) {
        return YES;
    }
    NSFileManager *fm = [NSFileManager defaultManager];
    NSURL *dir = [self grammarDirectoryForMode:mode];
    for (ModelArtifactSpec *spec in [self grammarArtifactSpecsForMode:mode]) {
        NSURL *p = [dir URLByAppendingPathComponent:spec.localFilename];
        NSDictionary *attrs = [fm attributesOfItemAtPath:p.path error:nil];
        if (!attrs || [attrs[NSFileSize] longLongValue] <= 0) {
            return NO;
        }
    }
    return YES;
}

- (BOOL)deleteGrammarModelForMode:(GrammarCleanupMode)mode error:(NSError **)error {
    NSURL *dir = [self grammarDirectoryForMode:mode];
    if (![[NSFileManager defaultManager] fileExistsAtPath:dir.path]) {
        return YES;
    }
    return [[NSFileManager defaultManager] removeItemAtURL:dir error:error];
}

- (void)ensureGrammarModelAvailableForMode:(GrammarCleanupMode)mode
                                  progress:(ModelDownloadProgressBlock)progress
                                completion:(void (^)(NSURL * _Nullable modelDir, NSError * _Nullable error))completion {
    NSURL *dir = [self grammarDirectoryForMode:mode];
    NSString *readyMsg = (mode == GrammarCleanupModeCoeditSmall)
        ? @"CoEdIT-Small grammar model ready"
        : @"T5 grammar model ready";
    if ([self isGrammarModelDownloadedForMode:mode]) {
        progress(1.0, readyMsg);
        completion(dir, nil);
        return;
    }
    [self downloadArtifactSpecs:[self grammarArtifactSpecsForMode:mode]
                    toDirectory:dir
                   readyMessage:readyMsg
                       progress:progress
                     completion:^(NSError * _Nullable error) {
        completion(error ? nil : dir, error);
    }];
}

- (BOOL)isT5GrammarDownloaded {
    return [self isGrammarModelDownloadedForMode:GrammarCleanupModeT5Tiny];
}

- (BOOL)deleteT5GrammarWithError:(NSError **)error {
    return [self deleteGrammarModelForMode:GrammarCleanupModeT5Tiny error:error];
}

- (void)ensureModelsAvailableWithProgress:(ModelDownloadProgressBlock)progress
                               completion:(ModelDownloadCompletionBlock)completion {
    ASRModelDescriptor *def = [ModelCatalog modelWithID:[ModelCatalog defaultModelID]];
    [self ensureModelAvailable:def progress:progress completion:completion];
}

- (void)ensureT5GrammarAvailableWithProgress:(ModelDownloadProgressBlock)progress
                                  completion:(void (^)(NSURL * _Nullable modelDir, NSError * _Nullable error))completion {
    [self ensureGrammarModelAvailableForMode:GrammarCleanupModeT5Tiny progress:progress completion:completion];
}

- (void)ensureModelAvailable:(ASRModelDescriptor *)model
                    progress:(ModelDownloadProgressBlock)progress
                  completion:(ModelDownloadCompletionBlock)completion {
    ModelFiles *files = [self modelFilesForDescriptor:model];
    if (files.allExist) {
        progress(1.0, @"Models ready");
        completion(files, nil);
        return;
    }
    NSURL *targetDir = [self modelUsesDirectory:model] ? [self localURLForModel:model] : self.modelsDirectory;
    [self downloadArtifactSpecs:[self artifactSpecsForModel:model]
                    toDirectory:targetDir
                   readyMessage:@"Models ready"
                       progress:progress
                     completion:^(NSError * _Nullable error) {
        completion(error ? nil : [self modelFilesForDescriptor:model], error);
    }];
}

- (void)downloadArtifactSpecs:(NSArray<ModelArtifactSpec *> *)specs
                  toDirectory:(NSURL *)targetDir
                 readyMessage:(NSString *)readyMessage
                     progress:(ModelDownloadProgressBlock)progress
                   completion:(void (^)(NSError * _Nullable error))completion {
    dispatch_async(_workQueue, ^{
        NSFileManager *fm = [NSFileManager defaultManager];
        NSError *dirErr = nil;
        if (![fm createDirectoryAtURL:targetDir withIntermediateDirectories:YES attributes:nil error:&dirErr]) {
            completion(dirErr);
            return;
        }

        int64_t totalExpected = 0;
        for (ModelArtifactSpec *s in specs) {
            totalExpected += s.expectedBytes;
        }
        int64_t completedBytes = 0;

        for (ModelArtifactSpec *spec in specs) {
            NSURL *destURL = [targetDir URLByAppendingPathComponent:spec.localFilename];
            if ([fm fileExistsAtPath:destURL.path]) {
                completedBytes += spec.expectedBytes;
                double frac = (double)completedBytes / (double)MAX(1, totalExpected);
                progress(frac, [NSString stringWithFormat:@"Ready: %@", spec.localFilename]);
                continue;
            }

            NSURL *downloadTemp = [targetDir URLByAppendingPathComponent:[spec.localFilename stringByAppendingString:@".download"]];
            NSURL *unpackedTemp = [targetDir URLByAppendingPathComponent:[spec.localFilename stringByAppendingString:@".tmp"]];
            [fm removeItemAtURL:downloadTemp error:nil];
            [fm removeItemAtURL:unpackedTemp error:nil];

            dispatch_semaphore_t sem = dispatch_semaphore_create(0);
            __block NSError *dlError = nil;
            int64_t baseBytes = completedBytes;

            SingleDownloadTask *task = [[SingleDownloadTask alloc] init];
            task.destinationURL = downloadTemp;
            task.label = spec.localFilename;
            task.onProgress = ^(int64_t received, int64_t expected) {
                int64_t denom = MAX(expected, spec.expectedBytes);
                int64_t current = baseBytes + MIN(received, denom);
                double frac = MIN(0.99, (double)current / (double)MAX(1, totalExpected));
                progress(frac, [NSString stringWithFormat:@"Downloading %@…", spec.localFilename]);
            };
            task.onComplete = ^(NSError * _Nullable err) {
                dlError = err;
                dispatch_semaphore_signal(sem);
            };
            [task startWithURL:[NSURL URLWithString:spec.remoteURLString]];
            dispatch_semaphore_wait(sem, DISPATCH_TIME_FOREVER);

            if (dlError) {
                [fm removeItemAtURL:downloadTemp error:nil];
                completion(dlError);
                return;
            }

            if (spec.isGzipped) {
                double unpackFrac = MIN(0.99, (double)(baseBytes + spec.expectedBytes) / (double)MAX(1, totalExpected));
                progress(unpackFrac, [NSString stringWithFormat:@"Unpacking %@…", spec.localFilename]);

                NSError *gzErr = nil;
                if (![GzipDecoder decompressFileAtURL:downloadTemp toURL:unpackedTemp error:&gzErr]) {
                    [fm removeItemAtURL:downloadTemp error:nil];
                    [fm removeItemAtURL:unpackedTemp error:nil];
                    completion(gzErr);
                    return;
                }
                [fm removeItemAtURL:downloadTemp error:nil];
                [fm removeItemAtURL:destURL error:nil];

                NSError *moveErr = nil;
                if (![fm moveItemAtURL:unpackedTemp toURL:destURL error:&moveErr]) {
                    completion(moveErr);
                    return;
                }
            } else {
                [fm removeItemAtURL:destURL error:nil];
                NSError *moveErr = nil;
                if (![fm moveItemAtURL:downloadTemp toURL:destURL error:&moveErr]) {
                    completion(moveErr);
                    return;
                }
            }

            completedBytes += spec.expectedBytes;
        }

        progress(1.0, readyMessage);
        completion(nil);
    });
}

@end
