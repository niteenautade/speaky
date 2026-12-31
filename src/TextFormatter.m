#import "TextFormatter.h"

#define TF_UNITS_PATTERN @"zero|one|two|three|four|five|six|seven|eight|nine"
#define TF_TEENS_PATTERN @"ten|eleven|twelve|thirteen|fourteen|fifteen|sixteen|seventeen|eighteen|nineteen"
#define TF_TENS_PATTERN @"twenty|thirty|forty|fifty|sixty|seventy|eighty|ninety"
#define TF_NUMBER_WORD_PATTERN @"(?:" TF_UNITS_PATTERN @"|" TF_TEENS_PATTERN @"|" TF_TENS_PATTERN @"|hundred|thousand)"
#define TF_MONTH_PATTERN @"january|february|march|april|may|june|july|august|september|october|november|december"
#define TF_ORDINAL_DAY_PATTERN @"(?:(?:twenty|thirty)[ \\t-]+(?:first|second|third|fourth|fifth|sixth|seventh|eighth|ninth)|twentieth|thirtieth|first|second|third|fourth|fifth|sixth|seventh|eighth|ninth|tenth|eleventh|twelfth|thirteenth|fourteenth|fifteenth|sixteenth|seventeenth|eighteenth|nineteenth)"
#define TF_CARDINAL_DAY_PATTERN @"(?:twenty[ \\t-]+(?:one|two|three|four|five|six|seven|eight|nine)|thirty[ \\t-]+one|thirty|twenty|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|thirteen|fourteen|fifteen|sixteen|seventeen|eighteen|nineteen)"
#define TF_DAY_PATTERN @"(?:" TF_ORDINAL_DAY_PATTERN @"|" TF_CARDINAL_DAY_PATTERN @")"
#define TF_YEAR_PATTERN @"(?:\\d{4}|" TF_NUMBER_WORD_PATTERN @"(?:[ \\t-]+(?:" TF_NUMBER_WORD_PATTERN @"|and)){0,4})"
#define TF_HOUR_PATTERN @"(?:one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve)"
#define TF_MINUTE_PATTERN @"(?:(?:twenty|thirty|forty|fifty)[ \\t-]+(?:one|two|three|four|five|six|seven|eight|nine)|twenty|thirty|forty|fifty|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|thirteen|fourteen|fifteen|sixteen|seventeen|eighteen|nineteen)"
#define TF_TIME_SUFFIX_PATTERN @"([ap])(?:\\.?m\\.?|[ \\t]+m)(?![\\p{L}])"
#define TF_DIGIT_PATTERN @"zero|one|two|three|four|five|six|seven|eight|nine"
#define TF_NUMBER_PHRASE_PATTERN @"(?:" TF_NUMBER_WORD_PATTERN @")(?:[ \\t-]+(?:(?:and)[ \\t-]+)?" TF_NUMBER_WORD_PATTERN @")*"

static NSInteger TFSpokenNumberValue(NSString *phrase);

static NSString *TFCanonicalMonthName(NSString *word) {
    static NSDictionary<NSString *, NSString *> *months = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        months = @{
            @"january": @"January", @"february": @"February", @"march": @"March",
            @"april": @"April", @"may": @"May", @"june": @"June", @"july": @"July",
            @"august": @"August", @"september": @"September", @"october": @"October",
            @"november": @"November", @"december": @"December",
        };
    });
    return months[word.lowercaseString];
}

static NSInteger TFSpokenDayValue(NSString *phrase) {
    NSString *normalized = [[phrase lowercaseString] stringByReplacingOccurrencesOfString:@"-" withString:@" "];
    NSArray<NSString *> *rawTokens = [normalized componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSMutableArray<NSString *> *tokens = [NSMutableArray array];
    for (NSString *token in rawTokens) {
        if (token.length > 0) [tokens addObject:token];
    }
    if (tokens.count == 0) return -1;
    static NSDictionary<NSString *, NSString *> *ordinals = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        ordinals = @{
            @"first": @"one", @"second": @"two", @"third": @"three", @"fourth": @"four",
            @"fifth": @"five", @"sixth": @"six", @"seventh": @"seven", @"eighth": @"eight",
            @"ninth": @"nine", @"tenth": @"ten", @"eleventh": @"eleven", @"twelfth": @"twelve",
            @"thirteenth": @"thirteen", @"fourteenth": @"fourteen", @"fifteenth": @"fifteen",
            @"sixteenth": @"sixteen", @"seventeenth": @"seventeen", @"eighteenth": @"eighteen",
            @"nineteenth": @"nineteen", @"twentieth": @"twenty", @"thirtieth": @"thirty",
        };
    });
    NSString *last = tokens.lastObject;
    NSString *cardinal = ordinals[last];
    if (cardinal) {
        tokens[tokens.count - 1] = cardinal;
    }
    return TFSpokenNumberValue([tokens componentsJoinedByString:@" "]);
}

static NSInteger TFSpokenYearValue(NSString *phrase) {
    NSString *normalized = [[phrase lowercaseString] stringByReplacingOccurrencesOfString:@"-" withString:@" "];
    NSArray<NSString *> *rawTokens = [normalized componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSMutableArray<NSString *> *tokens = [NSMutableArray array];
    for (NSString *token in rawTokens) {
        if (token.length > 0) [tokens addObject:token];
    }
    if (tokens.count == 0) return -1;

    if (tokens.count == 1) {
        NSString *only = tokens[0];
        NSCharacterSet *nonDigits = [[NSCharacterSet decimalDigitCharacterSet] invertedSet];
        if ([only rangeOfCharacterFromSet:nonDigits].location == NSNotFound) {
            NSInteger value = only.integerValue;
            return (value >= 1000 && value <= 2999) ? value : -1;
        }
    }

    NSInteger direct = TFSpokenNumberValue([tokens componentsJoinedByString:@" "]);
    if (direct >= 1000 && direct <= 2999) return direct;

    if (tokens.count >= 2) {
        NSInteger first = TFSpokenNumberValue(tokens[0]);
        NSString *rest = [[tokens subarrayWithRange:NSMakeRange(1, tokens.count - 1)] componentsJoinedByString:@" "];
        NSInteger second = TFSpokenNumberValue(rest);
        if (first >= 11 && first <= 20 && second >= 10 && second <= 99) {
            NSInteger year = first * 100 + second;
            if (year >= 1000 && year <= 2999) return year;
        }
    }
    return -1;
}

static NSInteger TFSpokenNumberValue(NSString *phrase) {
    NSString *normalized = [[phrase lowercaseString] stringByReplacingOccurrencesOfString:@"-" withString:@" "];
    NSArray<NSString *> *pieces = [normalized componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSMutableArray<NSString *> *tokens = [NSMutableArray array];
    for (NSString *piece in pieces) {
        if (piece.length > 0 && ![piece isEqualToString:@"and"]) {
            [tokens addObject:piece];
        }
    }
    if (tokens.count == 0) return -1;
    if ([tokens containsObject:@"zero"]) {
        return tokens.count == 1 ? 0 : -1;
    }

    NSDictionary<NSString *, NSNumber *> *units = @{
        @"one": @1, @"two": @2, @"three": @3, @"four": @4, @"five": @5,
        @"six": @6, @"seven": @7, @"eight": @8, @"nine": @9,
    };
    NSDictionary<NSString *, NSNumber *> *teens = @{
        @"ten": @10, @"eleven": @11, @"twelve": @12, @"thirteen": @13, @"fourteen": @14,
        @"fifteen": @15, @"sixteen": @16, @"seventeen": @17, @"eighteen": @18, @"nineteen": @19,
    };
    NSDictionary<NSString *, NSNumber *> *tens = @{
        @"twenty": @20, @"thirty": @30, @"forty": @40, @"fifty": @50,
        @"sixty": @60, @"seventy": @70, @"eighty": @80, @"ninety": @90,
    };

    NSInteger total = 0;
    NSInteger current = 0;
    for (NSString *token in tokens) {
        NSNumber *unit = units[token];
        if (unit) {
            if (current % 10 != 0) return -1;
            current += unit.integerValue;
            continue;
        }
        NSNumber *teen = teens[token];
        if (teen) {
            if (current != 0 && current % 100 != 0) return -1;
            current += teen.integerValue;
            continue;
        }
        NSNumber *ten = tens[token];
        if (ten) {
            if (current != 0 && current % 100 != 0) return -1;
            current += ten.integerValue;
            continue;
        }
        if ([token isEqualToString:@"hundred"]) {
            if (current < 1 || current > 9) return -1;
            current *= 100;
            continue;
        }
        if ([token isEqualToString:@"thousand"]) {
            if (current <= 0) return -1;
            total += current * 1000;
            current = 0;
            continue;
        }
        return -1;
    }
    return total + current;
}

static NSString *TFDigitWordsToDigits(NSString *phrase) {
    static NSDictionary<NSString *, NSString *> *digits = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        digits = @{
            @"zero": @"0", @"one": @"1", @"two": @"2", @"three": @"3", @"four": @"4",
            @"five": @"5", @"six": @"6", @"seven": @"7", @"eight": @"8", @"nine": @"9",
        };
    });
    NSArray<NSString *> *pieces = [[phrase lowercaseString] componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSMutableString *out = [NSMutableString string];
    for (NSString *piece in pieces) {
        if (piece.length == 0) continue;
        NSString *digit = digits[piece];
        if (!digit && piece.length == 1 &&
            [piece rangeOfCharacterFromSet:[NSCharacterSet decimalDigitCharacterSet]].location != NSNotFound) {
            digit = piece;
        }
        if (!digit) return nil;
        [out appendString:digit];
    }
    return out.length > 0 ? out : nil;
}

static NSString *TFTimeSuffix(NSString *letter) {
    if (letter.length == 0) return @"";
    unichar c = [[letter lowercaseString] characterAtIndex:0];
    if (c == 'a') return @"AM";
    if (c == 'p') return @"PM";
    return nil;
}

static NSString *TFTimeReplacement(NSInteger hour, NSInteger minute, NSString *suffixLetter) {
    if (hour < 1 || hour > 12) return nil;
    if (minute >= 0 && minute > 59) return nil;
    NSString *suffix = TFTimeSuffix(suffixLetter);
    if (!suffix) return nil;
    NSMutableString *out = [NSMutableString string];
    if (minute >= 0) {
        [out appendFormat:@"%ld:%02ld", (long)hour, (long)minute];
    } else {
        [out appendFormat:@"%ld", (long)hour];
    }
    if (suffix.length > 0) {
        [out appendFormat:@" %@", suffix];
    }
    return out;
}

static NSString *TFSuffixFromMatch(NSTextCheckingResult *match, NSUInteger group, NSString *string) {
    NSRange suffixRange = [match rangeAtIndex:group];
    if (suffixRange.location == NSNotFound) return @"";
    return [string substringWithRange:suffixRange];
}

static BOOL TFMayIsDateContext(NSString *string, NSRange monthRange) {
    NSString *monthText = [string substringWithRange:monthRange];
    if (![[monthText lowercaseString] isEqualToString:@"may"]) return YES;
    if (monthRange.length > 0 &&
        [[NSCharacterSet uppercaseLetterCharacterSet] characterIsMember:[monthText characterAtIndex:0]]) {
        return YES;
    }
    NSUInteger cursor = monthRange.location;
    while (cursor > 0) {
        unichar ch = [string characterAtIndex:cursor - 1];
        if (ch == ' ' || ch == '\t') {
            cursor--;
            continue;
        }
        break;
    }
    if (cursor == 0) return YES;
    unichar previous = [string characterAtIndex:cursor - 1];
    if (previous == '\n' || previous == '.' || previous == '!' || previous == '?') return YES;

    NSUInteger wordEnd = cursor;
    NSUInteger wordStart = wordEnd;
    while (wordStart > 0) {
        unichar ch = [string characterAtIndex:wordStart - 1];
        if ([[NSCharacterSet letterCharacterSet] characterIsMember:ch]) {
            wordStart--;
        } else {
            break;
        }
    }
    NSString *previousWord = [[string substringWithRange:NSMakeRange(wordStart, wordEnd - wordStart)] lowercaseString];
    static NSSet<NSString *> *datePrepositions = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        datePrepositions = [NSSet setWithObjects:@"on", @"in", @"by", @"for", @"from", @"until", @"till",
                                                   @"before", @"after", @"since", @"of", @"this", @"next",
                                                   @"last", @"during", nil];
    });
    return [datePrepositions containsObject:previousWord];
}

static NSString *TFDateReplacement(NSTextCheckingResult *match,
                                   NSString *string,
                                   NSUInteger monthGroup,
                                   NSUInteger dayGroup,
                                   NSUInteger yearGroup,
                                   NSUInteger bodyEndGroup) {
    NSRange monthRange = [match rangeAtIndex:monthGroup];
    NSRange dayRange = [match rangeAtIndex:dayGroup];
    if (monthRange.location == NSNotFound || dayRange.location == NSNotFound) return nil;
    if (!TFMayIsDateContext(string, monthRange)) return nil;
    NSString *month = TFCanonicalMonthName([string substringWithRange:monthRange]);
    NSInteger day = TFSpokenDayValue([string substringWithRange:dayRange]);
    if (!month || day < 1 || day > 31) return nil;

    NSMutableString *out = [NSMutableString stringWithFormat:@"%@ %ld", month, (long)day];
    NSRange yearRange = [match rangeAtIndex:yearGroup];
    if (yearRange.location != NSNotFound) {
        NSInteger year = TFSpokenYearValue([string substringWithRange:yearRange]);
        if (year >= 1000 && year <= 2999) {
            [out appendFormat:@", %ld", (long)year];
        } else {
            NSRange bodyEndRange = [match rangeAtIndex:bodyEndGroup];
            NSUInteger start = NSMaxRange(bodyEndRange);
            NSUInteger end = NSMaxRange(match.range);
            if (end > start) {
                [out appendString:[string substringWithRange:NSMakeRange(start, end - start)]];
            }
        }
    }
    return out;
}

static void TFReplaceMatches(NSMutableString *work,
                             NSRegularExpression *regex,
                             NSString *(^replacementForMatch)(NSTextCheckingResult *match, NSString *string)) {
    NSArray<NSTextCheckingResult *> *matches = [regex matchesInString:work
                                                             options:0
                                                               range:NSMakeRange(0, work.length)];
    for (NSTextCheckingResult *match in [matches reverseObjectEnumerator]) {
        NSString *replacement = replacementForMatch(match, work);
        if (replacement) {
            [work replaceCharactersInRange:match.range withString:replacement];
        }
    }
}

@implementation TextFormatter

+ (NSString *)formatText:(NSString *)text
         spokenCuesPunct:(BOOL)spokenCuesPunct
           terminalPunct:(BOOL)terminalPunct
          autoCapitalize:(BOOL)autoCapitalize {
    return [self formatText:text
            spokenCuesPunct:spokenCuesPunct
              terminalPunct:terminalPunct
             autoCapitalize:autoCapitalize
             smartFormatting:NO];
}

+ (NSString *)formatText:(NSString *)text
         spokenCuesPunct:(BOOL)spokenCuesPunct
           terminalPunct:(BOOL)terminalPunct
          autoCapitalize:(BOOL)autoCapitalize
          smartFormatting:(BOOL)smartFormatting {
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

    if (smartFormatting) {
        static NSRegularExpression *smartNewParaRegex = nil;
        static NSRegularExpression *smartNewLineRegex = nil;
        static NSRegularExpression *bulletRegex = nil;
        static NSRegularExpression *numberedListCueRegex = nil;
        static NSRegularExpression *numberedItemRegex = nil;
        static NSRegularExpression *spaceBeforeNewlineRegex = nil;
        static NSRegularExpression *monthFirstDateRegex = nil;
        static NSRegularExpression *dayOfMonthDateRegex = nil;
        static NSRegularExpression *halfPastRegex = nil;
        static NSRegularExpression *quarterRegex = nil;
        static NSRegularExpression *oclockRegex = nil;
        static NSRegularExpression *timeMinuteRegex = nil;
        static NSRegularExpression *timeHourRegex = nil;
        static NSRegularExpression *numberRegex = nil;
        static dispatch_once_t smartParaOnce;
        dispatch_once(&smartParaOnce, ^{
            smartNewParaRegex = [NSRegularExpression
                regularExpressionWithPattern:@"[ \\t,]*\\b(?:(?:new|next)\\s+paragraph|paragraph\\s+break)\\b[.,!?;:\\s]*"
                                     options:NSRegularExpressionCaseInsensitive
                                       error:nil];
            smartNewLineRegex = [NSRegularExpression
                regularExpressionWithPattern:@"[ \\t,]*\\b(?:new|next)\\s+line\\b[.,!?;:\\s]*"
                                     options:NSRegularExpressionCaseInsensitive
                                       error:nil];
            bulletRegex = [NSRegularExpression
                regularExpressionWithPattern:@"\\bbullet\\s+point\\b[.,:;!?]?[ \\t]*"
                                     options:NSRegularExpressionCaseInsensitive
                                       error:nil];
            numberedListCueRegex = [NSRegularExpression
                regularExpressionWithPattern:@"\\b(?:a\\s+)?numbered\\s+list\\b[:,.;!?]?[ \\t]*"
                                     options:NSRegularExpressionCaseInsensitive
                                       error:nil];
            NSString *itemNumberPattern = [NSString stringWithFormat:@"(\\d{1,3}|(?:%@)(?:[ \\t-]+(?:%@)){0,3})",
                                           TF_NUMBER_WORD_PATTERN, TF_NUMBER_WORD_PATTERN];
            NSString *itemPattern = [NSString stringWithFormat:@"[ \\t,;]*\\bnumber[ \\t]+%@\\b[.,;:!?]?[ \\t]*", itemNumberPattern];
            numberedItemRegex = [NSRegularExpression
                regularExpressionWithPattern:itemPattern
                                     options:NSRegularExpressionCaseInsensitive
                                       error:nil];
            spaceBeforeNewlineRegex = [NSRegularExpression
                regularExpressionWithPattern:@"[ \\t]+\n"
                                     options:0
                                       error:nil];
            NSString *monthFirstPattern = [NSString stringWithFormat:@"\\b(%@)[ \\t]+(%@)(?:[ \\t]+(%@))?\\b",
                                           TF_MONTH_PATTERN, TF_DAY_PATTERN, TF_YEAR_PATTERN];
            monthFirstDateRegex = [NSRegularExpression
                regularExpressionWithPattern:monthFirstPattern
                                     options:NSRegularExpressionCaseInsensitive
                                       error:nil];
            NSString *dayOfMonthPattern = [NSString stringWithFormat:@"\\b(?:the[ \\t]+)?(%@)[ \\t]+of[ \\t]+(%@)(?:[ \\t]+(%@))?\\b",
                                           TF_DAY_PATTERN, TF_MONTH_PATTERN, TF_YEAR_PATTERN];
            dayOfMonthDateRegex = [NSRegularExpression
                regularExpressionWithPattern:dayOfMonthPattern
                                     options:NSRegularExpressionCaseInsensitive
                                       error:nil];
            NSString *halfPastPattern = [NSString stringWithFormat:@"\\bhalf[ \\t]+past[ \\t]+(%@)\\b(?:[ \\t]+%@)?",
                                         TF_HOUR_PATTERN, TF_TIME_SUFFIX_PATTERN];
            halfPastRegex = [NSRegularExpression
                regularExpressionWithPattern:halfPastPattern
                                     options:NSRegularExpressionCaseInsensitive
                                       error:nil];
            NSString *quarterPattern = [NSString stringWithFormat:@"\\bquarter[ \\t]+(past|to)[ \\t]+(%@)\\b(?:[ \\t]+%@)?",
                                        TF_HOUR_PATTERN, TF_TIME_SUFFIX_PATTERN];
            quarterRegex = [NSRegularExpression
                regularExpressionWithPattern:quarterPattern
                                     options:NSRegularExpressionCaseInsensitive
                                       error:nil];
            NSString *oclockPattern = [NSString stringWithFormat:@"\\b(%@)[ \\t]+o['’]?clock\\b(?:[ \\t]+%@)?",
                                       TF_HOUR_PATTERN, TF_TIME_SUFFIX_PATTERN];
            oclockRegex = [NSRegularExpression
                regularExpressionWithPattern:oclockPattern
                                     options:NSRegularExpressionCaseInsensitive
                                       error:nil];
            NSString *timeMinutePattern = [NSString stringWithFormat:@"\\b(%@)[ \\t]+(%@)[ \\t]+%@",
                                           TF_HOUR_PATTERN, TF_MINUTE_PATTERN, TF_TIME_SUFFIX_PATTERN];
            timeMinuteRegex = [NSRegularExpression
                regularExpressionWithPattern:timeMinutePattern
                                     options:NSRegularExpressionCaseInsensitive
                                       error:nil];
            NSString *timeHourPattern = [NSString stringWithFormat:@"\\b(%@)[ \\t]+%@",
                                         TF_HOUR_PATTERN, TF_TIME_SUFFIX_PATTERN];
            timeHourRegex = [NSRegularExpression
                regularExpressionWithPattern:timeHourPattern
                                     options:NSRegularExpressionCaseInsensitive
                                       error:nil];
            NSString *numberPattern = [NSString stringWithFormat:
                @"\\b(%@)(?:[ \\t]+point[ \\t]+((?:%@|[0-9])(?:[ \\t]+(?:%@|[0-9]))*))?(?:[ \\t]*(percent|per[ \\t]+cent))?\\b",
                TF_NUMBER_PHRASE_PATTERN, TF_DIGIT_PATTERN, TF_DIGIT_PATTERN];
            numberRegex = [NSRegularExpression
                regularExpressionWithPattern:numberPattern
                                     options:NSRegularExpressionCaseInsensitive
                                       error:nil];
        });
        [smartNewParaRegex replaceMatchesInString:work options:0 range:NSMakeRange(0, work.length) withTemplate:@"\n\n"];
        [smartNewLineRegex replaceMatchesInString:work options:0 range:NSMakeRange(0, work.length) withTemplate:@"\n"];
        [bulletRegex replaceMatchesInString:work options:0 range:NSMakeRange(0, work.length) withTemplate:@"\n• "];

        if ([numberedListCueRegex firstMatchInString:work
                                            options:0
                                              range:NSMakeRange(0, work.length)] != nil) {
            __block BOOL convertedAny = NO;
            TFReplaceMatches(work, numberedItemRegex, ^NSString *(NSTextCheckingResult *match, NSString *string) {
                NSRange numberRange = [match rangeAtIndex:1];
                if (numberRange.location == NSNotFound) return nil;
                NSString *numberText = [[string substringWithRange:numberRange] lowercaseString];
                NSCharacterSet *digits = [NSCharacterSet decimalDigitCharacterSet];
                NSInteger value = -1;
                if ([numberText rangeOfCharacterFromSet:digits].location != NSNotFound &&
                    [numberText rangeOfCharacterFromSet:[digits invertedSet]].location == NSNotFound) {
                    value = numberText.integerValue;
                } else {
                    value = TFSpokenNumberValue(numberText);
                }
                if (value <= 0) return nil;
                convertedAny = YES;
                return [NSString stringWithFormat:@"\n%ld. ", (long)value];
            });
            if (convertedAny) {
                [numberedListCueRegex replaceMatchesInString:work
                                                     options:0
                                                       range:NSMakeRange(0, work.length)
                                                withTemplate:@""];
            }
        }
        [spaceBeforeNewlineRegex replaceMatchesInString:work options:0 range:NSMakeRange(0, work.length) withTemplate:@"\n"];
        TFReplaceMatches(work, dayOfMonthDateRegex, ^NSString *(NSTextCheckingResult *match, NSString *string) {
            return TFDateReplacement(match, string, 2, 1, 3, 2);
        });
        TFReplaceMatches(work, monthFirstDateRegex, ^NSString *(NSTextCheckingResult *match, NSString *string) {
            return TFDateReplacement(match, string, 1, 2, 3, 2);
        });
        TFReplaceMatches(work, halfPastRegex, ^NSString *(NSTextCheckingResult *match, NSString *string) {
            NSRange hourRange = [match rangeAtIndex:1];
            if (hourRange.location == NSNotFound) return nil;
            NSInteger hour = TFSpokenNumberValue([[string substringWithRange:hourRange] lowercaseString]);
            return TFTimeReplacement(hour, 30, TFSuffixFromMatch(match, 2, string));
        });
        TFReplaceMatches(work, quarterRegex, ^NSString *(NSTextCheckingResult *match, NSString *string) {
            NSRange directionRange = [match rangeAtIndex:1];
            NSRange hourRange = [match rangeAtIndex:2];
            if (directionRange.location == NSNotFound || hourRange.location == NSNotFound) return nil;
            NSString *direction = [[string substringWithRange:directionRange] lowercaseString];
            NSInteger hour = TFSpokenNumberValue([[string substringWithRange:hourRange] lowercaseString]);
            if ([direction isEqualToString:@"to"]) {
                hour = (hour == 1) ? 12 : hour - 1;
                return TFTimeReplacement(hour, 45, TFSuffixFromMatch(match, 3, string));
            }
            return TFTimeReplacement(hour, 15, TFSuffixFromMatch(match, 3, string));
        });
        TFReplaceMatches(work, oclockRegex, ^NSString *(NSTextCheckingResult *match, NSString *string) {
            NSRange hourRange = [match rangeAtIndex:1];
            if (hourRange.location == NSNotFound) return nil;
            NSInteger hour = TFSpokenNumberValue([[string substringWithRange:hourRange] lowercaseString]);
            return TFTimeReplacement(hour, 0, TFSuffixFromMatch(match, 2, string));
        });
        TFReplaceMatches(work, timeMinuteRegex, ^NSString *(NSTextCheckingResult *match, NSString *string) {
            NSRange hourRange = [match rangeAtIndex:1];
            NSRange minuteRange = [match rangeAtIndex:2];
            if (hourRange.location == NSNotFound || minuteRange.location == NSNotFound) return nil;
            NSInteger hour = TFSpokenNumberValue([[string substringWithRange:hourRange] lowercaseString]);
            NSInteger minute = TFSpokenNumberValue([[string substringWithRange:minuteRange] lowercaseString]);
            return TFTimeReplacement(hour, minute, TFSuffixFromMatch(match, 3, string));
        });
        TFReplaceMatches(work, timeHourRegex, ^NSString *(NSTextCheckingResult *match, NSString *string) {
            NSRange hourRange = [match rangeAtIndex:1];
            if (hourRange.location == NSNotFound) return nil;
            NSInteger hour = TFSpokenNumberValue([[string substringWithRange:hourRange] lowercaseString]);
            return TFTimeReplacement(hour, -1, TFSuffixFromMatch(match, 2, string));
        });
        TFReplaceMatches(work, numberRegex, ^NSString *(NSTextCheckingResult *match, NSString *string) {
            NSRange integerRange = [match rangeAtIndex:1];
            if (integerRange.location == NSNotFound) return nil;
            NSString *integerText = [[string substringWithRange:integerRange] lowercaseString];
            NSRange decimalRange = [match rangeAtIndex:2];
            NSRange percentRange = [match rangeAtIndex:3];
            BOOL hasDecimal = (decimalRange.location != NSNotFound);
            BOOL hasPercent = (percentRange.location != NSNotFound);
            NSInteger value = TFSpokenNumberValue(integerText);
            if (value < 0) return nil;
            if (!hasDecimal && !hasPercent && [integerText isEqualToString:@"one"]) {
                return nil;
            }
            NSMutableString *out = [NSMutableString stringWithFormat:@"%ld", (long)value];
            if (hasDecimal) {
                NSString *digits = TFDigitWordsToDigits([string substringWithRange:decimalRange]);
                if (digits.length == 0) return nil;
                [out appendFormat:@".%@", digits];
            }
            if (hasPercent) {
                [out appendString:@"%"];
            }
            return out;
        });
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
                regularExpressionWithPattern:@"(?:^|(?<=[.!?][ \\t])|(?<=\\n))(?:[•*\\-][ \\t]+|\\d{1,3}\\.[ \\t]+)?([a-z])(?=[a-z0-9'’-]*(?![\\p{L}]))"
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
