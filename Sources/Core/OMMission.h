#import <Foundation/Foundation.h>
#import "OMKeplerPropagator.h"

@class OMRouteWaypoint;

NS_ASSUME_NONNULL_BEGIN

// Mission timeline event.
@interface OMMissionEvent : NSObject
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *detail;
@property (nonatomic, assign) double timeFromStart;   // seconds after launch
@property (nonatomic, copy) NSString *kind;           // launch / insertion / telemetry / retrofire / separation / landing / ejection
- (instancetype)initWithName:(NSString *)name detail:(NSString *)detail timeFromStart:(double)t kind:(NSString *)kind;
- (NSDictionary *)jsonRepresentation;
@end

// A route: orbital elements, the Globus circular-track fit, landing site and
// a timeline of events.
@interface OMMission : NSObject

@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *summary;
@property (nonatomic, assign) double startDateIntervalSince1970;  // launch
@property (nonatomic, strong) OMOrbitalElements *elements;

// Globus circular-track fit (the device only knows circular orbits)
@property (nonatomic, assign) double trackInclinationDeg;
@property (nonatomic, assign) double trackPeriodMinutes;
@property (nonatomic, assign) double trackLambda0Deg;
@property (nonatomic, assign) double trackAlpha0Deg;              // at trackEpoch
@property (nonatomic, assign) double trackEpochOffsetSeconds;     // after startDate

@property (nonatomic, assign) double launchSiteLatitudeDeg;
@property (nonatomic, assign) double launchSiteLongitudeDeg;
@property (nonatomic, assign) double landingSiteLatitudeDeg;
@property (nonatomic, assign) double landingSiteLongitudeDeg;

// Timed ground-track samples from Resources/route.json, route-interpolated.json
// and globus.json.
@property (nonatomic, copy, nullable) NSArray<OMRouteWaypoint *> *groundTrackWaypoints;

@property (nonatomic, copy) NSArray<OMMissionEvent *> *events;

@property (nonatomic, readonly) double durationSeconds;   // last event time

- (double)trackEpochIntervalSince1970;

+ (instancetype)vostok1Preset;

- (NSDictionary *)jsonRepresentation;
- (BOOL)loadFromJSON:(NSDictionary *)json;

@end

NS_ASSUME_NONNULL_END
