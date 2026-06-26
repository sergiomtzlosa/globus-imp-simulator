#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// Authentic Globus INK/IMP circular-orbit ground-track math (see righto.com):
//   lat = asin(sin i * sin(2*pi*t/T))
//   lon = atan2(cos i * sin(theta), cos(theta)) + omega * dt + lambda0
// where theta is the along-orbit angle, dt the time since the most recent
// ascending-node crossing, omega the Earth's sidereal rotation rate and
// lambda0 the longitude of the ascending node (Earth-fixed).
@interface OMCircularTrack : NSObject

- (instancetype)initWithInclinationDeg:(double)inclinationDeg
                        periodMinutes:(double)periodMinutes
                           lambda0Deg:(double)lambda0Deg
                   alpha0DegAtEpoch:(double)alpha0DegAtEpoch
              epochIntervalSince1970:(double)epochIntervalSince1970;

@property (nonatomic, readonly) double inclinationDeg;
@property (nonatomic, readonly) double periodMinutes;
@property (nonatomic, readonly) double lambda0Deg;

// t = absolute time (seconds since 1970).
- (void)subpointForTime:(double)t
            latitudeDeg:(double * _Nullable)outLat
           longitudeDeg:(double * _Nullable)outLon
          alongOrbitDeg:(double * _Nullable)outAlpha
           orbitNumber:(double * _Nullable)outOrbit;

// t = seconds since the track epoch.
- (void)subpointForOffset:(double)offsetSeconds
              latitudeDeg:(double * _Nullable)outLat
             longitudeDeg:(double * _Nullable)outLon
           alongOrbitDeg:(double * _Nullable)outAlpha
            orbitNumber:(double * _Nullable)outOrbit;

- (double)periodSeconds;

@end

NS_ASSUME_NONNULL_END
