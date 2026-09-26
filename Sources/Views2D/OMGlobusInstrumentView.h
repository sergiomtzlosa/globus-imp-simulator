#import <AppKit/AppKit.h>
#import "OMConstants.h"
#import "OMGlobusModel.h"
#import "OMSimulationEngine.h"
#import "OMMapTextureFactory.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, OMGlobusTrimAxis) {
    OMGlobusTrimAxisEquator = 0, // Э: equatorial longitude trim
    OMGlobusTrimAxisOrbit = 1,   // О: position along the orbit
};

// Faithful 2D rendering of the Globus IMP front face: rotating terrestrial
// globe under a fixed crosshair, latitude/longitude drum counters, orbit
// counter (ЧИСЛО ВИТКОВ), and the separate Э / О calibration knobs.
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

// Calibration-knob hooks. Each knob is a full-turn trim control mapped one-to-
// one with the pointer angle: neutral (0°) points up, +90° right, −90° left.
// Drag anywhere on the knob or its tick ring to turn it, or click without
// dragging to return that trim to its detent. The trims move the mechanical
// globe display only; the configuration sliders still own T / λ / α.
@property (nonatomic, readonly) NSRect trimDialBoundingFrame;
- (NSRect)trimKnobFrameForAxis:(OMGlobusTrimAxis)axis;
- (NSRect)trimReadoutFrameForAxis:(OMGlobusTrimAxis)axis;
- (double)trimDegreesForAxis:(OMGlobusTrimAxis)axis;
- (void)setTrimDegrees:(double)degrees forAxis:(OMGlobusTrimAxis)axis;
- (void)applyTrimDeltaDegrees:(CGFloat)delta forAxis:(OMGlobusTrimAxis)axis;
// Point-based equivalents of mouseDown:/mouseDragged:/mouseUp: so hit testing
// and drag/reset can be checked headlessly without a synthetic NSWindow.
- (BOOL)beginTrimDragAtPoint:(NSPoint)point;
- (void)continueTrimDragToPoint:(NSPoint)point;
- (void)endTrimDrag;
- (void)resetTrims;

// Horizontal space reserved at the trailing edge by the 3D PiP and the
// configuration aside. The reset control moves left so it stays clickable.
- (void)setTopRightOverlayInset:(CGFloat)inset;

@end

NS_ASSUME_NONNULL_END
