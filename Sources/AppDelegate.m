#import "AppDelegate.h"
#import "OMWindowController.h"
#import "OMHelpWindowController.h"
#import "OMRadioWindowController.h"
#import "OMLocalization.h"

// Informal declaration so the compiler knows the playback selector reachable
// through the responder chain.
@interface NSObject (OMPlaybackTarget)
- (void)togglePlay:(id)sender;
- (void)toggleAutoTour:(id)sender;
@end

@interface AppDelegate ()
@property (nonatomic, strong) OMWindowController *windowController;
@property (nonatomic, strong) OMHelpWindowController *helpWindowController;
@property (nonatomic, strong) OMRadioWindowController *radioWindowController;
- (void)buildMenu;
- (void)showAbout:(id)sender;
- (void)showHelp:(id)sender;
- (void)showRadio:(id)sender;
@end

@implementation AppDelegate

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    (void)notification;

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(languageDidChange:)
                                                 name:OMLanguageDidChangeNotification
                                               object:nil];
    [self buildMenu];

    self.windowController = [[OMWindowController alloc] init];
    [self.windowController showWindow:nil];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

#pragma mark - Menu

- (void)buildMenu {
    NSMenu *menuBar = [[NSMenu alloc] init];
    NSMenuItem *appMenuItem = [[NSMenuItem alloc] init];
    // A top-level NSMenuItem needs its own title; the submenu title is not
    // promoted into the menu bar. Keep the standard app name from Info.plist.
    appMenuItem.title = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleDisplayName"]
        ?: OMLoc(@"app.title");
    [menuBar addItem:appMenuItem];
    NSMenu *appMenu = [[NSMenu alloc] initWithTitle:appMenuItem.title];

    // Standard application menu: About, Services, Hide / Hide Others / Show
    // All and Quit. The About panel is the system panel so it picks up the
    // bundle name, version and icon automatically.
    NSMenuItem *aboutItem = [appMenu addItemWithTitle:OMLoc(@"app.about")
                                               action:@selector(showAbout:)
                                        keyEquivalent:@""];
    aboutItem.target = self;
    [appMenu addItem:[NSMenuItem separatorItem]];

    NSMenuItem *servicesItem = [[NSMenuItem alloc] initWithTitle:OMLoc(@"app.services")
                                                          action:nil
                                                   keyEquivalent:@""];
    NSMenu *servicesMenu = [[NSMenu alloc] initWithTitle:OMLoc(@"app.services")];
    servicesItem.submenu = servicesMenu;
    [appMenu addItem:servicesItem];
    NSApp.servicesMenu = servicesMenu;

    [appMenu addItem:[NSMenuItem separatorItem]];
    NSMenuItem *hideItem = [appMenu addItemWithTitle:OMLoc(@"app.hide")
                                              action:@selector(hide:)
                                       keyEquivalent:@"h"];
    hideItem.target = NSApp;
    NSMenuItem *hideOthersItem = [appMenu addItemWithTitle:OMLoc(@"app.hideOthers")
                                                    action:@selector(hideOtherApplications:)
                                             keyEquivalent:@"h"];
    hideOthersItem.target = NSApp;
    hideOthersItem.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagOption;
    NSMenuItem *showAllItem = [appMenu addItemWithTitle:OMLoc(@"app.showAll")
                                                 action:@selector(unhideAllApplications:)
                                          keyEquivalent:@""];
    showAllItem.target = NSApp;

    [appMenu addItem:[NSMenuItem separatorItem]];
    NSMenuItem *quitItem = [appMenu addItemWithTitle:OMLoc(@"app.quit")
                                              action:@selector(terminate:)
                                       keyEquivalent:@"q"];
    quitItem.target = NSApp;
    [appMenuItem setSubmenu:appMenu];

    NSMenuItem *viewItem = [[NSMenuItem alloc] init];
    viewItem.title = OMLoc(@"menu.view");
    [menuBar addItem:viewItem];
    NSMenu *viewMenu = [[NSMenu alloc] initWithTitle:viewItem.title];
    [viewMenu addItemWithTitle:OMLoc(@"menu.playPause")
                        action:@selector(togglePlay:)
                 keyEquivalent:@""];
    [viewMenu addItemWithTitle:OMLoc(@"playback.autotravel")
                        action:@selector(toggleAutoTour:)
                 keyEquivalent:@"t"];

    // Language submenu mirrors the EN / РУ control in the toolbar.
    NSMenuItem *languageItem = [[NSMenuItem alloc] initWithTitle:OMLoc(@"menu.language")
                                                          action:nil
                                                   keyEquivalent:@""];
    NSMenu *languageMenu = [[NSMenu alloc] initWithTitle:OMLoc(@"menu.language")];
    NSArray<NSString *> *names = @[@"English", @"Русский"];
    for (NSInteger i = 0; i < 2; i++) {
        NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:names[i]
                                                      action:@selector(changeLanguage:)
                                               keyEquivalent:@""];
        item.target = self;
        item.representedObject = @(i);
        item.state = (OMLocalization.shared.language == (OMLanguage)i)
            ? NSControlStateValueOn : NSControlStateValueOff;
        [languageMenu addItem:item];
    }
    languageItem.submenu = languageMenu;
    [viewMenu addItem:[NSMenuItem separatorItem]];
    [viewMenu addItem:languageItem];
    [viewItem setSubmenu:viewMenu];

    NSMenuItem *helpItem = [[NSMenuItem alloc] init];
    helpItem.title = OMLoc(@"menu.help");
    [menuBar addItem:helpItem];
    NSMenu *helpMenu = [[NSMenu alloc] initWithTitle:helpItem.title];
    NSMenuItem *radioEntry = [helpMenu addItemWithTitle:OMLoc(@"menu.radio")
                                                 action:@selector(showRadio:)
                                          keyEquivalent:@"r"];
    radioEntry.target = self;
    radioEntry.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagShift;
    [helpMenu addItem:[NSMenuItem separatorItem]];
    NSMenuItem *helpEntry = [helpMenu addItemWithTitle:OMLoc(@"menu.help")
                                                action:@selector(showHelp:)
                                         keyEquivalent:@"?"];
    helpEntry.target = self;
    [helpItem setSubmenu:helpMenu];

    NSApp.mainMenu = menuBar;
}

- (void)showAbout:(id)sender {
    (void)sender;
    NSBundle *bundle = [NSBundle mainBundle];
    NSString *version = [bundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"1.0";
    NSString *build = [bundle objectForInfoDictionaryKey:@"CFBundleVersion"] ?: @"1";
    NSAttributedString *credits = [[NSAttributedString alloc] initWithString:OMLoc(@"app.credits")
                                                                  attributes:@{
        NSFontAttributeName: [NSFont systemFontOfSize:11.0],
        NSForegroundColorAttributeName: [NSColor secondaryLabelColor],
    }];
    [NSApp orderFrontStandardAboutPanelWithOptions:@{
        NSAboutPanelOptionApplicationName: OMLoc(@"app.title"),
        NSAboutPanelOptionApplicationVersion: version,
        NSAboutPanelOptionVersion: [NSString stringWithFormat:@"%@ (%@)", version, build],
        NSAboutPanelOptionCredits: credits,
    }];
}

- (void)changeLanguage:(NSMenuItem *)sender {
    OMLanguage language = (OMLanguage)[sender.representedObject integerValue];
    OMLocalization.shared.language = language;
}

- (void)showHelp:(id)sender {
    (void)sender;
    if (!self.helpWindowController) {
        self.helpWindowController = [[OMHelpWindowController alloc] init];
    }
    [self.helpWindowController showWindow:self];
    [self.helpWindowController.window makeKeyAndOrderFront:self];
    [NSApp activateIgnoringOtherApps:YES];
}

- (void)showRadio:(id)sender {
    (void)sender;
    if (!self.radioWindowController) {
        self.radioWindowController = [[OMRadioWindowController alloc] init];
    }
    [self.radioWindowController showWindow:self];
    [self.radioWindowController.window makeKeyAndOrderFront:self];
    [NSApp activateIgnoringOtherApps:YES];
}

- (void)languageDidChange:(NSNotification *)notification {
    (void)notification;
    [self buildMenu];
}

#pragma mark - Lifecycle

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender {
    (void)sender;
    return YES;
}

@end
