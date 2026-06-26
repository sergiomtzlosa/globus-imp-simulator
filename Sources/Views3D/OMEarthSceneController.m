#import "OMEarthSceneController.h"
#import "OMSceneFactory.h"
#import "OMContrastControls.h"
#import "OMConstants.h"
#import "OMSidereal.h"
#import "OMCircularTrack.h"
#import "OMRouteTrack.h"
#import "OMMapTextureFactory.h"
#import "OMLocalization.h"

// SceneKit light categories. The spacecraft gets its own fill light so the
// tiny model stays readable without flattening the day/night terminator.
static const NSUInteger OMSceneCategoryEarth = 1 << 0;
static const NSUInteger OMSceneCategoryCraft = 1 << 1;

// ECI (z=north) -> Scene (Y=up): scene = (x, z, y). Combined with the
// Earth node rotation theta = -GMST this keeps the satellite's inertial
// longitude consistent with its ground track (see .config/AGENTS.md).
static simd_float3 OMECIToScene(OMVec3 p) {
    return simd_make_float3((float)(p.x / OMSceneKmPerUnit),
                            (float)(p.z / OMSceneKmPerUnit),
                            (float)(p.y / OMSceneKmPerUnit));
}

// Earth-fixed lat/lon -> Scene-local direction on the Earth node.
// Matches the sphere geometry convention: (cos(phi)cos(lon), sin(phi), cos(phi)sin(lon)).
static simd_float3 OMEarthDirToScene(double latDeg, double lonDeg, double radiusUnits) {
    OMVec3 v = OMDirectionForLatLonDeg(latDeg, lonDeg);
    return simd_make_float3((float)(v.x * radiusUnits), (float)(v.y * radiusUnits), (float)(v.z * radiusUnits));
}

// The ground track is printed on the surface, exactly like the 2D globe and
// the 3D inset. Do not scale it by the flown altitude: that lifted the line
// off the map (up to 327 km on Vostok 1) and let the far side peek past the
// limb, so the Earth route no longer matched the Globus route. The shared
// surface lift keeps the line clear of the sphere without z-fighting.
static simd_float3 OMRoutePointToEarthScene(OMRoutePoint p) {
    double radiusUnits = (OMEarthRadiusKm / OMSceneKmPerUnit) * OMRouteSurfaceLift;
    return OMEarthDirToScene(p.latitudeDeg, p.longitudeDeg, radiusUnits);
}

static void OMSetNodeCategory(SCNNode *node, NSUInteger category) {
    if (!node) return;
    node.categoryBitMask = category;
    for (SCNNode *child in node.childNodes) OMSetNodeCategory(child, category);
}

static const CGFloat OMOverlayButtonGap = 8.0;
static const CGFloat OMOverlayButtonMinWidth = 56.0;
static const CGFloat OMOverlayButtonMinHeight = 26.0;

typedef struct {
    CGFloat zoomScale;
    CGFloat defaultZoomScale;
    float yawOffset;
    float pitchOffset;
} OMEarthCameraState;

static NSInteger OMStateIndexForMode(OMEarthCameraMode mode) {
    return MIN(2, MAX(0, (NSInteger)mode));
}

// Stop-style reset control: the same black/white palette and font as the
// camera tab, with square corners so it reads as a single segment of that
// control. It is a momentary push button, never a latched toggle.
static NSButton *OMEarthResetButton(NSString *title, id target, SEL action) {
    NSButton *button = [[NSButton alloc] initWithFrame:NSZeroRect];
    [button setCell:[OMContrastButtonCell new]];
    ((OMContrastButtonCell *)button.cell).cornerRadius = 0.0;
    button.buttonType = NSButtonTypeMomentaryPushIn;
    button.font = [NSFont systemFontOfSize:11.0 weight:NSFontWeightMedium];
    button.title = title;
    button.target = target;
    button.action = action;
    return button;
}

// SCNView has no zoom gesture of its own. A tiny subclass forwards scroll
// wheel / trackpad scrolling to the controller so the 3D Earth can be zoomed
// without covering the scene with extra buttons.
@interface OMEarthSceneView : SCNView
@property (nonatomic, copy, nullable) void (^scrollWheelHandler)(NSEvent *event);
@end

@implementation OMEarthSceneView

// Scroll and click events only reach this view when it is the first responder.
// SCNView does not claim that role by default, so an embedded scene would
// otherwise let the window swallow the wheel and zoom would appear dead.
- (BOOL)acceptsFirstResponder { return YES; }

- (void)mouseDown:(NSEvent *)event {
    [self becomeFirstResponder];
    [super mouseDown:event];
}

- (void)scrollWheel:(NSEvent *)event {
    if (self.scrollWheelHandler) {
        self.scrollWheelHandler(event);
        return;
    }
    [super scrollWheel:event];
}
@end

// Orbit the generated camera around its look target. The scene renderer owns
// the camera transform, so pointer drags are applied as an offset here instead
// of relying on SCNView's built-in camera control, which would be overwritten.
static simd_float3 OMOrbitCameraOffset(simd_float3 camPos, simd_float3 target,
                                       simd_float3 up, float yaw, float pitch) {
    simd_float3 vertical = simd_normalize(up);
    simd_float3 offset = camPos - target;
    offset = simd_act(simd_quaternion(yaw, vertical), offset);
    simd_float3 direction = simd_normalize(offset);
    simd_float3 right = simd_cross(direction, vertical);
    if (simd_length(right) < 1e-4f) right = simd_make_float3(1.0f, 0.0f, 0.0f);
    right = simd_normalize(right);
    offset = simd_act(simd_quaternion(pitch, right), offset);
    return target + offset;
}

@interface OMEarthSceneController () <SCNSceneRendererDelegate> {
    OMEarthCameraState _cameraStates[3];
}
@property (nonatomic, strong) OMSimulationEngine *engine;
@property (nonatomic, strong) SCNView *sceneView;
@property (nonatomic, strong) SCNNode *earthGroup;      // rotates by GMST
@property (nonatomic, strong) SCNNode *earthNode;
@property (nonatomic, strong) SCNNode *cloudNode;
@property (nonatomic, strong) SCNNode *sunLightNode;
@property (nonatomic, strong) SCNNode *cameraFillNode;
@property (nonatomic, strong) SCNNode *sunGlowNode;
@property (nonatomic, strong) SCNNode *cameraNode;
@property (nonatomic, strong) SCNNode *vostokNode;
@property (nonatomic, strong) SCNNode *flameNode;
@property (nonatomic, strong) SCNNode *flameCoreNode;
@property (nonatomic, strong) SCNNode *groundTrackNode;
@property (nonatomic, strong) NSView *cameraControl;
@property (nonatomic, strong) NSSegmentedControl *cameraTabs;
@property (nonatomic, strong) NSView *viewControl;    // Reset view button, opposite the camera tab
@property (nonatomic, strong) NSButton *centerButton;
@property (nonatomic, assign) OMEarthCameraMode mode;
@property (nonatomic, assign) CGFloat lastMagnification;
@property (nonatomic, strong, nullable) id scrollMonitor;
@property (nonatomic, strong, nullable) id magnifyMonitor;
@property (nonatomic, assign) CGFloat overlayTrailingInset;
@property (nonatomic, copy) NSString *groundTrackSignature;
@property (nonatomic, strong) NSMutableArray<SCNNode *> *markers;
@end

@implementation OMEarthSceneController

- (instancetype)initWithEngine:(OMSimulationEngine *)engine {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _engine = engine;
        // Start with the whole orbit in view; the chase and nadir cameras are
        // one click away, but a launch close-up is a poor first impression.
        _mode = OMEarthCameraModeOverview;
        for (NSInteger i = 0; i < 3; i++) {
            // The camera positions in -stepSceneAtTime define each mode's
            // authored framing; 1.0 is the default magnification on top.
            _cameraStates[i].defaultZoomScale = 1.0;
            _cameraStates[i].zoomScale = _cameraStates[i].defaultZoomScale;
            _cameraStates[i].yawOffset = 0.0f;
            _cameraStates[i].pitchOffset = 0.0f;
        }
        _markers = [NSMutableArray array];
    }
    return self;
}

- (void)dealloc {
    if (_scrollMonitor) [NSEvent removeMonitor:_scrollMonitor];
    if (_magnifyMonitor) [NSEvent removeMonitor:_magnifyMonitor];
}

- (void)loadView {
    OMEarthSceneView *view = [[OMEarthSceneView alloc] initWithFrame:NSMakeRect(0, 0, 900, 600)];
    view.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    view.antialiasingMode = SCNAntialiasingModeMultisampling4X;
    view.backgroundColor = [NSColor blackColor];
    view.delegate = self;
    view.playing = YES;
    view.preferredFramesPerSecond = 60;
    [view setAccessibilityIdentifier:@"earth3DScene"];
    [view setAccessibilityLabel:OMLoc(@"earth3d.accessibility")];
    [view setAccessibilityElement:YES];
    [view setAccessibilityRole:NSAccessibilityGroupRole];
    __weak typeof(self) weakSelf = self;
    view.scrollWheelHandler = ^(NSEvent *event) {
        [weakSelf handleScrollWheel:event];
    };
    _sceneView = view;
    [self installScrollMonitor];
    [self installMagnifyMonitor];

    SCNScene *scene = [SCNScene scene];
    scene.background.contents = [NSColor blackColor];
    view.scene = scene;

    // --- Earth (custom UV sphere so texture mapping is deterministic) ---
    _earthGroup = [SCNNode node];
    _earthGroup.name = @"earthGroup";
    [scene.rootNode addChildNode:_earthGroup];

    _earthNode = [SCNNode node];
    _earthNode.name = @"earth";
    SCNGeometry *earthGeo = [OMSceneFactory sphereGeometryWithRadius:OMEarthRadiusKm / OMSceneKmPerUnit
                                                    latitudeSegments:96
                                                   longitudeSegments:144];
    SCNMaterial *emat = [SCNMaterial new];
    emat.lightingModelName = SCNLightingModelPhysicallyBased;

    CGImageRef day = [OMMapTextureFactory dayTextureImage];
    if (day) {
        emat.diffuse.contents = (__bridge id)day;

        // NASA Black Marble city lights when available; a procedural fallback
        // keeps the night side readable in a bare development checkout.
        CGImageRef lights = [OMMapTextureFactory nightTextureImage];
        if (lights) {
            emat.emission.contents = (__bridge id)lights;
            emat.emission.intensity = 1.15;
            CGImageRelease(lights);
        } else {
            lights = [OMMapTextureFactory nightLightsFromDayTexture:day];
            if (lights) {
                emat.emission.contents = (__bridge id)lights;
                emat.emission.intensity = 0.85;
                CGImageRelease(lights);
            }
        }

        // Terrain relief from a real normal map, with a generated fallback.
        CGImageRef normal = [OMMapTextureFactory normalTextureImage];
        if (normal) {
            emat.normal.contents = (__bridge id)normal;
            emat.normal.intensity = 0.55;
            CGImageRelease(normal);
        } else {
            normal = [OMMapTextureFactory normalMapFromDayTexture:day strength:2.0];
            if (normal) {
                emat.normal.contents = (__bridge id)normal;
                emat.normal.intensity = 0.40;
                CGImageRelease(normal);
            }
        }

        // Ocean mask drives a subtle clear coat and low metal response over
        // water while land stays matte.
        CGImageRef ocean = [OMMapTextureFactory specularTextureImage];
        if (!ocean) ocean = [OMMapTextureFactory oceanSpecularMaskFromDayTexture:day];
        if (ocean) {
            emat.metalness.contents = (__bridge id)ocean;
            emat.metalness.intensity = 0.18;
            emat.clearCoat.contents = (__bridge id)ocean;
            emat.clearCoat.intensity = 0.48;
            emat.clearCoatRoughness.contents = @0.14;
            CGImageRelease(ocean);
        }
        CGImageRelease(day);
    } else {
        emat.diffuse.contents = [NSColor colorWithCalibratedRed:0.1 green:0.25 blue:0.5 alpha:1];
    }
    emat.roughness.contents = @0.72;
    earthGeo.materials = @[emat];
    _earthNode.geometry = earthGeo;
    [_earthGroup addChildNode:_earthNode];

    // --- Cloud shell (slightly above the surface, alpha texture) ---------
    _cloudNode = [SCNNode node];
    _cloudNode.name = @"clouds";
    SCNSphere *cloudGeo = [SCNSphere sphereWithRadius:(OMEarthRadiusKm + 18.0) / OMSceneKmPerUnit];
    cloudGeo.segmentCount = 96;
    SCNMaterial *cloudMat = [SCNMaterial new];
    cloudMat.lightingModelName = SCNLightingModelPhysicallyBased;
    CGImageRef clouds = [OMMapTextureFactory cloudTextureImage];
    if (!clouds) clouds = [OMMapTextureFactory cloudTexture];
    if (clouds) {
        cloudMat.diffuse.contents = (__bridge id)clouds;
        CGImageRelease(clouds);
    } else {
        cloudMat.diffuse.contents = [NSColor colorWithWhite:0.9 alpha:0.3];
    }
    cloudMat.transparency = 1.0;
    cloudMat.blendMode = SCNBlendModeAlpha;
    cloudMat.writesToDepthBuffer = NO;
    cloudMat.readsFromDepthBuffer = YES;
    cloudMat.doubleSided = YES;
    cloudMat.metalness.contents = @0.0;
    cloudMat.roughness.contents = @1.0;
    cloudMat.diffuse.intensity = 0.92;
    cloudGeo.materials = @[cloudMat];
    _cloudNode.geometry = cloudGeo;
    [_earthGroup addChildNode:_cloudNode];

    // --- Atmosphere: two additive fresnel-ish shells ---------------------
    for (NSInteger i = 0; i < 2; i++) {
        CGFloat altitudeKm = i == 0 ? 55.0 : 145.0;
        SCNNode *atmo = [SCNNode node];
        atmo.name = i == 0 ? @"atmosphere" : @"atmosphereOuter";
        SCNSphere *atmoGeo = [SCNSphere sphereWithRadius:(OMEarthRadiusKm + altitudeKm) / OMSceneKmPerUnit];
        atmoGeo.segmentCount = 96;
        SCNMaterial *amat = [SCNMaterial new];
        amat.lightingModelName = SCNLightingModelConstant;
        amat.diffuse.contents = i == 0
            ? [NSColor colorWithCalibratedRed:0.18 green:0.48 blue:1.0 alpha:0.16]
            : [NSColor colorWithCalibratedRed:0.10 green:0.30 blue:0.85 alpha:0.08];
        amat.transparency = i == 0 ? 0.84 : 0.92;
        amat.blendMode = SCNBlendModeAdd;
        amat.cullMode = SCNCullFront;
        amat.writesToDepthBuffer = NO;
        amat.readsFromDepthBuffer = YES;
        atmoGeo.materials = @[amat];
        atmo.geometry = atmoGeo;
        [_earthGroup addChildNode:atmo];
    }

    // --- Lighting ---------------------------------------------------------
    // Sun: the only physically dominant source. It lights both the Earth and
    // the spacecraft so the terminator stays honest.
    _sunLightNode = [SCNNode node];
    _sunLightNode.name = @"sunLight";
    SCNLight *sun = [SCNLight light];
    sun.type = SCNLightTypeDirectional;
    sun.intensity = 1250;
    sun.temperature = 5700;
    sun.castsShadow = NO;
    sun.categoryBitMask = OMSceneCategoryEarth | OMSceneCategoryCraft;
    _sunLightNode.light = sun;
    [scene.rootNode addChildNode:_sunLightNode];

    _sunGlowNode = [OMSceneFactory sunGlowNodeWithRadius:3.2];
    _sunGlowNode.name = @"sunGlow";
    [scene.rootNode addChildNode:_sunGlowNode];

    // Faint blue earthshine keeps the night side readable.
    SCNNode *ambient = [SCNNode node];
    ambient.name = @"earthshine";
    ambient.light = [SCNLight light];
    ambient.light.type = SCNLightTypeAmbient;
    ambient.light.intensity = 105;
    ambient.light.color = [NSColor colorWithCalibratedRed:0.42 green:0.52 blue:0.75 alpha:1];
    ambient.light.categoryBitMask = OMSceneCategoryEarth | OMSceneCategoryCraft;
    [scene.rootNode addChildNode:ambient];

    // Cool fill from the camera side adds shape to the terminator without
    // flattening the globe.
    SCNNode *fill = [SCNNode node];
    fill.name = @"earthFill";
    fill.light = [SCNLight light];
    fill.light.type = SCNLightTypeDirectional;
    fill.light.intensity = 150;
    fill.light.temperature = 7600;
    fill.light.castsShadow = NO;
    fill.light.categoryBitMask = OMSceneCategoryEarth;
    fill.simdTransform = [OMSceneFactory lookAtFrom:simd_make_float3(12.0f, 10.0f, 20.0f)
                                                to:simd_make_float3(0, 0, 0)
                                                up:simd_make_float3(0, 1, 0)];
    [scene.rootNode addChildNode:fill];

    // A separate studio-style fill follows the camera and touches only the
    // craft, whose real size is only a few pixels at this scene scale.
    _cameraFillNode = [SCNNode node];
    _cameraFillNode.name = @"cameraFill";
    SCNLight *craftFill = [SCNLight light];
    craftFill.type = SCNLightTypeDirectional;
    craftFill.intensity = 780;
    craftFill.temperature = 6200;
    craftFill.castsShadow = NO;
    craftFill.categoryBitMask = OMSceneCategoryCraft;
    _cameraFillNode.light = craftFill;
    [scene.rootNode addChildNode:_cameraFillNode];

    // --- Star field -------------------------------------------------------
    SCNNode *stars = [OMSceneFactory starFieldWithRadius:420 count:4500];
    stars.name = @"stars";
    [scene.rootNode addChildNode:stars];

    // --- Vostok model -----------------------------------------------------
    _vostokNode = [OMSceneFactory vostokNodeWithVisualScale:1.0];
    OMSetNodeCategory(_vostokNode, OMSceneCategoryCraft);
    [scene.rootNode addChildNode:_vostokNode];
    _flameNode = [_vostokNode childNodeWithName:@"flame" recursively:YES];
    _flameCoreNode = [_vostokNode childNodeWithName:@"flameCore" recursively:YES];

    // --- Ground track + stations (Earth-fixed, children of earthGroup) ---
    [self rebuildGroundTrack];
    [self addGroundStations];

    // --- Camera -----------------------------------------------------------
    _cameraNode = [SCNNode node];
    _cameraNode.name = @"camera";
    SCNCamera *cam = [SCNCamera camera];
    cam.fieldOfView = 50;
    cam.zNear = 0.01;
    cam.zFar = 5000;
    cam.wantsHDR = YES;
    cam.bloomIntensity = 0.20;
    cam.bloomThreshold = 0.85;
    cam.bloomBlurRadius = 10;
    cam.wantsExposureAdaptation = NO;
    _cameraNode.camera = cam;
    [scene.rootNode addChildNode:_cameraNode];
    view.pointOfView = _cameraNode;

    // --- Camera tab (left) + Reset view (right) ----------------------------
    // Follow / Nadir / Overview are the three segments of one tab control at
    // the upper left; Reset view is a single high-contrast momentary button at
    // the upper right, styled to match the tab. Zoom is a scroll-wheel gesture,
    // so no extra buttons obscure the scene. Frames are set in viewDidLayout.
    _cameraControl = [[NSView alloc] initWithFrame:NSZeroRect];
    [_cameraControl setAccessibilityIdentifier:@"earthCameraModeContainer"];
    [_cameraControl setAccessibilityLabel:OMLoc(@"earth3d.camera.tooltip")];
    [_cameraControl setAccessibilityElement:YES];
    [_cameraControl setAccessibilityRole:NSAccessibilityGroupRole];
    [view addSubview:_cameraControl];

    _viewControl = [[NSView alloc] initWithFrame:NSZeroRect];
    [_viewControl setAccessibilityIdentifier:@"earth3DViewControls"];
    [_viewControl setAccessibilityLabel:OMLoc(@"earth3d.center.tooltip")];
    [_viewControl setAccessibilityElement:YES];
    [_viewControl setAccessibilityRole:NSAccessibilityGroupRole];
    [view addSubview:_viewControl];

    NSArray<NSString *> *cameraKeys = @[@"earth3d.follow", @"earth3d.nadir", @"earth3d.overview"];
    _cameraTabs = [[NSSegmentedControl alloc] initWithFrame:NSZeroRect];
    [_cameraTabs setCell:[OMContrastSegmentedCell new]];
    _cameraTabs.segmentStyle = NSSegmentStyleSmallSquare;
    _cameraTabs.trackingMode = NSSegmentSwitchTrackingSelectOne;
    _cameraTabs.segmentCount = 3;
    _cameraTabs.target = self;
    _cameraTabs.action = @selector(cameraModeChanged:);
    for (NSInteger i = 0; i < cameraKeys.count; i++) {
        [_cameraTabs setLabel:OMLoc(cameraKeys[i]) forSegment:i];
    }
    _cameraTabs.toolTip = OMLoc(@"earth3d.camera.tooltip");
    [_cameraTabs setAccessibilityIdentifier:@"earthCameraMode"];
    [_cameraTabs setAccessibilityLabel:OMLoc(@"earth3d.camera.tooltip")];
    [_cameraControl addSubview:_cameraTabs];

    _centerButton = OMEarthResetButton(OMLoc(@"earth3d.center"),
                                       self, @selector(centerView:));
    [_centerButton setAccessibilityIdentifier:@"earth3DCenterView"];
    _centerButton.toolTip = OMLoc(@"earth3d.center.tooltip");
    [_centerButton setAccessibilityLabel:OMLoc(@"earth3d.center")];
    [_viewControl addSubview:_centerButton];
    [self setCameraMode:_mode];

    NSPanGestureRecognizer *orbitPan = [[NSPanGestureRecognizer alloc]
                                        initWithTarget:self
                                                action:@selector(handleOrbitPan:)];
    [view addGestureRecognizer:orbitPan];
    NSMagnificationGestureRecognizer *pinch = [[NSMagnificationGestureRecognizer alloc]
                                                initWithTarget:self
                                                        action:@selector(handleMagnification:)];
    [view addGestureRecognizer:pinch];

    self.view = view;
    [self layoutSceneControls];
}

- (OMEarthCameraState *)cameraStateForMode:(OMEarthCameraMode)mode {
    return &_cameraStates[OMStateIndexForMode(mode)];
}

- (CGFloat)zoomScale {
    return [self zoomScaleForMode:_mode];
}

- (CGFloat)zoomScaleForMode:(OMEarthCameraMode)mode {
    return [self cameraStateForMode:mode]->zoomScale;
}

- (void)viewDidAppear {
    [super viewDidAppear];
    // Secondary path for scroll delivery. The local monitor below is the
    // authoritative one because this controller is installed as a child view
    // directly, so AppKit does not always call viewDidAppear.
    [self.view.window makeFirstResponder:self.sceneView];
}

- (BOOL)hasScrollMonitor {
    return _scrollMonitor != nil;
}

- (BOOL)hasMagnifyMonitor {
    return _magnifyMonitor != nil;
}

// Wheel events go to the window's first responder, not the view under the
// pointer. The Earth tab is installed as a child view without a full
// view-controller containment transition, so viewDidAppear alone cannot make
// scrolling reliable. A local monitor filtered to this scene makes every
// camera option zoom immediately, with or without a click.
- (void)installScrollMonitor {
    if (_scrollMonitor) return;
    __weak typeof(self) weakSelf = self;
    _scrollMonitor = [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskScrollWheel
                                                           handler:^NSEvent *(NSEvent *event) {
        OMEarthSceneController *controller = weakSelf;
        if (!controller) return event;
        if (![controller eventIsOverScene:event]) return event;
        [controller handleScrollWheel:event];
        return nil;
    }];
}

// Pinch events have the same first-responder problem as wheel events. Monitor
// them locally so a trackpad pinch zooms the active camera even before the
// scene has been clicked.
- (void)installMagnifyMonitor {
    if (_magnifyMonitor) return;
    __weak typeof(self) weakSelf = self;
    _magnifyMonitor = [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskMagnify
                                                            handler:^NSEvent *(NSEvent *event) {
        OMEarthSceneController *controller = weakSelf;
        if (!controller) return event;
        if (![controller eventIsOverScene:event]) return event;
        CGFloat delta = event.magnification;
        if (fabs(delta) > 1e-5) {
            [controller applyZoomScaleFactor:1.0 + delta];
        }
        return nil;
    }];
}

- (BOOL)eventIsOverScene:(NSEvent *)event {
    SCNView *scene = self.sceneView;
    if (!scene || !scene.window || event.window != scene.window) return NO;
    NSView *hit = [scene.window.contentView hitTest:event.locationInWindow];
    for (NSView *v = hit; v; v = v.superview) {
        if (v == scene) return YES;
    }
    return NO;
}

- (void)setCameraMode:(OMEarthCameraMode)mode {
    _mode = (OMEarthCameraMode)OMStateIndexForMode(mode);
    _cameraTabs.selectedSegment = (NSInteger)_mode;
}

- (OMEarthCameraMode)cameraMode {
    return _mode;
}

- (void)cameraModeChanged:(NSSegmentedControl *)sender {
    [self setCameraMode:(OMEarthCameraMode)sender.selectedSegment];
}

- (void)viewDidLayout {
    [super viewDidLayout];
    [self layoutSceneControls];
}

- (void)layoutSceneControls {
    NSRect bounds = self.sceneView.bounds;
    if (NSIsEmptyRect(bounds)) return;

    // Camera tab at the upper left, Reset view at the upper right. Keeping both
    // inside the scene bounds makes them readable on the black sky at any
    // window size, including when the configuration aside is open.
    CGFloat top = NSMaxY(bounds) - 16.0;
    NSSize tabsSize = [_cameraTabs sizeThatFits:NSMakeSize(CGFLOAT_MAX, CGFLOAT_MAX)];
    tabsSize.width = MAX(tabsSize.width, 3.0 * OMOverlayButtonMinWidth);
    tabsSize.height = MAX(tabsSize.height, OMOverlayButtonMinHeight);
    _cameraControl.frame = NSMakeRect(NSMinX(bounds) + 16.0, top - tabsSize.height,
                                      tabsSize.width, tabsSize.height);
    _cameraTabs.frame = _cameraControl.bounds;

    NSSize centerSize = [_centerButton fittingSize];
    centerSize.width = MAX(centerSize.width, OMOverlayButtonMinWidth);
    // Match the camera tab's height exactly so both top overlay rows align.
    centerSize.height = tabsSize.height;
    CGFloat centerLeft = NSMaxX(bounds) - 16.0 - self.overlayTrailingInset - centerSize.width;
    centerLeft = MAX(NSMaxX(_cameraControl.frame) + OMOverlayButtonGap, centerLeft);
    _viewControl.frame = NSMakeRect(centerLeft, top - centerSize.height,
                                    centerSize.width, centerSize.height);
    _centerButton.frame = _viewControl.bounds;
}

- (void)setOverlayTrailingInset:(CGFloat)inset {
    _overlayTrailingInset = MAX(0.0, inset);
    [self layoutSceneControls];
}

- (void)handleScrollWheel:(NSEvent *)event {
    CGFloat delta = event.scrollingDeltaY;
    if (fabs(delta) < 0.01) return;
    // Mouse wheels report whole lines; trackpads report fine-grained points.
    if (!event.hasPreciseScrollingDeltas) delta *= 12.0;
    [self applyZoomScrollDelta:delta];
}

- (void)handleMagnification:(NSMagnificationGestureRecognizer *)gesture {
    if (gesture.state == NSGestureRecognizerStateBegan) {
        _lastMagnification = 0.0;
    }
    CGFloat magnification = gesture.magnification;
    CGFloat delta = magnification - _lastMagnification;
    _lastMagnification = magnification;
    if (gesture.state == NSGestureRecognizerStateEnded ||
        gesture.state == NSGestureRecognizerStateCancelled ||
        gesture.state == NSGestureRecognizerStateFailed) {
        _lastMagnification = 0.0;
    }
    if (fabs(delta) < 1e-5) return;
    [self applyZoomScaleFactor:1.0 + delta];
}

- (void)applyZoomScrollDelta:(CGFloat)delta {
    if (delta == 0.0 || isnan(delta)) return;
    // Mouse wheels report whole lines; trackpads report fine-grained points.
    // Exponential steps keep both equally controllable.
    [self applyZoomScaleFactor:exp(delta * 0.006)];
}

- (void)applyZoomScaleFactor:(CGFloat)factor {
    if (!isfinite(factor) || factor <= 0.0) return;
    // zoomScale is a magnification: >1 means closer. Each camera mode keeps
    // its own framing, so switching tabs never loses a zoom level.
    OMEarthCameraState *state = [self cameraStateForMode:_mode];
    state->zoomScale = MIN(2.5, MAX(0.35, state->zoomScale * factor));
    [self refreshCameraImmediately];
}

- (void)refreshCameraImmediately {
    // SCNView normally renders on its display link, but applying the new
    // camera state here gives wheel and pinch gestures instant visual feedback
    // and makes the per-tab Reset button observable without waiting a frame.
    if (!_sceneView || !_sceneView.scene) return;
    [self stepSceneAtTime:CFAbsoluteTimeGetCurrent()];
}

- (void)centerView:(id)sender {
    (void)sender;
    // The single top-right control is contextual: it restores the active
    // Follow / Nadir / Overview view to that mode's own default zoom and
    // rotation, leaving the other two untouched.
    OMEarthCameraState *state = [self cameraStateForMode:_mode];
    state->zoomScale = state->defaultZoomScale;
    state->yawOffset = 0.0f;
    state->pitchOffset = 0.0f;
    [self refreshCameraImmediately];
}

- (void)applyLocalization {
    (void)self.view;   // ensure the scene exists if called before display
    _sceneView.accessibilityLabel = OMLoc(@"earth3d.accessibility");
    NSArray<NSString *> *keys = @[@"earth3d.follow", @"earth3d.nadir", @"earth3d.overview"];
    for (NSInteger i = 0; i < keys.count; i++) {
        [_cameraTabs setLabel:OMLoc(keys[i]) forSegment:i];
    }
    _cameraTabs.toolTip = OMLoc(@"earth3d.camera.tooltip");
    [_cameraTabs setAccessibilityLabel:OMLoc(@"earth3d.camera.tooltip")];
    [_cameraControl setAccessibilityLabel:OMLoc(@"earth3d.camera.tooltip")];

    _centerButton.title = OMLoc(@"earth3d.center");
    _centerButton.toolTip = OMLoc(@"earth3d.center.tooltip");
    [_centerButton setAccessibilityLabel:OMLoc(@"earth3d.center")];
    [_viewControl setAccessibilityLabel:OMLoc(@"earth3d.center.tooltip")];
    [self layoutSceneControls];

    // Marker labels are baked into SCNText geometry, so rebuild the markers.
    for (SCNNode *marker in _markers) {
        [marker removeFromParentNode];
    }
    [_markers removeAllObjects];
    [self addGroundStations];
}

#pragma mark - Scene rebuilders

- (NSString *)groundTrackSignature {
    OMGlobusConfiguration *cfg = _engine.globusModel.configuration;
    NSString *routeKey = @"";
    if (_engine.routeTrack) {
        routeKey = [NSString stringWithFormat:@"|%@|%.0f|%lu|%.0f",
                    _engine.mission.name, _engine.mission.startDateIntervalSince1970,
                    (unsigned long)_engine.routeTrack.waypoints.count,
                    _engine.routeTrack.endMET];
    }
    return [NSString stringWithFormat:@"%.6f|%.6f|%.6f|%.6f|%.6f%@",
            cfg.inclinationDeg, cfg.effectivePeriodMinutes, cfg.lambda0Deg,
            cfg.alpha0Deg, cfg.trackEpochIntervalSince1970, routeKey];
}

- (void)rebuildGroundTrack {
    if (_groundTrackNode) [_groundTrackNode removeFromParentNode];
    NSMutableArray<NSValue *> *pts = [NSMutableArray array];

    if (_engine.routeTrack) {
        // One shared sampled route: the same points drive the 2D Globus line,
        // the 3D inset and the Vostok craft position.
        OMRouteTrack *route = _engine.routeTrack;
        NSArray<NSValue *> *samples = [route pointsFromMET:route.startMET
                                                    toMET:route.endMET
                                              stepSeconds:30.0];
        for (NSValue *v in samples) {
            OMRoutePoint p;
            [v getValue:&p];
            simd_float3 s = OMRoutePointToEarthScene(p);
            OMVec3 q = OMVec3Make(s.x, s.y, s.z);
            [pts addObject:[NSValue valueWithBytes:&q objCType:@encode(OMVec3)]];
        }
    } else {
        // Legacy saved routes without groundTrackWaypoints keep the circular fit.
        OMGlobusConfiguration *cfg = _engine.globusModel.configuration;
        OMCircularTrack *track = [[OMCircularTrack alloc]
                                  initWithInclinationDeg:cfg.inclinationDeg
                                          periodMinutes:cfg.effectivePeriodMinutes
                                             lambda0Deg:cfg.lambda0Deg
                                     alpha0DegAtEpoch:cfg.alpha0Deg
                                epochIntervalSince1970:cfg.trackEpochIntervalSince1970];
        double start = cfg.trackEpochIntervalSince1970;
        double period = [track periodSeconds];
        NSInteger count = 180;
        for (NSInteger i = 0; i < count; i++) {
            double t = start + period * (double)i / (double)(count - 1);
            double lat = 0, lon = 0;
            [track subpointForTime:t latitudeDeg:&lat longitudeDeg:&lon alongOrbitDeg:NULL orbitNumber:NULL];
            simd_float3 p = OMEarthDirToScene(lat, lon, OMEarthRadiusKm / OMSceneKmPerUnit * 1.02);
            OMVec3 q = OMVec3Make(p.x, p.y, p.z);
            [pts addObject:[NSValue valueWithBytes:&q objCType:@encode(OMVec3)]];
        }
    }

    SCNGeometry *geo = [OMSceneFactory lineGeometryWithPoints:pts
                                                        color:[NSColor colorWithCalibratedRed:0.2 green:1.0 blue:0.4 alpha:0.9]];
    _groundTrackNode = [SCNNode node];
    _groundTrackNode.name = @"groundTrack";
    _groundTrackNode.geometry = geo;
    [_earthGroup addChildNode:_groundTrackNode];
    _groundTrackSignature = [self groundTrackSignature];
}

- (void)addGroundStations {
    NSArray<NSArray *> *stations = @[
        @[@"earth3d.station.baikonur", @45.9203, @63.3422],
        @[@"earth3d.station.moscow", @55.7558, @37.6173],
        @[@"earth3d.station.kolpashevo", @58.3113, @82.9110],
        @[@"earth3d.station.komsomolsk", @50.5500, @137.0079],
        @[@"earth3d.station.anadyr", @64.7314, @177.4969],
        @[@"earth3d.station.yelizovo", @53.1864, @158.3864],
    ];
    for (NSArray *st in stations) {
        SCNNode *marker = [OMSceneFactory groundMarkerWithLabel:OMLoc(st[0]) color:[NSColor yellowColor]];
        marker.name = @"groundStation";
        simd_float3 pos = OMEarthDirToScene([st[1] doubleValue], [st[2] doubleValue], OMEarthRadiusKm / OMSceneKmPerUnit);
        marker.simdPosition = pos;
        // Orient the cone outward: rotate +Y onto the radial direction
        simd_float3 dir = simd_normalize(pos);
        simd_float3 ref = simd_make_float3(0, 1, 0);
        simd_float3 axis = simd_cross(ref, dir);
        float d = simd_clamp(simd_dot(ref, dir), -1.0f, 1.0f);
        simd_quatf q;
        if (simd_length(axis) > 1e-5f) {
            q = simd_quaternion(atan2f(simd_length(axis), d), simd_normalize(axis));
        } else {
            q.vector = simd_make_float4(0, 0, 0, 1);
        }
        marker.simdOrientation = q;
        [_earthGroup addChildNode:marker];
        [_markers addObject:marker];
    }
    // Landing site
    if (_engine.mission) {
        SCNNode *marker = [OMSceneFactory groundMarkerWithLabel:OMLoc(@"earth3d.landingSite") color:[NSColor redColor]];
        marker.name = @"landingSite";
        simd_float3 pos = OMEarthDirToScene(_engine.mission.landingSiteLatitudeDeg,
                                            _engine.mission.landingSiteLongitudeDeg,
                                            OMEarthRadiusKm / OMSceneKmPerUnit);
        marker.simdPosition = pos;
        simd_float3 dir = simd_normalize(pos);
        simd_float3 ref = simd_make_float3(0, 1, 0);
        simd_float3 axis = simd_cross(ref, dir);
        float d = simd_clamp(simd_dot(ref, dir), -1.0f, 1.0f);
        if (simd_length(axis) > 1e-5f) {
            marker.simdOrientation = simd_quaternion(atan2f(simd_length(axis), d), simd_normalize(axis));
        }
        [_earthGroup addChildNode:marker];
        [_markers addObject:marker];
    }
}

- (void)handleOrbitPan:(NSPanGestureRecognizer *)gesture {
    if (gesture.state == NSGestureRecognizerStateFailed) return;
    [self applyPointerOrbitDelta:[gesture translationInView:gesture.view]];
    [gesture setTranslation:NSZeroPoint inView:gesture.view];
}

- (void)applyPointerOrbitDelta:(CGPoint)delta {
    OMEarthCameraState *state = [self cameraStateForMode:_mode];
    state->yawOffset += (float)(delta.x * 0.006);
    state->pitchOffset = simd_clamp(state->pitchOffset + (float)(delta.y * 0.004),
                                   -1.15f, 1.15f);
    [self refreshCameraImmediately];
}

- (void)stepSceneAtTime:(NSTimeInterval)time {
    [self renderer:_sceneView updateAtTime:time];
}

#pragma mark - Per-frame update

- (void)renderer:(id <SCNSceneRenderer>)renderer updateAtTime:(NSTimeInterval)time {
    (void)renderer;
    OMSimulationEngine *engine = _engine;
    double t = engine.clock.timeIntervalSince1970;

    // Earth real-time rotation: theta = -GMST (see .config/AGENTS.md)
    double gmst = [OMSidereal gmstDegreesForTimeIntervalSince1970:t];
    _earthGroup.eulerAngles = SCNVector3Make(0, -OMDegToRad(gmst), 0);

    // Sun direction: Earth-fixed subsolar vector rotated into the inertial
    // scene frame (R_y(-GMST)), consistent with the Earth node rotation.
    double sunLat = engine.sunLatitudeDeg, sunLon = engine.sunLongitudeDeg;
    double g = OMDegToRad(gmst);
    OMVec3 sunE = OMDirectionForLatLonDeg(sunLat, sunLon);
    // R_y(-G): (x cosG - z sinG, y, x sinG + z cosG)
    simd_float3 sunScene = simd_make_float3((float)(sunE.x * cos(g) - sunE.z * sin(g)),
                                            (float)sunE.y,
                                            (float)(sunE.x * sin(g) + sunE.z * cos(g)));
    _sunLightNode.simdPosition = sunScene * 30.0f;
    _sunLightNode.simdTransform = [OMSceneFactory lookAtFrom:sunScene * 30.0f
                                                          to:simd_make_float3(0, 0, 0)
                                                          up:simd_make_float3(0, 1, 0)];
    _sunGlowNode.simdPosition = sunScene * 90.0f;

    // Vostok position (ECI -> scene)
    OMVec3 eci = engine.eciPositionKm;
    simd_float3 pos = OMECIToScene(eci);
    _vostokNode.simdPosition = pos;

    // Attitude: nadir-pointing (-Y toward Earth center), with a wobble during
    // the historical separation failure. Multiply the wobble into the nadir
    // quaternion so the craft does not snap back to a new frame.
    simd_float3 down = simd_normalize(-pos);
    simd_float3 ref = simd_make_float3(0, -1, 0);
    simd_float3 axis = simd_cross(ref, down);
    float dot = simd_clamp(simd_dot(ref, down), -1.0f, 1.0f);
    simd_quatf q;
    if (simd_length(axis) > 1e-4f) {
        float angle = atan2f(simd_length(axis), dot);
        q = simd_quaternion(angle, simd_normalize(axis));
    } else {
        q.vector = simd_make_float4(0, 0, 0, 1);
    }
    if ([engine.lastEventKind isEqualToString:@"separation"]) {
        double wob = sin(t * 2.0) * 0.35;
        simd_float3 wobAxis = simd_normalize(simd_make_float3(1.0f, 0.35f, 0.2f));
        q = simd_mul(q, simd_quaternion((float)wob, wobAxis));
    }
    _vostokNode.simdOrientation = q;

    // Retrofire flame
    BOOL burning = engine.retrofireActive;
    _flameNode.hidden = !burning;
    _flameCoreNode.hidden = !burning;

    // The ground track is static in the Earth-fixed frame. Only rebuild it
    // when the configuration actually changes, never per simulation tick.
    if (![_groundTrackSignature isEqualToString:[self groundTrackSignature]]) {
        [self rebuildGroundTrack];
    }

    // Camera
    float r = simd_length(pos);
    simd_float3 radial = r > 0 ? pos / r : simd_make_float3(0, 1, 0);
    // Eastward tangent in the scene frame, used to put the craft in a
    // three-quarter view instead of staring straight down at its back.
    simd_float3 tangent = simd_cross(radial, simd_make_float3(0, 1, 0));
    if (simd_length(tangent) < 1e-4f) {
        tangent = simd_make_float3(1, 0, 0);
    }
    tangent = simd_normalize(tangent);

    // Local horizontal direction toward the Sun. The nadir camera uses it to
    // tilt toward the day side, so a night-side ground track still shows the
    // terminator and a lit limb instead of an unreadable black ocean.
    simd_float3 sunTangent = sunScene - radial * simd_dot(sunScene, radial);
    if (simd_length(sunTangent) < 1e-4f) sunTangent = tangent;
    else sunTangent = simd_normalize(sunTangent);

    simd_float3 camPos, lookTarget, up;
    OMEarthCameraState *state = [self cameraStateForMode:_mode];
    switch (_mode) {
        case OMEarthCameraModeFollow:
            // Chase view: craft in the foreground with the Earth's limb and
            // a little of the black sky behind it.
            camPos = pos + radial * 1.15f + tangent * 0.95f + simd_make_float3(0.0f, 0.28f, 0.0f);
            lookTarget = pos - radial * 0.20f;
            up = radial;
            break;
        case OMEarthCameraModeNadir: {
            // Cosmonaut's Vzor view. Bias the sub-point toward the Sun so the
            // frame always contains the terminator and lit terrain, even when
            // the spacecraft itself is over a dark ocean.
            float earthRadiusUnits = (float)(OMEarthRadiusKm / OMSceneKmPerUnit);
            float sunBias = 0.54f;   // ~31 degrees toward the day side
            simd_float3 nadirDir = simd_normalize(radial * cosf(sunBias)
                                                 + sunTangent * sinf(sunBias));
            camPos = nadirDir * (r + 1.05f);
            float viewTilt = 0.38f;   // look farther toward the sunlit limb
            simd_float3 viewDir = simd_normalize(nadirDir * cosf(viewTilt)
                                                + sunTangent * sinf(viewTilt));
            lookTarget = viewDir * (earthRadiusUnits + 0.02f);
            up = radial;
            break;
        }
        case OMEarthCameraModeOverview:
        default:
            camPos = simd_make_float3(7.5f, 9.0f, 17.0f);
            lookTarget = simd_make_float3(0, 0, 0);
            up = simd_make_float3(0, 1, 0);
            break;
    }
    if (fabsf(state->yawOffset) > 1e-5f || fabsf(state->pitchOffset) > 1e-5f) {
        camPos = OMOrbitCameraOffset(camPos, lookTarget, up,
                                     state->yawOffset, state->pitchOffset);
    }
    if (fabs(state->zoomScale - 1.0) > 1e-4) {
        // Divide the base distance by the magnification so scrolling up
        // actually moves the camera closer instead of pulling it away.
        camPos = lookTarget + (camPos - lookTarget) / (float)state->zoomScale;
    }
    _cameraNode.simdTransform = [OMSceneFactory lookAtFrom:camPos to:lookTarget up:up];

    // Studio fill for the tiny craft, aimed from just above the camera.
    _cameraFillNode.simdTransform = [OMSceneFactory lookAtFrom:camPos + up * 0.8f
                                                             to:pos
                                                             up:up];
}

@end
