#import "SelfCorrectionDetector.h"

typedef NS_ENUM(NSInteger, SlotCategory) {
    SlotCategoryNone = 0,
    SlotCategoryNumberOrTime,
    SlotCategoryWeekday,
    SlotCategoryMonth,
    SlotCategoryProperNoun,
};

static NSString *TrimmedClean(NSString *s) {
    return [s stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

static NSString *LowerWordOnly(NSString *token) {
    NSString *trimmed = [token stringByTrimmingCharactersInSet:[NSCharacterSet punctuationCharacterSet]];
    return trimmed.lowercaseString ?: @"";
}

static SlotCategory CategoryForToken(NSString *token, BOOL isSentenceStart) {
    NSString *raw = [token stringByTrimmingCharactersInSet:[NSCharacterSet punctuationCharacterSet]];
    if (raw.length == 0) return SlotCategoryNone;
    NSString *low = raw.lowercaseString;

    static NSSet<NSString *> *days = nil;
    static NSSet<NSString *> *months = nil;
    static NSSet<NSString *> *numWords = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        days = [NSSet setWithObjects:@"monday", @"tuesday", @"wednesday", @"thursday", @"friday", @"saturday", @"sunday", nil];
        months = [NSSet setWithObjects:@"january", @"february", @"march", @"april", @"may", @"june",
                                       @"july", @"august", @"september", @"october", @"november", @"december", nil];
        numWords = [NSSet setWithObjects:@"zero", @"one", @"two", @"three", @"four", @"five", @"six", @"seven",
                                         @"eight", @"nine", @"ten", @"eleven", @"twelve", @"thirteen", @"fourteen",
                                         @"fifteen", @"sixteen", @"seventeen", @"eighteen", @"nineteen", @"twenty",
                                         @"thirty", @"forty", @"fifty", @"sixty", @"seventy", @"eighty", @"ninety",
                                         @"hundred", @"thousand", @"million", nil];
    });

    if ([days containsObject:low]) return SlotCategoryWeekday;
    if ([months containsObject:low]) return SlotCategoryMonth;
    if ([numWords containsObject:low]) return SlotCategoryNumberOrTime;

    NSRange digitRange = [raw rangeOfCharacterFromSet:[NSCharacterSet decimalDigitCharacterSet]];
    if (digitRange.location != NSNotFound) {
        return SlotCategoryNumberOrTime;
    }

    if (!isSentenceStart && raw.length >= 2) {
        unichar c0 = [raw characterAtIndex:0];
        if ([[NSCharacterSet uppercaseLetterCharacterSet] characterIsMember:c0]) {
            return SlotCategoryProperNoun;
        }
    }
    return SlotCategoryNone;
}

static NSArray<NSTextCheckingResult *> *WordTokenMatches(NSString *s) {
    static NSRegularExpression *tokRe = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        tokRe = [NSRegularExpression regularExpressionWithPattern:@"\\S+" options:0 error:nil];
    });
    return [tokRe matchesInString:s options:0 range:NSMakeRange(0, s.length)];
}

static BOOL IsSubstantiveAnchorWord(NSString *word) {
    if (word.length < 3) return NO;
    static NSSet<NSString *> *stop = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        stop = [NSSet setWithObjects:@"the", @"and", @"for", @"that", @"this", @"with", @"from",
                                     @"you", @"your", @"are", @"was", @"were", @"will", @"can",
                                     @"let", @"lets", @"let's", @"have", @"has", @"had", @"but",
                                     @"not", @"just", @"now", @"too", @"very", @"out", nil];
    });
    return ![stop containsObject:word];
}

static BOOL SentenceHasNegation(NSString *sentence) {
    static NSRegularExpression *negRe = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        negRe = [NSRegularExpression regularExpressionWithPattern:@"\\b(?:not|never|no|none|nothing|don't|didn't|doesn't|won't|wouldn't|can't|couldn't|shouldn't|isn't|aren't|wasn't|weren't)\\b"
                                                          options:NSRegularExpressionCaseInsensitive
                                                            error:nil];
    });
    return [negRe rangeOfFirstMatchInString:sentence options:0 range:NSMakeRange(0, sentence.length)].location != NSNotFound;
}

static BOOL SentencesShareCorrectionSignal(NSString *prevSentence, NSString *nextBody) {
    NSArray<NSTextCheckingResult *> *pToks = WordTokenMatches(prevSentence);
    NSArray<NSTextCheckingResult *> *sToks = WordTokenMatches(nextBody);
    if (pToks.count == 0 || sToks.count == 0) return NO;

    for (NSUInteger si = 0; si < sToks.count; si++) {
        NSString *swRaw = [nextBody substringWithRange:sToks[si].range];
        NSString *swLow = LowerWordOnly(swRaw);
        SlotCategory sCat = CategoryForToken(swRaw, si == 0);
        for (NSUInteger pi = 0; pi < pToks.count; pi++) {
            NSString *pwRaw = [prevSentence substringWithRange:pToks[pi].range];
            NSString *pwLow = LowerWordOnly(pwRaw);
            if (IsSubstantiveAnchorWord(swLow) && [pwLow isEqualToString:swLow]) {
                return YES;
            }
            if (sCat != SlotCategoryNone && CategoryForToken(pwRaw, pi == 0) == sCat) {
                return YES;
            }
        }
    }

    static NSRegularExpression *trailingInsteadRe = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        trailingInsteadRe = [NSRegularExpression regularExpressionWithPattern:@"\\binstead[.,!?\\s]*$"
                                                                        options:NSRegularExpressionCaseInsensitive
                                                                          error:nil];
    });
    BOOL endsWithInstead = [trailingInsteadRe rangeOfFirstMatchInString:nextBody options:0 range:NSMakeRange(0, nextBody.length)].location != NSNotFound;
    return endsWithInstead && !SentenceHasNegation(prevSentence);
}

static NSString *StripTrailingInstead(NSString *s) {
    static NSRegularExpression *stripRe = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        stripRe = [NSRegularExpression regularExpressionWithPattern:@"[ \\t]+\\binstead\\b(?=[.,!?\\s]*$)"
                                                            options:NSRegularExpressionCaseInsensitive
                                                              error:nil];
    });
    return [stripRe stringByReplacingMatchesInString:s options:0 range:NSMakeRange(0, s.length) withTemplate:@""];
}

static NSUInteger ClauseRewindLocation(NSString *prefix) {
    // Find the start of the immediately preceding clause/sentence before a reset cue.
    // If prefix ends right after sentence punctuation (e.g. "First. Second. "), skip past "Second. " back to "First. ".
    NSString *trimmed = [prefix stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    if (trimmed.length == 0) return 0;

    NSUInteger searchEnd = trimmed.length;
    unichar tail = [trimmed characterAtIndex:trimmed.length - 1];
    if (tail == '.' || tail == '?' || tail == '!' || tail == ',' || tail == ';' || tail == '\n') {
        searchEnd--;
        while (searchEnd > 0) {
            unichar ch = [trimmed characterAtIndex:searchEnd - 1];
            if (ch == ' ' || ch == '\t' || ch == '.' || ch == '?' || ch == '!') {
                searchEnd--;
            } else {
                break;
            }
        }
    }

    for (NSInteger i = (NSInteger)searchEnd - 1; i >= 0; i--) {
        unichar ch = [prefix characterAtIndex:(NSUInteger)i];
        if (ch == '.' || ch == '?' || ch == '!' || ch == '\n' || ch == ';') {
            NSUInteger pos = (NSUInteger)i + 1;
            while (pos < prefix.length && [[NSCharacterSet whitespaceCharacterSet] characterIsMember:[prefix characterAtIndex:pos]]) {
                pos++;
            }
            return pos;
        }
    }
    return 0;
}

static BOOL ShouldPreserveCapitalStart(NSString *keptPrefix, NSString *originalTrimPointPrefix) {
    if (keptPrefix.length == 0) return YES;
    NSString *t = [keptPrefix stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    if (t.length == 0) return YES;
    unichar last = [t characterAtIndex:t.length - 1];
    return (last == '.' || last == '?' || last == '!' || last == '\n');
}

@implementation SelfCorrectionDetector

+ (NSString *)applySelfCorrectionsToText:(NSString *)text {
    if (text.length == 0) return @"";

    static NSRegularExpression *resetCueRegex = nil;
    static NSRegularExpression *strongReplaceRegex = nil;
    static NSRegularExpression *softReplaceRegex = nil;
    static NSRegularExpression *multiSpaceRegex = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        resetCueRegex = [NSRegularExpression
            regularExpressionWithPattern:@"(?:^|[,;.!?\\s]+)\\b(?:oh\\s+wait\\s+no\\s+)?(?:scratch\\s+that|never\\s*mind|forget\\s+that|ignore\\s+that|cancel\\s+that|delete\\s+that|undo\\s+that)\\b[,;:\\s]*"
                                 options:NSRegularExpressionCaseInsensitive
                                   error:nil];
        strongReplaceRegex = [NSRegularExpression
            regularExpressionWithPattern:@"[.!?,;\\s]+\\b(?:(?:oh\\s+)?wait\\s+no|actually\\s+no|sorry\\s+no|(?:actually\\s+|no[,\\s]+)?make\\s+that|(?:actually\\s+|no[,\\s]+)?make\\s+it|sorry[,\\s]+i\\s+meant(?:\\s+to\\s+say)?|i\\s+meant\\s+to\\s+say|correction\\s*:)\\b[,;:\\s]*"
                                 options:NSRegularExpressionCaseInsensitive
                                   error:nil];
        // Soft cues MUST follow a comma or mid-sentence delimiter (never document start) to avoid false positives.
        softReplaceRegex = [NSRegularExpression
            regularExpressionWithPattern:@",\\s*\\b(?:i\\s+mean|sorry|actually|rather)\\b[,:\\s]+"
                                 options:NSRegularExpressionCaseInsensitive
                                   error:nil];
        multiSpaceRegex = [NSRegularExpression
            regularExpressionWithPattern:@"[ \\t]{2,}"
                                 options:0
                                   error:nil];
    });

    static NSRegularExpression *sentenceSoftRegex = nil;
    static dispatch_once_t sentOnce;
    dispatch_once(&sentOnce, ^{
        sentenceSoftRegex = [NSRegularExpression
            regularExpressionWithPattern:@"[.!?\\n][ \\t]*\\b(?:actually|sorry|wait|i\\s+mean|rather)\\b\\s*,\\s*"
                                 options:NSRegularExpressionCaseInsensitive
                                   error:nil];
    });

    NSMutableString *work = [text mutableCopy];

    for (NSUInteger pass = 0; pass < 8; pass++) {
        // 1. Handle explicit clause/sentence reset cues first ("scratch that", "never mind", etc.).
        NSTextCheckingResult *resetMatch = [resetCueRegex firstMatchInString:work
                                                                     options:0
                                                                       range:NSMakeRange(0, work.length)];
        if (resetMatch) {
            NSString *prefix = [work substringToIndex:resetMatch.range.location];
            NSString *suffix = [work substringFromIndex:NSMaxRange(resetMatch.range)];
            NSUInteger rewindPos = ClauseRewindLocation(prefix);
            NSString *keptPrefix = [prefix substringToIndex:rewindPos];
            NSString *cleanedSuffix = TrimmedClean(suffix);

            if (ShouldPreserveCapitalStart(keptPrefix, prefix) && cleanedSuffix.length > 0) {
                unichar c0 = [cleanedSuffix characterAtIndex:0];
                if ([[NSCharacterSet lowercaseLetterCharacterSet] characterIsMember:c0]) {
                    cleanedSuffix = [[[cleanedSuffix substringToIndex:1] uppercaseString]
                                     stringByAppendingString:[cleanedSuffix substringFromIndex:1]];
                }
            }

            NSMutableString *next = [NSMutableString stringWithString:keptPrefix];
            if (keptPrefix.length > 0 && cleanedSuffix.length > 0 &&
                ![[NSCharacterSet whitespaceAndNewlineCharacterSet] characterIsMember:[keptPrefix characterAtIndex:keptPrefix.length - 1]]) {
                [next appendString:@" "];
            }
            [next appendString:cleanedSuffix];
            work = next;
            continue;
        }

        // 2. Look for earliest strong or qualified soft replacement cue.
        NSTextCheckingResult *strongMatch = [strongReplaceRegex firstMatchInString:work
                                                                           options:0
                                                                             range:NSMakeRange(0, work.length)];
        NSArray<NSTextCheckingResult *> *softMatches = [softReplaceRegex matchesInString:work
                                                                                 options:0
                                                                                   range:NSMakeRange(0, work.length)];

        // Pick earliest valid replacement candidate.
        NSTextCheckingResult *chosenCue = strongMatch;
        BOOL isStrong = (strongMatch != nil);

        for (NSTextCheckingResult *sm in softMatches) {
            if (chosenCue && sm.range.location >= chosenCue.range.location) {
                break;
            }
            // Validate soft cue against prefix/suffix anchors or semantic slot matching.
            NSString *pfx = [work substringToIndex:sm.range.location];
            NSString *sfx = [work substringFromIndex:NSMaxRange(sm.range)];
            NSArray<NSTextCheckingResult *> *pToks = WordTokenMatches(pfx);
            NSArray<NSTextCheckingResult *> *sToks = WordTokenMatches(sfx);
            if (pToks.count == 0 || sToks.count == 0) continue;

            NSString *firstSufWord = LowerWordOnly([sfx substringWithRange:sToks[0].range]);
            SlotCategory sufCat = CategoryForToken([sfx substringWithRange:sToks[0].range], NO);

            BOOL anchored = NO;
            NSUInteger minCheck = (pToks.count > 6) ? (pToks.count - 6) : 0;
            for (NSInteger i = (NSInteger)pToks.count - 1; i >= (NSInteger)minCheck; i--) {
                NSString *pw = [pfx substringWithRange:pToks[(NSUInteger)i].range];
                if (firstSufWord.length >= 2 && [LowerWordOnly(pw) isEqualToString:firstSufWord]) {
                    anchored = YES;
                    break;
                }
                if (sufCat != SlotCategoryNone && CategoryForToken(pw, i == 0) == sufCat) {
                    anchored = YES;
                    break;
                }
                // Check repeated noun tail within 1..3 tokens (e.g. "three boxes, sorry, four boxes")
                if (sToks.count >= 2 && pToks.count >= 2) {
                    NSString *lastSufNoun = LowerWordOnly([sfx substringWithRange:sToks[1].range]);
                    if (lastSufNoun.length >= 3 && [LowerWordOnly(pw) isEqualToString:lastSufNoun]) {
                        anchored = YES;
                        break;
                    }
                }
            }
            if (anchored) {
                chosenCue = sm;
                isStrong = NO;
                break;
            }
        }

        if (!chosenCue) {
            // 2b. Check sentence-boundary spoken corrections like "Meet at 5pm tomorrow. Actually, let's meet up at 7 pm instead."
            NSArray<NSTextCheckingResult *> *sentMatches = [sentenceSoftRegex matchesInString:work
                                                                                      options:0
                                                                                        range:NSMakeRange(0, work.length)];
            BOOL replacedSentence = NO;
            for (NSTextCheckingResult *sm in sentMatches) {
                NSString *prefixWithTerm = [work substringToIndex:(sm.range.location + 1)];
                NSString *suffix = TrimmedClean([work substringFromIndex:NSMaxRange(sm.range)]);
                if (suffix.length == 0) continue;

                NSUInteger rewindPos = ClauseRewindLocation(prefixWithTerm);
                NSString *keptPrefix = [prefixWithTerm substringToIndex:rewindPos];
                NSString *prevSentence = TrimmedClean([prefixWithTerm substringFromIndex:rewindPos]);
                if (prevSentence.length == 0) continue;

                if (SentencesShareCorrectionSignal(prevSentence, suffix)) {
                    NSString *cleanedSuffix = StripTrailingInstead(suffix);
                    if (ShouldPreserveCapitalStart(keptPrefix, prefixWithTerm) && cleanedSuffix.length > 0) {
                        unichar c0 = [cleanedSuffix characterAtIndex:0];
                        if ([[NSCharacterSet lowercaseLetterCharacterSet] characterIsMember:c0]) {
                            cleanedSuffix = [[[cleanedSuffix substringToIndex:1] uppercaseString]
                                             stringByAppendingString:[cleanedSuffix substringFromIndex:1]];
                        }
                    }
                    NSMutableString *next = [NSMutableString stringWithString:keptPrefix];
                    if (keptPrefix.length > 0 && cleanedSuffix.length > 0 &&
                        ![[NSCharacterSet whitespaceAndNewlineCharacterSet] characterIsMember:[keptPrefix characterAtIndex:keptPrefix.length - 1]]) {
                        [next appendString:@" "];
                    }
                    [next appendString:cleanedSuffix];
                    work = next;
                    replacedSentence = YES;
                    break;
                }
            }
            if (replacedSentence) {
                continue;
            }
            break;
        }

        NSString *prefix = [work substringToIndex:chosenCue.range.location];
        NSString *suffix = [work substringFromIndex:NSMaxRange(chosenCue.range)];
        NSArray<NSTextCheckingResult *> *pToks = WordTokenMatches(prefix);
        NSArray<NSTextCheckingResult *> *sToks = WordTokenMatches(suffix);
        if (pToks.count == 0) break;

        if (sToks.count == 0) {
            // Trailing correction cue with no replacement yet; if strong, rewind clause.
            if (!isStrong) break;
            NSUInteger rewindPos = ClauseRewindLocation(prefix);
            work = [[prefix substringToIndex:rewindPos] mutableCopy];
            continue;
        }

        NSString *firstSufRaw = [suffix substringWithRange:sToks[0].range];
        NSString *firstSufLow = LowerWordOnly(firstSufRaw);
        SlotCategory firstSufCat = CategoryForToken(firstSufRaw, NO);

        // Determine where to cut inside `prefix` before inserting `suffix`.
        NSInteger cutTokenIndex = -1;
        NSUInteger lookbackStart = (pToks.count > 7) ? (pToks.count - 7) : 0;

        // 2a. Prefer repeated anchor word (e.g. "to John ... to Sarah", "at 3pm ... at 4pm").
        for (NSInteger i = (NSInteger)pToks.count - 1; i >= (NSInteger)lookbackStart; i--) {
            NSString *pw = [prefix substringWithRange:pToks[(NSUInteger)i].range];
            if (firstSufLow.length >= 2 && [LowerWordOnly(pw) isEqualToString:firstSufLow]) {
                cutTokenIndex = i;
                break;
            }
        }

        // 2b. Otherwise match semantic slot category (time/number/weekday/month/proper name).
        if (cutTokenIndex < 0 && firstSufCat != SlotCategoryNone) {
            for (NSInteger i = (NSInteger)pToks.count - 1; i >= (NSInteger)lookbackStart; i--) {
                NSString *pw = [prefix substringWithRange:pToks[(NSUInteger)i].range];
                if (CategoryForToken(pw, i == 0) == firstSufCat) {
                    cutTokenIndex = i;
                    break;
                }
            }
        }

        // 2c. Otherwise check repeated trailing noun for multi-word phrase replacement (e.g. "five apples ... six apples").
        if (cutTokenIndex < 0 && sToks.count >= 2 && pToks.count >= 2) {
            NSString *sNoun = LowerWordOnly([suffix substringWithRange:sToks[1].range]);
            NSString *lastPrev = LowerWordOnly([prefix substringWithRange:pToks.lastObject.range]);
            if (sNoun.length >= 3 && [lastPrev isEqualToString:sNoun]) {
                cutTokenIndex = (NSInteger)pToks.count - 2;
            }
        }

        // 2d. Fallback for strong cues: replace trailing slot(s) or full clause if suffix is a full clause.
        NSUInteger cutLocation = NSNotFound;
        if (cutTokenIndex >= 0) {
            cutLocation = pToks[(NSUInteger)cutTokenIndex].range.location;
        } else if (isStrong) {
            // Find clause start boundary so we never cross prior sentence punctuation.
            NSUInteger clauseStart = ClauseRewindLocation(prefix);
            if (sToks.count >= 4) {
                cutLocation = clauseStart;
            } else {
                NSUInteger dropWords = MIN(sToks.count, MIN((NSUInteger)2, pToks.count));
                NSUInteger fallbackIdx = pToks.count - dropWords;
                cutLocation = MAX(clauseStart, pToks[fallbackIdx].range.location);
            }
        } else {
            break;
        }

        NSString *keptPrefix = [prefix substringToIndex:cutLocation];
        NSString *trimmedSuffix = TrimmedClean(suffix);
        if (ShouldPreserveCapitalStart(keptPrefix, prefix) && trimmedSuffix.length > 0) {
            unichar c0 = [trimmedSuffix characterAtIndex:0];
            if ([[NSCharacterSet lowercaseLetterCharacterSet] characterIsMember:c0]) {
                trimmedSuffix = [[[trimmedSuffix substringToIndex:1] uppercaseString]
                                 stringByAppendingString:[trimmedSuffix substringFromIndex:1]];
            }
        }

        NSMutableString *next = [NSMutableString stringWithString:keptPrefix];
        if (keptPrefix.length > 0 && trimmedSuffix.length > 0 &&
            ![[NSCharacterSet whitespaceAndNewlineCharacterSet] characterIsMember:[keptPrefix characterAtIndex:keptPrefix.length - 1]]) {
            [next appendString:@" "];
        }
        [next appendString:trimmedSuffix];
        work = next;
    }

    [multiSpaceRegex replaceMatchesInString:work options:0 range:NSMakeRange(0, work.length) withTemplate:@" "];
    return TrimmedClean(work);
}

@end
