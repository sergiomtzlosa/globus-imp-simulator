#import <AppKit/AppKit.h>
#import "OMSimulationEngine.h"

NS_ASSUME_NONNULL_BEGIN

// Missions tab: table of saved routes (plus the built-in Vostok 1 preset),
// load / save / export / import / delete actions, and a timeline list.
@interface OMMissionsViewController : NSViewController

- (instancetype)initWithEngine:(OMSimulationEngine *)engine;

@end

NS_ASSUME_NONNULL_END
