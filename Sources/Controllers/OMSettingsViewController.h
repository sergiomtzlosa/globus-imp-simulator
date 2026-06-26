#import <AppKit/AppKit.h>
#import "OMSimulationEngine.h"

NS_ASSUME_NONNULL_BEGIN

// Settings tab: all globus configuration controls (inclination, orbital
// period, КОРРЕКЦИЯ, λ0, landing angle, terminator, map style, shading,
// solenoid stepping) plus configuration save/load.
@interface OMSettingsViewController : NSViewController

- (instancetype)initWithEngine:(OMSimulationEngine *)engine;

// Persistence helpers behind the Save/Delete buttons. Exposed so UI tests can
// verify named Load-list rows without driving modal alerts.
- (BOOL)saveConfigurationNamed:(NSString *)name error:(NSError **)error;
- (BOOL)deleteConfigurationNamed:(NSString *)name error:(NSError **)error;

@end

NS_ASSUME_NONNULL_END
