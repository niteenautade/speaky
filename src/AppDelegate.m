#import "AppDelegate.h"
#import "ASREngine.h"
#import "AppLogger.h"
#import "AppSettings.h"
#import "AudioCapture.h"
#import "FillerWordRemover.h"
#import "FloatingHUD.h"
#import "GrammarCleanupEngine.h"
#import "ModelCatalog.h"
#import "ModelStore.h"
#import "MoonshineASREngine.h"
#import "OptionKeyMonitor.h"
#import "ParakeetASREngine.h"
#import "PermissionManager.h"
#import "SelfCorrectionDetector.h"
#import "ShrutiASREngine.h"
#import "SettingsWindowController.h"
#import "StatusBarController.h"
#import "TextFormatter.h"
#import "TextInjector.h"
#import "TranscriptHistoryStore.h"
#import "TinyASREngine.h"
#import "WhisperASREngine.h"
#import "WordDictionary.h"
#import <AVFoundation/AVFoundation.h>
#import <QuartzCore/QuartzCore.h>

@implementation AppDelegate {
    AppSettings *_settings;
    ModelStore *_modelStore;
    PermissionManager *_permissions;
    AudioCapture *_audioCapture;
    FloatingHUDController *_hud;
    StatusBarController *_statusBar;
    SettingsWindowController *_settingsWindow;
    OptionKeyMonitor *_keyMonitor;
    GrammarCleanupEngine *_cleanupEngine;
    TranscriptHistoryStore *_historyStore;
    NSMutableData *_recordingPCM;
    NSLock *_recordingPCMLock;
    BOOL _isDownloadingT5;

    id<ASREngine> _engine;
    NSMutableDictionary<NSString *, id<ASREngine>> *_engineCache;
    NSMutableArray<NSString *> *_engineCacheOrder;
    ASRModelDescriptor *_activeModel;
    BOOL _isRecording;
    BOOL _isLockedRecording;
    BOOL _isLoadingModels;
    NSTimer *_permissionPollTimer;
    float _latestLevel;
    NSString *_latestPreview;
    NSUInteger _capturedSampleBytes;
    NSUInteger _capturedBuffers;
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    TinyLog(@"Speaky launching (macOS %@)", [[NSProcessInfo processInfo] operatingSystemVersionString]);
    _settings = [[AppSettings alloc] init];
    _modelStore = [[ModelStore alloc] init];
    _permissions = [[PermissionManager alloc] init];
    _audioCapture = [[AudioCapture alloc] init];
    _audioCapture.preferredDeviceUID = _settings.preferredInputDeviceUID;
    _audioCapture.micGainMode = _settings.micGainMode;
    _hud = [[FloatingHUDController alloc] init];
    _statusBar = [[StatusBarController alloc] initWithSettings:_settings];
    _keyMonitor = [[OptionKeyMonitor alloc] initWithChoice:_settings.optionKeyChoice];
    _keyMonitor.doubleTapLockEnabled = _settings.doubleTapLockEnabled;
    _cleanupEngine = [[GrammarCleanupEngine alloc] init];
    _recordingPCMLock = [[NSLock alloc] init];
    _historyStore = [[TranscriptHistoryStore alloc] init];
    _engineCache = [NSMutableDictionary dictionary];
    _engineCacheOrder = [NSMutableArray array];
    _latestPreview = @"";
    _activeModel = [ModelCatalog modelWithID:_settings.selectedModelID] ?: [ModelCatalog allModels].firstObject;
    if (_settings.grammarCleanupMode == GrammarCleanupModeT5Tiny ||
        _settings.grammarCleanupMode == GrammarCleanupModeCoeditSmall) {
        [_cleanupEngine preloadModelForMode:_settings.grammarCleanupMode modelStore:_modelStore];
    }

    __weak typeof(self) weakSelf = self;
    _statusBar.onSettingsChanged = ^{
        __strong typeof(weakSelf) s = weakSelf;
        if (!s) return;
        s->_keyMonitor.optionKeyChoice = s->_settings.optionKeyChoice;
        s->_keyMonitor.doubleTapLockEnabled = s->_settings.doubleTapLockEnabled;
        s->_audioCapture.preferredDeviceUID = s->_settings.preferredInputDeviceUID;
        s->_audioCapture.micGainMode = s->_settings.micGainMode;
        [s updatePermissionUI];
    };
    _statusBar.onOpenSettings = ^{
        [weakSelf showSettingsWindow];
    };
    _statusBar.onRequestPermissions = ^{
        [weakSelf promptAllPermissions];
    };
    _statusBar.onRetryModelDownload = ^{
        [weakSelf loadActiveModel];
    };
    _keyMonitor.onAction = ^(OptionPTTAction action) {
        [weakSelf handlePTTAction:action];
    };

    [self setupPermissionsAndMonitor];
    [self loadActiveModel];
}

- (void)applicationWillTerminate:(NSNotification *)notification {
    [_permissionPollTimer invalidate];
    _permissionPollTimer = nil;
    [_audioCapture stop];
    [_keyMonitor stop];
}

- (void)setupPermissionsAndMonitor {
    [_permissions requestMicrophonePermissionWithCompletion:^(BOOL granted) {
        BOOL axTrusted = [self->_permissions promptAccessibilityPermissionIfNeeded];
        BOOL monitorStarted = [self->_keyMonitor start];
        TinyLog(@"Permissions: mic=%d ax=%d monitorStarted=%d fullTap=%d",
                granted, axTrusted, monitorStarted, self->_keyMonitor.hasFullTap);
        [self updatePermissionUI];
        if (!self->_keyMonitor.hasFullTap) {
            [self startPermissionPolling];
        }
    }];
}

- (void)promptAllPermissions {
    [_permissions requestMicrophonePermissionWithCompletion:^(BOOL micOK) {
        if (!micOK) {
            [self->_permissions openMicrophoneSettings];
        }
        BOOL axOK = [self->_permissions promptAccessibilityPermissionIfNeeded];
        if (!axOK) {
            [self->_permissions openAccessibilitySettings];
        }
        if (axOK && !self->_keyMonitor.hasFullTap) {
            [self->_keyMonitor start];
        }
        [self updatePermissionUI];
        if (!self->_keyMonitor.hasFullTap) {
            [self startPermissionPolling];
        }
    }];
}

- (void)startPermissionPolling {
    [_permissionPollTimer invalidate];
    __weak typeof(self) weakSelf = self;
    _permissionPollTimer = [NSTimer scheduledTimerWithTimeInterval:1.0 repeats:YES block:^(NSTimer * _Nonnull timer) {
        __strong typeof(weakSelf) s = weakSelf;
        if (!s) return;
        if (s->_permissions.hasAccessibilityPermission && !s->_keyMonitor.hasFullTap) {
            BOOL ok = [s->_keyMonitor start];
            TinyLog(@"Permission polling upgraded keyMonitor: started=%d fullTap=%d", ok, s->_keyMonitor.hasFullTap);
        }
        [s updatePermissionUI];
        if (s->_keyMonitor.hasFullTap && s->_permissions.hasMicrophonePermission) {
            [timer invalidate];
            s->_permissionPollTimer = nil;
        }
    }];
}

- (void)showSettingsWindow {
    if (!_settingsWindow) {
        _settingsWindow = [[SettingsWindowController alloc] initWithSettings:_settings
                                                                  modelStore:_modelStore
                                                                historyStore:_historyStore];
        __weak typeof(self) weakSelf = self;
        _settingsWindow.onSettingsChanged = ^{
            __strong typeof(weakSelf) s = weakSelf;
            if (!s) return;
            s->_keyMonitor.optionKeyChoice = s->_settings.optionKeyChoice;
            s->_keyMonitor.doubleTapLockEnabled = s->_settings.doubleTapLockEnabled;
            s->_audioCapture.preferredDeviceUID = s->_settings.preferredInputDeviceUID;
            s->_audioCapture.micGainMode = s->_settings.micGainMode;
            [s->_statusBar syncSettingsUI];
            [s updatePermissionUI];
        };
        _settingsWindow.onRequestPermissions = ^{
            [weakSelf promptAllPermissions];
        };
        _settingsWindow.onReloadModels = ^{
            [weakSelf loadActiveModel];
        };
        _settingsWindow.onSelectModel = ^(ASRModelDescriptor *model) {
            [weakSelf switchToModel:model];
        };
        _settingsWindow.onDownloadModel = ^(ASRModelDescriptor *model) {
            [weakSelf downloadModel:model activateWhenDone:NO];
        };
        _settingsWindow.onDeleteModel = ^(ASRModelDescriptor *model) {
            [weakSelf deleteModel:model];
        };
        _settingsWindow.onBenchmarkActiveModel = ^{
            [weakSelf benchmarkActiveModel];
        };
        _settingsWindow.onDownloadT5Grammar = ^{
            [weakSelf downloadGrammarModelForMode:GrammarCleanupModeT5Tiny];
        };
        _settingsWindow.onDeleteT5Grammar = ^{
            [weakSelf deleteGrammarModelForMode:GrammarCleanupModeT5Tiny];
        };
        _settingsWindow.onDownloadGrammarModel = ^(GrammarCleanupMode mode) {
            [weakSelf downloadGrammarModelForMode:mode];
        };
        _settingsWindow.onDeleteGrammarModel = ^(GrammarCleanupMode mode) {
            [weakSelf deleteGrammarModelForMode:mode];
        };
    }
    [_settingsWindow refreshStateWithActiveModelID:_activeModel.modelID
                                      modelsLoaded:(_engine != nil)
                                     micPermission:_permissions.hasMicrophonePermission
                                      axPermission:_permissions.hasAccessibilityPermission];
    [_settingsWindow showAndFocus];
}

- (void)updatePermissionUI {
    BOOL ready = _permissions.hasMicrophonePermission && _permissions.hasAccessibilityPermission && _keyMonitor.hasFullTap;
    [_statusBar setPermissionsGranted:ready];
    [_settingsWindow refreshStateWithActiveModelID:_activeModel.modelID
                                      modelsLoaded:(_engine != nil)
                                     micPermission:_permissions.hasMicrophonePermission
                                      axPermission:_permissions.hasAccessibilityPermission];

    if (!_permissions.hasAccessibilityPermission) {
        [_statusBar setStatusText:@"Needs Accessibility Permission" ready:(_engine != nil) recording:NO];
    } else if (!_permissions.hasMicrophonePermission) {
        [_statusBar setStatusText:@"Needs Microphone Permission" ready:(_engine != nil) recording:NO];
    } else if (_engine != nil) {
        NSString *keyLabel = [AppSettings displayNameForOptionKeyChoice:_settings.optionKeyChoice];
        [_statusBar setStatusText:[NSString stringWithFormat:@"Ready (%@) — Hold %@", _activeModel.displayName, keyLabel]
                            ready:YES
                        recording:NO];
    }
}

- (void)loadActiveModel {
    ASRModelDescriptor *target = [ModelCatalog modelWithID:_settings.selectedModelID] ?: [ModelCatalog allModels].firstObject;
    [self downloadModel:target activateWhenDone:YES];
}

- (void)downloadGrammarModelForMode:(GrammarCleanupMode)mode {
    if (_isDownloadingT5) return;
    _isDownloadingT5 = YES;
    [_settingsWindow setT5GrammarProgress:0.0 status:@"Starting download…" downloading:YES];

    NSString *shortName = (mode == GrammarCleanupModeCoeditSmall) ? @"CoEdIT-Small" : @"T5";
    __weak typeof(self) weakSelf = self;
    [_modelStore ensureGrammarModelAvailableForMode:mode
                                           progress:^(double fraction, NSString *status) {
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) s = weakSelf;
            if (!s) return;
            [s->_settingsWindow setT5GrammarProgress:fraction status:status downloading:(fraction < 1.0)];
        });
    } completion:^(NSURL * _Nullable modelDir, NSError * _Nullable error) {
        if (!error && modelDir) {
            [weakSelf preloadGrammarAfterDownloadForMode:mode];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) s = weakSelf;
            if (!s) return;
            s->_isDownloadingT5 = NO;
            if (error || !modelDir) {
                TinyLog(@"%@ grammar download failed: %@", shortName, error.localizedDescription);
                [s->_settingsWindow setT5GrammarProgress:0.0
                                                 status:(error.localizedDescription ?: @"Grammar download failed")
                                            downloading:NO];
            } else {
                [s->_settingsWindow setT5GrammarProgress:1.0
                                                 status:[NSString stringWithFormat:@"%@ AI model ready", shortName]
                                            downloading:NO];
            }
        });
    }];
}

- (void)preloadGrammarAfterDownloadForMode:(GrammarCleanupMode)mode {
    [_cleanupEngine preloadModelForMode:mode modelStore:_modelStore];
}

- (void)deleteGrammarModelForMode:(GrammarCleanupMode)mode {
    if (_isDownloadingT5) return;
    [_cleanupEngine unloadT5Model];
    NSError *err = nil;
    NSString *shortName = (mode == GrammarCleanupModeCoeditSmall) ? @"CoEdIT-Small" : @"T5";
    if (![_modelStore deleteGrammarModelForMode:mode error:&err]) {
        [_settingsWindow setT5GrammarProgress:0.0
                                         status:(err.localizedDescription ?: [NSString stringWithFormat:@"Failed to remove %@", shortName])
                                    downloading:NO];
    } else {
        [_settingsWindow setT5GrammarProgress:0.0
                                         status:[NSString stringWithFormat:@"Removed %@ model", shortName]
                                    downloading:NO];
    }
}

- (void)switchToModel:(ASRModelDescriptor *)model {
    if (_isRecording || _isLoadingModels) return;
    _settings.selectedModelID = model.modelID;
    _activeModel = model;
    [self downloadModel:model activateWhenDone:YES];
}

- (void)deleteModel:(ASRModelDescriptor *)model {
    if ([model.modelID isEqualToString:_activeModel.modelID]) return;
    [self evictCachedEngineForModelID:model.modelID];
    NSError *err = nil;
    if (![_modelStore deleteModel:model error:&err]) {
        [_settingsWindow setDownloadProgress:0 status:(err.localizedDescription ?: @"Failed to delete model") forModelID:nil];
    } else {
        [_settingsWindow setDownloadProgress:0 status:[NSString stringWithFormat:@"Deleted %@", model.displayName] forModelID:nil];
    }
    [_settingsWindow refreshStateWithActiveModelID:_activeModel.modelID
                                      modelsLoaded:(_engine != nil)
                                     micPermission:_permissions.hasMicrophonePermission
                                      axPermission:_permissions.hasAccessibilityPermission];
}

- (void)cacheEngine:(nullable id<ASREngine>)engine {
    if (!engine) return;
    NSString *mid = engine.modelID;
    ASRModelDescriptor *desc = [ModelCatalog modelWithID:mid];
    if (!desc || ![_modelStore isModelDownloaded:desc]) return;
    [_engineCacheOrder removeObject:mid];
    _engineCache[mid] = engine;
    [_engineCacheOrder addObject:mid];
    // Keep only the most recent inactive engine so memory stays bounded.
    static const NSUInteger kMaxCachedEngines = 1;
    while (_engineCacheOrder.count > kMaxCachedEngines) {
        NSString *oldest = _engineCacheOrder.firstObject;
        [_engineCacheOrder removeObjectAtIndex:0];
        [_engineCache removeObjectForKey:oldest];
    }
}

- (void)evictCachedEngineForModelID:(NSString *)modelID {
    if (modelID.length == 0) return;
    [_engineCache removeObjectForKey:modelID];
    [_engineCacheOrder removeObject:modelID];
}

- (void)downloadModel:(ASRModelDescriptor *)model activateWhenDone:(BOOL)activate {
    if (_isLoadingModels) return;

    if (activate) {
        // Already loaded and still on disk: nothing to do.
        if (_engine && [_engine.modelID isEqualToString:model.modelID] &&
            [_modelStore isModelDownloaded:model]) {
            _activeModel = model;
            [self updatePermissionUI];
            return;
        }
        // Reuse the last inactive engine when switching back to it.
        id<ASREngine> cached = _engineCache[model.modelID];
        if (cached && [_modelStore isModelDownloaded:model]) {
            [self cacheEngine:_engine];
            [_engineCache removeObjectForKey:model.modelID];
            [_engineCacheOrder removeObject:model.modelID];
            _activeModel = model;
            _engine = cached;
            TinyLog(@"Reused loaded model: %@", model.modelID);
            if (_settings.showFloatingHUD) {
                [_hud showHidden];
            }
            [self updatePermissionUI];
            return;
        }
        [self cacheEngine:_engine];
    }

    _isLoadingModels = YES;

    if (activate) {
        _activeModel = model;
        _engine = nil;
        [_statusBar setStatusText:[NSString stringWithFormat:@"Checking %@…", model.displayName] ready:NO recording:NO];
        [_settingsWindow refreshStateWithActiveModelID:_activeModel.modelID
                                          modelsLoaded:NO
                                         micPermission:_permissions.hasMicrophonePermission
                                          axPermission:_permissions.hasAccessibilityPermission];
    }

    __weak typeof(self) weakSelf = self;
    [_modelStore ensureModelAvailable:model progress:^(double fraction, NSString *status) {
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) s = weakSelf;
            if (!s) return;
            int pct = (int)llround(fraction * 100.0);
            if (activate) {
                [s->_statusBar setStatusText:[NSString stringWithFormat:@"%@ (%d%%)", status, pct] ready:NO recording:NO];
                if (s->_settings.showFloatingHUD && fraction < 1.0) {
                    [s->_hud showDownloadingWithProgress:fraction status:status];
                }
            }
            [s->_settingsWindow setDownloadProgress:fraction status:status forModelID:model.modelID];
        });
    } completion:^(ModelFiles * _Nullable files, NSError * _Nullable error) {
        if (error || !files) {
            dispatch_async(dispatch_get_main_queue(), ^{
                __strong typeof(weakSelf) s = weakSelf;
                if (!s) return;
                s->_isLoadingModels = NO;
                TinyLog(@"Model download failed (%@): %@", model.modelID, error.localizedDescription);
                [s->_settingsWindow setDownloadProgress:0 status:(error.localizedDescription ?: @"Download failed") forModelID:nil];
                if (activate) {
                    [s->_statusBar setStatusText:@"Model download failed" ready:NO recording:NO];
                    [s->_hud showError:error.localizedDescription ?: @"Model download failed"];
                }
            });
            return;
        }

        if (!activate) {
            dispatch_async(dispatch_get_main_queue(), ^{
                __strong typeof(weakSelf) s = weakSelf;
                if (!s) return;
                s->_isLoadingModels = NO;
                [s->_settingsWindow setDownloadProgress:1.0 status:[NSString stringWithFormat:@"Downloaded %@ — click Use to activate", model.displayName] forModelID:nil];
                [s->_settingsWindow refreshStateWithActiveModelID:s->_activeModel.modelID
                                                  modelsLoaded:(s->_engine != nil)
                                                 micPermission:s->_permissions.hasMicrophonePermission
                                                  axPermission:s->_permissions.hasAccessibilityPermission];
            });
            return;
        }

        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) s = weakSelf;
            if (!s) return;
            [s->_statusBar setStatusText:[NSString stringWithFormat:@"Loading %@…", model.displayName] ready:NO recording:NO];
            [s->_settingsWindow setDownloadProgress:1.0 status:[NSString stringWithFormat:@"Loading %@…", model.displayName] forModelID:nil];
        });

        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            NSError *loadErr = nil;
            id<ASREngine> loaded = nil;
            if (model.engineKind == ASREngineKindTinyASR) {
                loaded = [[TinyASREngine alloc] initWithModelFiles:files modelID:model.modelID error:&loadErr];
            } else if (model.engineKind == ASREngineKindMoonshine) {
                loaded = [[MoonshineASREngine alloc] initWithModelDirectoryURL:files.modelDirectoryURL
                                                                        modelID:model.modelID
                                                                          error:&loadErr];
            } else if (model.engineKind == ASREngineKindShruti) {
                loaded = [[ShrutiASREngine alloc] initWithModelDirectoryURL:files.modelDirectoryURL
                                                                      modelID:model.modelID
                                                                        error:&loadErr];
            } else if (model.engineKind == ASREngineKindParakeet) {
                loaded = [[ParakeetASREngine alloc] initWithModelURL:files.asrURL
                                                             modelID:model.modelID
                                                               error:&loadErr];
            } else {
                BOOL livePreviews = (model.estimatedRealtimeFactor >= 8.0);
                loaded = [[WhisperASREngine alloc] initWithModelURL:files.asrURL
                                                            modelID:model.modelID
                                                enableLivePreviews:livePreviews
                                                              error:&loadErr];
            }

            dispatch_async(dispatch_get_main_queue(), ^{
                __strong typeof(weakSelf) s = weakSelf;
                if (!s) return;
                s->_isLoadingModels = NO;
                if (!loaded) {
                    TinyLog(@"Model load failed (%@): %@", model.modelID, loadErr.localizedDescription);
                    [s->_statusBar setStatusText:@"Model load failed" ready:NO recording:NO];
                    [s->_settingsWindow setDownloadProgress:0 status:(loadErr.localizedDescription ?: @"Model load failed") forModelID:nil];
                    [s->_hud showError:loadErr.localizedDescription ?: @"Model load failed"];
                    return;
                }
                TinyLog(@"Loaded active model: %@ (%@)", model.modelID, model.engineLabel);
                s->_engine = loaded;
                if (s->_settings.showFloatingHUD) {
                    [s->_hud showHidden];
                }
                [s->_settingsWindow setDownloadProgress:1.0 status:[NSString stringWithFormat:@"Active: %@", model.displayName] forModelID:nil];
                [s updatePermissionUI];
            });
        });
    }];
}

- (void)benchmarkActiveModel {
    id<ASREngine> engine = _engine;
    ASRModelDescriptor *model = _activeModel;
    if (!engine || !model || _isRecording) return;

    [_settingsWindow setBenchmarkStatus:[NSString stringWithFormat:@"Benchmarking %@…", model.displayName] running:YES];

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString *wavPath = [NSTemporaryDirectory() stringByAppendingPathComponent:@"tinyasr_bench.wav"];
        [[NSFileManager defaultManager] removeItemAtPath:wavPath error:nil];

        NSTask *sayTask = [[NSTask alloc] init];
        sayTask.executableURL = [NSURL fileURLWithPath:@"/usr/bin/say"];
        NSString *phrase = ([model.languageCode isEqualToString:@"fr"])
            ? @"Bonjour, ceci est un test de reconnaissance vocale."
            : @"Testing automatic speech recognition speed on this Mac.";
        sayTask.arguments = @[@"-o", wavPath, @"--data-format=LEF32@16000", phrase];
        NSError *taskErr = nil;
        [sayTask launchAndReturnError:&taskErr];
        [sayTask waitUntilExit];

        NSError *fileErr = nil;
        AVAudioFile *af = [[AVAudioFile alloc] initForReading:[NSURL fileURLWithPath:wavPath] error:&fileErr];
        if (!af || af.length == 0) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [self->_settingsWindow setBenchmarkStatus:@"Benchmark audio synthesis failed" running:NO];
            });
            return;
        }

        AVAudioPCMBuffer *buf = [[AVAudioPCMBuffer alloc] initWithPCMFormat:af.processingFormat
                                                              frameCapacity:(AVAudioFrameCount)af.length];
        [af readIntoBuffer:buf error:&fileErr];
        [[NSFileManager defaultManager] removeItemAtPath:wavPath error:nil];

        if (!buf || buf.frameLength == 0 || !buf.floatChannelData) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [self->_settingsWindow setBenchmarkStatus:@"Benchmark audio read failed" running:NO];
            });
            return;
        }

        NSData *pcm = [NSData dataWithBytes:buf.floatChannelData[0]
                                     length:(NSUInteger)buf.frameLength * sizeof(float)];
        NSString *contextWords = [WordDictionary contextBiasTextFromEntries:self->_settings.dictionaryEntries];
        NSError *sessErr = nil;
        if (![engine startSessionWithLanguage:model.languageCode
                                    beamWidth:self->_settings.beamWidth
                                 contextWords:contextWords
                                        error:&sessErr]) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [self->_settingsWindow setBenchmarkStatus:(sessErr.localizedDescription ?: @"Benchmark failed") running:NO];
            });
            return;
        }

        CFTimeInterval wallStart = CACurrentMediaTime();
        size_t chunkBytes = 1600 * sizeof(float);
        for (size_t off = 0; off < pcm.length; off += chunkBytes) {
            size_t len = MIN(chunkBytes, pcm.length - off);
            [engine pushFloatSamplesData:[pcm subdataWithRange:NSMakeRange(off, len)] onPreview:nil];
        }

        [engine finishSessionWithCompletion:^(NSString *finalText, double audioSeconds, double decodeSeconds) {
            double wallSeconds = CACurrentMediaTime() - wallStart;
            double effectiveDecode = (decodeSeconds > 0.001) ? decodeSeconds : wallSeconds;
            double rtf = (effectiveDecode > 0.0 && audioSeconds > 0.0) ? (audioSeconds / effectiveDecode) : 0.0;
            dispatch_async(dispatch_get_main_queue(), ^{
                if (rtf > 0.0) {
                    [self->_settings setMeasuredRealtimeFactor:rtf forModelID:model.modelID];
                    NSString *msg = [NSString stringWithFormat:@"%@: %.1f× realtime (%.2fs audio in %.2fs)",
                                     model.displayName, rtf, audioSeconds, effectiveDecode];
                    [self->_settingsWindow setBenchmarkStatus:msg running:NO];
                } else {
                    [self->_settingsWindow setBenchmarkStatus:@"Benchmark completed (no timing)" running:NO];
                }
            });
        }];
    });
}

- (void)handlePTTAction:(OptionPTTAction)action {
    switch (action) {
        case OptionPTTActionNone:
            break;
        case OptionPTTActionStartRecording:
            [self startRecordingLocked:NO];
            break;
        case OptionPTTActionStartLockedRecording:
            [self startRecordingLocked:YES];
            break;
        case OptionPTTActionStopRecording:
            [self stopRecordingAndTranscribe];
            break;
        case OptionPTTActionCancelRecording:
            [self cancelRecording];
            break;
    }
}

- (void)startRecordingLocked:(BOOL)locked {
    if (_isRecording) return;
    if (!_permissions.hasMicrophonePermission) {
        TinyLog(@"startRecording blocked: missing microphone permission");
        [_hud showError:@"Enable Microphone in System Settings"];
        return;
    }
    if (!_engine || !_activeModel) {
        TinyLog(@"startRecording blocked: engine not loaded");
        [_hud showError:_isLoadingModels ? @"Downloading model…" : @"Model not loaded"];
        return;
    }

    NSString *contextWords = [WordDictionary contextBiasTextFromEntries:_settings.dictionaryEntries];
    NSError *sessionErr = nil;
    if (![_engine startSessionWithLanguage:_activeModel.languageCode
                                 beamWidth:_settings.beamWidth
                              contextWords:contextWords
                                     error:&sessionErr]) {
        TinyLog(@"startSession failed: %@", sessionErr.localizedDescription);
        [_hud showError:sessionErr.localizedDescription ?: @"Failed to start ASR"];
        return;
    }

    _latestLevel = 0.1f;
    _latestPreview = @"";
    _capturedSampleBytes = 0;
    _capturedBuffers = 0;
    _isLockedRecording = locked;
    _isRecording = YES;

    [_statusBar setStatusText:(locked ? @"Hands-Free Locked (Tap ⌥ to stop)…" : @"Listening…")
                        ready:YES
                    recording:YES];
    if (_settings.showFloatingHUD) {
        [_hud showListeningWithLevel:_latestLevel preview:@"" locked:locked];
    }

    [self resetRecordingPCM];

    __weak typeof(self) weakSelf = self;
    __weak id<ASREngine> weakEngine = _engine;
    NSError *audioErr = nil;
    BOOL started = [_audioCapture startWithCallback:^(NSData *pcmFloat32Data, float normalizedLevel) {
        __strong typeof(weakSelf) audioSelf = weakSelf;
        if (audioSelf) {
            [audioSelf appendRecordingPCM:pcmFloat32Data];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) s = weakSelf;
            if (!s || !s->_isRecording) return;
            s->_capturedBuffers++;
            s->_capturedSampleBytes += pcmFloat32Data.length;
            s->_latestLevel = normalizedLevel;
            if (s->_settings.showFloatingHUD) {
                [s->_hud showListeningWithLevel:normalizedLevel preview:s->_latestPreview locked:s->_isLockedRecording];
            }
        });

        [weakEngine pushFloatSamplesData:pcmFloat32Data onPreview:^(NSString *previewText) {
            dispatch_async(dispatch_get_main_queue(), ^{
                __strong typeof(weakSelf) s = weakSelf;
                if (!s || !s->_isRecording) return;
                NSString *baseText = s->_settings.removeFillerWords
                    ? [FillerWordRemover removeFillersFromText:(previewText ?: @"")]
                    : (previewText ?: @"");
                if (s->_settings.selfCorrectionEnabled) {
                    baseText = [SelfCorrectionDetector applySelfCorrectionsToText:baseText];
                }
                NSString *dictText = [WordDictionary applyEntries:s->_settings.dictionaryEntries
                                                           toText:baseText
                                                fuzzyNameMatching:s->_settings.nameCorrectionEnabled];
                NSString *formatted = [TextFormatter formatText:dictText
                                                spokenCuesPunct:s->_settings.autoPunctuateEnabled
                                                  terminalPunct:NO
                                                 autoCapitalize:s->_settings.autoCapitalizeEnabled
                                                 smartFormatting:s->_settings.smartFormattingEnabled];
                NSString *corrected = [WordDictionary applyEntries:s->_settings.dictionaryEntries
                                                            toText:formatted
                                                 fuzzyNameMatching:NO];
                s->_latestPreview = corrected;
                if (s->_settings.showFloatingHUD) {
                    [s->_hud showListeningWithLevel:s->_latestLevel preview:s->_latestPreview locked:s->_isLockedRecording];
                }
            });
        }];
    } error:&audioErr];

    if (!started) {
        TinyLog(@"AudioCapture start failed: %@", audioErr.localizedDescription);
        _isRecording = NO;
        _isLockedRecording = NO;
        [_audioCapture stop];
        [_engine cancelSession];
        [_hud showError:audioErr.localizedDescription ?: @"Microphone unavailable"];
        [self updatePermissionUI];
        return;
    }

    TinyLog(@"Recording started (%@, locked=%d)", _activeModel.modelID, locked);
    if (_settings.playFeedbackSounds) {
        [[NSSound soundNamed:(locked ? @"Glass" : @"Tink")] play];
    }
}

- (void)stopRecordingAndTranscribe {
    if (!_isRecording) return;
    _isRecording = NO;
    _isLockedRecording = NO;
    [_audioCapture stop];
    NSData *recordingPCM = [self takeRecordingPCM];

    NSUInteger buffers = _capturedBuffers;
    NSUInteger bytes = _capturedSampleBytes;
    TinyLog(@"Recording stopped: buffers=%lu bytes=%lu (~%.2fs)",
            (unsigned long)buffers, (unsigned long)bytes, (double)bytes / (sizeof(float) * 16000.0));

    if (!_engine) {
        [_hud showHidden];
        return;
    }

    if (_settings.showFloatingHUD) {
        [_hud showTranscribing];
    }
    [_statusBar setStatusText:@"Transcribing…" ready:YES recording:NO];

    __weak typeof(self) weakSelf = self;
    NSString *sessionModelID = _engine.modelID;
    [_engine finishSessionWithCompletion:^(NSString *finalText, double audioSeconds, double decodeSeconds) {
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) s = weakSelf;
            if (!s) return;

            NSString *rawASR = [finalText stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] ?: @"";
            NSString *rawCleaned = rawASR;
            NSString *fillerCleaned = s->_settings.removeFillerWords
                ? [FillerWordRemover removeFillersFromText:rawCleaned]
                : rawCleaned;
            NSString *selfCorrected = s->_settings.selfCorrectionEnabled
                ? [SelfCorrectionDetector applySelfCorrectionsToText:fillerCleaned]
                : fillerCleaned;
            NSString *dictApplied = [WordDictionary applyEntries:s->_settings.dictionaryEntries
                                                          toText:selfCorrected
                                               fuzzyNameMatching:s->_settings.nameCorrectionEnabled];
            NSString *formatted = [TextFormatter formatText:dictApplied
                                            spokenCuesPunct:s->_settings.autoPunctuateEnabled
                                              terminalPunct:s->_settings.autoPunctuateEnabled
                                             autoCapitalize:s->_settings.autoCapitalizeEnabled
                                             smartFormatting:s->_settings.smartFormattingEnabled];
            formatted = [WordDictionary applyEntries:s->_settings.dictionaryEntries
                                              toText:formatted
                                   fuzzyNameMatching:NO];
            GrammarCleanupMode grammarMode = s->_settings.grammarCleanupMode;

            void (^finishDelivery)(NSString *finalOutput) = ^(NSString *finalOutput) {
                [s updatePermissionUI];
                if (finalOutput.length == 0) {
                    if (bytes == 0) {
                        [s->_hud showError:@"No audio captured from microphone"];
                    } else if (s->_settings.showFloatingHUD) {
                        [s->_hud showHidden];
                    }
                    return;
                }

                if (s->_settings.showFloatingHUD) {
                    [s->_hud showHidden];
                }

                [s->_statusBar setLastTranscript:finalOutput];

                NSRunningApplication *front = [NSWorkspace sharedWorkspace].frontmostApplication;
                NSString *targetAppName = front.localizedName;
                NSString *targetAppBundleID = front.bundleIdentifier;

                if (!s->_permissions.hasAccessibilityPermission) {
                    NSPasteboard *pb = [NSPasteboard generalPasteboard];
                    [pb clearContents];
                    [pb setString:finalOutput forType:NSPasteboardTypeString];
                    [s recordHistoryWithRawText:rawASR
                                        finalText:finalOutput
                                              pcm:recordingPCM
                                    targetAppName:targetAppName
                                 targetAppBundleID:targetAppBundleID
                                  deliveryOutcome:TranscriptDeliveryOutcomeCopiedToClipboard];
                    [s->_hud showError:@"Copied to clipboard (enable Accessibility)"];
                    return;
                }

                [TextInjector insertText:finalOutput mode:s->_settings.textInsertMode];
                [s recordHistoryWithRawText:rawASR
                                    finalText:finalOutput
                                          pcm:recordingPCM
                                targetAppName:targetAppName
                             targetAppBundleID:targetAppBundleID
                              deliveryOutcome:TranscriptDeliveryOutcomePasted];
                if (s->_settings.playFeedbackSounds) {
                    [[NSSound soundNamed:@"Pop"] play];
                }
            };

            if (formatted.length > 0 && audioSeconds >= 0.4 && decodeSeconds > 0.001) {
                double rtf = audioSeconds / decodeSeconds;
                [s->_settings setMeasuredRealtimeFactor:rtf forModelID:sessionModelID];
                TinyLog(@"Transcription finished (%@, %.1f× RT): length=%lu text=\"%@\"",
                        sessionModelID, rtf, (unsigned long)formatted.length, formatted);
            } else {
                TinyLog(@"Transcription finished (%@): length=%lu text=\"%@\"",
                        sessionModelID, (unsigned long)formatted.length, formatted);
            }

            if (formatted.length == 0 || grammarMode == GrammarCleanupModeNone) {
                finishDelivery(formatted);
                return;
            }

            NSString *vocabTerms = [WordDictionary contextBiasTextFromEntries:s->_settings.dictionaryEntries];
            [s->_cleanupEngine cleanupText:formatted
                                      mode:grammarMode
                                vocabTerms:vocabTerms
                                modelStore:s->_modelStore
                                completion:^(NSString *polished, double cleanupMs) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    __strong typeof(weakSelf) s2 = weakSelf;
                    if (!s2) return;
                    NSString *finalOut = [WordDictionary applyEntries:s2->_settings.dictionaryEntries
                                                               toText:polished
                                                    fuzzyNameMatching:NO];
                    TinyLog(@"Grammar cleanup (%@) took %.1f ms: \"%@\" -> \"%@\"",
                            [AppSettings displayNameForGrammarCleanupMode:grammarMode],
                            cleanupMs, formatted, finalOut);
                    finishDelivery(finalOut);
                });
            }];
        });
    }];
}

- (void)cancelRecording {
    if (!_isRecording) return;
    TinyLog(@"Recording canceled (shortcut or tap)");
    _isRecording = NO;
    _isLockedRecording = NO;
    [_audioCapture stop];
    [self resetRecordingPCM];
    [_engine cancelSession];
    [_hud showHidden];
    [self updatePermissionUI];
}

- (void)resetRecordingPCM {
    [_recordingPCMLock lock];
    _recordingPCM = [NSMutableData data];
    [_recordingPCMLock unlock];
}

- (void)appendRecordingPCM:(NSData *)data {
    if (data.length == 0) return;
    [_recordingPCMLock lock];
    if (!_recordingPCM) _recordingPCM = [NSMutableData data];
    [_recordingPCM appendData:data];
    [_recordingPCMLock unlock];
}

- (nullable NSData *)takeRecordingPCM {
    [_recordingPCMLock lock];
    NSData *data = _recordingPCM.length > 0 ? [_recordingPCM copy] : nil;
    _recordingPCM = nil;
    [_recordingPCMLock unlock];
    return data;
}

- (void)recordHistoryWithRawText:(NSString *)rawText
                       finalText:(NSString *)finalText
                             pcm:(nullable NSData *)pcm
                   targetAppName:(nullable NSString *)targetAppName
                targetAppBundleID:(nullable NSString *)targetAppBundleID
                 deliveryOutcome:(TranscriptDeliveryOutcome)deliveryOutcome {
    TranscriptHistoryStore *store = _historyStore;
    if (!store) return;
    __weak typeof(self) weakSelf = self;
    [store addEntryWithRawText:rawText
                 correctedText:finalText
               floatPCM16kMono:pcm
                 targetAppName:targetAppName
              targetAppBundleID:targetAppBundleID
               deliveryOutcome:deliveryOutcome
                    completion:^(__unused TranscriptHistoryEntry *entry) {
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) s = weakSelf;
            if (!s) return;
            [s->_settingsWindow reloadHistory];
        });
    }];
}

@end
