#import "WordDictionary.h"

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
    return result;
}

@end
