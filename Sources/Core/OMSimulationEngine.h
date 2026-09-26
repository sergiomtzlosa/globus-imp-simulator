#import <Foundation/Foundation.h>
#import "OMGlobusModel.h"
#import "OMMission.h"
#import "OMSimulationClock.h"
#import "OMConstants.h"

NS_ASSUME_NONNULL_BEGIN

@class OMSimulationEngine;
FOUNDATION_EXPORT NSString * const OMEngineDidUpdateNotification;
FOUNDATION_EXPORT NSString * const OMEngineEventFiredNotification;
FOUNDATION_EXPORT NSString * const OMEngineDidResetNotification;

@protocol OMSimulationEngineDelegate <NSObject>
@optional
- (void)engineDidUpdate:(OMSimulationEngine *)engine;
- (void)engine:(OMSimulationEngine *)engine didFireEvent:(OMMissionEvent *)event;
@end

@class OMSimulationClock;
@class OMRouteTrack;

// Ties the clock to the propagators and the globus model, fires timeline
// events, and publishes the current state for the 2D and 3D views.
@interface OMSimulationEngine : NSObject

@property (nonatomic, strong) OMSimulationClock *clock;
@property (nonatomic, strong) OMMission *mission;
@property (nonatomic, strong) OMGlobusModel *globusModel;
@property (nonatomic, strong, readonly, nullable) OMRouteTrack *routeTrack;
@property (nonatomic, weak, nullable) id<OMSimulationEngineDelegate> delegate;

// Spacecraft state (3D view), from the Kepler propagator
@property (nonatomic, readonly) OMVec3 eciPositionKm;
@property (nonatomic, readonly) double keplerLatitudeDeg;
@property (nonatomic, readonly) double keplerLongitudeDeg;
@property (nonatomic, readonly) double keplerAltitudeKm;
@property (nonatomic, readonly) BOOL retrofireActive;   // near the retrofire event
@property (nonatomic, readonly, nullable) NSString *lastEventKind;

// Sun
@property (nonatomic, readonly) double sunLatitudeDeg;
@property (nonatomic, readonly) double sunLongitudeDeg;

// Manual globe trims set by the faceplate Э and О knobs. They move only the
// dead-reckoning globus display; the 3D spacecraft and Earth scene remain on
// the flown track.
@property (nonatomic, assign) double equatorTrimDeg; // Э: -180 … +180
@property (nonatomic, assign) double orbitTrimDeg;   // О: -180 … +180

- (instancetype)initWithMission:(OMMission *)mission;

// Rebuild the circular track from the mission and seed the instrument
// (authentic: the crew dials the uplinked parameters in).
- (void)loadMission:(OMMission *)mission;

// Return the current mission to MET 00:00:00 with fresh counters and event
// state. Posts OMEngineDidResetNotification after publishing the new state.
- (void)resetMissionToLaunch;

// Rebuild the circular track from the current configuration (user tweaks).
- (void)applyConfiguration;

- (void)start;
- (void)stop;

// One engine step (called by the timer and after scrubbing).
- (void)update;

// место посадки mode (spin forward to the landing point)
- (void)setLandingMode:(BOOL)on;
- (BOOL)landingMode;

@end

NS_ASSUME_NONNULL_END
