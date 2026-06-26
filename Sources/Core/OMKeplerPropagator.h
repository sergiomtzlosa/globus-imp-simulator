#import <Foundation/Foundation.h>
#import "OMConstants.h"

NS_ASSUME_NONNULL_BEGIN

// Keplerian orbital elements for the 3D view.
// Note: for circular-orbit presets argPerigeeDeg = 0 and meanAnomaly ≈
// the argument of latitude (along-orbit angle from the ascending node).
@interface OMOrbitalElements : NSObject

@property (nonatomic, assign) double perigeeAltKm;
@property (nonatomic, assign) double apogeeAltKm;
@property (nonatomic, assign) double inclinationDeg;
@property (nonatomic, assign) double raanDeg;              // Ω
@property (nonatomic, assign) double argPerigeeDeg;        // ω
@property (nonatomic, assign) double meanAnomalyAtEpochDeg; // M0
@property (nonatomic, assign) double epochIntervalSince1970;

- (double)semiMajorAxisKm;
- (double)eccentricity;
- (double)periodSeconds;

- (NSDictionary *)jsonRepresentation;
- (BOOL)loadFromJSON:(NSDictionary *)json;

@end

// Two-body Kepler propagator. Positions are returned in Earth-centered
// inertial coordinates (km, z = north). Subpoints are Earth-fixed.
@interface OMKeplerPropagator : NSObject

+ (OMVec3)eciPositionKmForElements:(OMOrbitalElements *)elements
          timeIntervalSince1970:(double)t;

+ (NSArray<NSValue *> *)eciOrbitPathKmForElements:(OMOrbitalElements *)elements sampleCount:(NSInteger)count;

@end

NS_ASSUME_NONNULL_END
