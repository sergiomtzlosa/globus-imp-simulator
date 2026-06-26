#import <SceneKit/SceneKit.h>
#import <AppKit/AppKit.h>
#import "OMSimulationEngine.h"

NS_ASSUME_NONNULL_BEGIN

// SceneKit model of the Globus IMP device: aluminum housing, rotating globe
// under a transparent crosshair dome, dial counters, КОРРЕКЦИЯ knobs, visible
// frame + polar axis and an orbitable camera.
@interface OMGlobusSceneController : NSViewController

- (instancetype)initWithEngine:(OMSimulationEngine *)engine;

// Test / integration hooks.
@property (nonatomic, readonly) SCNView *sceneView;
- (void)resetCamera;
- (void)applyPointerOrbitDelta:(CGPoint)delta;
- (void)stepSceneAtTime:(NSTimeInterval)time;
- (void)applyLocalization;

@end

NS_ASSUME_NONNULL_END
