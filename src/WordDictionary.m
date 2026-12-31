#import "WordDictionary.h"
#import "speaky_cleanup.h"

static NSString *NormalizedFoldedString(NSString *s) {
    NSString *folded = [s stringByFoldingWithOptions:(NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch)
                                              locale:[NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"]];
    return folded.lowercaseString ?: @"";
}

static NSString *PhoneticSkeleton(NSString *word) {
    NSString *w = NormalizedFoldedString(word);
    if (w.length == 0) return @"";

    // Common phonetic digraph normalization before collapsing vowels/duplicates.
    w = [w stringByReplacingOccurrencesOfString:@"ph" withString:@"f"];
    w = [w stringByReplacingOccurrencesOfString:@"qu" withString:@"kw"];
    w = [w stringByReplacingOccurrencesOfString:@"x" withString:@"ks"];
    if ([w hasPrefix:@"kn"] && w.length > 2) w = [@"n" stringByAppendingString:[w substringFromIndex:2]];
    if ([w hasPrefix:@"wr"] && w.length > 2) w = [@"r" stringByAppendingString:[w substringFromIndex:2]];

    NSMutableString *out = [NSMutableString stringWithCapacity:w.length];
    unichar prevMapped = 0;
    for (NSUInteger i = 0; i < w.length; i++) {
        unichar c = [w characterAtIndex:i];
        if (c < 'a' || c > 'z') continue;

        unichar next = (i + 1 < w.length) ? [w characterAtIndex:i + 1] : 0;
        unichar mapped = c;
        if (c == 'c') {
            mapped = (next == 'e' || next == 'i' || next == 'y') ? 's' : 'k';
        } else if (c == 'q') {
            mapped = 'k';
        } else if (c == 'z') {
            mapped = 's';
        } else if (c == 'v') {
            mapped = 'w';
        } else if (c == 'y') {
            mapped = 'i';
        }

        BOOL isVowel = (mapped == 'a' || mapped == 'e' || mapped == 'i' || mapped == 'o' || mapped == 'u');
        if (i == 0) {
            // Preserve coarse leading vowel vs consonant sound so unrelated words never collide.
            unichar lead = isVowel ? ((mapped == 'e' || mapped == 'i') ? 'i' : 'a') : mapped;
            [out appendFormat:@"%c", (char)lead];
            prevMapped = lead;
            continue;
        }
        // Drop vowels and post-consonant aspiration 'h' inside the skeleton.
        if (isVowel || mapped == 'h') continue;
        if (mapped != prevMapped) {
            [out appendFormat:@"%c", (char)mapped];
            prevMapped = mapped;
        }
    }
    return out;
}

static NSUInteger DamerauLevenshtein(NSString *a, NSString *b) {
    NSUInteger n = a.length;
    NSUInteger m = b.length;
    if (n == 0) return m;
    if (m == 0) return n;
    if (n > 64 || m > 64) return 999;

    NSUInteger d[65][65];
    for (NSUInteger i = 0; i <= n; i++) d[i][0] = i;
    for (NSUInteger j = 0; j <= m; j++) d[0][j] = j;

    for (NSUInteger i = 1; i <= n; i++) {
        unichar ca = [a characterAtIndex:i - 1];
        for (NSUInteger j = 1; j <= m; j++) {
            unichar cb = [b characterAtIndex:j - 1];
            NSUInteger cost = (ca == cb) ? 0 : 1;
            NSUInteger del = d[i - 1][j] + 1;
            NSUInteger ins = d[i][j - 1] + 1;
            NSUInteger sub = d[i - 1][j - 1] + cost;
            NSUInteger val = MIN(del, MIN(ins, sub));
            if (i > 1 && j > 1 && ca == [b characterAtIndex:j - 2] && [a characterAtIndex:i - 2] == cb) {
                val = MIN(val, d[i - 2][j - 2] + 1);
            }
            d[i][j] = val;
        }
    }
    return d[n][m];
}

static NSString * _Nullable BestFuzzyVocabMatch(NSString *token, NSArray<NSString *> *vocabCandidates) {
    NSString *normTok = NormalizedFoldedString(token);
    if (normTok.length < 3) return nil;

    // Never override known standard English words during fuzzy correction.
    if (speaky_is_english_word(token.UTF8String) || speaky_is_english_word(normTok.UTF8String)) {
        return nil;
    }

    NSString *tokSkel = PhoneticSkeleton(normTok);
    NSString *bestTarget = nil;
    NSUInteger bestDist = NSUIntegerMax;
    BOOL bestPhonetic = NO;

    for (NSString *candidate in vocabCandidates) {
        NSString *normCand = NormalizedFoldedString(candidate);
        if (normCand.length < 4) continue;
        if ([normTok isEqualToString:normCand]) return nil; // Already exact match

        NSString *candSkel = PhoneticSkeleton(normCand);
        BOOL sameSkel = (tokSkel.length >= 2 && [tokSkel isEqualToString:candSkel]);
        NSUInteger dist = DamerauLevenshtein(normTok, normCand);
        NSUInteger maxDist = sameSkel
            ? MAX((NSUInteger)2, (normCand.length + 1) / 3)
            : ((normCand.length >= 7) ? 2 : 1);

        if (dist > maxDist) continue;
        if (!sameSkel && tokSkel.length > 0 && candSkel.length > 0 &&
            [tokSkel characterAtIndex:0] != [candSkel characterAtIndex:0]) {
            continue;
        }

        if (!bestTarget ||
            (sameSkel && !bestPhonetic) ||
            (sameSkel == bestPhonetic && dist < bestDist)) {
            bestTarget = candidate;
            bestDist = dist;
            bestPhonetic = sameSkel;
        }
    }
    return bestTarget;
}

@implementation DictionaryEntry

- (instancetype)initWithSpokenPattern:(NSString *)spokenPattern replacement:(NSString *)replacement {
    self = [super init];
    if (self) {
        _spokenPattern = [[spokenPattern stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] copy];
        _replacement = [[replacement stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] copy];
    }
    return self;
}

- (NSDictionary<NSString *, NSString *> *)toDictionary {
    return @{
        @"spoken": _spokenPattern ?: @"",
        @"replacement": _replacement ?: @""
    };
}

+ (nullable instancetype)fromDictionary:(NSDictionary *)dict {
    if (![dict isKindOfClass:[NSDictionary class]]) return nil;
    NSString *rep = dict[@"replacement"];
    if (![rep isKindOfClass:[NSString class]]) return nil;
    NSString *trimmedRep = [rep stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmedRep.length == 0) return nil;
    NSString *spoken = [dict[@"spoken"] isKindOfClass:[NSString class]] ? dict[@"spoken"] : @"";
    return [[DictionaryEntry alloc] initWithSpokenPattern:spoken replacement:trimmedRep];
}

@end

@implementation WordDictionary

+ (NSString *)contextBiasTextFromEntries:(NSArray<DictionaryEntry *> *)entries {
    if (entries.count == 0) return @"";
    NSMutableOrderedSet<NSString *> *terms = [NSMutableOrderedSet orderedSet];
    for (DictionaryEntry *entry in entries) {
        if (entry.replacement.length > 0) {
            [terms addObject:entry.replacement];
        }
    }
    return [terms.array componentsJoinedByString:@", "];
}

+ (NSString *)applyEntries:(NSArray<DictionaryEntry *> *)entries toText:(NSString *)text {
    return [self applyEntries:entries toText:text fuzzyNameMatching:NO];
}

+ (NSString *)applyEntries:(NSArray<DictionaryEntry *> *)entries
                    toText:(NSString *)text
         fuzzyNameMatching:(BOOL)fuzzyNameMatching {
    if (entries.count == 0 || text.length == 0) return text;

    // Longest patterns first so multi-word rules match before single-word rules.
    NSArray<DictionaryEntry *> *sorted = [entries sortedArrayUsingComparator:^NSComparisonResult(DictionaryEntry *a, DictionaryEntry *b) {
        NSString *pa = a.spokenPattern.length > 0 ? a.spokenPattern : a.replacement;
        NSString *pb = b.spokenPattern.length > 0 ? b.spokenPattern : b.replacement;
        if (pa.length != pb.length) {
            return (pa.length > pb.length) ? NSOrderedAscending : NSOrderedDescending;
        }
        return NSOrderedSame;
    }];

    NSString *result = text;
    for (DictionaryEntry *entry in sorted) {
        if (entry.replacement.length == 0) continue;
        NSString *patternText = entry.spokenPattern.length > 0 ? entry.spokenPattern : entry.replacement;
        if (patternText.length == 0) continue;

        NSString *escaped = [NSRegularExpression escapedPatternForString:patternText];
        // Unicode-aware word/token boundary so substrings inside unrelated words are never touched,
        // while symbols/punctuation like ".in" or "C++" still match cleanly.
        NSString *regexPattern = [NSString stringWithFormat:@"(?<![\\p{L}\\p{N}_])%@(?![\\p{L}\\p{N}_])", escaped];
        NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:regexPattern
                                                                             options:NSRegularExpressionCaseInsensitive
                                                                               error:nil];
        if (!regex) continue;

        NSString *escapedReplacement = [NSRegularExpression escapedTemplateForString:entry.replacement];
        result = [regex stringByReplacingMatchesInString:result
                                                 options:0
                                                   range:NSMakeRange(0, result.length)
                                            withTemplate:escapedReplacement];
    }

    if (!fuzzyNameMatching || result.length == 0) {
        return result;
    }

    // Build single-word personal vocabulary targets from replacements (including individual name parts >= 4 chars).
    NSMutableOrderedSet<NSString *> *vocabWords = [NSMutableOrderedSet orderedSet];
    NSCharacterSet *alphaSet = [NSCharacterSet letterCharacterSet];
    for (DictionaryEntry *entry in entries) {
        NSArray<NSString *> *parts = [entry.replacement componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        for (NSString *part in parts) {
            NSString *trimmed = [part stringByTrimmingCharactersInSet:[NSCharacterSet punctuationCharacterSet]];
            if (trimmed.length >= 4 && [[trimmed stringByTrimmingCharactersInSet:alphaSet] length] == 0) {
                [vocabWords addObject:trimmed];
            }
        }
    }
    if (vocabWords.count == 0) {
        return result;
    }

    static NSRegularExpression *wordRegex = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        wordRegex = [NSRegularExpression regularExpressionWithPattern:@"\\b[\\p{L}]{3,}\\b" options:0 error:nil];
    });
    NSMutableString *fuzzyOut = [result mutableCopy];
    NSArray<NSTextCheckingResult *> *matches = [wordRegex matchesInString:fuzzyOut
                                                                options:0
                                                                  range:NSMakeRange(0, fuzzyOut.length)];
    for (NSTextCheckingResult *m in [matches reverseObjectEnumerator]) {
        NSString *tok = [fuzzyOut substringWithRange:m.range];
        NSString *replacement = BestFuzzyVocabMatch(tok, vocabWords.array);
        if (replacement) {
            [fuzzyOut replaceCharactersInRange:m.range withString:replacement];
        }
    }
    return fuzzyOut;
}

@end
