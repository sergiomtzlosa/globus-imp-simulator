#import <Foundation/Foundation.h>
#import "OMConstants.h"

typedef struct {
    double metSeconds;
    double latitudeDeg;
    double longitudeDeg;      // wrapped, [-180, 180]
    double unwrappedLongitudeDeg; // monotonic through +180, for 3D meshes
    double altitudeKm;
} OMRoutePoint;

NS_ASSUME_NONNULL_BEGIN

// One timed point from the bundled GeoJSON resources. Coordinates are decimal
// degrees, longitude positive east, and MET is seconds after mission start.
@interface OMRouteWaypoint : NSObject
@property (nonatomic, assign) double metSeconds;
@property (nonatomic, assign) double latitudeDeg;
@property (nonatomic, assign) double longitudeDeg;
@property (nonatomic, assign) double unwrappedLongitudeDeg;
@property (nonatomic, assign) double altitudeKm;
@property (nonatomic, copy, nullable) NSString *eventName;

- (instancetype)initWithMET:(double)metSeconds
                latitudeDeg:(double)latitudeDeg
                longitudeDeg:(double)longitudeDeg;
- (instancetype)initWithMET:(double)metSeconds
                latitudeDeg:(double)latitudeDeg
                longitudeDeg:(double)longitudeDeg
        unwrappedLongitudeDeg:(double)unwrappedLongitudeDeg
                  altitudeKm:(double)altitudeKm
                   eventName:(nullable NSString *)eventName;
- (NSDictionary *)jsonRepresentation;
+ (nullable instancetype)waypointFromJSON:(nullable id)json;
@end

// Single source of truth for the flown Vostok 1 ground track. The 2D Globus,
// the 3D Globus inset and the Vostok & Earth 3D scene all sample this track.
@interface OMRouteTrack : NSObject
@property (nonatomic, copy, readonly) NSArray<OMRouteWaypoint *> *waypoints;

// route.json: named event waypoints. route-interpolated.json: 1-minute track.
// globus.json: unwrapped longitude + altitude for the 3D renderer.
+ (nullable instancetype)vostok1Track;
+ (nullable NSArray<OMRouteWaypoint *> *)vostok1KeyWaypoints;

- (instancetype)initWithWaypoints:(NSArray<OMRouteWaypoint *> *)waypoints;
- (double)startMET;
- (double)endMET;
- (void)subpointAtMET:(double)met
          latitudeDeg:(double * _Nullable)latDeg
          longitudeDeg:(double * _Nullable)lonDeg
unwrappedLongitudeDeg:(double * _Nullable)unwrappedLonDeg
          altitudeKm:(double * _Nullable)altKm;

// NSValue-encoded OMRoutePoint values, inclusive of both ends.
- (NSArray<NSValue *> *)pointsFromMET:(double)startMET
                                toMET:(double)endMET
                          stepSeconds:(double)stepSeconds;
@end

NS_ASSUME_NONNULL_END
