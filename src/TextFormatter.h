#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface TextFormatter : NSObject

+ (NSString *)formatText:(NSString *)text
         spokenCuesPunct:(BOOL)spokenCuesPunct
         terminalPunct:(BOOL)terminalPunct
         autoCapitalize:(BOOL)autoCapitalize;

+ (NSString *)formatText:(NSString *)text
         spokenCuesPunct:(BOOL)spokenCuesPunct
           terminalPunct:(BOOL)terminalPunct
          autoCapitalize:(BOOL)autoCapitalize
          smartFormatting:(BOOL)smartFormatting;

@end

NS_ASSUME_NONNULL_END
