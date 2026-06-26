#import "OMMission.h"
#import "OMRouteTrack.h"
#import "OMSidereal.h"
#import "OMConstants.h"

static OMRouteWaypoint *OMWaypointForEvent(NSArray<OMRouteWaypoint *> *waypoints,
                                           NSString *eventName) {
    for (OMRouteWaypoint *w in waypoints) {
        if ([w.eventName isEqualToString:eventName]) return w;
    }
    return nil;
}

static double OMMETForEvent(NSArray<OMRouteWaypoint *> *waypoints,
                            NSString *eventName,
                            double fallback) {
    OMRouteWaypoint *w = OMWaypointForEvent(waypoints, eventName);
    return w ? w.metSeconds : fallback;
}

@implementation OMMissionEvent

- (instancetype)initWithName:(NSString *)name detail:(NSString *)detail timeFromStart:(double)t kind:(NSString *)kind {
    self = [super init];
    if (self) {
        _name = [name copy];
        _detail = [detail copy];
        _timeFromStart = t;
        _kind = [kind copy];
    }
    return self;
}

- (NSDictionary *)jsonRepresentation {
    return @{
        @"name": self.name ?: @"",
        @"detail": self.detail ?: @"",
        @"timeFromStart": @(self.timeFromStart),
        @"kind": self.kind ?: @"",
    };
}

@end

@implementation OMMission

- (double)durationSeconds {
    double d = 0;
    for (OMMissionEvent *e in self.events) d = MAX(d, e.timeFromStart);
    return d;
}

- (double)trackEpochIntervalSince1970 {
    return self.startDateIntervalSince1970 + self.trackEpochOffsetSeconds;
}

+ (instancetype)vostok1Preset {
    OMMission *m = [[self alloc] init];
    m.name = @"Vostok 1 — Yuri Gagarin (12 Apr 1961)";
    m.summary = @"First human orbital flight. 1 orbit, 108 min, callsign «Кедр».";

    // Launch 1961-04-12 06:07:00 UTC (Baikonur Site 1/5)
    NSCalendar *cal = [[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
    cal.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:0];
    NSDateComponents *c = [[NSDateComponents alloc] init];
    c.year = 1961; c.month = 4; c.day = 12;
    c.hour = 6; c.minute = 7; c.second = 0;
    m.startDateIntervalSince1970 = [cal dateFromComponents:c].timeIntervalSince1970;

    // Circular-track fit (see .config/AGENTS.md): insertion 06:18:00 UTC,
    // alpha0 = 73.7 deg at epoch, lambda0 = -2.9 deg, T = 89.34 min.
    m.trackInclinationDeg = 64.95;
    m.trackPeriodMinutes = 89.34;
    m.trackLambda0Deg = -2.9;
    m.trackAlpha0Deg = 73.7;
    m.trackEpochOffsetSeconds = 660.0;   // 06:18:00

    // Ground track and event timing come from the bundled GeoJSON resources.
    NSArray<OMRouteWaypoint *> *keyWaypoints = [OMRouteTrack vostok1KeyWaypoints] ?: @[];
    OMRouteTrack *routeTrack = [OMRouteTrack vostok1Track];
    OMRouteWaypoint *launch = OMWaypointForEvent(keyWaypoints, @"Launch");
    OMRouteWaypoint *landing = OMWaypointForEvent(keyWaypoints, @"Landing Site");
    m.groundTrackWaypoints = routeTrack.waypoints ?: keyWaypoints;
    m.launchSiteLatitudeDeg = launch ? launch.latitudeDeg : 45.9202;
    m.launchSiteLongitudeDeg = launch ? launch.longitudeDeg : 63.3423;
    m.landingSiteLatitudeDeg = landing ? landing.latitudeDeg : 51.2707;
    m.landingSiteLongitudeDeg = landing ? landing.longitudeDeg : 45.9973;
    double insertionMET = OMMETForEvent(keyWaypoints, @"Orbit Insertion", 660.0);
    double retrofireMET = OMMETForEvent(keyWaypoints, @"Retrofire Burn", 4680.0);
    double separationMET = OMMETForEvent(keyWaypoints, @"Reentry Separation", 5280.0);
    double landingMET = OMMETForEvent(keyWaypoints, @"Landing Site", 6480.0);

    m.elements = [[OMOrbitalElements alloc] init];
    m.elements.perigeeAltKm = 169.0;
    m.elements.apogeeAltKm = 327.0;
    m.elements.inclinationDeg = 64.95;
    // Inertial RAAN from the Earth-fixed node longitude at the node crossing
    // (most recent ascending crossing before insertion).
    double tAsc = m.trackEpochIntervalSince1970
                - (360.0 - m.trackAlpha0Deg) / 360.0 * m.trackPeriodMinutes * 60.0;
    m.elements.raanDeg = OMNorm360(m.trackLambda0Deg
                                   + [OMSidereal gmstDegreesForTimeIntervalSince1970:tAsc]);
    m.elements.argPerigeeDeg = 0.0;
    m.elements.meanAnomalyAtEpochDeg = m.trackAlpha0Deg;
    m.elements.epochIntervalSince1970 = m.trackEpochIntervalSince1970;

    NSMutableArray<OMMissionEvent *> *ev = [NSMutableArray array];
    [ev addObject:[[OMMissionEvent alloc] initWithName:@"ПУСК — Launch"
                                                detail:@"Vostok-K lifts off from Baikonur Site 1/5. «Поехали!»"
                                         timeFromStart:0.0
                                                  kind:@"launch"]];
    [ev addObject:[[OMMissionEvent alloc] initWithName:@"ВЫВОД НА ОРБИТУ — Orbital insertion"
                                                detail:@"Blok-E cutoff; orbit 169 x 327 km, i = 64.95°, T = 89.34 min."
                                         timeFromStart:insertionMET
                                                  kind:@"insertion"]];
    [ev addObject:[[OMMissionEvent alloc] initWithName:@"Status report received"
                                                detail:@"«I read you well. The flight is going…» — Zarya hears Gagarin."
                                         timeFromStart:OMMETForEvent(keyWaypoints, @"Descending Equator Crossing", 2460.0)
                                                  kind:@"telemetry"]];
    [ev addObject:[[OMMissionEvent alloc] initWithName:@"Sunrise over the Atlantic"
                                                detail:@"Daylight floods the cabin as Vostok 1 crosses the terminator."
                                         timeFromStart:3720.0
                                                  kind:@"telemetry"]];
    [ev addObject:[[OMMissionEvent alloc] initWithName:@"ТОРМОЖЕНИЕ — Retrofire"
                                                detail:@"TDU retrograde burn (42 s) over the Angola coast."
                                         timeFromStart:retrofireMET
                                                  kind:@"retrofire"]];
    [ev addObject:[[OMMissionEvent alloc] initWithName:@"Separation failure"
                                                detail:@"Instrument module stays attached by a wire bundle — wild gyrations over Egypt."
                                         timeFromStart:separationMET
                                                  kind:@"separation"]];
    [ev addObject:[[OMMissionEvent alloc] initWithName:@"Capsule lands"
                                                detail:@"The «шарик» lands near Smelovka, Saratov region."
                                         timeFromStart:landingMET
                                                  kind:@"landing"]];
    [ev addObject:[[OMMissionEvent alloc] initWithName:@"Gagarin ejects"
                                                detail:@"Ejection seat fires at 7 km altitude."
                                         timeFromStart:landingMET - 60.0
                                                  kind:@"ejection"]];
    [ev addObject:[[OMMissionEvent alloc] initWithName:@"Gagarin lands"
                                                detail:@"Touch-down by parachute 26 km SW of Engels. «Everything is OK!»"
                                         timeFromStart:landingMET
                                                  kind:@"landing"]];
    m.events = ev;
    return m;
}

- (NSDictionary *)jsonRepresentation {
    NSMutableArray *evs = [NSMutableArray array];
    for (OMMissionEvent *e in self.events) [evs addObject:[e jsonRepresentation]];
    NSMutableArray *waypoints = [NSMutableArray array];
    for (OMRouteWaypoint *w in self.groundTrackWaypoints) {
        [waypoints addObject:[w jsonRepresentation]];
    }
    return @{
        @"name": self.name ?: @"",
        @"summary": self.summary ?: @"",
        @"startDateIntervalSince1970": @(self.startDateIntervalSince1970),
        @"elements": [self.elements jsonRepresentation],
        @"trackInclinationDeg": @(self.trackInclinationDeg),
        @"trackPeriodMinutes": @(self.trackPeriodMinutes),
        @"trackLambda0Deg": @(self.trackLambda0Deg),
        @"trackAlpha0Deg": @(self.trackAlpha0Deg),
        @"trackEpochOffsetSeconds": @(self.trackEpochOffsetSeconds),
        @"launchSiteLatitudeDeg": @(self.launchSiteLatitudeDeg),
        @"launchSiteLongitudeDeg": @(self.launchSiteLongitudeDeg),
        @"landingSiteLatitudeDeg": @(self.landingSiteLatitudeDeg),
        @"landingSiteLongitudeDeg": @(self.landingSiteLongitudeDeg),
        @"groundTrackWaypoints": waypoints,
        @"events": evs,
    };
}

- (BOOL)loadFromJSON:(NSDictionary *)json {
    if (![json isKindOfClass:[NSDictionary class]]) return NO;
    NSDictionary *d = json;
    self.name = [d[@"name"] isKindOfClass:[NSString class]] ? d[@"name"] : @"Unnamed route";
    self.summary = [d[@"summary"] isKindOfClass:[NSString class]] ? d[@"summary"] : @"";
    self.startDateIntervalSince1970 = [d[@"startDateIntervalSince1970"] doubleValue];
    OMOrbitalElements *el = [[OMOrbitalElements alloc] init];
    if (![el loadFromJSON:d[@"elements"]]) el = nil;
    self.elements = el;
    self.trackInclinationDeg = [d[@"trackInclinationDeg"] doubleValue];
    self.trackPeriodMinutes = [d[@"trackPeriodMinutes"] doubleValue];
    self.trackLambda0Deg = [d[@"trackLambda0Deg"] doubleValue];
    self.trackAlpha0Deg = [d[@"trackAlpha0Deg"] doubleValue];
    self.trackEpochOffsetSeconds = [d[@"trackEpochOffsetSeconds"] doubleValue];
    self.launchSiteLatitudeDeg = [d[@"launchSiteLatitudeDeg"] doubleValue];
    self.launchSiteLongitudeDeg = [d[@"launchSiteLongitudeDeg"] doubleValue];
    self.landingSiteLatitudeDeg = [d[@"landingSiteLatitudeDeg"] doubleValue];
    self.landingSiteLongitudeDeg = [d[@"landingSiteLongitudeDeg"] doubleValue];

    NSMutableArray<OMRouteWaypoint *> *waypoints = [NSMutableArray array];
    NSArray *rawWaypoints = d[@"groundTrackWaypoints"];
    if ([rawWaypoints isKindOfClass:[NSArray class]]) {
        for (id raw in rawWaypoints) {
            OMRouteWaypoint *w = [OMRouteWaypoint waypointFromJSON:raw];
            if (w) [waypoints addObject:w];
        }
    }
    self.groundTrackWaypoints = waypoints.count ? waypoints : nil;

    NSMutableArray<OMMissionEvent *> *evs = [NSMutableArray array];
    NSArray *raw = d[@"events"];
    if ([raw isKindOfClass:[NSArray class]]) {
        for (NSDictionary *e in raw) {
            if (![e isKindOfClass:[NSDictionary class]]) continue;
            [evs addObject:[[OMMissionEvent alloc] initWithName:[e[@"name"] isKindOfClass:[NSString class]] ? e[@"name"] : @""
                                                         detail:[e[@"detail"] isKindOfClass:[NSString class]] ? e[@"detail"] : @""
                                                  timeFromStart:[e[@"timeFromStart"] doubleValue]
                                                           kind:[e[@"kind"] isKindOfClass:[NSString class]] ? e[@"kind"] : @""]];
        }
    }
    self.events = evs;
    return YES;
}

@end
