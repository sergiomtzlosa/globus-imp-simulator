#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, OMTerminatorMode) {
    OMTerminatorModeEpoch = 0,   // sun from the mission epoch date
    OMTerminatorModeLive,        // sun from the wall-clock date
    OMTerminatorModeFixed,       // user-set subsolar point
};

typedef NS_ENUM(NSInteger, OMMapStyle) {
    OMMapStyleSoviet = 0,        // paper/olive duotone + graticule, like the Globus map
    OMMapStyleModern,            // NASA Blue Marble
};

// All user-configurable Globus instrument settings. What a Vostok crew would
// have dialed into the device before insertion, plus display options.
@interface OMGlobusConfiguration : NSObject

// Mechanical configuration (КОРРЕКЦИЯ / Э / О)
@property (nonatomic, assign) double inclinationDeg;        // fixed axis angle (Vostok: 65°)
@property (nonatomic, assign) double nominalPeriodMinutes;  // nominal 91.85
@property (nonatomic, assign) double periodCorrectionMinutes; // КОРРЕКЦИЯ: -5 … +5
@property (nonatomic, assign) double lambda0Deg;            // ascending node longitude (Э)
@property (nonatomic, assign) double alpha0Deg;             // along-orbit angle at track epoch (О)
@property (nonatomic, assign) double trackEpochIntervalSince1970; // epoch of alpha0

// Landing mechanism (место посадки)
@property (nonatomic, assign) double landingAngleDeg;       // default 120

// Display options
@property (nonatomic, assign) OMTerminatorMode terminatorMode;
@property (nonatomic, assign) double fixedSunLatitudeDeg;
@property (nonatomic, assign) double fixedSunLongitudeDeg;
@property (nonatomic, assign) OMMapStyle mapStyle;
@property (nonatomic, assign) BOOL showGraticule;
@property (nonatomic, assign) BOOL dayNightShading;
@property (nonatomic, assign) BOOL solenoidStepping;        // 1 Hz mechanical feel
@property (nonatomic, assign) BOOL match3DGlobusView;       // 2D map/route follows the 3D inset

- (double)effectivePeriodMinutes;

+ (instancetype)defaultConfiguration;

- (NSDictionary *)jsonRepresentation;
- (BOOL)loadFromJSON:(NSDictionary *)json;

@end

NS_ASSUME_NONNULL_END
