#import <Foundation/Foundation.h>
#import <math.h>

NS_ASSUME_NONNULL_BEGIN

// Physical constants (km, seconds)
static const double OMEarthRadiusKm            = 6371.0;
static const double OMEarthMu                  = 398600.4418;       // km^3/s^2
static const double OMEarthRotationDegPerSec   = 360.98564736629 / 86400.0; // sidereal
static const double OMEarthObliquityDeg        = 23.4392911;

// Scene scale: 1 SceneKit unit = 1000 km
static const double OMSceneKmPerUnit           = 1000.0;

// Route lines are drawn on the surface of a globe, not at the flown altitude.
// A small radial lift keeps the line above the sphere without z-fighting; use
// the same factor in every 3D view so the printed track reads identically.
static const double OMRouteSurfaceLift         = 1.004;

#pragma mark - Math helpers

static inline double OMDegToRad(double d) { return d * M_PI / 180.0; }
static inline double OMRadToDeg(double r) { return r * 180.0 / M_PI; }
static inline double OMClamp01(double v)  { return v < 0 ? 0 : (v > 1 ? 1 : v); }

// Normalize to [0, 360)
static inline double OMNorm360(double d) {
    double r = fmod(d, 360.0);
    if (r < 0) r += 360.0;
    return r;
}

// Normalize to (-180, 180]
static inline double OMNorm180(double d) {
    double r = fmod(d + 180.0, 360.0);
    if (r < 0) r += 360.0;
    return r - 180.0;
}

static inline double OMAsinDeg(double v) { return OMRadToDeg(asin(v < -1 ? -1 : (v > 1 ? 1 : v))); }
static inline double OMAtan2Deg(double y, double x) { return OMRadToDeg(atan2(y, x)); }

// Smoothstep between edges (for soft terminator shading)
static inline double OMSmoothStep(double e0, double e1, double x) {
    double t = (x - e0) / (e1 - e0);
    t = OMClamp01(t);
    return t * t * (3 - 2 * t);
}

// 3D vector helpers (doubles) used by the globus orientation math.
typedef struct { double x, y, z; } OMVec3;

static inline OMVec3 OMVec3Make(double x, double y, double z) { OMVec3 v = {x, y, z}; return v; }
static inline OMVec3 OMVec3Sub(OMVec3 a, OMVec3 b) { return OMVec3Make(a.x - b.x, a.y - b.y, a.z - b.z); }
static inline OMVec3 OMVec3Scale(OMVec3 a, double k) { return OMVec3Make(a.x * k, a.y * k, a.z * k); }
static inline double OMVec3Dot(OMVec3 a, OMVec3 b) { return a.x * b.x + a.y * b.y + a.z * b.z; }
static inline OMVec3 OMVec3Cross(OMVec3 a, OMVec3 b) {
    return OMVec3Make(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x);
}
static inline double OMVec3Length(OMVec3 a) { return sqrt(OMVec3Dot(a, a)); }
static inline OMVec3 OMVec3Normalize(OMVec3 a) {
    double l = OMVec3Length(a);
    return l > 1e-12 ? OMVec3Scale(a, 1.0 / l) : OMVec3Make(0, 0, 0);
}

// Earth-fixed unit vector from geocentric latitude / longitude (deg).
// x -> lon 0 (Greenwich), y -> north pole, z -> lon 90E.
static inline OMVec3 OMDirectionForLatLonDeg(double latDeg, double lonDeg) {
    double phi = OMDegToRad(latDeg), lam = OMDegToRad(lonDeg);
    return OMVec3Make(cos(phi) * cos(lam), sin(phi), cos(phi) * sin(lam));
}

// Equirectangular texture coordinates for an Earth-fixed direction. u runs
// 0…1 from 180°W to 180°E and v runs 0…1 from the north pole to the south
// pole, matching the top-down rows of the bundled maps and the UVs generated
// for the SceneKit globe. Keeping this in one place prevents the 2D faceplate
// from sampling the map upside down while its route is projected normally.
static inline void OMEquirectangularUVForDirection(OMVec3 d, double *u, double *v) {
    double len = OMVec3Length(d);
    if (len < 1e-12) {
        if (u) *u = 0.5;
        if (v) *v = 0.5;
        return;
    }
    double y = MAX(-1.0, MIN(1.0, d.y / len));
    double lat = asin(y);
    double lon = atan2(d.z, d.x);
    if (u) *u = (lon / M_PI + 1.0) * 0.5;
    if (v) *v = 1.0 - (lat / (M_PI / 2.0) + 1.0) * 0.5;
}

NS_ASSUME_NONNULL_END
