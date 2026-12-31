#import "TextFormatter.h"

@implementation TextFormatter

+ (NSString *)formatText:(NSString *)text
         spokenCuesPunct:(BOOL)spokenCuesPunct
           terminalPunct:(BOOL)terminalPunct
          autoCapitalize:(BOOL)autoCapitalize {
    if (text.length == 0) return @"";

    NSMutableString *work = [text mutableCopy];

    if (spokenCuesPunct) {
        static NSRegularExpression *newParaRegex = nil;
        static NSRegularExpression *newLineRegex = nil;
        static NSRegularExpression *exclamRegex = nil;
        static NSRegularExpression *questionRegex = nil;
        static NSRegularExpression *semicolonRegex = nil;
        static NSRegularExpression *fullStopRegex = nil;
        static NSRegularExpression *commaRegex = nil;
        static NSRegularExpression *periodRegex = nil;
        static NSRegularExpression *colonRegex = nil;
        static NSRegularExpression *spaceBeforePunctRegex = nil;
        static NSRegularExpression *multiSpaceRegex = nil;
        static dispatch_once_t onceToken;
        dispatch_once(&onceToken, ^{
            newParaRegex = [NSRegularExpression
                regularExpressionWithPattern:@"[ \\t,]*\\b(?:new|next)\\s+paragraph\\b[.,!?;:\\s]*"
                                     options:NSRegularExpressionCaseInsensitive
                                       error:nil];
            newLineRegex = [NSRegularExpression
                regularExpressionWithPattern:@"[ \\t,]*\\b(?:new|next)\\s+line\\b[.,!?;:\\s]*"
                                     options:NSRegularExpressionCaseInsensitive
                                       error:nil];
            exclamRegex = [NSRegularExpression
                regularExpressionWithPattern:@"[ \\t,]*\\bexclamation\\s+(?:mark|point)\\b[.,!?]*"
                                     options:NSRegularExpressionCaseInsensitive
                                       error:nil];
            questionRegex = [NSRegularExpression
                regularExpressionWithPattern:@"[ \\t,]*\\bquestion\\s+mark\\b[.,!?]*"
                                     options:NSRegularExpressionCaseInsensitive
                                       error:nil];
            semicolonRegex = [NSRegularExpression
                regularExpressionWithPattern:@"[ \\t,]*\\bsemicolon\\b[.,;:]*"
                                     options:NSRegularExpressionCaseInsensitive
                                       error:nil];
            fullStopRegex = [NSRegularExpression
                regularExpressionWithPattern:@"[ \\t,]*\\bfull\\s+stop\\b[.,!?]*"
                                     options:NSRegularExpressionCaseInsensitive
                                       error:nil];
            commaRegex = [NSRegularExpression
                regularExpressionWithPattern:@"[ \\t,]*\\bcomma\\b[.,]*"
                                     options:NSRegularExpressionCaseInsensitive
                                       error:nil];
            // Replace "period" when comma-preceded or at end of utterance/line, avoiding false positives in "time period".
            periodRegex = [NSRegularExpression
                regularExpressionWithPattern:@"(?:,[ \\t]*\\bperiod\\b[.,!?]*|[ \\t]+\\bperiod\\b(?=[.,!?\\s]*(?:\\n|$)))"
                                     options:NSRegularExpressionCaseInsensitive
                                       error:nil];
            colonRegex = [NSRegularExpression
                regularExpressionWithPattern:@"(?:,[ \\t]*\\bcolon\\b[.,:]*|[ \\t]+\\bcolon\\b(?=[.,:\\s]*(?:\\n|$)))"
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
        });

        [newParaRegex replaceMatchesInString:work options:0 range:NSMakeRange(0, work.length) withTemplate:@"\n\n"];
        [newLineRegex replaceMatchesInString:work options:0 range:NSMakeRange(0, work.length) withTemplate:@"\n"];
        [exclamRegex replaceMatchesInString:work options:0 range:NSMakeRange(0, work.length) withTemplate:@"!"];
        [questionRegex replaceMatchesInString:work options:0 range:NSMakeRange(0, work.length) withTemplate:@"?"];
        [semicolonRegex replaceMatchesInString:work options:0 range:NSMakeRange(0, work.length) withTemplate:@";"];
        [fullStopRegex replaceMatchesInString:work options:0 range:NSMakeRange(0, work.length) withTemplate:@"."];
        [commaRegex replaceMatchesInString:work options:0 range:NSMakeRange(0, work.length) withTemplate:@","];
        [periodRegex replaceMatchesInString:work options:0 range:NSMakeRange(0, work.length) withTemplate:@"."];
        [colonRegex replaceMatchesInString:work options:0 range:NSMakeRange(0, work.length) withTemplate:@":"];
        [spaceBeforePunctRegex replaceMatchesInString:work options:0 range:NSMakeRange(0, work.length) withTemplate:@"$1"];
        [multiSpaceRegex replaceMatchesInString:work options:0 range:NSMakeRange(0, work.length) withTemplate:@" "];
    }

    if (autoCapitalize) {
        static NSRegularExpression *pronounIRegex = nil;
        static NSRegularExpression *sentenceStartRegex = nil;
        static dispatch_once_t capOnce;
        dispatch_once(&capOnce, ^{
            pronounIRegex = [NSRegularExpression
                regularExpressionWithPattern:@"(?<![\\p{L}\\p{N}_'])i(?=(?:'(?:m|ve|ll|d))?(?![\\p{L}\\p{N}_]))"
                                     options:0
                                       error:nil];
            // Capitalize lowercase letter at start, after newline, or after [.!?] + whitespace,
            // only if the token does not look intentionally camelCased (like iPhone / macOS).
            sentenceStartRegex = [NSRegularExpression
                regularExpressionWithPattern:@"(?:^|(?<=[.!?][ \\t])|(?<=\\n))([a-z])(?=[a-z0-9'’-]*(?![\\p{L}]))"
                                     options:0
                                       error:nil];
        });

        [pronounIRegex replaceMatchesInString:work options:0 range:NSMakeRange(0, work.length) withTemplate:@"I"];

        NSArray<NSTextCheckingResult *> *starts = [sentenceStartRegex matchesInString:work
                                                                              options:0
                                                                                range:NSMakeRange(0, work.length)];
        for (NSTextCheckingResult *m in [starts reverseObjectEnumerator]) {
            NSRange r = [m rangeAtIndex:1];
            if (r.location != NSNotFound) {
                NSString *upper = [[work substringWithRange:r] uppercaseString];
                [work replaceCharactersInRange:r withString:upper];
            }
        }
    }

    NSString *trimmed = [work stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length == 0) return @"";

    if (terminalPunct) {
        unichar lastCh = [trimmed characterAtIndex:trimmed.length - 1];
        BOOL hasTerminal = (lastCh == '.' || lastCh == '?' || lastCh == '!' ||
                            lastCh == ':' || lastCh == ';' || lastCh == '"' || lastCh == ')');
        if (!hasTerminal) {
            NSArray<NSString *> *words = [trimmed componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            NSUInteger wordCount = 0;
            for (NSString *w in words) {
                if (w.length > 0) wordCount++;
            }
            if (wordCount >= 3) {
                static NSRegularExpression *questionLeadRegex = nil;
                static dispatch_once_t qOnce;
                dispatch_once(&qOnce, ^{
                    questionLeadRegex = [NSRegularExpression
                        regularExpressionWithPattern:@"^(?:what|where|when|who|whom|whose|which|why|how|is|are|was|were|do|does|did|can|could|would|will|shall|should|have|has|had|may|might)\\b"
                                             options:NSRegularExpressionCaseInsensitive
                                               error:nil];
                });
                BOOL isQuestion = ([questionLeadRegex rangeOfFirstMatchInString:trimmed
                                                                        options:0
                                                                          range:NSMakeRange(0, trimmed.length)].location != NSNotFound);
                trimmed = [trimmed stringByAppendingString:(isQuestion ? @"?" : @".")];
            }
        }
    }

    return trimmed;
}

@end
