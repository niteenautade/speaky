#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface TranscriptWord : NSObject
@property (nonatomic, copy, readonly) NSString *text;
@property (nonatomic, assign, readonly) double start;
@property (nonatomic, assign, readonly) double end;
@property (nonatomic, assign, readonly) BOOL join;

- (instancetype)initWithText:(NSString *)text start:(double)start end:(double)end join:(BOOL)join;
@end

@interface TranscriptAccumulator : NSObject

@property (nonatomic, copy, readonly) NSString *committedText;
@property (nonatomic, copy, readonly) NSString *previewText;

- (void)reset;
- (BOOL)applyEventsJSON:(NSString *)jsonString error:(NSError * _Nullable * _Nullable)error;
+ (NSString *)joinWords:(NSArray<TranscriptWord *> *)words;

@end

NS_ASSUME_NONNULL_END
