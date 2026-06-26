#import "OMWindowController.h"
#import <QuartzCore/QuartzCore.h>
#import "OMGlobusInstrumentView.h"
#import "OMEarthSceneController.h"
#import "OMGlobusSceneController.h"
#import "OMMissionsViewController.h"
#import "OMSettingsViewController.h"
#import "OMLocalization.h"
#import "OMStore.h"

// A full Gagarin flight is ~108 min of MET; keep the guided tour short enough
// to watch while still stepping through every mission event in order.
static NSTimeInterval const OMAutoTourWallDuration = 26.0;

// The configuration inspector is a slide-out aside: it overlays the right
// edge of the content area instead of squeezing the instrument or 3D view.
static CGFloat const OMConfigurationPanelWidth = 360.0;
static CGFloat const OMConfigurationPanelTopInset = 44.0;
static CGFloat const OMConfigurationPanelBottomInset = 62.0;

static OMEarthCameraMode OMAutoTourCameraModeForMET(double met) {
    if (met < 660.0) return OMEarthCameraModeFollow;        // ascent
    if (met < 4300.0) return OMEarthCameraModeOverview;     // orbital pass
    if (met < 5400.0) return OMEarthCameraModeFollow;       // retrofire / separation
    return OMEarthCameraModeNadir;                          // re-entry & landing site
}

@interface OMWindowController ()
@property (nonatomic, strong) OMSimulationEngine *engine;
@property (nonatomic, strong) NSButton *playButton;
@property (nonatomic, strong) NSPopUpButton *speedPopup;
@property (nonatomic, strong) NSSlider *scrubber;
@property (nonatomic, strong) NSTextField *clockLabel;
@property (nonatomic, strong) NSButton *autotravelButton;
@property (nonatomic, strong) NSTimer *autoTourTimer;
@property (nonatomic, assign, readwrite) BOOL autoTourActive;
@property (nonatomic, assign) NSTimeInterval autoTourStartedAt;
@property (nonatomic, assign) NSTimeInterval autoTourDuration;
@property (nonatomic, assign) OMEarthCameraMode autoTourCameraMode;
@property (nonatomic, strong) NSTextField *eventLabel;
@property (nonatomic, assign) BOOL suppressEventStatus;
@property (nonatomic, strong) NSSegmentedControl *tabs;
@property (nonatomic, strong) NSTextField *windowTitleLabel;
@property (nonatomic, strong) NSSegmentedControl *languageControl;
@property (nonatomic, strong) NSButton *configurationToggle;
@property (nonatomic, strong) NSView *configurationPanel;
@property (nonatomic, strong) NSButton *configurationCloseButton;
@property (nonatomic, strong) NSLayoutConstraint *configurationPanelOffset;
@property (nonatomic, strong) NSLayoutConstraint *configurationPanelTop;
@property (nonatomic, strong) NSLayoutConstraint *configurationPanelHeight;
@property (nonatomic, assign) BOOL configurationPanelVisible;
@property (nonatomic, strong) NSView *contentContainer;
@property (nonatomic, strong) NSViewController *currentChild;
@property (nonatomic, strong) OMGlobusInstrumentView *globus2D;
@property (nonatomic, strong) OMGlobusSceneController *globus3D;
@property (nonatomic, strong) OMEarthSceneController *earth3D;
@property (nonatomic, strong) OMMissionsViewController *missions;
@property (nonatomic, strong) OMSettingsViewController *settings;

// The 3D Globus is a picture-in-picture child of the 2D instrument view.
@property (nonatomic, strong) NSView *globus3DPip;
@property (nonatomic, strong) NSView *globus3DPipContent;
@property (nonatomic, strong) NSTextField *globus3DPipTitle;
@property (nonatomic, strong) NSButton *globus3DPipToggle;
@property (nonatomic, strong) NSButton *globus3DPipExpandButton;
@property (nonatomic, strong) NSButton *globus3DPipCloseButton;
@property (nonatomic, strong) NSLayoutConstraint *globus3DPipWidth;
@property (nonatomic, strong) NSLayoutConstraint *globus3DPipHeight;
@property (nonatomic, strong) NSLayoutConstraint *globus3DPipTrailing;
@property (nonatomic, assign) BOOL globus3DPipVisible;
@property (nonatomic, assign) BOOL globus3DPipExpanded;
@property (nonatomic, assign) CGFloat globus3DPipDragStartWidth;
@property (nonatomic, assign) CGFloat globus3DPipDragStartHeight;

- (void)applyTransportControlStyles;
- (void)applyDefaultStyleToControl:(NSButton *)control;
- (void)setPlayButtonPlaying:(BOOL)playing;
@end

@implementation OMWindowController

- (instancetype)init {
    NSRect frame = NSMakeRect(0, 0, 1360, 860);
    NSWindow *window = [[NSWindow alloc] initWithContentRect:frame
                                                   styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                                                           | NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable
                                                     backing:NSBackingStoreBuffered
                                                       defer:NO];
    [window center];
    window.title = OMLoc(@"app.title");
    window.minSize = NSMakeSize(1100, 720);
    window.delegate = self;
    [window setAccessibilityIdentifier:@"mainWindow"];
    self = [super initWithWindow:window];
    if (self) {
        _engine = [[OMSimulationEngine alloc] initWithMission:[OMMission vostok1Preset]];
        _engine.delegate = self;
        [self buildUI];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(languageDidChange:)
                                                     name:OMLanguageDidChangeNotification
                                                   object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(engineDidReset:)
                                                     name:OMEngineDidResetNotification
                                                   object:_engine];
        [_engine start];
        [self selectTab:0];
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [_autoTourTimer invalidate];
}

- (void)windowDidResize:(NSNotification *)notification {
    (void)notification;
    CGFloat height = NSHeight(self.window.contentView.frame);
    _configurationPanelHeight.constant = MAX(1.0, height
                                             - OMConfigurationPanelTopInset
                                             - OMConfigurationPanelBottomInset);
}

// Bottom-bar controls keep AppKit's default colors and bezel styling. We only
// center their labels and give them a shared height; no custom fills, borders,
// tints or forced appearances are applied.
- (void)applyDefaultStyleToControl:(NSButton *)control {
    control.alignment = NSTextAlignmentCenter;
    control.contentTintColor = nil;
    control.wantsLayer = NO;
    if (control.layer) {
        control.layer.backgroundColor = nil;
        control.layer.borderWidth = 0.0;
        control.layer.cornerRadius = 0.0;
    }

    NSString *plainTitle = control.attributedTitle.string ?: control.title ?: @"";
    control.attributedTitle = [[NSAttributedString alloc] initWithString:plainTitle attributes:@{}];

    if ([control isKindOfClass:[NSPopUpButton class]]) {
        NSPopUpButton *popup = (NSPopUpButton *)control;
        for (NSMenuItem *item in popup.menu.itemArray) {
            NSString *itemTitle = item.attributedTitle.string ?: item.title ?: @"";
            item.attributedTitle = [[NSAttributedString alloc] initWithString:itemTitle attributes:@{}];
        }
    }
}

- (void)applyTransportControlStyles {
    for (NSButton *control in @[_playButton, _speedPopup, _autotravelButton]) {
        [self applyDefaultStyleToControl:control];
    }
}

- (void)setPlayButtonPlaying:(BOOL)playing {
    NSString *title = playing ? @"⏸" : @"▶";
    if ([_playButton.title isEqualToString:title]) return;
    _playButton.title = title;
    [self applyDefaultStyleToControl:_playButton];
}

- (void)buildUI {
    NSView *content = self.window.contentView;

    // View selector (configuration lives in the aside panel, not here).
    // Globus 3D is an inset inside the 2D instrument, not a separate tab.
    _tabs = [NSSegmentedControl segmentedControlWithLabels:@[OMLoc(@"tab.globus2d"),
                                                             OMLoc(@"tab.earth3d"),
                                                             OMLoc(@"tab.missions")]
                                              trackingMode:NSSegmentSwitchTrackingSelectOne
                                                    target:self
                                                    action:@selector(tabChanged:)];
    _tabs.segmentStyle = NSSegmentStyleTexturedRounded;
    _tabs.translatesAutoresizingMaskIntoConstraints = NO;
    [_tabs setAccessibilityIdentifier:@"mainTabs"];

    // Runtime language switch: EN / РУ.
    _languageControl = [NSSegmentedControl segmentedControlWithLabels:@[@"EN", @"РУ"]
                                                         trackingMode:NSSegmentSwitchTrackingSelectOne
                                                               target:self
                                                               action:@selector(languageChanged:)];
    _languageControl.segmentStyle = NSSegmentStyleTexturedRounded;
    _languageControl.selectedSegment = (OMLocalization.shared.language == OMLanguageRussian) ? 1 : 0;
    _languageControl.translatesAutoresizingMaskIntoConstraints = NO;
    _languageControl.toolTip = OMLoc(@"language.accessibility");
    [_languageControl setAccessibilityIdentifier:@"languageControl"];
    [_languageControl setAccessibilityLabel:OMLoc(@"language.accessibility")];
    [_languageControl.widthAnchor constraintEqualToConstant:78].active = YES;

    _configurationToggle = [NSButton buttonWithTitle:OMLoc(@"config.toggle")
                                              target:self
                                              action:@selector(toggleConfigurationPanel:)];
    _configurationToggle.buttonType = NSButtonTypeToggle;
    _configurationToggle.bezelStyle = NSBezelStyleTexturedRounded;
    _configurationToggle.translatesAutoresizingMaskIntoConstraints = NO;
    _configurationToggle.toolTip = OMLoc(@"config.tooltip");
    [_configurationToggle setAccessibilityIdentifier:@"configurationToggle"];
    [_configurationToggle setAccessibilityLabel:OMLoc(@"config.toggle")];

    // The instrument name lives in the centered top bar, not on the faceplate
    // where it used to sit over the globe artwork.
    _windowTitleLabel = [NSTextField labelWithString:OMLoc(@"instrument.title")];
    _windowTitleLabel.font = [NSFont systemFontOfSize:14 weight:NSFontWeightSemibold];
    _windowTitleLabel.textColor = [NSColor labelColor];
    _windowTitleLabel.alignment = NSTextAlignmentCenter;
    _windowTitleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [_windowTitleLabel setAccessibilityIdentifier:@"windowTitle"];
    [_windowTitleLabel setAccessibilityLabel:OMLoc(@"instrument.title")];

    // Persistent 3D inset toggle. It lives in the toolbar so closing the inset
    // never removes the only way to bring it back.
    _globus3DPipToggle = [NSButton buttonWithTitle:OMLoc(@"pip.toggle")
                                            target:self
                                            action:@selector(toggleGlobus3DPip:)];
    _globus3DPipToggle.buttonType = NSButtonTypeToggle;
    _globus3DPipToggle.bezelStyle = NSBezelStyleTexturedRounded;
    _globus3DPipToggle.state = NSControlStateValueOn;
    _globus3DPipToggle.translatesAutoresizingMaskIntoConstraints = NO;
    _globus3DPipToggle.toolTip = OMLoc(@"pip.toggle.tooltip");
    [_globus3DPipToggle setAccessibilityIdentifier:@"globus3DPipToggle"];
    [_globus3DPipToggle setAccessibilityLabel:OMLoc(@"pip.toggle.tooltip")];
    [_globus3DPipToggle.widthAnchor constraintEqualToConstant:52].active = YES;

    // Playback bar
    NSView *bar = [[NSView alloc] initWithFrame:NSZeroRect];
    bar.translatesAutoresizingMaskIntoConstraints = NO;
    bar.wantsLayer = YES;
    bar.layer.backgroundColor = [NSColor controlBackgroundColor].CGColor;
    bar.layer.borderWidth = 1.0;
    bar.layer.borderColor = [NSColor separatorColor].CGColor;
    [bar setAccessibilityIdentifier:@"playbackBar"];

    _playButton = [NSButton buttonWithTitle:@"▶" target:self action:@selector(togglePlay:)];
    _playButton.bezelStyle = NSBezelStyleRounded;
    _playButton.translatesAutoresizingMaskIntoConstraints = NO;
    _playButton.toolTip = OMLoc(@"playback.playPause.tooltip");
    _playButton.keyEquivalent = @" ";
    [_playButton setAccessibilityIdentifier:@"playButton"];

    _speedPopup = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    [_speedPopup addItemsWithTitles:@[@"1×", @"10×", @"60×", @"600×"]];
    [_speedPopup selectItemAtIndex:0];
    _speedPopup.target = self;
    _speedPopup.action = @selector(speedChanged:);
    _speedPopup.translatesAutoresizingMaskIntoConstraints = NO;
    [_speedPopup setAccessibilityIdentifier:@"speedPopup"];

    _scrubber = [NSSlider sliderWithValue:0 minValue:0 maxValue:1 target:self action:@selector(scrubbed:)];
    _scrubber.translatesAutoresizingMaskIntoConstraints = NO;
    // Let AppKit draw the slider with its system colors and appearance.
    _scrubber.appearance = nil;
    [_scrubber setAccessibilityIdentifier:@"timeScrubber"];

    _clockLabel = [NSTextField labelWithString:@"MET 00:00:00   1961-04-12 06:07:00 UTC"];
    _clockLabel.font = [NSFont monospacedDigitSystemFontOfSize:12 weight:NSFontWeightRegular];
    _clockLabel.textColor = [NSColor labelColor];
    _clockLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [_clockLabel setAccessibilityIdentifier:@"clockLabel"];

    // One-click historical flight: resets to launch, opens the 3D scene and
    // flies the whole Vostok 1 timeline, switching camera phases on the way.
    _autotravelButton = [NSButton buttonWithTitle:OMLoc(@"playback.autotravel")
                                           target:self
                                           action:@selector(toggleAutoTour:)];
    _autotravelButton.buttonType = NSButtonTypeToggle;
    _autotravelButton.bezelStyle = NSBezelStyleRounded;
    _autotravelButton.translatesAutoresizingMaskIntoConstraints = NO;
    _autotravelButton.toolTip = OMLoc(@"playback.autotravel.tooltip");
    [_autotravelButton setAccessibilityIdentifier:@"autotravelButton"];
    [_autotravelButton setAccessibilityLabel:OMLoc(@"playback.autotravel")];
    [_autotravelButton setAccessibilityHelp:OMLoc(@"playback.autotravel.tooltip")];
    [_autotravelButton.widthAnchor constraintEqualToConstant:124].active = YES;

    _eventLabel = [NSTextField labelWithString:@""];
    _eventLabel.font = [NSFont systemFontOfSize:12 weight:NSFontWeightSemibold];
    _eventLabel.textColor = [NSColor colorWithCalibratedRed:1.0 green:0.75 blue:0.2 alpha:1];
    _eventLabel.translatesAutoresizingMaskIntoConstraints = NO;
    _eventLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [_eventLabel setAccessibilityIdentifier:@"eventLabel"];

    [bar addSubview:_playButton];
    [bar addSubview:_speedPopup];
    [bar addSubview:_scrubber];
    [bar addSubview:_clockLabel];
    [bar addSubview:_autotravelButton];
    [bar addSubview:_eventLabel];
    [self applyTransportControlStyles];
    for (NSButton *control in @[_playButton, _speedPopup, _autotravelButton]) {
        [control.heightAnchor constraintEqualToConstant:32.0].active = YES;
    }
    [_scrubber.heightAnchor constraintEqualToConstant:32.0].active = YES;

    _contentContainer = [[NSView alloc] initWithFrame:NSZeroRect];
    _contentContainer.translatesAutoresizingMaskIntoConstraints = NO;
    [_contentContainer setAccessibilityIdentifier:@"contentContainer"];

    // Right-hand inspector: an opaque popup panel, not a translucent overlay.
    _configurationPanel = [[NSView alloc] initWithFrame:NSZeroRect];
    _configurationPanel.translatesAutoresizingMaskIntoConstraints = NO;
    _configurationPanel.wantsLayer = YES;
    _configurationPanel.layer.backgroundColor = [NSColor windowBackgroundColor].CGColor;
    _configurationPanel.layer.cornerRadius = 10.0;
    _configurationPanel.layer.borderWidth = 1.0;
    _configurationPanel.layer.borderColor = [NSColor separatorColor].CGColor;
    _configurationPanel.layer.shadowColor = [NSColor blackColor].CGColor;
    _configurationPanel.layer.shadowOpacity = 0.30;
    _configurationPanel.layer.shadowRadius = 14.0;
    _configurationPanel.layer.shadowOffset = CGSizeMake(-4.0, 0.0);
    [_configurationPanel setAccessibilityElement:YES];
    [_configurationPanel setAccessibilityIdentifier:@"configurationPanel"];
    [_configurationPanel setAccessibilityRole:NSAccessibilityGroupRole];
    [_configurationPanel setAccessibilityLabel:OMLoc(@"config.panel")];
    _configurationPanel.hidden = YES;

    _configurationCloseButton = [NSButton buttonWithTitle:@"" target:self action:@selector(hideConfigurationPanel:)];
    _configurationCloseButton.bordered = NO;
    _configurationCloseButton.image = [NSImage imageWithSystemSymbolName:@"xmark" accessibilityDescription:nil];
    _configurationCloseButton.contentTintColor = [NSColor secondaryLabelColor];
    _configurationCloseButton.translatesAutoresizingMaskIntoConstraints = NO;
    [_configurationCloseButton setAccessibilityIdentifier:@"configurationClose"];
    [_configurationCloseButton setAccessibilityLabel:OMLoc(@"config.close")];
    [_configurationPanel addSubview:_configurationCloseButton];

    NSBox *panelSeparator = [[NSBox alloc] initWithFrame:NSZeroRect];
    panelSeparator.boxType = NSBoxSeparator;
    panelSeparator.translatesAutoresizingMaskIntoConstraints = NO;
    [_configurationPanel addSubview:panelSeparator];

    // Back-to-front: tab content, sliding aside, then the toolbar controls and
    // playback bar. The aside can span the window height while its own toggle
    // and the transport controls remain clickable above it.
    [content addSubview:_contentContainer];
    [content addSubview:_configurationPanel];
    [content addSubview:_tabs];
    [content addSubview:_languageControl];
    [content addSubview:_globus3DPipToggle];
    [content addSubview:_configurationToggle];
    [content addSubview:_windowTitleLabel];
    [content addSubview:bar];

    // Constraints
    NSDictionary *views = @{ @"tabs": _tabs, @"lang": _languageControl,
                             @"content": _contentContainer, @"panel": _configurationPanel,
                             @"bar": bar, @"config": _configurationToggle,
                             @"pip": _globus3DPipToggle, @"title": _windowTitleLabel };
    [content addConstraints:[NSLayoutConstraint constraintsWithVisualFormat:@"H:|-8-[tabs]-(>=8)-[lang]-8-[pip]-8-[config]-8-|" options:0 metrics:nil views:views]];
    // The main view keeps the full window width; the aside floats over its
    // trailing edge and never reflows the instrument or 3D scene.
    [content addConstraints:[NSLayoutConstraint constraintsWithVisualFormat:@"H:|-0-[content]-0-|" options:0 metrics:nil views:views]];
    [content addConstraints:[NSLayoutConstraint constraintsWithVisualFormat:@"H:|-0-[bar]-0-|" options:0 metrics:nil views:views]];
    [content addConstraints:[NSLayoutConstraint constraintsWithVisualFormat:@"V:|-8-[tabs(28)]-6-[content]-6-[bar(56)]-0-|" options:0 metrics:nil views:views]];
    // Inset the aside below the toolbar and above the transport bar. Use a
    // fixed height constraint instead of an exact bottom constraint: pinning
    // both edges makes the window's fitting size collapse to the toolbar.
    _configurationPanelTop = [NSLayoutConstraint constraintWithItem:_configurationPanel
                                                          attribute:NSLayoutAttributeTop
                                                          relatedBy:NSLayoutRelationEqual
                                                             toItem:content
                                                          attribute:NSLayoutAttributeTop
                                                         multiplier:1
                                                           constant:OMConfigurationPanelTopInset];
    CGFloat panelHeight = MAX(1.0, NSHeight(content.frame)
                              - OMConfigurationPanelTopInset - OMConfigurationPanelBottomInset);
    _configurationPanelHeight = [_configurationPanel.heightAnchor constraintEqualToConstant:panelHeight];
    [content addConstraints:@[_configurationPanelTop, _configurationPanelHeight]];
    [content addConstraint:[NSLayoutConstraint constraintWithItem:_configurationToggle
                                                        attribute:NSLayoutAttributeCenterY
                                                        relatedBy:NSLayoutRelationEqual
                                                           toItem:_tabs
                                                        attribute:NSLayoutAttributeCenterY
                                                       multiplier:1 constant:0]];
    [content addConstraint:[NSLayoutConstraint constraintWithItem:_windowTitleLabel
                                                         attribute:NSLayoutAttributeCenterX
                                                         relatedBy:NSLayoutRelationEqual
                                                            toItem:content
                                                         attribute:NSLayoutAttributeCenterX
                                                        multiplier:1 constant:0]];
    [content addConstraint:[NSLayoutConstraint constraintWithItem:_windowTitleLabel
                                                         attribute:NSLayoutAttributeCenterY
                                                         relatedBy:NSLayoutRelationEqual
                                                            toItem:_tabs
                                                         attribute:NSLayoutAttributeCenterY
                                                        multiplier:1 constant:0]];
    [content addConstraint:[NSLayoutConstraint constraintWithItem:_languageControl
                                                        attribute:NSLayoutAttributeCenterY
                                                        relatedBy:NSLayoutRelationEqual
                                                           toItem:_tabs
                                                        attribute:NSLayoutAttributeCenterY
                                                       multiplier:1 constant:0]];
    [content addConstraint:[NSLayoutConstraint constraintWithItem:_globus3DPipToggle
                                                         attribute:NSLayoutAttributeCenterY
                                                         relatedBy:NSLayoutRelationEqual
                                                            toItem:_tabs
                                                         attribute:NSLayoutAttributeCenterY
                                                        multiplier:1 constant:0]];
    [_configurationPanel.widthAnchor constraintEqualToConstant:OMConfigurationPanelWidth].active = YES;
    // Positive offset parks the panel just outside the trailing edge; zero
    // slides it into place over the content view.
    _configurationPanelOffset = [_configurationPanel.trailingAnchor
                                 constraintEqualToAnchor:content.trailingAnchor
                                 constant:OMConfigurationPanelWidth];
    _configurationPanelOffset.active = YES;
    [NSLayoutConstraint activateConstraints:@[
        [panelSeparator.leadingAnchor constraintEqualToAnchor:_configurationPanel.leadingAnchor],
        [panelSeparator.topAnchor constraintEqualToAnchor:_configurationPanel.topAnchor],
        [panelSeparator.bottomAnchor constraintEqualToAnchor:_configurationPanel.bottomAnchor],
        [panelSeparator.widthAnchor constraintEqualToConstant:1.0],
        [_configurationCloseButton.trailingAnchor constraintEqualToAnchor:_configurationPanel.trailingAnchor constant:-10],
        [_configurationCloseButton.topAnchor constraintEqualToAnchor:_configurationPanel.topAnchor constant:10],
        [_configurationCloseButton.widthAnchor constraintEqualToConstant:24],
        [_configurationCloseButton.heightAnchor constraintEqualToConstant:24],
    ]];

    NSDictionary *bv = @{ @"play": _playButton, @"speed": _speedPopup, @"scrub": _scrubber,
                          @"clock": _clockLabel, @"autotravel": _autotravelButton,
                          @"event": _eventLabel };
    [bar addConstraint:[NSLayoutConstraint constraintWithItem:_playButton attribute:NSLayoutAttributeLeading relatedBy:NSLayoutRelationEqual toItem:bar attribute:NSLayoutAttributeLeading multiplier:1 constant:12]];
    [bar addConstraints:[NSLayoutConstraint constraintsWithVisualFormat:@"H:[play]-8-[speed(90)]-10-[scrub]-10-[autotravel(124)]-10-[clock]" options:NSLayoutFormatAlignAllCenterY metrics:nil views:bv]];
    [bar addConstraints:[NSLayoutConstraint constraintsWithVisualFormat:@"H:[clock]-10-[event(>=180)]-12-|" options:NSLayoutFormatAlignAllCenterY metrics:nil views:bv]];
    [bar addConstraint:[NSLayoutConstraint constraintWithItem:_playButton attribute:NSLayoutAttributeCenterY relatedBy:NSLayoutRelationEqual toItem:bar attribute:NSLayoutAttributeCenterY multiplier:1 constant:0]];

    // Keyboard: space = play/pause
    // (handled in keyDown via window)
}

#pragma mark - Tabs

- (void)selectTab:(NSInteger)index {
    if (index < 0 || index >= _tabs.segmentCount) index = 0;
    NSViewController *child = nil;
    switch (index) {
        case 0:
            if (!_globus2D) {
                _globus2D = [[OMGlobusInstrumentView alloc] initWithEngine:self.engine];
                [self installGlobus3DPip];
            }
            child = [self wrapperForView:_globus2D];
            break;
        case 1:
            if (!_earth3D) _earth3D = [[OMEarthSceneController alloc] initWithEngine:self.engine];
            child = _earth3D;
            break;
        case 2:
            if (!_missions) _missions = [[OMMissionsViewController alloc] initWithEngine:self.engine];
            child = _missions;
            break;
        default:
            break;
    }
    [self swapChild:child];
    [_tabs setSelectedSegment:index];
    // The PiP belongs to the 2D instrument. Pause and hide it while another
    // tab is on screen so it can never float above the Earth view.
    [self updateGlobus3DPipForCurrentTab];
}

#pragma mark - 3D Globus inset (child of the 2D instrument)

- (void)installGlobus3DPip {
    if (_globus3DPip || !_globus2D) return;
    if (!_globus3D) _globus3D = [[OMGlobusSceneController alloc] initWithEngine:self.engine];
    NSView *host = _globus2D;

    // Outer view carries the shadow; the inner content clips the scene.
    _globus3DPip = [[NSView alloc] initWithFrame:NSZeroRect];
    _globus3DPip.translatesAutoresizingMaskIntoConstraints = NO;
    _globus3DPip.wantsLayer = YES;
    _globus3DPip.layer.shadowColor = [NSColor blackColor].CGColor;
    _globus3DPip.layer.shadowOpacity = 0.55f;
    _globus3DPip.layer.shadowRadius = 18;
    _globus3DPip.layer.shadowOffset = NSMakeSize(0, -5);
    [_globus3DPip setAccessibilityElement:YES];
    [_globus3DPip setAccessibilityIdentifier:@"globus3DPip"];
    [_globus3DPip setAccessibilityRole:NSAccessibilityGroupRole];
    [_globus3DPip setAccessibilityLabel:OMLoc(@"pip.title")];
    [host addSubview:_globus3DPip];

    _globus3DPipContent = [[NSView alloc] initWithFrame:NSZeroRect];
    _globus3DPipContent.translatesAutoresizingMaskIntoConstraints = NO;
    _globus3DPipContent.wantsLayer = YES;
    _globus3DPipContent.layer.cornerRadius = 12;
    _globus3DPipContent.layer.masksToBounds = YES;
    _globus3DPipContent.layer.borderWidth = 1;
    _globus3DPipContent.layer.borderColor = [NSColor colorWithWhite:1 alpha:0.18].CGColor;
    [_globus3DPip addSubview:_globus3DPipContent];

    NSView *scene = _globus3D.view;
    scene.translatesAutoresizingMaskIntoConstraints = NO;
    [_globus3DPipContent addSubview:scene];

    NSView *chrome = [[NSView alloc] initWithFrame:NSZeroRect];
    chrome.translatesAutoresizingMaskIntoConstraints = NO;
    chrome.wantsLayer = YES;
    chrome.layer.backgroundColor = [NSColor colorWithWhite:0.05 alpha:0.86].CGColor;
    [_globus3DPipContent addSubview:chrome];

    NSImageView *grip = [[NSImageView alloc] initWithFrame:NSZeroRect];
    grip.image = [NSImage imageWithSystemSymbolName:@"arrow.down.left.and.arrow.up.right"
                          accessibilityDescription:nil];
    grip.contentTintColor = [NSColor colorWithWhite:0.80 alpha:1];
    grip.translatesAutoresizingMaskIntoConstraints = NO;
    grip.toolTip = OMLoc(@"pip.resize");
    [grip setAccessibilityLabel:OMLoc(@"pip.resize")];
    [chrome addSubview:grip];
    [grip addGestureRecognizer:[[NSPanGestureRecognizer alloc] initWithTarget:self
                                                                      action:@selector(resizeGlobus3DPip:)]];

    _globus3DPipTitle = [NSTextField labelWithString:OMLoc(@"pip.title")];
    _globus3DPipTitle.font = [NSFont systemFontOfSize:11 weight:NSFontWeightSemibold];
    _globus3DPipTitle.textColor = [NSColor colorWithWhite:0.88 alpha:1];
    _globus3DPipTitle.translatesAutoresizingMaskIntoConstraints = NO;
    [chrome addSubview:_globus3DPipTitle];

    _globus3DPipExpandButton = [NSButton buttonWithTitle:@"" target:self action:@selector(toggleGlobus3DPipSize:)];
    _globus3DPipExpandButton.bordered = NO;
    _globus3DPipExpandButton.image = [NSImage imageWithSystemSymbolName:@"arrow.up.left.and.arrow.down.right"
                                                               accessibilityDescription:nil];
    _globus3DPipExpandButton.contentTintColor = [NSColor colorWithWhite:0.85 alpha:1];
    _globus3DPipExpandButton.translatesAutoresizingMaskIntoConstraints = NO;
    [_globus3DPipExpandButton setAccessibilityIdentifier:@"globus3DPipSizeToggle"];
    [chrome addSubview:_globus3DPipExpandButton];

    _globus3DPipCloseButton = [NSButton buttonWithTitle:@"" target:self action:@selector(hideGlobus3DPip:)];
    _globus3DPipCloseButton.bordered = NO;
    _globus3DPipCloseButton.image = [NSImage imageWithSystemSymbolName:@"xmark" accessibilityDescription:nil];
    _globus3DPipCloseButton.contentTintColor = [NSColor colorWithWhite:0.85 alpha:1];
    _globus3DPipCloseButton.translatesAutoresizingMaskIntoConstraints = NO;
    [_globus3DPipCloseButton setAccessibilityIdentifier:@"globus3DPipClose"];
    [chrome addSubview:_globus3DPipCloseButton];

    _globus3DPipWidth = [_globus3DPip.widthAnchor constraintEqualToConstant:440];
    _globus3DPipHeight = [_globus3DPip.heightAnchor constraintEqualToConstant:300];
    // When the configuration aside opens, this constant shifts the inset left
    // so its top-right Reset button stays visible and clickable.
    _globus3DPipTrailing = [_globus3DPip.trailingAnchor constraintEqualToAnchor:host.trailingAnchor constant:-16];
    [NSLayoutConstraint activateConstraints:@[
        _globus3DPipTrailing,
        [_globus3DPip.topAnchor constraintEqualToAnchor:host.topAnchor constant:16],
        _globus3DPipWidth,
        _globus3DPipHeight,

        [_globus3DPipContent.leadingAnchor constraintEqualToAnchor:_globus3DPip.leadingAnchor],
        [_globus3DPipContent.trailingAnchor constraintEqualToAnchor:_globus3DPip.trailingAnchor],
        [_globus3DPipContent.topAnchor constraintEqualToAnchor:_globus3DPip.topAnchor],
        [_globus3DPipContent.bottomAnchor constraintEqualToAnchor:_globus3DPip.bottomAnchor],

        [scene.leadingAnchor constraintEqualToAnchor:_globus3DPipContent.leadingAnchor],
        [scene.trailingAnchor constraintEqualToAnchor:_globus3DPipContent.trailingAnchor],
        [scene.topAnchor constraintEqualToAnchor:_globus3DPipContent.topAnchor],
        [scene.bottomAnchor constraintEqualToAnchor:chrome.topAnchor],

        [chrome.leadingAnchor constraintEqualToAnchor:_globus3DPipContent.leadingAnchor],
        [chrome.trailingAnchor constraintEqualToAnchor:_globus3DPipContent.trailingAnchor],
        [chrome.bottomAnchor constraintEqualToAnchor:_globus3DPipContent.bottomAnchor],
        [chrome.heightAnchor constraintEqualToConstant:30],

        [grip.leadingAnchor constraintEqualToAnchor:chrome.leadingAnchor constant:7],
        [grip.centerYAnchor constraintEqualToAnchor:chrome.centerYAnchor],
        [grip.widthAnchor constraintEqualToConstant:18],
        [grip.heightAnchor constraintEqualToConstant:18],

        [_globus3DPipTitle.leadingAnchor constraintEqualToAnchor:grip.trailingAnchor constant:5],
        [_globus3DPipTitle.centerYAnchor constraintEqualToAnchor:chrome.centerYAnchor],

        [_globus3DPipCloseButton.trailingAnchor constraintEqualToAnchor:chrome.trailingAnchor constant:-6],
        [_globus3DPipCloseButton.centerYAnchor constraintEqualToAnchor:chrome.centerYAnchor],
        [_globus3DPipCloseButton.widthAnchor constraintEqualToConstant:22],
        [_globus3DPipCloseButton.heightAnchor constraintEqualToConstant:22],

        [_globus3DPipExpandButton.trailingAnchor constraintEqualToAnchor:_globus3DPipCloseButton.leadingAnchor constant:-2],
        [_globus3DPipExpandButton.centerYAnchor constraintEqualToAnchor:chrome.centerYAnchor],
        [_globus3DPipExpandButton.widthAnchor constraintEqualToConstant:22],
        [_globus3DPipExpandButton.heightAnchor constraintEqualToConstant:22],
    ]];

    self.globus3DPipVisible = YES;
}

- (void)setGlobus3DPipVisible:(BOOL)visible {
    _globus3DPipVisible = visible;
    [self updateGlobus3DPipForCurrentTab];
}

- (void)updateGlobus3DPipForCurrentTab {
    BOOL on2D = _tabs.selectedSegment == 0;
    BOOL shown = _globus3DPipVisible && on2D;
    _globus3DPip.hidden = !shown;
    _globus3DPipToggle.state = _globus3DPipVisible ? NSControlStateValueOn : NSControlStateValueOff;
    _globus3D.sceneView.playing = shown;
    [self updateGlobus2DOverlayInset];
}

// The 2D zoom reset shares the top-right corner with the 3D inset and the
// configuration aside. Reserve enough trailing space for either overlay so
// the button always stays visible and clickable.
- (void)updateGlobus2DOverlayInset {
    if (!_globus2D) return;
    CGFloat inset = _configurationPanelVisible ? (OMConfigurationPanelWidth + 16.0) : 16.0;
    if (_globus3DPipVisible && _tabs.selectedSegment == 0) {
        inset += _globus3DPipWidth.constant + 8.0;
    }
    [_globus2D setTopRightOverlayInset:inset];
}

- (void)toggleGlobus3DPip:(NSButton *)sender {
    BOOL show = sender.state == NSControlStateValueOn;
    if (show && _tabs.selectedSegment != 0) {
        [self selectTab:0];
    }
    [self setGlobus3DPipVisible:show];
}

- (void)hideGlobus3DPip:(id)sender {
    (void)sender;
    [self setGlobus3DPipVisible:NO];
}

- (void)toggleGlobus3DPipSize:(id)sender {
    (void)sender;
    _globus3DPipExpanded = !_globus3DPipExpanded;
    CGFloat maxWidth = MAX(300.0, NSWidth(_globus2D.bounds) - 32.0);
    CGFloat maxHeight = MAX(210.0, NSHeight(_globus2D.bounds) - 100.0);
    _globus3DPipWidth.constant = MIN(_globus3DPipExpanded ? 640.0 : 440.0, maxWidth);
    _globus3DPipHeight.constant = MIN(_globus3DPipExpanded ? 440.0 : 300.0, maxHeight);
    [self updateGlobus3DPipChrome];
    [self updateGlobus2DOverlayInset];
    [self.window.contentView layoutSubtreeIfNeeded];
}

- (void)resizeGlobus3DPip:(NSPanGestureRecognizer *)gesture {
    if (gesture.state == NSGestureRecognizerStateBegan) {
        _globus3DPipDragStartWidth = _globus3DPipWidth.constant;
        _globus3DPipDragStartHeight = _globus3DPipHeight.constant;
        return;
    }
    NSPoint translation = [gesture translationInView:_globus2D];
    CGFloat maxWidth = MAX(300.0, NSWidth(_globus2D.bounds) - 32.0);
    CGFloat maxHeight = MAX(210.0, NSHeight(_globus2D.bounds) - 100.0);
    CGFloat width = _globus3DPipDragStartWidth - translation.x;
    CGFloat height = _globus3DPipDragStartHeight - translation.y;
    _globus3DPipWidth.constant = MIN(MAX(width, 300.0), maxWidth);
    _globus3DPipHeight.constant = MIN(MAX(height, 210.0), maxHeight);
    [self updateGlobus2DOverlayInset];
    [self.window.contentView layoutSubtreeIfNeeded];
}

- (void)updateGlobus3DPipChrome {
    if (!_globus3DPipTitle) return;
    _globus3DPipTitle.stringValue = OMLoc(@"pip.title");
    _globus3DPip.toolTip = OMLoc(@"pip.toggle.tooltip");
    [_globus3DPip setAccessibilityLabel:OMLoc(@"pip.title")];
    [_globus3DPipToggle setTitle:OMLoc(@"pip.toggle")];
    [_globus3DPipToggle setAccessibilityLabel:OMLoc(@"pip.toggle.tooltip")];
    _globus3DPipToggle.toolTip = OMLoc(@"pip.toggle.tooltip");
    [_globus3DPipExpandButton setAccessibilityLabel:_globus3DPipExpanded ? OMLoc(@"pip.collapse") : OMLoc(@"pip.expand")];
    _globus3DPipExpandButton.toolTip = _globus3DPipExpanded ? OMLoc(@"pip.collapse") : OMLoc(@"pip.expand");
    [_globus3DPipCloseButton setAccessibilityLabel:OMLoc(@"pip.close")];
    _globus3DPipCloseButton.toolTip = OMLoc(@"pip.close");
}


#pragma mark - Language

- (void)languageChanged:(NSSegmentedControl *)sender {
    OMLanguage language = (sender.selectedSegment == 1) ? OMLanguageRussian : OMLanguageEnglish;
    OMLocalization.shared.language = language;
}

- (void)languageDidChange:(NSNotification *)notification {
    (void)notification;
    [self applyLocalization];
}

- (void)engineDidReset:(NSNotification *)notification {
    (void)notification;
    // Settings "Reset to Vostok 1" restores every live value. Abort a guided
    // tour that would otherwise keep writing MET after the reset.
    [self stopAutoTour];
    _suppressEventStatus = NO;
    _eventLabel.stringValue = @"";
    [self syncPlaybackUI];
}

- (void)applyLocalization {
    self.window.title = OMLoc(@"app.title");
    [_tabs setLabel:OMLoc(@"tab.globus2d") forSegment:0];
    [_tabs setLabel:OMLoc(@"tab.earth3d") forSegment:1];
    [_tabs setLabel:OMLoc(@"tab.missions") forSegment:2];
    _languageControl.selectedSegment = (OMLocalization.shared.language == OMLanguageRussian) ? 1 : 0;
    _languageControl.toolTip = OMLoc(@"language.accessibility");
    [_languageControl setAccessibilityLabel:OMLoc(@"language.accessibility")];
    [_configurationToggle setTitle:OMLoc(@"config.toggle")];
    [_configurationToggle setAccessibilityLabel:OMLoc(@"config.toggle")];
    _configurationToggle.toolTip = OMLoc(@"config.tooltip");
    [_configurationCloseButton setAccessibilityLabel:OMLoc(@"config.close")];
    [_configurationPanel setAccessibilityLabel:OMLoc(@"config.panel")];
    _playButton.toolTip = OMLoc(@"playback.playPause.tooltip");
    _windowTitleLabel.stringValue = OMLoc(@"instrument.title");
    [_windowTitleLabel setAccessibilityLabel:OMLoc(@"instrument.title")];
    [self applyTransportControlStyles];
    [self updateAutoTourChrome];
    [self updateGlobus3DPipChrome];

    for (id child in @[_globus2D ?: [NSNull null], _globus3D ?: [NSNull null],
                       _earth3D ?: [NSNull null], _missions ?: [NSNull null],
                       _settings ?: [NSNull null]]) {
        if ([child respondsToSelector:@selector(applyLocalization)]) {
            [child applyLocalization];
        }
    }
    [self.window.contentView layoutSubtreeIfNeeded];
}

#pragma mark - Configuration aside panel

- (void)setConfigurationPanelVisible:(BOOL)visible {
    [self setConfigurationPanelVisible:visible animated:YES];
}

// Tests and programmatic callers can request the final layout immediately;
// toolbar and close-button actions use the animated sliding transition.
- (void)setConfigurationPanelVisible:(BOOL)visible animated:(BOOL)animated {
    if (visible && !_settings) {
        _settings = [[OMSettingsViewController alloc] initWithEngine:self.engine];
        NSView *settingsView = _settings.view;
        settingsView.translatesAutoresizingMaskIntoConstraints = NO;
        settingsView.wantsLayer = YES;
        settingsView.layer.cornerRadius = 9.0;
        settingsView.layer.masksToBounds = YES;
        [_configurationPanel addSubview:settingsView];
        [NSLayoutConstraint activateConstraints:@[
            [settingsView.leadingAnchor constraintEqualToAnchor:_configurationPanel.leadingAnchor constant:1],
            [settingsView.trailingAnchor constraintEqualToAnchor:_configurationPanel.trailingAnchor],
            [settingsView.topAnchor constraintEqualToAnchor:_configurationPanel.topAnchor],
            [settingsView.bottomAnchor constraintEqualToAnchor:_configurationPanel.bottomAnchor],
        ]];
    }
    if (visible) {
        // Keep the close affordance above the scrollable inspector content.
        [_configurationPanel addSubview:_configurationCloseButton
                           positioned:NSWindowAbove
                           relativeTo:_settings.view];
    }

    BOOL changed = (_configurationPanelVisible != visible) || (_configurationPanel.hidden == visible);
    _configurationPanelVisible = visible;
    [self updateGlobus2DOverlayInset];
    _configurationToggle.state = visible ? NSControlStateValueOn : NSControlStateValueOff;

    CGFloat pipTrailing = visible ? -(OMConfigurationPanelWidth + 16.0) : -16.0;
    // The Earth 3D camera tab lives at the top right; move it clear of the
    // aside just like the 2D inset's own top-right controls.
    [_earth3D setOverlayTrailingInset:(visible ? OMConfigurationPanelWidth : 0.0)];
    NSView *content = self.window.contentView;
    if (!animated || !changed) {
        _configurationPanel.hidden = !visible;
        _configurationPanel.alphaValue = 1.0;
        _configurationPanelOffset.constant = visible ? 0.0 : OMConfigurationPanelWidth;
        _globus3DPipTrailing.constant = pipTrailing;
        [content layoutSubtreeIfNeeded];
        return;
    }

    if (visible) {
        _configurationPanel.hidden = NO;
        _configurationPanel.alphaValue = 0.0;
        _configurationPanelOffset.constant = OMConfigurationPanelWidth;
        [content layoutSubtreeIfNeeded];
        [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
            context.duration = 0.24;
            context.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
            _configurationPanel.animator.alphaValue = 1.0;
            _configurationPanelOffset.animator.constant = 0.0;
            _globus3DPipTrailing.animator.constant = pipTrailing;
        } completionHandler:nil];
    } else {
        [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
            context.duration = 0.20;
            context.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseIn];
            self.configurationPanel.animator.alphaValue = 0.0;
            self.configurationPanelOffset.animator.constant = OMConfigurationPanelWidth;
            self.globus3DPipTrailing.animator.constant = pipTrailing;
        } completionHandler:^{
            self.configurationPanel.hidden = YES;
            self.configurationPanel.alphaValue = 1.0;
            self.configurationPanelOffset.constant = OMConfigurationPanelWidth;
            self.globus3DPipTrailing.constant = pipTrailing;
        }];
    }
}

- (void)hideConfigurationPanel:(id)sender {
    (void)sender;
    [self setConfigurationPanelVisible:NO];
}

- (void)toggleConfigurationPanel:(id)sender {
    // The toggle button owns the intent; deriving it from the current panel
    // state made rapid/duplicate action messages flip the panel back open.
    BOOL visible;
    if ([sender isKindOfClass:[NSButton class]]) {
        visible = ([(NSButton *)sender state] == NSControlStateValueOn);
    } else {
        visible = !self.configurationPanelVisible;
    }
    [self setConfigurationPanelVisible:visible];
}

- (NSViewController *)wrapperForView:(NSView *)view {
    NSViewController *vc = [[NSViewController alloc] initWithNibName:nil bundle:nil];
    NSView *container = [[NSView alloc] initWithFrame:NSZeroRect];
    view.translatesAutoresizingMaskIntoConstraints = NO;
    [container addSubview:view];
    [container addConstraints:[NSLayoutConstraint constraintsWithVisualFormat:@"H:|-0-[view]-0-|" options:0 metrics:nil views:@{@"view": view}]];
    [container addConstraints:[NSLayoutConstraint constraintsWithVisualFormat:@"V:|-0-[view]-0-|" options:0 metrics:nil views:@{@"view": view}]];
    vc.view = container;
    return vc;
}

- (void)swapChild:(NSViewController *)child {
    if (_currentChild) {
        [_currentChild.view removeFromSuperview];
    }
    _currentChild = child;
    // Resolve the aside constraints before installing a child: without this,
    // a not-yet-laid-out container has zero bounds and the 3D scene keeps its
    // loadView frame, leaving its overlay controls outside the visible view.
    [self.window.contentView layoutSubtreeIfNeeded];
    child.view.frame = _contentContainer.bounds;
    child.view.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    [_contentContainer addSubview:child.view];
}

- (void)tabChanged:(NSSegmentedControl *)sender {
    [self selectTab:sender.selectedSegment];
}

#pragma mark - Playback

- (void)togglePlay:(id)sender {
    (void)sender;
    [self stopAutoTour];
    _suppressEventStatus = NO;
    OMSimulationClock *clock = self.engine.clock;
    BOOL startingPlayback = !clock.playing;
    if (startingPlayback && self.engine.mission) {
        // Play always starts a route at its launch origin, whether the clock was
        // paused mid-flight, scrubbed away, or parked at the end of the route.
        // That puts Baikonur under the 2D Globus crosshair and in the 3D Vostok
        // view before the clock advances.
        clock.live = NO;
        clock.timeIntervalSince1970 = self.engine.mission.startDateIntervalSince1970;
        _scrubber.doubleValue = 0.0;
        _eventLabel.stringValue = @"";
        [self.engine setLandingMode:NO];
        [self.engine update];
    }
    clock.playing = !clock.playing;
    [self setPlayButtonPlaying:clock.playing];
}

- (void)speedChanged:(NSPopUpButton *)sender {
    [self stopAutoTour];
    _suppressEventStatus = NO;
    self.engine.clock.speed = pow(10.0, sender.indexOfSelectedItem);
}

- (void)scrubbed:(NSSlider *)sender {
    [self stopAutoTour];
    _suppressEventStatus = NO;
    if (self.engine.mission) {
        self.engine.clock.live = NO;
        self.engine.clock.timeIntervalSince1970 = self.engine.mission.startDateIntervalSince1970 + sender.doubleValue;
        [self.engine update];
    }
}

#pragma mark - Gagarin route auto-travel

- (void)toggleAutoTour:(id)sender {
    (void)sender;
    if (self.autoTourActive) {
        [self stopAutoTour];
        _suppressEventStatus = NO;
        _eventLabel.stringValue = @"";
    } else {
        [self startAutoTour];
    }
}

- (void)startAutoTour {
    if (self.autoTourActive || !self.engine.mission) return;

    OMSimulationClock *clock = self.engine.clock;
    _suppressEventStatus = YES;
    clock.live = NO;
    clock.playing = NO;
    clock.speed = 1.0;
    clock.timeIntervalSince1970 = self.engine.mission.startDateIntervalSince1970;
    [self setPlayButtonPlaying:NO];
    [self.engine setLandingMode:NO];
    [self.engine update];

    // The guided flight belongs to the Earth view so the Vostok is visible.
    [self selectTab:1];
    _autoTourActive = YES;
    _autoTourCameraMode = OMAutoTourCameraModeForMET(0.0);
    [self applyAutoTourCameraMode:_autoTourCameraMode];
    _autoTourStartedAt = [NSDate timeIntervalSinceReferenceDate];
    _autoTourDuration = MAX(1.0, OMAutoTourWallDuration);
    _eventLabel.stringValue = OMLoc(@"playback.autotravel");

    __weak OMWindowController *weakSelf = self;
    _autoTourTimer = [NSTimer scheduledTimerWithTimeInterval:1.0 / 30.0
                                                     repeats:YES
                                                       block:^(NSTimer *timer) {
        [weakSelf autoTourTick:timer];
    }];
    [self updateAutoTourChrome];
}

- (void)stopAutoTour {
    [_autoTourTimer invalidate];
    _autoTourTimer = nil;
    if (self.autoTourActive) {
        _autoTourActive = NO;
    }
    [self updateAutoTourChrome];
}

- (void)autoTourTick:(NSTimer *)timer {
    (void)timer;
    if (!self.autoTourActive) return;
    NSTimeInterval elapsed = [NSDate timeIntervalSinceReferenceDate] - _autoTourStartedAt;
    [self advanceAutoTourWithElapsedWallTime:elapsed];
}

- (void)advanceAutoTourWithElapsedWallTime:(NSTimeInterval)elapsed {
    if (!self.autoTourActive || !self.engine.mission) return;

    double progress = OMClamp01(elapsed / MAX(0.001, _autoTourDuration));
    double duration = self.engine.mission.durationSeconds;
    double met = progress * duration;

    self.engine.clock.timeIntervalSince1970 = self.engine.mission.startDateIntervalSince1970 + met;
    [self.engine update];

    OMEarthCameraMode mode = OMAutoTourCameraModeForMET(met);
    if (mode != _autoTourCameraMode) {
        _autoTourCameraMode = mode;
        [self applyAutoTourCameraMode:mode];
    }
    [self syncPlaybackUI];

    if (progress >= 1.0 - 1e-9) {
        [self stopAutoTour];
        self.eventLabel.stringValue = OMLoc(@"playback.autotravel.complete");
    }
}

- (void)applyAutoTourCameraMode:(OMEarthCameraMode)mode {
    if (!_earth3D) _earth3D = [[OMEarthSceneController alloc] initWithEngine:self.engine];
    (void)_earth3D.view;   // build the camera-mode control before selecting it
    [_earth3D setCameraMode:mode];
}

- (void)updateAutoTourChrome {
    if (!_autotravelButton) return;
    NSString *title = self.autoTourActive ? OMLoc(@"playback.autotravel.stop")
                                          : OMLoc(@"playback.autotravel");
    _autotravelButton.title = title;
    _autotravelButton.state = self.autoTourActive ? NSControlStateValueOn : NSControlStateValueOff;
    _autotravelButton.toolTip = OMLoc(@"playback.autotravel.tooltip");
    [_autotravelButton setAccessibilityLabel:title];
    [_autotravelButton setAccessibilityHelp:OMLoc(@"playback.autotravel.tooltip")];
    [self applyDefaultStyleToControl:_autotravelButton];
}

- (void)stopPlaybackIfRouteFinished {
    if (self.autoTourActive || !self.engine.mission) return;
    OMSimulationClock *clock = self.engine.clock;
    if (!clock.playing || clock.live) return;
    double met = clock.timeIntervalSince1970 - self.engine.mission.startDateIntervalSince1970;
    if (met >= self.engine.mission.durationSeconds - 0.5) {
        clock.playing = NO;
        [self setPlayButtonPlaying:NO];
    }
}

- (void)syncPlaybackUI {
    OMSimulationClock *clock = self.engine.clock;
    [self stopPlaybackIfRouteFinished];
    [self setPlayButtonPlaying:clock.playing];
    if (self.engine.mission) {
        double met = clock.timeIntervalSince1970 - self.engine.mission.startDateIntervalSince1970;
        _scrubber.maxValue = MAX(1.0, self.engine.mission.durationSeconds);
        // The guided route must keep the scrubber moving even if the user is
        // holding the knob; manual scrubbing still wins outside auto-travel.
        if (![_scrubber isHighlighted] || self.autoTourActive) {
            _scrubber.doubleValue = fmin(MAX(0.0, met), _scrubber.maxValue);
        }
        NSDate *d = [NSDate dateWithTimeIntervalSince1970:clock.timeIntervalSince1970];
        NSDateFormatter *f = [[NSDateFormatter alloc] init];
        f.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:0];
        f.dateFormat = @"yyyy-MM-dd HH:mm:ss";
        NSInteger hh = (NSInteger)(met / 3600);
        NSInteger mm = (NSInteger)(met / 60) % 60;
        NSInteger ss = (NSInteger)met % 60;
        _clockLabel.stringValue = [NSString stringWithFormat:@"MET %02ld:%02ld:%02ld   %@ UTC",
                                   (long)hh, (long)mm, (long)ss, [f stringFromDate:d]];
    }
}

#pragma mark - Engine delegate

- (void)engineDidUpdate:(OMSimulationEngine *)engine {
    (void)engine;
    // The engine timer already runs on the main run loop. Synchronizing there
    // keeps transport state (including auto-stop at route end) in step with
    // the update that produced it.
    if ([NSThread isMainThread]) {
        [self syncPlaybackUI];
    } else {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self syncPlaybackUI];
        });
    }
}

- (void)engine:(OMSimulationEngine *)engine didFireEvent:(OMMissionEvent *)event {
    (void)engine;
    dispatch_async(dispatch_get_main_queue(), ^{
        // Guided-flight status is owned by the auto-tour controller; stale
        // mission events must not overwrite it after the route completes.
        if (self.suppressEventStatus || self.autoTourActive) return;
        self.eventLabel.stringValue = [NSString stringWithFormat:@"• %@", event.name];
    });
}

#pragma mark - Window delegate & keys

- (void)windowWillClose:(NSNotification *)notification {
    (void)notification;
    [self stopAutoTour];
    [self.engine stop];
}

- (BOOL)windowShouldClose:(NSWindow *)sender {
    (void)sender;
    return YES;
}

@end
