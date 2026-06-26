#import "OMCircularTrack.h"
#import "OMConstants.h"

@interface OMCircularTrack ()
@property (nonatomic, assign, readwrite) double inclinationDeg;
@property (nonatomic, assign, readwrite) double periodMinutes;
@property (nonatomic, assign, readwrite) double lambda0Deg;
@property (nonatomic, assign, readwrite) double alpha0Deg;
@property (nonatomic, assign, readwrite) double epoch;
@end

@implementation OMCircularTrack

- (instancetype)initWithInclinationDeg:(double)inclinationDeg
                        periodMinutes:(double)periodMinutes
                           lambda0Deg:(double)lambda0Deg
                   alpha0DegAtEpoch:(double)alpha0DegAtEpoch
              epochIntervalSince1970:(double)epochIntervalSince1970 {
    self = [super init];
    if (self) {
        _inclinationDeg = inclinationDeg;
        _periodMinutes = periodMinutes > 1.0 ? periodMinutes : 1.0;
        _lambda0Deg = lambda0Deg;
        _alpha0Deg = alpha0DegAtEpoch;
        _epoch = epochIntervalSince1970;
    }
    return self;
}

- (double)periodSeconds {
    return _periodMinutes * 60.0;
}

- (void)subpointForTime:(double)t
            latitudeDeg:(double *)outLat
           longitudeDeg:(double *)outLon
          alongOrbitDeg:(double *)outAlpha
           orbitNumber:(double *)outOrbit {
    [self subpointForOffset:(t - _epoch)
                latitudeDeg:outLat
               longitudeDeg:outLon
              alongOrbitDeg:outAlpha
               orbitNumber:outOrbit];
}

- (void)subpointForOffset:(double)offsetSeconds
              latitudeDeg:(double *)outLat
             longitudeDeg:(double *)outLon
           alongOrbitDeg:(double *)outAlpha
            orbitNumber:(double *)outOrbit {
    double Ts = [self periodSeconds];
    double theta = _alpha0Deg + 360.0 * offsetSeconds / Ts;   // continuous along-orbit angle
    if (outAlpha) *outAlpha = theta;
    if (outOrbit) *outOrbit = (theta - _alpha0Deg) / 360.0;

    double th = OMNorm360(theta);                             // [0, 360)
    double dt = th / 360.0 * Ts;                              // time since last ascending crossing
    double iRad = OMDegToRad(_inclinationDeg);
    double thRad = OMDegToRad(th);

    double lat = OMAsinDeg(sin(iRad) * sin(thRad));
    double lon = OMAtan2Deg(cos(iRad) * sin(thRad), cos(thRad))
               + OMEarthRotationDegPerSec * dt
               + _lambda0Deg;
    lon = OMNorm180(lon);

    if (outLat) *outLat = lat;
    if (outLon) *outLon = lon;
}

@end
