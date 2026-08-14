#import "OMGlobusModel.h"

@implementation OMGlobusModel

- (instancetype)initWithConfiguration:(OMGlobusConfiguration *)configuration {
    self = [super init];
    if (self) {
        _configuration = configuration ?: [OMGlobusConfiguration defaultConfiguration];
        _orientationRow0 = OMVec3Make(1, 0, 0);
        _orientationRow1 = OMVec3Make(0, 1, 0);
        _orientationRow2 = OMVec3Make(0, 0, 1);
    }
    return self;
}

- (void)wholeRevolutions:(NSInteger *)whole tenths:(NSInteger *)tenths {
    NSInteger w = MAX(0, _orbitNumber);
    double f = MIN(1.0, MAX(0.0, _orbitFraction));
    NSInteger t = (NSInteger)floor(f * 10.0 + 0.5);
    if (t >= 10) {
        w += 1;
        t = 0;
    }
    if (whole) *whole = w;
    if (tenths) *tenths = t;
}

- (NSString *)orbitCounterString {
    NSInteger whole = 0, tenths = 0;
    [self wholeRevolutions:&whole tenths:&tenths];
    return [NSString stringWithFormat:@"%02ld%ld", (long)(whole % 100), (long)tenths];
}

- (NSString *)orbitDisplayString {
    NSInteger whole = 0, tenths = 0;
    [self wholeRevolutions:&whole tenths:&tenths];
    return [NSString stringWithFormat:@"%02ld.%ld", (long)(whole % 100), (long)tenths];
}

// Build M with:
//   M * s = z  (subsatellite point under the fixed crosshair)
//   M * n = P  (Earth north pole on the tilted globe axis)
// Construction: orthonormal bases
//   Earth:   a1 = s,  a2 = normalize(n - (n.s)s),  a3 = a1 x a2
//   Device:  b1 = z,  b2 = normalize(P - (P.z)z),  b3 = b1 x b2
//   M = sum over k of  b_k * a_k^T   (outer products)
// Then M*a1 = b1, M*a2 = b2, M*a3 = b3, and (using the consistency
// angle(s, n) == angle(z, P), which holds because s lies on the orbit great
// circle) M*n = P exactly.
+ (void)orientationRowsForSubpointLat:(double)latDeg
                                  lon:(double)lonDeg
                        alongOrbitDeg:(double)alphaDeg
                        inclinationDeg:(double)inclDeg
                                 rows:(OMVec3 *)rows {
    OMVec3 s = OMDirectionForLatLonDeg(latDeg, lonDeg);
    OMVec3 n = OMVec3Make(0, 1, 0);

    double a = OMDegToRad(alphaDeg), i = OMDegToRad(inclDeg);
    // P(alpha) = R_x(alpha) * P0,  P0 = (cos i, sin i, 0)
    OMVec3 p = OMVec3Make(cos(i), sin(i) * cos(a), sin(i) * sin(a));

    OMVec3 a1 = s;
    OMVec3 a2raw = OMVec3Sub(n, OMVec3Scale(s, OMVec3Dot(n, s)));
    // At either pole the north direction is parallel to the subpoint, so the
    // usual tangent is undefined. Pick the meridian toward the equator; any
    // tangent gives a valid rotation and this one keeps longitudes readable.
    if (OMVec3Length(a2raw) < 1e-9) a2raw = OMDirectionForLatLonDeg(0.0, lonDeg);
    OMVec3 a2 = OMVec3Normalize(a2raw);
    OMVec3 a3 = OMVec3Cross(a1, a2);

    OMVec3 b1 = OMVec3Make(0, 0, 1);
    OMVec3 pPerp = OMVec3Sub(p, OMVec3Scale(b1, OMVec3Dot(p, b1)));
    // When the tilted polar axis points straight at (or away from) the
    // viewer, its in-plane bearing is undefined. The device X axis is always
    // perpendicular to the crosshair, so it is a stable fallback roll.
    if (OMVec3Length(pPerp) < 1e-9) pPerp = OMVec3Make(1, 0, 0);
    OMVec3 b2 = OMVec3Normalize(pPerp);
    OMVec3 b3 = OMVec3Cross(b1, b2);

    // M = sum over k of  b_k * a_k^T   (outer products)
    // row r, column c = b1[r]*a1[c] + b2[r]*a2[c] + b3[r]*a3[c]
    for (int r = 0; r < 3; r++) {
        double bv1 = ((const double *)&b1)[r];
        double bv2 = ((const double *)&b2)[r];
        double bv3 = ((const double *)&b3)[r];
        const double *a1v = (const double *)&a1;
        const double *a2v = (const double *)&a2;
        const double *a3v = (const double *)&a3;
        double *row = (double *)&rows[r];
        for (int c = 0; c < 3; c++) {
            row[c] = bv1 * a1v[c] + bv2 * a2v[c] + bv3 * a3v[c];
        }
    }
}

@end
