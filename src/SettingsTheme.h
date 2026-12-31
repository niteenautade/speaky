#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface SettingsTheme : NSObject

+ (NSColor *)backgroundTop;
+ (NSColor *)backgroundBottom;
+ (NSColor *)sidebarBackground;
+ (NSColor *)sidebarBorder;
+ (NSColor *)cardBackground;
+ (NSColor *)cardBackgroundElevated;
+ (NSColor *)cardBorder;
+ (NSColor *)separator;
+ (NSColor *)rowHover;
+ (NSColor *)rowSelected;
+ (NSColor *)inputBackground;
+ (NSColor *)inputBorder;
+ (NSColor *)controlBackground;
+ (NSColor *)controlHover;
+ (NSColor *)controlBorder;
+ (NSColor *)accent;
+ (NSColor *)accentHover;
+ (NSColor *)accentPressed;
+ (NSColor *)accentSoft;
+ (NSColor *)accentGlow;
+ (NSColor *)textPrimary;
+ (NSColor *)textSecondary;
+ (NSColor *)textMuted;
+ (NSColor *)success;
+ (NSColor *)warning;
+ (NSColor *)danger;
+ (NSColor *)dangerSoft;
+ (NSColor *)tableHeaderBackground;

+ (NSColor *)colorWithHex:(uint32_t)hex alpha:(CGFloat)alpha;
+ (NSFont *)fontOfSize:(CGFloat)size weight:(NSFontWeight)weight;
+ (NSFont *)monoFontOfSize:(CGFloat)size weight:(NSFontWeight)weight;

+ (void)fillRoundedRect:(NSRect)rect
                 radius:(CGFloat)radius
                   fill:(nullable NSColor *)fill
                 stroke:(nullable NSColor *)stroke
              lineWidth:(CGFloat)lineWidth;

+ (NSAttributedString *)attributedString:(NSString *)string
                                    font:(NSFont *)font
                                   color:(NSColor *)color
                               alignment:(NSTextAlignment)alignment
                           lineBreakMode:(NSLineBreakMode)lineBreakMode;

+ (NSTextField *)labelWithString:(NSString *)string
                            font:(NSFont *)font
                           color:(NSColor *)color;

+ (NSTextField *)wrappingLabelWithString:(NSString *)string
                                    font:(NSFont *)font
                                   color:(NSColor *)color;

@end

NS_ASSUME_NONNULL_END
