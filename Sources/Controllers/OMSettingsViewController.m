#import "OMSettingsViewController.h"
#import "OMStore.h"
#import "OMConstants.h"
#import "OMLocalization.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

// Flipped document view so the inspector starts at the top and scrolls down.
@interface OMSettingsDocumentView : NSView
@end

@implementation OMSettingsDocumentView
- (BOOL)isFlipped { return YES; }
@end

@interface OMSettingsViewController ()
@property (nonatomic, strong) OMSimulationEngine *engine;
@property (nonatomic, strong) NSSlider *inclinationSlider;
@property (nonatomic, strong) NSTextField *inclinationField;
@property (nonatomic, strong) NSSlider *periodSlider;
@property (nonatomic, strong) NSTextField *periodField;
@property (nonatomic, strong) NSSlider *correctionSlider;
@property (nonatomic, strong) NSTextField *correctionField;
@property (nonatomic, strong) NSSlider *lambdaSlider;
@property (nonatomic, strong) NSTextField *lambdaField;
@property (nonatomic, strong) NSSlider *landingSlider;
@property (nonatomic, strong) NSTextField *landingField;
@property (nonatomic, strong) NSPopUpButton *terminatorPopup;
@property (nonatomic, strong) NSPopUpButton *mapPopup;
@property (nonatomic, strong) NSButton *graticuleCheck;
@property (nonatomic, strong) NSButton *shadingCheck;
@property (nonatomic, strong) NSButton *steppingCheck;
@property (nonatomic, strong) NSButton *match3DCheck;
@property (nonatomic, strong) NSMutableArray<NSDictionary *> *localizedBindings;
- (void)showError:(NSError *)error;
- (void)showLoadError:(NSError *)error;
- (void)showDeleteError:(NSError *)error;
- (void)showSavedConfigurationNamed:(NSString *)name;
- (void)showConfiguration:(OMGlobusConfiguration *)config;
@end

@implementation OMSettingsViewController

- (instancetype)initWithEngine:(OMSimulationEngine *)engine {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _engine = engine;
        _localizedBindings = [NSMutableArray array];
    }
    return self;
}

- (void)loadView {
    // The configuration lives in a narrow aside panel, so the form is a
    // scrollable, single-column inspector rather than a wide settings tab.
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 360, 640)];
    scroll.hasVerticalScroller = YES;
    scroll.autohidesScrollers = YES;   // show the scroller only when it is needed
    scroll.verticalScrollElasticity = NSScrollElasticityAllowed;
    scroll.drawsBackground = NO;
    scroll.borderType = NSNoBorder;
    scroll.translatesAutoresizingMaskIntoConstraints = NO;

    OMSettingsDocumentView *document = [[OMSettingsDocumentView alloc] initWithFrame:NSMakeRect(0, 0, 360, 800)];
    document.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.documentView = document;

    OMGlobusConfiguration *cfg = self.engine.globusModel.configuration;

    NSStackView *stack = [NSStackView stackViewWithViews:@[]];
    stack.orientation = NSUserInterfaceLayoutOrientationVertical;
    // Leading alignment keeps the title, subtitle and every inspector row
    // flush with the left edge in both languages.
    stack.alignment = NSLayoutAttributeLeading;
    stack.spacing = 11;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [document addSubview:stack];

    NSTextField *title = [NSTextField labelWithString:OMLoc(@"settings.title")];
    title.font = [NSFont systemFontOfSize:15 weight:NSFontWeightSemibold];
    title.alignment = NSTextAlignmentLeft;
    [title setAccessibilityIdentifier:@"settingsTitle"];
    [stack addArrangedSubview:title];
    [self bindLabel:title key:@"settings.title"];
    NSTextField *subtitle = [NSTextField labelWithString:OMLoc(@"settings.subtitle")];
    subtitle.font = [NSFont systemFontOfSize:11];
    subtitle.alignment = NSTextAlignmentLeft;
    [subtitle setAccessibilityIdentifier:@"settingsSubtitle"];
    subtitle.textColor = [NSColor secondaryLabelColor];
    [stack addArrangedSubview:subtitle];
    [self bindLabel:subtitle key:@"settings.subtitle"];
    [stack setCustomSpacing:3 afterView:title];

    // --- Inclination (globe axis angle) ---
    _inclinationSlider = [NSSlider sliderWithValue:cfg.inclinationDeg minValue:0 maxValue:90 target:self action:@selector(changed:)];
    [_inclinationSlider setAccessibilityIdentifier:@"settings.inclination.slider"];
    _inclinationField = [self field];
    [stack addArrangedSubview:[self sliderRow:@"settings.inclination"
                                       slider:_inclinationSlider
                                        field:_inclinationField]];

    // --- Nominal orbital period (91.85 nominal, like the real cone cam) ---
    _periodSlider = [NSSlider sliderWithValue:cfg.nominalPeriodMinutes minValue:80 maxValue:110 target:self action:@selector(changed:)];
    [_periodSlider setAccessibilityIdentifier:@"settings.period.slider"];
    _periodField = [self field];
    [stack addArrangedSubview:[self sliderRow:@"settings.period"
                                       slider:_periodSlider
                                        field:_periodField]];

    // --- КОРРЕКЦИЯ period correction ---
    _correctionSlider = [NSSlider sliderWithValue:cfg.periodCorrectionMinutes minValue:-5 maxValue:5 target:self action:@selector(changed:)];
    [_correctionSlider setAccessibilityIdentifier:@"settings.correction.slider"];
    _correctionField = [self field];
    [stack addArrangedSubview:[self sliderRow:@"settings.correction"
                                       slider:_correctionSlider
                                        field:_correctionField]];

    // --- λ0 (Э dial) ---
    _lambdaSlider = [NSSlider sliderWithValue:cfg.lambda0Deg minValue:-180 maxValue:180 target:self action:@selector(changed:)];
    [_lambdaSlider setAccessibilityIdentifier:@"settings.lambda.slider"];
    _lambdaField = [self field];
    [stack addArrangedSubview:[self sliderRow:@"settings.lambda"
                                       slider:_lambdaSlider
                                        field:_lambdaField]];

    // --- Landing angle (место посадки) ---
    _landingSlider = [NSSlider sliderWithValue:cfg.landingAngleDeg minValue:0 maxValue:180 target:self action:@selector(changed:)];
    [_landingSlider setAccessibilityIdentifier:@"settings.landingAngle.slider"];
    _landingField = [self field];
    [stack addArrangedSubview:[self sliderRow:@"settings.landingAngle"
                                       slider:_landingSlider
                                        field:_landingField]];

    // --- Terminator mode ---
    _terminatorPopup = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    [self bindPopup:_terminatorPopup
               keys:@[@"settings.terminator.epoch", @"settings.terminator.live", @"settings.terminator.fixed"]];
    [_terminatorPopup selectItemAtIndex:cfg.terminatorMode];
    _terminatorPopup.target = self;
    _terminatorPopup.action = @selector(changed:);
    [_terminatorPopup setAccessibilityIdentifier:@"settings.terminator.popup"];
    [stack addArrangedSubview:[self controlRow:@"settings.terminator" control:_terminatorPopup]];

    // --- Map style ---
    _mapPopup = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    [self bindPopup:_mapPopup
               keys:@[@"settings.map.soviet", @"settings.map.modern"]];
    [_mapPopup selectItemAtIndex:MIN(1, MAX(0, cfg.mapStyle))];
    _mapPopup.target = self;
    _mapPopup.action = @selector(changed:);
    [_mapPopup setAccessibilityIdentifier:@"settings.map.popup"];
    [stack addArrangedSubview:[self controlRow:@"settings.map" control:_mapPopup]];

    // --- Checkboxes ---
    _graticuleCheck = [NSButton checkboxWithTitle:OMLoc(@"settings.graticule") target:self action:@selector(changed:)];
    _graticuleCheck.state = cfg.showGraticule ? NSControlStateValueOn : NSControlStateValueOff;
    [_graticuleCheck setAccessibilityIdentifier:@"settings.graticule.check"];
    [stack addArrangedSubview:_graticuleCheck];
    [self bindButton:_graticuleCheck key:@"settings.graticule"];

    _shadingCheck = [NSButton checkboxWithTitle:OMLoc(@"settings.shading") target:self action:@selector(changed:)];
    _shadingCheck.state = cfg.dayNightShading ? NSControlStateValueOn : NSControlStateValueOff;
    [_shadingCheck setAccessibilityIdentifier:@"settings.shading.check"];
    [stack addArrangedSubview:_shadingCheck];
    [self bindButton:_shadingCheck key:@"settings.shading"];

    _steppingCheck = [NSButton checkboxWithTitle:OMLoc(@"settings.stepping") target:self action:@selector(changed:)];
    _steppingCheck.state = cfg.solenoidStepping ? NSControlStateValueOn : NSControlStateValueOff;
    [_steppingCheck setAccessibilityIdentifier:@"settings.stepping.check"];
    [stack addArrangedSubview:_steppingCheck];
    [self bindButton:_steppingCheck key:@"settings.stepping"];

    _match3DCheck = [NSButton checkboxWithTitle:OMLoc(@"settings.match3D") target:self action:@selector(changed:)];
    _match3DCheck.state = cfg.match3DGlobusView ? NSControlStateValueOn : NSControlStateValueOff;
    _match3DCheck.toolTip = OMLoc(@"settings.match3D.help");
    [_match3DCheck setAccessibilityIdentifier:@"settings.match3D.check"];
    [stack addArrangedSubview:_match3DCheck];
    [self bindButton:_match3DCheck key:@"settings.match3D"];

    // --- Configuration actions ---
    NSBox *separator = [[NSBox alloc] initWithFrame:NSZeroRect];
    separator.boxType = NSBoxSeparator;
    [stack addArrangedSubview:separator];

    NSArray<NSString *> *keys = @[@"settings.save", @"settings.load",
                                  @"settings.delete", @"settings.reset"];
    NSArray<NSString *> *selNames = @[@"saveConfig:", @"loadConfig:",
                                      @"deleteConfig:", @"resetConfig:"];
    for (NSInteger i = 0; i < keys.count; i++) {
        NSButton *b = [NSButton buttonWithTitle:OMLoc(keys[i]) target:self action:NSSelectorFromString(selNames[i])];
        b.bezelStyle = NSBezelStyleRounded;
        [b setAccessibilityIdentifier:keys[i]];
        [stack addArrangedSubview:b];
        [b.widthAnchor constraintEqualToAnchor:stack.widthAnchor].active = YES;
        [self bindButton:b key:keys[i]];
    }

    // The document height is driven by the stack's intrinsic height, so the
    // clip view can actually scroll when the inspector is taller than the
    // window. Pinning the bottom (not just <=) is what gives it a height.
    [NSLayoutConstraint activateConstraints:@[
        [document.widthAnchor constraintEqualToAnchor:scroll.contentView.widthAnchor],
        [stack.leadingAnchor constraintEqualToAnchor:document.leadingAnchor constant:16],
        [stack.trailingAnchor constraintEqualToAnchor:document.trailingAnchor constant:-16],
        [stack.topAnchor constraintEqualToAnchor:document.topAnchor constant:16],
        [stack.bottomAnchor constraintEqualToAnchor:document.bottomAnchor constant:-16],
    ]];

    [self refreshFields];
    [scroll setAccessibilityElement:YES];
    [scroll setAccessibilityIdentifier:@"settingsView"];
    [scroll setAccessibilityRole:NSAccessibilityGroupRole];
    [scroll setAccessibilityLabel:OMLoc(@"settings.accessibility")];
    self.view = scroll;
}

#pragma mark - Localization

- (void)bindLabel:(NSTextField *)label key:(NSString *)key {
    [self.localizedBindings addObject:@{ @"control": label, @"key": key }];
}

- (void)bindButton:(NSButton *)button key:(NSString *)key {
    [self.localizedBindings addObject:@{ @"control": button, @"key": key }];
}

- (void)bindPopup:(NSPopUpButton *)popup keys:(NSArray<NSString *> *)keys {
    NSInteger previous = popup.numberOfItems > 0 ? popup.indexOfSelectedItem : 0;
    [popup removeAllItems];
    for (NSString *key in keys) {
        [popup addItemWithTitle:OMLoc(key)];
    }
    if (previous >= 0 && previous < (NSInteger)keys.count) {
        [popup selectItemAtIndex:previous];
    }
    [self.localizedBindings addObject:@{ @"control": popup, @"keys": keys }];
}

- (void)applyLocalization {
    for (NSDictionary *binding in self.localizedBindings) {
        id control = binding[@"control"];
        NSArray<NSString *> *keys = binding[@"keys"];
        if (keys.count > 0 && [control isKindOfClass:[NSPopUpButton class]]) {
            NSPopUpButton *popup = control;
            NSInteger selected = popup.indexOfSelectedItem;
            [popup removeAllItems];
            for (NSString *key in keys) [popup addItemWithTitle:OMLoc(key)];
            if (selected >= 0 && selected < (NSInteger)keys.count) [popup selectItemAtIndex:selected];
            continue;
        }
        NSString *key = binding[@"key"];
        if (!key) continue;
        if ([control isKindOfClass:[NSButton class]]) {
            [(NSButton *)control setTitle:OMLoc(key)];
        } else if ([control isKindOfClass:[NSTextField class]]) {
            [(NSTextField *)control setStringValue:OMLoc(key)];
        }
    }
    _match3DCheck.toolTip = OMLoc(@"settings.match3D.help");
    [self.view setAccessibilityLabel:OMLoc(@"settings.accessibility")];
    [self.view setNeedsDisplay:YES];
}

- (NSTextField *)field {
    NSTextField *f = [NSTextField textFieldWithString:@""];
    f.alignment = NSTextAlignmentRight;
    f.font = [NSFont monospacedDigitSystemFontOfSize:11 weight:NSFontWeightRegular];
    f.translatesAutoresizingMaskIntoConstraints = NO;
    [f.widthAnchor constraintEqualToConstant:76].active = YES;
    return f;
}

- (NSTextField *)captionLabel:(NSString *)key {
    NSTextField *label = [NSTextField labelWithString:OMLoc(key)];
    label.font = [NSFont systemFontOfSize:11 weight:NSFontWeightMedium];
    label.textColor = [NSColor secondaryLabelColor];
    label.maximumNumberOfLines = 2;
    label.lineBreakMode = NSLineBreakByWordWrapping;
    [label setContentHuggingPriority:NSLayoutPriorityDefaultLow
                      forOrientation:NSLayoutConstraintOrientationHorizontal];
    [label setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow
                                    forOrientation:NSLayoutConstraintOrientationHorizontal];
    [self bindLabel:label key:key];
    return label;
}

- (NSStackView *)sliderRow:(NSString *)key slider:(NSSlider *)slider field:(NSTextField *)field {
    NSTextField *label = [self captionLabel:key];
    NSStackView *top = [NSStackView stackViewWithViews:@[label, field]];
    top.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    top.alignment = NSLayoutAttributeCenterY;
    top.spacing = 8;

    NSStackView *row = [NSStackView stackViewWithViews:@[top, slider]];
    row.orientation = NSUserInterfaceLayoutOrientationVertical;
    row.alignment = NSLayoutAttributeWidth;
    row.spacing = 3;
    [top.widthAnchor constraintEqualToAnchor:row.widthAnchor].active = YES;
    [slider.widthAnchor constraintEqualToAnchor:row.widthAnchor].active = YES;
    return row;
}

- (NSStackView *)controlRow:(nullable NSString *)key control:(NSView *)control {
    NSMutableArray<NSView *> *views = [NSMutableArray array];
    if (key) [views addObject:[self captionLabel:key]];
    [views addObject:control];
    NSStackView *row = [NSStackView stackViewWithViews:views];
    row.orientation = NSUserInterfaceLayoutOrientationVertical;
    row.alignment = NSLayoutAttributeWidth;
    row.spacing = 3;
    [control.widthAnchor constraintEqualToAnchor:row.widthAnchor].active = YES;
    return row;
}

- (void)refreshFields {
    OMGlobusConfiguration *cfg = self.engine.globusModel.configuration;
    _inclinationField.stringValue = [NSString stringWithFormat:@"%.2f", cfg.inclinationDeg];
    _periodField.stringValue = [NSString stringWithFormat:@"%.2f", cfg.nominalPeriodMinutes];
    _correctionField.stringValue = [NSString stringWithFormat:@"%+.2f", cfg.periodCorrectionMinutes];
    _lambdaField.stringValue = [NSString stringWithFormat:@"%+.1f", cfg.lambda0Deg];
    _landingField.stringValue = [NSString stringWithFormat:@"%.0f", cfg.landingAngleDeg];
}

- (void)changed:(id)sender {
    (void)sender;
    OMGlobusConfiguration *cfg = self.engine.globusModel.configuration;
    cfg.inclinationDeg = _inclinationSlider.doubleValue;
    cfg.nominalPeriodMinutes = _periodSlider.doubleValue;
    cfg.periodCorrectionMinutes = _correctionSlider.doubleValue;
    cfg.lambda0Deg = _lambdaSlider.doubleValue;
    cfg.landingAngleDeg = _landingSlider.doubleValue;
    cfg.terminatorMode = (OMTerminatorMode)_terminatorPopup.indexOfSelectedItem;
    cfg.mapStyle = (OMMapStyle)_mapPopup.indexOfSelectedItem;
    cfg.showGraticule = (_graticuleCheck.state == NSControlStateValueOn);
    cfg.dayNightShading = (_shadingCheck.state == NSControlStateValueOn);
    cfg.solenoidStepping = (_steppingCheck.state == NSControlStateValueOn);
    cfg.match3DGlobusView = (_match3DCheck.state == NSControlStateValueOn);
    [self.engine applyConfiguration];
    [self.engine update];
    [self refreshFields];
}

#pragma mark - Configuration persistence

// Save adds a named entry to the same library the Load list reads; it no longer
// opens a save sheet and disappears from the app's own configuration list.
- (void)saveConfig:(id)sender {
    (void)sender;
    NSAlert *alert = [NSAlert new];
    alert.messageText = OMLoc(@"settings.saveTitle");
    alert.informativeText = OMLoc(@"settings.configName");
    NSTextField *input = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 240, 24)];
    input.stringValue = OMLoc(@"settings.defaultName");
    [input setAccessibilityIdentifier:@"settings.configNameField"];
    alert.accessoryView = input;
    [alert addButtonWithTitle:OMLoc(@"common.save")];
    [alert addButtonWithTitle:OMLoc(@"common.cancel")];
    if ([alert runModal] != NSAlertFirstButtonReturn) return;

    NSError *error = nil;
    if (![self saveConfigurationNamed:input.stringValue error:&error]) {
        [self showError:error];
        return;
    }
    NSString *name = [input.stringValue stringByTrimmingCharactersInSet:
                      [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (name.length == 0) name = OMLoc(@"settings.defaultName");
    [self showSavedConfigurationNamed:name];
}

- (BOOL)saveConfigurationNamed:(NSString *)name error:(NSError **)error {
    return [OMConfigStore saveConfiguration:self.engine.globusModel.configuration
                                       name:name
                                      error:error];
}

- (void)showSavedConfigurationNamed:(NSString *)name {
    NSAlert *alert = [NSAlert new];
    alert.messageText = OMLoc(@"settings.alert.savedTitle");
    alert.informativeText = [NSString stringWithFormat:OMLoc(@"settings.alert.savedFormat"), name];
    [alert addButtonWithTitle:OMLoc(@"common.ok")];
    [alert runModal];
}

- (void)showError:(NSError *)error {
    NSAlert *alert = [NSAlert new];
    alert.messageText = OMLoc(@"settings.alert.saveFailed");
    alert.informativeText = error.localizedDescription ?: @"";
    [alert runModal];
}

- (void)showLoadError:(NSError *)error {
    NSAlert *alert = [NSAlert new];
    alert.messageText = OMLoc(@"settings.alert.loadFailed");
    alert.informativeText = error.localizedDescription ?: @"";
    [alert runModal];
}

- (void)loadConfig:(id)sender {
    (void)sender;
    NSString *diskChoice = OMLoc(@"settings.loadFromDisk");
    NSAlert *alert = [NSAlert new];
    alert.messageText = OMLoc(@"settings.alert.loadTitle");
    NSPopUpButton *pick = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(0, 0, 260, 26) pullsDown:NO];
    for (NSDictionary *item in [OMConfigStore savedConfigurations]) {
        [pick addItemWithTitle:[item[@"name"] isKindOfClass:[NSString class]] ? item[@"name"] : OMLoc(@"settings.unnamed")];
    }
    [pick addItemWithTitle:diskChoice];
    alert.accessoryView = pick;
    [alert addButtonWithTitle:OMLoc(@"common.load")];
    [alert addButtonWithTitle:OMLoc(@"common.cancel")];
    if ([alert runModal] != NSAlertFirstButtonReturn) return;

    NSError *error = nil;
    OMGlobusConfiguration *config = nil;
    if ([pick.titleOfSelectedItem isEqualToString:diskChoice]) {
        NSOpenPanel *panel = [NSOpenPanel openPanel];
        panel.title = OMLoc(@"settings.load");
        UTType *configType = [UTType typeWithIdentifier:@"com.sid.globusconfig"] ?: UTTypeJSON;
        panel.allowedContentTypes = @[configType, UTTypeJSON];
        panel.allowsMultipleSelection = NO;
        if ([panel runModal] != NSModalResponseOK) return;
        config = [OMConfigStore configurationFromURL:panel.URL error:&error];
    } else {
        config = [OMConfigStore configurationNamed:pick.titleOfSelectedItem];
    }
    if (!config) {
        [self showLoadError:error];
        return;
    }

    self.engine.globusModel.configuration = config;
    [self.engine applyConfiguration];
    [self.engine update];
    [self showConfiguration:config];
}

- (void)deleteConfig:(id)sender {
    (void)sender;
    NSArray<NSDictionary *> *saved = [OMConfigStore savedConfigurations];
    if (saved.count == 0) {
        NSAlert *empty = [NSAlert new];
        empty.messageText = OMLoc(@"settings.alert.deleteTitle");
        empty.informativeText = OMLoc(@"settings.alert.deleteEmpty");
        [empty addButtonWithTitle:OMLoc(@"common.ok")];
        [empty runModal];
        return;
    }

    NSPopUpButton *pick = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(0, 0, 260, 26) pullsDown:NO];
    for (NSDictionary *item in saved) {
        [pick addItemWithTitle:[item[@"name"] isKindOfClass:[NSString class]] ? item[@"name"] : OMLoc(@"settings.unnamed")];
    }
    NSAlert *choose = [NSAlert new];
    choose.messageText = OMLoc(@"settings.alert.deleteTitle");
    choose.informativeText = OMLoc(@"settings.configName");
    choose.accessoryView = pick;
    [choose addButtonWithTitle:OMLoc(@"common.delete")];
    [choose addButtonWithTitle:OMLoc(@"common.cancel")];
    if ([choose runModal] != NSAlertFirstButtonReturn) return;

    NSString *name = pick.titleOfSelectedItem;
    NSAlert *confirm = [NSAlert new];
    confirm.messageText = OMLoc(@"settings.alert.deleteTitle");
    confirm.informativeText = [NSString stringWithFormat:OMLoc(@"settings.alert.deleteFormat"), name];
    [confirm addButtonWithTitle:OMLoc(@"common.delete")];
    [confirm addButtonWithTitle:OMLoc(@"common.cancel")];
    if ([confirm runModal] != NSAlertFirstButtonReturn) return;

    NSError *error = nil;
    if (![self deleteConfigurationNamed:name error:&error]) {
        [self showDeleteError:error];
        return;
    }
    NSAlert *done = [NSAlert new];
    done.messageText = OMLoc(@"settings.alert.deletedTitle");
    done.informativeText = [NSString stringWithFormat:OMLoc(@"settings.alert.deletedFormat"), name];
    [done addButtonWithTitle:OMLoc(@"common.ok")];
    [done runModal];
}

- (BOOL)deleteConfigurationNamed:(NSString *)name error:(NSError **)error {
    return [OMConfigStore deleteConfigurationNamed:name error:error];
}

- (void)showDeleteError:(NSError *)error {
    NSAlert *alert = [NSAlert new];
    alert.messageText = OMLoc(@"settings.alert.deleteFailed");
    alert.informativeText = error.localizedDescription ?: @"";
    [alert runModal];
}

- (void)showConfiguration:(OMGlobusConfiguration *)cfg {
    _inclinationSlider.doubleValue = cfg.inclinationDeg;
    _periodSlider.doubleValue = cfg.nominalPeriodMinutes;
    _correctionSlider.doubleValue = cfg.periodCorrectionMinutes;
    _lambdaSlider.doubleValue = cfg.lambda0Deg;
    _landingSlider.doubleValue = cfg.landingAngleDeg;
    [_terminatorPopup selectItemAtIndex:MIN(2, MAX(0, cfg.terminatorMode))];
    [_mapPopup selectItemAtIndex:MIN(1, MAX(0, cfg.mapStyle))];
    _graticuleCheck.state = cfg.showGraticule ? NSControlStateValueOn : NSControlStateValueOff;
    _shadingCheck.state = cfg.dayNightShading ? NSControlStateValueOn : NSControlStateValueOff;
    _steppingCheck.state = cfg.solenoidStepping ? NSControlStateValueOn : NSControlStateValueOff;
    _match3DCheck.state = cfg.match3DGlobusView ? NSControlStateValueOn : NSControlStateValueOff;
    [self refreshFields];
}

- (void)resetConfig:(id)sender {
    (void)sender;
    // Restore the historical settings and all live readout values, including
    // the revolution counter, event state and MET 00:00:00.
    [self.engine loadMission:[OMMission vostok1Preset]];
    [self.engine resetMissionToLaunch];
    [self showConfiguration:self.engine.globusModel.configuration];
}

@end
