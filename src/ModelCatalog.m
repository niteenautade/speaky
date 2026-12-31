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
            case ASREngineKindParakeet: _engineLabel = @"parakeet-gguf"; break;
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
                           estimatedRealtimeFactor:3.3
                                  speedTierSummary:@"Fast"
                                   accuracySummary:@"~94% (Good)"
                                    accuracyDetail:@"Moonshine Tiny Q8 ONNX (encoder + decoder + tokenizer) • English • 3.3× RT measured, 6.1% mean WER (6 clips)"],

            [[ASRModelDescriptor alloc] initWithID:@"moonshine-base-en"
                                       displayName:@"Moonshine Base (INT8)"
                                        engineKind:ASREngineKindMoonshine
                                      languageCode:@"en"
                                   languageSummary:@"English"
                                   remoteURLString:@"https://huggingface.co/onnx-community/moonshine-base-ONNX/resolve/main"
                                     localFilename:@"moonshine-base-en"
                                         isGzipped:NO
                                         sizeBytes:66197600
                           estimatedRealtimeFactor:1.5
                                  speedTierSummary:@"Moderate"
                                   accuracySummary:@"~92% (Good)"
                                    accuracyDetail:@"Moonshine Base 58M INT8 ONNX • 10.07% WER (Open ASR Leaderboard avg) • English • 1.5× RT measured, 8.5% mean WER (6 clips)"],
            [[ASRModelDescriptor alloc] initWithID:@"moonshine-tiny-ja"
                                       displayName:@"Moonshine Tiny Japanese"
                                        engineKind:ASREngineKindMoonshine
                                      languageCode:@"ja"
                                   languageSummary:@"Japanese"
                                   remoteURLString:@"https://huggingface.co/onnx-community/moonshine-tiny-ja-ONNX/resolve/main"
                                     localFilename:@"moonshine-tiny-ja"
                                         isGzipped:NO
                                         sizeBytes:31755922
                           estimatedRealtimeFactor:2.8
                                  speedTierSummary:@"Fast"
                                   accuracySummary:@"~90% (Good)"
                                    accuracyDetail:@"Moonshine Tiny 26M INT8 ONNX • 19.7% CER • Japanese • 2.8× RT measured, 7.7% mean CER (6 clips)"],
            [[ASRModelDescriptor alloc] initWithID:@"moonshine-tiny-zh"
                                       displayName:@"Moonshine Tiny Mandarin"
                                        engineKind:ASREngineKindMoonshine
                                      languageCode:@"zh"
                                   languageSummary:@"Mandarin"
                                   remoteURLString:@"https://huggingface.co/onnx-community/moonshine-tiny-zh-ONNX/resolve/main"
                                     localFilename:@"moonshine-tiny-zh"
                                         isGzipped:NO
                                         sizeBytes:31755921
                           estimatedRealtimeFactor:3.0
                                  speedTierSummary:@"Fast"
                                   accuracySummary:@"~94% (Good)"
                                    accuracyDetail:@"Moonshine Tiny 26M INT8 ONNX • 16.1% CER • Mandarin • 3.0× RT measured, 0.0% mean CER (6 clips)"],
            [[ASRModelDescriptor alloc] initWithID:@"moonshine-tiny-ar"
                                       displayName:@"Moonshine Tiny Arabic"
                                        engineKind:ASREngineKindMoonshine
                                      languageCode:@"ar"
                                   languageSummary:@"Arabic"
                                   remoteURLString:@"https://huggingface.co/onnx-community/moonshine-tiny-ar-ONNX/resolve/main"
                                     localFilename:@"moonshine-tiny-ar"
                                         isGzipped:NO
                                         sizeBytes:31755553
                           estimatedRealtimeFactor:2.7
                                  speedTierSummary:@"Fast"
                                   accuracySummary:@"~54% (Weak)"
                                    accuracyDetail:@"Moonshine Tiny 26M INT8 ONNX • Arabic • 2.7× RT measured, 46.0% mean WER (6 clips)"],
            [[ASRModelDescriptor alloc] initWithID:@"moonshine-tiny-ko"
                                       displayName:@"Moonshine Tiny Korean"
                                        engineKind:ASREngineKindMoonshine
                                      languageCode:@"ko"
                                   languageSummary:@"Korean"
                                   remoteURLString:@"https://huggingface.co/onnx-community/moonshine-tiny-ko-ONNX/resolve/main"
                                     localFilename:@"moonshine-tiny-ko"
                                         isGzipped:NO
                                         sizeBytes:31755552
                           estimatedRealtimeFactor:2.4
                                  speedTierSummary:@"Fast"
                                   accuracySummary:@"~77% (Fair)"
                                    accuracyDetail:@"Moonshine Tiny 26M INT8 ONNX • 6.46% WER (FLEURS) • Korean • 2.4× RT measured, 23.3% mean WER (6 clips)"],
            [[ASRModelDescriptor alloc] initWithID:@"moonshine-tiny-fr"
                                       displayName:@"Moonshine Tiny French"
                                        engineKind:ASREngineKindMoonshine
                                      languageCode:@"fr"
                                   languageSummary:@"French"
                                   remoteURLString:@"https://huggingface.co/onnx-community/moonshine-tiny-fr-ONNX/resolve/main"
                                     localFilename:@"moonshine-tiny-fr"
                                         isGzipped:NO
                                         sizeBytes:31755553
                           estimatedRealtimeFactor:3.2
                                  speedTierSummary:@"Fast"
                                   accuracySummary:@"~76% (Fair)"
                                    accuracyDetail:@"Moonshine Tiny 26M INT8 ONNX • French • 3.2× RT measured, 24.5% mean WER (6 clips)"],
            [[ASRModelDescriptor alloc] initWithID:@"moonshine-tiny-vi"
                                       displayName:@"Moonshine Tiny Vietnamese"
                                        engineKind:ASREngineKindMoonshine
                                      languageCode:@"vi"
                                   languageSummary:@"Vietnamese"
                                   remoteURLString:@"https://huggingface.co/onnx-community/moonshine-tiny-vi-ONNX/resolve/main"
                                     localFilename:@"moonshine-tiny-vi"
                                         isGzipped:NO
                                         sizeBytes:41490995
                           estimatedRealtimeFactor:2.6
                                  speedTierSummary:@"Fast"
                                   accuracySummary:@"~90% (Good)"
                                    accuracyDetail:@"Moonshine Tiny 26M INT8 ONNX • 9.4% WER • Vietnamese • 2.6× RT measured, 7.4% mean WER (6 clips)"],
            [[ASRModelDescriptor alloc] initWithID:@"moonshine-tiny-uk"
                                       displayName:@"Moonshine Tiny Ukrainian"
                                        engineKind:ASREngineKindMoonshine
                                      languageCode:@"uk"
                                   languageSummary:@"Ukrainian"
                                   remoteURLString:@"https://huggingface.co/onnx-community/moonshine-tiny-uk-ONNX/resolve/main"
                                     localFilename:@"moonshine-tiny-uk"
                                         isGzipped:NO
                                         sizeBytes:41490994
                           estimatedRealtimeFactor:3.2
                                  speedTierSummary:@"Fast"
                                   accuracySummary:@"~90% (Good)"
                                    accuracyDetail:@"Moonshine Tiny 26M INT8 ONNX • 14.55% WER (FLEURS) • Ukrainian • 3.2× RT measured, 7.5% mean WER (6 clips)"],
            [[ASRModelDescriptor alloc] initWithID:@"moonshine-base-ja"
                                       displayName:@"Moonshine Base Japanese"
                                        engineKind:ASREngineKindMoonshine
                                      languageCode:@"ja"
                                   languageSummary:@"Japanese"
                                   remoteURLString:@"https://huggingface.co/onnx-community/moonshine-base-ja-ONNX/resolve/main"
                                     localFilename:@"moonshine-base-ja"
                                         isGzipped:NO
                                         sizeBytes:66655411
                           estimatedRealtimeFactor:1.4
                                  speedTierSummary:@"Moderate"
                                   accuracySummary:@"~85% (Fair)"
                                    accuracyDetail:@"Moonshine Base 58M INT8 ONNX • Japanese • 1.4× RT measured, 14.7% mean CER (6 clips)"],
            [[ASRModelDescriptor alloc] initWithID:@"moonshine-base-zh"
                                       displayName:@"Moonshine Base Mandarin"
                                        engineKind:ASREngineKindMoonshine
                                      languageCode:@"zh"
                                   languageSummary:@"Mandarin"
                                   remoteURLString:@"https://huggingface.co/onnx-community/moonshine-base-zh-ONNX/resolve/main"
                                     localFilename:@"moonshine-base-zh"
                                         isGzipped:NO
                                         sizeBytes:66655411
                           estimatedRealtimeFactor:1.5
                                  speedTierSummary:@"Moderate"
                                   accuracySummary:@"~94% (Good)"
                                    accuracyDetail:@"Moonshine Base 58M INT8 ONNX • Mandarin • 1.5× RT measured, 0.0% mean CER (6 clips)"],
            [[ASRModelDescriptor alloc] initWithID:@"moonshine-base-ko"
                                       displayName:@"Moonshine Base Korean"
                                        engineKind:ASREngineKindMoonshine
                                      languageCode:@"ko"
                                   languageSummary:@"Korean"
                                   remoteURLString:@"https://huggingface.co/onnx-community/moonshine-base-ko-ONNX/resolve/main"
                                     localFilename:@"moonshine-base-ko"
                                         isGzipped:NO
                                         sizeBytes:66655410
                           estimatedRealtimeFactor:1.2
                                  speedTierSummary:@"Moderate"
                                   accuracySummary:@"~83% (Fair)"
                                    accuracyDetail:@"Moonshine Base 58M INT8 ONNX • Korean • 1.2× RT measured, 16.7% mean WER (6 clips)"],
            [[ASRModelDescriptor alloc] initWithID:@"moonshine-base-uk"
                                       displayName:@"Moonshine Base Ukrainian"
                                        engineKind:ASREngineKindMoonshine
                                      languageCode:@"uk"
                                   languageSummary:@"Ukrainian"
                                   remoteURLString:@"https://huggingface.co/onnx-community/moonshine-base-uk-ONNX/resolve/main"
                                     localFilename:@"moonshine-base-uk"
                                         isGzipped:NO
                                         sizeBytes:80548918
                           estimatedRealtimeFactor:1.5
                                  speedTierSummary:@"Moderate"
                                   accuracySummary:@"~86% (Fair)"
                                    accuracyDetail:@"Moonshine Base 58M INT8 ONNX • Ukrainian • 1.5× RT measured, 10.3% mean WER (6 clips)"],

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

            // Parakeet TDT-CTC 110M (English) GGUF, under the 250 MB cap.
            // These files use the transcribe.cpp GGUF layout; the vendored
            // parakeet.cpp reads the older GGML format, so loading needs a
            // new GGUF engine. They are listed in the catalog as a preview.
            [[ASRModelDescriptor alloc] initWithID:@"parakeet-110m-f16"
                                       displayName:@"Parakeet 110M English (F16)"
                                        engineKind:ASREngineKindParakeet
                                      languageCode:@"en"
                                   languageSummary:@"English"
                                   remoteURLString:@"https://huggingface.co/handy-computer/parakeet-tdt_ctc-110m-gguf/resolve/main/parakeet-tdt_ctc-110m-F16.gguf"
                                     localFilename:@"parakeet-tdt_ctc-110m-F16.gguf"
                                         isGzipped:NO
                                         sizeBytes:229334560
                           estimatedRealtimeFactor:149.0
                                  speedTierSummary:@"Ultra Fast"
                                   accuracySummary:@"~97.6% (High)"
                                    accuracyDetail:@"2.43% WER (LibriSpeech test-clean) • Parakeet TDT-CTC 110M GGUF • English • ~149× RT on M4 CPU (published)"],

            [[ASRModelDescriptor alloc] initWithID:@"parakeet-110m-q8_0"
                                       displayName:@"Parakeet 110M English (Q8_0)"
                                        engineKind:ASREngineKindParakeet
                                      languageCode:@"en"
                                   languageSummary:@"English"
                                   remoteURLString:@"https://huggingface.co/handy-computer/parakeet-tdt_ctc-110m-gguf/resolve/main/parakeet-tdt_ctc-110m-Q8_0.gguf"
                                     localFilename:@"parakeet-tdt_ctc-110m-Q8_0.gguf"
                                         isGzipped:NO
                                         sizeBytes:135373280
                           estimatedRealtimeFactor:149.0
                                  speedTierSummary:@"Ultra Fast"
                                   accuracySummary:@"~97.6% (High)"
                                    accuracyDetail:@"2.43% WER (LibriSpeech test-clean) • Parakeet TDT-CTC 110M GGUF • English • ~149× RT on M4 CPU (published)"],

            [[ASRModelDescriptor alloc] initWithID:@"parakeet-110m-q6_k"
                                       displayName:@"Parakeet 110M English (Q6_K)"
                                        engineKind:ASREngineKindParakeet
                                      languageCode:@"en"
                                   languageSummary:@"English"
                                   remoteURLString:@"https://huggingface.co/handy-computer/parakeet-tdt_ctc-110m-gguf/resolve/main/parakeet-tdt_ctc-110m-Q6_K.gguf"
                                     localFilename:@"parakeet-tdt_ctc-110m-Q6_K.gguf"
                                         isGzipped:NO
                                         sizeBytes:112311264
                           estimatedRealtimeFactor:149.0
                                  speedTierSummary:@"Ultra Fast"
                                   accuracySummary:@"~97.6% (High)"
                                    accuracyDetail:@"2.44% WER (LibriSpeech test-clean) • Parakeet TDT-CTC 110M GGUF • English • ~149× RT on M4 CPU (published)"],

            [[ASRModelDescriptor alloc] initWithID:@"parakeet-110m-q5_k_m"
                                       displayName:@"Parakeet 110M English (Q5_K_M)"
                                        engineKind:ASREngineKindParakeet
                                      languageCode:@"en"
                                   languageSummary:@"English"
                                   remoteURLString:@"https://huggingface.co/handy-computer/parakeet-tdt_ctc-110m-gguf/resolve/main/parakeet-tdt_ctc-110m-Q5_K_M.gguf"
                                     localFilename:@"parakeet-tdt_ctc-110m-Q5_K_M.gguf"
                                         isGzipped:NO
                                         sizeBytes:101335520
                           estimatedRealtimeFactor:149.0
                                  speedTierSummary:@"Ultra Fast"
                                   accuracySummary:@"~97.5% (High)"
                                    accuracyDetail:@"2.47% WER (LibriSpeech test-clean) • Parakeet TDT-CTC 110M GGUF • English • ~149× RT on M4 CPU (published)"],

            [[ASRModelDescriptor alloc] initWithID:@"parakeet-110m-q4_k_m"
                                       displayName:@"Parakeet 110M English (Q4_K_M)"
                                        engineKind:ASREngineKindParakeet
                                      languageCode:@"en"
                                   languageSummary:@"English"
                                   remoteURLString:@"https://huggingface.co/handy-computer/parakeet-tdt_ctc-110m-gguf/resolve/main/parakeet-tdt_ctc-110m-Q4_K_M.gguf"
                                     localFilename:@"parakeet-tdt_ctc-110m-Q4_K_M.gguf"
                                         isGzipped:NO
                                         sizeBytes:89989600
                           estimatedRealtimeFactor:149.0
                                  speedTierSummary:@"Ultra Fast"
                                   accuracySummary:@"~97.5% (High)"
                                    accuracyDetail:@"2.53% WER (LibriSpeech test-clean) • Parakeet TDT-CTC 110M GGUF • English • ~149× RT on M4 CPU (published)"],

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

+ (NSArray<NSString *> *)availableLanguageCodes {
    NSMutableSet<NSString *> *codes = [NSMutableSet set];
    for (ASRModelDescriptor *m in self.allModels) {
        if (m.languageCode.length > 0) [codes addObject:m.languageCode];
    }
    NSArray<NSString *> *sorted = [codes.allObjects sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
        return [[self displayNameForLanguageFilter:a] compare:[self displayNameForLanguageFilter:b]];
    }];
    NSMutableArray<NSString *> *out = [NSMutableArray arrayWithObject:@"all"];
    [out addObjectsFromArray:sorted];
    return out;
}

+ (NSString *)displayNameForLanguageFilter:(NSString *)languageCode {
    if (!languageCode.length || [languageCode isEqualToString:@"all"]) return @"All languages";
    NSDictionary<NSString *, NSString *> *names = @{
        @"en": @"English", @"es": @"Spanish", @"fr": @"French", @"de": @"German",
        @"it": @"Italian", @"pt": @"Portuguese", @"hi": @"Hindi", @"ja": @"Japanese",
        @"ko": @"Korean", @"zh": @"Mandarin", @"ar": @"Arabic", @"vi": @"Vietnamese",
        @"uk": @"Ukrainian", @"ru": @"Russian", @"mr": @"Marathi", @"ur": @"Urdu",
    };
    return names[languageCode] ?: languageCode.uppercaseString;
}

+ (NSArray<ASRModelDescriptor *> *)modelsInLanguageFilter:(NSString *)languageCode {
    if (!languageCode.length || [languageCode isEqualToString:@"all"]) return self.allModels;
    NSString *needle = languageCode.lowercaseString;
    NSMutableArray<ASRModelDescriptor *> *matches = [NSMutableArray array];
    for (ASRModelDescriptor *m in self.allModels) {
        if ([m.languageCode.lowercaseString isEqualToString:needle]) {
            [matches addObject:m];
            continue;
        }
        // Multi-language checkpoints list their languages in the summary
        // ("EN, ES, IT, PT"); a token match lets the filter find them.
        NSArray<NSString *> *tokens = [m.languageSummary componentsSeparatedByCharactersInSet:
                                       [NSCharacterSet characterSetWithCharactersInString:@",/ "]];
        for (NSString *t in tokens) {
            if (t.length && [t.lowercaseString isEqualToString:needle]) {
                [matches addObject:m];
                break;
            }
        }
    }
    return matches;
}

+ (double)numericAccuracyForModel:(ASRModelDescriptor *)model {
    // accuracySummary is either a percentage ("~95.5% (High)", "~91-92% (Good)")
    // or a qualitative grade ("Good (Hindi)"). Numeric first, grade word as a
    // fallback, so every model still orders against the others.
    NSString *s = model.accuracySummary ?: @"";
    NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:@"(\\d+(?:\\.\\d+)?)\\s*(?:[-\u2013]\\s*(\\d+(?:\\.\\d+)?))?"
                                                                        options:0
                                                                          error:nil];
    NSTextCheckingResult *m = [re firstMatchInString:s options:0 range:NSMakeRange(0, s.length)];
    if (m) {
        double lo = [[s substringWithRange:[m rangeAtIndex:1]] doubleValue];
        NSRange hiRange = [m rangeAtIndex:2];
        if (hiRange.location != NSNotFound) {
            double hi = [[s substringWithRange:hiRange] doubleValue];
            if (hi > lo) return (lo + hi) / 2.0;
        }
        return lo;
    }
    NSString *lower = s.lowercaseString;
    if ([lower containsString:@"highest"]) return 96.8;
    if ([lower containsString:@"very high"]) return 96.5;
    if ([lower containsString:@"high"]) return 95.7;
    if ([lower containsString:@"good"]) return 94.0;
    if ([lower containsString:@"fair"]) return 80.0;
    return 0.0;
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
