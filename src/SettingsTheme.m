#import "SettingsTheme.h"

@implementation SettingsTheme

+ (NSColor *)colorWithHex:(uint32_t)hex alpha:(CGFloat)alpha {
    CGFloat r = ((hex >> 16) & 0xFF) / 255.0;
    CGFloat g = ((hex >> 8) & 0xFF) / 255.0;
    CGFloat b = (hex & 0xFF) / 255.0;
    return [NSColor colorWithSRGBRed:r green:g blue:b alpha:alpha];
}

+ (NSColor *)backgroundTop { return [self colorWithHex:0x101522 alpha:1.0]; }
+ (NSColor *)backgroundBottom { return [self colorWithHex:0x080B12 alpha:1.0]; }
+ (NSColor *)sidebarBackground { return [self colorWithHex:0x0C101A alpha:0.96]; }
+ (NSColor *)sidebarBorder { return [self colorWithHex:0x1C2232 alpha:1.0]; }
+ (NSColor *)cardBackground { return [self colorWithHex:0x141A26 alpha:1.0]; }
+ (NSColor *)cardBackgroundElevated { return [self colorWithHex:0x1A2130 alpha:1.0]; }
+ (NSColor *)cardBorder { return [self colorWithHex:0x252E42 alpha:1.0]; }
+ (NSColor *)separator { return [self colorWithHex:0x222A3B alpha:1.0]; }
+ (NSColor *)rowHover { return [self colorWithHex:0x1A2232 alpha:1.0]; }
+ (NSColor *)rowSelected { return [self colorWithHex:0x222A44 alpha:1.0]; }
+ (NSColor *)inputBackground { return [self colorWithHex:0x0E131D alpha:1.0]; }
+ (NSColor *)inputBorder { return [self colorWithHex:0x2A3348 alpha:1.0]; }
+ (NSColor *)controlBackground { return [self colorWithHex:0x1B2232 alpha:1.0]; }
+ (NSColor *)controlHover { return [self colorWithHex:0x242D41 alpha:1.0]; }
+ (NSColor *)controlBorder { return [self colorWithHex:0x313B53 alpha:1.0]; }
+ (NSColor *)accent { return [self colorWithHex:0x6E7CFF alpha:1.0]; }
+ (NSColor *)accentHover { return [self colorWithHex:0x8792FF alpha:1.0]; }
+ (NSColor *)accentPressed { return [self colorWithHex:0x5967EA alpha:1.0]; }
+ (NSColor *)accentSoft { return [self colorWithHex:0x6E7CFF alpha:0.17]; }
+ (NSColor *)accentGlow { return [self colorWithHex:0x6E7CFF alpha:0.08]; }
+ (NSColor *)textPrimary { return [self colorWithHex:0xF2F5FC alpha:1.0]; }
+ (NSColor *)textSecondary { return [self colorWithHex:0x9AA5BC alpha:1.0]; }
+ (NSColor *)textMuted { return [self colorWithHex:0x69758D alpha:1.0]; }
+ (NSColor *)success { return [self colorWithHex:0x4ADE80 alpha:1.0]; }
+ (NSColor *)warning { return [self colorWithHex:0xFBBF24 alpha:1.0]; }
+ (NSColor *)danger { return [self colorWithHex:0xFB7185 alpha:1.0]; }
+ (NSColor *)dangerSoft { return [self colorWithHex:0xFB7185 alpha:0.14]; }
+ (NSColor *)tableHeaderBackground { return [self colorWithHex:0x111722 alpha:1.0]; }

+ (NSFont *)fontOfSize:(CGFloat)size weight:(NSFontWeight)weight {
    return [NSFont systemFontOfSize:size weight:weight];
}

+ (NSFont *)monoFontOfSize:(CGFloat)size weight:(NSFontWeight)weight {
    return [NSFont monospacedDigitSystemFontOfSize:size weight:weight];
}

+ (void)fillRoundedRect:(NSRect)rect
                 radius:(CGFloat)radius
                   fill:(nullable NSColor *)fill
                 stroke:(nullable NSColor *)stroke
              lineWidth:(CGFloat)lineWidth {
    NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:rect xRadius:radius yRadius:radius];
    if (fill) {
        [fill setFill];
        [path fill];
    }
    if (stroke && lineWidth > 0.0) {
        [stroke setStroke];
        [path setLineWidth:lineWidth];
        [path stroke];
    }
}

+ (NSAttributedString *)attributedString:(NSString *)string
                                    font:(NSFont *)font
                                   color:(NSColor *)color
                               alignment:(NSTextAlignment)alignment
                           lineBreakMode:(NSLineBreakMode)lineBreakMode {
    NSMutableParagraphStyle *style = [[NSMutableParagraphStyle alloc] init];
    style.alignment = alignment;
    style.lineBreakMode = lineBreakMode;
    return [[NSAttributedString alloc] initWithString:string ?: @"" attributes:@{
        NSFontAttributeName: font,
        NSForegroundColorAttributeName: color,
        NSParagraphStyleAttributeName: style,
    }];
}

+ (NSTextField *)labelWithString:(NSString *)string
                            font:(NSFont *)font
                           color:(NSColor *)color {
    NSTextField *label = [NSTextField labelWithString:string ?: @""];
    label.font = font;
    label.textColor = color;
    label.drawsBackground = NO;
    label.bordered = NO;
    label.editable = NO;
    label.selectable = NO;
    label.translatesAutoresizingMaskIntoConstraints = NO;
    return label;
}

+ (NSTextField *)wrappingLabelWithString:(NSString *)string
                                    font:(NSFont *)font
                                   color:(NSColor *)color {
    NSTextField *label = [NSTextField wrappingLabelWithString:string ?: @""];
    label.font = font;
    label.textColor = color;
    label.drawsBackground = NO;
    label.bordered = NO;
    label.editable = NO;
    label.selectable = NO;
    label.translatesAutoresizingMaskIntoConstraints = NO;
    return label;
}

@end
