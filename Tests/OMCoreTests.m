#import <XCTest/XCTest.h>
#import "OMSidereal.h"
#import "OMCircularTrack.h"
#import "OMKeplerPropagator.h"
#import "OMGlobusModel.h"
#import "OMGlobusConfiguration.h"
#import "OMSimulationEngine.h"
#import "OMMission.h"
#import "OMRouteTrack.h"
#import "OMStore.h"
#import "OMMapTextureFactory.h"

@interface OMCoreTests : XCTestCase
@end

@implementation OMCoreTests

#pragma mark - Sidereal time

// At J2000 (2000-01-01 12:00:00 UTC), GMST = 280.46061837 deg (definition).
- (void)testGMSTAtJ2000 {
    // 2000-01-01 12:00:00 UTC = 946728000 unix
    double gmst = [OMSidereal gmstDegreesForTimeIntervalSince1970:946728000.0];
    XCTAssertEqualWithAccuracy(gmst, 280.4606, 0.01, @"GMST at J2000");
}

// GMST must gain ~0.9856 deg per solar day (the sidereal excess).
- (void)testGMSTRate {
    double t0 = 1000000000.0;
    double a = [OMSidereal gmstDegreesForTimeIntervalSince1970:t0];
    double b = [OMSidereal gmstDegreesForTimeIntervalSince1970:t0 + 86400.0];
    double delta = b - a;
    while (delta < 0) delta += 360.0;
    XCTAssertEqualWithAccuracy(delta, 0.98564736629, 0.001);
}

// Subsolar point must be self-consistent: local solar noon at the subsolar
// longitude; latitude within ±23.44°.
- (void)testSubsolarBounds {
    double lat = 0, lon = 0;
    [OMSidereal subsolarPointForTimeIntervalSince1970:1000000000.0 latitudeDeg:&lat longitudeDeg:&lon];
    XCTAssertTrue(lat >= -23.45 && lat <= 23.45);
    XCTAssertTrue(lon > -180.0 && lon <= 180.0);
}

#pragma mark - Circular track (authentic Globus math)

- (void)testCircularTrackAtEquatorCrossing {
    // alpha0 = 0 at epoch -> the epoch IS the ascending crossing
    OMCircularTrack *track = [[OMCircularTrack alloc] initWithInclinationDeg:64.95
                                                              periodMinutes:89.34
                                                                 lambda0Deg:-2.9
                                                         alpha0DegAtEpoch:0.0
                                                    epochIntervalSince1970:0.0];
    double lat = 99, lon = 99, alpha = 99, orbit = 99;
    [track subpointForTime:0.0 latitudeDeg:&lat longitudeDeg:&lon alongOrbitDeg:&alpha orbitNumber:&orbit];
    XCTAssertEqualWithAccuracy(lat, 0.0, 1e-9);
    XCTAssertEqualWithAccuracy(lon, -2.9, 1e-6);
    XCTAssertEqualWithAccuracy(alpha, 0.0, 1e-9);
    XCTAssertEqualWithAccuracy(orbit, 0.0, 1e-9);
}

// At a quarter orbit the latitude must equal the inclination (max north).
- (void)testCircularTrackMaxLatitude {
    double incl = 64.95;
    OMCircularTrack *track = [[OMCircularTrack alloc] initWithInclinationDeg:incl
                                                              periodMinutes:89.34
                                                                 lambda0Deg:0
                                                         alpha0DegAtEpoch:0.0
                                                    epochIntervalSince1970:0.0];
    double lat = 99;
    [track subpointForTime:89.34 * 60.0 / 4.0 latitudeDeg:&lat longitudeDeg:NULL alongOrbitDeg:NULL orbitNumber:NULL];
    XCTAssertEqualWithAccuracy(lat, incl, 0.01);
}

- (void)testCircularTrackOrbitCounting {
    OMCircularTrack *track = [[OMCircularTrack alloc] initWithInclinationDeg:64.95
                                                              periodMinutes:89.34
                                                                 lambda0Deg:0
                                                         alpha0DegAtEpoch:0.0
                                                    epochIntervalSince1970:0.0];
    double orbit = 99;
    [track subpointForTime:89.34 * 60.0 * 1.5 latitudeDeg:NULL longitudeDeg:NULL alongOrbitDeg:NULL orbitNumber:&orbit];
    XCTAssertEqualWithAccuracy(orbit, 1.5, 1e-6);
}

// The circular fit is referenced to insertion. Before that epoch its raw orbit
// value is negative; wrapping it used to make the drums start at 00.9. The
// published counter must instead hold at 00.0 until the first revolution.
- (void)testRevolutionCounterStartsAtZero {
    OMSimulationEngine *engine = [[OMSimulationEngine alloc]
                                  initWithMission:[OMMission vostok1Preset]];
    OMGlobusModel *gm = engine.globusModel;
    double start = engine.mission.startDateIntervalSince1970;
    double insertion = start + engine.mission.trackEpochOffsetSeconds;

    engine.clock.timeIntervalSince1970 = start;
    [engine update];
    XCTAssertEqual(gm.orbitNumber, 0);
    XCTAssertEqualWithAccuracy(gm.orbitFraction, 0.0, 1e-9);
    XCTAssertEqualObjects(gm.orbitCounterString, @"000");
    XCTAssertEqualObjects(gm.orbitDisplayString, @"00.0");

    engine.clock.timeIntervalSince1970 = insertion - 1.0;
    [engine update];
    XCTAssertEqualObjects(gm.orbitCounterString, @"000", @"pre-insertion must not wrap to 00.9");

    engine.clock.timeIntervalSince1970 = insertion;
    [engine update];
    XCTAssertEqualObjects(gm.orbitCounterString, @"000");

    double period = gm.configuration.effectivePeriodMinutes * 60.0;
    engine.clock.timeIntervalSince1970 = insertion + period * 1.1;
    [engine update];
    XCTAssertEqual(gm.orbitNumber, 1);
    XCTAssertEqualObjects(gm.orbitCounterString, @"011");
    XCTAssertEqualObjects(gm.orbitDisplayString, @"01.1");
}

- (void)testResetMissionToLaunchClearsReadouts {
    OMSimulationEngine *engine = [[OMSimulationEngine alloc]
                                  initWithMission:[OMMission vostok1Preset]];
    engine.clock.timeIntervalSince1970 = engine.mission.startDateIntervalSince1970 + 6200.0;
    [engine setLandingMode:YES];
    [engine update];
    XCTAssertGreaterThan(engine.globusModel.orbitNumber, 0);

    [engine resetMissionToLaunch];
    XCTAssertEqualWithAccuracy(engine.clock.timeIntervalSince1970,
                               engine.mission.startDateIntervalSince1970, 1e-9);
    XCTAssertFalse(engine.clock.playing);
    XCTAssertFalse(engine.clock.live);
    XCTAssertEqualWithAccuracy(engine.clock.speed, 1.0, 1e-9);
    XCTAssertFalse(engine.landingMode);
    XCTAssertEqual(engine.globusModel.orbitNumber, 0);
    XCTAssertEqualObjects(engine.globusModel.orbitDisplayString, @"00.0");
    XCTAssertEqualObjects(engine.lastEventKind, @"launch",
                          @"launch legitimately fires again at MET 00:00:00");
}

#pragma mark - Э / О calibration trims

- (void)testEquatorTrimRotatesDisplayLongitudeOnly {
    OMMission *mission = [OMMission vostok1Preset];
    OMSimulationEngine *engine = [[OMSimulationEngine alloc] initWithMission:mission];
    engine.clock.timeIntervalSince1970 = mission.startDateIntervalSince1970 + 1800.0;
    [engine update];

    OMGlobusModel *gm = engine.globusModel;
    double baseLat = gm.displayLatitudeDeg;
    double baseLon = gm.displayLongitudeDeg;
    double baseFrame = gm.frameAngleDeg;
    double baseKeplerLat = engine.keplerLatitudeDeg;
    double baseKeplerLon = engine.keplerLongitudeDeg;

    engine.equatorTrimDeg = 25.0;
    [engine update];
    XCTAssertEqualWithAccuracy(gm.displayLatitudeDeg, baseLat, 1e-9,
                               @"Э does not change latitude");
    XCTAssertEqualWithAccuracy(gm.displayLongitudeDeg, OMNorm180(baseLon + 25.0), 1e-9,
                               @"Э shifts the displayed longitude east");
    XCTAssertEqualWithAccuracy(gm.longitudeDialDeg, gm.displayLongitudeDeg, 1e-9,
                               @"the longitude drum follows the trim");
    XCTAssertEqualWithAccuracy(gm.frameAngleDeg, baseFrame, 1e-9,
                               @"Э is a longitude rotation, not a frame rotation");
    XCTAssertEqualWithAccuracy(engine.keplerLatitudeDeg, baseKeplerLat, 1e-9,
                               @"the 3D spacecraft stays on the flown track");
    XCTAssertEqualWithAccuracy(engine.keplerLongitudeDeg, baseKeplerLon, 1e-9);

    OMVec3 sub = OMDirectionForLatLonDeg(gm.displayLatitudeDeg, gm.displayLongitudeDeg);
    double z = gm.orientationRow2.x * sub.x + gm.orientationRow2.y * sub.y
             + gm.orientationRow2.z * sub.z;
    XCTAssertEqualWithAccuracy(z, 1.0, 1e-9, @"trimmed subpoint stays under the crosshair");

    engine.equatorTrimDeg = 500.0;
    XCTAssertEqualWithAccuracy(engine.equatorTrimDeg, 180.0, 1e-9, @"Э upper stop");
    engine.equatorTrimDeg = -500.0;
    XCTAssertEqualWithAccuracy(engine.equatorTrimDeg, -180.0, 1e-9, @"Э lower stop");
}

- (void)testOrbitTrimMovesAlongTrackAndRevolutionCounter {
    OMMission *mission = [OMMission vostok1Preset];
    OMSimulationEngine *engine = [[OMSimulationEngine alloc] initWithMission:mission];
    double met = 3600.0;
    engine.clock.timeIntervalSince1970 = mission.startDateIntervalSince1970 + met;
    [engine update];

    OMGlobusModel *gm = engine.globusModel;
    double baseLat = gm.displayLatitudeDeg;
    double baseLon = gm.displayLongitudeDeg;
    double baseFrame = gm.frameAngleDeg;
    double baseOrbit = (double)gm.orbitNumber + gm.orbitFraction;
    double baseKeplerLat = engine.keplerLatitudeDeg;
    double baseKeplerLon = engine.keplerLongitudeDeg;

    double period = gm.configuration.effectivePeriodMinutes * 60.0;
    double trimDeg = 36.0;                       // one tenth of a revolution
    double trimSeconds = period * trimDeg / 360.0;
    engine.orbitTrimDeg = trimDeg;
    [engine update];

    double expectedLat = 0.0, expectedLon = 0.0;
    [engine.routeTrack subpointAtMET:met + trimSeconds
                         latitudeDeg:&expectedLat
                         longitudeDeg:&expectedLon
               unwrappedLongitudeDeg:NULL
                         altitudeKm:NULL];
    XCTAssertEqualWithAccuracy(gm.displayLatitudeDeg, expectedLat, 1e-9,
                               @"О samples the route later along the orbit");
    XCTAssertEqualWithAccuracy(gm.displayLongitudeDeg, expectedLon, 1e-9);
    XCTAssertGreaterThan(fabs(gm.displayLatitudeDeg - baseLat), 1e-6);
    XCTAssertGreaterThan(fabs(gm.displayLongitudeDeg - baseLon), 1e-6);

    double expectedOrbit = baseOrbit + trimDeg / 360.0;
    XCTAssertEqual(gm.orbitNumber, (NSInteger)floor(expectedOrbit));
    XCTAssertEqualWithAccuracy(gm.orbitFraction,
                               expectedOrbit - floor(expectedOrbit), 1e-9,
                               @"the revolution drum advances with О");
    XCTAssertEqualWithAccuracy(OMNorm180(gm.frameAngleDeg - (baseFrame + trimDeg)),
                               0.0, 1e-6,
                               @"the mechanical frame rotates with О");

    XCTAssertEqualWithAccuracy(engine.keplerLatitudeDeg, baseKeplerLat, 1e-9,
                               @"the 3D spacecraft ignores О");
    XCTAssertEqualWithAccuracy(engine.keplerLongitudeDeg, baseKeplerLon, 1e-9);

    engine.orbitTrimDeg = 500.0;
    XCTAssertEqualWithAccuracy(engine.orbitTrimDeg, 180.0, 1e-9, @"О upper stop");
    engine.orbitTrimDeg = -500.0;
    XCTAssertEqualWithAccuracy(engine.orbitTrimDeg, -180.0, 1e-9, @"О lower stop");
}

- (void)testTrimmedLandingModeAndTrimResetOnLoad {
    OMMission *mission = [OMMission vostok1Preset];
    OMSimulationEngine *engine = [[OMSimulationEngine alloc] initWithMission:mission];
    engine.clock.timeIntervalSince1970 = mission.startDateIntervalSince1970 + 3000.0;
    [engine setLandingMode:YES];
    [engine update];

    OMGlobusModel *gm = engine.globusModel;
    double baseLandingLat = gm.landingLatitudeDeg;
    double baseLandingLon = gm.landingLongitudeDeg;
    engine.equatorTrimDeg = 30.0;
    engine.orbitTrimDeg = 18.0;
    [engine update];

    XCTAssertEqualWithAccuracy(gm.displayLatitudeDeg, gm.landingLatitudeDeg, 1e-9);
    XCTAssertEqualWithAccuracy(gm.displayLongitudeDeg, gm.landingLongitudeDeg, 1e-9);
    XCTAssertGreaterThan(fabs(gm.landingLatitudeDeg - baseLandingLat), 1e-6,
                         @"О moves the projected touchdown along the orbit");
    XCTAssertGreaterThan(fabs(gm.landingLongitudeDeg - baseLandingLon), 1e-6);

    OMVec3 land = OMDirectionForLatLonDeg(gm.landingLatitudeDeg, gm.landingLongitudeDeg);
    double z = gm.orientationRow2.x * land.x + gm.orientationRow2.y * land.y
             + gm.orientationRow2.z * land.z;
    XCTAssertEqualWithAccuracy(z, 1.0, 1e-9,
                               @"the trimmed landing point stays under the crosshair");

    [engine loadMission:[OMMission vostok1Preset]];
    XCTAssertEqualWithAccuracy(engine.equatorTrimDeg, 0.0, 1e-9,
                               @"loading a mission resets Э");
    XCTAssertEqualWithAccuracy(engine.orbitTrimDeg, 0.0, 1e-9,
                               @"loading a mission resets О");

    engine.equatorTrimDeg = 12.0;
    engine.orbitTrimDeg = -34.0;
    [engine resetMissionToLaunch];
    XCTAssertEqualWithAccuracy(engine.equatorTrimDeg, 0.0, 1e-9,
                               @"reset to launch returns both knobs to detent");
    XCTAssertEqualWithAccuracy(engine.orbitTrimDeg, 0.0, 1e-9);
}

#pragma mark - Bundled Vostok 1 route

// The bundled GeoJSON resources are the single source of truth for launch,
// landing and every view's printed ground track.
- (void)testBundledRouteResources {
    NSArray<OMRouteWaypoint *> *keys = [OMRouteTrack vostok1KeyWaypoints];
    XCTAssertEqual(keys.count, 11);
    XCTAssertEqualWithAccuracy(keys.firstObject.latitudeDeg, 45.9202, 1e-6);
    XCTAssertEqualWithAccuracy(keys.firstObject.longitudeDeg, 63.3423, 1e-6);
    XCTAssertEqualWithAccuracy(keys.lastObject.latitudeDeg, 51.2707, 1e-6);
    XCTAssertEqualWithAccuracy(keys.lastObject.longitudeDeg, 45.9973, 1e-6);
    XCTAssertEqualWithAccuracy(keys.lastObject.metSeconds, 6480.0, 1e-9);

    OMRouteTrack *track = [OMRouteTrack vostok1Track];
    XCTAssertNotNil(track);
    XCTAssertEqual(track.waypoints.count, 109);
    XCTAssertEqualWithAccuracy(track.startMET, 0.0, 1e-9);
    XCTAssertEqualWithAccuracy(track.endMET, 6480.0, 1e-9);
    XCTAssertEqualWithAccuracy(track.waypoints.firstObject.latitudeDeg, 45.9202, 1e-6);
    XCTAssertEqualWithAccuracy(track.waypoints.lastObject.unwrappedLongitudeDeg, 405.9973, 1e-6);
    XCTAssertGreaterThan(track.waypoints[30].altitudeKm, 150.0);

    double lat = 0, lon = 0, unwrapped = 0, alt = 0;
    [track subpointAtMET:4680.0 latitudeDeg:&lat longitudeDeg:&lon
  unwrappedLongitudeDeg:&unwrapped altitudeKm:&alt];
    XCTAssertEqualWithAccuracy(lat, -9.5, 0.2, @"retrofire from route.json");
    XCTAssertEqualWithAccuracy(lon, 13.35, 0.2, @"retrofire from route.json");
    XCTAssertEqualWithAccuracy(alt, 218.0, 1.0);

    NSArray<NSValue *> *samples = [track pointsFromMET:0.0 toMET:60.0 stepSeconds:30.0];
    XCTAssertEqual(samples.count, 3, @"sampling includes both ends");
}

// The circular-track fit must put the retrofire subpoint near the Angola
// coast (~12°S, 13°E) at the fitted 07:25:47 UTC instant.
- (void)testVostokRetrofireSubpoint {
    OMMission *mission = [OMMission vostok1Preset];
    OMCircularTrack *track = [[OMCircularTrack alloc]
                              initWithInclinationDeg:mission.trackInclinationDeg
                                      periodMinutes:mission.trackPeriodMinutes
                                         lambda0Deg:mission.trackLambda0Deg
                                 alpha0DegAtEpoch:mission.trackAlpha0Deg
                            epochIntervalSince1970:mission.trackEpochIntervalSince1970];
    // Circular fit is calibrated to the historical 4727 s retrofire instant.
    double t = mission.startDateIntervalSince1970 + 4727.0;
    double lat = 0, lon = 0;
    [track subpointForTime:t latitudeDeg:&lat longitudeDeg:&lon alongOrbitDeg:NULL orbitNumber:NULL];
    XCTAssertEqualWithAccuracy(lat, -12.0, 1.0, @"retrofire latitude");
    XCTAssertEqualWithAccuracy(lon, 13.0, 3.0, @"retrofire longitude");
}

- (void)testVostokRouteStartsAndLandsAtHistoricalSites {
    OMMission *mission = [OMMission vostok1Preset];
    OMSimulationEngine *engine = [[OMSimulationEngine alloc] initWithMission:mission];

    engine.clock.timeIntervalSince1970 = mission.startDateIntervalSince1970;
    [engine update];
    XCTAssertEqualWithAccuracy(engine.keplerLatitudeDeg, mission.launchSiteLatitudeDeg, 0.2,
                               @"3D route starts at Baikonur");
    XCTAssertEqualWithAccuracy(engine.keplerLongitudeDeg, mission.launchSiteLongitudeDeg, 0.2);
    XCTAssertEqualWithAccuracy(engine.globusModel.displayLatitudeDeg,
                               mission.launchSiteLatitudeDeg, 0.2);
    XCTAssertEqualWithAccuracy(engine.globusModel.displayLongitudeDeg,
                               mission.launchSiteLongitudeDeg, 0.2);

    engine.clock.timeIntervalSince1970 = mission.startDateIntervalSince1970 + 6480.0;
    [engine update];
    XCTAssertEqualWithAccuracy(engine.keplerLatitudeDeg, mission.landingSiteLatitudeDeg, 0.2,
                               @"3D route lands near Saratov");
    XCTAssertEqualWithAccuracy(engine.keplerLongitudeDeg, mission.landingSiteLongitudeDeg, 0.2);
    XCTAssertEqualWithAccuracy(engine.globusModel.displayLatitudeDeg,
                               mission.landingSiteLatitudeDeg, 0.2);
    XCTAssertEqualWithAccuracy(engine.globusModel.displayLongitudeDeg,
                               mission.landingSiteLongitudeDeg, 0.2);
}

- (void)testVostokRouteClimbsAndDescendsAboveTheSurface {
    OMMission *mission = [OMMission vostok1Preset];
    OMSimulationEngine *engine = [[OMSimulationEngine alloc] initWithMission:mission];

    engine.clock.timeIntervalSince1970 = mission.startDateIntervalSince1970;
    [engine update];
    XCTAssertEqualWithAccuracy(engine.keplerAltitudeKm, 0.0, 0.1, @"launch pad altitude");

    engine.clock.timeIntervalSince1970 = mission.startDateIntervalSince1970 + 660.0;
    [engine update];
    XCTAssertGreaterThan(engine.keplerAltitudeKm, 150.0, @"ascent reaches orbit");

    engine.clock.timeIntervalSince1970 = mission.startDateIntervalSince1970 + 4680.0;
    [engine update];
    XCTAssertGreaterThan(engine.keplerAltitudeKm, 150.0, @"orbit before retrofire");

    // The ascent and re-entry legs must stay outside the Earth. A straight
    // Cartesian blend would dip below the surface between the site and orbit.
    for (double met = 0.0; met <= 6480.0; met += 30.0) {
        engine.clock.timeIntervalSince1970 = mission.startDateIntervalSince1970 + met;
        [engine update];
        XCTAssertGreaterThanOrEqual(engine.keplerAltitudeKm, -0.1,
                                    @"route stays above the surface at MET %.0f", met);
    }

    engine.clock.timeIntervalSince1970 = mission.startDateIntervalSince1970 + 6480.0;
    [engine update];
    XCTAssertEqualWithAccuracy(engine.keplerAltitudeKm, 0.0, 0.1, @"landing site altitude");
}

// The Kepler elements must give the same period (~89.3 min) and stay within
// the perigee/apogee bounds.
- (void)testVostokKeplerElements {
    OMMission *mission = [OMMission vostok1Preset];
    XCTAssertEqualWithAccuracy(mission.elements.periodSeconds / 60.0, 89.3, 0.3);
    XCTAssertEqualWithAccuracy(mission.elements.eccentricity, 0.012, 0.002);

    OMVec3 p = [OMKeplerPropagator eciPositionKmForElements:mission.elements
                                  timeIntervalSince1970:mission.startDateIntervalSince1970 + 4680.0];
    double r = sqrt(p.x * p.x + p.y * p.y + p.z * p.z);
    XCTAssertGreaterThan(r, OMEarthRadiusKm + 150.0);
    XCTAssertLessThan(r, OMEarthRadiusKm + 345.0);
}

// Propagating exactly one period returns to the same position.
- (void)testKeplerPeriodicity {
    OMOrbitalElements *el = [[OMOrbitalElements alloc] init];
    el.perigeeAltKm = 400; el.apogeeAltKm = 400;
    el.inclinationDeg = 51.8;
    el.raanDeg = 30; el.argPerigeeDeg = 0;
    el.meanAnomalyAtEpochDeg = 0;
    el.epochIntervalSince1970 = 0;
    OMVec3 a = [OMKeplerPropagator eciPositionKmForElements:el timeIntervalSince1970:0];
    OMVec3 b = [OMKeplerPropagator eciPositionKmForElements:el timeIntervalSince1970:el.periodSeconds];
    XCTAssertEqualWithAccuracy(a.x, b.x, 1e-6);
    XCTAssertEqualWithAccuracy(a.y, b.y, 1e-6);
    XCTAssertEqualWithAccuracy(a.z, b.z, 1e-6);
}

#pragma mark - Globus orientation matrix

// M must map the subpoint to the front crosshair (0,0,1) and the north pole
// onto the tilted axis P(alpha). The subpoint must lie on the orbit great
// circle (lat = asin(sin i · sin alpha)), as the engine always provides.
- (void)testOrientationMatrix {
    double incl = 64.95, alpha = 73.7;
    // Consistent subpoint latitude on the orbit great circle
    double lat = OMAsinDeg(sin(OMDegToRad(incl)) * sin(OMDegToRad(alpha)));
    OMVec3 rows[3];
    [OMGlobusModel orientationRowsForSubpointLat:lat lon:20.0 alongOrbitDeg:alpha inclinationDeg:incl rows:rows];
    OMVec3 s = OMDirectionForLatLonDeg(lat, 20.0);
    double sx = rows[0].x * s.x + rows[0].y * s.y + rows[0].z * s.z;
    double sy = rows[1].x * s.x + rows[1].y * s.y + rows[1].z * s.z;
    double sz = rows[2].x * s.x + rows[2].y * s.y + rows[2].z * s.z;
    XCTAssertEqualWithAccuracy(sz, 1.0, 1e-9, @"subpoint under crosshair");
    XCTAssertEqualWithAccuracy(sx, 0.0, 1e-9);
    XCTAssertEqualWithAccuracy(sy, 0.0, 1e-9);

    // Orthonormality
    for (int i = 0; i < 3; i++) {
        double n = sqrt(rows[i].x * rows[i].x + rows[i].y * rows[i].y + rows[i].z * rows[i].z);
        XCTAssertEqualWithAccuracy(n, 1.0, 1e-9);
    }

    // North pole lands on P(alpha) = (cos i, sin i cos a, sin i sin a)
    OMVec3 n = OMVec3Make(0, 1, 0);
    double aRad = OMDegToRad(alpha), iRad = OMDegToRad(incl);
    OMVec3 p = OMVec3Make(cos(iRad), sin(iRad) * cos(aRad), sin(iRad) * sin(aRad));
    double nx = rows[0].x * n.x + rows[0].y * n.y + rows[0].z * n.z;
    double ny = rows[1].x * n.x + rows[1].y * n.y + rows[1].z * n.z;
    double nz = rows[2].x * n.x + rows[2].y * n.y + rows[2].z * n.z;
    XCTAssertEqualWithAccuracy(nx, p.x, 1e-9);
    XCTAssertEqualWithAccuracy(ny, p.y, 1e-9);
    XCTAssertEqualWithAccuracy(nz, p.z, 1e-9);
}

#pragma mark - Mechanical 1 Hz stepping

- (void)testSolenoidSteppingQuantizesMechanicalReadouts {
    OMMission *mission = [OMMission vostok1Preset];
    OMSimulationEngine *engine = [[OMSimulationEngine alloc] initWithMission:mission];
    double start = mission.startDateIntervalSince1970;
    OMGlobusModel *gm = engine.globusModel;

    // Without stepping, the mechanical readout follows the smooth route.
    gm.configuration.solenoidStepping = NO;
    engine.clock.timeIntervalSince1970 = start + 1200.2;
    [engine update];
    double smoothA = gm.displayLongitudeDeg;
    engine.clock.timeIntervalSince1970 = start + 1200.8;
    [engine update];
    XCTAssertGreaterThan(fabs(gm.displayLongitudeDeg - smoothA), 1e-4,
                         @"smooth mode moves within one second");

    // With stepping, two instants in the same second show the same point, and
    // the next whole second advances the instrument by one 1 Hz tick.
    gm.configuration.solenoidStepping = YES;
    engine.clock.timeIntervalSince1970 = start + 1200.2;
    [engine update];
    double stepA = gm.displayLongitudeDeg;
    double frameA = gm.frameAngleDeg;
    engine.clock.timeIntervalSince1970 = start + 1200.8;
    [engine update];
    XCTAssertEqualWithAccuracy(gm.displayLongitudeDeg, stepA, 1e-9,
                               @"the globe holds between solenoid ticks");
    XCTAssertEqualWithAccuracy(gm.frameAngleDeg, frameA, 1e-9,
                               @"the mechanical frame holds between ticks");
    engine.clock.timeIntervalSince1970 = start + 1201.2;
    [engine update];
    XCTAssertGreaterThan(fabs(gm.displayLongitudeDeg - stepA), 1e-4,
                         @"the next second produces one visible step");
}

#pragma mark - JSON round-trips

- (void)testConfigurationJSONRoundTrip {
    OMGlobusConfiguration *cfg = [OMGlobusConfiguration defaultConfiguration];
    cfg.inclinationDeg = 51.8;
    cfg.periodCorrectionMinutes = 2.5;
    cfg.solenoidStepping = YES;
    cfg.match3DGlobusView = NO;
    OMGlobusConfiguration *copy = [[OMGlobusConfiguration alloc] init];
    XCTAssertTrue([copy loadFromJSON:[cfg jsonRepresentation]]);
    XCTAssertEqualWithAccuracy(copy.inclinationDeg, 51.8, 1e-9);
    XCTAssertEqualWithAccuracy(copy.periodCorrectionMinutes, 2.5, 1e-9);
    XCTAssertTrue(copy.solenoidStepping);
    XCTAssertFalse(copy.match3DGlobusView);
}

// Settings Save must add a named row that Load can see. Load from disk must
// accept both the exported wrapper and a raw configuration JSON file.
- (void)testConfigStoreSaveListAndDiskLoad {
    OMGlobusConfiguration *cfg = [OMGlobusConfiguration defaultConfiguration];
    cfg.inclinationDeg = 51.8;
    cfg.periodCorrectionMinutes = 2.5;
    cfg.solenoidStepping = YES;

    NSString *stamp = [NSString stringWithFormat:@"%.0f", [NSDate date].timeIntervalSince1970 * 1000.0];
    NSString *name = [@"Saved config " stringByAppendingString:stamp];
    NSError *error = nil;
    XCTAssertTrue([OMConfigStore saveConfiguration:cfg name:name error:&error], @"%@", error);
    BOOL listed = NO;
    for (NSDictionary *item in [OMConfigStore savedConfigurations]) {
        if ([item[@"name"] isEqualToString:name]) listed = YES;
    }
    XCTAssertTrue(listed, @"Save adds a row to the configuration Load list");

    OMGlobusConfiguration *saved = [OMConfigStore configurationNamed:name];
    XCTAssertNotNil(saved);
    XCTAssertEqualWithAccuracy(saved.inclinationDeg, 51.8, 1e-9);
    XCTAssertEqualWithAccuracy(saved.periodCorrectionMinutes, 2.5, 1e-9);
    XCTAssertTrue(saved.solenoidStepping);

    NSURL *dir = [NSURL fileURLWithPath:NSTemporaryDirectory() isDirectory:YES];
    NSURL *wrapped = [dir URLByAppendingPathComponent:
                      [NSString stringWithFormat:@"globus-config-%@.globusconfig", stamp]];
    NSURL *raw = [dir URLByAppendingPathComponent:
                  [NSString stringWithFormat:@"globus-raw-%@.json", stamp]];
    NSURL *bad = [dir URLByAppendingPathComponent:
                  [NSString stringWithFormat:@"globus-bad-%@.json", stamp]];

    XCTAssertTrue([OMConfigStore exportConfiguration:cfg name:@"disk" toURL:wrapped error:&error], @"%@", error);
    OMGlobusConfiguration *fromWrapper = [OMConfigStore configurationFromURL:wrapped error:&error];
    XCTAssertNotNil(fromWrapper, @"%@", error);
    XCTAssertEqualWithAccuracy(fromWrapper.inclinationDeg, 51.8, 1e-9);
    XCTAssertTrue(fromWrapper.solenoidStepping);

    NSData *jsonData = [NSJSONSerialization dataWithJSONObject:[cfg jsonRepresentation]
                                                       options:0 error:&error];
    XCTAssertNotNil(jsonData, @"%@", error);
    XCTAssertTrue([jsonData writeToURL:raw options:NSDataWritingAtomic error:&error], @"%@", error);
    OMGlobusConfiguration *fromRaw = [OMConfigStore configurationFromURL:raw error:&error];
    XCTAssertNotNil(fromRaw, @"%@", error);
    XCTAssertEqualWithAccuracy(fromRaw.periodCorrectionMinutes, 2.5, 1e-9);
    XCTAssertTrue(fromRaw.solenoidStepping);

    NSData *badData = [NSJSONSerialization dataWithJSONObject:@{ @"junk": @YES }
                                                      options:0 error:NULL];
    [badData writeToURL:bad options:NSDataWritingAtomic error:NULL];
    XCTAssertNil([OMConfigStore configurationFromURL:bad error:NULL],
                 @"arbitrary JSON is not a configuration");

    [[NSFileManager defaultManager] removeItemAtURL:wrapped error:NULL];
    [[NSFileManager defaultManager] removeItemAtURL:raw error:NULL];
    [[NSFileManager defaultManager] removeItemAtURL:bad error:NULL];
    XCTAssertTrue([OMConfigStore deleteConfigurationNamed:name error:NULL]);
}

- (void)testMissionJSONRoundTrip {
    OMMission *m = [OMMission vostok1Preset];
    OMMission *copy = [[OMMission alloc] init];
    XCTAssertTrue([copy loadFromJSON:[m jsonRepresentation]]);
    XCTAssertEqualObjects(copy.name, m.name);
    XCTAssertEqual(copy.events.count, m.events.count);
    XCTAssertEqualWithAccuracy(copy.trackLambda0Deg, m.trackLambda0Deg, 1e-9);
    XCTAssertEqualWithAccuracy(copy.startDateIntervalSince1970, m.startDateIntervalSince1970, 1e-6);
    XCTAssertEqualWithAccuracy(copy.elements.semiMajorAxisKm, m.elements.semiMajorAxisKm, 1e-6);
    XCTAssertEqual(copy.groundTrackWaypoints.count, m.groundTrackWaypoints.count,
                   @"saved routes keep the shared ground track");
    XCTAssertEqualWithAccuracy(copy.groundTrackWaypoints.lastObject.latitudeDeg,
                               m.landingSiteLatitudeDeg, 1e-6);
}

- (void)testRouteStoreSaveLoad {
    OMMission *m = [OMMission vostok1Preset];
    m.name = [NSString stringWithFormat:@"Saved route %f", [NSDate date].timeIntervalSince1970];
    XCTAssertTrue([OMRouteStore saveRoute:m error:NULL]);
    OMMission *loaded = [OMRouteStore routeNamed:m.name];
    XCTAssertNotNil(loaded);
    XCTAssertEqualWithAccuracy(loaded.startDateIntervalSince1970, m.startDateIntervalSince1970, 1e-6);
    XCTAssertTrue([OMRouteStore deleteRouteNamed:m.name error:NULL]);
}

- (void)testAutomatedTestRoutesAreHiddenFromTheSidebar {
    OMMission *m = [OMMission vostok1Preset];
    m.name = [NSString stringWithFormat:@"Test route %f", [NSDate date].timeIntervalSince1970];
    XCTAssertTrue([OMRouteStore saveRoute:m error:NULL]);
    BOOL visible = NO;
    for (OMMission *route in [OMRouteStore savedRoutes]) {
        if ([route.name isEqualToString:m.name]) visible = YES;
    }
    XCTAssertFalse(visible, @"test artifacts never reach the Missions list");
    XCTAssertNil([OMRouteStore routeNamed:m.name], @"test artifacts are not loadable by name");
    XCTAssertTrue([OMRouteStore deleteRouteNamed:m.name error:NULL]);
}

// The texture pipeline (bundle day texture -> Soviet duotone map -> RGBA
// buffer) must produce a valid, non-empty image, headless.
- (void)testMapTexturePipeline {
    CGImageRef day = [OMMapTextureFactory dayTextureImage];
    XCTAssertTrue(day != NULL, @"bundled earth_day.jpg must load");
    if (!day) return;
    CGImageRef soviet = [OMMapTextureFactory sovietMapFromDayTexture:day graticule:YES];
    XCTAssertTrue(soviet != NULL);
    CGImageRelease(day);
    if (soviet) {
        XCTAssertEqual(CGImageGetWidth(soviet), 2048);
        XCTAssertEqual(CGImageGetHeight(soviet), 1024);
        CGImageRelease(soviet);
    }
    CGImageRef again = [OMMapTextureFactory dayTextureImage];
    if (again) {
        NSInteger w = 0, h = 0;
        uint8_t *buf = [OMMapTextureFactory rgbaBufferForImage:again width:&w height:&h];
        XCTAssertTrue(buf != NULL);
        XCTAssertEqual(w, 1024);
        XCTAssertEqual(h, 512);
        if (buf) free(buf);
        CGImageRelease(again);
    }
}

// The orientation matrix must stay orthonormal across a full orbit sweep
// (including southern hemisphere and both equator crossings).
- (void)testOrientationOrthonormalSweep {
    double incl = 64.95;
    for (double alpha = 0.0; alpha < 360.0; alpha += 15.0) {
        double lat = OMAsinDeg(sin(OMDegToRad(incl)) * sin(OMDegToRad(alpha)));
        OMVec3 rows[3];
        [OMGlobusModel orientationRowsForSubpointLat:lat lon:alpha * 2.0 alongOrbitDeg:alpha inclinationDeg:incl rows:rows];
        for (int i = 0; i < 3; i++) {
            double n = sqrt(rows[i].x * rows[i].x + rows[i].y * rows[i].y + rows[i].z * rows[i].z);
            XCTAssertEqualWithAccuracy(n, 1.0, 1e-9, @"row %d at alpha %.0f", i, alpha);
        }
        // Rows mutually orthogonal
        double d01 = rows[0].x * rows[1].x + rows[0].y * rows[1].y + rows[0].z * rows[1].z;
        XCTAssertEqualWithAccuracy(d01, 0.0, 1e-9, @"r0.r1 at alpha %.0f", alpha);
        // Subpoint maps to the crosshair
        OMVec3 s = OMDirectionForLatLonDeg(lat, alpha * 2.0);
        double sz = rows[2].x * s.x + rows[2].y * s.y + rows[2].z * s.z;
        XCTAssertEqualWithAccuracy(sz, 1.0, 1e-9, @"subpoint at alpha %.0f", alpha);
    }
}

// Polar routes and a tilted axis facing the viewer make the usual tangent
// bases degenerate. The fallback must still produce a proper rotation that
// puts the subpoint under the crosshair.
- (void)testOrientationMatrixAtPolesAndAxisSingularities {
    struct { double lat, lon, alpha, incl; } cases[] = {
        {-90.0, 0.0, -90.0, 90.0},   // South Pole, polar axis away from viewer
        {90.0, 0.0, 270.0, 90.0},    // North Pole, polar axis away from viewer
        {0.0, 0.0, 90.0, 90.0},      // equator, polar axis toward viewer
        {0.0, 0.0, 270.0, 90.0},     // equator, polar axis away from viewer
    };
    for (size_t c = 0; c < sizeof(cases) / sizeof(cases[0]); c++) {
        OMVec3 rows[3];
        [OMGlobusModel orientationRowsForSubpointLat:cases[c].lat
                                                 lon:cases[c].lon
                                       alongOrbitDeg:cases[c].alpha
                                       inclinationDeg:cases[c].incl
                                                rows:rows];
        for (int i = 0; i < 3; i++) {
            double n = sqrt(rows[i].x * rows[i].x + rows[i].y * rows[i].y + rows[i].z * rows[i].z);
            XCTAssertEqualWithAccuracy(n, 1.0, 1e-9, @"row %d case %zu", i, c);
        }
        for (int i = 0; i < 3; i++) {
            for (int j = i + 1; j < 3; j++) {
                double dot = rows[i].x * rows[j].x + rows[i].y * rows[j].y + rows[i].z * rows[j].z;
                XCTAssertEqualWithAccuracy(dot, 0.0, 1e-9, @"rows %d.%d case %zu", i, j, c);
            }
        }
        OMVec3 s = OMDirectionForLatLonDeg(cases[c].lat, cases[c].lon);
        double sx = rows[0].x * s.x + rows[0].y * s.y + rows[0].z * s.z;
        double sy = rows[1].x * s.x + rows[1].y * s.y + rows[1].z * s.z;
        double sz = rows[2].x * s.x + rows[2].y * s.y + rows[2].z * s.z;
        XCTAssertEqualWithAccuracy(sx, 0.0, 1e-9, @"case %zu subpoint X", c);
        XCTAssertEqualWithAccuracy(sy, 0.0, 1e-9, @"case %zu subpoint Y", c);
        XCTAssertEqualWithAccuracy(sz, 1.0, 1e-9, @"case %zu subpoint Z", c);
    }
}

@end
