#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// Sidereal-time and sun-position utilities.
// Times are NSTimeInterval since 1970 (UTC seconds).
@interface OMSidereal : NSObject

+ (double)julianDateForTimeIntervalSince1970:(double)t;

// Greenwich Mean Sidereal Time in degrees [0, 360), IAU 1982 model.
+ (double)gmstDegreesForTimeIntervalSince1970:(double)t;

// Subsolar point (geocentric latitude / longitude, degrees) for a given time.
+ (void)subsolarPointForTimeIntervalSince1970:(double)t
                                 latitudeDeg:(double * _Nullable)outLat
                                longitudeDeg:(double * _Nullable)outLon;

@end

NS_ASSUME_NONNULL_END
