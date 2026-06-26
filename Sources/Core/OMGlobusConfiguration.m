#import "OMGlobusConfiguration.h"

@implementation OMGlobusConfiguration

- (instancetype)init {
    return [self initWithDefaults:YES];
}

- (instancetype)initWithDefaults:(BOOL)defaults {
    self = [super init];
    if (self && defaults) {
        _inclinationDeg = 64.95;
        _nominalPeriodMinutes = 91.85;
        _periodCorrectionMinutes = -2.51;   // 91.85 - 2.51 = 89.34 min (Vostok 1)
        _lambda0Deg = -2.9;
        _alpha0Deg = 73.7;
        _trackEpochIntervalSince1970 = -275247720.0; // 1961-04-12 06:18:00 UTC
        _landingAngleDeg = 120.0;
        _terminatorMode = OMTerminatorModeEpoch;
        _fixedSunLatitudeDeg = 8.3;
        _fixedSunLongitudeDeg = 0;
        _mapStyle = OMMapStyleSoviet;
        _showGraticule = YES;
        _dayNightShading = YES;
        _solenoidStepping = NO;
        _match3DGlobusView = YES;
    }
    return self;
}

- (double)effectivePeriodMinutes {
    return self.nominalPeriodMinutes + self.periodCorrectionMinutes;
}

+ (instancetype)defaultConfiguration {
    return [[self alloc] initWithDefaults:YES];
}

- (NSDictionary *)jsonRepresentation {
    return @{
        @"version": @1,
        @"inclinationDeg": @(self.inclinationDeg),
        @"nominalPeriodMinutes": @(self.nominalPeriodMinutes),
        @"periodCorrectionMinutes": @(self.periodCorrectionMinutes),
        @"lambda0Deg": @(self.lambda0Deg),
        @"alpha0Deg": @(self.alpha0Deg),
        @"trackEpochIntervalSince1970": @(self.trackEpochIntervalSince1970),
        @"landingAngleDeg": @(self.landingAngleDeg),
        @"terminatorMode": @(self.terminatorMode),
        @"fixedSunLatitudeDeg": @(self.fixedSunLatitudeDeg),
        @"fixedSunLongitudeDeg": @(self.fixedSunLongitudeDeg),
        @"mapStyle": @(self.mapStyle),
        @"showGraticule": @(self.showGraticule),
        @"dayNightShading": @(self.dayNightShading),
        @"solenoidStepping": @(self.solenoidStepping),
        @"match3DGlobusView": @(self.match3DGlobusView),
    };
}

- (BOOL)loadFromJSON:(NSDictionary *)json {
    if (![json isKindOfClass:[NSDictionary class]]) return NO;
    NSDictionary *d = json;
    _inclinationDeg = [d[@"inclinationDeg"] doubleValue];
    _nominalPeriodMinutes = [d[@"nominalPeriodMinutes"] doubleValue];
    _periodCorrectionMinutes = [d[@"periodCorrectionMinutes"] doubleValue];
    _lambda0Deg = [d[@"lambda0Deg"] doubleValue];
    _alpha0Deg = [d[@"alpha0Deg"] doubleValue];
    _trackEpochIntervalSince1970 = [d[@"trackEpochIntervalSince1970"] doubleValue];
    _landingAngleDeg = [d[@"landingAngleDeg"] doubleValue];
    _terminatorMode = [d[@"terminatorMode"] integerValue];
    _fixedSunLatitudeDeg = [d[@"fixedSunLatitudeDeg"] doubleValue];
    _fixedSunLongitudeDeg = [d[@"fixedSunLongitudeDeg"] doubleValue];
    _mapStyle = MIN(1, MAX(0, [d[@"mapStyle"] integerValue]));
    _showGraticule = [d[@"showGraticule"] boolValue];
    _dayNightShading = [d[@"dayNightShading"] boolValue];
    _solenoidStepping = [d[@"solenoidStepping"] boolValue];
    // Older configuration files predate the option; they should adopt the
    // matched orientation rather than preserve the mirrored 2D map.
    _match3DGlobusView = d[@"match3DGlobusView"] ? [d[@"match3DGlobusView"] boolValue] : YES;
    return YES;
}

@end
