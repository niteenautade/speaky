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

@implementation ModelFiles

- (instancetype)initWithAsrURL:(NSURL *)asrURL
                        vadURL:(nullable NSURL *)vadURL
                       paraURL:(nullable NSURL *)paraURL {
    self = [super init];
    if (self) {
        _asrURL = asrURL;
        _vadURL = vadURL;
        _paraURL = paraURL;
    }
    return self;
}

- (BOOL)allExist {
    NSFileManager *fm = [NSFileManager defaultManager];
    if (![fm fileExistsAtPath:_asrURL.path]) return NO;
    if (_vadURL && ![fm fileExistsAtPath:_vadURL.path]) return NO;
    if (_paraURL && ![fm fileExistsAtPath:_paraURL.path]) return NO;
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

- (ModelFiles *)modelFilesForDescriptor:(ASRModelDescriptor *)model {
    NSURL *asrURL = [self localURLForModel:model];
    if (model.engineKind == ASREngineKindTinyASR) {
        NSURL *vadURL = [_modelsDirectory URLByAppendingPathComponent:@"silero_vad.onnx"];
        NSURL *paraURL = [_modelsDirectory URLByAppendingPathComponent:@"tinypar.tpar"];
        return [[ModelFiles alloc] initWithAsrURL:asrURL vadURL:vadURL paraURL:paraURL];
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
    ModelArtifactSpec *mainSpec = [[ModelArtifactSpec alloc] init];
    mainSpec.remoteURLString = model.remoteURLString;
    mainSpec.localFilename = model.localFilename;
    mainSpec.isGzipped = model.isGzipped;
    mainSpec.expectedBytes = model.sizeBytes;

    if (model.engineKind == ASREngineKindWhisperCpp) {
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

- (void)ensureModelsAvailableWithProgress:(ModelDownloadProgressBlock)progress
                               completion:(ModelDownloadCompletionBlock)completion {
    ASRModelDescriptor *def = [ModelCatalog modelWithID:[ModelCatalog defaultModelID]];
    [self ensureModelAvailable:def progress:progress completion:completion];
}

- (void)ensureModelAvailable:(ASRModelDescriptor *)model
                    progress:(ModelDownloadProgressBlock)progress
                  completion:(ModelDownloadCompletionBlock)completion {
    dispatch_async(_workQueue, ^{
        NSFileManager *fm = [NSFileManager defaultManager];
        NSError *dirErr = nil;
        if (![fm createDirectoryAtURL:self.modelsDirectory withIntermediateDirectories:YES attributes:nil error:&dirErr]) {
            completion(nil, dirErr);
            return;
        }

        ModelFiles *files = [self modelFilesForDescriptor:model];
        if (files.allExist) {
            progress(1.0, @"Models ready");
            completion(files, nil);
            return;
        }

        NSArray<ModelArtifactSpec *> *specs = [self artifactSpecsForModel:model];
        int64_t totalExpected = 0;
        for (ModelArtifactSpec *s in specs) {
            totalExpected += s.expectedBytes;
        }
        int64_t completedBytes = 0;

        for (ModelArtifactSpec *spec in specs) {
            NSURL *destURL = [self.modelsDirectory URLByAppendingPathComponent:spec.localFilename];
            if ([fm fileExistsAtPath:destURL.path]) {
                completedBytes += spec.expectedBytes;
                double frac = (double)completedBytes / (double)MAX(1, totalExpected);
                progress(frac, [NSString stringWithFormat:@"Ready: %@", spec.localFilename]);
                continue;
            }

            NSURL *downloadTemp = [self.modelsDirectory URLByAppendingPathComponent:[spec.localFilename stringByAppendingString:@".download"]];
            NSURL *unpackedTemp = [self.modelsDirectory URLByAppendingPathComponent:[spec.localFilename stringByAppendingString:@".tmp"]];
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
                completion(nil, dlError);
                return;
            }

            if (spec.isGzipped) {
                double unpackFrac = MIN(0.99, (double)(baseBytes + spec.expectedBytes) / (double)MAX(1, totalExpected));
                progress(unpackFrac, [NSString stringWithFormat:@"Unpacking %@…", spec.localFilename]);

                NSError *gzErr = nil;
                if (![GzipDecoder decompressFileAtURL:downloadTemp toURL:unpackedTemp error:&gzErr]) {
                    [fm removeItemAtURL:downloadTemp error:nil];
                    [fm removeItemAtURL:unpackedTemp error:nil];
                    completion(nil, gzErr);
                    return;
                }
                [fm removeItemAtURL:downloadTemp error:nil];
                [fm removeItemAtURL:destURL error:nil];

                NSError *moveErr = nil;
                if (![fm moveItemAtURL:unpackedTemp toURL:destURL error:&moveErr]) {
                    completion(nil, moveErr);
                    return;
                }
            } else {
                [fm removeItemAtURL:destURL error:nil];
                NSError *moveErr = nil;
                if (![fm moveItemAtURL:downloadTemp toURL:destURL error:&moveErr]) {
                    completion(nil, moveErr);
                    return;
                }
            }

            completedBytes += spec.expectedBytes;
        }

        progress(1.0, @"Models ready");
        completion([self modelFilesForDescriptor:model], nil);
    });
}

@end
