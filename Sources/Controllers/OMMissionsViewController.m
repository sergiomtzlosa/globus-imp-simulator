#import "OMMissionsViewController.h"
#import "OMStore.h"
#import "OMConstants.h"
#import "OMLocalization.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

// Mission actions keep AppKit's default button colors; only the label
// alignment and shared size are customized.
static void OMStyleMissionActionButton(NSButton *button) {
    button.bezelStyle = NSBezelStyleRounded;
    button.font = [NSFont systemFontOfSize:12 weight:NSFontWeightSemibold];
    button.contentTintColor = nil;
    button.alignment = NSTextAlignmentCenter;
    button.wantsLayer = NO;
    if (button.layer) {
        button.layer.backgroundColor = nil;
        button.layer.borderWidth = 0.0;
        button.layer.cornerRadius = 0.0;
    }
    button.attributedTitle = [[NSAttributedString alloc] initWithString:button.title attributes:@{}];
}

static NSButton *OMMissionActionButton(NSString *key, SEL action, id target) {
    NSButton *button = [NSButton buttonWithTitle:OMLoc(key) target:target action:action];
    button.translatesAutoresizingMaskIntoConstraints = NO;
    [button setAccessibilityIdentifier:key];
    OMStyleMissionActionButton(button);
    [button.widthAnchor constraintEqualToConstant:104].active = YES;
    [button.heightAnchor constraintEqualToConstant:32].active = YES;
    return button;
}

@interface OMMissionsViewController () <NSTableViewDataSource, NSTableViewDelegate>
@property (nonatomic, strong) OMSimulationEngine *engine;
@property (nonatomic, strong) NSMutableArray<OMMission *> *routes;
@property (nonatomic, strong) NSTableView *routeTable;
@property (nonatomic, strong) NSTableView *eventTable;
@property (nonatomic, strong) NSTextField *detailLabel;
@property (nonatomic, strong) NSMutableArray<OMMissionEvent *> *currentEvents;
@property (nonatomic, strong) NSArray<NSButton *> *actionButtons;
@property (nonatomic, strong) NSTableColumn *routeColumn;
@property (nonatomic, strong) NSTableColumn *metColumn;
@property (nonatomic, strong) NSTableColumn *eventColumn;
@property (nonatomic, assign) NSInteger detailRow;
- (void)reloadRoutesSelectingRow:(NSInteger)row;
@end

@implementation OMMissionsViewController

- (instancetype)initWithEngine:(OMSimulationEngine *)engine {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _engine = engine;
        _routes = [NSMutableArray array];
        _currentEvents = [NSMutableArray array];
    }
    return self;
}

- (void)loadView {
    NSView *root = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 1100, 640)];

    // Route list: fixed-width sidebar column that stretches to the full height
    // of the tab, with the action buttons aligned beneath it.
    NSScrollView *routeScroll = [[NSScrollView alloc] initWithFrame:NSZeroRect];
    routeScroll.translatesAutoresizingMaskIntoConstraints = NO;
    routeScroll.hasVerticalScroller = YES;
    routeScroll.autohidesScrollers = YES;
    routeScroll.borderType = NSBezelBorder;
    [routeScroll setAccessibilityIdentifier:@"routeTableScroll"];
    [root addSubview:routeScroll];

    NSTableView *table = [[NSTableView alloc] initWithFrame:NSZeroRect];
    NSTableColumn *c1 = [[NSTableColumn alloc] initWithIdentifier:@"name"];
    c1.title = OMLoc(@"missions.route");
    c1.width = 320;
    c1.resizingMask = NSTableColumnAutoresizingMask | NSTableColumnUserResizingMask;
    [table addTableColumn:c1];
    table.columnAutoresizingStyle = NSTableViewUniformColumnAutoresizingStyle;
    table.dataSource = self;
    table.delegate = self;
    table.usesAlternatingRowBackgroundColors = YES;
    table.rowSizeStyle = NSTableViewRowSizeStyleDefault;
    table.headerView = nil;
    routeScroll.documentView = table;
    _routeTable = table;
    _routeColumn = c1;
    [_routeTable setAccessibilityIdentifier:@"routeTable"];

    // Actions are grouped into two compact rows: file setup first, then
    // export/delete. Each row is aligned under the route list.
    NSButton *load = OMMissionActionButton(@"missions.load", @selector(loadRoute:), self);
    NSButton *save = OMMissionActionButton(@"missions.saveAs", @selector(saveRoute:), self);
    NSButton *importButton = OMMissionActionButton(@"missions.import", @selector(importRoute:), self);
    NSButton *exportButton = OMMissionActionButton(@"missions.export", @selector(exportRoute:), self);
    NSButton *deleteButton = OMMissionActionButton(@"missions.delete", @selector(deleteRoute:), self);
    _actionButtons = @[load, save, importButton, exportButton, deleteButton];

    NSStackView *firstRow = [NSStackView stackViewWithViews:@[load, save, importButton]];
    firstRow.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    firstRow.alignment = NSLayoutAttributeCenterY;
    firstRow.distribution = NSStackViewDistributionFill;
    firstRow.spacing = 8;
    firstRow.translatesAutoresizingMaskIntoConstraints = NO;
    [firstRow setAccessibilityIdentifier:@"missionActionRow1"];

    NSStackView *secondRow = [NSStackView stackViewWithViews:@[exportButton, deleteButton]];
    secondRow.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    secondRow.alignment = NSLayoutAttributeCenterY;
    secondRow.distribution = NSStackViewDistributionFill;
    secondRow.spacing = 8;
    secondRow.translatesAutoresizingMaskIntoConstraints = NO;
    [secondRow setAccessibilityIdentifier:@"missionActionRow2"];

    NSStackView *buttonStack = [NSStackView stackViewWithViews:@[firstRow, secondRow]];
    buttonStack.orientation = NSUserInterfaceLayoutOrientationVertical;
    buttonStack.alignment = NSLayoutAttributeLeading;
    buttonStack.distribution = NSStackViewDistributionFill;
    buttonStack.spacing = 8;
    buttonStack.translatesAutoresizingMaskIntoConstraints = NO;
    [buttonStack setAccessibilityIdentifier:@"missionActionButtons"];
    [root addSubview:buttonStack];

    // Detail + event table fill all remaining width and height.
    NSTextField *detail = [NSTextField labelWithString:OMLoc(@"missions.selectRoute")];
    detail.translatesAutoresizingMaskIntoConstraints = NO;
    detail.lineBreakMode = NSLineBreakByWordWrapping;
    detail.font = [NSFont systemFontOfSize:12];
    detail.textColor = [NSColor labelColor];
    _detailLabel = detail;
    _detailRow = -1;
    [root addSubview:detail];

    NSTableView *etable = [[NSTableView alloc] initWithFrame:NSZeroRect];
    NSTableColumn *ec1 = [[NSTableColumn alloc] initWithIdentifier:@"time"];
    ec1.title = OMLoc(@"missions.met");
    ec1.width = 90;
    ec1.resizingMask = NSTableColumnNoResizing;
    NSTableColumn *ec2 = [[NSTableColumn alloc] initWithIdentifier:@"name"];
    ec2.title = OMLoc(@"missions.event");
    ec2.width = 540;
    ec2.resizingMask = NSTableColumnAutoresizingMask | NSTableColumnUserResizingMask;
    [etable addTableColumn:ec1];
    [etable addTableColumn:ec2];
    etable.columnAutoresizingStyle = NSTableViewUniformColumnAutoresizingStyle;
    etable.dataSource = self;
    etable.delegate = self;
    etable.usesAlternatingRowBackgroundColors = YES;
    [etable setAccessibilityIdentifier:@"eventTable"];
    NSScrollView *eventScroll = [[NSScrollView alloc] initWithFrame:NSZeroRect];
    eventScroll.translatesAutoresizingMaskIntoConstraints = NO;
    eventScroll.documentView = etable;
    eventScroll.hasVerticalScroller = YES;
    eventScroll.autohidesScrollers = YES;
    eventScroll.borderType = NSBezelBorder;
    [eventScroll setAccessibilityIdentifier:@"eventTableScroll"];
    _eventTable = etable;
    _metColumn = ec1;
    _eventColumn = ec2;
    [root addSubview:eventScroll];

    [NSLayoutConstraint activateConstraints:@[
        [routeScroll.leadingAnchor constraintEqualToAnchor:root.leadingAnchor constant:16],
        [routeScroll.topAnchor constraintEqualToAnchor:root.topAnchor constant:16],
        [routeScroll.widthAnchor constraintEqualToConstant:340],
        [routeScroll.bottomAnchor constraintEqualToAnchor:buttonStack.topAnchor constant:-12],

        [buttonStack.leadingAnchor constraintEqualToAnchor:routeScroll.leadingAnchor],
        [buttonStack.trailingAnchor constraintEqualToAnchor:routeScroll.trailingAnchor],
        [buttonStack.bottomAnchor constraintEqualToAnchor:root.bottomAnchor constant:-16],
        [buttonStack.heightAnchor constraintEqualToConstant:72],
        [firstRow.heightAnchor constraintEqualToConstant:32],
        [secondRow.heightAnchor constraintEqualToConstant:32],

        [detail.leadingAnchor constraintEqualToAnchor:routeScroll.trailingAnchor constant:20],
        [detail.trailingAnchor constraintEqualToAnchor:root.trailingAnchor constant:-16],
        [detail.topAnchor constraintEqualToAnchor:root.topAnchor constant:16],

        [eventScroll.leadingAnchor constraintEqualToAnchor:detail.leadingAnchor],
        [eventScroll.trailingAnchor constraintEqualToAnchor:detail.trailingAnchor],
        [eventScroll.topAnchor constraintEqualToAnchor:detail.bottomAnchor constant:10],
        [eventScroll.bottomAnchor constraintEqualToAnchor:root.bottomAnchor constant:-16],
    ]];

    [root setAccessibilityElement:YES];
    [root setAccessibilityIdentifier:@"missionsView"];
    [root setAccessibilityRole:NSAccessibilityGroupRole];
    [root setAccessibilityLabel:OMLoc(@"missions.accessibility")];

    self.view = root;
    [self reloadRoutes];
}

- (void)applyLocalization {
    _routeColumn.title = OMLoc(@"missions.route");
    _metColumn.title = OMLoc(@"missions.met");
    _eventColumn.title = OMLoc(@"missions.event");
    NSArray<NSString *> *keys = @[@"missions.load", @"missions.saveAs", @"missions.import",
                                  @"missions.export", @"missions.delete"];
    for (NSInteger i = 0; i < (NSInteger)_actionButtons.count && i < (NSInteger)keys.count; i++) {
        NSButton *button = _actionButtons[i];
        button.title = OMLoc(keys[i]);
        OMStyleMissionActionButton(button);
    }
    [self.view setAccessibilityLabel:OMLoc(@"missions.accessibility")];
    [_routeTable reloadData];
    [self showDetailForRow:_detailRow];
}

- (void)reloadRoutes {
    [self reloadRoutesSelectingRow:0];
}

- (void)reloadRoutesSelectingRow:(NSInteger)row {
    [self.routes removeAllObjects];
    // Built-in preset first
    [self.routes addObject:[OMMission vostok1Preset]];
    [self.routes addObjectsFromArray:[OMRouteStore savedRoutes]];
    [_routeTable reloadData];
    [_eventTable reloadData];
    if (self.routes.count == 0) {
        [self showDetailForRow:-1];
        return;
    }
    NSInteger selected = MAX(0, MIN(row, (NSInteger)self.routes.count - 1));
    [_routeTable selectRowIndexes:[NSIndexSet indexSetWithIndex:selected] byExtendingSelection:NO];
    [_routeTable scrollRowToVisible:selected];
    [self showDetailForRow:selected];
}

- (OMMission *)selectedRoute {
    NSInteger row = _routeTable.selectedRow;
    if (row < 0 || row >= (NSInteger)self.routes.count) return nil;
    return self.routes[row];
}

- (NSString *)displayNameForRow:(NSInteger)row {
    if (row == 0) return OMLoc(@"missions.preset.name");
    if (row >= 0 && row < (NSInteger)self.routes.count) return self.routes[row].name;
    return @"";
}

#pragma mark - Actions

- (void)loadRoute:(id)sender {
    (void)sender;
    OMMission *m = [self selectedRoute];
    if (!m) return;
    if (m.elements == nil) {
        [self alert:OMLoc(@"missions.noElements")];
        return;
    }
    [self.engine loadMission:m];
    self.engine.clock.timeIntervalSince1970 = m.startDateIntervalSince1970;
    self.engine.clock.live = NO;
    self.engine.clock.playing = YES;
    [self.engine update];
}

- (void)saveRoute:(id)sender {
    (void)sender;
    OMMission *m = [self selectedRoute] ?: [self missionFromEngine];
    NSAlert *alert = [NSAlert new];
    alert.messageText = OMLoc(@"missions.saveTitle");
    alert.informativeText = OMLoc(@"missions.routeName");
    NSTextField *input = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 240, 24)];
    input.stringValue = [self displayNameForRow:_routeTable.selectedRow];
    alert.accessoryView = input;
    [alert addButtonWithTitle:OMLoc(@"common.save")];
    [alert addButtonWithTitle:OMLoc(@"common.cancel")];
    if ([alert runModal] == NSAlertFirstButtonReturn) {
        m.name = input.stringValue.length > 0 ? input.stringValue : OMLoc(@"missions.unnamed");
        [OMRouteStore saveRoute:m error:NULL];
        [self reloadRoutes];
    }
}

- (void)exportRoute:(id)sender {
    (void)sender;
    OMMission *m = [self selectedRoute];
    if (!m) return;
    NSSavePanel *panel = [NSSavePanel savePanel];
    panel.allowedContentTypes = @[[UTType typeWithIdentifier:@"com.sid.globusroute"] ?: [UTType typeWithIdentifier:@"public.json"]];
    panel.nameFieldStringValue = @"route.globusroute";
    if ([panel runModal] == NSModalResponseOK) {
        [OMRouteStore exportRoute:m toURL:panel.URL error:NULL];
    }
}

- (void)importRoute:(id)sender {
    (void)sender;
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    panel.allowedContentTypes = @[[UTType typeWithIdentifier:@"com.sid.globusroute"] ?: [UTType typeWithIdentifier:@"public.json"],
                                  [UTType typeWithIdentifier:@"public.json"]];
    panel.allowsMultipleSelection = NO;
    if ([panel runModal] == NSModalResponseOK) {
        OMMission *m = [OMRouteStore routeFromURL:panel.URL error:NULL];
        if (m) {
            [OMRouteStore saveRoute:m error:NULL];
            [self reloadRoutes];
        } else {
            [self alert:OMLoc(@"missions.badFile")];
        }
    }
}

- (void)deleteRoute:(id)sender {
    (void)sender;
    OMMission *m = [self selectedRoute];
    if (!m) return;
    NSInteger deletedRow = _routeTable.selectedRow;
    if (deletedRow == 0) {
        [self alert:OMLoc(@"missions.presetDelete")];
        return;
    }
    [OMRouteStore deleteRouteNamed:m.name error:NULL];
    // Highlight the row that moved into the deleted route's place: the one
    // immediately above it. The preset stays available at row zero.
    [self reloadRoutesSelectingRow:deletedRow - 1];
}

- (OMMission *)missionFromEngine {
    // Build a route from the engine's current configuration
    OMGlobusModel *gm = self.engine.globusModel;
    OMMission *m = [[OMMission alloc] init];
    m.name = OMLoc(@"missions.custom");
    m.startDateIntervalSince1970 = self.engine.clock.timeIntervalSince1970 - 660.0;
    m.elements = self.engine.mission.elements ?: [[OMOrbitalElements alloc] init];
    m.trackInclinationDeg = gm.configuration.inclinationDeg;
    m.trackPeriodMinutes = gm.configuration.effectivePeriodMinutes;
    m.trackLambda0Deg = gm.configuration.lambda0Deg;
    m.trackAlpha0Deg = gm.configuration.alpha0Deg;
    m.trackEpochOffsetSeconds = 660.0;
    m.launchSiteLatitudeDeg = self.engine.mission.launchSiteLatitudeDeg;
    m.launchSiteLongitudeDeg = self.engine.mission.launchSiteLongitudeDeg;
    m.landingSiteLatitudeDeg = self.engine.mission.landingSiteLatitudeDeg;
    m.landingSiteLongitudeDeg = self.engine.mission.landingSiteLongitudeDeg;
    m.events = self.engine.mission.events;
    return m;
}

- (void)alert:(NSString *)msg {
    NSAlert *a = [NSAlert new];
    a.messageText = msg;
    [a runModal];
}

#pragma mark - Tables

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView {
    if (tableView == _routeTable) return (NSInteger)self.routes.count;
    return (NSInteger)self.currentEvents.count;
}

- (NSView *)tableView:(NSTableView *)tableView viewForTableColumn:(NSTableColumn *)tableColumn row:(NSInteger)row {
    (void)tableColumn;
    NSString *text = @"";
    if (tableView == _routeTable) {
        NSString *name = [self displayNameForRow:row];
        text = (row == 0) ? [NSString stringWithFormat:@"★ %@", name] : name;
    } else {
        if (row >= (NSInteger)self.currentEvents.count) return nil;
        OMMissionEvent *e = self.currentEvents[row];
        NSInteger hh = (NSInteger)(e.timeFromStart / 3600);
        NSInteger mm = (NSInteger)(e.timeFromStart / 60) % 60;
        NSInteger ss = (NSInteger)e.timeFromStart % 60;
        text = [NSString stringWithFormat:@"%02ld:%02ld:%02ld  %@ — %@", (long)hh, (long)mm, (long)ss, e.name, e.detail];
    }
    NSTextField *cell = [tableView makeViewWithIdentifier:@"omcell" owner:self];
    if (!cell) {
        cell = [NSTextField labelWithString:@""];
        cell.identifier = @"omcell";
        cell.lineBreakMode = NSLineBreakByTruncatingTail;
    }
    cell.stringValue = text;
    cell.font = [NSFont systemFontOfSize:12];
    return cell;
}

- (void)tableViewSelectionDidChange:(NSNotification *)notification {
    NSTableView *tv = notification.object;
    if (tv == _routeTable) {
        [self showDetailForRow:tv.selectedRow];
    }
}

- (void)showDetailForRow:(NSInteger)row {
    _detailRow = row;
    [_currentEvents removeAllObjects];
    if (row >= 0 && row < (NSInteger)self.routes.count) {
        OMMission *m = self.routes[row];
        NSString *summary = (row == 0) ? OMLoc(@"missions.preset.summary") : m.summary;
        NSMutableString *s = [NSMutableString string];
        [s appendFormat:@"%@ — %@", [self displayNameForRow:row], summary];
        if (m.elements) {
            [s appendFormat:@"  %@",
             OMLocFormat(@"missions.orbitFormat",
                         m.elements.perigeeAltKm, m.elements.apogeeAltKm, m.elements.inclinationDeg,
                         m.elements.periodSeconds / 60.0)];
        }
        _detailLabel.stringValue = s;
        [_currentEvents addObjectsFromArray:m.events];
    } else {
        _detailLabel.stringValue = OMLoc(@"missions.selectRoute");
    }
    [_eventTable reloadData];
}

@end
