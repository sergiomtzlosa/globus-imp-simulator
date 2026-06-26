#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// Simulation clock: absolute sim time (seconds since 1970), playback speed,
// scrubbing, and "live" mode (sim time = wall clock).
@interface OMSimulationClock : NSObject

@property (nonatomic, assign) double timeIntervalSince1970;
@property (nonatomic, assign) double speed;        // 1.0 = real time
@property (nonatomic, assign, getter=isPlaying) BOOL playing;
@property (nonatomic, assign, getter=isLive) BOOL live;

- (instancetype)initWithTimeIntervalSince1970:(double)t;

// Advance the clock by real dt seconds (called from the engine timer).
- (void)tick:(double)dt;

@end

NS_ASSUME_NONNULL_END
