#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface DictionaryEntry : NSObject

@property (nonatomic, copy, readonly) NSString *spokenPattern;
@property (nonatomic, copy, readonly) NSString *replacement;

- (instancetype)initWithSpokenPattern:(NSString *)spokenPattern replacement:(NSString *)replacement;
- (NSDictionary<NSString *, NSString *> *)toDictionary;
+ (nullable instancetype)fromDictionary:(NSDictionary *)dict;

@end

@interface WordDictionary : NSObject

+ (NSString *)contextBiasTextFromEntries:(NSArray<DictionaryEntry *> *)entries;
+ (NSString *)applyEntries:(NSArray<DictionaryEntry *> *)entries toText:(NSString *)text;
+ (NSString *)applyEntries:(NSArray<DictionaryEntry *> *)entries
                    toText:(NSString *)text
         fuzzyNameMatching:(BOOL)fuzzyNameMatching;

@end

NS_ASSUME_NONNULL_END
