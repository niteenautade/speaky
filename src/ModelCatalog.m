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

- (instancetype)initWithID:(NSString *)modelID
               displayName:(NSString *)displayName
                engineKind:(ASREngineKind)engineKind
              engineLabelOverride:(nullable NSString *)engineLabelOverride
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
    self = [self initWithID:modelID
                displayName:displayName
                 engineKind:engineKind
               languageCode:languageCode
            languageSummary:languageSummary
            remoteURLString:remoteURLString
              localFilename:localFilename
                  isGzipped:isGzipped
                  sizeBytes:sizeBytes
    estimatedRealtimeFactor:estimatedRTF
           speedTierSummary:speedTierSummary
            accuracySummary:accuracySummary
             accuracyDetail:accuracyDetail];
    if (self && engineLabelOverride.length > 0) {
        _engineLabel = [engineLabelOverride copy];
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

            [[ASRModelDescriptor alloc] initWithID:@"tinyasr-am"
                                       displayName:@"TinyASR Amharic"
                                        engineKind:ASREngineKindTinyASR
                                      languageCode:@"am"
                                   languageSummary:@"Amharic"
                                   remoteURLString:@"https://raw.githubusercontent.com/dkaraush/tinyasr/main/models/am.tzf.gz"
                                     localFilename:@"am.tzf"
                                         isGzipped:YES
                                         sizeBytes:36730123
                           estimatedRealtimeFactor:45.0
                                  speedTierSummary:@"Ultra Fast"
                                   accuracySummary:@"~82% (Fair)"
                                    accuracyDetail:@"17.8% WER (FLEURS)"],

            [[ASRModelDescriptor alloc] initWithID:@"tinyasr-ar"
                                       displayName:@"TinyASR Arabic"
                                        engineKind:ASREngineKindTinyASR
                                      languageCode:@"ar"
                                   languageSummary:@"Arabic"
                                   remoteURLString:@"https://raw.githubusercontent.com/dkaraush/tinyasr/main/models/ar.tzf.gz"
                                     localFilename:@"ar.tzf"
                                         isGzipped:YES
                                         sizeBytes:31288207
                           estimatedRealtimeFactor:45.0
                                  speedTierSummary:@"Ultra Fast"
                                   accuracySummary:@"~95% (Good)"
                                    accuracyDetail:@"5.0% WER (FLEURS)"],

            [[ASRModelDescriptor alloc] initWithID:@"tinyasr-be"
                                       displayName:@"TinyASR Belarusian"
                                        engineKind:ASREngineKindTinyASR
                                      languageCode:@"be"
                                   languageSummary:@"Belarusian"
                                   remoteURLString:@"https://raw.githubusercontent.com/dkaraush/tinyasr/main/models/be.tzf.gz"
                                     localFilename:@"be.tzf"
                                         isGzipped:YES
                                         sizeBytes:36771925
                           estimatedRealtimeFactor:45.0
                                  speedTierSummary:@"Ultra Fast"
                                   accuracySummary:@"~89% (Fair)"
                                    accuracyDetail:@"10.6% WER (FLEURS)"],

            [[ASRModelDescriptor alloc] initWithID:@"tinyasr-bg-sr-hr-bs-sl-mk"
                                       displayName:@"TinyASR Bulgarian / Serbian / Croatian / Bosnian / Slovenian / Macedonian"
                                        engineKind:ASREngineKindTinyASR
                                      languageCode:@"bg"
                                   languageSummary:@"BG, SR, HR, BS, SL, MK"
                                   remoteURLString:@"https://raw.githubusercontent.com/dkaraush/tinyasr/main/models/bg-sr-hr-bs-sl-mk.tzf.gz"
                                     localFilename:@"bg-sr-hr-bs-sl-mk.tzf"
                                         isGzipped:YES
                                         sizeBytes:36792926
                           estimatedRealtimeFactor:45.0
                                  speedTierSummary:@"Ultra Fast"
                                   accuracySummary:@"~91% (Good)"
                                    accuracyDetail:@"9.2% WER (FLEURS)"],

            [[ASRModelDescriptor alloc] initWithID:@"tinyasr-bn"
                                       displayName:@"TinyASR Bengali"
                                        engineKind:ASREngineKindTinyASR
                                      languageCode:@"bn"
                                   languageSummary:@"Bengali"
                                   remoteURLString:@"https://raw.githubusercontent.com/dkaraush/tinyasr/main/models/bn.tzf.gz"
                                     localFilename:@"bn.tzf"
                                         isGzipped:YES
                                         sizeBytes:35834382
                           estimatedRealtimeFactor:45.0
                                  speedTierSummary:@"Ultra Fast"
                                   accuracySummary:@"~86% (Fair)"
                                    accuracyDetail:@"14.4% WER (FLEURS)"],

            [[ASRModelDescriptor alloc] initWithID:@"tinyasr-el"
                                       displayName:@"TinyASR Greek"
                                        engineKind:ASREngineKindTinyASR
                                      languageCode:@"el"
                                   languageSummary:@"Greek"
                                   remoteURLString:@"https://raw.githubusercontent.com/dkaraush/tinyasr/main/models/el.tzf.gz"
                                     localFilename:@"el.tzf"
                                         isGzipped:YES
                                         sizeBytes:35845004
                           estimatedRealtimeFactor:45.0
                                  speedTierSummary:@"Ultra Fast"
                                   accuracySummary:@"~89% (Fair)"
                                    accuracyDetail:@"10.6% WER (FLEURS)"],

            [[ASRModelDescriptor alloc] initWithID:@"tinyasr-en-fa"
                                       displayName:@"TinyASR English / Persian"
                                        engineKind:ASREngineKindTinyASR
                                      languageCode:@"en"
                                   languageSummary:@"EN, FA"
                                   remoteURLString:@"https://raw.githubusercontent.com/dkaraush/tinyasr/main/models/en-fa.tzf.gz"
                                     localFilename:@"en-fa.tzf"
                                         isGzipped:YES
                                         sizeBytes:30111631
                           estimatedRealtimeFactor:45.0
                                  speedTierSummary:@"Ultra Fast"
                                   accuracySummary:@"~92% (Good)"
                                    accuracyDetail:@"7.8% WER (FLEURS)"],

            [[ASRModelDescriptor alloc] initWithID:@"tinyasr-en-km"
                                       displayName:@"TinyASR English / Khmer"
                                        engineKind:ASREngineKindTinyASR
                                      languageCode:@"en"
                                   languageSummary:@"EN, KM"
                                   remoteURLString:@"https://raw.githubusercontent.com/dkaraush/tinyasr/main/models/en-km.tzf.gz"
                                     localFilename:@"en-km.tzf"
                                         isGzipped:YES
                                         sizeBytes:30127841
                           estimatedRealtimeFactor:45.0
                                  speedTierSummary:@"Ultra Fast"
                                   accuracySummary:@"~92% (Good)"
                                    accuracyDetail:@"7.8% WER (FLEURS)"],

            [[ASRModelDescriptor alloc] initWithID:@"tinyasr-fa"
                                       displayName:@"TinyASR Persian"
                                        engineKind:ASREngineKindTinyASR
                                      languageCode:@"fa"
                                   languageSummary:@"Persian"
                                   remoteURLString:@"https://raw.githubusercontent.com/dkaraush/tinyasr/main/models/fa.tzf.gz"
                                     localFilename:@"fa.tzf"
                                         isGzipped:YES
                                         sizeBytes:35815700
                           estimatedRealtimeFactor:45.0
                                  speedTierSummary:@"Ultra Fast"
                                   accuracySummary:@"~94% (Good)"
                                    accuracyDetail:@"5.5% WER (FLEURS)"],

            [[ASRModelDescriptor alloc] initWithID:@"tinyasr-gu-bn-pa-si-or-as"
                                       displayName:@"TinyASR Gujarati / Bengali / Punjabi / Sinhala / Odia / Assamese"
                                        engineKind:ASREngineKindTinyASR
                                      languageCode:@"gu"
                                   languageSummary:@"GU, BN, PA, SI, OR, AS"
                                   remoteURLString:@"https://raw.githubusercontent.com/dkaraush/tinyasr/main/models/gu-bn-pa-si-or-as.tzf.gz"
                                     localFilename:@"gu-bn-pa-si-or-as.tzf"
                                         isGzipped:YES
                                         sizeBytes:38290793
                           estimatedRealtimeFactor:45.0
                                  speedTierSummary:@"Ultra Fast"
                                   accuracySummary:@"~82% (Fair)"
                                    accuracyDetail:@"17.6% WER (FLEURS)"],

            [[ASRModelDescriptor alloc] initWithID:@"tinyasr-he"
                                       displayName:@"TinyASR Hebrew"
                                        engineKind:ASREngineKindTinyASR
                                      languageCode:@"he"
                                   languageSummary:@"Hebrew"
                                   remoteURLString:@"https://raw.githubusercontent.com/dkaraush/tinyasr/main/models/he.tzf.gz"
                                     localFilename:@"he.tzf"
                                         isGzipped:YES
                                         sizeBytes:37799563
                           estimatedRealtimeFactor:45.0
                                  speedTierSummary:@"Ultra Fast"
                                   accuracySummary:@"~80% (Weak)"
                                    accuracyDetail:@"20.3% WER (FLEURS)"],

            [[ASRModelDescriptor alloc] initWithID:@"tinyasr-hu-fi-et"
                                       displayName:@"TinyASR Hungarian / Finnish / Estonian"
                                        engineKind:ASREngineKindTinyASR
                                      languageCode:@"hu"
                                   languageSummary:@"HU, FI, ET"
                                   remoteURLString:@"https://raw.githubusercontent.com/dkaraush/tinyasr/main/models/hu-fi-et.tzf.gz"
                                     localFilename:@"hu-fi-et.tzf"
                                         isGzipped:YES
                                         sizeBytes:37774766
                           estimatedRealtimeFactor:45.0
                                  speedTierSummary:@"Ultra Fast"
                                   accuracySummary:@"~86% (Fair)"
                                    accuracyDetail:@"13.6% WER (FLEURS)"],

            [[ASRModelDescriptor alloc] initWithID:@"tinyasr-id-ms"
                                       displayName:@"TinyASR Indonesian / Malay"
                                        engineKind:ASREngineKindTinyASR
                                      languageCode:@"id"
                                   languageSummary:@"ID, MS"
                                   remoteURLString:@"https://raw.githubusercontent.com/dkaraush/tinyasr/main/models/id-ms.tzf.gz"
                                     localFilename:@"id-ms.tzf"
                                         isGzipped:YES
                                         sizeBytes:31307751
                           estimatedRealtimeFactor:45.0
                                  speedTierSummary:@"Ultra Fast"
                                   accuracySummary:@"~94% (Good)"
                                    accuracyDetail:@"5.9% WER (FLEURS)"],

            [[ASRModelDescriptor alloc] initWithID:@"tinyasr-ja"
                                       displayName:@"TinyASR Japanese"
                                        engineKind:ASREngineKindTinyASR
                                      languageCode:@"ja"
                                   languageSummary:@"Japanese"
                                   remoteURLString:@"https://raw.githubusercontent.com/dkaraush/tinyasr/main/models/ja.tzf.gz"
                                     localFilename:@"ja.tzf"
                                         isGzipped:YES
                                         sizeBytes:38764152
                           estimatedRealtimeFactor:45.0
                                  speedTierSummary:@"Ultra Fast"
                                   accuracySummary:@"~92% (Good)"
                                    accuracyDetail:@"7.7% WER (FLEURS)"],

            [[ASRModelDescriptor alloc] initWithID:@"tinyasr-ka-hy"
                                       displayName:@"TinyASR Georgian / Armenian"
                                        engineKind:ASREngineKindTinyASR
                                      languageCode:@"ka"
                                   languageSummary:@"KA, HY"
                                   remoteURLString:@"https://raw.githubusercontent.com/dkaraush/tinyasr/main/models/ka-hy.tzf.gz"
                                     localFilename:@"ka-hy.tzf"
                                         isGzipped:YES
                                         sizeBytes:36813389
                           estimatedRealtimeFactor:45.0
                                  speedTierSummary:@"Ultra Fast"
                                   accuracySummary:@"~87% (Fair)"
                                    accuracyDetail:@"13.2% WER (FLEURS)"],

            [[ASRModelDescriptor alloc] initWithID:@"tinyasr-kk-ky"
                                       displayName:@"TinyASR Kazakh / Kyrgyz"
                                        engineKind:ASREngineKindTinyASR
                                      languageCode:@"kk"
                                   languageSummary:@"KK, KY"
                                   remoteURLString:@"https://raw.githubusercontent.com/dkaraush/tinyasr/main/models/kk-ky.tzf.gz"
                                     localFilename:@"kk-ky.tzf"
                                         isGzipped:YES
                                         sizeBytes:37766871
                           estimatedRealtimeFactor:45.0
                                  speedTierSummary:@"Ultra Fast"
                                   accuracySummary:@"~92% (Good)"
                                    accuracyDetail:@"7.9% WER (FLEURS)"],

            [[ASRModelDescriptor alloc] initWithID:@"tinyasr-ko"
                                       displayName:@"TinyASR Korean"
                                        engineKind:ASREngineKindTinyASR
                                      languageCode:@"ko"
                                   languageSummary:@"Korean"
                                   remoteURLString:@"https://raw.githubusercontent.com/dkaraush/tinyasr/main/models/ko.tzf.gz"
                                     localFilename:@"ko.tzf"
                                         isGzipped:YES
                                         sizeBytes:37771646
                           estimatedRealtimeFactor:45.0
                                  speedTierSummary:@"Ultra Fast"
                                   accuracySummary:@"~94% (Good)"
                                    accuracyDetail:@"5.5% WER (FLEURS)"],

            [[ASRModelDescriptor alloc] initWithID:@"tinyasr-ku"
                                       displayName:@"TinyASR Kurdish"
                                        engineKind:ASREngineKindTinyASR
                                      languageCode:@"ku"
                                   languageSummary:@"Kurdish"
                                   remoteURLString:@"https://raw.githubusercontent.com/dkaraush/tinyasr/main/models/ku.tzf.gz"
                                     localFilename:@"ku.tzf"
                                         isGzipped:YES
                                         sizeBytes:36787172
                           estimatedRealtimeFactor:45.0
                                  speedTierSummary:@"Ultra Fast"
                                   accuracySummary:@"~65% (Weak)"
                                    accuracyDetail:@"34.8% WER (FLEURS)"],

            [[ASRModelDescriptor alloc] initWithID:@"tinyasr-lt-lv"
                                       displayName:@"TinyASR Lithuanian / Latvian"
                                        engineKind:ASREngineKindTinyASR
                                      languageCode:@"lt"
                                   languageSummary:@"LT, LV"
                                   remoteURLString:@"https://raw.githubusercontent.com/dkaraush/tinyasr/main/models/lt-lv.tzf.gz"
                                     localFilename:@"lt-lv.tzf"
                                         isGzipped:YES
                                         sizeBytes:36807639
                           estimatedRealtimeFactor:45.0
                                  speedTierSummary:@"Ultra Fast"
                                   accuracySummary:@"~88% (Fair)"
                                    accuracyDetail:@"12.1% WER (FLEURS)"],

            [[ASRModelDescriptor alloc] initWithID:@"tinyasr-mn"
                                       displayName:@"TinyASR Mongolian"
                                        engineKind:ASREngineKindTinyASR
                                      languageCode:@"mn"
                                   languageSummary:@"Mongolian"
                                   remoteURLString:@"https://raw.githubusercontent.com/dkaraush/tinyasr/main/models/mn.tzf.gz"
                                     localFilename:@"mn.tzf"
                                         isGzipped:YES
                                         sizeBytes:36715471
                           estimatedRealtimeFactor:45.0
                                  speedTierSummary:@"Ultra Fast"
                                   accuracySummary:@"~88% (Fair)"
                                    accuracyDetail:@"11.9% WER (FLEURS)"],

            [[ASRModelDescriptor alloc] initWithID:@"tinyasr-my"
                                       displayName:@"TinyASR Burmese"
                                        engineKind:ASREngineKindTinyASR
                                      languageCode:@"my"
                                   languageSummary:@"Burmese"
                                   remoteURLString:@"https://raw.githubusercontent.com/dkaraush/tinyasr/main/models/my.tzf.gz"
                                     localFilename:@"my.tzf"
                                         isGzipped:YES
                                         sizeBytes:35838550
                           estimatedRealtimeFactor:45.0
                                  speedTierSummary:@"Ultra Fast"
                                   accuracySummary:@"~93% (Good)"
                                    accuracyDetail:@"6.8% WER (FLEURS)"],

            [[ASRModelDescriptor alloc] initWithID:@"tinyasr-nl-sv-no-da-is-af"
                                       displayName:@"TinyASR Dutch / Swedish / Norwegian / Danish / Icelandic / Afrikaans"
                                        engineKind:ASREngineKindTinyASR
                                      languageCode:@"nl"
                                   languageSummary:@"NL, SV, NO, DA, IS, AF"
                                   remoteURLString:@"https://raw.githubusercontent.com/dkaraush/tinyasr/main/models/nl-sv-no-da-is-af.tzf.gz"
                                     localFilename:@"nl-sv-no-da-is-af.tzf"
                                         isGzipped:YES
                                         sizeBytes:38278216
                           estimatedRealtimeFactor:45.0
                                  speedTierSummary:@"Ultra Fast"
                                   accuracySummary:@"~89% (Fair)"
                                    accuracyDetail:@"11.3% WER (FLEURS)"],

            [[ASRModelDescriptor alloc] initWithID:@"tinyasr-pl-cs-sk"
                                       displayName:@"TinyASR Polish / Czech / Slovak"
                                        engineKind:ASREngineKindTinyASR
                                      languageCode:@"pl"
                                   languageSummary:@"PL, CS, SK"
                                   remoteURLString:@"https://raw.githubusercontent.com/dkaraush/tinyasr/main/models/pl-cs-sk.tzf.gz"
                                     localFilename:@"pl-cs-sk.tzf"
                                         isGzipped:YES
                                         sizeBytes:31813790
                           estimatedRealtimeFactor:45.0
                                  speedTierSummary:@"Ultra Fast"
                                   accuracySummary:@"~93% (Good)"
                                    accuracyDetail:@"7.0% WER (FLEURS)"],

            [[ASRModelDescriptor alloc] initWithID:@"tinyasr-ro-sq"
                                       displayName:@"TinyASR Romanian / Albanian"
                                        engineKind:ASREngineKindTinyASR
                                      languageCode:@"ro"
                                   languageSummary:@"RO, SQ"
                                   remoteURLString:@"https://raw.githubusercontent.com/dkaraush/tinyasr/main/models/ro-sq.tzf.gz"
                                     localFilename:@"ro-sq.tzf"
                                         isGzipped:YES
                                         sizeBytes:36809390
                           estimatedRealtimeFactor:45.0
                                  speedTierSummary:@"Ultra Fast"
                                   accuracySummary:@"~89% (Fair)"
                                    accuracyDetail:@"10.9% WER (FLEURS)"],

            [[ASRModelDescriptor alloc] initWithID:@"tinyasr-ta-te-kn-ml"
                                       displayName:@"TinyASR Tamil / Telugu / Kannada / Malayalam"
                                        engineKind:ASREngineKindTinyASR
                                      languageCode:@"ta"
                                   languageSummary:@"TA, TE, KN, ML"
                                   remoteURLString:@"https://raw.githubusercontent.com/dkaraush/tinyasr/main/models/ta-te-kn-ml.tzf.gz"
                                     localFilename:@"ta-te-kn-ml.tzf"
                                         isGzipped:YES
                                         sizeBytes:38749394
                           estimatedRealtimeFactor:45.0
                                  speedTierSummary:@"Ultra Fast"
                                   accuracySummary:@"~75% (Weak)"
                                    accuracyDetail:@"25.0% WER (FLEURS)"],

            [[ASRModelDescriptor alloc] initWithID:@"tinyasr-tg"
                                       displayName:@"TinyASR Tajik"
                                        engineKind:ASREngineKindTinyASR
                                      languageCode:@"tg"
                                   languageSummary:@"Tajik"
                                   remoteURLString:@"https://raw.githubusercontent.com/dkaraush/tinyasr/main/models/tg.tzf.gz"
                                     localFilename:@"tg.tzf"
                                         isGzipped:YES
                                         sizeBytes:36742404
                           estimatedRealtimeFactor:45.0
                                  speedTierSummary:@"Ultra Fast"
                                   accuracySummary:@"~88% (Fair)"
                                    accuracyDetail:@"11.8% WER (FLEURS)"],

            [[ASRModelDescriptor alloc] initWithID:@"tinyasr-th-lo"
                                       displayName:@"TinyASR Thai / Lao"
                                        engineKind:ASREngineKindTinyASR
                                      languageCode:@"th"
                                   languageSummary:@"TH, LO"
                                   remoteURLString:@"https://raw.githubusercontent.com/dkaraush/tinyasr/main/models/th-lo.tzf.gz"
                                     localFilename:@"th-lo.tzf"
                                         isGzipped:YES
                                         sizeBytes:36804890
                           estimatedRealtimeFactor:45.0
                                  speedTierSummary:@"Ultra Fast"
                                   accuracySummary:@"~91% (Good)"
                                    accuracyDetail:@"8.7% WER (FLEURS)"],

            [[ASRModelDescriptor alloc] initWithID:@"tinyasr-tk"
                                       displayName:@"TinyASR Turkmen"
                                        engineKind:ASREngineKindTinyASR
                                      languageCode:@"tk"
                                   languageSummary:@"Turkmen"
                                   remoteURLString:@"https://raw.githubusercontent.com/dkaraush/tinyasr/main/models/tk.tzf.gz"
                                     localFilename:@"tk.tzf"
                                         isGzipped:YES
                                         sizeBytes:36778359
                           estimatedRealtimeFactor:45.0
                                  speedTierSummary:@"Ultra Fast"
                                   accuracySummary:@"Unscored"
                                    accuracyDetail:@"FLEURS not published for this language"],

            [[ASRModelDescriptor alloc] initWithID:@"tinyasr-tr-az"
                                       displayName:@"TinyASR Turkish / Azerbaijani"
                                        engineKind:ASREngineKindTinyASR
                                      languageCode:@"tr"
                                   languageSummary:@"TR, AZ"
                                   remoteURLString:@"https://raw.githubusercontent.com/dkaraush/tinyasr/main/models/tr-az.tzf.gz"
                                     localFilename:@"tr-az.tzf"
                                         isGzipped:YES
                                         sizeBytes:31313514
                           estimatedRealtimeFactor:45.0
                                  speedTierSummary:@"Ultra Fast"
                                   accuracySummary:@"~92% (Good)"
                                    accuracyDetail:@"7.5% WER (FLEURS)"],

            [[ASRModelDescriptor alloc] initWithID:@"tinyasr-tt-ba"
                                       displayName:@"TinyASR Tatar / Bashkir"
                                        engineKind:ASREngineKindTinyASR
                                      languageCode:@"tt"
                                   languageSummary:@"TT, BA"
                                   remoteURLString:@"https://raw.githubusercontent.com/dkaraush/tinyasr/main/models/tt-ba.tzf.gz"
                                     localFilename:@"tt-ba.tzf"
                                         isGzipped:YES
                                         sizeBytes:37754690
                           estimatedRealtimeFactor:45.0
                                  speedTierSummary:@"Ultra Fast"
                                   accuracySummary:@"Unscored"
                                    accuracyDetail:@"FLEURS not published for this language"],

            [[ASRModelDescriptor alloc] initWithID:@"tinyasr-uz"
                                       displayName:@"TinyASR Uzbek"
                                        engineKind:ASREngineKindTinyASR
                                      languageCode:@"uz"
                                   languageSummary:@"Uzbek"
                                   remoteURLString:@"https://raw.githubusercontent.com/dkaraush/tinyasr/main/models/uz.tzf.gz"
                                     localFilename:@"uz.tzf"
                                         isGzipped:YES
                                         sizeBytes:34192850
                           estimatedRealtimeFactor:45.0
                                  speedTierSummary:@"Ultra Fast"
                                   accuracySummary:@"~90% (Fair)"
                                    accuracyDetail:@"10.1% WER (FLEURS)"],

            [[ASRModelDescriptor alloc] initWithID:@"tinyasr-vi"
                                       displayName:@"TinyASR Vietnamese"
                                        engineKind:ASREngineKindTinyASR
                                      languageCode:@"vi"
                                   languageSummary:@"Vietnamese"
                                   remoteURLString:@"https://raw.githubusercontent.com/dkaraush/tinyasr/main/models/vi.tzf.gz"
                                     localFilename:@"vi.tzf"
                                         isGzipped:YES
                                         sizeBytes:36794081
                           estimatedRealtimeFactor:45.0
                                  speedTierSummary:@"Ultra Fast"
                                   accuracySummary:@"~93% (Good)"
                                    accuracyDetail:@"6.8% WER (FLEURS)"],

            [[ASRModelDescriptor alloc] initWithID:@"tinyasr-yue"
                                       displayName:@"TinyASR Cantonese"
                                        engineKind:ASREngineKindTinyASR
                                      languageCode:@"yue"
                                   languageSummary:@"Cantonese"
                                   remoteURLString:@"https://raw.githubusercontent.com/dkaraush/tinyasr/main/models/yue.tzf.gz"
                                     localFilename:@"yue.tzf"
                                         isGzipped:YES
                                         sizeBytes:39728127
                           estimatedRealtimeFactor:45.0
                                  speedTierSummary:@"Ultra Fast"
                                   accuracySummary:@"~89% (Fair)"
                                    accuracyDetail:@"11.1% WER (FLEURS)"],

            [[ASRModelDescriptor alloc] initWithID:@"tinyasr-zh"
                                       displayName:@"TinyASR Chinese"
                                        engineKind:ASREngineKindTinyASR
                                      languageCode:@"zh"
                                   languageSummary:@"Chinese"
                                   remoteURLString:@"https://raw.githubusercontent.com/dkaraush/tinyasr/main/models/zh.tzf.gz"
                                     localFilename:@"zh.tzf"
                                         isGzipped:YES
                                         sizeBytes:37248441
                           estimatedRealtimeFactor:45.0
                                  speedTierSummary:@"Ultra Fast"
                                   accuracySummary:@"~90% (Fair)"
                                    accuracyDetail:@"10.0% WER (FLEURS)"],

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

            // Moonshine Streaming Tiny (Q8_0 GGUF) runs on the transcribe.cpp
            // runtime the Parakeet engine already loads — no new engine. It is
            // English-only, so the language pin in that engine costs nothing.
            [[ASRModelDescriptor alloc] initWithID:@"moonshine-streaming-tiny-q8_0"
                                       displayName:@"Moonshine Streaming Tiny (Q8_0)"
                                        engineKind:ASREngineKindParakeet
                              engineLabelOverride:@"moonshine-gguf"
                                      languageCode:@"en"
                                   languageSummary:@"English"
                                   remoteURLString:@"https://huggingface.co/handy-computer/moonshine-streaming-tiny-gguf/resolve/main/moonshine-streaming-tiny-Q8_0.gguf"
                                     localFilename:@"moonshine-streaming-tiny-Q8_0.gguf"
                                         isGzipped:NO
                                         sizeBytes:50462816
                           estimatedRealtimeFactor:9.0
                                  speedTierSummary:@"Fast"
                                   accuracySummary:@"~88% (Fair)"
                                    accuracyDetail:@"12.00% WER (Open ASR Leaderboard avg) • Moonshine Streaming Tiny 34M • GGUF Q8_0 • English • ~9× RT measured on this Mac"],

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
