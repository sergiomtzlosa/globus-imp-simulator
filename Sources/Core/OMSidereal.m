#import "OMSidereal.h"
#import "OMConstants.h"

@implementation OMSidereal

+ (double)julianDateForTimeIntervalSince1970:(double)t {
    return t / 86400.0 + 2440587.5;
}

+ (double)gmstDegreesForTimeIntervalSince1970:(double)t {
    double jd = [self julianDateForTimeIntervalSince1970:t];
    double d = jd - 2451545.0;
    double T = d / 36525.0;
    double gmst = 280.46061837
                + 360.98564736629 * d
                + 0.000387933 * T * T
                - T * T * T / 38710000.0;
    return OMNorm360(gmst);
}

+ (void)subsolarPointForTimeIntervalSince1970:(double)t
                                 latitudeDeg:(double *)outLat
                                longitudeDeg:(double *)outLon {
    double jd = [self julianDateForTimeIntervalSince1970:t];
    double n = jd - 2451545.0;
    // Mean longitude and mean anomaly of the sun (degrees)
    double L = OMNorm360(280.460 + 0.9856474 * n);
    double g = OMNorm360(357.528 + 0.9856003 * n);
    double gRad = OMDegToRad(g);
    // Ecliptic longitude
    double lambda = OMNorm360(L + 1.915 * sin(gRad) + 0.020 * sin(2.0 * gRad));
    double eps = OMEarthObliquityDeg - 0.0000004 * n;
    double lamRad = OMDegToRad(lambda), epsRad = OMDegToRad(eps);
    // Right ascension / declination
    double ra = OMNorm360(OMAtan2Deg(cos(epsRad) * sin(lamRad), cos(lamRad)));
    double dec = OMAsinDeg(sin(epsRad) * sin(lamRad));
    if (outLat) *outLat = dec;
    if (outLon) *outLon = OMNorm180(ra - [self gmstDegreesForTimeIntervalSince1970:t]);
}

@end
