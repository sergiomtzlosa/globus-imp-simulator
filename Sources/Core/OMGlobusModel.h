#import <Foundation/Foundation.h>
#import "OMGlobusConfiguration.h"
#import "OMConstants.h"

NS_ASSUME_NONNULL_BEGIN

// Display state of the simulated instrument, updated by the engine and read
// by the 2D and 3D views.
//
// Device geometry (identical in both views):
//   X = housing rotation axis (horizontal, pointing right)
//   Y = up
//   Z = toward the viewer; the fixed crosshair sits at the globe point +Z.
//   Polar axis at frame angle 0: P0 = cos(i)*X + sin(i)*Y  ->  the crosshair
//   traces an orbit inclined i when the frame rotates about X by the
//   along-orbit angle alpha.
//
// The orientation matrix M maps Earth-fixed directions to device space:
//   M * s = z (subsatellite point under the crosshair)
//   M * n = P(alpha) (Earth north pole along the tilted globe axis)
// The 2D renderer transforms pixels with M^T; the 3D globe node uses M as its
// rotation (columns = images of the Earth-fixed basis vectors).
@interface OMGlobusModel : NSObject

@property (nonatomic, strong) OMGlobusConfiguration *configuration;

// Live instrument readouts
@property (nonatomic, assign) double displayLatitudeDeg;    // crosshair point
@property (nonatomic, assign) double displayLongitudeDeg;
@property (nonatomic, assign) double latitudeDialDeg;
@property (nonatomic, assign) double longitudeDialDeg;
@property (nonatomic, assign) NSInteger orbitNumber;        // completed whole revolutions (0 before insertion)
@property (nonatomic, assign) double orbitFraction;         // fraction of the current revolution (0..1)

// Shared readout formatting: both the 2D drums and the 3D panel print the same
// zero-based count, so the instrument never starts at 00.9 before launch.
- (NSString *)orbitCounterString;   // three digits, e.g. 000, 011
- (NSString *)orbitDisplayString;   // dotted form, e.g. 00.0, 01.1

// Landing mode (место посадки)
@property (nonatomic, assign) BOOL landingMode;
@property (nonatomic, assign) double landingLatitudeDeg;
@property (nonatomic, assign) double landingLongitudeDeg;

// Light/shadow
@property (nonatomic, assign) double sunLatitudeDeg;
@property (nonatomic, assign) double sunLongitudeDeg;

// Frame rotation (decorative in 3D; authentic decomposition)
@property (nonatomic, assign) double frameAngleDeg;         // rotation about housing axis X

// Orientation matrix M (earth -> device), row-major 3x3.
@property (nonatomic, assign) OMVec3 orientationRow0;
@property (nonatomic, assign) OMVec3 orientationRow1;
@property (nonatomic, assign) OMVec3 orientationRow2;

- (instancetype)initWithConfiguration:(OMGlobusConfiguration *)configuration;

// Fill rows (pointer to 3 OMVec3) with the orientation matrix for the given subpoint.
+ (void)orientationRowsForSubpointLat:(double)latDeg
                                  lon:(double)lonDeg
                        alongOrbitDeg:(double)alphaDeg
                        inclinationDeg:(double)inclDeg
                                 rows:(OMVec3 *)rows;

@end

NS_ASSUME_NONNULL_END
