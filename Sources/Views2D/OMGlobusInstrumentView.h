#import <AppKit/AppKit.h>
#import "OMConstants.h"
#import "OMGlobusModel.h"
#import "OMSimulationEngine.h"
#import "OMMapTextureFactory.h"

NS_ASSUME_NONNULL_BEGIN

// Faithful 2D rendering of the Globus IMP front face: rotating terrestrial
// globe under a fixed crosshair, latitude/longitude drum counters, orbit
// counter (ЧИСЛО ВИТКОВ), «место посадки» lamp, and working КОРРЕКЦИЯ knobs.
@interface OMGlobusInstrumentView : NSView

- (instancetype)initWithEngine:(OMSimulationEngine *)engine;
- (void)applyLocalization;

// Test / integration hooks. 1 is the default framing; positive scroll delta
// means scroll up = zoom in. The default-style top-right button calls
// resetGlobeZoom: to restore both zoom and center.
@property (nonatomic, readonly) CGFloat globeZoomScale;
@property (nonatomic, readonly) NSPoint globeCenterOffset;
@property (nonatomic, readonly) NSUInteger globeImageGeneration; // bumps when the cached globe bitmap is rebuilt
- (void)applyGlobeZoomScrollDelta:(CGFloat)delta;
- (void)resetGlobeZoom:(nullable id)sender;

// Route printing hooks. The 2D globe strokes the same OMRouteTrack samples as
// the 3D inset; these report how much of that route reached the last draw.
@property (nonatomic, readonly) NSUInteger routeOverlaySampleCount;
@property (nonatomic, readonly) NSUInteger routeOverlayPointCount;
@property (nonatomic, readonly) NSRect routeOverlayBounds;

// Correction dial hooks. The outer pointer maps the lower 180° scale to the
// full range of the selected parameter (T, λ or α); the fraction drives the
// needle. The inner С/П/Л selector points up/left/lower-left and selects a
// parameter, so the dial is not a compass.
@property (nonatomic, readonly) NSRect correctionDialBoundingFrame;
@property (nonatomic, readonly) NSRect correctionKnobFrame;
@property (nonatomic, readonly) NSInteger selectedCorrectionParameter; // 0=T, 1=λ, 2=α
@property (nonatomic, readonly) double correctionNeedleFraction;        // 0…1
- (void)selectCorrectionParameter:(NSInteger)index;
- (void)applyCorrectionDialDeltaDegrees:(CGFloat)delta;
// Point-based equivalents of mouseDown:/mouseDragged: so hit testing and
// accumulated drag can be checked headlessly without a synthetic NSWindow.
// Travel is clamped to the range remaining from the grab point, so reversing
// direction after hitting either end moves the needle immediately.
- (BOOL)beginCorrectionDialDragAtPoint:(NSPoint)point;
- (void)continueCorrectionDialDragToPoint:(NSPoint)point;

// Horizontal space reserved at the trailing edge by the 3D PiP and the
// configuration aside. The reset control moves left so it stays clickable.
- (void)setTopRightOverlayInset:(CGFloat)inset;

@end

NS_ASSUME_NONNULL_END
