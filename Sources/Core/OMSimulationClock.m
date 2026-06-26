#import "OMSimulationClock.h"

@implementation OMSimulationClock

- (instancetype)initWithTimeIntervalSince1970:(double)t {
    self = [super init];
    if (self) {
        _timeIntervalSince1970 = t;
        _speed = 1.0;
        _playing = NO;
        _live = NO;
    }
    return self;
}

- (void)tick:(double)dt {
    if (self.live) {
        self.timeIntervalSince1970 = [NSDate date].timeIntervalSince1970;
        return;
    }
    if (self.playing) {
        self.timeIntervalSince1970 += dt * self.speed;
    }
}

@end
