#import "ModelCatalog.h"

@implementation ASRModelDescriptor

- (instancetype)initWithID:(NSString *)modelID
               displayName:(NSString *)displayName
                engineKind:(ASREngineKind)engineKind
              languageCode:(NSString *)languageCode
           languageSummary:(NSString *)languageSummary
           remoteURLString:(NSString *)remoteURLString
             localFilename:(NSString *)localFilename
                 isGzipped:(BOOL)isGzipped
                 sizeBytes:(int64_t)sizeBytes
   estimatedRealtimeFactor:(double)estimatedRTF
          speedTierSummary:(NSString *)speedTierSummary
           accuracySummary:(NSString *)accuracySummary
            accuracyDetail:(NSString *)accuracyDetail {
    self = [super init];
    if (self) {
        _modelID = [modelID copy];
        _displayName = [displayName copy];
        _engineKind = engineKind;
        switch (engineKind) {
            case ASREngineKindTinyASR: _engineLabel = @"tinyasr"; break;
            case ASREngineKindWhisperCpp: _engineLabel = @"whisper.cpp"; break;
            case ASREngineKindMoonshine: _engineLabel = @"moonshine"; break;
            case ASREngineKindShruti: _engineLabel = @"shruti-onnx"; break;
        }
        _languageCode = [languageCode copy];
        _languageSummary = [languageSummary copy];
        _remoteURLString = [remoteURLString copy];
        _localFilename = [localFilename copy];
        _isGzipped = isGzipped;
        _sizeBytes = sizeBytes;
        _estimatedRealtimeFactor = estimatedRTF;
        _speedTierSummary = [speedTierSummary copy];
        _accuracySummary = [accuracySummary copy];
        _accuracyDetail = [accuracyDetail copy];
    }
    return self;
}

+ (NSString *)formatBytes:(int64_t)bytes {
    double mb = (double)bytes / 1000000.0;
    if (mb >= 100.0) {
        return [NSString stringWithFormat:@"%.0f MB", mb];
    }
    return [NSString stringWithFormat:@"%.1f MB", mb];
}

+ (NSString *)formatSpeedWithMeasuredRTF:(double)measuredRTF
                            estimatedRTF:(double)estimatedRTF
                               tierLabel:(NSString *)tierLabel {
    if (measuredRTF > 0.0) {
        return [NSString stringWithFormat:@"%.1f× RT (measured)", measuredRTF];
    }
    return [NSString stringWithFormat:@"~%.0f× RT • %@", estimatedRTF, tierLabel];
}

@end

@implementation ModelCatalog

+ (NSString *)defaultModelID {
    return @"tinyasr-en";
}

+ (NSArray<ASRModelDescriptor *> *)allModels {
    static NSArray<ASRModelDescriptor *> *models = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        models = @[
            [[ASRModelDescriptor alloc] initWithID:@"tinyasr-en"
                                       displayName:@"TinyASR English+"
                                        engineKind:ASREngineKindTinyASR
                                      languageCode:@"en"
                                   languageSummary:@"EN, ES, IT, PT"
                                   remoteURLString:@"https://raw.githubusercontent.com/dkaraush/tinyasr/main/models/en-es-it-pt.tzf.gz"
                                     localFilename:@"en-es-it-pt.tzf"
                                         isGzipped:YES
                                         sizeBytes:32201841
                           estimatedRealtimeFactor:45.0
                                  speedTierSummary:@"Ultra Fast"
                                   accuracySummary:@"~92% (Good)"
                                    accuracyDetail:@"7.8% WER (FLEURS EN)"],

            [[ASRModelDescriptor alloc] initWithID:@"tinyasr-en-ru-uk"
                                       displayName:@"TinyASR EN / RU / UK"
                                        engineKind:ASREngineKindTinyASR
                                      languageCode:@"en"
                                   languageSummary:@"EN, RU, UK"
                                   remoteURLString:@"https://raw.githubusercontent.com/dkaraush/tinyasr/main/models/en-ru-uk.tzf.gz"
                                     localFilename:@"en-ru-uk.tzf"
                                         isGzipped:YES
                                         sizeBytes:33400935
                           estimatedRealtimeFactor:45.0
                                  speedTierSummary:@"Ultra Fast"
                                   accuracySummary:@"~92–95% (Good)"
                                    accuracyDetail:@"7.8% EN / 5.1% RU / 6.5% UK WER (FLEURS)"],

            [[ASRModelDescriptor alloc] initWithID:@"whisper-tiny-en-q5_1"
                                       displayName:@"Whisper Tiny.en (Q5_1)"
                                        engineKind:ASREngineKindWhisperCpp
                                      languageCode:@"en"
                                   languageSummary:@"English"
                                   remoteURLString:@"https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-tiny.en-q5_1.bin"
                                     localFilename:@"ggml-tiny.en-q5_1.bin"
                                         isGzipped:NO
                                         sizeBytes:32152000
                           estimatedRealtimeFactor:16.0
                                  speedTierSummary:@"Very Fast"
                                   accuracySummary:@"~94% (Good+)"
                                    accuracyDetail:@"~5.6% WER est. (Q5_1, LibriSpeech clean)"],

            [[ASRModelDescriptor alloc] initWithID:@"whisper-tiny-en"
                                       displayName:@"Whisper Tiny.en (F16)"
                                        engineKind:ASREngineKindWhisperCpp
                                      languageCode:@"en"
                                   languageSummary:@"English"
                                   remoteURLString:@"https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-tiny.en.bin"
                                     localFilename:@"ggml-tiny.en.bin"
                                         isGzipped:NO
                                         sizeBytes:77691713
                           estimatedRealtimeFactor:14.0
                                  speedTierSummary:@"Very Fast"
                                   accuracySummary:@"~94.6% (Good+)"
                                    accuracyDetail:@"5.4% WER (LibriSpeech clean)"],

            [[ASRModelDescriptor alloc] initWithID:@"whisper-base-en-q5_1"
                                       displayName:@"Whisper Base.en (Q5_1)"
                                        engineKind:ASREngineKindWhisperCpp
                                      languageCode:@"en"
                                   languageSummary:@"English"
                                   remoteURLString:@"https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-base.en-q5_1.bin"
                                     localFilename:@"ggml-base.en-q5_1.bin"
                                         isGzipped:NO
                                         sizeBytes:59705000
                           estimatedRealtimeFactor:9.0
                                  speedTierSummary:@"Fast"
                                   accuracySummary:@"~95.5% (High)"
                                    accuracyDetail:@"~4.2% WER est. (Q5_1, LibriSpeech clean)"],

            [[ASRModelDescriptor alloc] initWithID:@"whisper-base-en"
                                       displayName:@"Whisper Base.en (F16)"
                                        engineKind:ASREngineKindWhisperCpp
                                      languageCode:@"en"
                                   languageSummary:@"English"
                                   remoteURLString:@"https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-base.en.bin"
                                     localFilename:@"ggml-base.en.bin"
                                         isGzipped:NO
                                         sizeBytes:147951465
                           estimatedRealtimeFactor:7.0
                                  speedTierSummary:@"Fast"
                                   accuracySummary:@"~95.9% (High)"
                                    accuracyDetail:@"4.1% WER (LibriSpeech clean)"],

            [[ASRModelDescriptor alloc] initWithID:@"whisper-small-en-q5_1"
                                       displayName:@"Whisper Small.en (Q5_1)"
                                        engineKind:ASREngineKindWhisperCpp
                                      languageCode:@"en"
                                   languageSummary:@"English"
                                   remoteURLString:@"https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-small.en-q5_1.bin"
                                     localFilename:@"ggml-small.en-q5_1.bin"
                                         isGzipped:NO
                                         sizeBytes:190057000
                           estimatedRealtimeFactor:3.0
                                  speedTierSummary:@"Moderate"
                                   accuracySummary:@"~96.5% (Very High)"
                                    accuracyDetail:@"~3.2% WER est. (Q5_1, LibriSpeech clean)"],

            [[ASRModelDescriptor alloc] initWithID:@"whisper-small-en"
                                       displayName:@"Whisper Small.en (F16)"
                                        engineKind:ASREngineKindWhisperCpp
                                      languageCode:@"en"
                                   languageSummary:@"English"
                                   remoteURLString:@"https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-small.en.bin"
                                     localFilename:@"ggml-small.en.bin"
                                         isGzipped:NO
                                         sizeBytes:487601967
                           estimatedRealtimeFactor:2.0
                                  speedTierSummary:@"Accurate / Slower"
                                   accuracySummary:@"~96.8% (Highest)"
                                    accuracyDetail:@"3.2% WER (LibriSpeech clean)"],

            [[ASRModelDescriptor alloc] initWithID:@"moonshine-tiny-q8"
                                       displayName:@"Moonshine Tiny (Q8)"
                                        engineKind:ASREngineKindMoonshine
                                      languageCode:@"en"
                                   languageSummary:@"English"
                                   remoteURLString:@"https://huggingface.co/onnx-community/moonshine-tiny-ONNX/resolve/main"
                                     localFilename:@"moonshine-tiny-q8"
                                         isGzipped:NO
                                         sizeBytes:31507911
                           estimatedRealtimeFactor:3.0
                                  speedTierSummary:@"Moderate"
                                   accuracySummary:@"~90% (Good)"
                                    accuracyDetail:@"Moonshine Tiny Q8 ONNX (encoder + decoder + tokenizer) • English"],

            [[ASRModelDescriptor alloc] initWithID:@"shruti-hi"
                                       displayName:@"Shruti Hindi"
                                        engineKind:ASREngineKindShruti
                                      languageCode:@"hi"
                                   languageSummary:@"Hindi, English, Hinglish"
                                   remoteURLString:@"https://huggingface.co/udgamlabs/Shruti-ONNX/resolve/main/hi/onnx"
                                     localFilename:@"shruti-hi"
                                         isGzipped:NO
                                         sizeBytes:32090243
                           estimatedRealtimeFactor:4.0
                                  speedTierSummary:@"Moderate"
                                   accuracySummary:@"Good (Hindi)"
                                    accuracyDetail:@"Shruti Hindi 55M ONNX • 20.1% FLEURS / 20.5% Monsoon WER • Hindi, English, Hinglish"],

            [[ASRModelDescriptor alloc] initWithID:@"tinyasr-fr-de"
                                       displayName:@"TinyASR French / German"
                                        engineKind:ASREngineKindTinyASR
                                      languageCode:@"fr"
                                   languageSummary:@"FR, DE"
                                   remoteURLString:@"https://raw.githubusercontent.com/dkaraush/tinyasr/main/models/fr-de.tzf.gz"
                                     localFilename:@"fr-de.tzf"
                                         isGzipped:YES
                                         sizeBytes:32296140
                           estimatedRealtimeFactor:45.0
                                  speedTierSummary:@"Ultra Fast"
                                   accuracySummary:@"~91–92% (Good)"
                                    accuracyDetail:@"8.8% FR / 7.7% DE WER (FLEURS)"],

            [[ASRModelDescriptor alloc] initWithID:@"tinyasr-hi-mr-ur"
                                       displayName:@"TinyASR Hindi / Marathi / Urdu"
                                        engineKind:ASREngineKindTinyASR
                                      languageCode:@"hi"
                                   languageSummary:@"HI, MR, UR"
                                   remoteURLString:@"https://raw.githubusercontent.com/dkaraush/tinyasr/main/models/hi-mr-ur.tzf.gz"
                                     localFilename:@"hi-mr-ur.tzf"
                                         isGzipped:YES
                                         sizeBytes:31876710
                           estimatedRealtimeFactor:45.0
                                  speedTierSummary:@"Ultra Fast"
                                   accuracySummary:@"~82–90% (Good)"
                                    accuracyDetail:@"10.4% HI / 13.1% UR / 18.2% MR WER (FLEURS)"],
        ];
    });
    return models;
}

+ (nullable ASRModelDescriptor *)modelWithID:(NSString *)modelID {
    for (ASRModelDescriptor *m in [self allModels]) {
        if ([m.modelID isEqualToString:modelID]) {
            return m;
        }
    }
    return nil;
}

@end
