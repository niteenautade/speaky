#import "TranscriptParser.h"

@implementation TranscriptWord

- (instancetype)initWithText:(NSString *)text start:(double)start end:(double)end join:(BOOL)join {
    self = [super init];
    if (self) {
        _text = [text copy];
        _start = start;
        _end = end;
        _join = join;
    }
    return self;
}

@end

@implementation TranscriptAccumulator {
    NSMutableArray<TranscriptWord *> *_committedWords;
    NSArray<TranscriptWord *> *_openWords;
    NSArray<TranscriptWord *> *_tailWords;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _committedWords = [NSMutableArray array];
        _openWords = @[];
        _tailWords = @[];
    }
    return self;
}

- (void)reset {
    [_committedWords removeAllObjects];
    _openWords = @[];
    _tailWords = @[];
}

- (BOOL)applyEventsJSON:(NSString *)jsonString error:(NSError **)error {
    if (jsonString.length == 0) {
        return YES;
    }
    NSData *data = [jsonString dataUsingEncoding:NSUTF8StringEncoding];
    if (!data) {
        return YES;
    }
    id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:error];
    if (![obj isKindOfClass:[NSArray class]]) {
        return NO;
    }

    for (id item in (NSArray *)obj) {
        if (![item isKindOfClass:[NSDictionary class]]) continue;
        NSDictionary *event = (NSDictionary *)item;
        NSString *type = event[@"type"];
        if (![type isKindOfClass:[NSString class]]) continue;

        if ([type isEqualToString:@"commit"]) {
            [_committedWords addObjectsFromArray:[self parseWords:event[@"words"]]];
            _openWords = @[];
            _tailWords = @[];
        } else if ([type isEqualToString:@"replace"]) {
            [_committedWords setArray:[self parseWords:event[@"words"]]];
            _openWords = @[];
            _tailWords = @[];
        } else if ([type isEqualToString:@"partial"]) {
            _openWords = [self parseWords:event[@"open"]];
            _tailWords = [self parseWords:event[@"tail"]];
        }
    }
    return YES;
}

- (NSString *)committedText {
    return [TranscriptAccumulator joinWords:_committedWords];
}

- (NSString *)previewText {
    NSMutableArray<TranscriptWord *> *all = [NSMutableArray arrayWithCapacity:_committedWords.count + _openWords.count + _tailWords.count];
    [all addObjectsFromArray:_committedWords];
    [all addObjectsFromArray:_openWords];
    [all addObjectsFromArray:_tailWords];
    return [TranscriptAccumulator joinWords:all];
}

+ (NSString *)joinWords:(NSArray<TranscriptWord *> *)words {
    NSMutableString *out = [NSMutableString string];
    for (TranscriptWord *w in words) {
        if (w.text.length == 0) continue;
        if (!w.join && out.length > 0 && ![out hasSuffix:@"\n"] && ![out hasSuffix:@" "]) {
            [out appendString:@" "];
        }
        [out appendString:w.text];
    }
    return [out stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

- (NSArray<TranscriptWord *> *)parseWords:(id)raw {
    if (![raw isKindOfClass:[NSArray class]]) return @[];
    NSMutableArray<TranscriptWord *> *result = [NSMutableArray array];
    for (id elem in (NSArray *)raw) {
        if (![elem isKindOfClass:[NSDictionary class]]) continue;
        NSDictionary *dict = (NSDictionary *)elem;
        NSString *text = dict[@"text"];
        if (![text isKindOfClass:[NSString class]]) continue;
        double start = [dict[@"start"] isKindOfClass:[NSNumber class]] ? [dict[@"start"] doubleValue] : 0.0;
        double end = [dict[@"end"] isKindOfClass:[NSNumber class]] ? [dict[@"end"] doubleValue] : 0.0;
        BOOL join = [dict[@"join"] isKindOfClass:[NSNumber class]] ? [dict[@"join"] boolValue] : NO;
        [result addObject:[[TranscriptWord alloc] initWithText:text start:start end:end join:join]];
    }
    return result;
}

@end
