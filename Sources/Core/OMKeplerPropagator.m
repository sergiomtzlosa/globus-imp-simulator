#import "OMKeplerPropagator.h"

@implementation OMOrbitalElements

- (instancetype)init {
    self = [super init];
    if (self) {
        _perigeeAltKm = 169;
        _apogeeAltKm = 327;
        _inclinationDeg = 64.95;
        _raanDeg = 0;
        _argPerigeeDeg = 0;
        _meanAnomalyAtEpochDeg = 0;
        _epochIntervalSince1970 = 0;
    }
    return self;
}

- (double)semiMajorAxisKm {
    return OMEarthRadiusKm + (self.perigeeAltKm + self.apogeeAltKm) / 2.0;
}

- (double)eccentricity {
    double a = self.semiMajorAxisKm;
    return a > 0 ? (self.apogeeAltKm - self.perigeeAltKm) / (2.0 * a) : 0;
}

- (double)periodSeconds {
    double a = self.semiMajorAxisKm;
    return 2.0 * M_PI * sqrt(a * a * a / OMEarthMu);
}

- (NSDictionary *)jsonRepresentation {
    return @{
        @"perigeeAltKm": @(self.perigeeAltKm),
        @"apogeeAltKm": @(self.apogeeAltKm),
        @"inclinationDeg": @(self.inclinationDeg),
        @"raanDeg": @(self.raanDeg),
        @"argPerigeeDeg": @(self.argPerigeeDeg),
        @"meanAnomalyAtEpochDeg": @(self.meanAnomalyAtEpochDeg),
        @"epochIntervalSince1970": @(self.epochIntervalSince1970),
    };
}

- (BOOL)loadFromJSON:(NSDictionary *)json {
    if (![json isKindOfClass:[NSDictionary class]]) return NO;
    NSDictionary *d = json;
    _perigeeAltKm = [d[@"perigeeAltKm"] doubleValue];
    _apogeeAltKm = [d[@"apogeeAltKm"] doubleValue];
    _inclinationDeg = [d[@"inclinationDeg"] doubleValue];
    _raanDeg = [d[@"raanDeg"] doubleValue];
    _argPerigeeDeg = [d[@"argPerigeeDeg"] doubleValue];
    _meanAnomalyAtEpochDeg = [d[@"meanAnomalyAtEpochDeg"] doubleValue];
    _epochIntervalSince1970 = [d[@"epochIntervalSince1970"] doubleValue];
    return YES;
}

@end

@implementation OMKeplerPropagator

// Solve Kepler's equation M = E - e*sin(E) with Newton iteration.
static double OMKeplerSolveE(double M, double e) {
    double E = M;
    for (int i = 0; i < 8; i++) {
        double f = E - e * sin(E) - M;
        double fp = 1.0 - e * cos(E);
        double dE = f / fp;
        E -= dE;
        if (fabs(dE) < 1e-12) break;
    }
    return E;
}

+ (OMVec3)eciPositionKmForElements:(OMOrbitalElements *)el
          timeIntervalSince1970:(double)t {
    double a = el.semiMajorAxisKm;
    double e = el.eccentricity;
    double n = sqrt(OMEarthMu / (a * a * a));                 // rad/s
    double M = OMDegToRad(el.meanAnomalyAtEpochDeg) + n * (t - el.epochIntervalSince1970);
    M = fmod(M, 2.0 * M_PI);
    double E = OMKeplerSolveE(M, e);
    double nu = atan2(sqrt(1.0 - e * e) * sin(E), cos(E) - e);
    double r = a * (1.0 - e * cos(E));
    double u = OMDegToRad(el.argPerigeeDeg) + nu;             // argument of latitude
    double iRad = OMDegToRad(el.inclinationDeg);
    double oRad = OMDegToRad(el.raanDeg);

    double cu = cos(u), su = sin(u);
    double co = cos(oRad), so = sin(oRad);
    double ci = cos(iRad), si = sin(iRad);

    OMVec3 p;
    p.x = r * (co * cu - so * su * ci);
    p.y = r * (so * cu + co * su * ci);
    p.z = r * (su * si);
    return p;
}

+ (NSArray<NSValue *> *)eciOrbitPathKmForElements:(OMOrbitalElements *)el sampleCount:(NSInteger)count {
    NSMutableArray<NSValue *> *path = [NSMutableArray arrayWithCapacity:count];
    if (count < 2) count = 2;
    double period = el.periodSeconds;
    for (NSInteger k = 0; k < count; k++) {
        double t = el.epochIntervalSince1970 + period * (double)k / (double)(count - 1);
        OMVec3 p = [self eciPositionKmForElements:el timeIntervalSince1970:t];
        [path addObject:[NSValue valueWithBytes:&p objCType:@encode(OMVec3)]];
    }
    return path;
}

@end
