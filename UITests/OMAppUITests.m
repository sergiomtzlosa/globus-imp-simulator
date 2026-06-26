#import <XCTest/XCTest.h>
#import <AppKit/AppKit.h>

@interface OMAppUITests : XCTestCase
@property (nonatomic, strong) XCUIApplication *app;
@end

@implementation OMAppUITests

- (void)setUp {
    [super setUp];
    self.continueAfterFailure = NO;
    self.app = [[XCUIApplication alloc] init];
    // Keep UI runs deterministic even if a previous run persisted Russian.
    self.app.launchArguments = @[@"-OMLanguage", @"0"];
    [self.app launch];
    [self.app activate];
}

- (void)tearDown {
    [self.app terminate];
    [super tearDown];
}

- (XCUIElement *)elementWithIdentifier:(NSString *)identifier {
    return [[self.app descendantsMatchingType:XCUIElementTypeAny] matchingIdentifier:identifier].firstMatch;
}

- (void)testLanguageSwitchesBetweenEnglishAndRussian {
    XCUIElement *language = [self elementWithIdentifier:@"languageControl"];
    XCTAssertTrue([language waitForExistenceWithTimeout:15], @"language control");
    XCTAssertEqual(language.radioButtons.count, 2);

    XCUIElement *tabs = [self elementWithIdentifier:@"mainTabs"];
    XCTAssertTrue([tabs.radioButtons[@"Globus 2D"] waitForExistenceWithTimeout:10]);
    XCUIElement *configToggle = [self elementWithIdentifier:@"configurationToggle"];
    XCTAssertTrue([configToggle waitForExistenceWithTimeout:10]);
    XCTAssertEqualObjects(configToggle.label, @"Configuration");
    XCUIElement *pipToggle = [self elementWithIdentifier:@"globus3DPipToggle"];
    XCTAssertTrue([pipToggle waitForExistenceWithTimeout:10]);
    XCTAssertEqualObjects(pipToggle.label, @"Show or hide the 3D Globus inset");

    [language.radioButtons[@"РУ"] click];
    XCTAssertTrue([tabs.radioButtons[@"Глобус 2D"] waitForExistenceWithTimeout:10], @"Russian tab labels");
    XCTAssertTrue([tabs.radioButtons[@"Полёты"] exists]);
    XCTAssertEqualObjects(configToggle.label, @"Конфигурация");
    XCTAssertEqualObjects(pipToggle.label, @"Показать или скрыть 3D-вставку «Глобус»");

    [language.radioButtons[@"EN"] click];
    XCTAssertTrue([tabs.radioButtons[@"Globus 2D"] waitForExistenceWithTimeout:10], @"English tab labels");
    XCTAssertEqualObjects(configToggle.label, @"Configuration");
    XCTAssertEqualObjects(pipToggle.label, @"Show or hide the 3D Globus inset");
}

- (void)testTabsAndOverlayControls {
    XCUIElement *tabs = [self elementWithIdentifier:@"mainTabs"];
    XCTAssertTrue([tabs waitForExistenceWithTimeout:15], @"main tab bar");
    XCTAssertEqual(tabs.radioButtons.count, 3);

    XCUIElement *windowTitle = [self elementWithIdentifier:@"windowTitle"];
    XCTAssertTrue([windowTitle waitForExistenceWithTimeout:10], @"centered Globus title in the top bar");
    XCTAssertEqualObjects(windowTitle.label, @"GLOBUS");

    XCTAssertTrue([self elementWithIdentifier:@"playButton"].exists);
    XCTAssertTrue([self elementWithIdentifier:@"speedPopup"].exists);
    XCTAssertTrue([self elementWithIdentifier:@"timeScrubber"].exists);
    XCTAssertFalse([self elementWithIdentifier:@"landingToggle"].exists);
    XCTAssertFalse([self elementWithIdentifier:@"liveToggle"].exists);

    // 3D Globus lives inside the 2D instrument as a picture-in-picture inset.
    XCUIElement *instrument = [self elementWithIdentifier:@"globus2DInstrument"];
    XCUIElement *pip = [self elementWithIdentifier:@"globus3DPip"];
    XCUIElement *pipToggle = [self elementWithIdentifier:@"globus3DPipToggle"];
    XCTAssertTrue([instrument waitForExistenceWithTimeout:10]);
    XCTAssertTrue([pip waitForExistenceWithTimeout:10], @"3D inset");
    XCTAssertTrue([pipToggle waitForExistenceWithTimeout:10], @"3D inset toggle");
    XCUIElement *globus3D = [self elementWithIdentifier:@"globus3DScene"];
    XCTAssertTrue([globus3D waitForExistenceWithTimeout:10], @"3D Globus scene");

    XCTAssertFalse([self elementWithIdentifier:@"xrayToggle"].exists,
                   @"the Globus 3D X-Ray control is removed");
    XCUIElement *insetReset = [self elementWithIdentifier:@"resetCameraButton"];
    XCTAssertTrue([insetReset waitForExistenceWithTimeout:10], @"Globus 3D Reset control");
    [insetReset click];

    [pipToggle click];
    XCTAssertTrue([pip waitForNonExistenceWithTimeout:5], @"3D inset hides");
    [pipToggle click];
    XCTAssertTrue([pip waitForExistenceWithTimeout:5], @"3D inset shows again");

    [tabs.radioButtons[@"Vostok & Earth 3D"] click];
    XCTAssertTrue([pip waitForNonExistenceWithTimeout:5], @"PiP must hide on the Earth tab");
    XCTAssertTrue([[self elementWithIdentifier:@"earthCameraModeContainer"] waitForExistenceWithTimeout:10],
                  @"Earth camera-mode container");
    XCUIElement *cameraTabs = [self elementWithIdentifier:@"earthCameraMode"];
    XCTAssertEqual(cameraTabs.radioButtons.count, 3, @"Follow / Nadir / Overview tabs");
    XCTAssertTrue([cameraTabs.radioButtons[@"Follow"] waitForExistenceWithTimeout:10]);
    XCTAssertTrue(cameraTabs.radioButtons[@"Nadir"].exists);
    XCTAssertTrue(cameraTabs.radioButtons[@"Overview"].exists);

    XCUIElement *centerControl = [self elementWithIdentifier:@"earth3DViewControls"];
    XCTAssertTrue([centerControl waitForExistenceWithTimeout:10],
                  @"Center sits beside the Earth camera tab");
    XCUIElement *center = [self elementWithIdentifier:@"earth3DCenterView"];
    XCTAssertTrue([center waitForExistenceWithTimeout:10], @"Center button");
    XCTAssertEqualObjects(center.label, @"Reset view");
    XCTAssertFalse([self elementWithIdentifier:@"earth3DZoomIn"].exists,
                   @"zoom is a scroll gesture, not a button");
    XCTAssertFalse([self elementWithIdentifier:@"earth3DZoomOut"].exists,
                   @"zoom is a scroll gesture, not a button");

    for (NSString *mode in @[@"Follow", @"Nadir", @"Overview"]) {
        [cameraTabs.radioButtons[mode] click];
        XCTAssertTrue([center waitForExistenceWithTimeout:5],
                      @"Center stays visible in %@", mode);
        XCTAssertTrue(center.hittable, @"Center resets the active %@ view", mode);
        XCTAssertEqualObjects(center.label, @"Reset view");
        [center click];
    }

    [tabs.radioButtons[@"Missions"] click];
    XCTAssertTrue([[self elementWithIdentifier:@"missionsView"] waitForExistenceWithTimeout:10]);

    // Configuration is an aside panel, not a tab.
    XCUIElement *configToggle = [self elementWithIdentifier:@"configurationToggle"];
    XCTAssertTrue([configToggle waitForExistenceWithTimeout:10], @"configuration toggle");
    [configToggle click];
    XCTAssertTrue([[self elementWithIdentifier:@"settingsView"] waitForExistenceWithTimeout:10]);
    XCTAssertTrue([self elementWithIdentifier:@"configurationPanel"].exists);
    XCTAssertTrue([[self elementWithIdentifier:@"settings.match3D.check"] waitForExistenceWithTimeout:5],
                  @"Match 3D Globus view option lives in Configuration");
    [configToggle click];
    XCTAssertTrue([[self elementWithIdentifier:@"settingsView"] waitForNonExistenceWithTimeout:5],
                  @"toolbar toggle hides the aside panel");

    [configToggle click];
    XCTAssertTrue([[self elementWithIdentifier:@"settingsView"] waitForExistenceWithTimeout:5]);
    XCUIElement *configClose = [self elementWithIdentifier:@"configurationClose"];
    XCTAssertTrue([configClose waitForExistenceWithTimeout:5], @"visible close button in the aside panel");
    [configClose click];
    XCTAssertTrue([[self elementWithIdentifier:@"settingsView"] waitForNonExistenceWithTimeout:5],
                  @"close button hides the aside panel");

    [tabs.radioButtons[@"Globus 2D"] click];
    XCTAssertTrue([[self elementWithIdentifier:@"globus2DInstrument"] waitForExistenceWithTimeout:10]);
    XCTAssertTrue([pip waitForExistenceWithTimeout:5], @"PiP returns with the 2D instrument");

    // Opening the aside shifts the inset left so its top-right controls remain
    // visible instead of being covered by the panel.
    [configToggle click];
    XCTAssertTrue([[self elementWithIdentifier:@"settingsView"] waitForExistenceWithTimeout:5]);
    XCTAssertTrue([insetReset waitForExistenceWithTimeout:5]);
    XCTAssertTrue(insetReset.hittable, @"3D inset top-right Reset stays visible with the aside open");
    [configToggle click];
    XCTAssertTrue([[self elementWithIdentifier:@"settingsView"] waitForNonExistenceWithTimeout:5]);
}

- (void)testPlaybackAndAutoTravelControls {
    XCUIElement *play = [self elementWithIdentifier:@"playButton"];
    XCTAssertTrue([play waitForExistenceWithTimeout:15]);
    [play click];

    XCUIElement *autotravel = [self elementWithIdentifier:@"autotravelButton"];
    XCTAssertTrue([autotravel waitForExistenceWithTimeout:10], @"Gagarin route button");
    XCTAssertEqualObjects(autotravel.label, @"Gagarin route");
    [autotravel click];
    XCTAssertTrue([[self elementWithIdentifier:@"earthCameraMode"] waitForExistenceWithTimeout:10],
                  @"auto-travel opens the Vostok & Earth 3D view");
    XCTAssertEqualObjects(autotravel.label, @"Stop route");
    [autotravel click];
    XCTAssertEqualObjects(autotravel.label, @"Gagarin route");
}

- (void)testHelpMenuOpensRadioCommunicationsWindow {
    XCUIElement *helpMenu = self.app.menuBars.menuBarItems[@"Help"];
    XCTAssertTrue([helpMenu waitForExistenceWithTimeout:15], @"Help menu");
    [helpMenu click];

    XCUIElement *radioItem = self.app.menuItems[@"Radio Communications…"];
    XCTAssertTrue([radioItem waitForExistenceWithTimeout:5], @"Radio Communications menu item");
    [radioItem click];

    XCUIElement *radioWindow = [self elementWithIdentifier:@"radioWindow"];
    XCTAssertTrue([radioWindow waitForExistenceWithTimeout:10], @"separate radio window");
    XCTAssertTrue([[self elementWithIdentifier:@"radioTurnRow"] waitForExistenceWithTimeout:10],
                  @"transcript rows");
    XCTAssertTrue([self elementWithIdentifier:@"radioSpeaker"].exists);
    XCTAssertTrue([self elementWithIdentifier:@"radioRussian"].exists);
    XCTAssertTrue([self elementWithIdentifier:@"radioEnglish"].exists);
    XCTAssertTrue([self elementWithIdentifier:@"radioPortrait"].exists);
}

@end
