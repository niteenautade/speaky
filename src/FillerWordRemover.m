#import "FillerWordRemover.h"

@implementation FillerWordRemover

+ (NSString *)removeFillersFromText:(NSString *)text {
    if (text.length == 0) return @"";

    static NSRegularExpression *leadingCapRegex = nil;
    static NSRegularExpression *parentheticalRegex = nil;
    static NSRegularExpression *hesitationRegex = nil;
    static NSRegularExpression *commaHesitationRegex = nil;
    static NSRegularExpression *spaceBeforePunctRegex = nil;
    static NSRegularExpression *multiSpaceRegex = nil;
    static NSRegularExpression *leadingPunctRegex = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        leadingCapRegex = [NSRegularExpression
            regularExpressionWithPattern:@"^\\s*(?:U+m+|U+h+m*|E+r+m+|H+m+|M+h+m+|Er|You\\s+know|I\\s+mean)\\b[,;.!?:\\s]*"
                                 options:0
                                   error:nil];
        parentheticalRegex = [NSRegularExpression
            regularExpressionWithPattern:@"(?:^|,\\s*)\\b(?:you\\s+know|i\\s+mean|like)\\b\\s*(?:,+|$)"
                                 options:NSRegularExpressionCaseInsensitive
                                   error:nil];
        commaHesitationRegex = [NSRegularExpression
            regularExpressionWithPattern:@",\\s*\\b(?:uh[- ]huh|mm[- ]hmm|u+m+|u+h+m*|e+r+m+|h+m+|m+h+m+|er)\\b\\s*,?"
                                 options:NSRegularExpressionCaseInsensitive
                                   error:nil];
        hesitationRegex = [NSRegularExpression
            regularExpressionWithPattern:@"\\b(?:uh[- ]huh|mm[- ]hmm|u+m+|u+h+m*|e+r+m+|h+m+|m+h+m+|er)\\b[,;:]?"
                                 options:NSRegularExpressionCaseInsensitive
                                   error:nil];
        spaceBeforePunctRegex = [NSRegularExpression
            regularExpressionWithPattern:@"[ \\t]+([,.;:!?])"
                                 options:0
                                   error:nil];
        multiSpaceRegex = [NSRegularExpression
            regularExpressionWithPattern:@"[ \\t]{2,}"
                                 options:0
                                   error:nil];
        leadingPunctRegex = [NSRegularExpression
            regularExpressionWithPattern:@"^[,;:\\s]+"
                                 options:0
                                   error:nil];
    });

    NSRange leadingCapMatch = [leadingCapRegex rangeOfFirstMatchInString:text
                                                                options:0
                                                                  range:NSMakeRange(0, text.length)];
    BOOL strippedCapitalizedLead = (leadingCapMatch.location != NSNotFound && leadingCapMatch.length > 0);

    NSMutableString *work = [text mutableCopy];

    // Preserve exact uppercase "ER" (e.g. emergency room) by skipping uppercase matches in hesitation pass.
    [parentheticalRegex replaceMatchesInString:work
                                       options:0
                                         range:NSMakeRange(0, work.length)
                                  withTemplate:@" "];

    // Remove comma-preceded hesitations cleanly so ", um, the" -> " the" or ", um," -> ","
    NSArray<NSTextCheckingResult *> *commaMatches = [commaHesitationRegex matchesInString:work
                                                                                  options:0
                                                                                    range:NSMakeRange(0, work.length)];
    for (NSTextCheckingResult *m in [commaMatches reverseObjectEnumerator]) {
        NSString *sub = [work substringWithRange:m.range];
        if ([sub rangeOfString:@"ER" options:NSLiteralSearch].location != NSNotFound &&
            ![[sub lowercaseString] isEqualToString:sub] &&
            [sub rangeOfString:@"er" options:NSLiteralSearch].location == NSNotFound) {
            continue;
        }
        BOOL hadTrailingComma = [sub hasSuffix:@","];
        [work replaceCharactersInRange:m.range withString:(hadTrailingComma ? @"" : @" ")];
    }

    NSArray<NSTextCheckingResult *> *hesMatches = [hesitationRegex matchesInString:work
                                                                           options:0
                                                                             range:NSMakeRange(0, work.length)];
    for (NSTextCheckingResult *m in [hesMatches reverseObjectEnumerator]) {
        NSString *sub = [work substringWithRange:m.range];
        if ([sub isEqualToString:@"ER"] || [sub isEqualToString:@"ER,"] ||
            [sub isEqualToString:@"ER;"] || [sub isEqualToString:@"ER:"]) {
            continue;
        }
        [work replaceCharactersInRange:m.range withString:@""];
    }

    [spaceBeforePunctRegex replaceMatchesInString:work
                                          options:0
                                            range:NSMakeRange(0, work.length)
                                     withTemplate:@"$1"];
    [multiSpaceRegex replaceMatchesInString:work
                                    options:0
                                      range:NSMakeRange(0, work.length)
                               withTemplate:@" "];
    [leadingPunctRegex replaceMatchesInString:work
                                      options:0
                                        range:NSMakeRange(0, work.length)
                                 withTemplate:@""];

    NSString *trimmed = [work stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    // If only stray punctuation remains (e.g. "Uh..." -> "..."), treat as empty.
    NSCharacterSet *alnum = [NSCharacterSet alphanumericCharacterSet];
    if ([trimmed rangeOfCharacterFromSet:alnum].location == NSNotFound) {
        return @"";
    }

    if (strippedCapitalizedLead && trimmed.length > 0) {
        unichar first = [trimmed characterAtIndex:0];
        if ([[NSCharacterSet lowercaseLetterCharacterSet] characterIsMember:first]) {
            NSString *head = [[trimmed substringToIndex:1] uppercaseString];
            trimmed = [head stringByAppendingString:[trimmed substringFromIndex:1]];
        }
    }

    return trimmed;
}

@end
