#import "OMGlobusInstrumentView.h"
#import "OMCircularTrack.h"
#import "OMRouteTrack.h"
#import "OMLocalization.h"

static const CGFloat OMInstrumentOverlayInset = 16.0;
static const CGFloat OMInstrumentOverlayButtonMinWidth = 56.0;
static const CGFloat OMInstrumentOverlayButtonMinHeight = 26.0;

// КОРРЕКЦИЯ dial layout in 1080 × 720 design units. Every mark, label and
// readout is inside the recessed panel seam (22 units) at this size.
static const CGFloat OMKnobDesignX = 76.0;
static const CGFloat OMKnobDesignY = 82.0;
static const CGFloat OMKnobDesignDiameter = 152.0;
static const CGFloat OMKnobTickReach = 17.0;
static const CGFloat OMKnobReadoutY = 28.0;
static const CGFloat OMKnobReadoutWidth = 136.0;
static const CGFloat OMKnobReadoutHeight = 24.0;

// The visible correction scale is the lower semicircle: fraction 0 at π and
// fraction 1 at 2π. All selectable parameters span their full range over that
// 180° arc so the needle and the value read-out always agree.
static const double OMKnobArcStart = M_PI;
static const double OMKnobArcSweep = M_PI;

// Inner С/П/Л selector detents, matching the Voskhod front panel. С sits at
// the top so the default selector points north (up); П is to the left and Л
// on the lower-left, clear of the lower-semicircle correction needle.
static const double OMKnobSelectorAngles[3] = {
    M_PI / 2.0,
    M_PI,
    5.0 * M_PI / 4.0,
};

static void OMDrawCenteredString(NSString *string, NSPoint center, NSDictionary *attributes) {
    NSSize size = [string sizeWithAttributes:attributes];
    [string drawAtPoint:NSMakePoint(center.x - size.width / 2.0,
                                    center.y - size.height / 2.0)
         withAttributes:attributes];
}

@interface OMGlobusInstrumentView ()
@property (nonatomic, strong) OMSimulationEngine *engine;
@property (nonatomic, assign) CGFloat globeZoomScale;
@property (nonatomic, assign) NSPoint globeCenterOffset;
@property (nonatomic, assign) CGFloat topRightOverlayInset;
@property (nonatomic, strong) NSButton *resetViewButton;
@property (nonatomic, assign) NSUInteger routeOverlaySampleCount;
@property (nonatomic, assign) NSUInteger routeOverlayPointCount;
@property (nonatomic, assign) NSRect routeOverlayBounds;

// Map texture (RGBA byte buffer for the fast sampler)
@property (nonatomic, assign) uint8_t *texBuf;
@property (nonatomic, assign) NSInteger texW;
@property (nonatomic, assign) NSInteger texH;
@property (nonatomic, assign) NSInteger loadedStyle;
@property (nonatomic, assign) BOOL loadedGraticule;
@property (nonatomic, assign) NSUInteger textureGeneration;

// Globe bitmap cache (device-space per-pixel projection)
@property (nonatomic, assign) uint8_t *globeBuf;
@property (nonatomic, assign) CGContextRef globeCtx;
@property (nonatomic, assign) CGImageRef globeImage;
@property (nonatomic, assign) NSInteger globeSize;
@property (nonatomic, assign) double cachedAlpha;
@property (nonatomic, assign) double cachedSunLat;
@property (nonatomic, assign) double cachedSunLon;
@property (nonatomic, assign) BOOL cachedDayNight;
@property (nonatomic, assign) BOOL cachedLanding;
@property (nonatomic, assign) NSUInteger cachedTextureGeneration;
@property (nonatomic, copy) NSString *cachedGlobeConfigSignature;
@property (nonatomic, assign) NSUInteger globeImageGeneration;

// КОРРЕКЦИЯ knobs
@property (nonatomic, assign) NSInteger knobSelection; // 0=С(period) 1=П(lambda0) 2=Л(alpha0)
@property (nonatomic, assign) BOOL draggingOuter;
@property (nonatomic, assign) double lastDragAngle;
@property (nonatomic, assign) double accumulatedDragAngle;
@property (nonatomic, assign) double dragStartFraction;

// Redraw throttle
@property (nonatomic, assign) double lastDisplayLon;
@property (nonatomic, assign) double lastDisplayLat;
@property (nonatomic, assign) BOOL lastLandingMode;
@property (nonatomic, assign) NSInteger lastOrbitNumber;
@property (nonatomic, copy) NSString *lastConfigSignature;
@end

// Display-only configuration options do not necessarily move any angle, so
// the redraw throttle also needs a configuration fingerprint. Without it,
// toggling the graticule, map style or shading left the faceplate unchanged.
static NSString *OMDisplayConfigSignature(OMGlobusConfiguration *cfg) {
    return [NSString stringWithFormat:@"%ld|%d|%d|%d|%d|%ld|%.4f|%.4f|%.4f|%.4f|%.4f|%.4f",
            (long)cfg.mapStyle, cfg.showGraticule, cfg.dayNightShading,
            cfg.solenoidStepping, cfg.match3DGlobusView, (long)cfg.terminatorMode,
            cfg.inclinationDeg, cfg.nominalPeriodMinutes, cfg.periodCorrectionMinutes,
            cfg.lambda0Deg, cfg.alpha0Deg, cfg.landingAngleDeg];
}

@implementation OMGlobusInstrumentView

- (instancetype)initWithEngine:(OMSimulationEngine *)engine {
    self = [super initWithFrame:NSMakeRect(0, 0, 1080, 720)];
    if (self) {
        _engine = engine;
        _knobSelection = 0;
        _globeSize = 680;
        _globeZoomScale = 1.0;
        _globeCenterOffset = NSZeroPoint;
        // The 3D inset is a child of this view. Clip it so it cannot leak over
        // the neighbouring Earth tab when the window is resized.
        self.wantsLayer = YES;
        self.layer.masksToBounds = YES;
        [self setAccessibilityElement:YES];
        [self setAccessibilityIdentifier:@"globus2DInstrument"];
        [self setAccessibilityLabel:OMLoc(@"instrument.accessibility")];
        [self setAccessibilityRole:NSAccessibilityGroupRole];

        // The 2D instrument keeps the standard AppKit control; the Earth 3D
        // tab uses a high-contrast Reset view styled like its camera tabs. The
        // window controller tells us how much top-right space the inset/aside
        // occupy.
        _resetViewButton = [NSButton buttonWithTitle:OMLoc(@"instrument.resetZoom")
                                              target:self
                                              action:@selector(resetGlobeZoom:)];
        _resetViewButton.bezelStyle = NSBezelStyleRounded;
        [_resetViewButton setAccessibilityIdentifier:@"instrumentResetView"];
        [_resetViewButton setAccessibilityLabel:OMLoc(@"instrument.resetZoom")];
        _resetViewButton.toolTip = OMLoc(@"instrument.resetZoom.tooltip");
        [self addSubview:_resetViewButton];

        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(engineDidUpdateNote:)
                                                     name:OMEngineDidUpdateNotification
                                                   object:engine];
    }
    return self;
}

// Throttled redraw: only invalidate when the displayed angles actually move.
- (void)engineDidUpdateNote:(NSNotification *)note {
    (void)note;
    OMGlobusModel *gm = self.engine.globusModel;
    NSString *configSignature = OMDisplayConfigSignature(gm.configuration);
    BOOL configChanged = ![_lastConfigSignature isEqualToString:configSignature];
    BOOL changed = configChanged
                || fabs(gm.frameAngleDeg - _cachedAlpha) > 0.02
                || fabs(gm.sunLatitudeDeg - _cachedSunLat) > 0.02
                || fabs(gm.sunLongitudeDeg - _cachedSunLon) > 0.02
                || fabs(gm.displayLongitudeDeg - _lastDisplayLon) > 0.05
                || fabs(gm.displayLatitudeDeg - _lastDisplayLat) > 0.05
                || gm.landingMode != _lastLandingMode
                || gm.orbitNumber != _lastOrbitNumber;
    if (changed) {
        _lastConfigSignature = configSignature;
        _lastDisplayLon = gm.displayLongitudeDeg;
        _lastDisplayLat = gm.displayLatitudeDeg;
        _lastLandingMode = gm.landingMode;
        _lastOrbitNumber = gm.orbitNumber;
        self.needsDisplay = YES;
    }
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    if (_texBuf) free(_texBuf);
    if (_globeBuf) free(_globeBuf);
    if (_globeCtx) CGContextRelease(_globeCtx);
    if (_globeImage) CGImageRelease(_globeImage);
}

- (void)applyLocalization {
    [self setAccessibilityLabel:OMLoc(@"instrument.accessibility")];
    _resetViewButton.title = OMLoc(@"instrument.resetZoom");
    [_resetViewButton setAccessibilityLabel:OMLoc(@"instrument.resetZoom")];
    _resetViewButton.toolTip = OMLoc(@"instrument.resetZoom.tooltip");
    self.needsLayout = YES;
    self.needsDisplay = YES;
}

- (BOOL)isFlipped { return NO; }
- (BOOL)isOpaque { return YES; }
- (BOOL)acceptsFirstResponder { return YES; }

#pragma mark - Layout

- (CGFloat)unit:(NSRect)bounds {
    return MIN(bounds.size.width / 1080.0, bounds.size.height / 720.0);
}

- (void)layout {
    [super layout];
    NSRect bounds = self.bounds;
    if (NSIsEmptyRect(bounds)) return;

    NSSize buttonSize = [_resetViewButton fittingSize];
    buttonSize.width = MAX(buttonSize.width, OMInstrumentOverlayButtonMinWidth);
    buttonSize.height = MAX(buttonSize.height, OMInstrumentOverlayButtonMinHeight);
    CGFloat x = NSMaxX(bounds) - OMInstrumentOverlayInset - _topRightOverlayInset - buttonSize.width;
    x = MAX(NSMinX(bounds) + OMInstrumentOverlayInset, x);
    CGFloat y = NSMaxY(bounds) - OMInstrumentOverlayInset - buttonSize.height;
    _resetViewButton.frame = NSMakeRect(x, y, buttonSize.width, buttonSize.height);
}

- (void)setTopRightOverlayInset:(CGFloat)inset {
    _topRightOverlayInset = MAX(0.0, inset);
    self.needsLayout = YES;
}

- (NSPoint)baseGlobeCenterForBounds:(NSRect)bounds {
    return NSMakePoint(bounds.size.width * 0.555, bounds.size.height * 0.545);
}

- (NSPoint)globeCenterForBounds:(NSRect)bounds {
    NSPoint base = [self baseGlobeCenterForBounds:bounds];
    return NSMakePoint(base.x + _globeCenterOffset.x, base.y + _globeCenterOffset.y);
}

- (CGFloat)baseGlobeRadiusForBounds:(NSRect)bounds {
    return MIN(bounds.size.width * 0.345, bounds.size.height * 0.365);
}

- (CGFloat)globeRadiusForBounds:(NSRect)bounds {
    return [self baseGlobeRadiusForBounds:bounds] * _globeZoomScale;
}

- (NSRect)longitudeCounterRect:(NSRect)bounds {
    CGFloat u = [self unit:bounds];
    return NSMakeRect(28 * u, bounds.size.height - 118 * u, 254 * u, 58 * u);
}

- (NSRect)latitudeCounterRect:(NSRect)bounds {
    CGFloat u = [self unit:bounds];
    return NSMakeRect(28 * u, bounds.size.height - 190 * u, 254 * u, 58 * u);
}

- (NSRect)knobRect:(NSRect)bounds {
    CGFloat u = [self unit:bounds];
    return NSMakeRect(OMKnobDesignX * u, OMKnobDesignY * u,
                      OMKnobDesignDiameter * u, OMKnobDesignDiameter * u);
}

- (NSRect)correctionReadoutRectForBounds:(NSRect)bounds {
    CGFloat u = [self unit:bounds];
    NSRect knob = [self knobRect:bounds];
    return NSMakeRect(NSMidX(knob) - OMKnobReadoutWidth * u / 2.0,
                      OMKnobReadoutY * u,
                      OMKnobReadoutWidth * u,
                      OMKnobReadoutHeight * u);
}

- (NSRect)correctionKnobFrame {
    return [self knobRect:self.bounds];
}

// Union of the knob, ticks, labels and readout, used by layout tests.
- (NSRect)correctionDialBoundingFrame {
    NSRect bounds = self.bounds;
    CGFloat u = [self unit:bounds];
    NSRect knob = [self knobRect:bounds];
    return NSMakeRect(NSMinX(knob) - 52.0 * u,
                      OMKnobReadoutY * u,
                      NSWidth(knob) + 104.0 * u,
                      NSMaxY(knob) + 28.0 * u - OMKnobReadoutY * u);
}

- (NSRect)orbitCounterRect:(NSRect)bounds {
    CGFloat u = [self unit:bounds];
    return NSMakeRect(bounds.size.width - 324 * u, 58 * u, 300 * u, 112 * u);
}

#pragma mark - Drawing

- (void)drawRect:(NSRect)dirtyRect {
    (void)dirtyRect;
    [self ensureTextures];
    [self rebuildGlobeIfNeeded];

    NSRect bounds = self.bounds;
    [self drawFaceplateInRect:bounds];
    [self drawGlobeInRect:bounds];
    [self drawCountersInRect:bounds];
    [self drawKnobsInRect:bounds];
    [self drawScrewsInRect:bounds];
}

#pragma mark Faceplate

// Deterministic pseudo-random generator so the brushed texture is stable
// between frames (no shimmering).
static uint32_t OMSeed = 0x9E3779B9u;
static inline double OMRand01(void) {
    OMSeed ^= OMSeed << 13;
    OMSeed ^= OMSeed >> 17;
    OMSeed ^= OMSeed << 5;
    return (double)(OMSeed & 0xFFFFFF) / (double)0x1000000;
}

- (void)drawFaceplateInRect:(NSRect)bounds {
    CGFloat u = [self unit:bounds];

    // Drop shadow around the whole instrument
    NSShadow *outer = [[NSShadow alloc] init];
    outer.shadowColor = [NSColor colorWithWhite:0 alpha:0.55];
    outer.shadowBlurRadius = 24 * u;
    outer.shadowOffset = NSMakeSize(0, -6 * u);
    [outer set];

    NSBezierPath *plate = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(bounds, 6 * u, 6 * u)
                                                          xRadius:22 * u
                                                          yRadius:22 * u];
    NSGradient *plateGrad = [[NSGradient alloc] initWithColorsAndLocations:
                             [NSColor colorWithCalibratedRed:0.24 green:0.25 blue:0.26 alpha:1], 0.0,
                             [NSColor colorWithCalibratedRed:0.16 green:0.17 blue:0.18 alpha:1], 0.45,
                             [NSColor colorWithCalibratedRed:0.11 green:0.115 blue:0.12 alpha:1], 1.0, nil];
    [plateGrad drawInBezierPath:plate angle:90];
    [NSGraphicsContext saveGraphicsState];
    NSShadow *none = [[NSShadow alloc] init];
    none.shadowBlurRadius = 0;
    [none set];

    // Brushed metal: fine horizontal strokes + speckle.
    [plate addClip];
    OMSeed = 0x9E3779B9u;
    for (NSInteger i = 0; i < 260; i++) {
        CGFloat y = NSMinY(bounds) + OMRand01() * NSHeight(bounds);
        CGFloat alpha = 0.012 + OMRand01() * 0.022;
        [[NSColor colorWithWhite:(OMRand01() > 0.5 ? 1.0 : 0.0) alpha:alpha] setStroke];
        NSBezierPath *line = [NSBezierPath bezierPath];
        [line moveToPoint:NSMakePoint(NSMinX(bounds), y)];
        [line lineToPoint:NSMakePoint(NSMaxX(bounds), y + (OMRand01() - 0.5) * 3)];
        [line setLineWidth:0.6];
        [line stroke];
    }
    for (NSInteger i = 0; i < 900; i++) {
        CGFloat x = NSMinX(bounds) + OMRand01() * NSWidth(bounds);
        CGFloat y = NSMinY(bounds) + OMRand01() * NSHeight(bounds);
        [[NSColor colorWithWhite:(OMRand01() > 0.5 ? 1.0 : 0.0) alpha:0.02 + OMRand01() * 0.03] setFill];
        NSRectFill(NSMakeRect(x, y, 1.2, 1.2));
    }

    // Panel seam (recessed inner border)
    NSRect seamRect = NSInsetRect(bounds, 22 * u, 22 * u);
    NSBezierPath *seam = [NSBezierPath bezierPathWithRoundedRect:seamRect xRadius:12 * u yRadius:12 * u];
    [[NSColor colorWithWhite:0.05 alpha:0.65] setStroke];
    [seam setLineWidth:1.5 * u];
    [seam stroke];
    NSRect seamHiRect = NSInsetRect(seamRect, 2 * u, 2 * u);
    NSBezierPath *seamHi = [NSBezierPath bezierPathWithRoundedRect:seamHiRect xRadius:11 * u yRadius:11 * u];
    [[NSColor colorWithWhite:0.55 alpha:0.12] setStroke];
    [seamHi setLineWidth:1.0 * u];
    [seamHi stroke];

    // Vignette
    NSGradient *vignette = [[NSGradient alloc] initWithColorsAndLocations:
                            [NSColor colorWithWhite:0 alpha:0.0], 0.55,
                            [NSColor colorWithWhite:0 alpha:0.28], 1.0, nil];
    [vignette drawInBezierPath:plate relativeCenterPosition:NSZeroPoint];

    [NSGraphicsContext restoreGraphicsState];

    // Bevel: light on top, dark below
    NSBezierPath *topEdge = [NSBezierPath bezierPath];
    [topEdge moveToPoint:NSMakePoint(NSMinX(plate.bounds) + 18 * u, NSMaxY(plate.bounds) - 3 * u)];
    [topEdge lineToPoint:NSMakePoint(NSMaxX(plate.bounds) - 18 * u, NSMaxY(plate.bounds) - 3 * u)];
    [[NSColor colorWithWhite:0.8 alpha:0.25] setStroke];
    [topEdge setLineWidth:1.5 * u];
    [topEdge stroke];

    NSBezierPath *outline = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(bounds, 6 * u, 6 * u)
                                                            xRadius:22 * u yRadius:22 * u];
    [[NSColor colorWithWhite:0.03 alpha:1] setStroke];
    [outline setLineWidth:2 * u];
    [outline stroke];
}

#pragma mark - Textures & globe bitmap

- (void)ensureTextures {
    OMGlobusConfiguration *cfg = self.engine.globusModel.configuration;
    NSInteger style = MIN(1, MAX(0, cfg.mapStyle));
    BOOL need = (_texBuf == NULL) || style != _loadedStyle
             || cfg.showGraticule != _loadedGraticule;
    if (!need) return;

    CGImageRef img = [OMMapTextureFactory imageForStyle:style graticule:cfg.showGraticule];
    if (!img) return;
    if (_texBuf) free(_texBuf);
    _texBuf = [OMMapTextureFactory rgbaBufferForImage:img width:&_texW height:&_texH];
    CGImageRelease(img);
    _loadedStyle = style;
    _loadedGraticule = cfg.showGraticule;
    _textureGeneration++;
    self.needsDisplay = YES;
}

- (void)rebuildGlobeIfNeeded {
    OMGlobusModel *gm = self.engine.globusModel;
    OMGlobusConfiguration *cfg = gm.configuration;
    double alpha = gm.frameAngleDeg;
    double sunLat = gm.sunLatitudeDeg, sunLon = gm.sunLongitudeDeg;
    BOOL dayNight = cfg.dayNightShading;
    BOOL landing = gm.landingMode;
    NSString *configSignature = OMDisplayConfigSignature(cfg);
    BOOL configChanged = ![_cachedGlobeConfigSignature isEqualToString:configSignature];
    BOOL need = (_globeBuf == NULL)
             || configChanged
             || _textureGeneration != _cachedTextureGeneration
             || fabs(alpha - _cachedAlpha) > 0.05
             || fabs(sunLat - _cachedSunLat) > 0.05
             || fabs(sunLon - _cachedSunLon) > 0.05
             || dayNight != _cachedDayNight
             || landing != _cachedLanding
             || _globeImage == NULL;
    if (!need) return;

    NSInteger S = _globeSize;
    if (_globeBuf == NULL) {
        _globeBuf = (uint8_t *)malloc(S * S * 4);
        _globeCtx = CGBitmapContextCreate(_globeBuf, S, S, 8, S * 4,
                                          CGColorSpaceCreateDeviceRGB(),
                                          (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    }
    if (!_globeCtx) return;
    uint8_t *px = (uint8_t *)CGBitmapContextGetData(_globeCtx);
    memset(px, 0, S * S * 4);
    if (!_texBuf) return;

    OMVec3 r0 = gm.orientationRow0, r1 = gm.orientationRow1, r2 = gm.orientationRow2;
    OMVec3 sunE = OMDirectionForLatLonDeg(gm.sunLatitudeDeg, gm.sunLongitudeDeg);
    const NSInteger tw = _texW, th = _texH;
    const uint8_t *tex = _texBuf;
    const double R = (double)S / 2.0 - 1.0;
    const double cx = S / 2.0;

    for (NSInteger y = 0; y < S; y++) {
        double dy = ((double)S / 2.0 - (double)y - 0.5) / R;   // device Y (up)
        for (NSInteger x = 0; x < S; x++) {
            double dx = ((double)x - cx + 0.5) / R;            // device X (right)
            double n2 = dx * dx + dy * dy;
            if (n2 > 1.0) continue;
            double dz = sqrt(1.0 - n2);
            // Earth-fixed direction e = M^T * d
            double ex = r0.x * dx + r1.x * dy + r2.x * dz;
            double ey = r0.y * dx + r1.y * dy + r2.y * dz;
            double ez = r0.z * dx + r1.z * dy + r2.z * dz;
            // Equirectangular lookup, bilinear. v=0 is the north pole (top
            // texture row), exactly like the SceneKit globe. The legacy
            // orientation remains available for comparison.
            double u = 0.5, v = 0.5;
            OMEquirectangularUVForDirection(OMVec3Make(ex, ey, ez), &u, &v);
            if (!cfg.match3DGlobusView) v = 1.0 - v;
            u *= (double)(tw - 1);
            v *= (double)(th - 1);
            if (u < 0) u = 0; if (u > tw - 1) u = tw - 1;
            if (v < 0) v = 0; if (v > th - 1) v = th - 1;
            NSInteger u0 = (NSInteger)u, v0 = (NSInteger)v;
            NSInteger u1 = u0 + 1 < tw ? u0 + 1 : tw - 1;
            NSInteger v1 = v0 + 1 < th ? v0 + 1 : th - 1;
            double fu = u - u0, fv = v - v0;
            const uint8_t *t00 = tex + (v0 * tw + u0) * 4;
            const uint8_t *t01 = tex + (v0 * tw + u1) * 4;
            const uint8_t *t10 = tex + (v1 * tw + u0) * 4;
            const uint8_t *t11 = tex + (v1 * tw + u1) * 4;
            double fr = (t00[0] * (1 - fu) + t01[0] * fu) * (1 - fv)
                      + (t10[0] * (1 - fu) + t11[0] * fu) * fv;
            double fg = (t00[1] * (1 - fu) + t01[1] * fu) * (1 - fv)
                      + (t10[1] * (1 - fu) + t11[1] * fu) * fv;
            double fb = (t00[2] * (1 - fu) + t01[2] * fu) * (1 - fv)
                      + (t10[2] * (1 - fu) + t11[2] * fu) * fv;

            // Day/night shading (soft terminator, warm night side)
            if (dayNight) {
                double d = ex * sunE.x + ey * sunE.y + ez * sunE.z;
                double sh = OMSmoothStep(-0.14, 0.12, d);
                double night = 1.0 - sh;
                double dayGain = 0.18 + 0.98 * sh;
                fr = fr * dayGain + night * 7.0;
                fg = fg * dayGain + night * 10.0;
                fb = fb * dayGain + night * 18.0;
            }

            // Limb darkening + atmospheric rim
            double limb = 0.72 + 0.28 * dz;
            fr *= limb; fg *= limb; fb *= limb;
            double rim = OMSmoothStep(0.78, 1.0, n2);
            if (rim > 0) {
                fr = fr * (1 - 0.55 * rim) + 36 * rim;
                fg = fg * (1 - 0.55 * rim) + 78 * rim;
                fb = fb * (1 - 0.55 * rim) + 150 * rim;
            }

            uint8_t *p = px + (y * S + x) * 4;
            p[0] = fr > 255 ? 255 : (uint8_t)fr;
            p[1] = fg > 255 ? 255 : (uint8_t)fg;
            p[2] = fb > 255 ? 255 : (uint8_t)fb;
            p[3] = 255;
        }
    }

    if (_globeImage) CGImageRelease(_globeImage);
    _globeImage = CGBitmapContextCreateImage(_globeCtx);
    _cachedAlpha = alpha;
    _cachedSunLat = gm.sunLatitudeDeg;
    _cachedSunLon = gm.sunLongitudeDeg;
    _cachedDayNight = dayNight;
    _cachedLanding = landing;
    _cachedTextureGeneration = _textureGeneration;
    _cachedGlobeConfigSignature = configSignature;
    _globeImageGeneration++;
}

#pragma mark Globe

- (void)drawGlobeInRect:(NSRect)bounds {
    OMGlobusModel *gm = self.engine.globusModel;
    CGFloat u = [self unit:bounds];
    CGFloat R = [self globeRadiusForBounds:bounds];
    NSPoint c = [self globeCenterForBounds:bounds];

    // --- Cast shadow under the globe ---
    NSGraphicsContext *gctx = [NSGraphicsContext currentContext];
    [gctx saveGraphicsState];
    NSShadow *shadow = [[NSShadow alloc] init];
    shadow.shadowColor = [NSColor colorWithWhite:0 alpha:0.55];
    shadow.shadowBlurRadius = 26 * u;
    shadow.shadowOffset = NSMakeSize(0, -14 * u);
    [shadow set];
    [[NSColor colorWithWhite:0.05 alpha:1] setFill];
    NSBezierPath *shadowPath = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(c.x - R, c.y - R, R * 2, R * 2)];
    [shadowPath fill];
    [gctx restoreGraphicsState];

    // --- Bezel with engraved scale ---
    CGFloat bezelR = R + 15 * u;
    NSBezierPath *bezel = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(c.x - bezelR, c.y - bezelR, bezelR * 2, bezelR * 2)];
    NSGradient *bezelGrad = [[NSGradient alloc] initWithColorsAndLocations:
                             [NSColor colorWithCalibratedWhite:0.58 alpha:1], 0.0,
                             [NSColor colorWithCalibratedWhite:0.30 alpha:1], 0.18,
                             [NSColor colorWithCalibratedWhite:0.10 alpha:1], 0.55,
                             [NSColor colorWithCalibratedWhite:0.36 alpha:1], 0.92,
                             [NSColor colorWithCalibratedWhite:0.55 alpha:1], 1.0, nil];
    [bezelGrad drawInBezierPath:bezel angle:125];
    [[NSColor colorWithWhite:0.03 alpha:1] setStroke];
    [bezel setLineWidth:1.5 * u];
    [bezel stroke];

    // 72 engraved tick marks around the bezel
    for (NSInteger i = 0; i < 72; i++) {
        double a = i * M_PI / 36.0;
        BOOL major = (i % 6 == 0);
        CGFloat r0 = bezelR - (major ? 9 * u : 5 * u);
        CGFloat r1 = bezelR - 1.5 * u;
        NSBezierPath *tick = [NSBezierPath bezierPath];
        [tick moveToPoint:NSMakePoint(c.x + cos(a) * r0, c.y + sin(a) * r0)];
        [tick lineToPoint:NSMakePoint(c.x + cos(a) * r1, c.y + sin(a) * r1)];
        [tick setLineWidth:(major ? 1.6 : 0.9) * u];
        [[NSColor colorWithWhite:(major ? 0.12 : 0.22) alpha:0.9] setStroke];
        [tick stroke];
    }

    // Inner dark ring
    CGFloat innerR = R + 3 * u;
    NSBezierPath *inner = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(c.x - innerR, c.y - innerR, innerR * 2, innerR * 2)];
    [[NSColor colorWithWhite:0.04 alpha:1] setFill];
    [inner fill];

    // --- Globe sphere ---
    NSRect dst = NSMakeRect(c.x - R, c.y - R, R * 2, R * 2);
    if (_globeImage) {
        CGContextRef ctx = [NSGraphicsContext currentContext].CGContext;
        CGContextSaveGState(ctx);
        NSBezierPath *clip = [NSBezierPath bezierPathWithOvalInRect:dst];
        [clip addClip];
        CGContextSetInterpolationQuality(ctx, kCGInterpolationHigh);
        CGContextDrawImage(ctx, CGRectMake(dst.origin.x, dst.origin.y, dst.size.width, dst.size.height), _globeImage);
        CGContextRestoreGState(ctx);
    } else {
        [[NSColor darkGrayColor] setFill];
        NSBezierPath *fallback = [NSBezierPath bezierPathWithOvalInRect:dst];
        [fallback fill];
    }

    // --- Ground-track overlay (glowing green printed line) ---
    // The 2D instrument draws the very same route samples the 3D views use.
    NSArray<NSValue *> *samples = nil;
    OMRouteTrack *route = self.engine.routeTrack;
    if (route) {
        samples = [route pointsFromMET:route.startMET toMET:route.endMET stepSeconds:30.0];
    } else if (!gm.configuration.match3DGlobusView) {
        // Matched mode mirrors the 3D inset, which shows no route when a
        // mission has no measured track. Legacy mode keeps the instrument's
        // own circular-track fit for custom orbital elements.
        OMCircularTrack *track = [[OMCircularTrack alloc]
                                  initWithInclinationDeg:gm.configuration.inclinationDeg
                                          periodMinutes:gm.configuration.effectivePeriodMinutes
                                             lambda0Deg:gm.configuration.lambda0Deg
                                     alpha0DegAtEpoch:gm.configuration.alpha0Deg
                                epochIntervalSince1970:gm.configuration.trackEpochIntervalSince1970];
        double now = self.engine.clock.timeIntervalSince1970;
        double T = [track periodSeconds];
        NSMutableArray<NSValue *> *circular = [NSMutableArray array];
        for (double d = -130.0; d <= 130.0; d += 1.5) {
            OMRoutePoint p;
            p.metSeconds = now + d / 360.0 * T;
            [track subpointForTime:p.metSeconds
                       latitudeDeg:&p.latitudeDeg
                       longitudeDeg:&p.longitudeDeg
                     alongOrbitDeg:NULL orbitNumber:NULL];
            p.unwrappedLongitudeDeg = p.longitudeDeg;
            p.altitudeKm = 0.0;
            [circular addObject:[NSValue valueWithBytes:&p objCType:@encode(OMRoutePoint)]];
        }
        samples = circular;
    }

    OMVec3 M0 = gm.orientationRow0, M1 = gm.orientationRow1, M2 = gm.orientationRow2;
    NSBezierPath *path = [NSBezierPath bezierPath];
    BOOL first = YES;
    NSUInteger overlayPoints = 0;
    for (NSValue *v in samples) {
        OMRoutePoint p;
        [v getValue:&p];
        OMVec3 e = OMDirectionForLatLonDeg(p.latitudeDeg, p.longitudeDeg);
        double ddx = M0.x * e.x + M0.y * e.y + M0.z * e.z;
        double ddy = M1.x * e.x + M1.y * e.y + M1.z * e.z;
        double ddz = M2.x * e.x + M2.y * e.y + M2.z * e.z;
        if (ddz < 0.02) { first = YES; continue; }
        NSPoint pt = NSMakePoint(c.x + ddx * R, c.y + ddy * R);
        if (first) { [path moveToPoint:pt]; first = NO; }
        else [path lineToPoint:pt];
        overlayPoints++;
    }
    _routeOverlaySampleCount = samples.count;
    _routeOverlayPointCount = overlayPoints;
    _routeOverlayBounds = overlayPoints > 0 ? path.bounds : NSZeroRect;
    [path setLineWidth:5.0 * u];
    [[NSColor colorWithCalibratedRed:0.2 green:1.0 blue:0.4 alpha:0.20] setStroke];
    [path stroke];
    [path setLineWidth:1.8 * u];
    [[NSColor colorWithCalibratedRed:0.2 green:1.0 blue:0.4 alpha:0.95] setStroke];
    [path stroke];

    // --- Glass dome: rim, highlight, reflection streak ---
    NSRect domeRect = NSMakeRect(c.x - R, c.y - R, R * 2, R * 2);
    NSBezierPath *domeClip = [NSBezierPath bezierPathWithOvalInRect:domeRect];
    [gctx saveGraphicsState];
    [domeClip addClip];

    // Upper-left key reflection
    NSGradient *domeHi = [[NSGradient alloc] initWithColorsAndLocations:
                          [NSColor colorWithWhite:1.0 alpha:0.26], 0.0,
                          [NSColor colorWithWhite:1.0 alpha:0.06], 0.55,
                          [NSColor colorWithWhite:1.0 alpha:0.0], 1.0, nil];
    NSRect hiRect = NSMakeRect(c.x - R * 0.98, c.y - R * 0.05, R * 1.45, R * 1.45);
    [domeHi drawInBezierPath:[NSBezierPath bezierPathWithOvalInRect:hiRect] relativeCenterPosition:NSZeroPoint];

    // Diagonal window reflection band
    NSBezierPath *band = [NSBezierPath bezierPath];
    [band moveToPoint:NSMakePoint(c.x - R * 0.95, c.y - R * 0.15)];
    [band lineToPoint:NSMakePoint(c.x - R * 0.55, c.y - R * 0.95)];
    [band lineToPoint:NSMakePoint(c.x - R * 0.15, c.y - R * 0.95)];
    [band lineToPoint:NSMakePoint(c.x - R * 0.62, c.y - R * 0.15)];
    [band closePath];
    [[NSColor colorWithWhite:1.0 alpha:0.055] setFill];
    [band fill];

    // Bottom bounce light
    NSGradient *bounce = [[NSGradient alloc] initWithColorsAndLocations:
                          [NSColor colorWithCalibratedRed:0.55 green:0.7 blue:1.0 alpha:0.0], 0.0,
                          [NSColor colorWithCalibratedRed:0.55 green:0.7 blue:1.0 alpha:0.10], 1.0, nil];
    [bounce drawInBezierPath:[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(c.x - R * 0.8, c.y - R * 1.05, R * 1.6, R * 0.6)]
         relativeCenterPosition:NSMakePoint(0, -1)];
    [gctx restoreGraphicsState];

    // Dome outline (thin glass edge, brighter on top)
    NSBezierPath *domeEdge = [NSBezierPath bezierPathWithOvalInRect:NSInsetRect(domeRect, 0.5, 0.5)];
    [[NSColor colorWithWhite:0.85 alpha:0.22] setStroke];
    [domeEdge setLineWidth:1.2 * u];
    [domeEdge stroke];

    // --- Fixed crosshair ---
    NSGraphicsContext *xctx = [NSGraphicsContext currentContext];
    [xctx saveGraphicsState];
    NSShadow *xshadow = [[NSShadow alloc] init];
    xshadow.shadowColor = [NSColor colorWithWhite:0 alpha:0.7];
    xshadow.shadowBlurRadius = 3 * u;
    xshadow.shadowOffset = NSMakeSize(0, -1 * u);
    [xshadow set];
    NSBezierPath *cross = [NSBezierPath bezierPath];
    CGFloat arm = R * 0.14;
    [cross moveToPoint:NSMakePoint(c.x - arm, c.y)];
    [cross lineToPoint:NSMakePoint(c.x + arm, c.y)];
    [cross moveToPoint:NSMakePoint(c.x, c.y - arm)];
    [cross lineToPoint:NSMakePoint(c.x, c.y + arm)];
    [cross setLineWidth:2.0 * u];
    [[NSColor colorWithCalibratedRed:0.96 green:0.16 blue:0.1 alpha:0.95] setStroke];
    [cross stroke];
    [xctx restoreGraphicsState];

    // Crosshair end ticks
    for (NSInteger i = 0; i < 4; i++) {
        double a = i * M_PI / 2.0;
        NSPoint p0 = NSMakePoint(c.x + cos(a) * (arm + 2 * u), c.y + sin(a) * (arm + 2 * u));
        NSPoint p1 = NSMakePoint(c.x + cos(a) * (arm + 8 * u), c.y + sin(a) * (arm + 8 * u));
        NSBezierPath *t = [NSBezierPath bezierPath];
        [t moveToPoint:p0]; [t lineToPoint:p1];
        [t setLineWidth:2.0 * u];
        [[NSColor colorWithCalibratedRed:0.96 green:0.16 blue:0.1 alpha:0.9] setStroke];
        [t stroke];
    }
    [[NSColor colorWithCalibratedRed:1.0 green:0.25 blue:0.18 alpha:1] setFill];
    NSRectFill(NSMakeRect(c.x - 2 * u, c.y - 2 * u, 4 * u, 4 * u));
}

#pragma mark - Counters

- (void)drawCountersInRect:(NSRect)bounds {
    OMGlobusModel *gm = self.engine.globusModel;
    CGFloat u = [self unit:bounds];

    [self drawCounter:[self longitudeCounterRect:bounds]
                label:OMLoc(@"instrument.longitude")
                value:fabs(gm.longitudeDialDeg)
              suffix:(gm.longitudeDialDeg >= 0 ? @"E" : @"W")
                 unit:u];
    [self drawCounter:[self latitudeCounterRect:bounds]
                label:OMLoc(@"instrument.latitude")
                value:fabs(gm.latitudeDialDeg)
              suffix:(gm.latitudeDialDeg >= 0 ? @"N" : @"S")
                 unit:u];
    [self drawOrbitCounterInRect:bounds];
}

- (void)drawCounter:(NSRect)rect label:(NSString *)label value:(double)value suffix:(NSString *)suffix unit:(CGFloat)u {
    // Label above the window
    NSDictionary *labAttrs = @{NSFontAttributeName: [NSFont systemFontOfSize:10.5 * u weight:NSFontWeightSemibold],
                               NSForegroundColorAttributeName: [NSColor colorWithWhite:0.78 alpha:0.85],
                               NSKernAttributeName: @(1.4 * u)};
    [label drawAtPoint:NSMakePoint(rect.origin.x + 4 * u, NSMaxY(rect) + 6 * u) withAttributes:labAttrs];

    // Window body
    NSBezierPath *body = [NSBezierPath bezierPathWithRoundedRect:rect xRadius:5 * u yRadius:5 * u];
    NSGradient *g = [[NSGradient alloc] initWithColorsAndLocations:
                     [NSColor colorWithWhite:0.03 alpha:1], 0.0,
                     [NSColor colorWithWhite:0.09 alpha:1], 0.12,
                     [NSColor colorWithWhite:0.04 alpha:1], 1.0, nil];
    [g drawInBezierPath:body angle:90];
    [[NSColor colorWithWhite:0.45 alpha:0.8] setStroke];
    [body setLineWidth:1.2 * u];
    [body stroke];
    // Inner shadow line
    NSBezierPath *inner = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(rect, 2 * u, 2 * u) xRadius:4 * u yRadius:4 * u];
    [[NSColor colorWithWhite:0 alpha:0.55] setStroke];
    [inner setLineWidth:1 * u];
    [inner stroke];

    // Digit string split into characters so each sits in its own cell.
    NSString *digits = [NSString stringWithFormat:@"%06.1f", value];
    NSMutableString *clean = [NSMutableString string];
    for (NSUInteger i = 0; i < digits.length; i++) {
        unichar ch = [digits characterAtIndex:i];
        if (ch == '.') [clean appendString:@"·"];
        else [clean appendString:[NSString stringWithCharacters:&ch length:1]];
    }
    [clean appendFormat:@" %@", suffix];

    CGFloat cellW = 23 * u;
    CGFloat cellH = 38 * u;
    CGFloat totalW = clean.length * cellW;
    CGFloat x0 = NSMidX(rect) - totalW / 2.0;
    CGFloat y0 = NSMidY(rect) - cellH / 2.0;

    for (NSUInteger i = 0; i < clean.length; i++) {
        NSString *ch = [clean substringWithRange:NSMakeRange(i, 1)];
        NSRect cell = NSMakeRect(x0 + i * cellW, y0, cellW, cellH);
        // Wheel shading
        NSGradient *wheel = [[NSGradient alloc] initWithColorsAndLocations:
                             [NSColor colorWithWhite:0.16 alpha:0.6], 0.0,
                             [NSColor colorWithWhite:0.05 alpha:0.0], 0.5,
                             [NSColor colorWithWhite:0.13 alpha:0.5], 1.0, nil];
        [wheel drawInRect:cell angle:90];
        if (i > 0) {
            NSBezierPath *sep = [NSBezierPath bezierPath];
            [sep moveToPoint:NSMakePoint(cell.origin.x, cell.origin.y + 3 * u)];
            [sep lineToPoint:NSMakePoint(cell.origin.x, NSMaxY(cell) - 3 * u)];
            [sep setLineWidth:0.6 * u];
            [[NSColor colorWithWhite:0.0 alpha:0.5] setStroke];
            [sep stroke];
        }
        BOOL isSuffix = (i >= clean.length - 1) && ![ch isEqualToString:@"·"];
        NSDictionary *attrs = @{
            NSFontAttributeName: [NSFont monospacedDigitSystemFontOfSize:25 * u weight:NSFontWeightMedium],
            NSForegroundColorAttributeName: isSuffix
                ? [NSColor colorWithCalibratedRed:0.95 green:0.7 blue:0.25 alpha:1]
                : [NSColor colorWithWhite:0.95 alpha:0.96],
        };
        NSSize sz = [ch sizeWithAttributes:attrs];
        [ch drawAtPoint:NSMakePoint(NSMidX(cell) - sz.width / 2.0, NSMidY(cell) - sz.height / 2.0 + 1 * u)
          withAttributes:attrs];
    }

    // Glass reflection over the window
    NSBezierPath *gloss = [NSBezierPath bezierPathWithRect:NSMakeRect(rect.origin.x + 2 * u,
                                                                      NSMidY(rect) + 4 * u,
                                                                      rect.size.width - 4 * u,
                                                                      rect.size.height / 2.0 - 4 * u)];
    [[NSColor colorWithWhite:1.0 alpha:0.045] setFill];
    [gloss fill];
}

- (void)drawOrbitCounterInRect:(NSRect)bounds {
    OMGlobusModel *gm = self.engine.globusModel;
    CGFloat u = [self unit:bounds];
    NSRect rect = [self orbitCounterRect:bounds];
    NSRect window = NSMakeRect(rect.origin.x, rect.origin.y, rect.size.width, 88 * u);

    NSDictionary *labAttrs = @{NSFontAttributeName: [NSFont systemFontOfSize:12.5 * u weight:NSFontWeightSemibold],
                               NSForegroundColorAttributeName: [NSColor colorWithWhite:0.82 alpha:0.92],
                               NSKernAttributeName: @(1.6 * u)};
    [OMLoc(@"instrument.revolutions") drawAtPoint:NSMakePoint(rect.origin.x + 6 * u, NSMaxY(rect) - 17 * u)
                                       withAttributes:labAttrs];

    // Raised bezel: dark mounting plate, bright top lip, recessed drum well.
    NSBezierPath *plate = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(window, -5 * u, -5 * u)
                                                          xRadius:9 * u yRadius:9 * u];
    [[NSColor colorWithWhite:0.055 alpha:0.9] setFill];
    [plate fill];
    [[NSColor colorWithWhite:0.36 alpha:0.65] setStroke];
    [plate setLineWidth:1.4 * u];
    [plate stroke];

    NSBezierPath *body = [NSBezierPath bezierPathWithRoundedRect:window xRadius:6 * u yRadius:6 * u];
    NSGradient *g = [[NSGradient alloc] initWithColorsAndLocations:
                     [NSColor colorWithWhite:0.02 alpha:1], 0.0,
                     [NSColor colorWithWhite:0.11 alpha:1], 0.14,
                     [NSColor colorWithWhite:0.035 alpha:1], 0.86,
                     [NSColor colorWithWhite:0.015 alpha:1], 1.0, nil];
    [g drawInBezierPath:body angle:90];
    [[NSColor colorWithWhite:0.48 alpha:0.85] setStroke];
    [body setLineWidth:1.2 * u];
    [body stroke];

    NSBezierPath *lip = [NSBezierPath bezierPath];
    [lip moveToPoint:NSMakePoint(NSMinX(window) + 7 * u, NSMaxY(window) - 2 * u)];
    [lip lineToPoint:NSMakePoint(NSMaxX(window) - 7 * u, NSMaxY(window) - 2 * u)];
    [[NSColor colorWithWhite:0.65 alpha:0.35] setStroke];
    [lip setLineWidth:1.0 * u];
    [lip stroke];

    NSString *str = [gm orbitCounterString];

    CGFloat cellW = 72 * u, cellH = 70 * u;
    CGFloat totalW = cellW * 3;
    CGFloat x0 = NSMidX(window) - totalW / 2.0;
    CGFloat y0 = NSMinY(window) + (NSHeight(window) - cellH) / 2.0;

    for (NSInteger i = 0; i < 3; i++) {
        NSRect cell = NSMakeRect(x0 + i * cellW, y0, cellW, cellH);

        NSGradient *wheel = [[NSGradient alloc] initWithColorsAndLocations:
                             [NSColor colorWithWhite:0.20 alpha:0.85], 0.0,
                             [NSColor colorWithWhite:0.055 alpha:0.35], 0.46,
                             [NSColor colorWithWhite:0.16 alpha:0.75], 1.0, nil];
        [wheel drawInRect:cell angle:90];

        // Faint drum seams make the enlarged window read as three wheels.
        for (NSInteger k = 1; k < 4; k++) {
            CGFloat y = NSMinY(cell) + cellH * (CGFloat)k / 4.0;
            NSBezierPath *seam = [NSBezierPath bezierPath];
            [seam moveToPoint:NSMakePoint(NSMinX(cell) + 3 * u, y)];
            [seam lineToPoint:NSMakePoint(NSMaxX(cell) - 3 * u, y)];
            [[NSColor colorWithWhite:0.0 alpha:0.16] setStroke];
            [seam setLineWidth:0.8 * u];
            [seam stroke];
        }

        if (i > 0) {
            NSBezierPath *sep = [NSBezierPath bezierPath];
            [sep moveToPoint:NSMakePoint(cell.origin.x, NSMinY(cell) + 5 * u)];
            [sep lineToPoint:NSMakePoint(cell.origin.x, NSMaxY(cell) - 5 * u)];
            [[NSColor colorWithWhite:0.0 alpha:0.75] setStroke];
            [sep setLineWidth:1.6 * u];
            [sep stroke];
            [[NSColor colorWithWhite:0.55 alpha:0.22] setStroke];
            [sep stroke];
        }

        NSString *ch = [str substringWithRange:NSMakeRange(i, 1)];
        BOOL red = (i == 2);
        NSDictionary *attrs = @{
            NSFontAttributeName: [NSFont monospacedDigitSystemFontOfSize:44 * u weight:NSFontWeightMedium],
            NSForegroundColorAttributeName: red
                ? [NSColor colorWithCalibratedRed:1.0 green:0.24 blue:0.18 alpha:1]
                : [NSColor colorWithWhite:0.97 alpha:0.98],
        };
        NSSize sz = [ch sizeWithAttributes:attrs];
        [ch drawAtPoint:NSMakePoint(NSMidX(cell) - sz.width / 2.0, NSMidY(cell) - sz.height / 2.0 + 2 * u)
          withAttributes:attrs];
    }

    // Red index mark under the fraction wheel.
    NSRect mark = NSMakeRect(x0 + 2 * cellW + cellW * 0.18, NSMinY(window) - 7 * u, cellW * 0.64, 4 * u);
    [[NSColor colorWithCalibratedRed:0.92 green:0.22 blue:0.16 alpha:0.95] setFill];
    NSRectFill(mark);
}

#pragma mark - КОРРЕКЦИЯ knobs

- (NSInteger)selectedCorrectionParameter {
    return _knobSelection;
}

- (double)correctionSelectorAngleRadians {
    return OMKnobSelectorAngles[(NSUInteger)_knobSelection];
}

- (void)selectCorrectionParameter:(NSInteger)index {
    _knobSelection = MIN(2, MAX(0, index));
    self.needsDisplay = YES;
}

- (double)correctionFraction {
    OMGlobusConfiguration *cfg = self.engine.globusModel.configuration;
    double value = 0.0;
    if (_knobSelection == 0) value = (cfg.periodCorrectionMinutes + 5.0) / 10.0;
    else if (_knobSelection == 1) value = (cfg.lambda0Deg + 180.0) / 360.0;
    else value = cfg.alpha0Deg / 360.0;
    return MIN(1.0, MAX(0.0, value));
}

- (double)correctionNeedleFraction {
    return [self correctionFraction];
}

- (void)setCorrectionFraction:(double)fraction {
    double clamped = MIN(1.0, MAX(0.0, fraction));
    // Repeated identical updates rebuilt the circular track on every mouse
    // move and made an already-clamped dial feel sticky.
    if (fabs(clamped - [self correctionFraction]) < 1e-9) return;
    OMGlobusConfiguration *cfg = self.engine.globusModel.configuration;
    if (_knobSelection == 0) cfg.periodCorrectionMinutes = clamped * 10.0 - 5.0;
    else if (_knobSelection == 1) cfg.lambda0Deg = clamped * 360.0 - 180.0;
    else cfg.alpha0Deg = clamped * 360.0;
    [self.engine applyConfiguration];
    [self.engine update];
    self.needsDisplay = YES;
}

- (void)applyCorrectionDialDeltaDegrees:(CGFloat)delta {
    if (delta == 0.0 || isnan(delta)) return;
    [self setCorrectionFraction:[self correctionFraction] + OMDegToRad(delta) / OMKnobArcSweep];
}

- (void)drawKnobsInRect:(NSRect)bounds {
    CGFloat u = [self unit:bounds];
    NSRect outer = [self knobRect:bounds];
    OMGlobusConfiguration *cfg = self.engine.globusModel.configuration;
    NSPoint oc = NSMakePoint(NSMidX(outer), NSMidY(outer));
    CGFloat outerR = outer.size.width / 2.0;

    NSDictionary *labAttrs = @{NSFontAttributeName: [NSFont systemFontOfSize:10.5 * u weight:NSFontWeightSemibold],
                               NSForegroundColorAttributeName: [NSColor colorWithWhite:0.78 alpha:0.85],
                               NSKernAttributeName: @(1.4 * u)};
    OMDrawCenteredString(OMLoc(@"instrument.correction"),
                         NSMakePoint(NSMidX(outer), NSMaxY(outer) + 12 * u), labAttrs);

    // Tick scale along the same lower semicircle used by the drag mapping.
    for (NSInteger i = 0; i <= 20; i++) {
        double a = OMKnobArcStart + OMKnobArcSweep * ((double)i / 20.0);
        BOOL major = (i % 5 == 0);
        CGFloat r0 = outerR + (major ? 10 : 7) * u;
        CGFloat r1 = outerR + (major ? OMKnobTickReach : 12) * u;
        NSBezierPath *tick = [NSBezierPath bezierPath];
        [tick moveToPoint:NSMakePoint(oc.x + cos(a) * r0, oc.y + sin(a) * r0)];
        [tick lineToPoint:NSMakePoint(oc.x + cos(a) * r1, oc.y + sin(a) * r1)];
        [tick setLineWidth:(major ? 1.6 : 0.9) * u];
        [[NSColor colorWithWhite:(major ? 0.85 : 0.55) alpha:0.75] setStroke];
        [tick stroke];
    }
    NSDictionary *scaleAttrs = @{NSFontAttributeName: [NSFont monospacedDigitSystemFontOfSize:8 * u weight:NSFontWeightMedium],
                                 NSForegroundColorAttributeName: [NSColor colorWithWhite:0.7 alpha:0.8]};
    OMDrawCenteredString(@"−5", NSMakePoint(oc.x - outerR - 18 * u, oc.y - 3 * u), scaleAttrs);
    OMDrawCenteredString(@"+5", NSMakePoint(oc.x + outerR + 18 * u, oc.y - 3 * u), scaleAttrs);

    // --- Outer knob: knurled edge ---
    NSBezierPath *ok = [NSBezierPath bezierPathWithOvalInRect:outer];
    NSGradient *og = [[NSGradient alloc] initWithColorsAndLocations:
                      [NSColor colorWithCalibratedWhite:0.62 alpha:1], 0.0,
                      [NSColor colorWithCalibratedWhite:0.34 alpha:1], 0.35,
                      [NSColor colorWithCalibratedWhite:0.16 alpha:1], 0.72,
                      [NSColor colorWithCalibratedWhite:0.38 alpha:1], 1.0, nil];
    [og drawInBezierPath:ok relativeCenterPosition:NSMakePoint(-0.35, 0.35)];

    // Knurling: radial ridges clipped to a ring
    NSGraphicsContext *ctx = [NSGraphicsContext currentContext];
    [ctx saveGraphicsState];
    [ok addClip];
    for (NSInteger i = 0; i < 96; i++) {
        double a = i * 2.0 * M_PI / 96.0;
        CGFloat rr0 = outerR * 0.86;
        CGFloat rr1 = outerR;
        NSBezierPath *ridge = [NSBezierPath bezierPath];
        [ridge moveToPoint:NSMakePoint(oc.x + cos(a) * rr0, oc.y + sin(a) * rr0)];
        [ridge lineToPoint:NSMakePoint(oc.x + cos(a) * rr1, oc.y + sin(a) * rr1)];
        [ridge setLineWidth:1.4 * u];
        [[NSColor colorWithWhite:(i % 2 ? 0.10 : 0.72) alpha:(i % 2 ? 0.4 : 0.16)] setStroke];
        [ridge stroke];
    }
    [ctx restoreGraphicsState];

    [[NSColor colorWithWhite:0.03 alpha:1] setStroke];
    [ok setLineWidth:1.6 * u];
    [ok stroke];

    // --- Inner knob ---
    NSRect innerRect = NSInsetRect(outer, outer.size.width * 0.27, outer.size.height * 0.27);
    NSBezierPath *ik = [NSBezierPath bezierPathWithOvalInRect:innerRect];
    NSGradient *ig = [[NSGradient alloc] initWithColorsAndLocations:
                      [NSColor colorWithCalibratedWhite:0.78 alpha:1], 0.0,
                      [NSColor colorWithCalibratedWhite:0.46 alpha:1], 0.45,
                      [NSColor colorWithCalibratedWhite:0.25 alpha:1], 1.0, nil];
    [ig drawInBezierPath:ik relativeCenterPosition:NSMakePoint(-0.4, 0.45)];
    [[NSColor colorWithWhite:0.03 alpha:1] setStroke];
    [ik setLineWidth:1.4 * u];
    [ik stroke];

    NSPoint ic = NSMakePoint(NSMidX(innerRect), NSMidY(innerRect));
    CGFloat innerR = innerRect.size.width / 2.0;

    // The outer needle follows the selected parameter, not just T. It is a
    // value indicator on the lower semicircle, not a compass: T = 0 sits at
    // the middle of the scale, straight down.
    double outerAngle = OMKnobArcStart + OMKnobArcSweep * [self correctionFraction];
    [self drawPointerFrom:oc radius:outerR - 6 * u angle:outerAngle
                    color:[NSColor colorWithCalibratedRed:1.0 green:0.82 blue:0.25 alpha:1] width:3.0 * u];
    double innerAngle = [self correctionSelectorAngleRadians];
    [self drawPointerFrom:ic radius:innerR - 4 * u angle:innerAngle
                    color:[NSColor colorWithCalibratedRed:0.95 green:0.2 blue:0.15 alpha:1] width:2.6 * u];

    // Center cap
    NSBezierPath *cap = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(ic.x - 5 * u, ic.y - 5 * u, 10 * u, 10 * u)];
    NSGradient *capGrad = [[NSGradient alloc] initWithColorsAndLocations:
                           [NSColor colorWithWhite:0.8 alpha:1], 0.0,
                           [NSColor colorWithWhite:0.25 alpha:1], 1.0, nil];
    [capGrad drawInBezierPath:cap angle:60];
    [[NSColor colorWithWhite:0.05 alpha:1] setStroke];
    [cap setLineWidth:1 * u];
    [cap stroke];

    // Labels С П Л around inner knob, matching the real faceplate: С at the
    // top, П to the left, Л on the lower-left. None of them sits in the
    // lower-semicircle path of the correction needle.
    NSDictionary *sPl = @{NSFontAttributeName: [NSFont systemFontOfSize:11 * u weight:NSFontWeightBold],
                          NSForegroundColorAttributeName: [NSColor colorWithWhite:0.9 alpha:0.95]};
    OMDrawCenteredString(@"С", NSMakePoint(ic.x, ic.y + innerR + 10 * u), sPl);
    OMDrawCenteredString(@"П", NSMakePoint(ic.x - innerR - 12 * u, ic.y), sPl);
    OMDrawCenteredString(@"Л", NSMakePoint(ic.x - innerR - 9 * u, ic.y - innerR - 8 * u), sPl);

    // Outer labels stay above the readout and below the tick scale.
    NSDictionary *outerLab = @{NSFontAttributeName: [NSFont systemFontOfSize:8.5 * u weight:NSFontWeightSemibold],
                               NSForegroundColorAttributeName: [NSColor colorWithWhite:0.72 alpha:0.9]};
    OMDrawCenteredString(OMLoc(@"instrument.less"),
                         NSMakePoint(oc.x - outerR - 30 * u, NSMinY(outer) - 22 * u), outerLab);
    OMDrawCenteredString(OMLoc(@"instrument.more"),
                         NSMakePoint(oc.x + outerR + 30 * u, NSMinY(outer) - 22 * u), outerLab);

    // Engraved readout window
    NSRect readoutRect = [self correctionReadoutRectForBounds:bounds];
    NSBezierPath *rb = [NSBezierPath bezierPathWithRoundedRect:readoutRect xRadius:4 * u yRadius:4 * u];
    [[NSColor colorWithWhite:0.05 alpha:0.9] setFill];
    [rb fill];
    [[NSColor colorWithWhite:0.35 alpha:0.7] setStroke];
    [rb setLineWidth:1 * u];
    [rb stroke];

    NSDictionary *readout = @{NSFontAttributeName: [NSFont monospacedDigitSystemFontOfSize:10.5 * u weight:NSFontWeightMedium],
                              NSForegroundColorAttributeName: [NSColor colorWithCalibratedRed:1.0 green:0.78 blue:0.35 alpha:1]};
    NSString *sel = @[@"T", @"λ", @"α"][_knobSelection];
    NSString *val = @"";
    if (_knobSelection == 0) val = [NSString stringWithFormat:@"%+.2f min", cfg.periodCorrectionMinutes];
    else if (_knobSelection == 1) val = [NSString stringWithFormat:@"%+.1f°", cfg.lambda0Deg];
    else val = [NSString stringWithFormat:@"%+.1f°", cfg.alpha0Deg];
    OMDrawCenteredString([NSString stringWithFormat:@"%@  %@", sel, val],
                         NSMakePoint(NSMidX(readoutRect), NSMidY(readoutRect)), readout);
}

- (void)drawPointerFrom:(NSPoint)c radius:(double)r angle:(double)a color:(NSColor *)color width:(CGFloat)width {
    NSPoint p = NSMakePoint(c.x + cos(a) * r, c.y + sin(a) * r);
    NSGraphicsContext *ctx = [NSGraphicsContext currentContext];
    [ctx saveGraphicsState];
    NSShadow *sh = [[NSShadow alloc] init];
    sh.shadowColor = [NSColor colorWithWhite:0 alpha:0.6];
    sh.shadowBlurRadius = 2;
    sh.shadowOffset = NSMakeSize(0, -1);
    [sh set];
    NSBezierPath *line = [NSBezierPath bezierPath];
    [line moveToPoint:c];
    [line lineToPoint:p];
    [line setLineWidth:width];
    [line setLineCapStyle:NSLineCapStyleRound];
    [color setStroke];
    [line stroke];
    [ctx restoreGraphicsState];
}

#pragma mark - Screws

- (void)drawScrewsInRect:(NSRect)bounds {
    CGFloat u = [self unit:bounds];
    NSArray<NSValue *> *pts = @[
        [NSValue valueWithPoint:NSMakePoint(26 * u, 26 * u)],
        [NSValue valueWithPoint:NSMakePoint(bounds.size.width - 26 * u, 26 * u)],
        [NSValue valueWithPoint:NSMakePoint(26 * u, bounds.size.height - 26 * u)],
        [NSValue valueWithPoint:NSMakePoint(bounds.size.width - 26 * u, bounds.size.height - 26 * u)],
    ];
    for (NSValue *v in pts) {
        NSPoint p = v.pointValue;
        CGFloat r = 7 * u;
        NSBezierPath *s = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(p.x - r, p.y - r, r * 2, r * 2)];
        NSGradient *g = [[NSGradient alloc] initWithColorsAndLocations:
                         [NSColor colorWithWhite:0.62 alpha:1], 0.0,
                         [NSColor colorWithWhite:0.30 alpha:1], 0.55,
                         [NSColor colorWithWhite:0.45 alpha:1], 1.0, nil];
        [g drawInBezierPath:s relativeCenterPosition:NSMakePoint(-0.4, 0.4)];
        [[NSColor colorWithWhite:0.05 alpha:1] setStroke];
        [s setLineWidth:1.2 * u];
        [s stroke];
        NSBezierPath *slot = [NSBezierPath bezierPath];
        [slot moveToPoint:NSMakePoint(p.x - r * 0.7, p.y + r * 0.25)];
        [slot lineToPoint:NSMakePoint(p.x + r * 0.7, p.y - r * 0.25)];
        [slot setLineWidth:1.6 * u];
        [[NSColor colorWithWhite:0.06 alpha:1] setStroke];
        [slot stroke];
    }
}

#pragma mark - Zoom interaction

- (void)scrollWheel:(NSEvent *)event {
    CGFloat delta = event.scrollingDeltaY;
    if (fabs(delta) < 0.01) {
        [super scrollWheel:event];
        return;
    }
    // Mouse wheels report whole lines; trackpads report fine-grained points.
    if (!event.hasPreciseScrollingDeltas) delta *= 12.0;

    NSRect bounds = self.bounds;
    NSPoint pointer = [self convertPoint:event.locationInWindow fromView:nil];
    NSPoint oldCenter = [self globeCenterForBounds:bounds];
    CGFloat oldScale = _globeZoomScale;
    [self applyGlobeZoomScrollDelta:delta];
    if (_globeZoomScale == oldScale) return;

    // Keep the globe point under the pointer stationary, then limit how far
    // the center can drift so the globe never disappears from the faceplate.
    CGFloat ratio = _globeZoomScale / oldScale;
    NSPoint base = [self baseGlobeCenterForBounds:bounds];
    NSPoint offset = NSMakePoint(pointer.x + (oldCenter.x - pointer.x) * ratio - base.x,
                                 pointer.y + (oldCenter.y - pointer.y) * ratio - base.y);
    CGFloat maxOffset = [self baseGlobeRadiusForBounds:bounds] * fabs(_globeZoomScale - 1.0) * 0.75;
    offset.x = MAX(-maxOffset, MIN(maxOffset, offset.x));
    offset.y = MAX(-maxOffset, MIN(maxOffset, offset.y));
    _globeCenterOffset = offset;
    self.needsDisplay = YES;
}

- (void)applyGlobeZoomScrollDelta:(CGFloat)delta {
    if (delta == 0.0 || isnan(delta)) return;
    // Scroll up (positive delta) zooms in. Exponential steps keep mouse-wheel
    // and trackpad zoom equally controllable, matching the Earth 3D scene.
    CGFloat factor = exp(delta * 0.0015);
    _globeZoomScale = MIN(2.5, MAX(0.35, _globeZoomScale * factor));
    self.needsDisplay = YES;
}

- (void)resetGlobeZoom:(nullable id)sender {
    (void)sender;
    _globeZoomScale = 1.0;
    _globeCenterOffset = NSZeroPoint;
    self.needsDisplay = YES;
}

#pragma mark - Interaction

- (void)resetCursorRects {
    [super resetCursorRects];
    NSRect bounds = self.bounds;
    CGFloat u = [self unit:bounds];
    NSRect knob = [self knobRect:bounds];
    NSRect dragArea = NSInsetRect(knob, -24.0 * u, -24.0 * u);
    [self addCursorRect:dragArea cursor:[NSCursor pointingHandCursor]];
}

- (BOOL)beginCorrectionDialDragAtPoint:(NSPoint)p {
    NSRect bounds = self.bounds;
    CGFloat u = [self unit:bounds];
    NSRect outer = [self knobRect:bounds];
    NSRect innerRect = NSInsetRect(outer, outer.size.width * 0.27, outer.size.height * 0.27);
    NSPoint oc = NSMakePoint(NSMidX(outer), NSMidY(outer));
    NSPoint ic = NSMakePoint(NSMidX(innerRect), NSMidY(innerRect));

    double dInner = hypot(p.x - ic.x, p.y - ic.y);
    double dOuter = hypot(p.x - oc.x, p.y - oc.y);
    if (dInner <= innerRect.size.width / 2.0) {
        [self selectCorrectionParameter:(_knobSelection + 1) % 3]; // С / П / Л
        return NO;
    }
    // Include the engraved tick ring: users naturally grab the scale itself,
    // not only the metal knob. The lower arc is the one that moves the value.
    double outerReach = outer.size.width / 2.0 + 24.0 * u;
    if (dOuter <= outerReach && p.y <= oc.y + 8.0 * u) {
        _draggingOuter = YES;
        _lastDragAngle = atan2(p.y - oc.y, p.x - oc.x);
        _accumulatedDragAngle = 0.0;
        _dragStartFraction = [self correctionFraction];
        return YES;
    }
    return NO;
}

- (void)continueCorrectionDialDragToPoint:(NSPoint)p {
    if (!_draggingOuter) return;
    NSRect outer = [self knobRect:self.bounds];
    NSPoint oc = NSMakePoint(NSMidX(outer), NSMidY(outer));
    double a = atan2(p.y - oc.y, p.x - oc.x);
    // The scale is defined in radians (OMKnobArcStart / OMKnobArcSweep), so
    // accumulate the pointer's radians too. Mixing degrees into this value
    // made a few pixels jump the whole parameter range.
    double step = a - _lastDragAngle;
    if (step > M_PI) step -= 2.0 * M_PI;
    if (step < -M_PI) step += 2.0 * M_PI;
    // Keep the accumulated travel inside the range that can actually move the
    // value from where the drag began. Without this, dragging past an end
    // stores extra travel that must be unwound before the needle reverses.
    double minTravel = -_dragStartFraction * OMKnobArcSweep;
    double maxTravel = (1.0 - _dragStartFraction) * OMKnobArcSweep;
    double candidate = _accumulatedDragAngle + step;
    double clamped = MIN(maxTravel, MAX(minTravel, candidate));
    if (clamped != candidate) {
        // Leave the reference angle at the end stop rather than at the
        // overshooting pointer, so the first move back moves the needle.
        _lastDragAngle += clamped - _accumulatedDragAngle;
    } else {
        _lastDragAngle = a;
    }
    _accumulatedDragAngle = clamped;
    [self setCorrectionFraction:_dragStartFraction
                               + _accumulatedDragAngle / OMKnobArcSweep];
}

- (void)mouseDown:(NSEvent *)event {
    NSPoint p = [self convertPoint:event.locationInWindow fromView:nil];
    if ([self beginCorrectionDialDragAtPoint:p]) return;
    [super mouseDown:event];
}

- (void)mouseDragged:(NSEvent *)event {
    NSPoint p = [self convertPoint:event.locationInWindow fromView:nil];
    [self continueCorrectionDialDragToPoint:p];
}

- (void)mouseUp:(NSEvent *)event {
    (void)event;
    _draggingOuter = NO;
}

@end
