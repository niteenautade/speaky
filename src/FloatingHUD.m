#import "FloatingHUD.h"
#import <QuartzCore/QuartzCore.h>

@interface WaveformBarsView : NSView
- (void)setLevel:(float)level;
@end

@implementation WaveformBarsView {
    NSMutableArray<CALayer *> *_bars;
    NSArray<NSNumber *> *_multipliers;
}

- (instancetype)initWithFrame:(NSRect)frameRect {
    self = [super initWithFrame:frameRect];
    if (self) {
        self.wantsLayer = YES;
        _bars = [NSMutableArray array];
        _multipliers = @[@0.45, @0.78, @1.0, @0.85, @0.62, @0.40];
        for (NSUInteger i = 0; i < _multipliers.count; i++) {
            CALayer *bar = [CALayer layer];
            bar.backgroundColor = [[NSColor whiteColor] colorWithAlphaComponent:0.92].CGColor;
            bar.cornerRadius = 1.5;
            [self.layer addSublayer:bar];
            [_bars addObject:bar];
        }
    }
    return self;
}

- (void)layout {
    [super layout];
    [self setLevel:0.15f];
}

- (void)setLevel:(float)level {
    CGFloat clamped = (CGFloat)fminf(1.0f, fmaxf(0.08f, level));
    CGFloat barWidth = 3.0;
    CGFloat spacing = 3.0;
    CGFloat totalHeight = self.bounds.size.height > 0 ? self.bounds.size.height : 18.0;

    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    for (NSUInteger i = 0; i < _bars.count; i++) {
        CGFloat mult = _multipliers[i].doubleValue;
        CGFloat h = fmax(4.0, fmin(totalHeight, totalHeight * clamped * mult));
        CGFloat x = (CGFloat)i * (barWidth + spacing);
        CGFloat y = (totalHeight - h) / 2.0;
        _bars[i].frame = CGRectMake(x, y, barWidth, h);
    }
    [CATransaction commit];
}

@end

@interface HUDPillView : NSView
@property (nonatomic, assign, readonly) NSSize idealSize;
- (void)configureDotColor:(NSColor *)color showWaveform:(BOOL)showWaveform level:(float)level text:(NSString *)text;
@end

@implementation HUDPillView {
    NSVisualEffectView *_blurView;
    NSView *_dotView;
    WaveformBarsView *_waveform;
    NSScrollView *_scrollView;
    NSTextView *_textView;
    NSLayoutConstraint *_scrollLeadingWithWaveform;
    NSLayoutConstraint *_scrollLeadingWithoutWaveform;
    NSSize _cachedIdealSize;
}

- (instancetype)initWithFrame:(NSRect)frameRect {
    self = [super initWithFrame:frameRect];
    if (self) {
        _cachedIdealSize = NSMakeSize(160, 38);
        [self setupUI];
    }
    return self;
}

- (void)setupUI {
    self.wantsLayer = YES;

    _blurView = [[NSVisualEffectView alloc] initWithFrame:self.bounds];
    _blurView.material = NSVisualEffectMaterialHUDWindow;
    _blurView.blendingMode = NSVisualEffectBlendingModeBehindWindow;
    _blurView.state = NSVisualEffectStateActive;
    _blurView.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    _blurView.wantsLayer = YES;
    _blurView.layer.cornerRadius = 18.0;
    _blurView.layer.masksToBounds = YES;
    _blurView.layer.borderWidth = 0.75;
    _blurView.layer.borderColor = [[NSColor whiteColor] colorWithAlphaComponent:0.18].CGColor;
    _blurView.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:_blurView];

    _dotView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 8, 8)];
    _dotView.wantsLayer = YES;
    _dotView.layer.cornerRadius = 4.0;
    _dotView.translatesAutoresizingMaskIntoConstraints = NO;
    [_blurView addSubview:_dotView];

    _waveform = [[WaveformBarsView alloc] initWithFrame:NSMakeRect(0, 0, 36, 18)];
    _waveform.translatesAutoresizingMaskIntoConstraints = NO;
    [_blurView addSubview:_waveform];

    _textView = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 300, 18)];
    _textView.editable = NO;
    _textView.selectable = NO;
    _textView.drawsBackground = NO;
    _textView.font = [NSFont systemFontOfSize:13.0 weight:NSFontWeightMedium];
    _textView.textColor = [NSColor whiteColor];
    _textView.textContainerInset = NSMakeSize(0, 0);
    _textView.textContainer.lineFragmentPadding = 0;
    _textView.textContainer.widthTracksTextView = YES;
    _textView.verticallyResizable = YES;
    _textView.horizontallyResizable = NO;

    _scrollView = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 300, 18)];
    _scrollView.drawsBackground = NO;
    _scrollView.borderType = NSNoBorder;
    _scrollView.hasVerticalScroller = NO;
    _scrollView.hasHorizontalScroller = NO;
    _scrollView.autohidesScrollers = YES;
    _scrollView.documentView = _textView;
    _scrollView.translatesAutoresizingMaskIntoConstraints = NO;
    [_blurView addSubview:_scrollView];

    _scrollLeadingWithWaveform = [_scrollView.leadingAnchor constraintEqualToAnchor:_waveform.trailingAnchor constant:10.0];
    _scrollLeadingWithoutWaveform = [_scrollView.leadingAnchor constraintEqualToAnchor:_dotView.trailingAnchor constant:10.0];

    [NSLayoutConstraint activateConstraints:@[
        [_blurView.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
        [_blurView.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
        [_blurView.topAnchor constraintEqualToAnchor:self.topAnchor],
        [_blurView.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],

        [_dotView.leadingAnchor constraintEqualToAnchor:_blurView.leadingAnchor constant:15.0],
        [_dotView.topAnchor constraintEqualToAnchor:_blurView.topAnchor constant:15.0],
        [_dotView.widthAnchor constraintEqualToConstant:8.0],
        [_dotView.heightAnchor constraintEqualToConstant:8.0],

        [_waveform.leadingAnchor constraintEqualToAnchor:_dotView.trailingAnchor constant:9.0],
        [_waveform.centerYAnchor constraintEqualToAnchor:_dotView.centerYAnchor],
        [_waveform.widthAnchor constraintEqualToConstant:36.0],
        [_waveform.heightAnchor constraintEqualToConstant:18.0],

        _scrollLeadingWithWaveform,
        [_scrollView.trailingAnchor constraintEqualToAnchor:_blurView.trailingAnchor constant:-15.0],
        [_scrollView.topAnchor constraintEqualToAnchor:_blurView.topAnchor constant:10.0],
        [_scrollView.bottomAnchor constraintEqualToAnchor:_blurView.bottomAnchor constant:-10.0],
    ]];
}

- (NSSize)idealSize {
    return _cachedIdealSize;
}

- (void)configureDotColor:(NSColor *)color showWaveform:(BOOL)showWaveform level:(float)level text:(NSString *)text {
    _dotView.layer.backgroundColor = color.CGColor;
    _waveform.hidden = !showWaveform;
    _scrollLeadingWithWaveform.active = showWaveform;
    _scrollLeadingWithoutWaveform.active = !showWaveform;
    if (showWaveform) {
        [_waveform setLevel:level];
    }

    NSString *displayText = text ?: @"";
    if (![_textView.string isEqualToString:displayText]) {
        _textView.string = displayText;
    }

    CGFloat maxTextWidth = 440.0;
    CGFloat minTextWidth = 86.0;
    CGFloat maxTextHeight = 200.0;

    NSDictionary *attrs = @{NSFontAttributeName: _textView.font};
    CGFloat singleLineWidth = ceil([displayText sizeWithAttributes:attrs].width) + 4.0;
    BOOL hasNewline = ([displayText rangeOfString:@"\n"].location != NSNotFound);
    CGFloat targetTextWidth = hasNewline
        ? maxTextWidth
        : fmax(minTextWidth, fmin(maxTextWidth, singleLineWidth));

    // Measure wrapped height at targetTextWidth.
    _textView.frame = NSMakeRect(0, 0, targetTextWidth, 18.0);
    _textView.textContainer.containerSize = NSMakeSize(targetTextWidth, CGFLOAT_MAX);
    [_textView.layoutManager ensureLayoutForTextContainer:_textView.textContainer];
    NSRect used = [_textView.layoutManager usedRectForTextContainer:_textView.textContainer];
    CGFloat textHeight = fmax(18.0, fmin(maxTextHeight, ceil(used.size.height)));

    // Keep textView full height inside scrollView so auto-scroll reveals newest lines.
    CGFloat docHeight = fmax(textHeight, ceil(used.size.height));
    _textView.frame = NSMakeRect(0, 0, targetTextWidth, docHeight);
    if (displayText.length > 0) {
        [_textView scrollRangeToVisible:NSMakeRange(displayText.length, 0)];
    }

    CGFloat chromeWidth = showWaveform ? (15.0 + 8.0 + 9.0 + 36.0 + 10.0 + 15.0) : (15.0 + 8.0 + 10.0 + 15.0);
    CGFloat pillWidth = fmin(548.0, fmax(150.0, targetTextWidth + chromeWidth));
    CGFloat pillHeight = fmax(38.0, textHeight + 20.0);
    _cachedIdealSize = NSMakeSize(pillWidth, pillHeight);
}

@end

@implementation FloatingHUDController {
    NSPanel *_panel;
    HUDPillView *_pillView;
    dispatch_block_t _hideBlock;
}

- (void)showHidden {
    [self cancelAutoHide];
    [self hidePanel];
}

- (void)showDownloadingWithProgress:(double)progress status:(NSString *)status {
    [self cancelAutoHide];
    [self ensurePanel];
    int pct = (int)llround(progress * 100.0);
    NSString *msg = [NSString stringWithFormat:@"%@ (%d%%)", status, pct];
    [_pillView configureDotColor:[NSColor systemBlueColor] showWaveform:NO level:0 text:msg];
    [self layoutAndShow];
}

- (void)showListeningWithLevel:(float)level preview:(NSString *)preview {
    [self showListeningWithLevel:level preview:preview locked:NO];
}

- (void)showListeningWithLevel:(float)level preview:(NSString *)preview locked:(BOOL)locked {
    [self cancelAutoHide];
    [self ensurePanel];
    NSString *fallback = locked ? @"Hands-Free Locked — Tap ⌥ to finish" : @"Listening…";
    NSString *text = preview.length > 0 ? preview : fallback;
    NSColor *dotColor = locked ? [NSColor systemGreenColor] : [NSColor systemRedColor];
    [_pillView configureDotColor:dotColor showWaveform:YES level:level text:text];
    [self layoutAndShow];
}

- (void)showTranscribing {
    [self cancelAutoHide];
    [self ensurePanel];
    NSColor *amber = [NSColor colorWithCalibratedRed:1.0 green:0.76 blue:0.2 alpha:1.0];
    [_pillView configureDotColor:amber showWaveform:NO level:0 text:@"Transcribing…"];
    [self layoutAndShow];
}

- (void)showError:(NSString *)message {
    [self cancelAutoHide];
    [self ensurePanel];
    [_pillView configureDotColor:[NSColor systemOrangeColor] showWaveform:NO level:0 text:message];
    [self layoutAndShow];

    __weak typeof(self) weakSelf = self;
    dispatch_block_t block = dispatch_block_create(0, ^{
        [weakSelf hidePanel];
    });
    _hideBlock = block;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), block);
}

- (void)cancelAutoHide {
    if (_hideBlock) {
        dispatch_block_cancel(_hideBlock);
        _hideBlock = nil;
    }
}

- (void)ensurePanel {
    if (_panel) return;
    _pillView = [[HUDPillView alloc] initWithFrame:NSMakeRect(0, 0, 220, 38)];
    _panel = [[NSPanel alloc] initWithContentRect:_pillView.frame
                                        styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
                                          backing:NSBackingStoreBuffered
                                            defer:NO];
    _panel.floatingPanel = YES;
    _panel.level = NSStatusWindowLevel;
    _panel.backgroundColor = [NSColor clearColor];
    _panel.opaque = NO;
    _panel.hasShadow = YES;
    _panel.ignoresMouseEvents = YES;
    _panel.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces |
                                NSWindowCollectionBehaviorFullScreenAuxiliary |
                                NSWindowCollectionBehaviorIgnoresCycle;
    _panel.contentView = _pillView;
    _panel.alphaValue = 0.0;
}

- (void)layoutAndShow {
    NSSize size = _pillView.idealSize;
    NSScreen *screen = [self activeScreen] ?: [NSScreen mainScreen];
    NSRect visible = screen ? screen.visibleFrame : NSMakeRect(0, 0, 1280, 800);

    CGFloat x = round(NSMidX(visible) - size.width / 2.0);
    CGFloat y = round(NSMinY(visible) + 26.0);
    [_panel setFrame:NSMakeRect(x, y, size.width, size.height) display:YES];

    if (!_panel.isVisible) {
        [_panel orderFrontRegardless];
    }
    if (_panel.alphaValue < 1.0) {
        [NSAnimationContext runAnimationGroup:^(NSAnimationContext *ctx) {
            ctx.duration = 0.12;
            self->_panel.animator.alphaValue = 1.0;
        }];
    }
}

- (void)hidePanel {
    if (!_panel || !_panel.isVisible) return;
    NSPanel *panel = _panel;
    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *ctx) {
        ctx.duration = 0.14;
        panel.animator.alphaValue = 0.0;
    } completionHandler:^{
        dispatch_async(dispatch_get_main_queue(), ^{
            if (panel.alphaValue == 0.0) {
                [panel orderOut:nil];
            }
        });
    }];
}

- (nullable NSScreen *)activeScreen {
    NSPoint mouse = [NSEvent mouseLocation];
    for (NSScreen *s in [NSScreen screens]) {
        if (NSPointInRect(mouse, s.frame)) return s;
    }
    return nil;
}

@end
