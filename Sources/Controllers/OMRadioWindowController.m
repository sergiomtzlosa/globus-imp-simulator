#import "OMRadioWindowController.h"
#import "OMLocalization.h"

#pragma mark - Wrapping label

/// NSTextField does not recompute its intrinsic height for wrapped text unless
/// preferredMaxLayoutWidth tracks the width Auto Layout gives it. The radio
/// rows are resizable, so keep that value in sync on every layout pass.
@interface OMRadioWrappingLabel : NSTextField
@end

@implementation OMRadioWrappingLabel

- (instancetype)initWithFrame:(NSRect)frameRect {
    self = [super initWithFrame:frameRect];
    if (self) {
        self.maximumNumberOfLines = 0;
        self.lineBreakMode = NSLineBreakByWordWrapping;
        self.cell.wraps = YES;
        self.cell.scrollable = NO;
        self.selectable = YES;
        self.editable = NO;
        self.bezeled = NO;
        self.drawsBackground = NO;
    }
    return self;
}

- (NSSize)intrinsicContentSize {
    CGFloat width = self.preferredMaxLayoutWidth;
    if (width <= 0.0) width = NSWidth(self.bounds);
    if (width <= 0.0) return [super intrinsicContentSize];

    NSSize size = [self.cell cellSizeForBounds:NSMakeRect(0.0, 0.0, width, CGFLOAT_MAX)];
    return NSMakeSize(NSViewNoIntrinsicMetric, ceil(size.height));
}

- (void)layout {
    [super layout];
    CGFloat width = NSWidth(self.bounds);
    if (width > 0.0 && fabs(width - self.preferredMaxLayoutWidth) > 0.5) {
        self.preferredMaxLayoutWidth = width;
        [self invalidateIntrinsicContentSize];
    }
}

@end

#pragma mark - Flipped stack

/// A scroll view's document view lives in an unflipped coordinate space, so a
/// plain stack would start at the bottom. Flipping it puts the first
/// transmission at the top of the window.
@interface OMRadioStackView : NSStackView
@end

@implementation OMRadioStackView
- (BOOL)isFlipped { return YES; }
@end

#pragma mark - Turn row

@interface OMRadioTurnView : NSView
@property (nonatomic, strong) NSImageView *portraitView;
@property (nonatomic, strong) NSTextField *speakerLabel;
@property (nonatomic, strong) NSTextField *roleLabel;
@property (nonatomic, strong) NSTextField *timeLabel;
@property (nonatomic, strong) NSTextField *channelLabel;
@property (nonatomic, strong) NSTextField *russianLabel;
@property (nonatomic, strong) NSTextField *englishLabel;
@property (nonatomic, assign) BOOL gagarinTurn;
- (instancetype)initWithTurn:(OMRadioTurn *)turn portrait:(NSImage *)portrait;
@end

@implementation OMRadioTurnView

- (instancetype)initWithTurn:(OMRadioTurn *)turn portrait:(NSImage *)portrait {
    self = [super initWithFrame:NSZeroRect];
    if (!self) return nil;

    self.translatesAutoresizingMaskIntoConstraints = NO;
    self.wantsLayer = YES;
    self.gagarinTurn = [turn.speaker isEqualToString:@"gagarin"];
    [self setAccessibilityElement:YES];
    [self setAccessibilityRole:NSAccessibilityGroupRole];
    [self setAccessibilityIdentifier:@"radioTurnRow"];

    NSString *speakerKey = [NSString stringWithFormat:@"radio.speaker.%@", turn.speaker];
    NSString *speakerName = OMLoc(speakerKey);
    if ([speakerName isEqualToString:speakerKey]) speakerName = turn.speaker.capitalizedString;
    NSString *roleKey = [NSString stringWithFormat:@"radio.role.%@", turn.speaker];
    NSString *roleName = OMLoc(roleKey);
    if ([roleName isEqualToString:roleKey]) roleName = turn.channel;
    [self setAccessibilityLabel:[NSString stringWithFormat:@"%@, %@", speakerName, turn.missionTime]];

    _portraitView = [[NSImageView alloc] initWithFrame:NSZeroRect];
    _portraitView.translatesAutoresizingMaskIntoConstraints = NO;
    _portraitView.image = portrait;
    _portraitView.imageScaling = NSImageScaleProportionallyUpOrDown;
    _portraitView.wantsLayer = YES;
    _portraitView.layer.cornerRadius = 8.0;
    _portraitView.layer.masksToBounds = YES;
    _portraitView.layer.borderWidth = 1.0;
    _portraitView.layer.borderColor = [[NSColor separatorColor] colorWithAlphaComponent:0.65].CGColor;
    [_portraitView setAccessibilityIdentifier:@"radioPortrait"];
    [_portraitView setAccessibilityLabel:speakerName];
    [self addSubview:_portraitView];

    _speakerLabel = [NSTextField labelWithString:speakerName];
    _speakerLabel.translatesAutoresizingMaskIntoConstraints = NO;
    _speakerLabel.font = [NSFont systemFontOfSize:14.0 weight:NSFontWeightSemibold];
    _speakerLabel.textColor = [NSColor labelColor];
    _speakerLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    _speakerLabel.maximumNumberOfLines = 1;
    [_speakerLabel setAccessibilityIdentifier:@"radioSpeaker"];
    [_speakerLabel setContentCompressionResistancePriority:NSLayoutPriorityDefaultHigh
                                            forOrientation:NSLayoutConstraintOrientationHorizontal];
    [self addSubview:_speakerLabel];

    _roleLabel = [NSTextField labelWithString:roleName];
    _roleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    _roleLabel.font = [NSFont systemFontOfSize:11.0];
    _roleLabel.textColor = [NSColor secondaryLabelColor];
    _roleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    _roleLabel.maximumNumberOfLines = 1;
    [_roleLabel setAccessibilityIdentifier:@"radioRole"];
    [_roleLabel setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow
                                         forOrientation:NSLayoutConstraintOrientationHorizontal];
    [self addSubview:_roleLabel];

    _channelLabel = [NSTextField labelWithString:[turn.channel isEqualToString:@"HF"]
                                                 ? OMLoc(@"radio.channel.hf") : OMLoc(@"radio.channel.vhf")];
    _channelLabel.translatesAutoresizingMaskIntoConstraints = NO;
    _channelLabel.font = [NSFont systemFontOfSize:10.0 weight:NSFontWeightSemibold];
    _channelLabel.textColor = [turn.channel isEqualToString:@"HF"]
        ? [NSColor controlAccentColor] : [NSColor tertiaryLabelColor];
    _channelLabel.alignment = NSTextAlignmentRight;
    [_channelLabel setAccessibilityIdentifier:@"radioChannel"];
    [self addSubview:_channelLabel];

    _timeLabel = [NSTextField labelWithString:turn.missionTime];
    _timeLabel.translatesAutoresizingMaskIntoConstraints = NO;
    _timeLabel.font = [NSFont monospacedDigitSystemFontOfSize:12.0 weight:NSFontWeightMedium];
    _timeLabel.textColor = [NSColor secondaryLabelColor];
    _timeLabel.alignment = NSTextAlignmentRight;
    [_timeLabel setAccessibilityIdentifier:@"radioTime"];
    [self addSubview:_timeLabel];

    _russianLabel = [[OMRadioWrappingLabel alloc] initWithFrame:NSZeroRect];
    _russianLabel.translatesAutoresizingMaskIntoConstraints = NO;
    _russianLabel.font = [NSFont systemFontOfSize:13.0];
    _russianLabel.textColor = [NSColor labelColor];
    _russianLabel.stringValue = turn.russianText;
    [_russianLabel setAccessibilityIdentifier:@"radioRussian"];
    [_russianLabel setAccessibilityLabel:turn.russianText];
    [self addSubview:_russianLabel];

    _englishLabel = [[OMRadioWrappingLabel alloc] initWithFrame:NSZeroRect];
    _englishLabel.translatesAutoresizingMaskIntoConstraints = NO;
    _englishLabel.font = [NSFont systemFontOfSize:12.5];
    _englishLabel.textColor = [NSColor secondaryLabelColor];
    _englishLabel.stringValue = turn.englishText;
    [_englishLabel setAccessibilityIdentifier:@"radioEnglish"];
    [_englishLabel setAccessibilityLabel:turn.englishText];
    [self addSubview:_englishLabel];

    NSBox *separator = [[NSBox alloc] initWithFrame:NSZeroRect];
    separator.boxType = NSBoxSeparator;
    separator.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:separator];

    NSLayoutConstraint *contentBottom = [_englishLabel.bottomAnchor constraintEqualToAnchor:self.bottomAnchor
                                                                                  constant:-14.0];
    contentBottom.priority = NSLayoutPriorityDefaultHigh + 1;

    [NSLayoutConstraint activateConstraints:@[
        [_portraitView.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:20.0],
        [_portraitView.topAnchor constraintEqualToAnchor:self.topAnchor constant:16.0],
        [_portraitView.widthAnchor constraintEqualToConstant:64.0],
        [_portraitView.heightAnchor constraintEqualToConstant:64.0],
        [_portraitView.bottomAnchor constraintLessThanOrEqualToAnchor:self.bottomAnchor constant:-16.0],

        [_speakerLabel.leadingAnchor constraintEqualToAnchor:_portraitView.trailingAnchor constant:14.0],
        [_speakerLabel.topAnchor constraintEqualToAnchor:self.topAnchor constant:15.0],
        [_timeLabel.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-20.0],
        [_timeLabel.firstBaselineAnchor constraintEqualToAnchor:_speakerLabel.firstBaselineAnchor],
        [_channelLabel.trailingAnchor constraintEqualToAnchor:_timeLabel.leadingAnchor constant:-8.0],
        [_channelLabel.firstBaselineAnchor constraintEqualToAnchor:_speakerLabel.firstBaselineAnchor],
        [_roleLabel.leadingAnchor constraintEqualToAnchor:_speakerLabel.trailingAnchor constant:8.0],
        [_roleLabel.firstBaselineAnchor constraintEqualToAnchor:_speakerLabel.firstBaselineAnchor],
        [_roleLabel.trailingAnchor constraintLessThanOrEqualToAnchor:_channelLabel.leadingAnchor constant:-8.0],

        [_russianLabel.leadingAnchor constraintEqualToAnchor:_speakerLabel.leadingAnchor],
        [_russianLabel.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-20.0],
        [_russianLabel.topAnchor constraintEqualToAnchor:_speakerLabel.bottomAnchor constant:6.0],

        [_englishLabel.leadingAnchor constraintEqualToAnchor:_speakerLabel.leadingAnchor],
        [_englishLabel.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-20.0],
        [_englishLabel.topAnchor constraintEqualToAnchor:_russianLabel.bottomAnchor constant:3.0],
        contentBottom,

        [separator.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:20.0],
        [separator.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-20.0],
        [separator.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
        [separator.heightAnchor constraintEqualToConstant:1.0],
    ]];

    return self;
}

- (BOOL)wantsUpdateLayer { return YES; }

- (void)updateLayer {
    NSColor *fill = self.gagarinTurn
        ? [[NSColor controlAccentColor] colorWithAlphaComponent:0.07]
        : [[NSColor controlBackgroundColor] colorWithAlphaComponent:0.20];
    self.layer.backgroundColor = fill.CGColor;
}

- (void)viewDidChangeEffectiveAppearance {
    [super viewDidChangeEffectiveAppearance];
    self.portraitView.layer.borderColor = [[NSColor separatorColor] colorWithAlphaComponent:0.65].CGColor;
    [self setNeedsDisplay:YES];
}

@end

#pragma mark - Window controller

@interface OMRadioWindowController ()
@property (nonatomic, strong, readwrite, nullable) OMRadioTranscript *transcript;
@property (nonatomic, strong, readwrite) NSScrollView *scrollView;
@property (nonatomic, copy, readwrite) NSArray<NSView *> *turnViews;
@property (nonatomic, strong) OMRadioStackView *stackView;
@property (nonatomic, strong) NSTextField *titleLabel;
@property (nonatomic, strong) NSTextField *subtitleLabel;
@property (nonatomic, strong) NSTextField *timeNoteLabel;
@property (nonatomic, strong) NSTextField *sourceLabel;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSImage *> *portraitCache;
@end

@implementation OMRadioWindowController

- (instancetype)init {
    return [self initWithTranscript:[OMRadioTranscript transcriptFromBundle:[NSBundle mainBundle]]];
}

- (instancetype)initWithTranscript:(nullable OMRadioTranscript *)transcript {
    NSRect frame = NSMakeRect(0.0, 0.0, 900.0, 700.0);
    NSWindow *window = [[NSWindow alloc] initWithContentRect:frame
                                                    styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                                                            | NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable
                                                      backing:NSBackingStoreBuffered
                                                        defer:NO];
    [window center];
    window.minSize = NSMakeSize(640.0, 460.0);
    window.releasedWhenClosed = NO;
    [window setAccessibilityIdentifier:@"radioWindow"];

    self = [super initWithWindow:window];
    if (self) {
        _transcript = transcript;
        _portraitCache = [NSMutableDictionary dictionary];
        [self buildUI];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(languageDidChange:)
                                                     name:OMLanguageDidChangeNotification
                                                   object:nil];
        [self applyLocalization];
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

#pragma mark - UI

- (void)buildUI {
    NSView *content = self.window.contentView;
    content.wantsLayer = YES;

    self.titleLabel = [NSTextField labelWithString:@""];
    self.titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.titleLabel.font = [NSFont systemFontOfSize:24.0 weight:NSFontWeightBold];
    self.titleLabel.textColor = [NSColor labelColor];
    [self.titleLabel setAccessibilityIdentifier:@"radioTitle"];

    self.subtitleLabel = [NSTextField labelWithString:@""];
    self.subtitleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.subtitleLabel.font = [NSFont systemFontOfSize:13.0];
    self.subtitleLabel.textColor = [NSColor secondaryLabelColor];
    [self.subtitleLabel setAccessibilityIdentifier:@"radioSubtitle"];

    self.timeNoteLabel = [NSTextField labelWithString:@""];
    self.timeNoteLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.timeNoteLabel.font = [NSFont systemFontOfSize:11.0];
    self.timeNoteLabel.textColor = [NSColor tertiaryLabelColor];
    [self.timeNoteLabel setAccessibilityIdentifier:@"radioTimeNote"];

    self.sourceLabel = [[OMRadioWrappingLabel alloc] initWithFrame:NSZeroRect];
    self.sourceLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.sourceLabel.font = [NSFont systemFontOfSize:11.0];
    self.sourceLabel.textColor = [NSColor tertiaryLabelColor];
    [self.sourceLabel setAccessibilityIdentifier:@"radioSource"];

    NSStackView *header = [NSStackView stackViewWithViews:@[
        self.titleLabel, self.subtitleLabel, self.timeNoteLabel, self.sourceLabel
    ]];
    header.translatesAutoresizingMaskIntoConstraints = NO;
    header.orientation = NSUserInterfaceLayoutOrientationVertical;
    header.alignment = NSLayoutAttributeLeading;
    header.spacing = 4.0;
    [header setAccessibilityIdentifier:@"radioHeader"];
    [content addSubview:header];

    // A wrapping NSTextField has no intrinsic width, so pin the source note to
    // the header width and let its height follow the wrapped text.
    [self.sourceLabel.widthAnchor constraintEqualToAnchor:header.widthAnchor].active = YES;

    NSBox *headerSeparator = [[NSBox alloc] initWithFrame:NSZeroRect];
    headerSeparator.boxType = NSBoxSeparator;
    headerSeparator.translatesAutoresizingMaskIntoConstraints = NO;
    [content addSubview:headerSeparator];

    self.scrollView = [[NSScrollView alloc] initWithFrame:NSZeroRect];
    self.scrollView.translatesAutoresizingMaskIntoConstraints = NO;
    self.scrollView.hasVerticalScroller = YES;
    self.scrollView.hasHorizontalScroller = NO;
    self.scrollView.autohidesScrollers = NO;
    self.scrollView.borderType = NSNoBorder;
    self.scrollView.drawsBackground = YES;
    self.scrollView.backgroundColor = [NSColor windowBackgroundColor];
    [self.scrollView setAccessibilityIdentifier:@"radioScrollView"];
    [content addSubview:self.scrollView];

    self.stackView = [[OMRadioStackView alloc] initWithFrame:NSZeroRect];
    self.stackView.translatesAutoresizingMaskIntoConstraints = NO;
    self.stackView.orientation = NSUserInterfaceLayoutOrientationVertical;
    self.stackView.alignment = NSLayoutAttributeLeading;
    self.stackView.spacing = 0.0;
    [self.stackView setAccessibilityIdentifier:@"radioTranscript"];
    self.scrollView.documentView = self.stackView;

    [NSLayoutConstraint activateConstraints:@[
        [header.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:24.0],
        [header.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-24.0],
        [header.topAnchor constraintEqualToAnchor:content.topAnchor constant:20.0],

        [headerSeparator.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:24.0],
        [headerSeparator.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-24.0],
        [headerSeparator.topAnchor constraintEqualToAnchor:header.bottomAnchor constant:12.0],
        [headerSeparator.heightAnchor constraintEqualToConstant:1.0],

        [self.scrollView.leadingAnchor constraintEqualToAnchor:content.leadingAnchor],
        [self.scrollView.trailingAnchor constraintEqualToAnchor:content.trailingAnchor],
        [self.scrollView.topAnchor constraintEqualToAnchor:headerSeparator.bottomAnchor],
        [self.scrollView.bottomAnchor constraintEqualToAnchor:content.bottomAnchor],

        [self.stackView.widthAnchor constraintEqualToAnchor:self.scrollView.contentView.widthAnchor],
    ]];
}

#pragma mark - Content

- (void)applyLocalization {
    self.window.title = OMLoc(@"radio.windowTitle");
    self.titleLabel.stringValue = OMLoc(@"radio.title");
    self.subtitleLabel.stringValue = OMLoc(@"radio.subtitle");
    self.timeNoteLabel.stringValue = OMLoc(@"radio.timeNote");
    self.sourceLabel.stringValue = self.transcript
        ? OMLocFormat(@"radio.source", (unsigned long)self.transcript.turns.count)
        : OMLoc(@"radio.unavailable");
    [self rebuildTurns];
}

- (void)rebuildTurns {
    for (NSView *view in [self.stackView.arrangedSubviews copy]) {
        [self.stackView removeArrangedSubview:view];
        [view removeFromSuperview];
    }

    NSMutableArray<NSView *> *views = [NSMutableArray array];
    if (!self.transcript) {
        NSView *container = [[NSView alloc] initWithFrame:NSZeroRect];
        container.translatesAutoresizingMaskIntoConstraints = NO;
        NSTextField *error = [NSTextField labelWithString:OMLoc(@"radio.unavailable")];
        error.translatesAutoresizingMaskIntoConstraints = NO;
        error.font = [NSFont systemFontOfSize:13.0];
        error.textColor = [NSColor secondaryLabelColor];
        error.maximumNumberOfLines = 0;
        error.lineBreakMode = NSLineBreakByWordWrapping;
        [container addSubview:error];
        [self.stackView addArrangedSubview:container];
        [NSLayoutConstraint activateConstraints:@[
            [container.widthAnchor constraintEqualToAnchor:self.stackView.widthAnchor],
            [error.leadingAnchor constraintEqualToAnchor:container.leadingAnchor constant:24.0],
            [error.trailingAnchor constraintEqualToAnchor:container.trailingAnchor constant:-24.0],
            [error.topAnchor constraintEqualToAnchor:container.topAnchor constant:24.0],
            [error.bottomAnchor constraintEqualToAnchor:container.bottomAnchor constant:-24.0],
        ]];
        [views addObject:container];
    } else {
        for (OMRadioTurn *turn in self.transcript.turns) {
            OMRadioTurnView *row = [[OMRadioTurnView alloc] initWithTurn:turn
                                                               portrait:[self portraitForSpeaker:turn.speaker]];
            [self.stackView addArrangedSubview:row];
            [row.widthAnchor constraintEqualToAnchor:self.stackView.widthAnchor].active = YES;
            [views addObject:row];
        }
    }

    self.turnViews = views;
    [self.window.contentView layoutSubtreeIfNeeded];
    [self.scrollView.contentView scrollToPoint:NSZeroPoint];
    [self.scrollView reflectScrolledClipView:self.scrollView.contentView];
}

- (NSImage *)portraitForSpeaker:(NSString *)speaker {
    NSDictionary<NSString *, NSString *> *files = @{
        @"gagarin": @"gagarin",
        @"korolev": @"korolev",
        @"kamanin": @"kamanin",
        @"popovich": @"popovich",
        @"rudnev": @"rudnev",
        @"gallay": @"gallay",
        @"bikov": @"ground",
        @"seleznev": @"ground",
        @"titarev": @"ground",
        @"karpenko": @"ground",
        @"kadushkin": @"ground",
        @"khoroshilov": @"ground",
    };
    NSString *file = files[speaker] ?: @"ground";
    NSImage *cached = self.portraitCache[file];
    if (cached) return cached;

    NSURL *url = [[NSBundle mainBundle] URLForResource:[@"radio-" stringByAppendingString:file]
                                          withExtension:@"jpg"];
    NSImage *image = url ? [[NSImage alloc] initWithContentsOfURL:url] : nil;
    if (!image) image = [NSImage imageNamed:NSImageNameUser];
    self.portraitCache[file] = image;
    return image;
}

- (void)languageDidChange:(NSNotification *)notification {
    (void)notification;
    [self applyLocalization];
}

@end
