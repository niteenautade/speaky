#import <AppKit/AppKit.h>
#import "SettingsTheme.h"

NS_ASSUME_NONNULL_BEGIN

@interface SettingsBackgroundView : NSView
@end

@interface SettingsSidebarBackgroundView : NSView
@end

@interface SettingsCardView : NSView
@property (nonatomic, assign) CGFloat cornerRadius;
@end

@interface SettingsSplitView : NSSplitView
@end

@interface SettingsInputContainerView : NSView
@property (nonatomic, assign) CGFloat cornerRadius;
@end

typedef NS_ENUM(NSInteger, SettingsButtonStyle) {
    SettingsButtonStylePrimary,
    SettingsButtonStyleSecondary,
    SettingsButtonStyleGhost,
    SettingsButtonStyleDanger,
    SettingsButtonStyleIcon,
    SettingsButtonStyleIconDanger,
};

@interface SettingsButton : NSButton
@property (nonatomic, assign) SettingsButtonStyle style;
+ (instancetype)buttonWithTitle:(NSString *)title
                          style:(SettingsButtonStyle)style
                         target:(nullable id)target
                         action:(nullable SEL)action;
@end

@interface SettingsToggleSwitch : NSButton
+ (instancetype)toggleWithTarget:(nullable id)target action:(nullable SEL)action;
@end

@interface SettingsSegmentedControl : NSControl
@property (nonatomic, assign) NSInteger selectedSegment;
- (instancetype)initWithLabels:(NSArray<NSString *> *)labels;
@end

@interface SettingsPopupButton : NSPopUpButton
@end

@interface SettingsPillView : NSView
@property (nonatomic, copy) NSString *stringValue;
@property (nonatomic, strong) NSColor *textColor;
@property (nonatomic, strong) NSColor *fillColor;
- (instancetype)initWithString:(NSString *)string
                     textColor:(NSColor *)textColor
                     fillColor:(NSColor *)fillColor;
- (void)setString:(NSString *)string textColor:(NSColor *)textColor fillColor:(NSColor *)fillColor;
@end

@interface SettingsTableRowView : NSTableRowView
@property (nonatomic, assign) BOOL drawSeparator;
@end

@interface SettingsHeaderCell : NSTableHeaderCell
/// 0 = none, 1 = ascending, -1 = descending. Drawn as an arrow on the right.
@property (nonatomic, assign) NSInteger sortArrowDirection;
@end

@interface SettingsSidebarItemView : NSTableCellView
- (void)configureWithTitle:(NSString *)title symbolName:(NSString *)symbolName selected:(BOOL)selected;
@end

@interface SettingsSymbolTileView : NSView
- (instancetype)initWithSymbolName:(NSString *)symbolName;
@end

NS_ASSUME_NONNULL_END
