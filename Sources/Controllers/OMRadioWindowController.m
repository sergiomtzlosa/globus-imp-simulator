#import "OMRadioWindowController.h"
#import "OMLocalization.h"
#import <AVFoundation/AVFoundation.h>
#import <math.h>

static NSString *OMRadioClockString(double seconds);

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

#pragma mark - Phase header

@interface OMRadioPhaseView : NSView
- (instancetype)initWithTitle:(NSString *)title sourceURL:(nullable NSString *)sourceURL;
@end

@implementation OMRadioPhaseView

- (instancetype)initWithTitle:(NSString *)title sourceURL:(nullable NSString *)sourceURL {
    self = [super initWithFrame:NSZeroRect];
    if (!self) return nil;

    self.translatesAutoresizingMaskIntoConstraints = NO;
    self.wantsLayer = YES;
    [self setAccessibilityElement:YES];
    [self setAccessibilityRole:NSAccessibilityGroupRole];
    [self setAccessibilityIdentifier:@"radioPhaseHeader"];
    [self setAccessibilityLabel:title];
    self.toolTip = sourceURL;

    NSTextField *label = [NSTextField labelWithString:title];
    label.translatesAutoresizingMaskIntoConstraints = NO;
    label.font = [NSFont systemFontOfSize:12.0 weight:NSFontWeightSemibold];
    label.textColor = [NSColor secondaryLabelColor];
    label.lineBreakMode = NSLineBreakByTruncatingTail;
    label.maximumNumberOfLines = 1;
    [label setAccessibilityIdentifier:@"radioPhaseTitle"];
    [self addSubview:label];

    NSBox *separator = [[NSBox alloc] initWithFrame:NSZeroRect];
    separator.boxType = NSBoxSeparator;
    separator.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:separator];

    [NSLayoutConstraint activateConstraints:@[
        [label.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:20.0],
        [label.trailingAnchor constraintLessThanOrEqualToAnchor:self.trailingAnchor constant:-20.0],
        [label.topAnchor constraintEqualToAnchor:self.topAnchor constant:20.0],
        [label.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-8.0],

        [separator.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:20.0],
        [separator.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-20.0],
        [separator.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
        [separator.heightAnchor constraintEqualToConstant:1.0],
    ]];

    return self;
}

- (BOOL)wantsUpdateLayer { return YES; }

- (void)updateLayer {
    self.layer.backgroundColor = [[NSColor controlBackgroundColor] colorWithAlphaComponent:0.35].CGColor;
}

@end

#pragma mark - Audio panel

@interface OMRadioAudioPanelView : NSView
@end

@implementation OMRadioAudioPanelView

- (instancetype)initWithFrame:(NSRect)frameRect {
    self = [super initWithFrame:frameRect];
    if (self) {
        self.wantsLayer = YES;
        self.layer.cornerRadius = 8.0;
        self.layer.borderWidth = 1.0;
        [self setAccessibilityElement:YES];
        [self setAccessibilityRole:NSAccessibilityGroupRole];
        [self setAccessibilityIdentifier:@"radioAudioPlayer"];
    }
    return self;
}

- (BOOL)wantsUpdateLayer { return YES; }

- (void)updateLayer {
    self.layer.backgroundColor = [[NSColor controlBackgroundColor] colorWithAlphaComponent:0.35].CGColor;
    self.layer.borderColor = [[NSColor separatorColor] colorWithAlphaComponent:0.55].CGColor;
}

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

    NSString *channelKey = [NSString stringWithFormat:@"radio.channel.%@", turn.channel.lowercaseString];
    NSString *channelName = OMLoc(channelKey);
    if ([channelName isEqualToString:channelKey]) channelName = turn.channel;
    _channelLabel = [NSTextField labelWithString:channelName];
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
@property (nonatomic, copy, readwrite) NSArray<NSView *> *phaseViews;
@property (nonatomic, copy, readwrite) NSArray<NSView *> *turnViews;
@property (nonatomic, strong) OMRadioStackView *stackView;
@property (nonatomic, strong) NSTextField *titleLabel;
@property (nonatomic, strong) NSTextField *subtitleLabel;
@property (nonatomic, strong) NSTextField *timeNoteLabel;
@property (nonatomic, strong) NSTextField *sourceLabel;
@property (nonatomic, strong, nullable) AVPlayer *audioPlayer;
@property (nonatomic, strong, nullable) id audioTimeObserver;
@property (nonatomic, strong, nullable) OMRadioAudioPanelView *audioPanel;
@property (nonatomic, strong) NSTextField *audioTitleLabel;
@property (nonatomic, strong) NSTextField *audioCreditLabel;
@property (nonatomic, strong) NSTextField *audioTimeLabel;
@property (nonatomic, strong) NSButton *audioPlayButton;
@property (nonatomic, strong) NSButton *audioSourceButton;
@property (nonatomic, strong) NSSlider *audioScrubber;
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
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(radioWindowWillClose:)
                                                     name:NSWindowWillCloseNotification
                                                   object:window];
        [self applyLocalization];
    }
    return self;
}

- (void)dealloc {
    if (_audioTimeObserver) {
        [_audioPlayer removeTimeObserver:_audioTimeObserver];
        _audioTimeObserver = nil;
    }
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

    OMRadioAudioPanelView *audioPanel = [self buildAudioPanel];

    NSMutableArray<NSLayoutConstraint *> *constraints = [NSMutableArray arrayWithArray:@[
        [header.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:24.0],
        [header.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-24.0],
        [header.topAnchor constraintEqualToAnchor:content.topAnchor constant:20.0],

        [headerSeparator.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:24.0],
        [headerSeparator.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-24.0],
        [headerSeparator.topAnchor constraintEqualToAnchor:header.bottomAnchor constant:12.0],
        [headerSeparator.heightAnchor constraintEqualToConstant:1.0],

        [self.scrollView.leadingAnchor constraintEqualToAnchor:content.leadingAnchor],
        [self.scrollView.trailingAnchor constraintEqualToAnchor:content.trailingAnchor],
        [self.scrollView.bottomAnchor constraintEqualToAnchor:content.bottomAnchor],

        [self.stackView.widthAnchor constraintEqualToAnchor:self.scrollView.contentView.widthAnchor],
    ]];

    if (audioPanel) {
        [content addSubview:audioPanel];
        [constraints addObjectsFromArray:@[
            [audioPanel.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:24.0],
            [audioPanel.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-24.0],
            [audioPanel.topAnchor constraintEqualToAnchor:headerSeparator.bottomAnchor constant:12.0],
            [self.scrollView.topAnchor constraintEqualToAnchor:audioPanel.bottomAnchor constant:12.0],
        ]];
    } else {
        [constraints addObject:[self.scrollView.topAnchor constraintEqualToAnchor:headerSeparator.bottomAnchor]];
    }

    [NSLayoutConstraint activateConstraints:constraints];
}

- (nullable OMRadioAudioPanelView *)buildAudioPanel {
    NSURL *audioURL = self.transcript.audioURL;
    if (!audioURL) return nil;

    AVPlayerItem *item = [AVPlayerItem playerItemWithURL:audioURL];
    self.audioPlayer = [AVPlayer playerWithPlayerItem:item];
    self.audioPlayer.actionAtItemEnd = AVPlayerActionAtItemEndPause;

    __weak typeof(self) weakSelf = self;
    self.audioTimeObserver = [self.audioPlayer addPeriodicTimeObserverForInterval:CMTimeMakeWithSeconds(0.25, NSEC_PER_SEC)
                                                                           queue:dispatch_get_main_queue()
                                                                      usingBlock:^(CMTime time) {
        [weakSelf updateAudioProgress];
    }];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(audioDidFinish:)
                                                 name:AVPlayerItemDidPlayToEndTimeNotification
                                               object:item];

    OMRadioAudioPanelView *panel = [[OMRadioAudioPanelView alloc] initWithFrame:NSZeroRect];
    panel.translatesAutoresizingMaskIntoConstraints = NO;

    self.audioTitleLabel = [NSTextField labelWithString:@""];
    self.audioTitleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.audioTitleLabel.font = [NSFont systemFontOfSize:12.0 weight:NSFontWeightSemibold];
    self.audioTitleLabel.textColor = [NSColor labelColor];
    [self.audioTitleLabel setAccessibilityIdentifier:@"radioAudioTitle"];
    [self.audioTitleLabel setContentHuggingPriority:NSLayoutPriorityDefaultHigh
                                     forOrientation:NSLayoutConstraintOrientationHorizontal];

    self.audioCreditLabel = [NSTextField labelWithString:@""];
    self.audioCreditLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.audioCreditLabel.font = [NSFont systemFontOfSize:11.0];
    self.audioCreditLabel.textColor = [NSColor secondaryLabelColor];
    self.audioCreditLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    self.audioCreditLabel.maximumNumberOfLines = 1;
    [self.audioCreditLabel setAccessibilityIdentifier:@"radioAudioCredit"];
    [self.audioCreditLabel setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow
                                                    forOrientation:NSLayoutConstraintOrientationHorizontal];

    self.audioSourceButton = [NSButton buttonWithTitle:@"" target:self action:@selector(openAudioSource:)];
    self.audioSourceButton.translatesAutoresizingMaskIntoConstraints = NO;
    self.audioSourceButton.bezelStyle = NSBezelStyleInline;
    self.audioSourceButton.bordered = NO;
    self.audioSourceButton.contentTintColor = [NSColor controlAccentColor];
    self.audioSourceButton.font = [NSFont systemFontOfSize:11.0];
    [self.audioSourceButton setAccessibilityIdentifier:@"radioAudioSource"];

    NSStackView *metaRow = [NSStackView stackViewWithViews:@[
        self.audioTitleLabel, self.audioCreditLabel, self.audioSourceButton
    ]];
    metaRow.translatesAutoresizingMaskIntoConstraints = NO;
    metaRow.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    metaRow.alignment = NSLayoutAttributeCenterY;
    metaRow.spacing = 8.0;
    [panel addSubview:metaRow];

    self.audioPlayButton = [NSButton buttonWithTitle:@"" target:self action:@selector(toggleAudioPlayback:)];
    self.audioPlayButton.translatesAutoresizingMaskIntoConstraints = NO;
    self.audioPlayButton.bezelStyle = NSBezelStyleRounded;
    [self.audioPlayButton setAccessibilityIdentifier:@"radioAudioPlayButton"];
    [self.audioPlayButton.widthAnchor constraintGreaterThanOrEqualToConstant:68.0].active = YES;

    self.audioScrubber = [NSSlider sliderWithValue:0.0
                                          minValue:0.0
                                          maxValue:1.0
                                            target:self
                                            action:@selector(audioScrubberChanged:)];
    self.audioScrubber.translatesAutoresizingMaskIntoConstraints = NO;
    self.audioScrubber.continuous = YES;
    [self.audioScrubber setAccessibilityIdentifier:@"radioAudioScrubber"];
    [self.audioScrubber.widthAnchor constraintGreaterThanOrEqualToConstant:160.0].active = YES;

    self.audioTimeLabel = [NSTextField labelWithString:@""];
    self.audioTimeLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.audioTimeLabel.font = [NSFont monospacedDigitSystemFontOfSize:11.0 weight:NSFontWeightRegular];
    self.audioTimeLabel.textColor = [NSColor secondaryLabelColor];
    self.audioTimeLabel.alignment = NSTextAlignmentRight;
    [self.audioTimeLabel setAccessibilityIdentifier:@"radioAudioTime"];
    [self.audioTimeLabel.widthAnchor constraintEqualToConstant:88.0].active = YES;

    NSStackView *controlRow = [NSStackView stackViewWithViews:@[
        self.audioPlayButton, self.audioScrubber, self.audioTimeLabel
    ]];
    controlRow.translatesAutoresizingMaskIntoConstraints = NO;
    controlRow.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    controlRow.alignment = NSLayoutAttributeCenterY;
    controlRow.spacing = 10.0;
    [panel addSubview:controlRow];

    [NSLayoutConstraint activateConstraints:@[
        [metaRow.leadingAnchor constraintEqualToAnchor:panel.leadingAnchor constant:14.0],
        [metaRow.trailingAnchor constraintLessThanOrEqualToAnchor:panel.trailingAnchor constant:-14.0],
        [metaRow.topAnchor constraintEqualToAnchor:panel.topAnchor constant:10.0],

        [controlRow.leadingAnchor constraintEqualToAnchor:panel.leadingAnchor constant:14.0],
        [controlRow.trailingAnchor constraintEqualToAnchor:panel.trailingAnchor constant:-14.0],
        [controlRow.topAnchor constraintEqualToAnchor:metaRow.bottomAnchor constant:8.0],
        [controlRow.bottomAnchor constraintEqualToAnchor:panel.bottomAnchor constant:-12.0],
    ]];

    self.audioPanel = panel;
    return panel;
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

    if (self.audioPanel) {
        self.audioTitleLabel.stringValue = OMLoc(@"radio.audio.title");
        self.audioCreditLabel.stringValue = self.transcript.audioCredit;
        [self.audioSourceButton setTitle:OMLoc(@"radio.audio.source")];
        self.audioSourceButton.toolTip = self.transcript.audioSourceURL;
        [self.audioPanel setAccessibilityLabel:OMLoc(@"radio.audio.title")];
        [self.audioScrubber setAccessibilityLabel:OMLoc(@"radio.audio.position")];
        [self updateAudioPlayButton];
        [self updateAudioTimeLabel];
    }

    [self rebuildTurns];
}

#pragma mark - Audio playback

- (void)toggleAudioPlayback:(nullable id)sender {
    if (!self.audioPlayer) return;

    if (self.audioPlayer.timeControlStatus == AVPlayerTimeControlStatusPlaying) {
        [self.audioPlayer pause];
    } else {
        CMTime current = self.audioPlayer.currentTime;
        CMTime duration = self.audioPlayer.currentItem.duration;
        if (CMTIME_IS_VALID(duration) && CMTIME_IS_NUMERIC(duration)) {
            double remaining = CMTimeGetSeconds(duration) - CMTimeGetSeconds(current);
            if (remaining <= 0.05) {
                [self.audioPlayer seekToTime:kCMTimeZero];
            }
        }
        [self.audioPlayer play];
    }
    [self updateAudioPlayButton];
}

- (void)audioScrubberChanged:(nullable id)sender {
    CMTime duration = self.audioPlayer.currentItem.duration;
    double seconds = CMTIME_IS_NUMERIC(duration) ? CMTimeGetSeconds(duration) : 0.0;
    if (seconds <= 0.0) return;

    double target = self.audioScrubber.doubleValue * seconds;
    [self.audioPlayer seekToTime:CMTimeMakeWithSeconds(target, NSEC_PER_SEC)
                toleranceBefore:kCMTimeZero
                 toleranceAfter:kCMTimeZero];
    [self updateAudioTimeLabel];
}

- (void)audioDidFinish:(NSNotification *)notification {
    [self.audioPlayer pause];
    [self.audioPlayer seekToTime:kCMTimeZero];
    [self updateAudioProgress];
    [self updateAudioPlayButton];
}

- (void)radioWindowWillClose:(NSNotification *)notification {
    [self.audioPlayer pause];
    [self updateAudioPlayButton];
}

- (void)openAudioSource:(nullable id)sender {
    NSURL *url = [NSURL URLWithString:self.transcript.audioSourceURL];
    if (url) [[NSWorkspace sharedWorkspace] openURL:url];
}

- (void)updateAudioPlayButton {
    BOOL playing = self.audioPlayer.timeControlStatus == AVPlayerTimeControlStatusPlaying;
    NSString *title = OMLoc(playing ? @"radio.audio.pause" : @"radio.audio.play");
    if (![self.audioPlayButton.title isEqualToString:title]) {
        self.audioPlayButton.title = title;
        [self.audioPlayButton setAccessibilityLabel:title];
    }
}

- (void)updateAudioProgress {
    if (!self.audioPlayer) return;

    double duration = CMTIME_IS_NUMERIC(self.audioPlayer.currentItem.duration)
        ? CMTimeGetSeconds(self.audioPlayer.currentItem.duration) : 0.0;
    double current = CMTIME_IS_NUMERIC(self.audioPlayer.currentTime)
        ? CMTimeGetSeconds(self.audioPlayer.currentTime) : 0.0;
    if (!isfinite(duration) || duration < 0.0) duration = 0.0;
    if (!isfinite(current) || current < 0.0) current = 0.0;

    if (!self.audioScrubber.cell.isHighlighted) {
        self.audioScrubber.doubleValue = duration > 0.0 ? MIN(current / duration, 1.0) : 0.0;
    }
    [self updateAudioTimeLabel];
    [self updateAudioPlayButton];
}

- (void)updateAudioTimeLabel {
    double duration = CMTIME_IS_NUMERIC(self.audioPlayer.currentItem.duration)
        ? CMTimeGetSeconds(self.audioPlayer.currentItem.duration) : 0.0;
    double current = CMTIME_IS_NUMERIC(self.audioPlayer.currentTime)
        ? CMTimeGetSeconds(self.audioPlayer.currentTime) : 0.0;
    self.audioTimeLabel.stringValue = [NSString stringWithFormat:@"%@ / %@",
                                       OMRadioClockString(current), OMRadioClockString(duration)];
}

static NSString *OMRadioClockString(double seconds) {
    if (!isfinite(seconds) || seconds < 0.0) seconds = 0.0;
    NSInteger total = (NSInteger)floor(seconds);
    return [NSString stringWithFormat:@"%ld:%02ld", (long)(total / 60), (long)(total % 60)];
}

- (void)rebuildTurns {
    for (NSView *view in [self.stackView.arrangedSubviews copy]) {
        [self.stackView removeArrangedSubview:view];
        [view removeFromSuperview];
    }

    NSMutableArray<NSView *> *views = [NSMutableArray array];
    NSMutableArray<NSView *> *phaseViews = [NSMutableArray array];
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
        NSString *lastPhase = nil;
        for (OMRadioTurn *turn in self.transcript.turns) {
            if (turn.phase.length > 0 && (lastPhase == nil || ![turn.phase isEqualToString:lastPhase])) {
                OMRadioPhase *phase = [self phaseForIdentifier:turn.phase];
                NSString *title = phase ? [self localizedTitleForPhase:phase]
                                        : turn.phase.capitalizedString;
                OMRadioPhaseView *header = [[OMRadioPhaseView alloc] initWithTitle:title
                                                                         sourceURL:phase.sourceURL];
                [self.stackView addArrangedSubview:header];
                [header.widthAnchor constraintEqualToAnchor:self.stackView.widthAnchor].active = YES;
                [phaseViews addObject:header];
                lastPhase = turn.phase;
            }

            OMRadioTurnView *row = [[OMRadioTurnView alloc] initWithTurn:turn
                                                               portrait:[self portraitForSpeaker:turn.speaker]];
            [self.stackView addArrangedSubview:row];
            [row.widthAnchor constraintEqualToAnchor:self.stackView.widthAnchor].active = YES;
            [views addObject:row];
        }
    }

    self.phaseViews = phaseViews;
    self.turnViews = views;
    [self.window.contentView layoutSubtreeIfNeeded];
    [self.scrollView.contentView scrollToPoint:NSZeroPoint];
    [self.scrollView reflectScrolledClipView:self.scrollView.contentView];
}

- (nullable OMRadioPhase *)phaseForIdentifier:(NSString *)identifier {
    for (OMRadioPhase *phase in self.transcript.phases) {
        if ([phase.identifier isEqualToString:identifier]) return phase;
    }
    return nil;
}

- (NSString *)localizedTitleForPhase:(OMRadioPhase *)phase {
    NSString *key = [NSString stringWithFormat:@"radio.phase.%@", phase.identifier];
    NSString *title = OMLoc(key);
    return [title isEqualToString:key] ? phase.identifier.capitalizedString : title;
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
