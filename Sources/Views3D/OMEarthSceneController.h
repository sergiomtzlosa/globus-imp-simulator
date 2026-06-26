#import <SceneKit/SceneKit.h>
#import <AppKit/AppKit.h>
#import "OMSimulationEngine.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, OMEarthCameraMode) {
    OMEarthCameraModeFollow = 0,   // chase the craft
    OMEarthCameraModeNadir,        // cosmonaut's Vzor view (looking down)
    OMEarthCameraModeOverview,     // whole orbit
};

// SceneKit scene: textured Earth rotating in real time (GMST), sun light,
// star field, procedural Vostok 1 on its orbit, ground-track + orbit lines,
// 1961 ground stations, camera modes and mission-event effects.
@interface OMEarthSceneController : NSViewController

- (instancetype)initWithEngine:(OMSimulationEngine *)engine;
- (void)setCameraMode:(OMEarthCameraMode)mode;
- (OMEarthCameraMode)cameraMode;

// Test / integration hooks.
@property (nonatomic, readonly) SCNView *sceneView;
@property (nonatomic, readonly) CGFloat zoomScale; // active mode magnification; 1 = default framing
- (CGFloat)zoomScaleForMode:(OMEarthCameraMode)mode;
- (void)stepSceneAtTime:(NSTimeInterval)time;
- (void)applyPointerOrbitDelta:(CGPoint)delta;
// Positive delta = scroll up = zoom in. Clamped to the same range as the
// scroll-wheel handler; exposed for integration tests.
- (void)applyZoomScrollDelta:(CGFloat)delta;
// Pinch magnification path used by the trackpad gesture recognizer. A factor
// above 1 zooms in; the result is clamped like wheel zoom.
- (void)applyZoomScaleFactor:(CGFloat)factor;
- (void)handleScrollWheel:(NSEvent *)event;
@property (nonatomic, readonly) BOOL hasScrollMonitor; // wheel works without a click
@property (nonatomic, readonly) BOOL hasMagnifyMonitor; // pinch works without a click
// Space reserved at the trailing edge by the configuration aside, so the
// top-right camera tab stays visible instead of being covered by the panel.
- (void)setOverlayTrailingInset:(CGFloat)inset;
- (void)applyLocalization;

@end

NS_ASSUME_NONNULL_END
