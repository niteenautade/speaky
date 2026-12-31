#import "TranscriptHistoryStore.h"
#import "AppLogger.h"
#import <math.h>
#import <stdint.h>
#import <string.h>

static const NSUInteger kTranscriptHistoryLimit = 20;
static const double kTranscriptHistorySampleRate = 16000.0;

static void THWriteUInt16LE(uint8_t *bytes, uint16_t value) {
    bytes[0] = (uint8_t)(value & 0xFF);
    bytes[1] = (uint8_t)((value >> 8) & 0xFF);
}

static void THWriteUInt32LE(uint8_t *bytes, uint32_t value) {
    bytes[0] = (uint8_t)(value & 0xFF);
    bytes[1] = (uint8_t)((value >> 8) & 0xFF);
    bytes[2] = (uint8_t)((value >> 16) & 0xFF);
    bytes[3] = (uint8_t)((value >> 24) & 0xFF);
}

static BOOL THIsSafeFileName(NSString *fileName) {
    if (fileName.length == 0) return NO;
    if ([fileName isEqualToString:fileName.lastPathComponent] == NO) return NO;
    if ([fileName containsString:@"/"] || [fileName containsString:@"\\"] || [fileName containsString:@".."]) return NO;
    return YES;
}

@interface TranscriptHistoryEntry ()
@property (nonatomic, copy, readwrite) NSString *entryID;
@property (nonatomic, strong, readwrite) NSDate *createdAt;
@property (nonatomic, copy, readwrite) NSString *rawText;
@property (nonatomic, copy, readwrite) NSString *correctedText;
@property (nonatomic, copy, readwrite, nullable) NSString *audioFileName;
@property (nonatomic, assign, readwrite) double audioDurationSeconds;
@property (nonatomic, copy, readwrite, nullable) NSString *targetAppName;
@property (nonatomic, copy, readwrite, nullable) NSString *targetAppBundleID;
@property (nonatomic, assign, readwrite) TranscriptDeliveryOutcome deliveryOutcome;

- (instancetype)initWithEntryID:(NSString *)entryID
                      createdAt:(NSDate *)createdAt
                        rawText:(NSString *)rawText
                  correctedText:(NSString *)correctedText
                  audioFileName:(nullable NSString *)audioFileName
           audioDurationSeconds:(double)audioDurationSeconds
                  targetAppName:(nullable NSString *)targetAppName
               targetAppBundleID:(nullable NSString *)targetAppBundleID
                deliveryOutcome:(TranscriptDeliveryOutcome)deliveryOutcome;
@end

@implementation TranscriptHistoryEntry

- (instancetype)initWithEntryID:(NSString *)entryID
                      createdAt:(NSDate *)createdAt
                        rawText:(NSString *)rawText
                  correctedText:(NSString *)correctedText
                  audioFileName:(nullable NSString *)audioFileName
           audioDurationSeconds:(double)audioDurationSeconds
                  targetAppName:(nullable NSString *)targetAppName
               targetAppBundleID:(nullable NSString *)targetAppBundleID
                deliveryOutcome:(TranscriptDeliveryOutcome)deliveryOutcome {
    self = [super init];
    if (self) {
        _entryID = [entryID copy];
        _createdAt = createdAt;
        _rawText = [rawText copy];
        _correctedText = [correctedText copy];
        _audioFileName = [audioFileName copy];
        _audioDurationSeconds = audioDurationSeconds;
        _targetAppName = [targetAppName copy];
        _targetAppBundleID = [targetAppBundleID copy];
        _deliveryOutcome = deliveryOutcome;
    }
    return self;
}

- (NSDictionary *)dictionaryRepresentation {
    NSMutableDictionary *dict = [NSMutableDictionary dictionary];
    dict[@"entryID"] = self.entryID;
    dict[@"createdAt"] = @([self.createdAt timeIntervalSince1970]);
    dict[@"rawText"] = self.rawText;
    dict[@"correctedText"] = self.correctedText;
    if (self.audioFileName.length > 0) dict[@"audioFileName"] = self.audioFileName;
    dict[@"audioDurationSeconds"] = @(self.audioDurationSeconds);
    if (self.targetAppName.length > 0) dict[@"targetAppName"] = self.targetAppName;
    if (self.targetAppBundleID.length > 0) dict[@"targetAppBundleID"] = self.targetAppBundleID;
    dict[@"deliveryOutcome"] = (self.deliveryOutcome == TranscriptDeliveryOutcomeCopiedToClipboard)
        ? @"copied"
        : @"pasted";
    return dict;
}

@end

@implementation TranscriptHistoryStore {
    NSURL *_rootDirectory;
    NSURL *_audioDirectory;
    NSURL *_metadataURL;
    NSMutableArray<TranscriptHistoryEntry *> *_entries;
    NSLock *_entriesLock;
    dispatch_queue_t _mutationQueue;
}

- (instancetype)init {
    return [self initWithRootDirectory:nil];
}

- (instancetype)initWithRootDirectory:(nullable NSURL *)rootDirectory {
    self = [super init];
    if (self) {
        if (rootDirectory) {
            _rootDirectory = rootDirectory;
        } else {
            NSURL *appSupport = [[NSFileManager defaultManager]
                URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject;
            _rootDirectory = [[appSupport URLByAppendingPathComponent:@"Speaky" isDirectory:YES]
                URLByAppendingPathComponent:@"history" isDirectory:YES];
        }
        _audioDirectory = [_rootDirectory URLByAppendingPathComponent:@"audio" isDirectory:YES];
        _metadataURL = [_rootDirectory URLByAppendingPathComponent:@"history.json"];
        _entries = [NSMutableArray array];
        _entriesLock = [[NSLock alloc] init];
        _mutationQueue = dispatch_queue_create("com.tinyasr.handy.transcript-history", DISPATCH_QUEUE_SERIAL);
        [self loadEntriesFromDisk];
    }
    return self;
}

- (NSArray<TranscriptHistoryEntry *> *)entries {
    [_entriesLock lock];
    NSArray<TranscriptHistoryEntry *> *snapshot = [_entries copy];
    [_entriesLock unlock];
    return snapshot ?: @[];
}

#pragma mark - Persistence

- (void)loadEntriesFromDisk {
    NSData *data = [NSData dataWithContentsOfURL:_metadataURL];
    if (!data) return;

    NSError *jsonError = nil;
    id root = [NSJSONSerialization JSONObjectWithData:data options:0 error:&jsonError];
    if (![root isKindOfClass:[NSDictionary class]]) {
        TinyLog(@"Transcript history metadata is invalid JSON: %@", jsonError.localizedDescription ?: @"unexpected root");
        return;
    }
    id rawEntries = ((NSDictionary *)root)[@"entries"];
    if (![rawEntries isKindOfClass:[NSArray class]]) {
        TinyLog(@"Transcript history metadata missing entries array");
        return;
    }

    NSMutableArray<TranscriptHistoryEntry *> *loaded = [NSMutableArray array];
    for (id item in (NSArray *)rawEntries) {
        if (![item isKindOfClass:[NSDictionary class]]) continue;
        TranscriptHistoryEntry *entry = [self entryFromDictionary:(NSDictionary *)item];
        if (entry) [loaded addObject:entry];
    }
    NSArray<TranscriptHistoryEntry *> *overLimit = @[];
    if (loaded.count > kTranscriptHistoryLimit) {
        NSRange evictRange = NSMakeRange(kTranscriptHistoryLimit, loaded.count - kTranscriptHistoryLimit);
        overLimit = [loaded subarrayWithRange:evictRange];
        [loaded removeObjectsInRange:evictRange];
    }

    [_entriesLock lock];
    _entries = loaded;
    [_entriesLock unlock];

    if (overLimit.count > 0) {
        for (TranscriptHistoryEntry *entry in overLimit) {
            [self removeAudioForEntry:entry];
        }
        [self persistEntries:loaded];
    }
}

- (nullable TranscriptHistoryEntry *)entryFromDictionary:(NSDictionary *)dict {
    id entryIDObj = dict[@"entryID"];
    id createdAtObj = dict[@"createdAt"];
    id rawTextObj = dict[@"rawText"];
    id correctedTextObj = dict[@"correctedText"];
    id outcomeObj = dict[@"deliveryOutcome"];

    if (![entryIDObj isKindOfClass:[NSString class]] ||
        !THIsSafeFileName(entryIDObj) ||
        ![createdAtObj isKindOfClass:[NSNumber class]] ||
        ![rawTextObj isKindOfClass:[NSString class]] ||
        ![correctedTextObj isKindOfClass:[NSString class]] ||
        ![outcomeObj isKindOfClass:[NSString class]]) {
        return nil;
    }

    NSString *entryID = (NSString *)entryIDObj;
    TranscriptDeliveryOutcome outcome;
    if ([outcomeObj isEqualToString:@"pasted"]) {
        outcome = TranscriptDeliveryOutcomePasted;
    } else if ([outcomeObj isEqualToString:@"copied"]) {
        outcome = TranscriptDeliveryOutcomeCopiedToClipboard;
    } else {
        return nil;
    }

    NSString *audioFileName = nil;
    double audioDuration = 0.0;
    id audioNameObj = dict[@"audioFileName"];
    if ([audioNameObj isKindOfClass:[NSString class]] && [(NSString *)audioNameObj length] > 0) {
        NSString *candidate = (NSString *)audioNameObj;
        NSString *expectedName = [NSString stringWithFormat:@"%@.wav", entryID];
        if (THIsSafeFileName(candidate) && [candidate isEqualToString:expectedName]) {
            audioFileName = candidate;
            id durationObj = dict[@"audioDurationSeconds"];
            if ([durationObj isKindOfClass:[NSNumber class]]) {
                double value = [(NSNumber *)durationObj doubleValue];
                audioDuration = (isfinite(value) && value > 0.0) ? value : 0.0;
            }
        }
    }

    NSString *appName = [dict[@"targetAppName"] isKindOfClass:[NSString class]]
        ? (NSString *)dict[@"targetAppName"] : nil;
    NSString *bundleID = [dict[@"targetAppBundleID"] isKindOfClass:[NSString class]]
        ? (NSString *)dict[@"targetAppBundleID"] : nil;

    return [[TranscriptHistoryEntry alloc] initWithEntryID:entryID
                                                 createdAt:[NSDate dateWithTimeIntervalSince1970:[(NSNumber *)createdAtObj doubleValue]]
                                                   rawText:(NSString *)rawTextObj
                                             correctedText:(NSString *)correctedTextObj
                                             audioFileName:audioFileName
                                      audioDurationSeconds:audioDuration
                                             targetAppName:appName
                                          targetAppBundleID:bundleID
                                           deliveryOutcome:outcome];
}

- (BOOL)persistEntries:(NSArray<TranscriptHistoryEntry *> *)entries {
    NSMutableArray<NSDictionary *> *serialized = [NSMutableArray arrayWithCapacity:entries.count];
    for (TranscriptHistoryEntry *entry in entries) {
        [serialized addObject:[entry dictionaryRepresentation]];
    }
    NSDictionary *root = @{@"version": @1, @"entries": serialized};

    NSError *jsonError = nil;
    NSData *data = [NSJSONSerialization dataWithJSONObject:root
                                                   options:NSJSONWritingPrettyPrinted
                                                     error:&jsonError];
    if (!data) {
        TinyLog(@"Failed to serialize transcript history: %@", jsonError.localizedDescription);
        return NO;
    }

    NSError *dirError = nil;
    if (![[NSFileManager defaultManager] createDirectoryAtURL:_rootDirectory
                                  withIntermediateDirectories:YES
                                                   attributes:nil
                                                        error:&dirError]) {
        TinyLog(@"Failed to create transcript history directory: %@", dirError.localizedDescription);
        return NO;
    }

    NSError *writeError = nil;
    if (![data writeToURL:_metadataURL options:NSDataWritingAtomic error:&writeError]) {
        TinyLog(@"Failed to write transcript history metadata: %@", writeError.localizedDescription);
        return NO;
    }
    return YES;
}

#pragma mark - Audio

- (nullable NSURL *)audioURLForEntry:(TranscriptHistoryEntry *)entry {
    if (entry.audioFileName.length == 0 || !THIsSafeFileName(entry.audioFileName)) return nil;
    return [_audioDirectory URLByAppendingPathComponent:entry.audioFileName];
}

- (BOOL)hasAudioForEntry:(TranscriptHistoryEntry *)entry {
    NSURL *url = [self audioURLForEntry:entry];
    if (!url) return NO;
    BOOL isDirectory = NO;
    if (![[NSFileManager defaultManager] fileExistsAtPath:url.path isDirectory:&isDirectory]) return NO;
    return !isDirectory;
}

- (void)removeAudioForEntry:(TranscriptHistoryEntry *)entry {
    NSURL *url = [self audioURLForEntry:entry];
    if (!url) return;
    NSError *error = nil;
    if (![[NSFileManager defaultManager] removeItemAtURL:url error:&error] &&
        error.code != NSFileNoSuchFileError) {
        TinyLog(@"Failed to remove history audio %@: %@", url.lastPathComponent, error.localizedDescription);
    }
}

- (nullable NSData *)wavDataFromFloatPCM:(NSData *)pcm duration:(double *)duration {
    if (pcm.length < sizeof(float)) return nil;
    NSUInteger frameCount = pcm.length / sizeof(float);
    if (frameCount > (UINT32_MAX - 44) / 2) return nil;

    const float *samples = (const float *)pcm.bytes;
    NSUInteger dataByteCount = frameCount * 2;
    NSMutableData *wav = [NSMutableData dataWithLength:44 + dataByteCount];
    uint8_t *bytes = (uint8_t *)wav.mutableBytes;

    memcpy(bytes, "RIFF", 4);
    THWriteUInt32LE(bytes + 4, (uint32_t)(36 + dataByteCount));
    memcpy(bytes + 8, "WAVE", 4);
    memcpy(bytes + 12, "fmt ", 4);
    THWriteUInt32LE(bytes + 16, 16);
    THWriteUInt16LE(bytes + 20, 1);
    THWriteUInt16LE(bytes + 22, 1);
    THWriteUInt32LE(bytes + 24, (uint32_t)kTranscriptHistorySampleRate);
    THWriteUInt32LE(bytes + 28, (uint32_t)(kTranscriptHistorySampleRate * 2.0));
    THWriteUInt16LE(bytes + 32, 2);
    THWriteUInt16LE(bytes + 34, 16);
    memcpy(bytes + 36, "data", 4);
    THWriteUInt32LE(bytes + 40, (uint32_t)dataByteCount);

    uint8_t *out = bytes + 44;
    for (NSUInteger i = 0; i < frameCount; i++) {
        float sample = samples[i];
        if (!isfinite(sample)) sample = 0.0f;
        if (sample > 1.0f) sample = 1.0f;
        if (sample < -1.0f) sample = -1.0f;
        int16_t pcm16 = (int16_t)lrintf(sample * 32767.0f);
        out[i * 2] = (uint8_t)(pcm16 & 0xFF);
        out[i * 2 + 1] = (uint8_t)((pcm16 >> 8) & 0xFF);
    }

    if (duration) *duration = (double)frameCount / kTranscriptHistorySampleRate;
    return wav;
}

#pragma mark - Mutations

- (void)addEntryWithRawText:(NSString *)rawText
              correctedText:(NSString *)correctedText
            floatPCM16kMono:(nullable NSData *)pcm
             targetAppName:(nullable NSString *)targetAppName
          targetAppBundleID:(nullable NSString *)targetAppBundleID
           deliveryOutcome:(TranscriptDeliveryOutcome)outcome
                 completion:(nullable void (^)(TranscriptHistoryEntry * _Nullable entry))completion {
    NSString *rawCopy = [rawText copy] ?: @"";
    NSString *correctedCopy = [correctedText copy] ?: @"";
    NSData *pcmCopy = [pcm copy];
    NSString *appNameCopy = [targetAppName copy];
    NSString *bundleIDCopy = [targetAppBundleID copy];

    dispatch_async(_mutationQueue, ^{
        NSString *entryID = [NSUUID UUID].UUIDString;
        NSDate *createdAt = [NSDate date];
        NSString *audioFileName = nil;
        double duration = 0.0;

        if (pcmCopy.length >= sizeof(float)) {
            NSData *wavData = [self wavDataFromFloatPCM:pcmCopy duration:&duration];
            if (wavData.length > 0) {
                NSString *candidate = [NSString stringWithFormat:@"%@.wav", entryID];
                NSError *dirError = nil;
                BOOL dirOK = [[NSFileManager defaultManager] createDirectoryAtURL:self->_audioDirectory
                                                         withIntermediateDirectories:YES
                                                                          attributes:nil
                                                                               error:&dirError];
                NSError *writeError = nil;
                NSURL *fileURL = [self->_audioDirectory URLByAppendingPathComponent:candidate];
                if (dirOK && [wavData writeToURL:fileURL options:NSDataWritingAtomic error:&writeError]) {
                    audioFileName = candidate;
                } else {
                    duration = 0.0;
                    TinyLog(@"Failed to write history audio: %@", writeError.localizedDescription ?: dirError.localizedDescription);
                }
            } else {
                duration = 0.0;
            }
        }

        TranscriptHistoryEntry *entry = [[TranscriptHistoryEntry alloc] initWithEntryID:entryID
                                                                              createdAt:createdAt
                                                                                rawText:rawCopy
                                                                          correctedText:correctedCopy
                                                                          audioFileName:audioFileName
                                                                   audioDurationSeconds:duration
                                                                          targetAppName:appNameCopy
                                                                       targetAppBundleID:bundleIDCopy
                                                                        deliveryOutcome:outcome];

        NSArray<TranscriptHistoryEntry *> *evicted = @[];
        [self->_entriesLock lock];
        [self->_entries insertObject:entry atIndex:0];
        if (self->_entries.count > kTranscriptHistoryLimit) {
            NSRange evictRange = NSMakeRange(kTranscriptHistoryLimit, self->_entries.count - kTranscriptHistoryLimit);
            evicted = [self->_entries subarrayWithRange:evictRange];
            [self->_entries removeObjectsInRange:evictRange];
        }
        NSArray<TranscriptHistoryEntry *> *snapshot = [self->_entries copy];
        [self->_entriesLock unlock];

        [self persistEntries:snapshot];
        for (TranscriptHistoryEntry *oldEntry in evicted) {
            [self removeAudioForEntry:oldEntry];
        }

        if (completion) {
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(entry);
            });
        }
    });
}

- (void)removeEntryWithID:(NSString *)entryID {
    if (entryID.length == 0) return;
    NSString *targetID = [entryID copy];
    dispatch_sync(_mutationQueue, ^{
        TranscriptHistoryEntry *found = nil;
        [self->_entriesLock lock];
        for (NSUInteger i = 0; i < self->_entries.count; i++) {
            if ([self->_entries[i].entryID isEqualToString:targetID]) {
                found = self->_entries[i];
                [self->_entries removeObjectAtIndex:i];
                break;
            }
        }
        NSArray<TranscriptHistoryEntry *> *snapshot = [self->_entries copy];
        [self->_entriesLock unlock];

        if (!found) return;
        [self persistEntries:snapshot];
        [self removeAudioForEntry:found];
    });
}

- (void)clearAllEntries {
    dispatch_sync(_mutationQueue, ^{
        [self->_entriesLock lock];
        [self->_entries removeAllObjects];
        NSArray<TranscriptHistoryEntry *> *snapshot = @[];
        [self->_entriesLock unlock];
        [self persistEntries:snapshot];

        NSFileManager *fm = [NSFileManager defaultManager];
        NSError *listError = nil;
        NSArray<NSURL *> *items = [fm contentsOfDirectoryAtURL:self->_audioDirectory
                                   includingPropertiesForKeys:nil
                                                      options:0
                                                        error:&listError];
        if (!items && listError.code != NSFileReadNoSuchFileError) {
            TinyLog(@"Failed to list history audio directory: %@", listError.localizedDescription);
        }
        for (NSURL *url in items) {
            NSError *removeError = nil;
            if (![fm removeItemAtURL:url error:&removeError] && removeError.code != NSFileNoSuchFileError) {
                TinyLog(@"Failed to remove history audio %@: %@", url.lastPathComponent, removeError.localizedDescription);
            }
        }
    });
}

@end
