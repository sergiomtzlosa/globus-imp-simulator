#import "OMRouteTrack.h"

@implementation OMRouteWaypoint

- (instancetype)initWithMET:(double)metSeconds
                latitudeDeg:(double)latitudeDeg
                longitudeDeg:(double)longitudeDeg {
    return [self initWithMET:metSeconds
                 latitudeDeg:latitudeDeg
                 longitudeDeg:longitudeDeg
         unwrappedLongitudeDeg:longitudeDeg
                   altitudeKm:0.0
                    eventName:nil];
}

- (instancetype)initWithMET:(double)metSeconds
                latitudeDeg:(double)latitudeDeg
                longitudeDeg:(double)longitudeDeg
        unwrappedLongitudeDeg:(double)unwrappedLongitudeDeg
                  altitudeKm:(double)altitudeKm
                   eventName:(NSString *)eventName {
    self = [super init];
    if (self) {
        _metSeconds = metSeconds;
        _latitudeDeg = latitudeDeg;
        _longitudeDeg = OMNorm180(longitudeDeg);
        _unwrappedLongitudeDeg = unwrappedLongitudeDeg;
        _altitudeKm = MAX(0.0, altitudeKm);
        _eventName = [eventName copy];
    }
    return self;
}

- (NSDictionary *)jsonRepresentation {
    NSMutableDictionary *d = [NSMutableDictionary dictionaryWithDictionary:@{
        @"metSeconds": @(self.metSeconds),
        @"latitude": @(self.latitudeDeg),
        @"longitude": @(self.longitudeDeg),
        @"lonUnwrapped": @(self.unwrappedLongitudeDeg),
        @"altKm": @(self.altitudeKm),
    }];
    if (self.eventName) d[@"event"] = self.eventName;
    return d;
}

+ (instancetype)waypointFromJSON:(id)json {
    if (![json isKindOfClass:[NSDictionary class]]) return nil;
    NSDictionary *d = json;
    if (!d[@"metSeconds"] || !d[@"latitude"] || !d[@"longitude"]) return nil;
    double wrapped = [d[@"longitude"] doubleValue];
    double unwrapped = d[@"lonUnwrapped"] ? [d[@"lonUnwrapped"] doubleValue] : wrapped;
    NSString *event = [d[@"event"] isKindOfClass:[NSString class]] ? d[@"event"] : nil;
    return [[self alloc] initWithMET:[d[@"metSeconds"] doubleValue]
                         latitudeDeg:[d[@"latitude"] doubleValue]
                         longitudeDeg:wrapped
                 unwrappedLongitudeDeg:unwrapped
                           altitudeKm:[d[@"altKm"] doubleValue]
                            eventName:event];
}

@end

static NSData *OMRouteJSONData(NSString *name) {
    NSURL *url = [[NSBundle mainBundle] URLForResource:name withExtension:@"json"];
    if (!url) url = [[NSBundle bundleForClass:[OMRouteTrack class]] URLForResource:name withExtension:@"json"];
    return url ? [NSData dataWithContentsOfURL:url] : nil;
}

static NSDictionary *OMRouteJSONObject(NSString *name) {
    NSData *data = OMRouteJSONData(name);
    if (!data) return nil;
    NSDictionary *root = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    return [root isKindOfClass:[NSDictionary class]] ? root : nil;
}

static double OMUTCSeconds(NSString *text) {
    NSArray<NSString *> *parts = [text componentsSeparatedByString:@":"];
    if (parts.count < 2) return NAN;
    return [parts[0] doubleValue] * 3600.0 + [parts[1] doubleValue] * 60.0;
}

static double OMMETFromUTC(NSString *utc, NSString *startUTC) {
    double t = OMUTCSeconds(utc);
    double start = OMUTCSeconds(startUTC);
    if (!isfinite(t) || !isfinite(start)) return NAN;
    double met = t - start;
    if (met < -12.0 * 3600.0) met += 24.0 * 3600.0;
    if (met > 12.0 * 3600.0) met -= 24.0 * 3600.0;
    return met;
}

static OMVec3 OMRouteSlerp(OMVec3 a, OMVec3 b, double u) {
    a = OMVec3Normalize(a);
    b = OMVec3Normalize(b);
    double dot = MAX(-1.0, MIN(1.0, OMVec3Dot(a, b)));
    if (dot > 0.999999) return OMVec3Normalize(OMVec3Make(a.x + (b.x - a.x) * u,
                                                          a.y + (b.y - a.y) * u,
                                                          a.z + (b.z - a.z) * u));
    if (dot < -0.999999) {
        OMVec3 axis = OMVec3Cross(a, OMVec3Make(0, 1, 0));
        if (OMVec3Length(axis) < 1e-6) axis = OMVec3Cross(a, OMVec3Make(1, 0, 0));
        axis = OMVec3Normalize(axis);
        double angle = M_PI * u;
        double c = cos(angle), s = sin(angle);
        return OMVec3Make(a.x * c + axis.x * s, a.y * c + axis.y * s, a.z * c + axis.z * s);
    }
    double omega = acos(dot);
    double sinOmega = sin(omega);
    double wa = sin((1.0 - u) * omega) / sinOmega;
    double wb = sin(u * omega) / sinOmega;
    return OMVec3Normalize(OMVec3Make(a.x * wa + b.x * wb,
                                      a.y * wa + b.y * wb,
                                      a.z * wa + b.z * wb));
}

@interface OMRouteTrack ()
@property (nonatomic, copy) NSArray<OMRouteWaypoint *> *waypoints;
+ (nullable NSArray<OMRouteWaypoint *> *)interpolatedWaypoints;
+ (nullable NSArray<OMRouteWaypoint *> *)globusWaypoints;
+ (nullable NSDictionary<NSNumber *, NSDictionary *> *)globusSamplesByMinute;
+ (void)mergeGlobusValuesIntoWaypoints:(NSMutableArray<OMRouteWaypoint *> *)waypoints;
@end

@implementation OMRouteTrack

+ (instancetype)vostok1Track {
    NSMutableArray<OMRouteWaypoint *> *waypoints = [[self interpolatedWaypoints] mutableCopy];
    if (!waypoints) {
        waypoints = [[self globusWaypoints] mutableCopy];
    }
    if (!waypoints) {
        return [[self alloc] initWithWaypoints:[self vostok1KeyWaypoints] ?: @[]];
    }
    [self mergeGlobusValuesIntoWaypoints:waypoints];
    return [[self alloc] initWithWaypoints:waypoints];
}

+ (NSArray<OMRouteWaypoint *> *)vostok1KeyWaypoints {
    NSDictionary *root = OMRouteJSONObject(@"route");
    NSArray *features = root[@"features"];
    if (![features isKindOfClass:[NSArray class]]) return nil;

    NSString *startUTC = nil;
    NSMutableArray<NSDictionary *> *pointFeatures = [NSMutableArray array];
    for (id raw in features) {
        if (![raw isKindOfClass:[NSDictionary class]]) continue;
        NSDictionary *feature = raw;
        NSDictionary *props = feature[@"properties"];
        NSDictionary *geometry = feature[@"geometry"];
        if (![props isKindOfClass:[NSDictionary class]] ||
            ![geometry isKindOfClass:[NSDictionary class]]) continue;
        if ([props[@"start_utc"] isKindOfClass:[NSString class]] && !startUTC) {
            startUTC = props[@"start_utc"];
        }
        if ([geometry[@"type"] isEqualToString:@"Point"] &&
            [props[@"time_utc"] isKindOfClass:[NSString class]] &&
            props[@"latitude"] && props[@"longitude"]) {
            [pointFeatures addObject:props];
        }
    }
    if (!startUTC) startUTC = pointFeatures.firstObject[@"time_utc"];
    [pointFeatures sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        NSInteger orderA = [a[@"order"] integerValue];
        NSInteger orderB = [b[@"order"] integerValue];
        if (orderA != orderB) return orderA < orderB ? NSOrderedAscending : NSOrderedDescending;
        return [@(OMUTCSeconds(a[@"time_utc"])) compare:@(OMUTCSeconds(b[@"time_utc"]))];
    }];

    NSMutableArray<OMRouteWaypoint *> *waypoints = [NSMutableArray array];
    for (NSDictionary *props in pointFeatures) {
        double met = OMMETFromUTC(props[@"time_utc"], startUTC);
        if (!isfinite(met)) continue;
        NSString *event = [props[@"event"] isKindOfClass:[NSString class]] ? props[@"event"] : nil;
        double lon = [props[@"longitude"] doubleValue];
        [waypoints addObject:[[OMRouteWaypoint alloc] initWithMET:met
                                                      latitudeDeg:[props[@"latitude"] doubleValue]
                                                      longitudeDeg:lon
                                              unwrappedLongitudeDeg:lon
                                                        altitudeKm:0.0
                                                         eventName:event]];
    }
    return waypoints.count >= 2 ? waypoints : nil;
}

+ (NSArray<OMRouteWaypoint *> *)interpolatedWaypoints {
    NSDictionary *root = OMRouteJSONObject(@"route-interpolated");
    NSArray *features = root[@"features"];
    if (![features isKindOfClass:[NSArray class]]) return nil;

    NSArray *coordinates = nil;
    double interval = [root[@"properties"][@"interval_seconds"] doubleValue];
    for (NSDictionary *feature in features) {
        if (![feature isKindOfClass:[NSDictionary class]]) continue;
        NSDictionary *geometry = feature[@"geometry"];
        NSDictionary *props = feature[@"properties"];
        if ([geometry[@"type"] isEqualToString:@"LineString"] &&
            [geometry[@"coordinates"] isKindOfClass:[NSArray class]]) {
            coordinates = geometry[@"coordinates"];
            if ([props[@"interval_seconds"] doubleValue] > 0) {
                interval = [props[@"interval_seconds"] doubleValue];
            }
        }
    }
    if (coordinates.count < 2 || interval <= 0) return nil;

    NSMutableArray<OMRouteWaypoint *> *waypoints = [NSMutableArray array];
    for (NSUInteger i = 0; i < coordinates.count; i++) {
        id pair = coordinates[i];
        if (![pair isKindOfClass:[NSArray class]] || ((NSArray *)pair).count < 2) continue;
        double lon = [((NSArray *)pair)[0] doubleValue];
        [waypoints addObject:[[OMRouteWaypoint alloc] initWithMET:(double)i * interval
                                                      latitudeDeg:[((NSArray *)pair)[1] doubleValue]
                                                      longitudeDeg:lon
                                              unwrappedLongitudeDeg:lon
                                                        altitudeKm:0.0
                                                         eventName:nil]];
    }
    return waypoints.count >= 2 ? waypoints : nil;
}

+ (NSDictionary<NSNumber *, NSDictionary *> *)globusSamplesByMinute {
    NSDictionary *root = OMRouteJSONObject(@"globus");
    NSArray *track = root[@"track"];
    if (![track isKindOfClass:[NSArray class]]) return nil;
    NSMutableDictionary *samples = [NSMutableDictionary dictionary];
    for (NSDictionary *entry in track) {
        if (![entry isKindOfClass:[NSDictionary class]] || !entry[@"min"]) continue;
        samples[entry[@"min"]] = entry;
    }
    return samples.count ? samples : nil;
}

+ (NSArray<OMRouteWaypoint *> *)globusWaypoints {
    NSDictionary<NSNumber *, NSDictionary *> *samples = [self globusSamplesByMinute];
    if (!samples) return nil;
    NSMutableArray<OMRouteWaypoint *> *waypoints = [NSMutableArray array];
    for (NSNumber *minute in [[samples allKeys] sortedArrayUsingSelector:@selector(compare:)]) {
        NSDictionary *entry = samples[minute];
        double lon = [entry[@"lon"] doubleValue];
        [waypoints addObject:[[OMRouteWaypoint alloc] initWithMET:[minute doubleValue] * 60.0
                                                      latitudeDeg:[entry[@"lat"] doubleValue]
                                                      longitudeDeg:lon
                                              unwrappedLongitudeDeg:[entry[@"lon_unwrapped"] doubleValue]
                                                        altitudeKm:[entry[@"alt_km"] doubleValue]
                                                         eventName:nil]];
    }
    return waypoints;
}

+ (void)mergeGlobusValuesIntoWaypoints:(NSMutableArray<OMRouteWaypoint *> *)waypoints {
    NSDictionary<NSNumber *, NSDictionary *> *samples = [self globusSamplesByMinute];
    if (!samples || waypoints.count < 2) return;

    double step = MAX(1.0, waypoints[1].metSeconds - waypoints[0].metSeconds);
    NSArray<NSNumber *> *minutes = [[samples allKeys] sortedArrayUsingSelector:@selector(compare:)];
    for (OMRouteWaypoint *waypoint in waypoints) {
        double minute = waypoint.metSeconds / step;
        NSInteger lo = [minutes.firstObject integerValue];
        NSInteger hi = [minutes.lastObject integerValue];
        for (NSNumber *m in minutes) {
            if (m.integerValue <= minute) lo = m.integerValue;
            if (m.integerValue >= minute) { hi = m.integerValue; break; }
        }
        NSDictionary *a = samples[@(lo)];
        NSDictionary *b = samples[@(hi)];
        double u = (hi == lo) ? 0.0 : OMClamp01((minute - lo) / (double)(hi - lo));
        double unwrappedA = a[@"lon_unwrapped"] ? [a[@"lon_unwrapped"] doubleValue] : waypoint.longitudeDeg;
        double unwrappedB = b[@"lon_unwrapped"] ? [b[@"lon_unwrapped"] doubleValue] : waypoint.longitudeDeg;
        double altA = a[@"alt_km"] ? [a[@"alt_km"] doubleValue] : 0.0;
        double altB = b[@"alt_km"] ? [b[@"alt_km"] doubleValue] : 0.0;
        waypoint.unwrappedLongitudeDeg = unwrappedA + (unwrappedB - unwrappedA) * u;
        waypoint.altitudeKm = MAX(0.0, altA + (altB - altA) * u);
    }
}

- (instancetype)initWithWaypoints:(NSArray<OMRouteWaypoint *> *)waypoints {
    self = [super init];
    if (self) {
        NSArray *sorted = [waypoints sortedArrayUsingComparator:^NSComparisonResult(OMRouteWaypoint *a, OMRouteWaypoint *b) {
            if (a.metSeconds < b.metSeconds) return NSOrderedAscending;
            if (a.metSeconds > b.metSeconds) return NSOrderedDescending;
            return NSOrderedSame;
        }];
        _waypoints = [sorted copy];
    }
    return self;
}

- (double)startMET {
    return self.waypoints.firstObject.metSeconds;
}

- (double)endMET {
    return self.waypoints.lastObject.metSeconds;
}

- (void)subpointAtMET:(double)met
          latitudeDeg:(double *)latDeg
          longitudeDeg:(double *)lonDeg
 unwrappedLongitudeDeg:(double *)unwrappedLonDeg
          altitudeKm:(double *)altKm {
    NSUInteger count = self.waypoints.count;
    if (count == 0) {
        if (latDeg) *latDeg = 0;
        if (lonDeg) *lonDeg = 0;
        if (unwrappedLonDeg) *unwrappedLonDeg = 0;
        if (altKm) *altKm = 0;
        return;
    }
    if (met <= self.startMET) {
        OMRouteWaypoint *w = self.waypoints.firstObject;
        if (latDeg) *latDeg = w.latitudeDeg;
        if (lonDeg) *lonDeg = w.longitudeDeg;
        if (unwrappedLonDeg) *unwrappedLonDeg = w.unwrappedLongitudeDeg;
        if (altKm) *altKm = w.altitudeKm;
        return;
    }
    if (met >= self.endMET) {
        OMRouteWaypoint *w = self.waypoints.lastObject;
        if (latDeg) *latDeg = w.latitudeDeg;
        if (lonDeg) *lonDeg = w.longitudeDeg;
        if (unwrappedLonDeg) *unwrappedLonDeg = w.unwrappedLongitudeDeg;
        if (altKm) *altKm = w.altitudeKm;
        return;
    }

    NSUInteger lo = 0, hi = count - 1;
    while (hi - lo > 1) {
        NSUInteger mid = (lo + hi) / 2;
        if (self.waypoints[mid].metSeconds <= met) lo = mid;
        else hi = mid;
    }
    OMRouteWaypoint *a = self.waypoints[lo];
    OMRouteWaypoint *b = self.waypoints[hi];
    double span = MAX(1e-9, b.metSeconds - a.metSeconds);
    double u = OMClamp01((met - a.metSeconds) / span);

    OMVec3 d = OMRouteSlerp(OMDirectionForLatLonDeg(a.latitudeDeg, a.longitudeDeg),
                            OMDirectionForLatLonDeg(b.latitudeDeg, b.longitudeDeg), u);
    if (latDeg) *latDeg = OMAsinDeg(d.y);
    if (lonDeg) *lonDeg = OMNorm180(OMAtan2Deg(d.z, d.x));
    if (unwrappedLonDeg) *unwrappedLonDeg = a.unwrappedLongitudeDeg + (b.unwrappedLongitudeDeg - a.unwrappedLongitudeDeg) * u;
    if (altKm) *altKm = a.altitudeKm + (b.altitudeKm - a.altitudeKm) * u;
}

- (NSArray<NSValue *> *)pointsFromMET:(double)startMET
                                toMET:(double)endMET
                          stepSeconds:(double)stepSeconds {
    if (stepSeconds <= 0 || self.waypoints.count < 2) return @[];
    double from = MAX(startMET, self.startMET);
    double to = MIN(endMET, self.endMET);
    if (to < from) return @[];

    NSMutableArray<NSValue *> *points = [NSMutableArray array];
    double met = from;
    while (met <= to + 1e-9) {
        OMRoutePoint point;
        point.metSeconds = met;
        [self subpointAtMET:met
               latitudeDeg:&point.latitudeDeg
               longitudeDeg:&point.longitudeDeg
       unwrappedLongitudeDeg:&point.unwrappedLongitudeDeg
               altitudeKm:&point.altitudeKm];
        [points addObject:[NSValue valueWithBytes:&point objCType:@encode(OMRoutePoint)]];
        met += stepSeconds;
    }
    if (points.count == 0 || met - stepSeconds < to - 1e-9) {
        OMRoutePoint point;
        point.metSeconds = to;
        [self subpointAtMET:to
               latitudeDeg:&point.latitudeDeg
               longitudeDeg:&point.longitudeDeg
       unwrappedLongitudeDeg:&point.unwrappedLongitudeDeg
               altitudeKm:&point.altitudeKm];
        [points addObject:[NSValue valueWithBytes:&point objCType:@encode(OMRoutePoint)]];
    }
    return points;
}

@end
