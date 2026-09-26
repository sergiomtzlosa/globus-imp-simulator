#import <XCTest/XCTest.h>
#import <AppKit/AppKit.h>
#import <SceneKit/SceneKit.h>
#import <simd/simd.h>
#import "OMWindowController.h"
#import "OMHelpWindowController.h"
#import "OMRadioTranscript.h"
#import "OMRadioWindowController.h"
#import "OMMissionsViewController.h"
#import "OMStore.h"
#import "OMGlobusInstrumentView.h"
#import "OMGlobusSceneController.h"
#import "OMEarthSceneController.h"
#import "OMContrastControls.h"
#import "OMSceneFactory.h"
#import "OMMapTextureFactory.h"
#import "OMSimulationEngine.h"
#import "OMMission.h"
#import "OMLocalization.h"
#import "OMSettingsViewController.h"
#import "OMConstants.h"
#import "OMRouteTrack.h"

@interface OMGlobusInstrumentView (OMTesting)
- (void)ensureTextures;
- (void)rebuildGlobeIfNeeded;
@end

static NSView *OMFindViewWithIdentifier(NSView *root, NSString *identifier) {
    if ([[root accessibilityIdentifier] isEqualToString:identifier]) return root;
    for (NSView *sub in root.subviews) {
        NSView *found = OMFindViewWithIdentifier(sub, identifier);
        if (found) return found;
    }
    return nil;
}

static SCNNode *OMFindNodeNamed(SCNNode *root, NSString *name) {
    if ([root.name isEqualToString:name]) return root;
    for (SCNNode *child in root.childNodes) {
        SCNNode *found = OMFindNodeNamed(child, name);
        if (found) return found;
    }
    return nil;
}

static SCNGeometrySource *OMGeometrySource(SCNGeometry *geometry, NSString *semantic) {
    return [geometry geometrySourcesForSemantic:semantic].firstObject;
}

static void OMCollectStrings(NSView *root, NSMutableArray<NSString *> *out) {
    if ([root isKindOfClass:[NSTextField class]]) {
        NSString *s = [(NSTextField *)root stringValue];
        if (s.length) [out addObject:s];
    } else if ([root isKindOfClass:[NSButton class]]) {
        NSString *s = [(NSButton *)root title];
        if (s.length) [out addObject:s];
    }
    for (NSView *sub in root.subviews) OMCollectStrings(sub, out);
}

static BOOL OMViewIsDescendant(NSView *view, NSView *ancestor) {
    for (NSView *v = view.superview; v != nil; v = v.superview) {
        if (v == ancestor) return YES;
    }
    return NO;
}

static NSMenuItem *OMFindMenuItem(NSMenu *menu, SEL action) {
    for (NSMenuItem *item in menu.itemArray) {
        if (item.action == action) return item;
        NSMenuItem *found = item.submenu ? OMFindMenuItem(item.submenu, action) : nil;
        if (found) return found;
    }
    return nil;
}

static NSMenu *OMFindSubmenu(NSMenu *menu, NSString *title) {
    for (NSMenuItem *item in menu.itemArray) {
        if ([item.title isEqualToString:title]) return item.submenu;
    }
    return nil;
}

static NSColor *OMAttributedTextColor(NSAttributedString *string) {
    if (string.length == 0) return nil;
    id color = [string attribute:NSForegroundColorAttributeName
                         atIndex:0
                  effectiveRange:NULL];
    return [color isKindOfClass:[NSColor class]] ? color : nil;
}

static void OMAssertSystemStyledControl(NSButton *button, NSString *identifier) {
    XCTAssertTrue([button isKindOfClass:[NSButton class]], @"missing %@", identifier);
    XCTAssertEqual(button.alignment, NSTextAlignmentCenter, @"%@ control alignment", identifier);
    XCTAssertNil(button.contentTintColor, @"%@ uses the system tint", identifier);
    XCTAssertNil(OMAttributedTextColor(button.attributedTitle),
                 @"%@ uses the system text color", identifier);
    CGColorRef fill = button.layer ? button.layer.backgroundColor : NULL;
    CGFloat fillAlpha = fill ? [NSColor colorWithCGColor:fill].alphaComponent : 0.0;
    XCTAssertLessThan(fillAlpha, 0.01, @"%@ has no custom fill", identifier);
    CGFloat borderWidth = button.layer ? button.layer.borderWidth : 0.0;
    XCTAssertEqual(borderWidth, 0.0, @"%@ has no custom border", identifier);
}

static void OMAssertCenteredTransportButtons(NSView *root, NSArray<NSString *> *identifiers) {
    [root layoutSubtreeIfNeeded];
    for (NSString *identifier in identifiers) {
        NSButton *button = (NSButton *)OMFindViewWithIdentifier(root, identifier);
        OMAssertSystemStyledControl(button, identifier);
        XCTAssertEqualWithAccuracy(NSHeight(button.frame), 32.0, 1.0,
                                   @"%@ keeps the shared height", identifier);
    }
}

@interface OMApplicationTests : XCTestCase
@end

@implementation OMApplicationTests

- (void)setUp {
    [super setUp];
    OMLocalization.shared.language = OMLanguageEnglish;
}

- (void)tearDown {
    OMLocalization.shared.language = OMLanguageEnglish;
    [super tearDown];
}

#pragma mark - Localization

- (void)testLocalizationProvidesEnglishAndRussian {
    XCTAssertEqualObjects([OMLocalization localizedStringForKey:@"tab.globus2d" language:OMLanguageEnglish],
                          @"Globus 2D");
    XCTAssertEqualObjects([OMLocalization localizedStringForKey:@"tab.globus2d" language:OMLanguageRussian],
                          @"Глобус 2D");
    XCTAssertEqualObjects([OMLocalization localizedStringForKey:@"settings.title" language:OMLanguageRussian],
                          @"Конфигурация");
    XCTAssertEqualObjects([OMLocalization localizedStringForKey:@"missing.key" language:OMLanguageRussian],
                          @"missing.key");
}

- (void)testHelpTextAndWindowRefreshOnLanguageChange {
    XCTAssertTrue([[OMLocalization localizedStringForKey:@"help.body" language:OMLanguageEnglish]
                   containsString:@"CREATING A CONFIGURATION"]);
    XCTAssertTrue([[OMLocalization localizedStringForKey:@"help.body" language:OMLanguageRussian]
                   containsString:@"СОЗДАНИЕ КОНФИГУРАЦИИ"]);

    OMHelpWindowController *help = [[OMHelpWindowController alloc] init];
    XCTAssertEqualObjects(help.window.title, @"Globus IMP Simulator — Help");
    XCTAssertTrue([help.helpTextView.string containsString:@"QUICK START"]);
    XCTAssertTrue([help.helpTextView.string containsString:@"CREATING A CONFIGURATION"]);

    OMLocalization.shared.language = OMLanguageRussian;
    XCTAssertEqualObjects(help.window.title, @"«Глобус ИМП» — справка");
    XCTAssertTrue([help.helpTextView.string containsString:@"БЫСТРЫЙ СТАРТ"]);
    XCTAssertTrue([help.helpTextView.string containsString:@"СОЗДАНИЕ КОНФИГУРАЦИИ"]);
    XCTAssertTrue([help.helpTextView.string containsString:@"колесо мыши"],
                  @"Russian help documents the scroll-wheel zoom gesture");
    XCTAssertTrue([help.helpTextView.string containsString:@"Сбросить вид"],
                  @"Russian help documents the 2D reset control");
    XCTAssertTrue([help.helpTextView.string containsString:@"колесом и щипком работает без щелчка"],
                  @"Russian help documents click-free wheel and pinch zoom in every camera mode");
    XCTAssertTrue([help.helpTextView.string containsString:@"Слева"],
                  @"Russian help places the camera tab on the left");

    OMLocalization.shared.language = OMLanguageEnglish;
    XCTAssertTrue([help.helpTextView.string containsString:@"mouse wheel"],
                  @"English help documents the scroll-wheel zoom gesture");
    XCTAssertTrue([help.helpTextView.string containsString:@"pinch"],
                  @"English help documents trackpad pinch zoom");
    XCTAssertTrue([help.helpTextView.string containsString:@"Reset view"],
                  @"English help documents the 2D reset control");
    XCTAssertTrue([help.helpTextView.string containsString:@"camera tab on the left"],
                  @"English help places the camera tab on the left");
    [help close];
}

- (void)testLanguagePersistsInUserDefaults {
    OMLocalization.shared.language = OMLanguageRussian;
    XCTAssertEqual([[NSUserDefaults standardUserDefaults] integerForKey:OMLanguageDefaultsKey],
                   (NSInteger)OMLanguageRussian);
    OMLocalization.shared.language = OMLanguageEnglish;
    XCTAssertEqual([[NSUserDefaults standardUserDefaults] integerForKey:OMLanguageDefaultsKey],
                   (NSInteger)OMLanguageEnglish);
}

- (void)testLanguageSwitchUpdatesWindowChromeAndInspector {
    OMWindowController *wc = [[OMWindowController alloc] init];
    [wc setConfigurationPanelVisible:YES animated:NO];
    [wc selectTab:2];

    NSSegmentedControl *tabs = (NSSegmentedControl *)OMFindViewWithIdentifier(wc.window.contentView, @"mainTabs");
    NSSegmentedControl *language = (NSSegmentedControl *)OMFindViewWithIdentifier(wc.window.contentView, @"languageControl");
    NSButton *configToggle = (NSButton *)OMFindViewWithIdentifier(wc.window.contentView, @"configurationToggle");
    XCTAssertTrue([language isKindOfClass:[NSSegmentedControl class]]);
    XCTAssertEqual(language.segmentCount, 2);
    XCTAssertEqual(language.selectedSegment, 0);
    XCTAssertEqualObjects([tabs labelForSegment:0], @"Globus 2D");

    NSTextField *titleLabel = (NSTextField *)OMFindViewWithIdentifier(wc.window.contentView, @"windowTitle");
    XCTAssertTrue([titleLabel isKindOfClass:[NSTextField class]]);
    XCTAssertEqualObjects(titleLabel.stringValue, @"GLOBUS");
    XCTAssertEqualWithAccuracy(NSMidX(titleLabel.frame), NSMidX(wc.window.contentView.frame), 1.0);

    OMLocalization.shared.language = OMLanguageRussian;

    XCTAssertEqualObjects(wc.window.title, @"Глобус ИМП — симулятор «Восток-1»");
    XCTAssertEqualObjects(titleLabel.stringValue, @"ГЛОБУС");
    XCTAssertEqualObjects([tabs labelForSegment:0], @"Глобус 2D");
    XCTAssertEqualObjects([tabs labelForSegment:1], @"«Восток» и Земля 3D");
    XCTAssertEqualObjects([tabs labelForSegment:2], @"Полёты");
    XCTAssertEqual(language.selectedSegment, 1);
    XCTAssertEqualObjects(configToggle.title, @"Конфигурация");

    NSView *settings = OMFindViewWithIdentifier(wc.window.contentView, @"settingsView");
    NSMutableArray<NSString *> *settingsStrings = [NSMutableArray array];
    OMCollectStrings(settings, settingsStrings);
    XCTAssertTrue([settingsStrings containsObject:@"Конфигурация"], @"settings title in Russian");
    XCTAssertTrue([settingsStrings containsObject:@"Сохранить конфигурацию…"], @"settings save button in Russian");
    XCTAssertFalse([settingsStrings containsObject:@"Скачать конфигурацию…"], @"Download button is gone");

    NSView *missions = OMFindViewWithIdentifier(wc.window.contentView, @"missionsView");
    NSMutableArray<NSString *> *missionStrings = [NSMutableArray array];
    OMCollectStrings(missions, missionStrings);
    XCTAssertTrue([missionStrings containsObject:@"Загрузить"], @"missions load button in Russian");
    NSTableView *routeTable = (NSTableView *)OMFindViewWithIdentifier(missions, @"routeTable");
    XCTAssertEqualObjects(routeTable.tableColumns.firstObject.title, @"Маршрут");

    [wc selectTab:0];
    NSView *instrument = OMFindViewWithIdentifier(wc.window.contentView, @"globus2DInstrument");
    XCTAssertEqualObjects([instrument accessibilityLabel], @"Прибор «Глобус ИМП» 2D");
    NSButton *pipToggle = (NSButton *)OMFindViewWithIdentifier(wc.window.contentView, @"globus3DPipToggle");
    XCTAssertEqualObjects(pipToggle.toolTip, @"Показать или скрыть 3D-вставку «Глобус»");
    NSMutableArray<NSString *> *pipStrings = [NSMutableArray array];
    OMCollectStrings(OMFindViewWithIdentifier(instrument, @"globus3DPip"), pipStrings);
    XCTAssertTrue([pipStrings containsObject:@"Глобус 3D"], @"3D inset title in Russian");
    OMAssertCenteredTransportButtons(wc.window.contentView, @[@"playButton", @"speedPopup",
                                                               @"autotravelButton"]);
    for (NSString *rowId in @[@"missionActionRow1", @"missionActionRow2"]) {
        NSStackView *row = (NSStackView *)OMFindViewWithIdentifier(missions, rowId);
        XCTAssertNotNil(row, @"%@ exists", rowId);
        for (NSButton *button in row.views) {
            OMAssertSystemStyledControl(button, @"Russian mission button");
        }
    }

    OMLocalization.shared.language = OMLanguageEnglish;
    XCTAssertEqualObjects(wc.window.title, @"Globus IMP — Vostok 1 Simulator");
    XCTAssertEqualObjects([tabs labelForSegment:2], @"Missions");
    XCTAssertEqual(language.selectedSegment, 0);
    XCTAssertEqualObjects(configToggle.title, @"Configuration");
    XCTAssertEqualObjects(pipToggle.toolTip, @"Show or hide the 3D Globus inset");
    OMAssertCenteredTransportButtons(wc.window.contentView, @[@"playButton", @"speedPopup",
                                                               @"autotravelButton"]);
    for (NSString *rowId in @[@"missionActionRow1", @"missionActionRow2"]) {
        NSStackView *row = (NSStackView *)OMFindViewWithIdentifier(missions, rowId);
        XCTAssertNotNil(row, @"%@ exists", rowId);
        for (NSButton *button in row.views) {
            OMAssertSystemStyledControl(button, @"English mission button");
        }
    }

    [wc.engine stop];
    [wc close];
}

- (void)testLanguageSwitchUpdates3DSceneLabels {
    OMSimulationEngine *engine = [[OMSimulationEngine alloc] initWithMission:[OMMission vostok1Preset]];
    [engine update];

    OMGlobusSceneController *globus = [[OMGlobusSceneController alloc] initWithEngine:engine];
    OMLocalization.shared.language = OMLanguageRussian;
    [globus applyLocalization];
    SCNNode *title = OMFindNodeNamed(globus.sceneView.scene.rootNode, @"titleText");
    XCTAssertEqualObjects(((SCNText *)title.geometry).string, @"ГЛОБУС");
    SCNNode *longitude = OMFindNodeNamed(globus.sceneView.scene.rootNode, @"longitudeLabel");
    XCTAssertEqualObjects(((SCNText *)longitude.geometry).string, @"ДОЛГОТА");
    XCTAssertEqualObjects(globus.sceneView.accessibilityLabel, @"Прибор «Глобус ИМП» 3D");

    OMEarthSceneController *earth = [[OMEarthSceneController alloc] initWithEngine:engine];
    [earth applyLocalization];
    NSSegmentedControl *cameraTabs = (NSSegmentedControl *)OMFindViewWithIdentifier(earth.sceneView, @"earthCameraMode");
    NSButton *center = (NSButton *)OMFindViewWithIdentifier(earth.sceneView, @"earth3DCenterView");
    XCTAssertTrue([cameraTabs isKindOfClass:[NSSegmentedControl class]]);
    XCTAssertEqualObjects([cameraTabs labelForSegment:0], @"Следование");
    XCTAssertEqualObjects([cameraTabs labelForSegment:1], @"Надир");
    XCTAssertEqualObjects([cameraTabs labelForSegment:2], @"Обзор");
    XCTAssertEqualObjects(center.title, @"Сбросить вид");
    XCTAssertNil(OMFindViewWithIdentifier(earth.sceneView, @"earth3DZoomIn"));
    XCTAssertNil(OMFindViewWithIdentifier(earth.sceneView, @"earth3DZoomOut"));
    SCNNode *station = OMFindNodeNamed(earth.sceneView.scene.rootNode, @"groundStation");
    SCNNode *stationLabel = OMFindNodeNamed(station, @"markerLabel");
    XCTAssertEqualObjects(((SCNText *)stationLabel.geometry).string, @"Байконур");

    OMLocalization.shared.language = OMLanguageEnglish;
    [globus applyLocalization];
    [earth applyLocalization];
    XCTAssertEqualObjects(((SCNText *)title.geometry).string, @"GLOBUS");
    XCTAssertEqualObjects([cameraTabs labelForSegment:0], @"Follow");
    XCTAssertEqualObjects([cameraTabs labelForSegment:2], @"Overview");
    XCTAssertEqualObjects(center.title, @"Reset view");
    station = OMFindNodeNamed(earth.sceneView.scene.rootNode, @"groundStation");
    stationLabel = OMFindNodeNamed(station, @"markerLabel");
    XCTAssertEqualObjects(((SCNText *)stationLabel.geometry).string, @"Baikonur");
}

#pragma mark - Window construction

- (void)testWindowBuildsTabsAndPlaybackControls {
    OMWindowController *wc = [[OMWindowController alloc] init];
    XCTAssertNotNil(wc.window);
    XCTAssertEqualObjects(wc.window.title, @"Globus IMP — Vostok 1 Simulator");
    XCTAssertEqual(wc.window.minSize.width, 1100);
    XCTAssertEqual(wc.window.minSize.height, 720);

    NSSegmentedControl *tabs = (NSSegmentedControl *)OMFindViewWithIdentifier(wc.window.contentView, @"mainTabs");
    XCTAssertTrue([tabs isKindOfClass:[NSSegmentedControl class]]);
    XCTAssertEqual(tabs.segmentCount, 3);
    XCTAssertEqualObjects([tabs labelForSegment:0], @"Globus 2D");
    XCTAssertEqualObjects([tabs labelForSegment:1], @"Vostok & Earth 3D");
    XCTAssertEqualObjects([tabs labelForSegment:2], @"Missions");

    // The 3D Globus scene is a child of the 2D instrument, not a tab.
    NSView *instrument = OMFindViewWithIdentifier(wc.window.contentView, @"globus2DInstrument");
    NSView *globus3DScene = OMFindViewWithIdentifier(wc.window.contentView, @"globus3DScene");
    NSView *pip = OMFindViewWithIdentifier(wc.window.contentView, @"globus3DPip");
    XCTAssertNotNil(instrument);
    XCTAssertNotNil(globus3DScene);
    XCTAssertNotNil(pip);
    XCTAssertTrue(OMViewIsDescendant(globus3DScene, instrument), @"3D scene must be inside the 2D view");
    XCTAssertTrue(OMViewIsDescendant(pip, instrument), @"3D inset must be inside the 2D view");
    NSButton *pipToggle = (NSButton *)OMFindViewWithIdentifier(wc.window.contentView, @"globus3DPipToggle");
    XCTAssertEqual(pipToggle.state, NSControlStateValueOn);
    XCTAssertTrue(wc.globus3DPipVisible);

    [wc setGlobus3DPipVisible:NO];
    XCTAssertFalse(wc.globus3DPipVisible);
    XCTAssertTrue(pip.hidden);
    XCTAssertEqual(pipToggle.state, NSControlStateValueOff);
    [wc setGlobus3DPipVisible:YES];
    XCTAssertTrue(wc.globus3DPipVisible);
    XCTAssertFalse(pip.hidden);
    XCTAssertEqual(pipToggle.state, NSControlStateValueOn);

    // Configuration is an aside panel, not a tab.
    NSButton *configToggle = (NSButton *)OMFindViewWithIdentifier(wc.window.contentView, @"configurationToggle");
    XCTAssertTrue([configToggle isKindOfClass:[NSButton class]]);
    NSView *root = wc.window.contentView;
    NSView *panel = OMFindViewWithIdentifier(root, @"configurationPanel");
    NSView *contentContainer = OMFindViewWithIdentifier(root, @"contentContainer");
    XCTAssertNotNil(panel);
    XCTAssertNotNil(contentContainer);
    XCTAssertTrue(panel.hidden);
    XCTAssertFalse(wc.configurationPanelVisible);
    CGFloat contentWidth = CGRectGetWidth(root.frame);
    XCTAssertGreaterThan(contentWidth, 400);
    [root layoutSubtreeIfNeeded];
    CGFloat pipRightBefore = NSMaxX(pip.frame);

    [wc setConfigurationPanelVisible:YES animated:NO];
    XCTAssertTrue(wc.configurationPanelVisible);
    XCTAssertFalse(panel.hidden);
    XCTAssertFalse([panel isKindOfClass:[NSVisualEffectView class]], @"aside is an opaque panel, not an overlay");
    NSView *settingsView = OMFindViewWithIdentifier(root, @"settingsView");
    XCTAssertTrue([settingsView isKindOfClass:[NSScrollView class]], @"inspector scrolls when needed");
    XCTAssertTrue(((NSScrollView *)settingsView).hasVerticalScroller);
    XCTAssertNotNil(((NSScrollView *)settingsView).documentView);
    XCTAssertEqual(configToggle.state, NSControlStateValueOn);
    // The aside overlays the trailing edge; it must not squeeze the main view.
    XCTAssertEqualWithAccuracy(CGRectGetWidth(contentContainer.frame), contentWidth, 0.5);
    XCTAssertEqualWithAccuracy(CGRectGetMinX(panel.frame), contentWidth - 360.0, 1.0);
    NSRect toggleFrame = [configToggle convertRect:configToggle.bounds toView:root];
    NSTextField *titleLabel = (NSTextField *)OMFindViewWithIdentifier(root, @"windowTitle");
    NSRect titleFrame = [titleLabel convertRect:titleLabel.bounds toView:root];
    XCTAssertFalse(NSIntersectsRect(toggleFrame, panel.frame), @"aside must not cover the toolbar toggle");
    XCTAssertFalse(NSIntersectsRect(titleFrame, panel.frame), @"aside must not cover the centered title");
    XCTAssertLessThanOrEqual(NSMaxX(pip.frame), pipRightBefore - 340.0,
                             @"3D inset moves left so its top-right buttons stay visible");

    [wc setConfigurationPanelVisible:NO animated:NO];
    XCTAssertFalse(wc.configurationPanelVisible);
    XCTAssertTrue(panel.hidden);
    XCTAssertEqual(configToggle.state, NSControlStateValueOff);
    XCTAssertEqualWithAccuracy(CGRectGetMinX(panel.frame), contentWidth, 1.0);
    XCTAssertEqualWithAccuracy(NSMaxX(pip.frame), pipRightBefore, 1.0);

    XCTAssertNotNil(OMFindViewWithIdentifier(wc.window.contentView, @"playButton"));
    XCTAssertNotNil(OMFindViewWithIdentifier(wc.window.contentView, @"speedPopup"));
    XCTAssertNotNil(OMFindViewWithIdentifier(wc.window.contentView, @"timeScrubber"));
    XCTAssertNotNil(OMFindViewWithIdentifier(wc.window.contentView, @"clockLabel"));
    XCTAssertNil(OMFindViewWithIdentifier(wc.window.contentView, @"liveToggle"));
    XCTAssertNil(OMFindViewWithIdentifier(wc.window.contentView, @"landingToggle"));
    XCTAssertNotNil(OMFindViewWithIdentifier(wc.window.contentView, @"contentContainer"));
    NSButton *save = (NSButton *)OMFindViewWithIdentifier(wc.window.contentView, @"settings.save");
    XCTAssertTrue([save isKindOfClass:[NSButton class]]);
    XCTAssertEqualObjects(save.title, @"Save Configuration…");
    XCTAssertEqual(save.action, NSSelectorFromString(@"saveConfig:"));
    XCTAssertTrue([save.target isKindOfClass:[OMSettingsViewController class]],
                  @"Save Configuration has a live target and performs an action");
    NSButton *load = (NSButton *)OMFindViewWithIdentifier(wc.window.contentView, @"settings.load");
    XCTAssertTrue([load isKindOfClass:[NSButton class]]);
    XCTAssertEqualObjects(load.title, @"Load Configuration…");
    XCTAssertEqual(load.action, NSSelectorFromString(@"loadConfig:"));
    XCTAssertNil(OMFindViewWithIdentifier(wc.window.contentView, @"settings.export"),
                 @"Save Configuration replaces the old Download button");

    NSButton *resetValues = (NSButton *)OMFindViewWithIdentifier(wc.window.contentView, @"settings.reset");
    XCTAssertTrue([resetValues isKindOfClass:[NSButton class]]);
    XCTAssertEqualObjects(resetValues.title, @"Reset to Vostok 1");
    wc.engine.clock.timeIntervalSince1970 = wc.engine.mission.startDateIntervalSince1970 + 5000.0;
    [wc.engine update];
    [resetValues performClick:nil];
    XCTAssertEqualWithAccuracy(wc.engine.clock.timeIntervalSince1970,
                               wc.engine.mission.startDateIntervalSince1970, 1e-9,
                               @"Reset restores MET 00:00:00, not just the sliders");
    XCTAssertEqualObjects(wc.engine.globusModel.orbitDisplayString, @"00.0",
                          @"Reset clears the revolution counter");

    [wc.engine stop];
    [wc close];
}

- (void)testSaveConfigurationActionWritesNamedLoadEntry {
    OMSimulationEngine *engine = [[OMSimulationEngine alloc] initWithMission:[OMMission vostok1Preset]];
    OMSettingsViewController *settings = [[OMSettingsViewController alloc] initWithEngine:engine];
    NSString *name = [NSString stringWithFormat:@"UI Saved config %.0f",
                      [NSDate date].timeIntervalSince1970 * 1000.0];
    NSError *error = nil;
    XCTAssertTrue([settings saveConfigurationNamed:name error:&error], @"%@", error);
    XCTAssertNotNil([OMConfigStore configurationNamed:name],
                    @"the Save button helper adds the row that Load reads");
    XCTAssertTrue([OMConfigStore deleteConfigurationNamed:name error:&error], @"%@", error);
}

- (void)testPlaybackControlsUseSystemDefaultsAndSharedHeight {
    OMWindowController *wc = [[OMWindowController alloc] init];
    NSView *bar = OMFindViewWithIdentifier(wc.window.contentView, @"playbackBar");
    XCTAssertNotNil(bar, @"bottom bar has an identifier");
    NSColorSpace *rgb = [NSColorSpace deviceRGBColorSpace];
    NSColor *expectedBar = [[NSColor controlBackgroundColor] colorUsingColorSpace:rgb];
    NSColor *actualBar = [[NSColor colorWithCGColor:bar.layer.backgroundColor] colorUsingColorSpace:rgb];
    XCTAssertEqualWithAccuracy(actualBar.redComponent, expectedBar.redComponent, 0.02,
                               @"bottom bar uses the system control background");
    XCTAssertEqualWithAccuracy(actualBar.greenComponent, expectedBar.greenComponent, 0.02,
                               @"bottom bar uses the system control background");
    XCTAssertEqualWithAccuracy(actualBar.blueComponent, expectedBar.blueComponent, 0.02,
                               @"bottom bar uses the system control background");

    NSArray<NSString *> *identifiers = @[@"playButton", @"speedPopup", @"autotravelButton"];
    for (NSString *identifier in identifiers) {
        NSButton *control = (NSButton *)OMFindViewWithIdentifier(wc.window.contentView, identifier);
        OMAssertSystemStyledControl(control, identifier);
    }
    [wc.window.contentView layoutSubtreeIfNeeded];
    for (NSString *identifier in identifiers) {
        NSButton *control = (NSButton *)OMFindViewWithIdentifier(wc.window.contentView, identifier);
        XCTAssertEqualWithAccuracy(NSHeight(control.frame), 32.0, 1.0,
                                   @"%@ uses the shared transport height", identifier);
    }

    NSSlider *scrubber = (NSSlider *)OMFindViewWithIdentifier(wc.window.contentView, @"timeScrubber");
    XCTAssertTrue([scrubber isKindOfClass:[NSSlider class]]);
    XCTAssertNil(scrubber.appearance, @"slider uses the system appearance");
    CGColorRef sliderFill = scrubber.layer ? scrubber.layer.backgroundColor : NULL;
    CGFloat sliderFillAlpha = sliderFill ? [NSColor colorWithCGColor:sliderFill].alphaComponent : 0.0;
    XCTAssertLessThan(sliderFillAlpha, 0.01, @"slider has no custom inset or fill");
    XCTAssertEqual(scrubber.layer ? scrubber.layer.borderWidth : 0.0, 0.0,
                   @"slider has no custom border");
    XCTAssertEqualWithAccuracy(NSHeight(scrubber.frame), 32.0, 1.0,
                               @"slider shares the transport height");

    NSColor *labelColor = [[NSColor labelColor] colorUsingColorSpace:rgb];
    NSTextField *clock = (NSTextField *)OMFindViewWithIdentifier(wc.window.contentView, @"clockLabel");
    NSColor *clockColor = [clock.textColor colorUsingColorSpace:rgb];
    XCTAssertEqualWithAccuracy(clockColor.redComponent, labelColor.redComponent, 0.02,
                               @"clock uses the system label color");
    XCTAssertEqualWithAccuracy(clockColor.greenComponent, labelColor.greenComponent, 0.02,
                               @"clock uses the system label color");
    XCTAssertEqualWithAccuracy(clockColor.blueComponent, labelColor.blueComponent, 0.02,
                               @"clock uses the system label color");

    NSTextField *status = (NSTextField *)OMFindViewWithIdentifier(wc.window.contentView, @"eventLabel");
    NSColor *statusColor = [status.textColor colorUsingColorSpace:rgb];
    NSColor *expectedStatus = [[NSColor colorWithCalibratedRed:1.0 green:0.75 blue:0.2 alpha:1]
                               colorUsingColorSpace:rgb];
    XCTAssertEqualWithAccuracy(statusColor.redComponent, expectedStatus.redComponent, 0.02,
                               @"status label keeps its amber highlight");
    XCTAssertEqualWithAccuracy(statusColor.greenComponent, expectedStatus.greenComponent, 0.02,
                               @"status label keeps its amber highlight");
    XCTAssertEqualWithAccuracy(statusColor.blueComponent, expectedStatus.blueComponent, 0.02,
                               @"status label keeps its amber highlight");

    [wc togglePlay:nil];
    NSButton *play = (NSButton *)OMFindViewWithIdentifier(wc.window.contentView, @"playButton");
    XCTAssertEqualObjects(play.title, @"⏸");
    OMAssertSystemStyledControl(play, @"playButton after toggle");

    [wc.engine stop];
    [wc close];
}

- (void)testTabSwitchingBuildsEveryView {
    OMWindowController *wc = [[OMWindowController alloc] init];

    [wc selectTab:0];
    NSView *instrument = OMFindViewWithIdentifier(wc.window.contentView, @"globus2DInstrument");
    XCTAssertNotNil(instrument);
    SCNView *globusView = (SCNView *)OMFindViewWithIdentifier(wc.window.contentView, @"globus3DScene");
    XCTAssertTrue([globusView isKindOfClass:[SCNView class]]);
    XCTAssertTrue(OMViewIsDescendant(globusView, instrument));
    XCTAssertNotNil(globusView.scene);
    for (NSString *name in @[@"housing", @"frontPanel", @"globe", @"routeTrack", @"dome", @"crosshair",
                             @"frame", @"axisRod", @"trimEquatorKnob", @"trimOrbitKnob", @"camera", @"bezel"]) {
        XCTAssertNotNil(OMFindNodeNamed(globusView.scene.rootNode, name), @"missing 3D node %@", name);
    }
    SCNNode *globe = OMFindNodeNamed(globusView.scene.rootNode, @"globe");
    SCNNode *routePrint = OMFindNodeNamed(globe, @"routeTrack");
    XCTAssertEqual(routePrint.parentNode, globe,
                   @"the printed route rotates with the globe beneath the fixed crosshair");
    NSColor *routePrintColor = routePrint.geometry.materials.firstObject.diffuse.contents;
    XCTAssertGreaterThan(routePrintColor.greenComponent, routePrintColor.redComponent,
                         @"the printed route is green, matching the Earth ground track");
    XCTAssertNotNil(globusView.scene.lightingEnvironment.contents);

    [wc selectTab:1];
    SCNView *earthView = (SCNView *)OMFindViewWithIdentifier(wc.window.contentView, @"earth3DScene");
    XCTAssertTrue([earthView isKindOfClass:[SCNView class]]);
    for (NSString *name in @[@"earthGroup", @"earth", @"clouds", @"atmosphere",
                             @"atmosphereOuter", @"vostok", @"groundTrack",
                             @"sunLight", @"sunGlow", @"stars", @"camera",
                             @"landingSite"]) {
        XCTAssertNotNil(OMFindNodeNamed(earthView.scene.rootNode, name), @"missing Earth node %@", name);
    }
    XCTAssertNil(OMFindNodeNamed(earthView.scene.rootNode, @"orbitPath"),
                 @"the old orange inertial orbit line is not drawn");
    XCTAssertNotNil(OMFindViewWithIdentifier(earthView, @"earthCameraMode"));

    [wc selectTab:2];
    NSView *missions = OMFindViewWithIdentifier(wc.window.contentView, @"missionsView");
    XCTAssertNotNil(missions);
    [wc.window.contentView layoutSubtreeIfNeeded];
    NSView *routeScroll = OMFindViewWithIdentifier(missions, @"routeTableScroll");
    NSView *eventScroll = OMFindViewWithIdentifier(missions, @"eventTableScroll");
    NSView *actionButtons = OMFindViewWithIdentifier(missions, @"missionActionButtons");
    XCTAssertNotNil(routeScroll);
    XCTAssertNotNil(eventScroll);
    XCTAssertNotNil(actionButtons);
    XCTAssertGreaterThan(NSWidth(eventScroll.frame), 600.0, @"event table uses the full remaining width");
    XCTAssertGreaterThan(NSHeight(eventScroll.frame), 500.0, @"event table uses the full available height");
    XCTAssertEqualWithAccuracy(NSWidth(actionButtons.frame), NSWidth(routeScroll.frame), 1.0,
                               @"mission buttons are realigned under the route table");

    NSStackView *firstRow = (NSStackView *)OMFindViewWithIdentifier(missions, @"missionActionRow1");
    NSStackView *secondRow = (NSStackView *)OMFindViewWithIdentifier(missions, @"missionActionRow2");
    XCTAssertTrue([firstRow isKindOfClass:[NSStackView class]]);
    XCTAssertTrue([secondRow isKindOfClass:[NSStackView class]]);
    NSArray<NSString *> *firstTitles = @[@"Load", @"Save As…", @"Import…"];
    NSArray<NSString *> *secondTitles = @[@"Export…", @"Delete"];
    for (NSInteger i = 0; i < firstRow.views.count && i < (NSInteger)firstTitles.count; i++) {
        NSButton *button = (NSButton *)firstRow.views[i];
        XCTAssertEqualObjects(button.title, firstTitles[i]);
        OMAssertSystemStyledControl(button, @"mission action button");
        XCTAssertEqualWithAccuracy(NSHeight(button.frame), 32.0, 1.0);
    }
    for (NSInteger i = 0; i < secondRow.views.count && i < (NSInteger)secondTitles.count; i++) {
        NSButton *button = (NSButton *)secondRow.views[i];
        XCTAssertEqualObjects(button.title, secondTitles[i]);
        OMAssertSystemStyledControl(button, @"mission action button");
        XCTAssertEqualWithAccuracy(NSHeight(button.frame), 32.0, 1.0);
    }
    XCTAssertGreaterThan(NSMinY(firstRow.frame), NSMaxY(secondRow.frame),
                         @"file actions sit above export/delete");

    // The configuration panel stays available over any tab.
    [wc setConfigurationPanelVisible:YES animated:NO];
    XCTAssertNotNil(OMFindViewWithIdentifier(wc.window.contentView, @"settingsView"));
    [wc setConfigurationPanelVisible:NO animated:NO];

    [wc selectTab:0];
    instrument = OMFindViewWithIdentifier(wc.window.contentView, @"globus2DInstrument");
    XCTAssertNotNil(instrument);
    XCTAssertTrue(OMViewIsDescendant(OMFindViewWithIdentifier(wc.window.contentView, @"globus3DScene"), instrument));

    [wc.engine stop];
    [wc close];
}

// SceneKit samples texture V from the top row. The equirectangular sources
// store +90° latitude in that row, so the sphere must put the north pole at
// v=0 and the south pole at v=1, matching the 2D instrument sampler.
- (void)testSphereUVsMatchEquirectangularMapOrigin {
    SCNGeometry *geometry = [OMSceneFactory sphereGeometryWithRadius:1.0
                                                   latitudeSegments:8
                                                  longitudeSegments:16];
    SCNGeometrySource *uvSource = OMGeometrySource(geometry, SCNGeometrySourceSemanticTexcoord);
    SCNGeometrySource *vertexSource = OMGeometrySource(geometry, SCNGeometrySourceSemanticVertex);
    XCTAssertNotNil(uvSource);
    XCTAssertNotNil(vertexSource);
    XCTAssertEqual(uvSource.vectorCount, vertexSource.vectorCount);

    const vector_float2 *uvs = (const vector_float2 *)uvSource.data.bytes;
    const vector_float3 *vertices = (const vector_float3 *)vertexSource.data.bytes;
    NSInteger north = 0, south = 0, greenwich = 0;
    for (NSUInteger i = 0; i < uvSource.vectorCount; i++) {
        if (vertices[i].y > 0.99) {
            north++;
            XCTAssertEqualWithAccuracy(uvs[i].y, 0.0, 1e-5, @"north pole uses top texture row");
        }
        if (vertices[i].y < -0.99) {
            south++;
            XCTAssertEqualWithAccuracy(uvs[i].y, 1.0, 1e-5, @"south pole uses bottom texture row");
        }
        if (fabs(vertices[i].x - 1.0) < 1e-5 && fabs(vertices[i].y) < 1e-5 && fabs(vertices[i].z) < 1e-5) {
            greenwich++;
            XCTAssertEqualWithAccuracy(uvs[i].x, 0.5, 1e-5, @"lon 0 is the map center seam");
        }
    }
    XCTAssertGreaterThan(north, 0);
    XCTAssertGreaterThan(south, 0);
    XCTAssertGreaterThan(greenwich, 0);
}

// The 3D inset must not mirror longitude: its map, printed route and
// orientation all use the same Earth-fixed convention as the 2D globe and the
// Earth ground track, so the route endpoints coincide in every view.
- (void)testGlobus3DInsetUsesUnmirroredEarthFixedRoute {
    OMSimulationEngine *engine = [[OMSimulationEngine alloc] initWithMission:[OMMission vostok1Preset]];
    [engine update];
    OMGlobusSceneController *controller = [[OMGlobusSceneController alloc] initWithEngine:engine];
    XCTAssertNotNil(controller.view);
    SCNView *view = controller.sceneView;
    SCNNode *globe = OMFindNodeNamed(view.scene.rootNode, @"globe");
    SCNNode *route = OMFindNodeNamed(globe, @"routeTrack");
    XCTAssertNotNil(globe);
    XCTAssertNotNil(route);

    SCNMaterial *globeMaterial = globe.geometry.materials.firstObject;
    XCTAssertEqualWithAccuracy(globeMaterial.diffuse.contentsTransform.m11, 1.0, 1e-6,
                               @"the map texture is not horizontally mirrored");
    XCTAssertEqualWithAccuracy(globeMaterial.diffuse.contentsTransform.m22, 1.0, 1e-6,
                               @"the map texture is not vertically mirrored");

    SCNGeometrySource *positions = OMGeometrySource(route.geometry, SCNGeometrySourceSemanticVertex);
    XCTAssertNotNil(positions);
    XCTAssertGreaterThan(positions.vectorCount, 0);
    const vector_float3 *vertices = (const vector_float3 *)positions.data.bytes;
    vector_float3 p = vertices[0];
    double length = sqrt(p.x * p.x + p.y * p.y + p.z * p.z);
    XCTAssertGreaterThan(length, 0.0);
    OMRouteWaypoint *first = engine.routeTrack.waypoints.firstObject;
    OMVec3 expected = OMDirectionForLatLonDeg(first.latitudeDeg, first.longitudeDeg);
    XCTAssertEqualWithAccuracy(p.x / length, expected.x, 1e-4, @"launch longitude is not mirrored");
    XCTAssertEqualWithAccuracy(p.y / length, expected.y, 1e-4, @"launch latitude is not mirrored");
    XCTAssertEqualWithAccuracy(p.z / length, expected.z, 1e-4, @"launch longitude keeps +Z for 63E");

    // Every printed vertex must match the same measured samples the 2D globe
    // strokes, not a separate nominal or interpolated approximation.
    OMRouteTrack *track = engine.routeTrack;
    NSArray<NSValue *> *samples = [track pointsFromMET:track.startMET
                                                toMET:track.endMET
                                          stepSeconds:30.0];
    XCTAssertEqual((NSInteger)positions.vectorCount, (NSInteger)samples.count,
                   @"the inset prints one vertex per 2D route sample");
    for (NSUInteger i = 0; i < samples.count && i < positions.vectorCount; i++) {
        vector_float3 v = vertices[i];
        double norm = sqrt(v.x * v.x + v.y * v.y + v.z * v.z);
        XCTAssertGreaterThan(norm, 0.0);
        OMRoutePoint sample;
        [samples[i] getValue:&sample];
        OMVec3 direction = OMDirectionForLatLonDeg(sample.latitudeDeg, sample.longitudeDeg);
        XCTAssertEqualWithAccuracy(v.x / norm, direction.x, 1e-4,
                                   @"route sample %lu X matches the 2D globe", (unsigned long)i);
        XCTAssertEqualWithAccuracy(v.y / norm, direction.y, 1e-4,
                                   @"route sample %lu Y matches the 2D globe", (unsigned long)i);
        XCTAssertEqualWithAccuracy(v.z / norm, direction.z, 1e-4,
                                   @"route sample %lu Z matches the 2D globe", (unsigned long)i);
    }
}

- (void)testGlobus2DScrollZoomAndTopRightReset {
    OMWindowController *wc = [[OMWindowController alloc] init];
    [wc selectTab:0];
    [wc.window.contentView layoutSubtreeIfNeeded];

    OMGlobusInstrumentView *instrument =
        (OMGlobusInstrumentView *)OMFindViewWithIdentifier(wc.window.contentView, @"globus2DInstrument");
    XCTAssertTrue([instrument isKindOfClass:[OMGlobusInstrumentView class]]);
    NSButton *reset = (NSButton *)OMFindViewWithIdentifier(instrument, @"instrumentResetView");
    XCTAssertTrue([reset isKindOfClass:[NSButton class]]);
    XCTAssertEqual(reset.bezelStyle, NSBezelStyleRounded);
    XCTAssertNil(reset.contentTintColor, @"Reset view uses the system tint");
    XCTAssertEqualObjects(reset.title, @"Reset view");
    XCTAssertTrue([reset.toolTip containsString:@"scroll"]);
    XCTAssertNil(OMFindViewWithIdentifier(instrument, @"globe2DZoomIn"));
    XCTAssertNil(OMFindViewWithIdentifier(instrument, @"globe2DZoomOut"));

    NSRect resetFrame = [reset convertRect:reset.bounds toView:instrument];
    NSRect pipFrame = [OMFindViewWithIdentifier(instrument, @"globus3DPip")
                       convertRect:OMFindViewWithIdentifier(instrument, @"globus3DPip").bounds
                            toView:instrument];
    XCTAssertLessThan(NSMaxX(resetFrame), NSMinX(pipFrame),
                      @"the reset control clears the top-right 3D inset");
    XCTAssertGreaterThan(NSMinY(resetFrame), NSMidY(instrument.bounds),
                         @"the reset control stays in the top-right corner");
    CGFloat resetRight = NSMaxX(resetFrame);

    [wc setConfigurationPanelVisible:YES animated:NO];
    [wc.window.contentView layoutSubtreeIfNeeded];
    NSRect withAside = [reset convertRect:reset.bounds toView:instrument];
    XCTAssertLessThan(NSMaxX(withAside), resetRight - 340.0,
                      @"the reset control clears the configuration aside");
    [wc setConfigurationPanelVisible:NO animated:NO];
    [wc setGlobus3DPipVisible:NO];
    [wc.window.contentView layoutSubtreeIfNeeded];
    XCTAssertGreaterThan(NSMaxX([reset convertRect:reset.bounds toView:instrument]), resetRight,
                         @"the reset control returns to the corner when the inset closes");
    [wc setGlobus3DPipVisible:YES];

    XCTAssertEqualWithAccuracy(instrument.globeZoomScale, 1.0, 1e-6);
    CGEventRef wheel = CGEventCreateScrollWheelEvent(NULL, kCGScrollEventUnitLine, 1, -3);
    XCTAssertTrue(wheel != NULL);
    [instrument scrollWheel:[NSEvent eventWithCGEvent:wheel]];
    if (wheel) CFRelease(wheel);
    XCTAssertTrue(fabs(instrument.globeZoomScale - 1.0) > 1e-6,
                  @"the mouse wheel zooms the 2D globe");
    [instrument resetGlobeZoom:nil];

    [instrument applyGlobeZoomScrollDelta:400.0];
    XCTAssertGreaterThan(instrument.globeZoomScale, 1.0, @"scrolling up zooms in");
    [instrument applyGlobeZoomScrollDelta:-400.0];
    XCTAssertEqualWithAccuracy(instrument.globeZoomScale, 1.0, 1e-3,
                               @"scrolling down restores the default framing");
    [instrument applyGlobeZoomScrollDelta:100000.0];
    XCTAssertEqualWithAccuracy(instrument.globeZoomScale, 2.5, 1e-6, @"zoom-in limit");
    [instrument applyGlobeZoomScrollDelta:-100000.0];
    XCTAssertEqualWithAccuracy(instrument.globeZoomScale, 0.35, 1e-6, @"zoom-out limit");

    [instrument setValue:[NSValue valueWithPoint:NSMakePoint(40.0, -20.0)]
                  forKey:@"globeCenterOffset"];
    [reset performClick:nil];
    XCTAssertEqualWithAccuracy(instrument.globeZoomScale, 1.0, 1e-9,
                               @"Reset view restores the default zoom");
    XCTAssertTrue(NSEqualPoints(instrument.globeCenterOffset, NSZeroPoint),
                  @"Reset view recenters the globe");

    [wc.engine stop];
    [wc close];
}

- (void)testTrimKnobsFitSeamAndDriveEngineTrims {
    OMSimulationEngine *engine = [[OMSimulationEngine alloc] initWithMission:[OMMission vostok1Preset]];
    [engine update];
    OMGlobusInstrumentView *instrument = [[OMGlobusInstrumentView alloc] initWithEngine:engine];
    NSRect bounds = instrument.bounds;
    CGFloat u = MIN(NSWidth(bounds) / 1080.0, NSHeight(bounds) / 720.0);
    NSRect seam = NSInsetRect(bounds, 22.0 * u, 22.0 * u);
    NSRect dial = instrument.trimDialBoundingFrame;
    XCTAssertGreaterThan(NSMinX(dial), NSMinX(seam), @"trim knobs clear the left seam");
    XCTAssertGreaterThan(NSMinY(dial), NSMinY(seam), @"trim readouts clear the bottom seam");
    XCTAssertLessThan(NSMaxX(dial), NSMaxX(seam), @"trim knobs clear the right seam");
    XCTAssertLessThan(NSMaxY(dial), NSMaxY(seam), @"trim heading clears the top seam");

    NSRect equatorKnob = [instrument trimKnobFrameForAxis:OMGlobusTrimAxisEquator];
    NSRect orbitKnob = [instrument trimKnobFrameForAxis:OMGlobusTrimAxisOrbit];
    XCTAssertFalse(NSIntersectsRect(equatorKnob, orbitKnob),
                   @"Э and О are separate physical knobs");
    XCTAssertEqualWithAccuracy(NSMidY(equatorKnob), NSMidY(orbitKnob), 1e-9,
                               @"the two calibration knobs sit on one row");

    OMGlobusConfiguration *cfg = engine.globusModel.configuration;
    double period = cfg.periodCorrectionMinutes;
    double lambda = cfg.lambda0Deg;
    double alpha = cfg.alpha0Deg;

    for (NSInteger i = 0; i < 2; i++) {
        OMGlobusTrimAxis axis = (OMGlobusTrimAxis)i;
        XCTAssertEqualWithAccuracy([instrument trimDegreesForAxis:axis], 0.0, 1e-9,
                                   @"a fresh instrument starts at the detent");
        [instrument applyTrimDeltaDegrees:90.0 forAxis:axis];
        XCTAssertEqualWithAccuracy([instrument trimDegreesForAxis:axis], 90.0, 1e-9);
        [instrument applyTrimDeltaDegrees:1000.0 forAxis:axis];
        XCTAssertEqualWithAccuracy([instrument trimDegreesForAxis:axis], 180.0, 1e-9,
                                   @"trim upper stop");
        [instrument applyTrimDeltaDegrees:-1000.0 forAxis:axis];
        XCTAssertEqualWithAccuracy([instrument trimDegreesForAxis:axis], -180.0, 1e-9,
                                   @"trim lower stop");
    }

    XCTAssertEqualWithAccuracy(engine.equatorTrimDeg, -180.0, 1e-9);
    XCTAssertEqualWithAccuracy(engine.orbitTrimDeg, -180.0, 1e-9);
    XCTAssertEqualWithAccuracy(cfg.periodCorrectionMinutes, period, 1e-9,
                               @"the Э / О knobs do not touch Configuration T");
    XCTAssertEqualWithAccuracy(cfg.lambda0Deg, lambda, 1e-9,
                               @"the Э / О knobs do not touch Configuration λ");
    XCTAssertEqualWithAccuracy(cfg.alpha0Deg, alpha, 1e-9,
                               @"the Э / О knobs do not touch Configuration α");

    [instrument resetTrims];
    XCTAssertEqualWithAccuracy(engine.equatorTrimDeg, 0.0, 1e-9);
    XCTAssertEqualWithAccuracy(engine.orbitTrimDeg, 0.0, 1e-9);

    // A longitude-only trim must invalidate the cached globe bitmap; using
    // the frame angle alone would leave the map looking unchanged.
    [instrument ensureTextures];
    [instrument rebuildGlobeIfNeeded];
    NSUInteger generation = instrument.globeImageGeneration;
    [instrument setTrimDegrees:12.0 forAxis:OMGlobusTrimAxisEquator];
    [instrument rebuildGlobeIfNeeded];
    XCTAssertGreaterThan(instrument.globeImageGeneration, generation,
                         @"Э-only changes rebuild the globe image");
    [instrument resetTrims];
}

- (void)testTrimKnobDragTracksPointerAndClickResets {
    OMSimulationEngine *engine = [[OMSimulationEngine alloc] initWithMission:[OMMission vostok1Preset]];
    [engine update];
    OMGlobusInstrumentView *instrument = [[OMGlobusInstrumentView alloc] initWithEngine:engine];
    CGFloat u = MIN(NSWidth(instrument.bounds) / 1080.0,
                    NSHeight(instrument.bounds) / 720.0);

    NSRect knob = [instrument trimKnobFrameForAxis:OMGlobusTrimAxisEquator];
    NSPoint center = NSMakePoint(NSMidX(knob), NSMidY(knob));
    CGFloat radius = NSWidth(knob) / 2.0 + 10.0 * u;
    NSPoint (^pointAt)(double) = ^NSPoint(double angle) {
        return NSMakePoint(center.x + cos(angle) * radius,
                           center.y + sin(angle) * radius);
    };

    XCTAssertTrue([instrument beginTrimDragAtPoint:pointAt(0.0)],
                  @"the engraved tick ring is grabbable outside the metal knob");
    [instrument continueTrimDragToPoint:pointAt(M_PI_4)];
    XCTAssertEqualWithAccuracy(engine.equatorTrimDeg, 45.0, 1e-6,
                               @"a quarter-turn drag is 45° of trim");
    [instrument continueTrimDragToPoint:pointAt(M_PI_2)];
    XCTAssertEqualWithAccuracy(engine.equatorTrimDeg, 90.0, 1e-6);
    [instrument endTrimDrag];
    XCTAssertEqualWithAccuracy(engine.equatorTrimDeg, 90.0, 1e-6,
                               @"a real drag does not snap back to the detent");

    // A click without travel is the reset gesture for that knob. The orbit
    // trim must not move when the equator knob is reset.
    [instrument applyTrimDeltaDegrees:20.0 forAxis:OMGlobusTrimAxisOrbit];
    XCTAssertTrue([instrument beginTrimDragAtPoint:center]);
    [instrument endTrimDrag];
    XCTAssertEqualWithAccuracy(engine.equatorTrimDeg, 0.0, 1e-9,
                               @"clicking Э returns it to neutral");
    XCTAssertEqualWithAccuracy(engine.orbitTrimDeg, 20.0, 1e-9,
                               @"the other knob keeps its setting");

    // Dragging to an end stop and reversing must respond immediately.
    NSRect orbitKnob = [instrument trimKnobFrameForAxis:OMGlobusTrimAxisOrbit];
    NSPoint orbitCenter = NSMakePoint(NSMidX(orbitKnob), NSMidY(orbitKnob));
    CGFloat orbitRadius = NSWidth(orbitKnob) / 2.0 + 10.0 * u;
    NSPoint (^orbitPointAt)(double) = ^NSPoint(double angle) {
        return NSMakePoint(orbitCenter.x + cos(angle) * orbitRadius,
                           orbitCenter.y + sin(angle) * orbitRadius);
    };
    [instrument setTrimDegrees:170.0 forAxis:OMGlobusTrimAxisOrbit];
    XCTAssertTrue([instrument beginTrimDragAtPoint:orbitPointAt(0.0)]);
    [instrument continueTrimDragToPoint:orbitPointAt(M_PI / 18.0)];
    XCTAssertEqualWithAccuracy(engine.orbitTrimDeg, 180.0, 1e-6,
                               @"overshoot clamps at the stop");
    [instrument continueTrimDragToPoint:orbitPointAt(0.0)];
    XCTAssertEqualWithAccuracy(engine.orbitTrimDeg, 170.0, 1e-5,
                               @"reversing leaves the stop immediately");
    [instrument endTrimDrag];
}

- (void)testGlobus3DHasNoXRayControls {
    OMSimulationEngine *engine = [[OMSimulationEngine alloc] initWithMission:[OMMission vostok1Preset]];
    [engine update];
    OMGlobusSceneController *controller = [[OMGlobusSceneController alloc] initWithEngine:engine];
    XCTAssertNotNil(controller.view);
    SCNView *view = controller.sceneView;
    XCTAssertNil(OMFindNodeNamed(view.scene.rootNode, @"gearCluster"));
    XCTAssertNil(OMFindNodeNamed(view.scene.rootNode, @"solenoid"));
    XCTAssertNil(OMFindViewWithIdentifier(view, @"xrayToggle"));
    XCTAssertFalse([controller respondsToSelector:NSSelectorFromString(@"setXRayMode:")]);

    SCNNode *housing = OMFindNodeNamed(view.scene.rootNode, @"housing");
    XCTAssertNotNil(housing);
    XCTAssertEqualWithAccuracy(housing.opacity, 1.0, 1e-6,
                               @"the housing is never hidden by an X-ray mode");

    NSButton *resetCamera = (NSButton *)OMFindViewWithIdentifier(view, @"resetCameraButton");
    XCTAssertTrue([resetCamera.cell isKindOfClass:[OMContrastButtonCell class]],
                  @"3D inset Reset control uses the high-contrast cell");
    NSButtonCell *resetCell = (NSButtonCell *)resetCamera.cell;
    XCTAssertEqual(resetCell.highlightsBy,
                   NSPushInCellMask | NSChangeGrayCellMask | NSChangeBackgroundCellMask,
                   @"Reset view highlights only while pressed");
    XCTAssertEqual(resetCell.showsStateBy, NSNoCellMask,
                   @"Reset view is momentary and does not latch a state");
    [view layoutSubtreeIfNeeded];
    NSRect resetFrame = [resetCamera convertRect:resetCamera.bounds toView:view];
    XCTAssertGreaterThan(NSMidX(resetFrame), NSMidX(view.bounds), @"Reset sits on the right");
    XCTAssertGreaterThan(NSMinY(resetFrame), NSMidY(view.bounds), @"Reset sits at the top");
}

- (void)testEarthCameraModesAndOverlay {
    OMSimulationEngine *engine = [[OMSimulationEngine alloc] initWithMission:[OMMission vostok1Preset]];
    [engine update];
    OMEarthSceneController *controller = [[OMEarthSceneController alloc] initWithEngine:engine];
    XCTAssertNotNil(controller.view);
    SCNView *view = controller.sceneView;
    NSSegmentedControl *tabs = (NSSegmentedControl *)OMFindViewWithIdentifier(view, @"earthCameraMode");
    XCTAssertTrue([tabs isKindOfClass:[NSSegmentedControl class]]);
    XCTAssertTrue([tabs.cell isKindOfClass:[OMContrastSegmentedCell class]],
                  @"camera tabs are high contrast over the black scene");
    XCTAssertEqual(tabs.segmentCount, 3);
    XCTAssertEqualObjects([tabs labelForSegment:0], @"Follow");
    XCTAssertEqualObjects([tabs labelForSegment:1], @"Nadir");
    XCTAssertEqualObjects([tabs labelForSegment:2], @"Overview");
    XCTAssertEqual(controller.cameraMode, OMEarthCameraModeOverview);
    XCTAssertEqual(tabs.selectedSegment, 2);

    NSButton *center = (NSButton *)OMFindViewWithIdentifier(view, @"earth3DCenterView");
    XCTAssertTrue([center isKindOfClass:[NSButton class]]);
    XCTAssertTrue([center.cell isKindOfClass:[OMContrastButtonCell class]],
                  @"Reset view matches the high-contrast camera tab");
    NSButtonCell *centerCell = (NSButtonCell *)center.cell;
    XCTAssertEqual(centerCell.highlightsBy,
                   NSPushInCellMask | NSChangeGrayCellMask | NSChangeBackgroundCellMask,
                   @"Reset view highlights only while pressed");
    XCTAssertEqual(centerCell.showsStateBy, NSNoCellMask,
                   @"Reset view never latches a selected state");
    XCTAssertNil(OMFindViewWithIdentifier(view, @"earth3DZoomIn"));
    XCTAssertNil(OMFindViewWithIdentifier(view, @"earth3DZoomOut"));
    XCTAssertEqualWithAccuracy(controller.zoomScale, 1.0, 1e-6);

    // Scroll wheel / trackpad scrolling drives zoom, not on-screen buttons.
    // The scene must accept first responder status or AppKit sends the wheel
    // event to the window instead of this view.
    XCTAssertTrue([view acceptsFirstResponder], @"the Earth scene accepts scroll focus");
    XCTAssertTrue(controller.hasScrollMonitor,
                  @"wheel zoom is delivered without requiring a click first");
    XCTAssertTrue(controller.hasMagnifyMonitor,
                  @"trackpad pinch is delivered without requiring a click first");
    BOOL hasPinch = NO;
    for (NSGestureRecognizer *gesture in view.gestureRecognizers) {
        if ([gesture isKindOfClass:[NSMagnificationGestureRecognizer class]]) hasPinch = YES;
    }
    XCTAssertTrue(hasPinch, @"trackpad pinch zoom is wired on the Earth scene");
    CGEventRef wheel = CGEventCreateScrollWheelEvent(NULL, kCGScrollEventUnitLine, 1, -3);
    XCTAssertTrue(wheel != NULL);
    [view scrollWheel:[NSEvent eventWithCGEvent:wheel]];
    if (wheel) CFRelease(wheel);
    XCTAssertTrue(fabs(controller.zoomScale - 1.0) > 1e-6,
                  @"scroll wheel changes the camera framing");
    [center performClick:nil];
    [controller applyZoomScaleFactor:1.25];
    XCTAssertGreaterThan(controller.zoomScale, 1.0, @"pinch magnification zooms in");
    [center performClick:nil];
    XCTAssertEqualWithAccuracy(controller.zoomScale, 1.0, 1e-6);
    [controller applyZoomScrollDelta:100.0];
    XCTAssertGreaterThan(controller.zoomScale, 1.0, @"scrolling up zooms in");
    [controller stepSceneAtTime:1.0];
    SCNNode *zoomedCamera = OMFindNodeNamed(view.scene.rootNode, @"camera");
    double zoomedDistance = simd_length(zoomedCamera.simdTransform.columns[3]);
    [center performClick:nil];
    [controller stepSceneAtTime:1.0];
    double baseDistance = simd_length(zoomedCamera.simdTransform.columns[3]);
    XCTAssertLessThan(zoomedDistance, baseDistance,
                      @"a larger zoomScale moves the camera closer to the Earth");
    [controller applyZoomScrollDelta:100.0];
    [controller applyZoomScrollDelta:-100.0];
    XCTAssertEqualWithAccuracy(controller.zoomScale, 1.0, 1e-3,
                               @"scrolling down restores the default framing");
    [controller applyZoomScrollDelta:100000.0];
    XCTAssertEqualWithAccuracy(controller.zoomScale, 2.5, 1e-6, @"zoom-in limit");
    [controller applyZoomScrollDelta:-100000.0];
    XCTAssertEqualWithAccuracy(controller.zoomScale, 0.35, 1e-6, @"zoom-out limit");

    [controller applyPointerOrbitDelta:CGPointMake(24.0, 8.0)];
    [center performClick:nil];
    XCTAssertEqualWithAccuracy(controller.zoomScale, 1.0, 1e-6,
                               @"Reset view restores zoom and pointer orbit");

    // Zoom and orbit are stored per mode; the same top-right button resets
    // each view to that mode's own default.
    [controller setCameraMode:OMEarthCameraModeFollow];
    XCTAssertEqual(controller.cameraMode, OMEarthCameraModeFollow);
    XCTAssertEqual(tabs.selectedSegment, 0);
    XCTAssertEqualWithAccuracy(controller.zoomScale, 1.0, 1e-6);
    [controller applyZoomScrollDelta:400.0];
    XCTAssertGreaterThan([controller zoomScaleForMode:OMEarthCameraModeFollow], 1.0);

    [controller setCameraMode:OMEarthCameraModeNadir];
    XCTAssertEqual(controller.cameraMode, OMEarthCameraModeNadir);
    XCTAssertEqual(tabs.selectedSegment, 1);
    XCTAssertEqualWithAccuracy(controller.zoomScale, 1.0, 1e-6, @"Nadir starts at its own default");
    [controller applyZoomScrollDelta:-400.0];
    XCTAssertLessThan([controller zoomScaleForMode:OMEarthCameraModeNadir], 1.0);

    [controller setCameraMode:OMEarthCameraModeOverview];
    XCTAssertEqual(controller.cameraMode, OMEarthCameraModeOverview);
    XCTAssertEqual(tabs.selectedSegment, 2);
    XCTAssertEqualWithAccuracy(controller.zoomScale, 1.0, 1e-6, @"Overview keeps its own zoom");
    [controller applyZoomScrollDelta:100000.0];
    XCTAssertEqualWithAccuracy([controller zoomScaleForMode:OMEarthCameraModeOverview], 2.5, 1e-6);

    [controller setCameraMode:OMEarthCameraModeFollow];
    XCTAssertGreaterThan(controller.zoomScale, 1.0, @"Follow zoom survives a mode switch");
    [center performClick:nil];
    XCTAssertEqualWithAccuracy(controller.zoomScale, 1.0, 1e-6, @"Reset view restores Follow");
    XCTAssertLessThan([controller zoomScaleForMode:OMEarthCameraModeNadir], 1.0,
                      @"Nadir zoom is untouched by the Follow reset");
    XCTAssertEqualWithAccuracy([controller zoomScaleForMode:OMEarthCameraModeOverview], 2.5, 1e-6,
                               @"Overview zoom is untouched by the Follow reset");

    [controller setCameraMode:OMEarthCameraModeNadir];
    [center performClick:nil];
    XCTAssertEqualWithAccuracy(controller.zoomScale, 1.0, 1e-6, @"Reset view restores Nadir");
    XCTAssertEqualWithAccuracy([controller zoomScaleForMode:OMEarthCameraModeOverview], 2.5, 1e-6);

    [controller setCameraMode:OMEarthCameraModeOverview];
    XCTAssertEqualWithAccuracy(controller.zoomScale, 2.5, 1e-6, @"Overview zoom survives switches");
    [center performClick:nil];
    XCTAssertEqualWithAccuracy(controller.zoomScale, 1.0, 1e-6, @"Reset view restores Overview");

    // Exercise the per-frame camera update in each mode and keep the one
    // top-right reset visible and correctly labeled in all three.
    for (NSInteger mode = 0; mode < 3; mode++) {
        [controller setCameraMode:(OMEarthCameraMode)mode];
        [view layoutSubtreeIfNeeded];
        NSButton *activeCenter = (NSButton *)OMFindViewWithIdentifier(view, @"earth3DCenterView");
        XCTAssertFalse(activeCenter.hidden, @"Reset view is visible in mode %ld", (long)mode);
        XCTAssertEqualObjects(activeCenter.title, @"Reset view", @"Reset label is stable in mode %ld", (long)mode);
        NSButtonCell *activeCell = (NSButtonCell *)activeCenter.cell;
        XCTAssertEqual(activeCell.showsStateBy, NSNoCellMask,
                       @"Reset stays momentary in mode %ld", (long)mode);
        [controller stepSceneAtTime:1.0];
        SCNNode *camera = OMFindNodeNamed(view.scene.rootNode, @"camera");
        XCTAssertNotNil(camera);
        XCTAssertNotNil(camera.camera);
    }

    // The green ground track is static in the Earth-fixed frame: stepping the
    // simulation must not replace the node and cause a visible flicker.
    SCNNode *track = OMFindNodeNamed(view.scene.rootNode, @"groundTrack");
    XCTAssertNotNil(track);
    NSColor *trackColor = track.geometry.materials.firstObject.diffuse.contents;
    XCTAssertGreaterThan(trackColor.greenComponent, trackColor.redComponent,
                         @"the sole Earth route line is green");
    engine.clock.timeIntervalSince1970 = engine.mission.startDateIntervalSince1970 + 600.0;
    [controller stepSceneAtTime:engine.clock.timeIntervalSince1970];
    XCTAssertEqual(OMFindNodeNamed(view.scene.rootNode, @"groundTrack"), track);
    engine.clock.timeIntervalSince1970 = engine.mission.startDateIntervalSince1970 + 3600.0;
    [controller stepSceneAtTime:engine.clock.timeIntervalSince1970];
    XCTAssertEqual(OMFindNodeNamed(view.scene.rootNode, @"groundTrack"), track);
}

- (void)testGlobusSceneCountersAndCamera {
    OMSimulationEngine *engine = [[OMSimulationEngine alloc] initWithMission:[OMMission vostok1Preset]];
    [engine update];
    OMGlobusSceneController *controller = [[OMGlobusSceneController alloc] initWithEngine:engine];
    XCTAssertNotNil(controller.view);
    SCNView *view = controller.sceneView;
    SCNNode *panel = OMFindNodeNamed(view.scene.rootNode, @"frontPanel");
    XCTAssertNotNil(panel);

    NSMutableArray<SCNText *> *digits = [NSMutableArray array];
    for (SCNNode *child in panel.childNodes) {
        if ([child.geometry isKindOfClass:[SCNText class]]) {
            [digits addObject:(SCNText *)child.geometry];
        }
    }
    XCTAssertGreaterThanOrEqual(digits.count, 5);   // 3 counters + title + labels

    [controller stepSceneAtTime:0.0];
    BOOL foundLongitude = NO, foundOrbit = NO;
    for (SCNText *text in digits) {
        NSString *string = (NSString *)text.string;
        if ([string containsString:@"."]) foundOrbit = YES;
        if (string.length == 6 && [string hasPrefix:@"+"]) foundLongitude = YES;
    }
    XCTAssertTrue(foundLongitude, @"longitude counter must be populated");
    XCTAssertTrue(foundOrbit, @"orbit counter must be populated");

    // The orientation update must not translate the globe out of its bezel.
    SCNNode *globe = OMFindNodeNamed(view.scene.rootNode, @"globe");
    XCTAssertNotNil(globe);
    XCTAssertEqualWithAccuracy(globe.position.y, 0.18, 0.001);
    XCTAssertEqualWithAccuracy(globe.position.z, 0.55, 0.001);

    SCNNode *camera = OMFindNodeNamed(view.scene.rootNode, @"camera");
    XCTAssertNotNil(camera);
    XCTAssertNotNil(camera.camera);
    XCTAssertGreaterThan(camera.camera.fieldOfView, 0);
    XCTAssertTrue(camera.camera.usesOrthographicProjection,
                  @"orthographic projection matches the 2D faceplate route");
    XCTAssertEqualWithAccuracy(camera.camera.orthographicScale, 1.8, 1e-6);
    XCTAssertFalse(view.allowsCameraControl, @"orbit is a custom gesture so reset is authoritative");
    XCTAssertGreaterThan(view.gestureRecognizers.count, 0);
    // The default view looks straight down the faceplate normal. An
    // orthographic front camera makes the 3D route projection identical to
    // the 2D faceplate; the underlying samples are asserted identical above.
    simd_float3 globeCenter = simd_make_float3(0.14f, 0.18f, 0.55f);
    simd_float3 cameraPosition = camera.simdTransform.columns[3].xyz;
    simd_float3 offset = cameraPosition - globeCenter;
    XCTAssertEqualWithAccuracy(offset.x, 0.0f, 1e-6, @"front camera has no side offset");
    XCTAssertEqualWithAccuracy(offset.y, 0.0f, 1e-6, @"front camera has no vertical offset");
    XCTAssertGreaterThan(offset.z, 3.5f, @"camera looks from the faceplate normal");
    XCTAssertEqualWithAccuracy(simd_length(offset), 4.2f, 1e-3,
                               @"front camera uses the default framing distance");
    [controller applyPointerOrbitDelta:CGPointMake(120.0, 40.0)];
    cameraPosition = camera.simdTransform.columns[3].xyz;
    simd_float3 draggedOffset = cameraPosition - globeCenter;
    XCTAssertGreaterThan(fabsf(draggedOffset.x - offset.x), 0.05f,
                         @"pointer orbit changes the camera");
    [controller resetCamera];
    cameraPosition = camera.simdTransform.columns[3].xyz;
    offset = cameraPosition - globeCenter;
    XCTAssertEqualWithAccuracy(simd_length(offset), 4.2f, 1e-3);
    XCTAssertEqualWithAccuracy(offset.x, 0.0f, 1e-6);
    XCTAssertEqualWithAccuracy(offset.y, 0.0f, 1e-6);
    [controller stepSceneAtTime:0.0];
    cameraPosition = camera.simdTransform.columns[3].xyz;
    offset = cameraPosition - globeCenter;
    XCTAssertEqualWithAccuracy(simd_length(offset), 4.2f, 1e-3);
    XCTAssertEqualWithAccuracy(offset.x, 0.0f, 1e-6);
    XCTAssertEqualWithAccuracy(offset.y, 0.0f, 1e-6);

    // The separate Э and О pointers mirror the 2D trims: neutral points up,
    // +90° right and −90° left. They are instrument knobs only; the engine's
    // 3D spacecraft state must not move.
    SCNNode *equatorKnob = OMFindNodeNamed(view.scene.rootNode, @"trimEquatorKnob");
    SCNNode *orbitKnob = OMFindNodeNamed(view.scene.rootNode, @"trimOrbitKnob");
    XCTAssertNotNil(equatorKnob);
    XCTAssertNotNil(orbitKnob);
    SCNNode *equatorPointer = OMFindNodeNamed(equatorKnob, @"pointer");
    SCNNode *orbitPointer = OMFindNodeNamed(orbitKnob, @"pointer");
    XCTAssertNotNil(equatorPointer);
    XCTAssertNotNil(orbitPointer);

    engine.equatorTrimDeg = 0.0;
    engine.orbitTrimDeg = 0.0;
    [controller stepSceneAtTime:0.0];
    XCTAssertEqualWithAccuracy(fabs(equatorKnob.eulerAngles.y), M_PI, 1e-5,
                               @"neutral Э points up");
    XCTAssertEqualWithAccuracy(fabs(orbitKnob.eulerAngles.y), M_PI, 1e-5,
                               @"neutral О points up");

    double baseKeplerLat = engine.keplerLatitudeDeg;
    double baseKeplerLon = engine.keplerLongitudeDeg;
    engine.equatorTrimDeg = 90.0;
    engine.orbitTrimDeg = -90.0;
    [controller stepSceneAtTime:0.0];
    XCTAssertEqualWithAccuracy(equatorKnob.eulerAngles.y, M_PI_2, 1e-5,
                               @"+90° trim points right");
    XCTAssertGreaterThan(equatorPointer.simdWorldPosition.x - equatorKnob.simdWorldPosition.x,
                         0.01f);
    XCTAssertEqualWithAccuracy(orbitKnob.eulerAngles.y, 3.0 * M_PI_2, 1e-5,
                               @"−90° trim points left");
    XCTAssertLessThan(orbitPointer.simdWorldPosition.x - orbitKnob.simdWorldPosition.x,
                      -0.01f);
    XCTAssertEqualWithAccuracy(engine.keplerLatitudeDeg, baseKeplerLat, 1e-9,
                               @"3D knobs do not move the spacecraft");
    XCTAssertEqualWithAccuracy(engine.keplerLongitudeDeg, baseKeplerLon, 1e-9);

    engine.equatorTrimDeg = 180.0;
    engine.orbitTrimDeg = 180.0;
    [controller stepSceneAtTime:0.0];
    XCTAssertEqualWithAccuracy(fabs(equatorKnob.eulerAngles.y), 0.0, 1e-5,
                               @"±180° points down");
    XCTAssertEqualWithAccuracy(fabs(orbitKnob.eulerAngles.y), 0.0, 1e-5);
}

- (void)testLookAtMatrixFacesTarget {
    simd_float3 from = simd_make_float3(3.15f, 2.15f, 4.70f);
    simd_float3 to = simd_make_float3(0.0f, 0.08f, 0.25f);
    simd_float4x4 transform = [OMSceneFactory lookAtFrom:from to:to up:simd_make_float3(0, 1, 0)];

    simd_float3 expected = simd_normalize(to - from);
    simd_float4 forward = simd_mul(transform, simd_make_float4(0, 0, -1, 0));
    XCTAssertEqualWithAccuracy(forward.x, expected.x, 1e-4);
    XCTAssertEqualWithAccuracy(forward.y, expected.y, 1e-4);
    XCTAssertEqualWithAccuracy(forward.z, expected.z, 1e-4);
    XCTAssertEqualWithAccuracy(transform.columns[3].x, from.x, 1e-5);
    XCTAssertEqualWithAccuracy(transform.columns[3].y, from.y, 1e-5);
    XCTAssertEqualWithAccuracy(transform.columns[3].z, from.z, 1e-5);
}

#pragma mark - Panel, inset and guided route fixes

- (void)testConfigurationCloseButtonHidesAsidePanel {
    OMWindowController *wc = [[OMWindowController alloc] init];
    NSButton *toggle = (NSButton *)OMFindViewWithIdentifier(wc.window.contentView, @"configurationToggle");
    NSButton *close = (NSButton *)OMFindViewWithIdentifier(wc.window.contentView, @"configurationClose");
    NSView *panel = OMFindViewWithIdentifier(wc.window.contentView, @"configurationPanel");
    XCTAssertTrue([toggle isKindOfClass:[NSButton class]]);
    XCTAssertTrue([close isKindOfClass:[NSButton class]]);
    XCTAssertNotNil(panel);

    [toggle performClick:nil];
    XCTAssertTrue(wc.configurationPanelVisible);
    XCTAssertFalse(panel.hidden);
    XCTAssertEqual(toggle.state, NSControlStateValueOn);

    [self expectationForPredicate:[NSPredicate predicateWithFormat:@"hidden == YES"]
                                                evaluatedWithObject:panel
                                                            handler:nil];
    [close performClick:nil];
    XCTAssertFalse(wc.configurationPanelVisible);
    XCTAssertEqual(toggle.state, NSControlStateValueOff);
    [self waitForExpectationsWithTimeout:2.0 handler:nil];
    XCTAssertTrue(panel.hidden);

    [wc.engine stop];
    [wc close];
}

- (void)testToolbar3DButtonRestoresInsetAfterClose {
    OMWindowController *wc = [[OMWindowController alloc] init];
    NSView *pip = OMFindViewWithIdentifier(wc.window.contentView, @"globus3DPip");
    NSButton *toolbarToggle = (NSButton *)OMFindViewWithIdentifier(wc.window.contentView, @"globus3DPipToggle");
    NSButton *pipClose = (NSButton *)OMFindViewWithIdentifier(wc.window.contentView, @"globus3DPipClose");
    XCTAssertNotNil(pip);
    XCTAssertTrue([toolbarToggle isKindOfClass:[NSButton class]]);
    XCTAssertTrue([pipClose isKindOfClass:[NSButton class]]);

    [pipClose performClick:nil];
    XCTAssertFalse(wc.globus3DPipVisible);
    XCTAssertTrue(pip.hidden);
    XCTAssertEqual(toolbarToggle.state, NSControlStateValueOff);

    // The toolbar control must remain available after the inset's own close.
    [toolbarToggle performClick:nil];
    XCTAssertTrue(wc.globus3DPipVisible);
    XCTAssertFalse(pip.hidden);
    XCTAssertEqual(toolbarToggle.state, NSControlStateValueOn);

    [wc.engine stop];
    [wc close];
}

- (void)testGlobus3DInsetIsHiddenOnEarthTab {
    OMWindowController *wc = [[OMWindowController alloc] init];
    NSView *pip = OMFindViewWithIdentifier(wc.window.contentView, @"globus3DPip");
    SCNView *globusScene = (SCNView *)OMFindViewWithIdentifier(wc.window.contentView, @"globus3DScene");
    XCTAssertNotNil(pip);
    XCTAssertTrue([globusScene isKindOfClass:[SCNView class]]);
    XCTAssertFalse(pip.hidden);
    XCTAssertTrue(globusScene.playing);

    [wc selectTab:1];
    XCTAssertTrue(pip.hidden, "PiP must not overlay the Earth scene");
    XCTAssertFalse(globusScene.playing, "PiP scene must pause on other tabs");

    [wc selectTab:0];
    XCTAssertFalse(pip.hidden);
    XCTAssertTrue(globusScene.playing);

    [wc.engine stop];
    [wc close];
}

- (void)testAutoTourFliesGagarinRouteWithCameraPhases {
    OMWindowController *wc = [[OMWindowController alloc] init];
    NSButton *button = (NSButton *)OMFindViewWithIdentifier(wc.window.contentView, @"autotravelButton");
    XCTAssertTrue([button isKindOfClass:[NSButton class]]);
    XCTAssertEqualObjects(button.title, @"Gagarin route");
    XCTAssertEqualObjects(button.toolTip,
                          @"Auto-fly the historical Vostok 1 orbit from launch to landing");

    NSView *pip = OMFindViewWithIdentifier(wc.window.contentView, @"globus3DPip");
    XCTAssertNotNil(pip);
    wc.engine.clock.timeIntervalSince1970 = wc.engine.mission.startDateIntervalSince1970 + 3000.0;
    wc.engine.clock.playing = YES;
    [button performClick:nil];

    XCTAssertTrue(wc.autoTourActive);
    XCTAssertEqualObjects(button.title, @"Stop route");
    XCTAssertEqual(button.state, NSControlStateValueOn);
    XCTAssertFalse(wc.engine.clock.playing);
    XCTAssertFalse(wc.engine.clock.live);
    XCTAssertEqualWithAccuracy(wc.engine.clock.timeIntervalSince1970,
                               wc.engine.mission.startDateIntervalSince1970, 1e-6);
    XCTAssertEqualWithAccuracy(wc.engine.globusModel.displayLatitudeDeg,
                               wc.engine.mission.launchSiteLatitudeDeg, 0.2,
                               @"guided flight starts at the Baikonur launch zone in 2D");
    XCTAssertEqualWithAccuracy(wc.engine.globusModel.displayLongitudeDeg,
                               wc.engine.mission.launchSiteLongitudeDeg, 0.2);
    XCTAssertEqualWithAccuracy(wc.engine.keplerLatitudeDeg,
                               wc.engine.mission.launchSiteLatitudeDeg, 0.2,
                               @"guided flight starts at the Baikonur launch zone in 3D");
    XCTAssertEqualWithAccuracy(wc.engine.keplerLongitudeDeg,
                               wc.engine.mission.launchSiteLongitudeDeg, 0.2);
    XCTAssertTrue(pip.hidden, "guided flight opens the Earth view, so the 3D inset must hide");

    NSSegmentedControl *cameraTabs = (NSSegmentedControl *)OMFindViewWithIdentifier(wc.window.contentView, @"earthCameraMode");
    XCTAssertTrue([cameraTabs isKindOfClass:[NSSegmentedControl class]]);
    XCTAssertEqual(cameraTabs.selectedSegment, 0, "ascent uses the chase camera");

    NSSlider *scrubber = (NSSlider *)OMFindViewWithIdentifier(wc.window.contentView, @"timeScrubber");
    double sliderAtLaunch = scrubber.doubleValue;
    [wc advanceAutoTourWithElapsedWallTime:13.0];
    XCTAssertEqual(cameraTabs.selectedSegment, 2, "orbital pass uses overview");
    XCTAssertEqualWithAccuracy(wc.engine.clock.timeIntervalSince1970
                               - wc.engine.mission.startDateIntervalSince1970,
                               wc.engine.mission.durationSeconds * 0.5, 1.0);
    XCTAssertGreaterThan(scrubber.doubleValue, sliderAtLaunch + 1.0,
                         @"guided flight keeps the scrubber moving");
    XCTAssertEqualObjects(((NSTextField *)OMFindViewWithIdentifier(wc.window.contentView, @"eventLabel")).stringValue,
                          @"Gagarin route", @"mission events must not overwrite route status");

    [wc advanceAutoTourWithElapsedWallTime:22.0];
    XCTAssertEqual(cameraTabs.selectedSegment, 1, "re-entry uses the nadir view");

    [wc advanceAutoTourWithElapsedWallTime:26.0];
    XCTAssertFalse(wc.autoTourActive);
    XCTAssertEqualObjects(button.title, @"Gagarin route");
    XCTAssertEqual(button.state, NSControlStateValueOff);
    NSTextField *status = (NSTextField *)OMFindViewWithIdentifier(wc.window.contentView, @"eventLabel");
    [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
    XCTAssertEqualObjects(status.stringValue,
                          @"Gagarin route complete — landing confirmed",
                          @"queued mission events must not replace the completion status");
    XCTAssertEqualWithAccuracy(wc.engine.globusModel.displayLatitudeDeg,
                               wc.engine.mission.landingSiteLatitudeDeg, 0.2,
                               @"guided flight ends at the landing place in 2D");
    XCTAssertEqualWithAccuracy(wc.engine.globusModel.displayLongitudeDeg,
                               wc.engine.mission.landingSiteLongitudeDeg, 0.2);
    XCTAssertEqualWithAccuracy(wc.engine.keplerLatitudeDeg,
                               wc.engine.mission.landingSiteLatitudeDeg, 0.2,
                               @"guided flight ends at the landing place in 3D");
    XCTAssertEqualWithAccuracy(wc.engine.keplerLongitudeDeg,
                               wc.engine.mission.landingSiteLongitudeDeg, 0.2);

    // Manual playback takes control back from the guided route.
    [button performClick:nil];
    XCTAssertTrue(wc.autoTourActive);
    [((NSButton *)OMFindViewWithIdentifier(wc.window.contentView, @"playButton")) performClick:nil];
    XCTAssertFalse(wc.autoTourActive);

    [wc.engine stop];
    [wc close];
}

- (void)testPlayRestartsFinishedRouteFromBeginning {
    OMWindowController *wc = [[OMWindowController alloc] init];
    wc.engine.clock.live = NO;
    wc.engine.clock.playing = NO;
    wc.engine.clock.timeIntervalSince1970 = wc.engine.mission.startDateIntervalSince1970
                                            + wc.engine.mission.durationSeconds;
    NSSlider *scrubber = (NSSlider *)OMFindViewWithIdentifier(wc.window.contentView, @"timeScrubber");
    scrubber.doubleValue = scrubber.maxValue;
    NSTextField *status = (NSTextField *)OMFindViewWithIdentifier(wc.window.contentView, @"eventLabel");
    status.stringValue = @"Gagarin route complete — landing confirmed";

    [((NSButton *)OMFindViewWithIdentifier(wc.window.contentView, @"playButton")) performClick:nil];

    XCTAssertTrue(wc.engine.clock.playing);
    XCTAssertFalse(wc.engine.clock.live);
    XCTAssertEqualWithAccuracy(wc.engine.clock.timeIntervalSince1970,
                               wc.engine.mission.startDateIntervalSince1970, 1e-6);
    XCTAssertEqualWithAccuracy(scrubber.doubleValue, 0.0, 1e-6);
    XCTAssertEqualObjects(status.stringValue, @"");

    [wc.engine stop];
    [wc close];
}

- (void)testPlayFromMidRouteRestartsAtLaunchSite {
    OMWindowController *wc = [[OMWindowController alloc] init];
    OMMission *mission = wc.engine.mission;
    wc.engine.clock.live = NO;
    wc.engine.clock.playing = NO;
    wc.engine.clock.timeIntervalSince1970 = mission.startDateIntervalSince1970 + 1800.0;
    NSSlider *scrubber = (NSSlider *)OMFindViewWithIdentifier(wc.window.contentView, @"timeScrubber");
    scrubber.doubleValue = 1800.0;
    NSTextField *status = (NSTextField *)OMFindViewWithIdentifier(wc.window.contentView, @"eventLabel");
    status.stringValue = @"• Lift-off";
    [wc.engine setLandingMode:YES];
    [wc.engine update];

    [((NSButton *)OMFindViewWithIdentifier(wc.window.contentView, @"playButton")) performClick:nil];

    XCTAssertTrue(wc.engine.clock.playing);
    XCTAssertFalse(wc.engine.clock.live);
    XCTAssertEqualWithAccuracy(wc.engine.clock.timeIntervalSince1970,
                               mission.startDateIntervalSince1970, 1e-6);
    XCTAssertEqualWithAccuracy(scrubber.doubleValue, 0.0, 1e-6);
    XCTAssertEqualObjects(status.stringValue, @"");
    XCTAssertFalse(wc.engine.landingMode);
    XCTAssertEqualWithAccuracy(wc.engine.globusModel.displayLatitudeDeg,
                               mission.launchSiteLatitudeDeg, 0.2,
                               @"2D Globus starts at Baikonur");
    XCTAssertEqualWithAccuracy(wc.engine.globusModel.displayLongitudeDeg,
                               mission.launchSiteLongitudeDeg, 0.2);
    XCTAssertEqualWithAccuracy(wc.engine.keplerLatitudeDeg,
                               mission.launchSiteLatitudeDeg, 0.2,
                               @"3D Vostok starts at Baikonur");
    XCTAssertEqualWithAccuracy(wc.engine.keplerLongitudeDeg,
                               mission.launchSiteLongitudeDeg, 0.2);

    [wc.engine stop];
    [wc close];
}

- (void)testPlaybackStopsAtRouteEnd {
    OMWindowController *wc = [[OMWindowController alloc] init];
    wc.engine.clock.live = NO;
    wc.engine.clock.playing = YES;
    wc.engine.clock.timeIntervalSince1970 = wc.engine.mission.startDateIntervalSince1970
                                            + wc.engine.mission.durationSeconds;
    [wc.engine update];

    // The window controller updates transport chrome from the engine delegate
    // on the main queue.
    [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];

    XCTAssertFalse(wc.engine.clock.playing, @"playback halts at the end of the route");
    NSButton *play = (NSButton *)OMFindViewWithIdentifier(wc.window.contentView, @"playButton");
    XCTAssertEqualObjects(play.title, @"▶");
    NSSlider *scrubber = (NSSlider *)OMFindViewWithIdentifier(wc.window.contentView, @"timeScrubber");
    XCTAssertEqualWithAccuracy(scrubber.doubleValue, scrubber.maxValue, 1e-6);

    [wc.engine stop];
    [wc close];
}

- (void)testDeletingRouteSelectsPreviousRow {
    NSString *name = [NSString stringWithFormat:@"Saved selection %.0f",
                      [NSDate date].timeIntervalSinceReferenceDate * 1000.0];
    OMMission *route = [OMMission vostok1Preset];
    route.name = name;

    @try {
        XCTAssertTrue([OMRouteStore saveRoute:route error:NULL]);
        OMMissionsViewController *vc = [[OMMissionsViewController alloc]
            initWithEngine:[[OMSimulationEngine alloc] initWithMission:[OMMission vostok1Preset]]];
        NSView *view = vc.view;
        [view layoutSubtreeIfNeeded];
        NSTableView *table = (NSTableView *)OMFindViewWithIdentifier(view, @"routeTable");
        XCTAssertTrue([table isKindOfClass:[NSTableView class]]);

        NSInteger rowToDelete = -1;
        NSInteger rowsBefore = [table numberOfRows];
        for (NSInteger row = 0; row < rowsBefore; row++) {
            NSTextField *cell = (NSTextField *)[table viewAtColumn:0 row:row makeIfNecessary:YES];
            if ([cell.stringValue isEqualToString:name]) {
                rowToDelete = row;
                break;
            }
        }
        XCTAssertGreaterThan(rowToDelete, 0, @"saved route sits below the preset");
        if (rowToDelete <= 0) return;

        NSInteger previousRow = rowToDelete - 1;
        [table selectRowIndexes:[NSIndexSet indexSetWithIndex:rowToDelete] byExtendingSelection:NO];
        XCTAssertEqual(table.selectedRow, rowToDelete);

        NSStackView *secondRow = (NSStackView *)OMFindViewWithIdentifier(view, @"missionActionRow2");
        NSButton *deleteButton = (NSButton *)secondRow.views.lastObject;
        XCTAssertTrue([deleteButton isKindOfClass:[NSButton class]]);
        XCTAssertEqualObjects(deleteButton.title, @"Delete");
        [deleteButton performClick:nil];

        XCTAssertEqual([table numberOfRows], rowsBefore - 1);
        XCTAssertEqual(table.selectedRow, previousRow,
                       @"deleting a route highlights the row above it");
        XCTAssertNil([OMRouteStore routeNamed:name], @"deleted route is removed from the library");
    } @finally {
        [OMRouteStore deleteRouteNamed:name error:NULL];
    }
}

- (void)testConfigurationTitleAndSubtitleAreLeftAlignedInBothLanguages {
    OMWindowController *wc = [[OMWindowController alloc] init];
    [wc setConfigurationPanelVisible:YES animated:NO];
    NSView *panel = OMFindViewWithIdentifier(wc.window.contentView, @"configurationPanel");
    NSTextField *title = (NSTextField *)OMFindViewWithIdentifier(panel, @"settingsTitle");
    NSTextField *subtitle = (NSTextField *)OMFindViewWithIdentifier(panel, @"settingsSubtitle");
    XCTAssertTrue([title isKindOfClass:[NSTextField class]]);
    XCTAssertTrue([subtitle isKindOfClass:[NSTextField class]]);
    XCTAssertEqual(title.alignment, NSTextAlignmentLeft);
    XCTAssertEqual(subtitle.alignment, NSTextAlignmentLeft);

    OMLocalization.shared.language = OMLanguageRussian;
    XCTAssertEqualObjects(title.stringValue, @"Конфигурация");
    XCTAssertEqual(title.alignment, NSTextAlignmentLeft);
    XCTAssertEqual(subtitle.alignment, NSTextAlignmentLeft);

    OMLocalization.shared.language = OMLanguageEnglish;
    XCTAssertEqualObjects(title.stringValue, @"Configuration");
    XCTAssertEqual(title.alignment, NSTextAlignmentLeft);
    XCTAssertEqual(subtitle.alignment, NSTextAlignmentLeft);

    [wc.engine stop];
    [wc close];
}

- (void)testEarth3DCameraControlsAreVisibleOnBlackScene {
    OMWindowController *wc = [[OMWindowController alloc] init];
    [wc selectTab:1];
    [wc.window.contentView layoutSubtreeIfNeeded];
    SCNView *scene = (SCNView *)OMFindViewWithIdentifier(wc.window.contentView, @"earth3DScene");
    NSView *container = OMFindViewWithIdentifier(scene, @"earthCameraModeContainer");
    NSView *centerControl = OMFindViewWithIdentifier(scene, @"earth3DViewControls");
    NSSegmentedControl *tabs = (NSSegmentedControl *)OMFindViewWithIdentifier(scene, @"earthCameraMode");
    NSButton *center = (NSButton *)OMFindViewWithIdentifier(scene, @"earth3DCenterView");
    XCTAssertNotNil(container);
    XCTAssertNotNil(centerControl);
    XCTAssertTrue([tabs isKindOfClass:[NSSegmentedControl class]]);
    XCTAssertTrue([center isKindOfClass:[NSButton class]]);
    XCTAssertTrue([center.cell isKindOfClass:[OMContrastButtonCell class]],
                  @"Reset view uses the high-contrast tab styling");
    XCTAssertNil(OMFindViewWithIdentifier(scene, @"earth3DZoomIn"),
                 @"zoom is a scroll gesture, not a button");
    XCTAssertNil(OMFindViewWithIdentifier(scene, @"earth3DZoomOut"),
                 @"zoom is a scroll gesture, not a button");

    for (NSView *control in @[tabs, center]) {
        XCTAssertFalse(control.hidden);
        XCTAssertGreaterThan(control.alphaValue, 0.9);
        NSRect frame = [control convertRect:control.bounds toView:scene];
        XCTAssertTrue(NSContainsRect(scene.bounds, NSInsetRect(frame, -1.0, -1.0)),
                      @"control sits inside the 3D view: %@ vs %@",
                      NSStringFromRect(frame), NSStringFromRect(scene.bounds));
        NSView *hit = [scene hitTest:NSMakePoint(NSMidX(frame), NSMidY(frame))];
        XCTAssertTrue(hit == control || OMViewIsDescendant(hit, control),
                      @"control is not covered by the scene");
    }
    NSRect tabsFrame = [tabs convertRect:tabs.bounds toView:scene];
    NSRect centerFrame = [center convertRect:center.bounds toView:scene];
    XCTAssertLessThan(NSMaxX(tabsFrame), NSMidX(scene.bounds),
                      @"camera tab stays on the left side");
    XCTAssertGreaterThan(NSMinX(centerFrame), NSMidX(scene.bounds),
                         @"Reset view sits on the right side");
    XCTAssertLessThan(NSMaxX(centerFrame), NSMaxX(scene.bounds) - 8.0,
                      @"the row is inset from the right edge");
    XCTAssertGreaterThan(NSMinY(centerFrame), NSMidY(scene.bounds),
                         @"the row stays in the top-right corner");
    XCTAssertEqualWithAccuracy(NSHeight(centerFrame), NSHeight(tabsFrame), 1.0,
                               @"Reset view matches the camera tab height");
    XCTAssertEqualWithAccuracy(NSMaxY(centerFrame), NSMaxY(tabsFrame), 1.0,
                               @"Reset view aligns with the camera tab row");

    OMEarthSceneController *earth = (OMEarthSceneController *)wc.currentChild;
    XCTAssertTrue([earth isKindOfClass:[OMEarthSceneController class]]);
    NSTimeInterval t = [NSDate timeIntervalSinceReferenceDate];
    [earth stepSceneAtTime:t];
    simd_float4x4 baseline = earth.sceneView.pointOfView.simdTransform;
    [earth applyZoomScrollDelta:300.0];
    [earth applyPointerOrbitDelta:CGPointMake(90.0, 30.0)];
    [earth stepSceneAtTime:t];
    XCTAssertGreaterThan(earth.zoomScale, 1.0, @"scroll wheel zooms the Earth view");
    simd_float4x4 changed = earth.sceneView.pointOfView.simdTransform;
    XCTAssertTrue(fabs(baseline.columns[3].x - changed.columns[3].x) > 0.01
                  || fabs(baseline.columns[3].y - changed.columns[3].y) > 0.01
                  || fabs(baseline.columns[3].z - changed.columns[3].z) > 0.01,
                  @"scroll and drag change the camera");
    [center performClick:nil];
    [earth stepSceneAtTime:t];
    XCTAssertEqualWithAccuracy(earth.zoomScale, 1.0, 1e-9, @"Reset view restores zoom");
    simd_float4x4 centered = earth.sceneView.pointOfView.simdTransform;
    for (NSInteger axis = 0; axis < 3; axis++) {
        XCTAssertEqualWithAccuracy(baseline.columns[3][axis], centered.columns[3][axis], 0.01,
                                   @"Reset view restores orbit rotation");
    }

    // Opening the configuration aside shifts the row left so the panel never
    // covers the camera tab.
    [wc setConfigurationPanelVisible:YES animated:NO];
    [wc.window.contentView layoutSubtreeIfNeeded];
    NSRect centerFrameWithAside = [center convertRect:center.bounds toView:scene];
    XCTAssertLessThan(NSMaxX(centerFrameWithAside), NSMaxX(centerFrame),
                      @"camera row clears the configuration aside");
    XCTAssertTrue(NSContainsRect(scene.bounds, NSInsetRect(centerFrameWithAside, -1.0, -1.0)));
    [wc setConfigurationPanelVisible:NO animated:NO];

    [wc.engine stop];
    [wc close];
}

- (void)testEarthSceneOrbitsWithPointerDrag {
    OMEarthSceneController *earth = [[OMEarthSceneController alloc]
                                     initWithEngine:[[OMSimulationEngine alloc]
                                                     initWithMission:[OMMission vostok1Preset]]];
    (void)earth.view;   // force loadView before inspecting the SCNView
    XCTAssertNotNil(earth.sceneView);
    XCTAssertNotNil([earth.sceneView.gestureRecognizers firstObject]);
    XCTAssertTrue([[earth.sceneView.gestureRecognizers firstObject] isKindOfClass:[NSPanGestureRecognizer class]],
                  @"3D Earth accepts pointer drags");

    [earth setCameraMode:OMEarthCameraModeOverview];
    NSTimeInterval t = [NSDate timeIntervalSinceReferenceDate];
    [earth stepSceneAtTime:t];
    simd_float4x4 before = earth.sceneView.pointOfView.simdTransform;
    [earth applyPointerOrbitDelta:CGPointMake(90.0, 30.0)];
    [earth stepSceneAtTime:t];
    simd_float4x4 after = earth.sceneView.pointOfView.simdTransform;
    XCTAssertTrue(fabs(before.columns[3].x - after.columns[3].x) > 0.01
                  || fabs(before.columns[3].y - after.columns[3].y) > 0.01
                  || fabs(before.columns[3].z - after.columns[3].z) > 0.01,
                  @"pointer drag moves the Earth camera");
}

- (void)testRemoved2DLandingControlsKeepLandingMode {
    OMSimulationEngine *engine = [[OMSimulationEngine alloc] initWithMission:[OMMission vostok1Preset]];
    [engine update];
    OMGlobusInstrumentView *view = [[OMGlobusInstrumentView alloc] initWithEngine:engine];
    view.frame = NSMakeRect(0, 0, 1080, 720);
    NSWindow *window = [[NSWindow alloc] initWithContentRect:view.bounds
                                                  styleMask:NSWindowStyleMaskBorderless
                                                    backing:NSBackingStoreBuffered
                                                       defer:NO];
    window.contentView = view;
    XCTAssertFalse([engine landingMode]);

    // The retired E/LS rocker and green landing-site lamp sat here. Clicking
    // those spots must no longer change the engine state.
    for (NSValue *value in @[[NSValue valueWithPoint:NSMakePoint(925.0, 62.0)],
                             [NSValue valueWithPoint:NSMakePoint(155.0, 489.0)]]) {
        NSPoint point = value.pointValue;
        NSEvent *event = [NSEvent mouseEventWithType:NSEventTypeLeftMouseDown
                                           location:point
                                      modifierFlags:0
                                          timestamp:0
                                       windowNumber:window.windowNumber
                                            context:nil
                                        eventNumber:0
                                         clickCount:1
                                            pressure:1.0];
        [view mouseDown:event];
        XCTAssertFalse([engine landingMode], @"removed 2D controls must not toggle landing mode");
    }

    [engine setLandingMode:YES];
    [engine update];
    XCTAssertTrue([engine landingMode], @"engine landing mode still works");
}

#pragma mark - 2D rendering

- (void)testInstrumentRendersOffscreen {
    OMSimulationEngine *engine = [[OMSimulationEngine alloc] initWithMission:[OMMission vostok1Preset]];
    [engine update];
    OMGlobusInstrumentView *view = [[OMGlobusInstrumentView alloc] initWithEngine:engine];
    view.frame = NSMakeRect(0, 0, 1080, 720);
    XCTAssertEqualObjects([view accessibilityIdentifier], @"globus2DInstrument");

    NSBitmapImageRep *rep = [view bitmapImageRepForCachingDisplayInRect:view.bounds];
    XCTAssertNotNil(rep);
    [view cacheDisplayInRect:view.bounds toBitmapImageRep:rep];
    XCTAssertGreaterThan(rep.pixelsWide, 0);
    XCTAssertGreaterThan(rep.pixelsHigh, 0);

    NSColor *center = [rep colorAtX:rep.pixelsWide / 2 y:rep.pixelsHigh / 2];
    NSColor *corner = [rep colorAtX:10 y:10];
    XCTAssertNotNil(center);
    XCTAssertNotNil(corner);
    CGFloat cr = 0, cg = 0, cb = 0, ca = 0;
    CGFloat kr = 0, kg = 0, kb = 0, ka = 0;
    [center getRed:&cr green:&cg blue:&cb alpha:&ca];
    [corner getRed:&kr green:&kg blue:&kb alpha:&ka];
    XCTAssertGreaterThan(ca, 0.0);
    // The faceplate and globe must not be a uniform flat fill.
    XCTAssertTrue(fabs(cr - kr) + fabs(cg - kg) + fabs(cb - kb) > 0.01);
}

- (void)testInstrumentRendersInLandingMode {
    OMSimulationEngine *engine = [[OMSimulationEngine alloc] initWithMission:[OMMission vostok1Preset]];
    [engine update];
    [engine setLandingMode:YES];
    [engine update];
    OMGlobusInstrumentView *view = [[OMGlobusInstrumentView alloc] initWithEngine:engine];
    view.frame = NSMakeRect(0, 0, 1080, 720);
    NSBitmapImageRep *rep = [view bitmapImageRepForCachingDisplayInRect:view.bounds];
    XCTAssertNotNil(rep);
    [view cacheDisplayInRect:view.bounds toBitmapImageRep:rep];
    XCTAssertGreaterThan(rep.pixelsWide, 0);
}

#pragma mark - Engine landing mode

- (void)testLandingModeOrientationPutsLandingPointUnderCrosshair {
    OMSimulationEngine *engine = [[OMSimulationEngine alloc] initWithMission:[OMMission vostok1Preset]];
    [engine update];
    [engine setLandingMode:YES];
    [engine update];

    OMGlobusModel *gm = engine.globusModel;
    XCTAssertTrue(gm.landingMode);
    XCTAssertEqualWithAccuracy(gm.displayLatitudeDeg, gm.landingLatitudeDeg, 1e-9);
    XCTAssertEqualWithAccuracy(gm.displayLongitudeDeg, gm.landingLongitudeDeg, 1e-9);

    OMVec3 land = OMDirectionForLatLonDeg(gm.landingLatitudeDeg, gm.landingLongitudeDeg);
    double z = gm.orientationRow2.x * land.x + gm.orientationRow2.y * land.y + gm.orientationRow2.z * land.z;
    XCTAssertEqualWithAccuracy(z, 1.0, 1e-9, @"landing point must be under the fixed crosshair");

    [engine setLandingMode:NO];
    [engine update];
    XCTAssertFalse(gm.landingMode);
    OMVec3 sub = OMDirectionForLatLonDeg(gm.displayLatitudeDeg, gm.displayLongitudeDeg);
    double z2 = gm.orientationRow2.x * sub.x + gm.orientationRow2.y * sub.y + gm.orientationRow2.z * sub.z;
    XCTAssertEqualWithAccuracy(z2, 1.0, 1e-9, @"subpoint must return to the crosshair");
}

#pragma mark - Procedural realism textures

- (void)testRealismTextureGenerators {
    CGImageRef day = [OMMapTextureFactory dayTextureImage];
    XCTAssertTrue(day != NULL);
    if (!day) return;

    CGImageRef lights = [OMMapTextureFactory nightLightsFromDayTexture:day];
    CGImageRef ocean = [OMMapTextureFactory oceanSpecularMaskFromDayTexture:day];
    CGImageRef clouds = [OMMapTextureFactory cloudTexture];
    CGImageRef env = [OMMapTextureFactory studioEnvironmentImage];
    CGImageRef brushed = [OMMapTextureFactory brushedMetalTexture];
    XCTAssertTrue(lights != NULL);
    XCTAssertTrue(ocean != NULL);
    XCTAssertTrue(clouds != NULL);
    XCTAssertTrue(env != NULL);
    XCTAssertTrue(brushed != NULL);
    XCTAssertEqual(CGImageGetWidth(lights), 1024);
    XCTAssertEqual(CGImageGetHeight(lights), 512);
    XCTAssertEqual(CGImageGetWidth(clouds), 1024);
    XCTAssertEqual(CGImageGetHeight(clouds), 512);
    XCTAssertEqual(CGImageGetWidth(brushed), 512);

    NSInteger w = 0, h = 0;
    uint8_t *lightPx = [OMMapTextureFactory rgbaBufferForImage:lights width:&w height:&h];
    XCTAssertTrue(lightPx != NULL);
    long litCount = 0;
    if (lightPx) {
        for (NSInteger i = 0; i < w * h; i++) {
            if (lightPx[i * 4] > 8) litCount++;
        }
        XCTAssertGreaterThan(litCount, 100, @"city lights must not be empty");
        free(lightPx);
    }

    uint8_t *cloudPx = [OMMapTextureFactory rgbaBufferForImage:clouds width:&w height:&h];
    XCTAssertTrue(cloudPx != NULL);
    if (cloudPx) {
        uint8_t minA = 255, maxA = 0;
        for (NSInteger i = 0; i < w * h; i++) {
            uint8_t a = cloudPx[i * 4 + 3];
            if (a < minA) minA = a;
            if (a > maxA) maxA = a;
        }
        XCTAssertLessThan(minA, 80);
        XCTAssertGreaterThan(maxA, 150);
        free(cloudPx);
    }

    uint8_t *oceanPx = [OMMapTextureFactory rgbaBufferForImage:ocean width:&w height:&h];
    XCTAssertTrue(oceanPx != NULL);
    if (oceanPx) {
        long oceanCount = 0, landCount = 0;
        for (NSInteger i = 0; i < w * h; i++) {
            if (oceanPx[i * 4] > 200) oceanCount++;
            else if (oceanPx[i * 4] < 60) landCount++;
        }
        XCTAssertGreaterThan(oceanCount, 1000);
        XCTAssertGreaterThan(landCount, 1000);
        free(oceanPx);
    }

    uint8_t *envPx = [OMMapTextureFactory rgbaBufferForImage:env width:&w height:&h];
    XCTAssertTrue(envPx != NULL);
    if (envPx) {
        long bright = 0;
        for (NSInteger i = 0; i < w * h; i++) {
            if (envPx[i * 4] > 80 || envPx[i * 4 + 1] > 80) bright++;
        }
        XCTAssertGreaterThan(bright, 100);
        free(envPx);
    }

    CGImageRelease(lights);
    CGImageRelease(ocean);
    CGImageRelease(clouds);
    CGImageRelease(env);
    CGImageRelease(brushed);
    CGImageRelease(day);
}

- (void)testBundledEarthMapsAreAvailable {
    CGImageRef night = [OMMapTextureFactory nightTextureImage];
    CGImageRef clouds = [OMMapTextureFactory cloudTextureImage];
    CGImageRef normal = [OMMapTextureFactory normalTextureImage];
    CGImageRef specular = [OMMapTextureFactory specularTextureImage];

    XCTAssertTrue(night != NULL, "NASA night-lights map must be bundled");
    XCTAssertTrue(clouds != NULL, "NASA cloud map must be bundled");
    XCTAssertTrue(normal != NULL, "Earth normal map must be bundled");
    XCTAssertTrue(specular != NULL, "Earth specular map must be bundled");
    if (night) {
        XCTAssertEqual(CGImageGetWidth(night), 2048);
        XCTAssertEqual(CGImageGetHeight(night), 1024);
        CGImageRelease(night);
    }
    if (clouds) {
        XCTAssertEqual(CGImageGetWidth(clouds), 1024);
        CGImageRelease(clouds);
    }
    if (normal) {
        XCTAssertEqual(CGImageGetWidth(normal), 2048);
        CGImageRelease(normal);
    }
    if (specular) {
        XCTAssertEqual(CGImageGetWidth(specular), 2048);
        CGImageRelease(specular);
    }
}

#pragma mark - Scene factory details

- (void)testSceneFactoryDetailHelpers {
    SCNNode *text = [OMSceneFactory textNodeWithString:@"ГЛОБУС" size:0.2 color:[NSColor whiteColor]];
    XCTAssertNotNil(text.geometry);
    XCTAssertTrue([text.geometry isKindOfClass:[SCNText class]]);

    SCNNode *knob = [OMSceneFactory knurledKnobWithRadius:0.16 height:0.08
                                                    color:[NSColor grayColor]];
    XCTAssertEqualObjects(knob.name, @"knob");
    XCTAssertNotNil(OMFindNodeNamed(knob, @"pointer"));
    XCTAssertGreaterThan(OMFindNodeNamed(knob, @"knurls").childNodes.count, 20);

    SCNNode *screw = [OMSceneFactory screwNodeWithRadius:0.04];
    XCTAssertEqualObjects(screw.name, @"screw");
    XCTAssertGreaterThan(screw.childNodes.count, 0);

    SCNNode *glow = [OMSceneFactory sunGlowNodeWithRadius:2.0];
    XCTAssertEqualObjects(glow.name, @"sunGlow");
    XCTAssertNotNil(glow.geometry);
    XCTAssertGreaterThan(glow.constraints.count, 0);
}

- (void)testVostokModelDetails {
    SCNNode *vostok = [OMSceneFactory vostokNodeWithVisualScale:1.0];
    XCTAssertEqualObjects(vostok.name, @"vostok");
    for (NSString *name in @[@"descentModule", @"heatShield", @"vzorSight",
                             @"ejectionHatch", @"instrumentModule", @"moduleRibs",
                             @"radiators", @"separationRing", @"umbilicals",
                             @"nozzle", @"antennae", @"rcs", @"straps",
                             @"flame", @"flameCore"]) {
        XCTAssertNotNil(OMFindNodeNamed(vostok, name), @"missing Vostok part %@", name);
    }
    SCNNode *flame = OMFindNodeNamed(vostok, @"flame");
    XCTAssertTrue(flame.hidden);
    SCNNode *antennae = OMFindNodeNamed(vostok, @"antennae");
    XCTAssertEqual(antennae.childNodes.count, 8);   // 4 rods + 4 tip beads

    // The instrument module is a double cone, not a plain cylinder.
    SCNNode *module = OMFindNodeNamed(vostok, @"instrumentModule");
    NSInteger coneCount = 0;
    for (SCNNode *child in module.childNodes) {
        if ([child.geometry isKindOfClass:[SCNCone class]]) coneCount++;
    }
    XCTAssertGreaterThanOrEqual(coneCount, 2);
}

#pragma mark - Full UI control coverage

static void OMActivateControl(NSControl *control) {
    if (!control.target || !control.action) return;
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
    [control.target performSelector:control.action withObject:control];
#pragma clang diagnostic pop
}

// Every visible control must have a live target and action. This is the
// inventory test: a new button or slider that is not wired is a failure.
- (void)testEveryVisibleControlIsWired {
    OMWindowController *wc = [[OMWindowController alloc] init];
    [wc.engine stop];
    NSView *root = wc.window.contentView;

    NSDictionary<NSString *, NSString *> *wiring = @{
        @"mainTabs": @"tabChanged:",
        @"languageControl": @"languageChanged:",
        @"configurationToggle": @"toggleConfigurationPanel:",
        @"configurationClose": @"hideConfigurationPanel:",
        @"globus3DPipToggle": @"toggleGlobus3DPip:",
        @"globus3DPipSizeToggle": @"toggleGlobus3DPipSize:",
        @"globus3DPipClose": @"hideGlobus3DPip:",
        @"playButton": @"togglePlay:",
        @"speedPopup": @"speedChanged:",
        @"timeScrubber": @"scrubbed:",
        @"autotravelButton": @"toggleAutoTour:",
        @"instrumentResetView": @"resetGlobeZoom:",
    };
    for (NSString *identifier in wiring) {
        NSControl *control = (NSControl *)OMFindViewWithIdentifier(root, identifier);
        XCTAssertTrue([control isKindOfClass:[NSControl class]], @"missing %@", identifier);
        XCTAssertNotNil(control.target, @"%@ has no target", identifier);
        XCTAssertEqual(control.action, NSSelectorFromString(wiring[identifier]),
                       @"%@ action changed", identifier);
    }
    NSButton *reset3D = (NSButton *)OMFindViewWithIdentifier(root, @"resetCameraButton");
    XCTAssertNotNil(reset3D.target, @"3D inset reset has no target");
    XCTAssertEqual(reset3D.action, NSSelectorFromString(@"resetCamera"));

    // Non-actionable chrome still has to be present for the layout tests.
    for (NSString *identifier in @[@"windowTitle", @"clockLabel", @"eventLabel",
                                   @"playbackBar", @"contentContainer",
                                   @"configurationPanel", @"globus3DPip"]) {
        XCTAssertNotNil(OMFindViewWithIdentifier(root, identifier), @"missing %@", identifier);
    }

    [wc setConfigurationPanelVisible:YES animated:NO];
    OMSettingsViewController *settings = [wc valueForKey:@"settings"];
    XCTAssertTrue([settings isKindOfClass:[OMSettingsViewController class]]);
    NSDictionary<NSString *, NSString *> *settingsWiring = @{
        @"settings.save": @"saveConfig:",
        @"settings.load": @"loadConfig:",
        @"settings.delete": @"deleteConfig:",
        @"settings.reset": @"resetConfig:",
    };
    for (NSString *identifier in settingsWiring) {
        NSButton *button = (NSButton *)OMFindViewWithIdentifier(root, identifier);
        XCTAssertTrue([button isKindOfClass:[NSButton class]], @"missing %@", identifier);
        XCTAssertEqual(button.target, settings, @"%@ does not reach the inspector", identifier);
        XCTAssertEqual(button.action, NSSelectorFromString(settingsWiring[identifier]));
    }

    [wc selectTab:1];
    NSDictionary<NSString *, NSString *> *earthWiring = @{
        @"earthCameraMode": @"cameraModeChanged:",
        @"earth3DCenterView": @"centerView:",
    };
    for (NSString *identifier in earthWiring) {
        NSControl *control = (NSControl *)OMFindViewWithIdentifier(root, identifier);
        XCTAssertTrue([control isKindOfClass:[NSControl class]], @"missing %@", identifier);
        XCTAssertNotNil(control.target, @"%@ has no target", identifier);
        XCTAssertEqual(control.action, NSSelectorFromString(earthWiring[identifier]));
    }

    [wc selectTab:2];
    NSDictionary<NSString *, NSString *> *missionWiring = @{
        @"missions.load": @"loadRoute:",
        @"missions.saveAs": @"saveRoute:",
        @"missions.import": @"importRoute:",
        @"missions.export": @"exportRoute:",
        @"missions.delete": @"deleteRoute:",
    };
    for (NSString *identifier in missionWiring) {
        NSButton *button = (NSButton *)OMFindViewWithIdentifier(root, identifier);
        XCTAssertTrue([button isKindOfClass:[NSButton class]], @"missing %@", identifier);
        XCTAssertEqual(button.target, wc.currentChild, @"%@ does not reach Missions", identifier);
        XCTAssertEqual(button.action, NSSelectorFromString(missionWiring[identifier]));
    }
    [wc close];
}

- (void)testToolbarControlsChangeLiveState {
    OMWindowController *wc = [[OMWindowController alloc] init];
    [wc.engine stop];
    NSView *root = wc.window.contentView;

    NSButton *play = (NSButton *)OMFindViewWithIdentifier(root, @"playButton");
    [play performClick:nil];
    XCTAssertTrue(wc.engine.clock.playing, @"Play starts the clock");
    [play performClick:nil];
    XCTAssertFalse(wc.engine.clock.playing, @"Play again pauses the clock");

    NSPopUpButton *speed = (NSPopUpButton *)OMFindViewWithIdentifier(root, @"speedPopup");
    [speed selectItemAtIndex:2];
    OMActivateControl(speed);
    XCTAssertEqualWithAccuracy(wc.engine.clock.speed, 100.0, 1e-9, @"60× is 100× real time");

    NSSlider *scrubber = (NSSlider *)OMFindViewWithIdentifier(root, @"timeScrubber");
    double met = wc.engine.mission.durationSeconds * 0.25;
    scrubber.doubleValue = met;
    OMActivateControl(scrubber);
    XCTAssertEqualWithAccuracy(wc.engine.clock.timeIntervalSince1970,
                               wc.engine.mission.startDateIntervalSince1970 + met, 1.0,
                               @"scrubber moves MET");

    NSButton *config = (NSButton *)OMFindViewWithIdentifier(root, @"configurationToggle");
    [config performClick:nil];
    XCTAssertTrue(wc.configurationPanelVisible);
    [config performClick:nil];
    XCTAssertFalse(wc.configurationPanelVisible);

    NSButton *pip = (NSButton *)OMFindViewWithIdentifier(root, @"globus3DPipToggle");
    [pip performClick:nil];
    XCTAssertFalse(wc.globus3DPipVisible);
    [pip performClick:nil];
    XCTAssertTrue(wc.globus3DPipVisible);

    NSButton *tour = (NSButton *)OMFindViewWithIdentifier(root, @"autotravelButton");
    [tour performClick:nil];
    XCTAssertTrue(wc.autoTourActive, @"Gagarin route starts the guided flight");
    [wc stopAutoTour];
    XCTAssertFalse(wc.autoTourActive);

    NSSegmentedControl *tabs = (NSSegmentedControl *)OMFindViewWithIdentifier(root, @"mainTabs");
    [tabs setSelectedSegment:1];
    OMActivateControl(tabs);
    XCTAssertTrue([wc.currentChild isKindOfClass:[OMEarthSceneController class]]);
    [tabs setSelectedSegment:2];
    OMActivateControl(tabs);
    XCTAssertTrue([wc.currentChild isKindOfClass:[OMMissionsViewController class]]);
    [tabs setSelectedSegment:0];
    OMActivateControl(tabs);
    XCTAssertTrue([wc.currentChild isKindOfClass:[NSViewController class]]);

    NSSegmentedControl *language = (NSSegmentedControl *)OMFindViewWithIdentifier(root, @"languageControl");
    [language setSelectedSegment:1];
    OMActivateControl(language);
    XCTAssertEqual(OMLocalization.shared.language, OMLanguageRussian);
    [language setSelectedSegment:0];
    OMActivateControl(language);
    XCTAssertEqual(OMLocalization.shared.language, OMLanguageEnglish);
    [wc close];
}

- (void)testInsetAndCameraControlsChangeLiveState {
    OMWindowController *wc = [[OMWindowController alloc] init];
    [wc.engine stop];
    NSView *root = wc.window.contentView;

    OMGlobusInstrumentView *instrument = [wc valueForKey:@"globus2D"];
    [instrument applyGlobeZoomScrollDelta:100.0];
    XCTAssertGreaterThan(instrument.globeZoomScale, 1.0);
    NSButton *reset2D = (NSButton *)OMFindViewWithIdentifier(root, @"instrumentResetView");
    [reset2D performClick:nil];
    XCTAssertEqualWithAccuracy(instrument.globeZoomScale, 1.0, 1e-9);
    XCTAssertTrue(NSEqualPoints(instrument.globeCenterOffset, NSZeroPoint));

    OMGlobusSceneController *globus3D = [wc valueForKey:@"globus3D"];
    [globus3D applyPointerOrbitDelta:CGPointMake(120.0, 40.0)];
    NSButton *reset3D = (NSButton *)OMFindViewWithIdentifier(root, @"resetCameraButton");
    [reset3D performClick:nil];
    SCNNode *camera = OMFindNodeNamed(globus3D.sceneView.scene.rootNode, @"camera");
    simd_float3 offset = camera.simdTransform.columns[3].xyz - simd_make_float3(0.14f, 0.18f, 0.55f);
    XCTAssertEqualWithAccuracy(simd_length(offset), 4.2f, 1e-3,
                               @"3D reset restores the near-front framing");

    NSLayoutConstraint *width = [wc valueForKey:@"globus3DPipWidth"];
    NSButton *size = (NSButton *)OMFindViewWithIdentifier(root, @"globus3DPipSizeToggle");
    [size performClick:nil];
    XCTAssertGreaterThan(width.constant, 440.0, @"expand grows the inset");
    [size performClick:nil];
    XCTAssertEqualWithAccuracy(width.constant, 440.0, 1.0, @"collapse restores the inset");

    NSButton *closeInset = (NSButton *)OMFindViewWithIdentifier(root, @"globus3DPipClose");
    [closeInset performClick:nil];
    XCTAssertFalse(wc.globus3DPipVisible);
    NSButton *pip = (NSButton *)OMFindViewWithIdentifier(root, @"globus3DPipToggle");
    [pip performClick:nil];
    XCTAssertTrue(wc.globus3DPipVisible, @"toolbar toggle restores a closed inset");

    [wc selectTab:1];
    OMEarthSceneController *earth = (OMEarthSceneController *)wc.currentChild;
    [earth applyZoomScrollDelta:100.0];
    XCTAssertGreaterThan(earth.zoomScale, 1.0);
    NSButton *resetEarth = (NSButton *)OMFindViewWithIdentifier(root, @"earth3DCenterView");
    [resetEarth performClick:nil];
    XCTAssertEqualWithAccuracy(earth.zoomScale, 1.0, 1e-3,
                               @"Reset view restores the active Earth camera");
    [wc close];
}

- (void)testConfigurationControlsUpdateBothGlobesLive {
    OMWindowController *wc = [[OMWindowController alloc] init];
    [wc.engine stop];
    [wc setConfigurationPanelVisible:YES animated:NO];
    NSView *root = wc.window.contentView;
    OMSettingsViewController *settings = [wc valueForKey:@"settings"];

    NSArray<NSString *> *controlIDs = @[@"settings.inclination.slider", @"settings.period.slider",
                                        @"settings.correction.slider", @"settings.lambda.slider",
                                        @"settings.landingAngle.slider", @"settings.terminator.popup",
                                        @"settings.map.popup", @"settings.graticule.check",
                                        @"settings.shading.check", @"settings.stepping.check",
                                        @"settings.match3D.check"];
    for (NSString *identifier in controlIDs) {
        NSControl *control = (NSControl *)OMFindViewWithIdentifier(root, identifier);
        XCTAssertTrue([control isKindOfClass:[NSControl class]], @"missing %@", identifier);
        XCTAssertEqual(control.target, settings, @"%@ is not live", identifier);
        XCTAssertEqual(control.action, NSSelectorFromString(@"changed:"));
    }

    NSSlider *inclination = (NSSlider *)OMFindViewWithIdentifier(root, @"settings.inclination.slider");
    inclination.doubleValue = 51.8;
    OMActivateControl(inclination);
    XCTAssertEqualWithAccuracy(wc.engine.globusModel.configuration.inclinationDeg, 51.8, 1e-9);
    NSSlider *correction = (NSSlider *)OMFindViewWithIdentifier(root, @"settings.correction.slider");
    correction.doubleValue = 2.5;
    OMActivateControl(correction);
    XCTAssertEqualWithAccuracy(wc.engine.globusModel.configuration.periodCorrectionMinutes, 2.5, 1e-9);
    NSSlider *lambda = (NSSlider *)OMFindViewWithIdentifier(root, @"settings.lambda.slider");
    lambda.doubleValue = -41.0;
    OMActivateControl(lambda);
    XCTAssertEqualWithAccuracy(wc.engine.globusModel.configuration.lambda0Deg, -41.0, 1e-9);
    NSSlider *landing = (NSSlider *)OMFindViewWithIdentifier(root, @"settings.landingAngle.slider");
    landing.doubleValue = 150.0;
    OMActivateControl(landing);
    XCTAssertEqualWithAccuracy(wc.engine.globusModel.configuration.landingAngleDeg, 150.0, 1e-9);

    NSPopUpButton *terminator = (NSPopUpButton *)OMFindViewWithIdentifier(root, @"settings.terminator.popup");
    [terminator selectItemAtIndex:2];
    OMActivateControl(terminator);
    XCTAssertEqual(wc.engine.globusModel.configuration.terminatorMode, OMTerminatorModeFixed);
    NSPopUpButton *map = (NSPopUpButton *)OMFindViewWithIdentifier(root, @"settings.map.popup");
    [map selectItemAtIndex:1];
    OMActivateControl(map);
    XCTAssertEqual(wc.engine.globusModel.configuration.mapStyle, OMMapStyleModern);

    NSButton *graticule = (NSButton *)OMFindViewWithIdentifier(root, @"settings.graticule.check");
    graticule.state = NSControlStateValueOff;
    OMActivateControl(graticule);
    XCTAssertFalse(wc.engine.globusModel.configuration.showGraticule);
    NSButton *shading = (NSButton *)OMFindViewWithIdentifier(root, @"settings.shading.check");
    shading.state = NSControlStateValueOff;
    OMActivateControl(shading);
    XCTAssertFalse(wc.engine.globusModel.configuration.dayNightShading);
    NSButton *stepping = (NSButton *)OMFindViewWithIdentifier(root, @"settings.stepping.check");
    stepping.state = NSControlStateValueOn;
    OMActivateControl(stepping);
    XCTAssertTrue(wc.engine.globusModel.configuration.solenoidStepping);
    NSButton *match3D = (NSButton *)OMFindViewWithIdentifier(root, @"settings.match3D.check");
    XCTAssertEqual(match3D.state, NSControlStateValueOn, @"matched view defaults on");
    match3D.state = NSControlStateValueOff;
    OMActivateControl(match3D);
    XCTAssertFalse(wc.engine.globusModel.configuration.match3DGlobusView,
                   @"the checkbox turns off the matched 2D view");
    match3D.state = NSControlStateValueOn;
    OMActivateControl(match3D);
    XCTAssertTrue(wc.engine.globusModel.configuration.match3DGlobusView,
                  @"the checkbox restores the matched 2D view");

    // A display-only change must invalidate the throttled 2D faceplate and
    // rebuild its texture, not wait for the next orbital-angle change.
    OMGlobusInstrumentView *instrument = [wc valueForKey:@"globus2D"];
    instrument.needsDisplay = NO;
    wc.engine.globusModel.configuration.showGraticule = YES;
    [wc.engine update];
    XCTAssertTrue(instrument.needsDisplay, @"graticule change redraws the 2D globe");
    [instrument ensureTextures];
    XCTAssertTrue([[instrument valueForKey:@"loadedGraticule"] boolValue],
                  @"the 2D texture cache tracks the graticule checkbox");

    [instrument rebuildGlobeIfNeeded];
    NSUInteger generation = instrument.globeImageGeneration;
    wc.engine.globusModel.configuration.showGraticule = NO;
    [wc.engine update];
    [instrument ensureTextures];
    [instrument rebuildGlobeIfNeeded];
    XCTAssertGreaterThan(instrument.globeImageGeneration, generation,
                         @"the 2D globe bitmap is rebuilt when its texture changes");

    generation = instrument.globeImageGeneration;
    wc.engine.globusModel.configuration.inclinationDeg += 0.25;
    [wc.engine update];
    [instrument rebuildGlobeIfNeeded];
    XCTAssertGreaterThan(instrument.globeImageGeneration, generation,
                         @"the 2D globe bitmap is rebuilt when the axis tilts");

    generation = instrument.globeImageGeneration;
    wc.engine.globusModel.configuration.match3DGlobusView = NO;
    [wc.engine update];
    XCTAssertTrue(instrument.needsDisplay, @"the matched-view toggle redraws the 2D globe");
    [instrument rebuildGlobeIfNeeded];
    XCTAssertGreaterThan(instrument.globeImageGeneration, generation,
                         @"the 2D globe bitmap is rebuilt when map orientation changes");
    wc.engine.globusModel.configuration.match3DGlobusView = YES;
    [wc.engine update];
    [instrument rebuildGlobeIfNeeded];

    // The 3D inset used to bake the grid into its texture once at load time.
    // Establish the YES texture first so the assertion measures a real change.
    OMGlobusSceneController *globus3D = [wc valueForKey:@"globus3D"];
    SCNNode *globe = OMFindNodeNamed(globus3D.sceneView.scene.rootNode, @"globe");
    wc.engine.globusModel.configuration.showGraticule = YES;
    [wc.engine update];
    [globus3D stepSceneAtTime:0.0];
    id before = globe.geometry.materials.firstObject.diffuse.contents;
    wc.engine.globusModel.configuration.showGraticule = NO;
    [wc.engine update];
    [globus3D stepSceneAtTime:0.0];
    id after = globe.geometry.materials.firstObject.diffuse.contents;
    XCTAssertTrue(before != after, @"the 3D inset texture follows the graticule checkbox");

    NSButton *delete = (NSButton *)OMFindViewWithIdentifier(root, @"settings.delete");
    XCTAssertEqual(delete.action, NSSelectorFromString(@"deleteConfig:"));
    NSString *name = [NSString stringWithFormat:@"UI Delete config %.0f",
                      [NSDate date].timeIntervalSince1970 * 1000.0];
    NSError *error = nil;
    XCTAssertTrue([settings saveConfigurationNamed:name error:&error], @"%@", error);
    XCTAssertNotNil([OMConfigStore configurationNamed:name]);
    XCTAssertTrue([settings deleteConfigurationNamed:name error:&error], @"%@", error);
    XCTAssertNil([OMConfigStore configurationNamed:name],
                 @"the Delete button helper removes the Load row");
    [wc close];
}

// The Earth ground track is the same printed route as the 2D faceplate and
// the 3D inset: one 30-second sample per vertex, drawn on the globe surface.
// It must not follow the flown altitude, which previously lifted the line off
// the map and let the far hemisphere peek past the limb.
- (void)testEarthGroundTrackMatchesGlobusRoutesAtSurface {
    OMSimulationEngine *engine = [[OMSimulationEngine alloc] initWithMission:[OMMission vostok1Preset]];
    [engine update];
    OMRouteTrack *track = engine.routeTrack;
    XCTAssertNotNil(track);
    double maxAltitudeKm = 0.0;
    for (OMRouteWaypoint *waypoint in track.waypoints) {
        maxAltitudeKm = MAX(maxAltitudeKm, waypoint.altitudeKm);
    }
    XCTAssertGreaterThan(maxAltitudeKm, 100.0, @"Vostok 1 climbed well above the surface");

    OMEarthSceneController *earth = [[OMEarthSceneController alloc] initWithEngine:engine];
    XCTAssertNotNil(earth.view);
    SCNNode *earthRoute = OMFindNodeNamed(earth.sceneView.scene.rootNode, @"groundTrack");
    XCTAssertNotNil(earthRoute);
    SCNGeometrySource *earthPositions = OMGeometrySource(earthRoute.geometry,
                                                         SCNGeometrySourceSemanticVertex);
    XCTAssertNotNil(earthPositions);

    OMGlobusSceneController *inset = [[OMGlobusSceneController alloc] initWithEngine:engine];
    XCTAssertNotNil(inset.view);
    SCNNode *insetRoute = OMFindNodeNamed(inset.sceneView.scene.rootNode, @"routeTrack");
    XCTAssertNotNil(insetRoute);
    SCNGeometrySource *insetPositions = OMGeometrySource(insetRoute.geometry,
                                                         SCNGeometrySourceSemanticVertex);
    XCTAssertNotNil(insetPositions);

    NSArray<NSValue *> *samples = [track pointsFromMET:track.startMET
                                                 toMET:track.endMET
                                           stepSeconds:30.0];
    XCTAssertGreaterThan(samples.count, 0);
    XCTAssertEqual(earthPositions.vectorCount, samples.count,
                   @"the Earth track consumes every shared route sample");
    XCTAssertEqual(insetPositions.vectorCount, samples.count,
                   @"the inset consumes every shared route sample");

    const vector_float3 *earthVertices = (const vector_float3 *)earthPositions.data.bytes;
    const vector_float3 *insetVertices = (const vector_float3 *)insetPositions.data.bytes;
    double surfaceRadius = OMEarthRadiusKm / OMSceneKmPerUnit * OMRouteSurfaceLift;
    double minEarthRadius = INFINITY, maxEarthRadius = 0.0;
    for (NSUInteger i = 0; i < samples.count; i++) {
        OMRoutePoint sample;
        [samples[i] getValue:&sample];
        OMVec3 direction = OMDirectionForLatLonDeg(sample.latitudeDeg, sample.longitudeDeg);

        vector_float3 e = earthVertices[i];
        double earthRadius = sqrt((double)e.x * e.x + (double)e.y * e.y + (double)e.z * e.z);
        minEarthRadius = MIN(minEarthRadius, earthRadius);
        maxEarthRadius = MAX(maxEarthRadius, earthRadius);
        XCTAssertEqualWithAccuracy(earthRadius, surfaceRadius, 1e-4,
                                   @"Earth sample %lu stays on the surface at %.0f km altitude",
                                   (unsigned long)i, sample.altitudeKm);
        XCTAssertEqualWithAccuracy(e.x / earthRadius, direction.x, 1e-4,
                                   @"Earth sample %lu X matches the Globus route", (unsigned long)i);
        XCTAssertEqualWithAccuracy(e.y / earthRadius, direction.y, 1e-4,
                                   @"Earth sample %lu Y matches the Globus route", (unsigned long)i);
        XCTAssertEqualWithAccuracy(e.z / earthRadius, direction.z, 1e-4,
                                   @"Earth sample %lu Z matches the Globus route", (unsigned long)i);

        vector_float3 g = insetVertices[i];
        double insetRadius = sqrt((double)g.x * g.x + (double)g.y * g.y + (double)g.z * g.z);
        XCTAssertGreaterThan(insetRadius, 0.0);
        XCTAssertEqualWithAccuracy(g.x / insetRadius, direction.x, 1e-4,
                                   @"inset sample %lu X matches the Earth route", (unsigned long)i);
        XCTAssertEqualWithAccuracy(g.y / insetRadius, direction.y, 1e-4,
                                   @"inset sample %lu Y matches the Earth route", (unsigned long)i);
        XCTAssertEqualWithAccuracy(g.z / insetRadius, direction.z, 1e-4,
                                   @"inset sample %lu Z matches the Earth route", (unsigned long)i);
    }
    XCTAssertEqualWithAccuracy(minEarthRadius, maxEarthRadius, 1e-4,
                               @"the Earth route radius never follows the flown altitude");
}

- (void)test3DGlobusRouteMatches2DFaceplateInNearFrontView {
    OMSimulationEngine *engine = [[OMSimulationEngine alloc] initWithMission:[OMMission vostok1Preset]];
    [engine update];
    OMGlobusSceneController *controller = [[OMGlobusSceneController alloc] initWithEngine:engine];
    XCTAssertNotNil(controller.view);

    SCNNode *camera = OMFindNodeNamed(controller.sceneView.scene.rootNode, @"camera");
    simd_float3 offset = camera.simdTransform.columns[3].xyz - simd_make_float3(0.14f, 0.18f, 0.55f);
    XCTAssertTrue(camera.camera.usesOrthographicProjection,
                  @"the 3D route uses the 2D faceplate's orthographic projection");
    XCTAssertEqualWithAccuracy(offset.x, 0.0f, 1e-6,
                               @"the front camera is aligned with the 2D crosshair");
    XCTAssertEqualWithAccuracy(offset.y, 0.0f, 1e-6,
                               @"the front camera is aligned with the 2D crosshair");
    XCTAssertGreaterThan(offset.z, 3.5f, @"the camera stays in front of the globe");

    SCNNode *globe = OMFindNodeNamed(controller.sceneView.scene.rootNode, @"globe");
    SCNNode *route = OMFindNodeNamed(globe, @"routeTrack");
    SCNGeometrySource *positions = OMGeometrySource(route.geometry, SCNGeometrySourceSemanticVertex);
    OMRouteTrack *track = engine.routeTrack;
    NSArray<NSValue *> *samples = [track pointsFromMET:track.startMET
                                               toMET:track.endMET
                                         stepSeconds:30.0];
    XCTAssertEqual((NSInteger)positions.vectorCount, (NSInteger)samples.count);
    const vector_float3 *vertices = (const vector_float3 *)positions.data.bytes;
    for (NSUInteger i = 0; i < samples.count && i < positions.vectorCount; i++) {
        OMRoutePoint sample;
        [samples[i] getValue:&sample];
        OMVec3 faceplate = OMDirectionForLatLonDeg(sample.latitudeDeg, sample.longitudeDeg);
        vector_float3 v = vertices[i];
        float norm = sqrtf(v.x * v.x + v.y * v.y + v.z * v.z);
        XCTAssertEqualWithAccuracy(v.x / norm, faceplate.x, 1e-4,
                                   @"3D vertex %lu X equals the 2D faceplate sample", (unsigned long)i);
        XCTAssertEqualWithAccuracy(v.y / norm, faceplate.y, 1e-4,
                                   @"3D vertex %lu Y equals the 2D faceplate sample", (unsigned long)i);
        XCTAssertEqualWithAccuracy(v.z / norm, faceplate.z, 1e-4,
                                   @"3D vertex %lu Z equals the 2D faceplate sample", (unsigned long)i);
    }
}

- (void)testSamplePolarSpiralRouteLoadsIntoBothGlobes {
    NSBundle *bundle = [NSBundle mainBundle];
    NSURL *url = [bundle URLForResource:@"South-Pole-to-North-Pole-2-Turns"
                          withExtension:@"globusroute"];
    XCTAssertNotNil(url, @"the bundled sample route is on disk");

    NSError *error = nil;
    OMMission *route = url ? [OMRouteStore routeFromURL:url error:&error] : nil;
    XCTAssertNotNil(route, @"sample route loads through the import path: %@", error);
    if (!route) return;

    XCTAssertEqualObjects(route.name, @"Sample - South to North (two turns)");
    XCTAssertNotNil(route.elements, @"the Load action requires orbital elements");
    XCTAssertEqual(route.groundTrackWaypoints.count, 361);
    OMRouteWaypoint *start = route.groundTrackWaypoints.firstObject;
    OMRouteWaypoint *end = route.groundTrackWaypoints.lastObject;
    XCTAssertEqualWithAccuracy(start.latitudeDeg, -90.0, 1e-6, @"starts at the South Pole");
    XCTAssertEqualWithAccuracy(end.latitudeDeg, 90.0, 1e-6, @"ends at the North Pole");
    XCTAssertEqualWithAccuracy(end.unwrappedLongitudeDeg - start.unwrappedLongitudeDeg,
                               720.0, 1e-6, @"two full turns around Earth");

    OMSimulationEngine *engine = [[OMSimulationEngine alloc] initWithMission:[OMMission vostok1Preset]];
    [engine update];

    // Build both views against Vostok 1 first, then load the sample into the
    // live engine. The already-open 2D and 3D globes must switch to it.
    OMGlobusInstrumentView *instrument = [[OMGlobusInstrumentView alloc] initWithEngine:engine];
    instrument.frame = NSMakeRect(0, 0, 1080, 720);
    OMGlobusSceneController *inset = [[OMGlobusSceneController alloc] initWithEngine:engine];
    XCTAssertNotNil(inset.view);

    [engine loadMission:route];
    engine.clock.live = NO;
    engine.clock.playing = NO;
    engine.clock.timeIntervalSince1970 = route.startDateIntervalSince1970;
    [engine update];
    [inset stepSceneAtTime:0.0];

    XCTAssertEqual(engine.routeTrack.waypoints.count, 361);
    XCTAssertEqualObjects(engine.mission.name, route.name);
    XCTAssertEqualWithAccuracy(engine.globusModel.displayLatitudeDeg, -90.0, 1e-6);
    double midLat = 0.0, midLon = 0.0, midUnwrapped = 0.0;
    [engine.routeTrack subpointAtMET:5400.0
                         latitudeDeg:&midLat
                         longitudeDeg:&midLon
               unwrappedLongitudeDeg:&midUnwrapped
                         altitudeKm:NULL];
    XCTAssertEqualWithAccuracy(midLat, 0.0, 1e-6, @"equator at the halfway point");
    XCTAssertEqualWithAccuracy(midLon, 0.0, 1e-6);
    XCTAssertEqualWithAccuracy(midUnwrapped, 360.0, 1e-6, @"one full turn at the equator");

    // 2D Globus: the faceplate must consume the loaded route and print it.
    NSBitmapImageRep *rep = [instrument bitmapImageRepForCachingDisplayInRect:instrument.bounds];
    XCTAssertNotNil(rep);
    [instrument cacheDisplayInRect:instrument.bounds toBitmapImageRep:rep];
    XCTAssertEqual(instrument.routeOverlaySampleCount, 361,
                   @"2D samples the loaded route at 30-second intervals");
    XCTAssertGreaterThan(instrument.routeOverlayPointCount, 0,
                         @"the south-to-north spiral is printed on the 2D globe");
    XCTAssertFalse(NSIsEmptyRect(instrument.routeOverlayBounds),
                   @"2D route bounds %@ from %lu visible points",
                   NSStringFromRect(instrument.routeOverlayBounds),
                   (unsigned long)instrument.routeOverlayPointCount);

    // 3D Globus: the inset prints the same route, pole to pole.
    SCNNode *routeNode = OMFindNodeNamed(inset.sceneView.scene.rootNode, @"routeTrack");
    XCTAssertNotNil(routeNode);
    SCNGeometrySource *positions = OMGeometrySource(routeNode.geometry,
                                                    SCNGeometrySourceSemanticVertex);
    XCTAssertNotNil(positions);
    XCTAssertEqual(positions.vectorCount, 361,
                   @"3D consumes every 30-second route sample");
    const vector_float3 *vertices = (const vector_float3 *)positions.data.bytes;
    float firstLength = sqrtf(vertices[0].x * vertices[0].x + vertices[0].y * vertices[0].y
                              + vertices[0].z * vertices[0].z);
    float middleLength = sqrtf(vertices[positions.vectorCount / 2].x * vertices[positions.vectorCount / 2].x
                               + vertices[positions.vectorCount / 2].y * vertices[positions.vectorCount / 2].y
                               + vertices[positions.vectorCount / 2].z * vertices[positions.vectorCount / 2].z);
    float lastLength = sqrtf(vertices[positions.vectorCount - 1].x * vertices[positions.vectorCount - 1].x
                             + vertices[positions.vectorCount - 1].y * vertices[positions.vectorCount - 1].y
                             + vertices[positions.vectorCount - 1].z * vertices[positions.vectorCount - 1].z);
    XCTAssertGreaterThan(firstLength, 0.0f);
    XCTAssertGreaterThan(middleLength, 0.0f);
    XCTAssertGreaterThan(lastLength, 0.0f);
    XCTAssertEqualWithAccuracy(vertices[0].y / firstLength, -1.0, 1e-4,
                               @"3D route starts at the South Pole");
    XCTAssertEqualWithAccuracy(vertices[positions.vectorCount / 2].x / middleLength, 1.0, 1e-4,
                               @"3D route crosses the equator at 0 longitude");
    XCTAssertEqualWithAccuracy(vertices[positions.vectorCount - 1].y / lastLength, 1.0, 1e-4,
                               @"3D route ends at the North Pole");
    XCTAssertEqualWithAccuracy(firstLength, lastLength, 1e-4f,
                               @"both poles are printed on the same globe radius");
}

#pragma mark - Radio communications

- (void)testRadioTranscriptLoadsFullBilingualRecord {
    OMRadioTranscript *transcript = [OMRadioTranscript transcriptFromBundle:[NSBundle mainBundle]];
    XCTAssertNotNil(transcript, @"bundled radio transcript");
    XCTAssertEqual(transcript.turns.count, 214);
    XCTAssertEqualObjects(transcript.subtitle, @"12 April 1961");
    XCTAssertTrue([transcript.videoURL containsString:@"Lr60VlOAlZE"]);
    XCTAssertTrue([transcript.russianSource containsString:@"Izvestiya"]);
    XCTAssertTrue([transcript.russianSource containsString:@"Spacelog"]);
    XCTAssertTrue([transcript.englishSource containsString:@"subtitles"]);

    XCTAssertEqual(transcript.phases.count, 4);
    NSArray<NSString *> *phaseIDs = @[@"preparation", @"launch", @"orbit", @"reentry"];
    NSArray<NSString *> *phaseStarts = @[@"07:44", @"09:07", @"09:18", @"10:26"];
    for (NSUInteger i = 0; i < transcript.phases.count; i++) {
        OMRadioPhase *phase = transcript.phases[i];
        XCTAssertEqualObjects(phase.identifier, phaseIDs[i]);
        XCTAssertEqualObjects(phase.startTime, phaseStarts[i]);
        XCTAssertTrue([phase.sourceURL containsString:@"spacelog.org"]);
    }

    OMRadioTurn *first = transcript.turns.firstObject;
    XCTAssertEqualObjects(first.missionTime, @"07:44");
    XCTAssertEqualObjects(first.speaker, @"korolev");
    XCTAssertEqualObjects(first.phase, @"preparation");
    XCTAssertEqualObjects(first.channel, @"VHF");
    XCTAssertTrue([first.russianText containsString:@"Как чувствуете"]);
    XCTAssertEqualObjects(first.englishText,
                          @"Everything is going well for us. How do you feel?");

    OMRadioTurn *last = transcript.turns.lastObject;
    XCTAssertEqualObjects(last.missionTime, @"11:05");
    XCTAssertEqualObjects(last.speaker, @"note");
    XCTAssertEqualObjects(last.phase, @"reentry");
    XCTAssertEqualObjects(last.channel, @"NOTE");
    XCTAssertEqualObjects(last.russianText, @"Гагарин приземляется.");
    XCTAssertEqualObjects(last.englishText, @"Gagarin lands.");

    NSArray<OMRadioTurn *> *reentryNotes = [transcript.turns subarrayWithRange:NSMakeRange(211, 3)];
    NSArray<NSString *> *noteTimes = @[@"10:35", @"10:55", @"11:05"];
    for (NSUInteger i = 0; i < reentryNotes.count; i++) {
        OMRadioTurn *note = reentryNotes[i];
        XCTAssertEqualObjects(note.missionTime, noteTimes[i]);
        XCTAssertEqualObjects(note.speaker, @"note");
        XCTAssertEqualObjects(note.channel, @"NOTE");
        XCTAssertEqualObjects(note.phase, @"reentry");
    }

    NSUInteger hfCount = 0;
    NSMutableSet<NSString *> *speakers = [NSMutableSet set];
    NSMutableSet<NSString *> *phases = [NSMutableSet set];
    for (OMRadioTurn *turn in transcript.turns) {
        XCTAssertGreaterThan(turn.missionTime.length, 0);
        XCTAssertGreaterThan(turn.russianText.length, 0);
        XCTAssertGreaterThan(turn.englishText.length, 0);
        XCTAssertGreaterThan(turn.phase.length, 0);
        [speakers addObject:turn.speaker];
        [phases addObject:turn.phase];
        if ([turn.channel isEqualToString:@"HF"]) hfCount++;
    }
    XCTAssertEqual(hfCount, 15);
    XCTAssertEqual(speakers.count, 13);
    XCTAssertEqualObjects(phases, [NSSet setWithArray:phaseIDs]);
    XCTAssertTrue([speakers containsObject:@"gagarin"]);
    XCTAssertTrue([speakers containsObject:@"korolev"]);
    XCTAssertTrue([speakers containsObject:@"note"]);

    XCTAssertNotNil(transcript.audioURL, @"bundled public-domain recording");
    XCTAssertTrue([transcript.audioURL.lastPathComponent isEqualToString:@"radio-vostok1-comms.mp3"]);
    XCTAssertGreaterThan([NSData dataWithContentsOfURL:transcript.audioURL].length, 0);
    XCTAssertTrue([transcript.audioSourceURL containsString:@"archive.org"]);
    XCTAssertTrue([transcript.audioCredit containsString:@"Roscosmos"]);
    XCTAssertTrue([transcript.audioLicenseURL containsString:@"publicdomain"]);
}

- (void)testRadioWindowShowsPortraitsBothLanguagesAndRebuildsOnLanguageChange {
    OMRadioTranscript *transcript = [OMRadioTranscript transcriptFromBundle:[NSBundle mainBundle]];
    XCTAssertNotNil(transcript);

    OMRadioWindowController *radio = [[OMRadioWindowController alloc] initWithTranscript:transcript];
    XCTAssertNotNil(radio.window);
    [radio.window.contentView layoutSubtreeIfNeeded];

    XCTAssertEqualObjects(radio.window.title, @"Vostok-1 Radio Communications");
    XCTAssertEqualObjects([radio.window accessibilityIdentifier], @"radioWindow");
    XCTAssertEqualObjects([radio.scrollView accessibilityIdentifier], @"radioScrollView");
    XCTAssertEqual(radio.turnViews.count, transcript.turns.count);
    XCTAssertEqual(radio.turnViews.count, 214);
    XCTAssertEqual(radio.phaseViews.count, 4);

    NSArray<NSString *> *phaseTitles = @[@"Preparation", @"Launch", @"Earth orbit", @"Reentry and landing"];
    for (NSUInteger i = 0; i < radio.phaseViews.count; i++) {
        NSTextField *phaseTitle = (NSTextField *)OMFindViewWithIdentifier(radio.phaseViews[i], @"radioPhaseTitle");
        XCTAssertNotNil(phaseTitle);
        XCTAssertEqualObjects(phaseTitle.stringValue, phaseTitles[i]);
    }

    NSView *audioPanel = OMFindViewWithIdentifier(radio.window.contentView, @"radioAudioPlayer");
    NSButton *audioPlay = (NSButton *)OMFindViewWithIdentifier(audioPanel, @"radioAudioPlayButton");
    NSSlider *audioScrubber = (NSSlider *)OMFindViewWithIdentifier(audioPanel, @"radioAudioScrubber");
    NSTextField *audioTime = (NSTextField *)OMFindViewWithIdentifier(audioPanel, @"radioAudioTime");
    NSButton *audioSource = (NSButton *)OMFindViewWithIdentifier(audioPanel, @"radioAudioSource");
    XCTAssertNotNil(audioPanel, @"real recording player");
    XCTAssertNotNil(audioPlay);
    XCTAssertNotNil(audioScrubber);
    XCTAssertNotNil(audioTime);
    XCTAssertNotNil(audioSource);
    XCTAssertGreaterThan(audioPanel.frame.size.height, 0.0);
    XCTAssertGreaterThan(audioPlay.frame.size.width, 0.0);
    XCTAssertGreaterThan(radio.phaseViews.firstObject.frame.size.height, 0.0);
    XCTAssertEqualObjects(audioPlay.title, @"Play");
    XCTAssertEqualObjects(audioSource.title, @"archive.org");
    XCTAssertTrue([audioTime.stringValue containsString:@"/"]);

    NSView *lastRow = radio.turnViews.lastObject;
    NSTextField *lastSpeaker = (NSTextField *)OMFindViewWithIdentifier(lastRow, @"radioSpeaker");
    NSTextField *lastRole = (NSTextField *)OMFindViewWithIdentifier(lastRow, @"radioRole");
    NSTextField *lastTime = (NSTextField *)OMFindViewWithIdentifier(lastRow, @"radioTime");
    NSTextField *lastChannel = (NSTextField *)OMFindViewWithIdentifier(lastRow, @"radioChannel");
    XCTAssertEqualObjects(lastSpeaker.stringValue, @"Mission note");
    XCTAssertEqualObjects(lastRole.stringValue, @"Reentry timeline");
    XCTAssertEqualObjects(lastTime.stringValue, @"11:05");
    XCTAssertEqualObjects(lastChannel.stringValue, @"NOTE");

    NSView *first = radio.turnViews.firstObject;
    NSTextField *speaker = (NSTextField *)OMFindViewWithIdentifier(first, @"radioSpeaker");
    NSTextField *role = (NSTextField *)OMFindViewWithIdentifier(first, @"radioRole");
    NSTextField *time = (NSTextField *)OMFindViewWithIdentifier(first, @"radioTime");
    NSTextField *channel = (NSTextField *)OMFindViewWithIdentifier(first, @"radioChannel");
    NSTextField *russian = (NSTextField *)OMFindViewWithIdentifier(first, @"radioRussian");
    NSTextField *english = (NSTextField *)OMFindViewWithIdentifier(first, @"radioEnglish");
    NSImageView *portrait = (NSImageView *)OMFindViewWithIdentifier(first, @"radioPortrait");
    XCTAssertNotNil(speaker);
    XCTAssertNotNil(role);
    XCTAssertNotNil(time);
    XCTAssertNotNil(channel);
    XCTAssertNotNil(russian);
    XCTAssertNotNil(english);
    XCTAssertNotNil(portrait);
    XCTAssertEqualObjects(speaker.stringValue, @"Sergei Korolev");
    XCTAssertEqualObjects(role.stringValue, @"“Zarya-1” · Chief Designer");
    XCTAssertEqualObjects(time.stringValue, @"07:44");
    XCTAssertEqualObjects(channel.stringValue, @"VHF");
    XCTAssertEqualObjects(russian.stringValue, transcript.turns.firstObject.russianText);
    XCTAssertEqualObjects(english.stringValue, transcript.turns.firstObject.englishText);
    XCTAssertNotNil(portrait.image, @"speaker portrait");
    XCTAssertGreaterThan(portrait.image.size.width, 0.0);

    NSView *gagarinRow = nil;
    for (NSUInteger i = 1; i < radio.turnViews.count; i++) {
        NSView *row = radio.turnViews[i];
        NSTextField *label = (NSTextField *)OMFindViewWithIdentifier(row, @"radioSpeaker");
        if ([label.stringValue isEqualToString:@"Yuri Gagarin"]) {
            gagarinRow = row;
            break;
        }
    }
    XCTAssertNotNil(gagarinRow, @"Gagarin transmission row");
    NSImageView *gagarinPortrait = (NSImageView *)OMFindViewWithIdentifier(gagarinRow, @"radioPortrait");
    XCTAssertNotNil(gagarinPortrait.image);
    XCTAssertGreaterThan(gagarinPortrait.image.size.width, 0.0);

    OMLocalization.shared.language = OMLanguageRussian;
    XCTAssertEqualObjects(radio.window.title, @"Радиопереговоры «Востока-1»");
    NSTextField *title = (NSTextField *)OMFindViewWithIdentifier(radio.window.contentView, @"radioTitle");
    XCTAssertEqualObjects(title.stringValue, @"Радиопереговоры «Востока-1»");
    XCTAssertEqual(radio.phaseViews.count, 4);
    NSArray<NSString *> *russianPhaseTitles = @[@"Подготовка", @"Старт", @"Орбитальный полёт", @"Спуск и посадка"];
    for (NSUInteger i = 0; i < radio.phaseViews.count; i++) {
        NSTextField *phaseTitle = (NSTextField *)OMFindViewWithIdentifier(radio.phaseViews[i], @"radioPhaseTitle");
        XCTAssertEqualObjects(phaseTitle.stringValue, russianPhaseTitles[i]);
    }
    NSTextField *audioTitle = (NSTextField *)OMFindViewWithIdentifier(audioPanel, @"radioAudioTitle");
    XCTAssertEqualObjects(audioTitle.stringValue, @"Предстартовая радиозапись");
    XCTAssertEqualObjects(audioPlay.title, @"Слушать");

    NSView *firstRussian = radio.turnViews.firstObject;
    speaker = (NSTextField *)OMFindViewWithIdentifier(firstRussian, @"radioSpeaker");
    role = (NSTextField *)OMFindViewWithIdentifier(firstRussian, @"radioRole");
    channel = (NSTextField *)OMFindViewWithIdentifier(firstRussian, @"radioChannel");
    russian = (NSTextField *)OMFindViewWithIdentifier(firstRussian, @"radioRussian");
    XCTAssertEqualObjects(speaker.stringValue, @"Сергей Королёв");
    XCTAssertEqualObjects(role.stringValue, @"«Заря-1» · главный конструктор");
    XCTAssertEqualObjects(channel.stringValue, @"УКВ");
    XCTAssertEqualObjects(russian.stringValue, transcript.turns.firstObject.russianText);

    NSView *lastRussian = radio.turnViews.lastObject;
    lastSpeaker = (NSTextField *)OMFindViewWithIdentifier(lastRussian, @"radioSpeaker");
    lastRole = (NSTextField *)OMFindViewWithIdentifier(lastRussian, @"radioRole");
    lastChannel = (NSTextField *)OMFindViewWithIdentifier(lastRussian, @"radioChannel");
    XCTAssertEqualObjects(lastSpeaker.stringValue, @"Хроника полёта");
    XCTAssertEqualObjects(lastRole.stringValue, @"Спуск и посадка");
    XCTAssertEqualObjects(lastChannel.stringValue, @"ПРИМ.");

    OMLocalization.shared.language = OMLanguageEnglish;
    [radio close];
}

- (void)testMainMenuHasStandardAboutAndRadioCommunications {
    NSMenu *mainMenu = NSApp.mainMenu;
    XCTAssertNotNil(mainMenu, @"application menu bar");
    NSMenu *appMenu = mainMenu.itemArray.firstObject.submenu;
    XCTAssertNotNil(appMenu, @"application menu");

    SEL aboutSelector = NSSelectorFromString(@"showAbout:");
    NSMenuItem *about = OMFindMenuItem(appMenu, aboutSelector);
    XCTAssertNotNil(about, @"About item in the application menu");
    XCTAssertEqualObjects(about.title, @"About Globus IMP Simulator");
    XCTAssertNotNil(OMFindSubmenu(appMenu, @"Services"), @"Services submenu");
    XCTAssertNotNil(OMFindMenuItem(appMenu, @selector(hide:)));
    XCTAssertNotNil(OMFindMenuItem(appMenu, @selector(hideOtherApplications:)));
    XCTAssertNotNil(OMFindMenuItem(appMenu, @selector(unhideAllApplications:)));
    XCTAssertNotNil(OMFindMenuItem(appMenu, @selector(terminate:)));

    NSMenu *helpMenu = OMFindSubmenu(mainMenu, @"Help");
    XCTAssertNotNil(helpMenu, @"Help menu");
    SEL radioSelector = NSSelectorFromString(@"showRadio:");
    NSMenuItem *radio = OMFindMenuItem(helpMenu, radioSelector);
    XCTAssertNotNil(radio, @"Radio Communications item in the Help menu");
    XCTAssertEqualObjects(radio.title, @"Radio Communications…");
    XCTAssertEqualObjects(radio.keyEquivalent, @"r");
    XCTAssertEqual(radio.keyEquivalentModifierMask,
                   NSEventModifierFlagCommand | NSEventModifierFlagShift);
    XCTAssertNotNil(OMFindMenuItem(helpMenu, NSSelectorFromString(@"showHelp:")));

    OMLocalization.shared.language = OMLanguageRussian;
    mainMenu = NSApp.mainMenu;
    appMenu = mainMenu.itemArray.firstObject.submenu;
    about = OMFindMenuItem(appMenu, aboutSelector);
    XCTAssertEqualObjects(about.title, @"О программе «Глобус ИМП»");
    helpMenu = OMFindSubmenu(mainMenu, @"Справка");
    XCTAssertNotNil(helpMenu);
    radio = OMFindMenuItem(helpMenu, radioSelector);
    XCTAssertEqualObjects(radio.title, @"Радиопереговоры…");
}

- (void)testEquirectangularMapUVsMatchSceneKitGlobe {
    double u = 0, v = 0;
    OMEquirectangularUVForDirection(OMDirectionForLatLonDeg(90, 0), &u, &v);
    XCTAssertEqualWithAccuracy(u, 0.5, 1e-9);
    XCTAssertEqualWithAccuracy(v, 0.0, 1e-9, @"the north pole samples the top texture row");
    OMEquirectangularUVForDirection(OMDirectionForLatLonDeg(-90, 0), &u, &v);
    XCTAssertEqualWithAccuracy(v, 1.0, 1e-9, @"the south pole samples the bottom texture row");
    OMEquirectangularUVForDirection(OMDirectionForLatLonDeg(0, -180), &u, &v);
    XCTAssertEqualWithAccuracy(u, 0.0, 1e-9);
    XCTAssertEqualWithAccuracy(v, 0.5, 1e-9);
    OMEquirectangularUVForDirection(OMDirectionForLatLonDeg(0, 180), &u, &v);
    XCTAssertEqualWithAccuracy(u, 1.0, 1e-9);

    // The 2D faceplate and the SceneKit globe must agree on where a known
    // point lands in the shared equirectangular map. Australia is a good
    // probe: it straddles the southern hemisphere and is never on the seam.
    OMVec3 australia = OMDirectionForLatLonDeg(-25, 135);
    OMEquirectangularUVForDirection(australia, &u, &v);
    XCTAssertGreaterThan(v, 0.5, @"Australia is south of the texture equator");

    SCNGeometry *sphere = [OMSceneFactory sphereGeometryWithRadius:1.0
                                                  latitudeSegments:180
                                                 longitudeSegments:360];
    SCNGeometrySource *positions = OMGeometrySource(sphere, SCNGeometrySourceSemanticVertex);
    SCNGeometrySource *uvs = OMGeometrySource(sphere, SCNGeometrySourceSemanticTexcoord);
    XCTAssertNotNil(positions);
    XCTAssertNotNil(uvs);
    const vector_float3 *vertices = (const vector_float3 *)positions.data.bytes;
    const vector_float2 *texcoords = (const vector_float2 *)uvs.data.bytes;
    NSUInteger closest = 0;
    double bestDot = -2.0;
    for (NSUInteger i = 0; i < positions.vectorCount; i++) {
        vector_float3 p = vertices[i];
        double length = sqrt((double)p.x * p.x + (double)p.y * p.y + (double)p.z * p.z);
        double dot = ((double)p.x * australia.x + (double)p.y * australia.y +
                      (double)p.z * australia.z) / length;
        if (dot > bestDot) {
            bestDot = dot;
            closest = i;
        }
    }
    XCTAssertGreaterThan(bestDot, 0.9999, @"the sphere has a vertex at Australia");
    XCTAssertEqualWithAccuracy(texcoords[closest].x, u, 0.002,
                               @"the 2D lookup uses the SceneKit longitude convention");
    XCTAssertEqualWithAccuracy(texcoords[closest].y, v, 0.002,
                               @"the 2D lookup uses the SceneKit latitude convention");
}

- (void)testMatch3DGlobusViewSettingPersists {
    OMGlobusConfiguration *cfg = [OMGlobusConfiguration defaultConfiguration];
    XCTAssertTrue(cfg.match3DGlobusView, @"matched orientation is the default");
    cfg.match3DGlobusView = NO;
    NSDictionary *json = [cfg jsonRepresentation];
    XCTAssertEqualObjects(json[@"match3DGlobusView"], @NO);

    OMGlobusConfiguration *restored = [OMGlobusConfiguration defaultConfiguration];
    XCTAssertTrue([restored loadFromJSON:json]);
    XCTAssertFalse(restored.match3DGlobusView);

    NSMutableDictionary *legacy = [json mutableCopy];
    [legacy removeObjectForKey:@"match3DGlobusView"];
    OMGlobusConfiguration *old = [OMGlobusConfiguration defaultConfiguration];
    XCTAssertTrue([old loadFromJSON:legacy]);
    XCTAssertTrue(old.match3DGlobusView,
                  @"configuration files from before the option adopt the matched view");
}

- (void)test2DGlobeMatchedViewSamplesAustraliaLike3D {
    OMSimulationEngine *engine = [[OMSimulationEngine alloc] initWithMission:[OMMission vostok1Preset]];
    [engine stop];
    OMGlobusConfiguration *cfg = engine.globusModel.configuration;
    cfg.mapStyle = OMMapStyleModern;
    cfg.showGraticule = NO;
    cfg.dayNightShading = NO;
    cfg.match3DGlobusView = YES;
    engine.clock.timeIntervalSince1970 =
        engine.mission.startDateIntervalSince1970 + 38.0 * 60.0;
    [engine update];

    OMGlobusInstrumentView *view = [[OMGlobusInstrumentView alloc] initWithEngine:engine];
    view.frame = NSMakeRect(0, 0, 1200, 900);

    OMGlobusModel *gm = engine.globusModel;
    OMVec3 australia = OMDirectionForLatLonDeg(-25, 135);
    double dx = gm.orientationRow0.x * australia.x + gm.orientationRow0.y * australia.y +
                gm.orientationRow0.z * australia.z;
    double dy = gm.orientationRow1.x * australia.x + gm.orientationRow1.y * australia.y +
                gm.orientationRow1.z * australia.z;
    NSPoint center = NSMakePoint(NSWidth(view.bounds) * 0.555,
                                 NSHeight(view.bounds) * 0.545);
    CGFloat radius = MIN(NSWidth(view.bounds) * 0.345, NSHeight(view.bounds) * 0.365);
    NSPoint probe = NSMakePoint(center.x + dx * radius, center.y + dy * radius);

    NSBitmapImageRep *(^render)(void) = ^NSBitmapImageRep *{
        [view setNeedsDisplay:YES];
        NSBitmapImageRep *rep = [view bitmapImageRepForCachingDisplayInRect:view.bounds];
        [view cacheDisplayInRect:view.bounds toBitmapImageRep:rep];
        return rep;
    };
    NSColor *(^sample)(NSBitmapImageRep *) = ^NSColor *(NSBitmapImageRep *rep) {
        double sx = (double)rep.pixelsWide / NSWidth(view.bounds);
        double sy = (double)rep.pixelsHigh / NSHeight(view.bounds);
        NSInteger px = (NSInteger)llround(probe.x * sx);
        NSInteger py = (NSInteger)llround((NSHeight(view.bounds) - probe.y) * sy);
        px = MAX(0, MIN(rep.pixelsWide - 1, px));
        py = MAX(0, MIN(rep.pixelsHigh - 1, py));
        return [[rep colorAtX:px y:py] colorUsingColorSpace:[NSColorSpace sRGBColorSpace]];
    };

    // With the option on, the Australian landmass must sit under the point
    // where the route projection says it should: the same place the 3D inset
    // prints it. The previous 2D lookup mirrored latitude and put open ocean
    // under that point.
    CGFloat mr = 0, mg = 0, mb = 0, ma = 0;
    NSColor *matched = sample(render());
    [matched getRed:&mr green:&mg blue:&mb alpha:&ma];
    XCTAssertGreaterThan(mr, mb + 0.03,
                         @"matched 2D globe shows Australia at the 3D projection");

    cfg.match3DGlobusView = NO;
    [engine update];
    CGFloat lr = 0, lg = 0, lb = 0, la = 0;
    NSColor *legacy = sample(render());
    [legacy getRed:&lr green:&lg blue:&lb alpha:&la];
    XCTAssertGreaterThan(lb, lr + 0.03,
                         @"legacy 2D orientation still mirrors the map under the route");
}
@end
