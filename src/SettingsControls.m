#import "SettingsControls.h"

#pragma mark - Backgrounds & Surfaces

@implementation SettingsBackgroundView

- (BOOL)isOpaque {
    return YES;
}

- (void)drawRect:(NSRect)dirtyRect {
    NSGradient *base = [[NSGradient alloc] initWithStartingColor:[SettingsTheme backgroundBottom]
                                                     endingColor:[SettingsTheme backgroundTop]];
    [base drawInRect:self.bounds angle:90];

    NSGradient *glow = [[NSGradient alloc] initWithStartingColor:[SettingsTheme accentGlow]
                                                     endingColor:[[SettingsTheme accent] colorWithAlphaComponent:0.0]];
    [glow drawInRect:self.bounds relativeCenterPosition:NSMakePoint(-0.85, 0.9)];
}

@end

@implementation SettingsSidebarBackgroundView

- (BOOL)isOpaque {
    return YES;
}

- (void)drawRect:(NSRect)dirtyRect {
    NSGradient *gradient = [[NSGradient alloc] initWithStartingColor:[SettingsTheme colorWithHex:0x0A0E17 alpha:1.0]
                                                         endingColor:[SettingsTheme colorWithHex:0x101624 alpha:1.0]];
    [gradient drawInRect:self.bounds angle:90];

    [[SettingsTheme sidebarBorder] setFill];
    NSRectFill(NSMakeRect(self.bounds.size.width - 1.0, 0.0, 1.0, self.bounds.size.height));
}

@end

@implementation SettingsCardView

- (instancetype)initWithFrame:(NSRect)frameRect {
    self = [super initWithFrame:frameRect];
    if (self) {
        _cornerRadius = 14.0;
        self.wantsLayer = YES;
        self.layer.cornerRadius = _cornerRadius;
        self.layer.masksToBounds = YES;
        self.layer.backgroundColor = [SettingsTheme cardBackground].CGColor;
        self.layer.borderColor = [SettingsTheme cardBorder].CGColor;
        self.layer.borderWidth = 1.0;
    }
    return self;
}

- (void)setCornerRadius:(CGFloat)cornerRadius {
    _cornerRadius = cornerRadius;
    self.layer.cornerRadius = cornerRadius;
}

@end

@implementation SettingsSplitView

- (NSColor *)dividerColor {
    return [SettingsTheme separator];
}

@end

@implementation SettingsInputContainerView

- (instancetype)initWithFrame:(NSRect)frameRect {
    self = [super initWithFrame:frameRect];
    if (self) {
        _cornerRadius = 9.0;
    }
    return self;
}

- (void)drawRect:(NSRect)dirtyRect {
    [SettingsTheme fillRoundedRect:NSInsetRect(self.bounds, 0.5, 0.5)
                            radius:self.cornerRadius
                              fill:[SettingsTheme inputBackground]
                            stroke:[SettingsTheme inputBorder]
                         lineWidth:1.0];
}

@end

#pragma mark - Buttons

@implementation SettingsButton {
    BOOL _hovered;
    NSTrackingArea *_trackingArea;
}

+ (instancetype)buttonWithTitle:(NSString *)title
                          style:(SettingsButtonStyle)style
                         target:(nullable id)target
                         action:(nullable SEL)action {
    SettingsButton *button = [[SettingsButton alloc] initWithFrame:NSZeroRect];
    button.style = style;
    button.title = title ?: @"";
    button.target = target;
    button.action = action;
    button.translatesAutoresizingMaskIntoConstraints = NO;
    return button;
}

- (instancetype)initWithFrame:(NSRect)frameRect {
    self = [super initWithFrame:frameRect];
    if (self) {
        self.bordered = NO;
        self.focusRingType = NSFocusRingTypeNone;
        self.buttonType = NSButtonTypeMomentaryChange;
        self.translatesAutoresizingMaskIntoConstraints = NO;
    }
    return self;
}

- (BOOL)isFlipped {
    return YES;
}

- (void)setStyle:(SettingsButtonStyle)style {
    _style = style;
    [self invalidateIntrinsicContentSize];
    [self setNeedsDisplay:YES];
}

- (void)setTitle:(NSString *)title {
    [super setTitle:title ?: @""];
    [self invalidateIntrinsicContentSize];
    [self setNeedsDisplay:YES];
}

- (void)setEnabled:(BOOL)enabled {
    [super setEnabled:enabled];
    [self setNeedsDisplay:YES];
}

- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (_trackingArea) {
        [self removeTrackingArea:_trackingArea];
    }
    _trackingArea = [[NSTrackingArea alloc] initWithRect:NSZeroRect
                                                 options:(NSTrackingMouseEnteredAndExited | NSTrackingActiveInKeyWindow | NSTrackingInVisibleRect)
                                                   owner:self
                                                userInfo:nil];
    [self addTrackingArea:_trackingArea];
}

- (void)mouseEntered:(NSEvent *)event {
    if (!self.enabled) return;
    _hovered = YES;
    [self setNeedsDisplay:YES];
}

- (void)mouseExited:(NSEvent *)event {
    _hovered = NO;
    [self setNeedsDisplay:YES];
}

- (CGFloat)horizontalPadding {
    switch (self.style) {
        case SettingsButtonStyleIcon:
        case SettingsButtonStyleIconDanger:
            return 8.0;
        default:
            return 11.0;
    }
}

- (CGFloat)controlHeight {
    return 30.0;
}

- (NSFont *)titleFont {
    if (self.style == SettingsButtonStyleIcon || self.style == SettingsButtonStyleIconDanger) {
        return [SettingsTheme fontOfSize:11.5 weight:NSFontWeightSemibold];
    }
    return [SettingsTheme fontOfSize:12.0 weight:NSFontWeightMedium];
}

- (NSSize)intrinsicContentSize {
    NSString *title = self.title ?: @"";
    NSFont *font = [self titleFont];
    NSSize textSize = [title sizeWithAttributes:@{NSFontAttributeName: font}];
    CGFloat width = ceil(textSize.width) + [self horizontalPadding] * 2.0;
    if (self.style == SettingsButtonStyleIcon || self.style == SettingsButtonStyleIconDanger) {
        width = MAX(width, 28.0);
    }
    return NSMakeSize(width, [self controlHeight]);
}

- (void)drawRect:(NSRect)dirtyRect {
    BOOL enabled = self.enabled;
    NSColor *fill = [NSColor clearColor];
    NSColor *stroke = nil;
    NSColor *textColor = [SettingsTheme textPrimary];

    switch (self.style) {
        case SettingsButtonStylePrimary:
            fill = _hovered ? [SettingsTheme accentHover] : [SettingsTheme accent];
            stroke = [[SettingsTheme accentHover] colorWithAlphaComponent:0.55];
            textColor = [NSColor whiteColor];
            break;
        case SettingsButtonStyleSecondary:
            fill = _hovered ? [SettingsTheme controlHover] : [SettingsTheme controlBackground];
            stroke = [SettingsTheme controlBorder];
            textColor = [SettingsTheme textPrimary];
            break;
        case SettingsButtonStyleGhost:
            fill = _hovered ? [SettingsTheme rowHover] : [NSColor clearColor];
            stroke = nil;
            textColor = _hovered ? [SettingsTheme textPrimary] : [SettingsTheme textSecondary];
            break;
        case SettingsButtonStyleDanger:
            fill = _hovered ? [SettingsTheme dangerSoft] : [NSColor clearColor];
            stroke = [[SettingsTheme danger] colorWithAlphaComponent:0.35];
            textColor = [SettingsTheme danger];
            break;
        case SettingsButtonStyleIcon:
            fill = _hovered ? [SettingsTheme rowHover] : [NSColor clearColor];
            stroke = nil;
            textColor = _hovered ? [SettingsTheme textPrimary] : [SettingsTheme textSecondary];
            break;
        case SettingsButtonStyleIconDanger:
            fill = _hovered ? [SettingsTheme dangerSoft] : [NSColor clearColor];
            stroke = nil;
            textColor = [SettingsTheme danger];
            break;
    }

    if (!enabled) {
        fill = [fill isEqual:[NSColor clearColor]] ? [NSColor clearColor] : [fill colorWithAlphaComponent:0.35];
        stroke = [stroke colorWithAlphaComponent:0.35];
        textColor = [textColor colorWithAlphaComponent:0.4];
    }

    NSRect bounds = self.bounds;
    [SettingsTheme fillRoundedRect:NSInsetRect(bounds, 0.5, 0.5)
                            radius:8.0
                              fill:fill
                            stroke:stroke
                         lineWidth:1.0];

    NSString *title = self.title ?: @"";
    if (title.length > 0) {
        NSFont *font = [self titleFont];
        NSSize textSize = [title sizeWithAttributes:@{NSFontAttributeName: font}];
        CGFloat availableWidth = MAX(0.0, bounds.size.width - [self horizontalPadding] * 2.0);
        NSRect textRect = NSMakeRect([self horizontalPadding],
                                     round((bounds.size.height - textSize.height) / 2.0),
                                     availableWidth,
                                     ceil(textSize.height));
        NSMutableParagraphStyle *paragraph = [[NSMutableParagraphStyle alloc] init];
        paragraph.alignment = NSTextAlignmentCenter;
        paragraph.lineBreakMode = NSLineBreakByTruncatingTail;
        [title drawInRect:textRect withAttributes:@{
            NSFontAttributeName: font,
            NSForegroundColorAttributeName: textColor,
            NSParagraphStyleAttributeName: paragraph,
        }];
    }
}

@end

#pragma mark - Toggle

@implementation SettingsToggleSwitch {
    BOOL _hovered;
    BOOL _pressed;
    NSTrackingArea *_trackingArea;
}

+ (instancetype)toggleWithTarget:(nullable id)target action:(nullable SEL)action {
    SettingsToggleSwitch *toggle = [[SettingsToggleSwitch alloc] initWithFrame:NSZeroRect];
    toggle.target = target;
    toggle.action = action;
    toggle.translatesAutoresizingMaskIntoConstraints = NO;
    return toggle;
}

- (instancetype)initWithFrame:(NSRect)frameRect {
    self = [super initWithFrame:frameRect];
    if (self) {
        self.buttonType = NSButtonTypeToggle;
        self.bordered = NO;
        self.title = @"";
        self.focusRingType = NSFocusRingTypeNone;
        self.state = NSControlStateValueOff;
    }
    return self;
}

- (BOOL)isFlipped {
    return YES;
}

- (NSSize)intrinsicContentSize {
    return NSMakeSize(44.0, 24.0);
}

- (void)setState:(NSControlStateValue)state {
    [super setState:state];
    [self setNeedsDisplay:YES];
}

- (void)setEnabled:(BOOL)enabled {
    [super setEnabled:enabled];
    [self setNeedsDisplay:YES];
}

- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (_trackingArea) {
        [self removeTrackingArea:_trackingArea];
    }
    _trackingArea = [[NSTrackingArea alloc] initWithRect:NSZeroRect
                                                 options:(NSTrackingMouseEnteredAndExited | NSTrackingActiveInKeyWindow | NSTrackingInVisibleRect)
                                                   owner:self
                                                userInfo:nil];
    [self addTrackingArea:_trackingArea];
}

- (void)mouseEntered:(NSEvent *)event {
    if (!self.enabled) return;
    _hovered = YES;
    [self setNeedsDisplay:YES];
}

- (void)mouseExited:(NSEvent *)event {
    _hovered = NO;
    [self setNeedsDisplay:YES];
}

- (void)toggleValueAndSendAction {
    self.state = (self.state == NSControlStateValueOn) ? NSControlStateValueOff : NSControlStateValueOn;
    [self sendAction:self.action to:self.target];
}

- (void)performClick:(nullable id)sender {
    if (!self.enabled) return;
    [self toggleValueAndSendAction];
}

- (void)mouseDown:(NSEvent *)event {
    if (!self.enabled) return;
    if (!self.window) {
        [self toggleValueAndSendAction];
        return;
    }
    _pressed = YES;
    [self setNeedsDisplay:YES];
    BOOL inside = YES;
    while (YES) {
        NSEvent *next = [self.window nextEventMatchingMask:(NSEventMaskLeftMouseUp | NSEventMaskLeftMouseDragged)
                                                 untilDate:[NSDate distantFuture]
                                                    inMode:NSEventTrackingRunLoopMode
                                                   dequeue:YES];
        NSPoint point = [self convertPoint:next.locationInWindow fromView:nil];
        inside = NSPointInRect(point, self.bounds);
        _pressed = inside;
        [self setNeedsDisplay:YES];
        if (next.type == NSEventTypeLeftMouseUp) {
            break;
        }
    }
    _pressed = NO;
    [self setNeedsDisplay:YES];
    if (inside) {
        [self toggleValueAndSendAction];
    }
}

- (void)drawRect:(NSRect)dirtyRect {
    BOOL enabled = self.enabled;
    BOOL on = (self.state == NSControlStateValueOn);
    NSRect track = NSMakeRect(round((self.bounds.size.width - 44.0) / 2.0),
                              round((self.bounds.size.height - 24.0) / 2.0),
                              44.0, 24.0);

    NSColor *trackFill;
    NSColor *trackStroke = nil;
    if (on) {
        trackFill = _hovered ? [SettingsTheme accentHover] : [SettingsTheme accent];
    } else {
        trackFill = _hovered ? [SettingsTheme controlHover] : [SettingsTheme colorWithHex:0x252D3F alpha:1.0];
        trackStroke = [SettingsTheme controlBorder];
    }
    if (!enabled) {
        trackFill = [trackFill colorWithAlphaComponent:0.4];
        trackStroke = [trackStroke colorWithAlphaComponent:0.4];
    }

    [SettingsTheme fillRoundedRect:track radius:12.0 fill:trackFill stroke:trackStroke lineWidth:1.0];

    CGFloat knobSize = 18.0;
    CGFloat knobX = on ? NSMaxX(track) - knobSize - 3.0 : NSMinX(track) + 3.0;
    if (_pressed) {
        knobX += on ? -0.5 : 0.5;
    }
    NSRect knobRect = NSMakeRect(knobX, NSMidY(track) - knobSize / 2.0, knobSize, knobSize);
    NSBezierPath *knob = [NSBezierPath bezierPathWithOvalInRect:knobRect];

    [NSGraphicsContext saveGraphicsState];
    NSShadow *shadow = [[NSShadow alloc] init];
    shadow.shadowBlurRadius = 3.0;
    shadow.shadowOffset = NSMakeSize(0.0, -1.0);
    shadow.shadowColor = [[NSColor blackColor] colorWithAlphaComponent:0.35];
    [shadow set];
    [(on ? [NSColor whiteColor] : [SettingsTheme colorWithHex:0xD4DBEA alpha:1.0]) setFill];
    [knob fill];
    [NSGraphicsContext restoreGraphicsState];

    if (!enabled) {
        [[[NSColor blackColor] colorWithAlphaComponent:0.28] setFill];
        [knob fill];
    }
}

@end

#pragma mark - Segmented Control

@implementation SettingsSegmentedControl {
    NSArray<NSString *> *_labels;
}

- (instancetype)initWithLabels:(NSArray<NSString *> *)labels {
    self = [super initWithFrame:NSZeroRect];
    if (self) {
        _labels = [labels copy] ?: @[];
        _selectedSegment = 0;
        self.translatesAutoresizingMaskIntoConstraints = NO;
    }
    return self;
}

- (BOOL)isFlipped {
    return YES;
}

- (void)setSelectedSegment:(NSInteger)selectedSegment {
    NSInteger count = (NSInteger)_labels.count;
    if (count == 0) {
        _selectedSegment = 0;
    } else {
        _selectedSegment = MAX(0, MIN(selectedSegment, count - 1));
    }
    [self setNeedsDisplay:YES];
}

- (void)setEnabled:(BOOL)enabled {
    [super setEnabled:enabled];
    [self setNeedsDisplay:YES];
}

- (NSSize)intrinsicContentSize {
    NSFont *font = [SettingsTheme fontOfSize:11.5 weight:NSFontWeightMedium];
    CGFloat maxWidth = 42.0;
    for (NSString *label in _labels) {
        CGFloat width = ceil([label sizeWithAttributes:@{NSFontAttributeName: font}].width) + 36.0;
        maxWidth = MAX(maxWidth, width);
    }
    return NSMakeSize(maxWidth * (CGFloat)_labels.count + 6.0, 32.0);
}

- (void)mouseDown:(NSEvent *)event {
    if (!self.enabled || _labels.count == 0) return;
    NSPoint point = [self convertPoint:event.locationInWindow fromView:nil];
    CGFloat inset = 3.0;
    CGFloat usable = self.bounds.size.width - inset * 2.0;
    CGFloat segmentWidth = usable / (CGFloat)_labels.count;
    NSInteger segment = (NSInteger)floor((point.x - inset) / MAX(segmentWidth, 1.0));
    segment = MAX(0, MIN(segment, (NSInteger)_labels.count - 1));
    self.selectedSegment = segment;
    [self sendAction:self.action to:self.target];
}

- (void)drawRect:(NSRect)dirtyRect {
    BOOL enabled = self.enabled;
    [SettingsTheme fillRoundedRect:NSInsetRect(self.bounds, 0.5, 0.5)
                            radius:10.0
                              fill:[SettingsTheme inputBackground]
                            stroke:[SettingsTheme inputBorder]
                         lineWidth:1.0];

    NSInteger count = (NSInteger)_labels.count;
    if (count == 0) return;
    CGFloat inset = 3.0;
    CGFloat usableWidth = self.bounds.size.width - inset * 2.0;
    CGFloat segmentWidth = usableWidth / (CGFloat)count;

    NSFont *font = [SettingsTheme fontOfSize:11.5 weight:NSFontWeightMedium];
    NSFont *selectedFont = [SettingsTheme fontOfSize:11.5 weight:NSFontWeightSemibold];
    for (NSInteger i = 0; i < count; i++) {
        NSRect segmentRect = NSMakeRect(inset + i * segmentWidth, inset, segmentWidth, self.bounds.size.height - inset * 2.0);
        BOOL selected = (i == _selectedSegment);
        if (selected) {
            NSColor *fill = enabled ? [SettingsTheme accent] : [[SettingsTheme accent] colorWithAlphaComponent:0.38];
            [SettingsTheme fillRoundedRect:NSInsetRect(segmentRect, 1.0, 0.0)
                                    radius:7.0
                                      fill:fill
                                    stroke:nil
                                 lineWidth:0.0];
        }

        NSColor *textColor;
        if (!enabled) {
            textColor = [SettingsTheme textMuted];
        } else if (selected) {
            textColor = [NSColor whiteColor];
        } else {
            textColor = [SettingsTheme textSecondary];
        }
        NSString *label = _labels[(NSUInteger)i];
        NSFont *useFont = selected ? selectedFont : font;
        NSSize textSize = [label sizeWithAttributes:@{NSFontAttributeName: useFont}];
        NSRect textRect = NSMakeRect(segmentRect.origin.x + 4.0,
                                     round(NSMidY(segmentRect) - textSize.height / 2.0),
                                     segmentRect.size.width - 8.0,
                                     ceil(textSize.height));
        NSMutableParagraphStyle *paragraph = [[NSMutableParagraphStyle alloc] init];
        paragraph.alignment = NSTextAlignmentCenter;
        paragraph.lineBreakMode = NSLineBreakByTruncatingTail;
        [label drawInRect:textRect withAttributes:@{
            NSFontAttributeName: useFont,
            NSForegroundColorAttributeName: textColor,
            NSParagraphStyleAttributeName: paragraph,
        }];
    }
}

@end

#pragma mark - Popup

@implementation SettingsPopupButton {
    BOOL _hovered;
    NSTrackingArea *_trackingArea;
}

- (instancetype)initWithFrame:(NSRect)frameRect pullsDown:(BOOL)flag {
    self = [super initWithFrame:frameRect pullsDown:flag];
    if (self) {
        self.bordered = NO;
        self.focusRingType = NSFocusRingTypeNone;
        self.translatesAutoresizingMaskIntoConstraints = NO;
    }
    return self;
}

- (BOOL)isFlipped {
    return YES;
}

- (NSSize)intrinsicContentSize {
    return NSMakeSize(200.0, 34.0);
}

- (void)setEnabled:(BOOL)enabled {
    [super setEnabled:enabled];
    [self setNeedsDisplay:YES];
}

- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (_trackingArea) {
        [self removeTrackingArea:_trackingArea];
    }
    _trackingArea = [[NSTrackingArea alloc] initWithRect:NSZeroRect
                                                 options:(NSTrackingMouseEnteredAndExited | NSTrackingActiveInKeyWindow | NSTrackingInVisibleRect)
                                                   owner:self
                                                userInfo:nil];
    [self addTrackingArea:_trackingArea];
}

- (void)mouseEntered:(NSEvent *)event {
    if (!self.enabled) return;
    _hovered = YES;
    [self setNeedsDisplay:YES];
}

- (void)mouseExited:(NSEvent *)event {
    _hovered = NO;
    [self setNeedsDisplay:YES];
}

- (void)addItemWithTitle:(NSString *)title {
    [super addItemWithTitle:title];
    [self setNeedsDisplay:YES];
}

- (void)removeAllItems {
    [super removeAllItems];
    [self setNeedsDisplay:YES];
}

- (void)selectItemAtIndex:(NSInteger)index {
    [super selectItemAtIndex:index];
    [self setNeedsDisplay:YES];
}

- (BOOL)selectItemWithTag:(NSInteger)tag {
    BOOL selected = [super selectItemWithTag:tag];
    [self setNeedsDisplay:YES];
    return selected;
}

- (void)drawRect:(NSRect)dirtyRect {
    BOOL enabled = self.enabled;
    NSColor *fill = enabled ? (_hovered ? [SettingsTheme controlHover] : [SettingsTheme controlBackground])
                            : [[SettingsTheme controlBackground] colorWithAlphaComponent:0.45];
    NSColor *stroke = enabled ? (_hovered ? [[SettingsTheme accent] colorWithAlphaComponent:0.55] : [SettingsTheme controlBorder])
                              : [[SettingsTheme controlBorder] colorWithAlphaComponent:0.45];
    [SettingsTheme fillRoundedRect:NSInsetRect(self.bounds, 0.5, 0.5)
                            radius:9.0
                              fill:fill
                            stroke:stroke
                         lineWidth:1.0];

    NSString *title = self.titleOfSelectedItem;
    if (title.length == 0) {
        title = self.selectedItem ? @"" : @"Select…";
    }
    NSFont *font = [SettingsTheme fontOfSize:12.0 weight:NSFontWeightMedium];
    NSColor *textColor = !enabled ? [SettingsTheme textMuted] : [SettingsTheme textPrimary];
    NSSize textSize = [title sizeWithAttributes:@{NSFontAttributeName: font}];
    NSRect textRect = NSMakeRect(12.0,
                                 round((self.bounds.size.height - textSize.height) / 2.0),
                                 MAX(0.0, self.bounds.size.width - 42.0),
                                 ceil(textSize.height));
    NSMutableParagraphStyle *paragraph = [[NSMutableParagraphStyle alloc] init];
    paragraph.alignment = NSTextAlignmentLeft;
    paragraph.lineBreakMode = NSLineBreakByTruncatingTail;
    [title drawInRect:textRect withAttributes:@{
        NSFontAttributeName: font,
        NSForegroundColorAttributeName: textColor,
        NSParagraphStyleAttributeName: paragraph,
    }];

    CGFloat cx = self.bounds.size.width - 17.0;
    CGFloat cy = round(self.bounds.size.height / 2.0);
    NSBezierPath *chevron = [NSBezierPath bezierPath];
    [chevron moveToPoint:NSMakePoint(cx - 4.0, cy + 2.0)];
    [chevron lineToPoint:NSMakePoint(cx, cy - 2.0)];
    [chevron lineToPoint:NSMakePoint(cx + 4.0, cy + 2.0)];
    [chevron setLineWidth:1.6];
    [chevron setLineCapStyle:NSLineCapStyleRound];
    [chevron setLineJoinStyle:NSLineJoinStyleRound];
    [(enabled ? [SettingsTheme textSecondary] : [SettingsTheme textMuted]) setStroke];
    [chevron stroke];
}

@end

#pragma mark - Pills

@implementation SettingsPillView {
    NSString *_stringValue;
    NSColor *_textColor;
    NSColor *_fillColor;
}

- (instancetype)initWithString:(NSString *)string
                     textColor:(NSColor *)textColor
                     fillColor:(NSColor *)fillColor {
    self = [super initWithFrame:NSZeroRect];
    if (self) {
        _stringValue = [string copy] ?: @"";
        _textColor = textColor;
        _fillColor = fillColor;
        self.translatesAutoresizingMaskIntoConstraints = NO;
    }
    return self;
}

- (BOOL)isFlipped {
    return YES;
}

- (NSString *)stringValue { return _stringValue; }
- (NSColor *)textColor { return _textColor; }
- (NSColor *)fillColor { return _fillColor; }

- (void)setStringValue:(NSString *)stringValue {
    _stringValue = [stringValue copy] ?: @"";
    [self invalidateIntrinsicContentSize];
    [self setNeedsDisplay:YES];
}

- (void)setTextColor:(NSColor *)textColor {
    _textColor = textColor;
    [self setNeedsDisplay:YES];
}

- (void)setFillColor:(NSColor *)fillColor {
    _fillColor = fillColor;
    [self setNeedsDisplay:YES];
}

- (void)setString:(NSString *)string textColor:(NSColor *)textColor fillColor:(NSColor *)fillColor {
    _stringValue = [string copy] ?: @"";
    _textColor = textColor;
    _fillColor = fillColor;
    [self invalidateIntrinsicContentSize];
    [self setNeedsDisplay:YES];
}

- (NSSize)intrinsicContentSize {
    NSFont *font = [SettingsTheme fontOfSize:10.0 weight:NSFontWeightSemibold];
    NSSize size = [_stringValue sizeWithAttributes:@{NSFontAttributeName: font}];
    return NSMakeSize(ceil(size.width) + 12.0, 21.0);
}

- (void)drawRect:(NSRect)dirtyRect {
    [SettingsTheme fillRoundedRect:NSInsetRect(self.bounds, 0.5, 0.5)
                            radius:10.5
                              fill:self.fillColor
                            stroke:nil
                         lineWidth:0.0];
    NSFont *font = [SettingsTheme fontOfSize:10.0 weight:NSFontWeightSemibold];
    NSSize textSize = [self.stringValue sizeWithAttributes:@{NSFontAttributeName: font}];
    NSRect textRect = NSMakeRect(6.0,
                                 round((self.bounds.size.height - textSize.height) / 2.0),
                                 MAX(0.0, self.bounds.size.width - 12.0),
                                 ceil(textSize.height));
    NSMutableParagraphStyle *paragraph = [[NSMutableParagraphStyle alloc] init];
    paragraph.alignment = NSTextAlignmentCenter;
    paragraph.lineBreakMode = NSLineBreakByTruncatingTail;
    [self.stringValue drawInRect:textRect withAttributes:@{
        NSFontAttributeName: font,
        NSForegroundColorAttributeName: self.textColor,
        NSParagraphStyleAttributeName: paragraph,
    }];
}

@end

#pragma mark - Table Row & Header

@implementation SettingsTableRowView {
    BOOL _hovered;
    NSTrackingArea *_trackingArea;
}

- (BOOL)isFlipped {
    return YES;
}

- (instancetype)initWithFrame:(NSRect)frameRect {
    self = [super initWithFrame:frameRect];
    if (self) {
        _drawSeparator = YES;
    }
    return self;
}

- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (_trackingArea) {
        [self removeTrackingArea:_trackingArea];
    }
    _trackingArea = [[NSTrackingArea alloc] initWithRect:NSZeroRect
                                                 options:(NSTrackingMouseEnteredAndExited | NSTrackingActiveInKeyWindow | NSTrackingInVisibleRect)
                                                   owner:self
                                                userInfo:nil];
    [self addTrackingArea:_trackingArea];
}

- (void)mouseEntered:(NSEvent *)event {
    _hovered = YES;
    [self setNeedsDisplay:YES];
}

- (void)mouseExited:(NSEvent *)event {
    _hovered = NO;
    [self setNeedsDisplay:YES];
}

- (void)drawRect:(NSRect)dirtyRect {
    NSRect pillRect = NSInsetRect(self.bounds, 4.0, 2.0);
    if (self.selected) {
        [SettingsTheme fillRoundedRect:pillRect
                                radius:10.0
                                  fill:[SettingsTheme accentSoft]
                                stroke:[[SettingsTheme accent] colorWithAlphaComponent:0.35]
                             lineWidth:1.0];
    } else if (_hovered) {
        [SettingsTheme fillRoundedRect:pillRect
                                radius:10.0
                                  fill:[SettingsTheme rowHover]
                                stroke:nil
                             lineWidth:0.0];
    }
    if (self.drawSeparator) {
        [[SettingsTheme separator] setFill];
        NSRectFill(NSMakeRect(12.0, self.bounds.size.height - 1.0, MAX(0.0, self.bounds.size.width - 24.0), 1.0));
    }
}

@end

@implementation SettingsHeaderCell

- (void)drawWithFrame:(NSRect)cellFrame inView:(NSView *)controlView {
    [[SettingsTheme tableHeaderBackground] setFill];
    NSRectFill(cellFrame);
    [[SettingsTheme separator] setFill];
    NSRectFill(NSMakeRect(cellFrame.origin.x, NSMaxY(cellFrame) - 1.0, cellFrame.size.width, 1.0));

    NSString *title = self.stringValue ?: @"";
    if (title.length == 0) return;
    NSFont *font = [SettingsTheme fontOfSize:10.0 weight:NSFontWeightSemibold];
    NSSize textSize = [title sizeWithAttributes:@{NSFontAttributeName: font}];
    NSRect textRect = NSMakeRect(cellFrame.origin.x + 12.0,
                                 round(NSMidY(cellFrame) - textSize.height / 2.0),
                                 MAX(0.0, cellFrame.size.width - 20.0),
                                 ceil(textSize.height));
    NSMutableParagraphStyle *paragraph = [[NSMutableParagraphStyle alloc] init];
    paragraph.alignment = NSTextAlignmentLeft;
    paragraph.lineBreakMode = NSLineBreakByTruncatingTail;

    // Reserve room for the sort arrow on sortable columns so the label
    // never runs under it.
    NSInteger direction = self.sortArrowDirection;
    if (direction != 0) {
        textRect.size.width = MAX(0.0, textRect.size.width - 12.0);
    }
    [title drawInRect:textRect withAttributes:@{
        NSFontAttributeName: font,
        NSForegroundColorAttributeName: [SettingsTheme textSecondary],
        NSParagraphStyleAttributeName: paragraph,
    }];

    if (direction != 0) {
        BOOL up = (direction > 0);
        CGFloat cx = cellFrame.origin.x + cellFrame.size.width - 16.0;
        CGFloat cy = round(NSMidY(cellFrame));
        NSBezierPath *arrow = [NSBezierPath bezierPath];
        if (up) {
            [arrow moveToPoint:NSMakePoint(cx - 4.0, cy + 2.0)];
            [arrow lineToPoint:NSMakePoint(cx, cy - 2.0)];
            [arrow lineToPoint:NSMakePoint(cx + 4.0, cy + 2.0)];
        } else {
            [arrow moveToPoint:NSMakePoint(cx - 4.0, cy - 2.0)];
            [arrow lineToPoint:NSMakePoint(cx, cy + 2.0)];
            [arrow lineToPoint:NSMakePoint(cx + 4.0, cy - 2.0)];
        }
        [arrow setLineWidth:1.5];
        [arrow setLineCapStyle:NSLineCapStyleRound];
        [arrow setLineJoinStyle:NSLineJoinStyleRound];
        [[SettingsTheme accent] setStroke];
        [arrow stroke];
    }
}

@end

#pragma mark - Sidebar & Symbol Tile

@implementation SettingsSidebarItemView {
    NSTextField *_titleLabel;
    NSImageView *_iconView;
    BOOL _selected;
    BOOL _hovered;
    NSTrackingArea *_trackingArea;
}

- (instancetype)initWithFrame:(NSRect)frameRect {
    self = [super initWithFrame:frameRect];
    if (self) {
        _iconView = [[NSImageView alloc] initWithFrame:NSZeroRect];
        _iconView.imageScaling = NSImageScaleProportionallyDown;
        _iconView.translatesAutoresizingMaskIntoConstraints = NO;
        [self addSubview:_iconView];
        self.imageView = _iconView;

        _titleLabel = [SettingsTheme labelWithString:@"" font:[SettingsTheme fontOfSize:12.5 weight:NSFontWeightMedium] color:[SettingsTheme textSecondary]];
        _titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self addSubview:_titleLabel];
        self.textField = _titleLabel;

        [NSLayoutConstraint activateConstraints:@[
            [_iconView.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:22.0],
            [_iconView.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
            [_iconView.widthAnchor constraintEqualToConstant:16.0],
            [_iconView.heightAnchor constraintEqualToConstant:16.0],
            [_titleLabel.leadingAnchor constraintEqualToAnchor:_iconView.trailingAnchor constant:10.0],
            [_titleLabel.trailingAnchor constraintLessThanOrEqualToAnchor:self.trailingAnchor constant:-12.0],
            [_titleLabel.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
        ]];
    }
    return self;
}

- (BOOL)isFlipped {
    return YES;
}

- (void)configureWithTitle:(NSString *)title symbolName:(NSString *)symbolName selected:(BOOL)selected {
    _selected = selected;
    _titleLabel.stringValue = title ?: @"";
    NSImage *symbol = symbolName ? [NSImage imageWithSystemSymbolName:symbolName accessibilityDescription:title] : nil;
    if (symbol) {
        NSImageSymbolConfiguration *config = [NSImageSymbolConfiguration configurationWithPointSize:13.5 weight:NSFontWeightMedium];
        _iconView.image = [symbol imageWithSymbolConfiguration:config];
        _iconView.toolTip = nil;
    } else {
        _iconView.image = nil;
    }
    [self applyColors];
    [self setNeedsDisplay:YES];
}

- (void)applyColors {
    if (_selected) {
        _titleLabel.textColor = [NSColor whiteColor];
        _titleLabel.font = [SettingsTheme fontOfSize:12.5 weight:NSFontWeightSemibold];
        _iconView.contentTintColor = [NSColor whiteColor];
    } else {
        _titleLabel.textColor = _hovered ? [SettingsTheme textPrimary] : [SettingsTheme textSecondary];
        _titleLabel.font = [SettingsTheme fontOfSize:12.5 weight:NSFontWeightMedium];
        _iconView.contentTintColor = _hovered ? [SettingsTheme textPrimary] : [SettingsTheme textSecondary];
    }
}

- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (_trackingArea) {
        [self removeTrackingArea:_trackingArea];
    }
    _trackingArea = [[NSTrackingArea alloc] initWithRect:NSZeroRect
                                                 options:(NSTrackingMouseEnteredAndExited | NSTrackingActiveInKeyWindow | NSTrackingInVisibleRect)
                                                   owner:self
                                                userInfo:nil];
    [self addTrackingArea:_trackingArea];
}

- (void)mouseEntered:(NSEvent *)event {
    _hovered = YES;
    [self applyColors];
    [self setNeedsDisplay:YES];
}

- (void)mouseExited:(NSEvent *)event {
    _hovered = NO;
    [self applyColors];
    [self setNeedsDisplay:YES];
}

- (void)drawRect:(NSRect)dirtyRect {
    NSRect pillRect = NSInsetRect(self.bounds, 8.0, 2.0);
    if (_selected) {
        [SettingsTheme fillRoundedRect:pillRect
                                radius:10.0
                                  fill:[SettingsTheme accent]
                                stroke:nil
                             lineWidth:0.0];
    } else if (_hovered) {
        [SettingsTheme fillRoundedRect:pillRect
                                radius:10.0
                                  fill:[SettingsTheme rowHover]
                                stroke:nil
                             lineWidth:0.0];
    }
}

@end

@implementation SettingsSymbolTileView {
    NSImageView *_imageView;
}

- (instancetype)initWithSymbolName:(NSString *)symbolName {
    self = [super initWithFrame:NSZeroRect];
    if (self) {
        self.translatesAutoresizingMaskIntoConstraints = NO;
        NSImage *image = [NSImage imageWithSystemSymbolName:symbolName accessibilityDescription:nil];
        NSImageSymbolConfiguration *config = [NSImageSymbolConfiguration configurationWithPointSize:13.0 weight:NSFontWeightSemibold];
        _imageView = [[NSImageView alloc] initWithFrame:NSZeroRect];
        _imageView.image = image ? [image imageWithSymbolConfiguration:config] : nil;
        _imageView.contentTintColor = [SettingsTheme accent];
        _imageView.imageScaling = NSImageScaleProportionallyDown;
        _imageView.translatesAutoresizingMaskIntoConstraints = NO;
        [self addSubview:_imageView];
        [NSLayoutConstraint activateConstraints:@[
            [self.widthAnchor constraintEqualToConstant:28.0],
            [self.heightAnchor constraintEqualToConstant:28.0],
            [_imageView.centerXAnchor constraintEqualToAnchor:self.centerXAnchor],
            [_imageView.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
            [_imageView.widthAnchor constraintEqualToConstant:16.0],
            [_imageView.heightAnchor constraintEqualToConstant:16.0],
        ]];
    }
    return self;
}

- (BOOL)isFlipped {
    return YES;
}

- (void)drawRect:(NSRect)dirtyRect {
    [SettingsTheme fillRoundedRect:NSInsetRect(self.bounds, 0.5, 0.5)
                            radius:8.0
                              fill:[SettingsTheme accentSoft]
                            stroke:[[SettingsTheme accent] colorWithAlphaComponent:0.22]
                         lineWidth:1.0];
}

@end
