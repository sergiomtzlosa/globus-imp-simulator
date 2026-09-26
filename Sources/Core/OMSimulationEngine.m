#import "OMSimulationEngine.h"
#import "OMSimulationClock.h"
#import "OMCircularTrack.h"
#import "OMKeplerPropagator.h"
#import "OMRouteTrack.h"
#import "OMSidereal.h"

@interface OMSimulationEngine ()
@property (nonatomic, strong) OMCircularTrack *track;
@property (nonatomic, strong, readwrite, nullable) OMRouteTrack *routeTrack;
@property (nonatomic, strong) NSTimer *timer;
@property (nonatomic, assign) OMVec3 eciPositionKm;
@property (nonatomic, assign, readwrite) double keplerLatitudeDeg;
@property (nonatomic, assign, readwrite) double keplerLongitudeDeg;
@property (nonatomic, assign, readwrite) double keplerAltitudeKm;
@property (nonatomic, assign, readwrite) double sunLatitudeDeg;
@property (nonatomic, assign, readwrite) double sunLongitudeDeg;
@property (nonatomic, assign, readwrite) BOOL retrofireActive;
@property (nonatomic, strong, nullable) NSString *lastEventKind;
@property (nonatomic, assign) NSInteger firedEventCount;
@property (nonatomic, assign) BOOL landingModeActive;
@end

@implementation OMSimulationEngine

NSString * const OMEngineDidUpdateNotification = @"OMEngineDidUpdateNotification";
NSString * const OMEngineEventFiredNotification = @"OMEngineEventFiredNotification";
NSString * const OMEngineDidResetNotification = @"OMEngineDidResetNotification";

static double OMSmoothstep(double u) {
    u = MAX(0.0, MIN(1.0, u));
    return u * u * (3.0 - 2.0 * u);
}

static double OMEventMET(OMMission *mission, NSString *kind) {
    for (OMMissionEvent *event in mission.events) {
        if ([event.kind isEqualToString:kind]) return event.timeFromStart;
    }
    return NAN;
}

static double OMLerpDegrees(double a, double b, double u) {
    return OMNorm180(a + OMNorm180(b - a) * u);
}

static OMVec3 OMECIForSite(double latDeg, double lonDeg, double altKm, double t) {
    double lat = OMDegToRad(latDeg);
    double ra = OMDegToRad(lonDeg + [OMSidereal gmstDegreesForTimeIntervalSince1970:t]);
    double r = OMEarthRadiusKm + altKm;
    return OMVec3Make(r * cos(lat) * cos(ra),
                      r * cos(lat) * sin(ra),
                      r * sin(lat));
}

static OMVec3 OMLerpVec3(OMVec3 a, OMVec3 b, double u) {
    return OMVec3Make(a.x + (b.x - a.x) * u,
                      a.y + (b.y - a.y) * u,
                      a.z + (b.z - a.z) * u);
}

// Great-circle interpolation between two ECI directions. A straight Cartesian
// lerp would cut through the Earth during ascent and re-entry; this keeps the
// craft above the surface while still joining the site to the orbital arc.
static OMVec3 OMSlerpDirection(OMVec3 from, OMVec3 to, double u) {
    OMVec3 a = OMVec3Normalize(from);
    OMVec3 b = OMVec3Normalize(to);
    double dot = MAX(-1.0, MIN(1.0, OMVec3Dot(a, b)));
    if (dot > 0.999999) {
        return OMVec3Normalize(OMLerpVec3(a, b, u));
    }
    if (dot < -0.999999) {
        OMVec3 axis = OMVec3Cross(a, OMVec3Make(0, 0, 1));
        if (OMVec3Length(axis) < 1e-6) axis = OMVec3Cross(a, OMVec3Make(0, 1, 0));
        axis = OMVec3Normalize(axis);
        double angle = M_PI * u;
        double c = cos(angle), s = sin(angle);
        return OMVec3Make(a.x * c + axis.x * s,
                          a.y * c + axis.y * s,
                          a.z * c + axis.z * s);
    }
    double omega = acos(dot);
    double sinOmega = sin(omega);
    double wa = sin((1.0 - u) * omega) / sinOmega;
    double wb = sin(u * omega) / sinOmega;
    return OMVec3Normalize(OMVec3Make(a.x * wa + b.x * wb,
                                      a.y * wa + b.y * wb,
                                      a.z * wa + b.z * wb));
}

static OMVec3 OMPositionAlongDirection(OMVec3 direction, double altitudeKm) {
    return OMVec3Scale(direction, OMEarthRadiusKm + MAX(0.0, altitudeKm));
}

static void OMGeodeticForECI(OMVec3 p, double t, double *latDeg, double *lonDeg, double *altKm) {
    double r = OMVec3Length(p);
    if (latDeg) *latDeg = OMAsinDeg(p.z / r);
    if (lonDeg) *lonDeg = OMNorm180(OMAtan2Deg(p.y, p.x)
                                    - [OMSidereal gmstDegreesForTimeIntervalSince1970:t]);
    if (altKm) *altKm = r - OMEarthRadiusKm;
}

// The atmosphere/ascent and reentry legs are not Keplerian. Blend the launch
// and landing sites with the orbital arc so the guided route starts at
// Baikonur and finishes at Saratov instead of extrapolating an orbit into
// the ground track at both ends.
static OMVec3 OMRoutePosition(OMMission *mission, OMRouteTrack *track, double t, double met) {
    // The bundled Globus track is authoritative when present: same lat/lon and
    // altitude samples feed the 2D globe, the 3D inset and the Earth scene.
    if (track) {
        double lat = 0, lon = 0, unwrapped = 0, alt = 0;
        [track subpointAtMET:met latitudeDeg:&lat longitudeDeg:&lon
      unwrappedLongitudeDeg:&unwrapped altitudeKm:&alt];
        return OMECIForSite(lat, lon, alt, t);
    }

    double insertion = OMEventMET(mission, @"insertion");
    double retrofire = OMEventMET(mission, @"retrofire");
    double landing = OMEventMET(mission, @"landing");
    if (!isfinite(insertion)) insertion = mission.trackEpochOffsetSeconds;
    if (!isfinite(retrofire)) retrofire = mission.durationSeconds - 1333.0;
    if (!isfinite(landing)) landing = mission.durationSeconds;
    insertion = MAX(1.0, insertion);
    retrofire = MAX(insertion + 1.0, retrofire);
    landing = MAX(retrofire + 1.0, landing);

    OMVec3 launchSite = OMECIForSite(mission.launchSiteLatitudeDeg,
                                     mission.launchSiteLongitudeDeg, 0.0, t);
    OMVec3 landingSite = OMECIForSite(mission.landingSiteLatitudeDeg,
                                      mission.landingSiteLongitudeDeg, 0.0, t);

    if (met <= insertion) {
        OMVec3 orbit = [OMKeplerPropagator eciPositionKmForElements:mission.elements
                                timeIntervalSince1970:mission.startDateIntervalSince1970 + insertion];
        double u = OMSmoothstep(met / insertion);
        double orbitAlt = MAX(0.0, OMVec3Length(orbit) - OMEarthRadiusKm);
        return OMPositionAlongDirection(OMSlerpDirection(launchSite, orbit, u), orbitAlt * u);
    }
    if (met <= retrofire) {
        return [OMKeplerPropagator eciPositionKmForElements:mission.elements
                                   timeIntervalSince1970:t];
    }
    if (met <= landing) {
        OMVec3 orbit = [OMKeplerPropagator eciPositionKmForElements:mission.elements
                                timeIntervalSince1970:mission.startDateIntervalSince1970 + retrofire];
        double u = OMSmoothstep((met - retrofire) / (landing - retrofire));
        double orbitAlt = MAX(0.0, OMVec3Length(orbit) - OMEarthRadiusKm);
        return OMPositionAlongDirection(OMSlerpDirection(orbit, landingSite, u), orbitAlt * (1.0 - u));
    }
    return landingSite;
}

- (instancetype)initWithMission:(OMMission *)mission {
    self = [super init];
    if (self) {
        _clock = [[OMSimulationClock alloc] initWithTimeIntervalSince1970:[NSDate date].timeIntervalSince1970];
        _globusModel = [[OMGlobusModel alloc] initWithConfiguration:[OMGlobusConfiguration defaultConfiguration]];
        [self loadMission:mission ?: [OMMission vostok1Preset]];
        _clock.timeIntervalSince1970 = _mission.startDateIntervalSince1970;
    }
    return self;
}

- (void)loadMission:(OMMission *)mission {
    self.mission = mission;
    // A new route starts with the calibration knobs at their detents.
    self.equatorTrimDeg = 0.0;
    self.orbitTrimDeg = 0.0;
    self.routeTrack = mission.groundTrackWaypoints.count
        ? [[OMRouteTrack alloc] initWithWaypoints:mission.groundTrackWaypoints] : nil;
    OMGlobusConfiguration *cfg = self.globusModel.configuration;
    cfg.inclinationDeg = mission.trackInclinationDeg;
    cfg.nominalPeriodMinutes = mission.trackPeriodMinutes;
    cfg.periodCorrectionMinutes = 0.0;
    cfg.lambda0Deg = mission.trackLambda0Deg;
    cfg.alpha0Deg = mission.trackAlpha0Deg;
    cfg.trackEpochIntervalSince1970 = mission.trackEpochIntervalSince1970;
    [self applyConfiguration];
}

- (void)resetMissionToLaunch {
    self.clock.live = NO;
    self.clock.playing = NO;
    self.clock.speed = 1.0;
    self.clock.timeIntervalSince1970 = self.mission.startDateIntervalSince1970;
    _firedEventCount = 0;
    _lastEventKind = nil;
    _retrofireActive = NO;
    self.equatorTrimDeg = 0.0;
    self.orbitTrimDeg = 0.0;
    [self setLandingMode:NO];
    [self update];
    [[NSNotificationCenter defaultCenter] postNotificationName:OMEngineDidResetNotification
                                                        object:self];
}

- (void)applyConfiguration {
    OMGlobusConfiguration *cfg = self.globusModel.configuration;
    self.track = [[OMCircularTrack alloc]
                  initWithInclinationDeg:cfg.inclinationDeg
                          periodMinutes:cfg.effectivePeriodMinutes
                             lambda0Deg:cfg.lambda0Deg
                     alpha0DegAtEpoch:cfg.alpha0Deg
                epochIntervalSince1970:cfg.trackEpochIntervalSince1970];
}

- (void)start {
    if (self.timer) return;
    __weak OMSimulationEngine *weakSelf = self;
    self.timer = [NSTimer timerWithTimeInterval:1.0 / 30.0 repeats:YES block:^(NSTimer *t) {
        [weakSelf engineTick];
    }];
    [[NSRunLoop mainRunLoop] addTimer:self.timer forMode:NSRunLoopCommonModes];
}

- (void)stop {
    [self.timer invalidate];
    self.timer = nil;
}

- (void)engineTick {
    [self.clock tick:1.0 / 30.0];
    [self update];
}

- (void)update {
    OMGlobusModel *gm = self.globusModel;
    OMGlobusConfiguration *cfg = gm.configuration;
    double t = self.clock.timeIntervalSince1970;
    double met = t - self.mission.startDateIntervalSince1970;
    double insertion = OMEventMET(self.mission, @"insertion");
    double retrofire = OMEventMET(self.mission, @"retrofire");
    double landing = OMEventMET(self.mission, @"landing");
    if (!isfinite(insertion)) insertion = self.mission.trackEpochOffsetSeconds;
    if (!isfinite(retrofire)) retrofire = self.mission.durationSeconds - 1333.0;
    if (!isfinite(landing)) landing = self.mission.durationSeconds;
    insertion = MAX(1.0, insertion);
    retrofire = MAX(insertion + 1.0, retrofire);
    landing = MAX(retrofire + 1.0, landing);

    // Authentic Globus: 1 Hz solenoid steps (optional). Quantize the MET
    // used by every mechanical readout, not just the circular-track fit.
    // The 3D spacecraft below stays on the smooth flown route.
    double instrumentMET = cfg.solenoidStepping ? floor(met) : met;

    // The О knob advances or retards the mechanical dead-reckoning position
    // along the orbit. One full turn of the knob equals one orbital period.
    // The 3D spacecraft below keeps the untrimmed MET and flown route.
    double orbitTrimSeconds = self.orbitTrimDeg / 360.0 * [self.track periodSeconds];
    double trimmedMET = instrumentMET + orbitTrimSeconds;
    double trackT = self.mission.startDateIntervalSince1970 + trimmedMET;

    // --- Circular ground track (the mechanical device) ---
    double lat = 0, lon = 0, alpha = 0, orbit = 0;
    [self.track subpointForTime:trackT latitudeDeg:&lat longitudeDeg:&lon alongOrbitDeg:&alpha orbitNumber:&orbit];

    // Landing point: spin the globe forward by the landing angle along the orbit
    double landLat = lat, landLon = lon;
    double landOffset = cfg.landingAngleDeg / 360.0 * [self.track periodSeconds];
    [self.track subpointForTime:(trackT + landOffset) latitudeDeg:&landLat longitudeDeg:&landLon alongOrbitDeg:NULL orbitNumber:NULL];

    // The projected landing point is mechanical, but the flown route ends at
    // the historical site. Blend it in over the reentry leg so landing mode
    // puts Saratov under the crosshair at touchdown.
    if (instrumentMET >= retrofire) {
        double u = OMSmoothstep((instrumentMET - retrofire) / (landing - retrofire));
        landLat = landLat + (self.mission.landingSiteLatitudeDeg - landLat) * u;
        landLon = OMLerpDegrees(landLon, self.mission.landingSiteLongitudeDeg, u);
    }

    // Sun
    switch (cfg.terminatorMode) {
        case OMTerminatorModeEpoch:
            [OMSidereal subsolarPointForTimeIntervalSince1970:self.mission.startDateIntervalSince1970
                                                  latitudeDeg:&_sunLatitudeDeg
                                                 longitudeDeg:&_sunLongitudeDeg];
            break;
        case OMTerminatorModeLive:
            [OMSidereal subsolarPointForTimeIntervalSince1970:t
                                                  latitudeDeg:&_sunLatitudeDeg
                                                 longitudeDeg:&_sunLongitudeDeg];
            break;
        case OMTerminatorModeFixed:
            _sunLatitudeDeg = cfg.fixedSunLatitudeDeg;
            _sunLongitudeDeg = cfg.fixedSunLongitudeDeg;
            break;
    }

    // --- Spacecraft state (the 3D view) ---
    if (self.mission.elements) {
        OMVec3 p = OMRoutePosition(self.mission, self.routeTrack, t, met);
        _eciPositionKm = p;
        OMGeodeticForECI(p, t, &_keplerLatitudeDeg, &_keplerLongitudeDeg, &_keplerAltitudeKm);
    }

    // --- Events ---
    NSInteger fired = 0;
    for (OMMissionEvent *e in self.mission.events) {
        if (e.timeFromStart <= met) fired++;
        else break;
    }
    if (fired > _firedEventCount && fired <= (NSInteger)self.mission.events.count) {
        _firedEventCount = fired;
        OMMissionEvent *event = self.mission.events[fired - 1];
        _lastEventKind = event.kind;
        _retrofireActive = [event.kind isEqualToString:@"retrofire"];
        id<OMSimulationEngineDelegate> d = self.delegate;
        if ([d respondsToSelector:@selector(engine:didFireEvent:)]) {
            [d engine:self didFireEvent:event];
        }
        [[NSNotificationCenter defaultCenter] postNotificationName:OMEngineEventFiredNotification
                                                            object:self
                                                          userInfo:@{@"event": event}];
    } else if (fired < _firedEventCount) {
        _firedEventCount = fired;
        _retrofireActive = NO;
        _lastEventKind = nil;
    }

    // --- Publish globus state ---
    OMGlobusConfiguration *gcfg = gm.configuration;
    double displayLat = lat, displayLon = lon;
    if (self.routeTrack) {
        [self.routeTrack subpointAtMET:trimmedMET
                           latitudeDeg:&displayLat
                           longitudeDeg:&displayLon
                 unwrappedLongitudeDeg:NULL
                           altitudeKm:NULL];
    } else if (instrumentMET <= insertion) {
        double u = OMSmoothstep(instrumentMET / insertion);
        displayLat = self.mission.launchSiteLatitudeDeg
                   + (lat - self.mission.launchSiteLatitudeDeg) * u;
        displayLon = OMLerpDegrees(self.mission.launchSiteLongitudeDeg, lon, u);
    } else if (instrumentMET >= retrofire) {
        double u = OMSmoothstep((instrumentMET - retrofire) / (landing - retrofire));
        displayLat = lat + (self.mission.landingSiteLatitudeDeg - lat) * u;
        displayLon = OMLerpDegrees(lon, self.mission.landingSiteLongitudeDeg, u);
    }

    // The Э knob offsets the dead-reckoning longitude: the whole globe turns
    // under the fixed crosshair. It is applied to the landing projection too,
    // so landing mode keeps the trimmed touchdown point centred.
    displayLon = OMNorm180(displayLon + self.equatorTrimDeg);
    landLon = OMNorm180(landLon + self.equatorTrimDeg);

    gm.landingLatitudeDeg = landLat;
    gm.landingLongitudeDeg = landLon;
    gm.landingMode = _landingModeActive;
    gm.displayLatitudeDeg = gm.landingMode ? landLat : displayLat;
    gm.displayLongitudeDeg = gm.landingMode ? landLon : displayLon;

    // Authentic landing mode: the motor spins the globe forward by the
    // landing angle, putting the projected touchdown point under the fixed
    // crosshair. The orientation must therefore be built from the displayed
    // (landing) subpoint, not the current one.
    double orientLat = gm.displayLatitudeDeg;
    double orientLon = gm.displayLongitudeDeg;
    double orientAlpha = alpha + (gm.landingMode ? gcfg.landingAngleDeg : 0.0);
    OMVec3 rows[3];
    [OMGlobusModel orientationRowsForSubpointLat:orientLat lon:orientLon alongOrbitDeg:orientAlpha inclinationDeg:gcfg.inclinationDeg rows:rows];
    gm.orientationRow0 = rows[0];
    gm.orientationRow1 = rows[1];
    gm.orientationRow2 = rows[2];
    gm.latitudeDialDeg = gm.displayLatitudeDeg;
    gm.longitudeDialDeg = gm.displayLongitudeDeg;
    // The circular track is referenced to insertion. Before insertion `orbit`
    // is negative; wrapping that into a 0.9 fraction made the drums start at
    // 00.9. Clamp to zero so the flight begins at 00.0 and counts up from the
    // first ascending crossing.
    double displayedOrbit = MAX(0.0, orbit);
    gm.orbitNumber = (NSInteger)floor(displayedOrbit);
    gm.orbitFraction = displayedOrbit - floor(displayedOrbit);
    gm.sunLatitudeDeg = _sunLatitudeDeg;
    gm.sunLongitudeDeg = _sunLongitudeDeg;
    gm.frameAngleDeg = OMNorm360(alpha);

    id<OMSimulationEngineDelegate> d = self.delegate;
    if ([d respondsToSelector:@selector(engineDidUpdate:)]) {
        [d engineDidUpdate:self];
    }
    [[NSNotificationCenter defaultCenter] postNotificationName:OMEngineDidUpdateNotification object:self];
}

- (void)setEquatorTrimDeg:(double)equatorTrimDeg {
    if (isnan(equatorTrimDeg)) equatorTrimDeg = 0.0;
    _equatorTrimDeg = MAX(-180.0, MIN(180.0, equatorTrimDeg));
}

- (void)setOrbitTrimDeg:(double)orbitTrimDeg {
    if (isnan(orbitTrimDeg)) orbitTrimDeg = 0.0;
    _orbitTrimDeg = MAX(-180.0, MIN(180.0, orbitTrimDeg));
}

- (void)setLandingMode:(BOOL)on {
    _landingModeActive = on;
}

- (BOOL)landingMode {
    return _landingModeActive;
}

@end
