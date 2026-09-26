#import "OMGlobusSceneController.h"
#import "OMSceneFactory.h"
#import "OMRouteTrack.h"
#import "OMContrastControls.h"
#import "OMMapTextureFactory.h"
#import "OMConstants.h"
#import "OMLocalization.h"
#import <simd/simd.h>

// Device scale: 1 unit = 10 cm (IMP: 24.8 x 22.2 x 14.6 cm, globe 12.7 cm).
static NSButton *OMContrastOverlayButton(NSString *title, id target, SEL action) {
    NSButton *button = [[NSButton alloc] initWithFrame:NSZeroRect];
    [button setCell:[OMContrastButtonCell new]];
    [button setTitle:title];
    [button setTarget:target];
    [button setAction:action];
    button.translatesAutoresizingMaskIntoConstraints = NO;
    return button;
}

static const CGFloat OMDeviceGlobeRadius = 0.635;

// The crosshair is fixed at (0, 0, R) in these local coordinates; the globe
// mesh rotates beneath it. Use the same Earth-fixed convention and the same
// slerped (latitude, longitude) samples as the 2D faceplate. Direction vectors
// are continuous across ±180°, so no unwrapped longitude is needed here:
// linearly interpolating a raw unwrapped longitude traced a slightly different
// path than the 2D globe.
static simd_float3 OMGlobusRouteLocalPoint(OMRoutePoint p) {
    OMVec3 d = OMDirectionForLatLonDeg(p.latitudeDeg, p.longitudeDeg);
    // The 2D faceplate prints the route on the globe surface, not at the
    // flown altitude. Keep the inset on the same surface radius so both
    // projections show the same line; the shared lift avoids z-fighting.
    double r = OMDeviceGlobeRadius * OMRouteSurfaceLift;
    return simd_make_float3((float)(r * d.x), (float)(r * d.y), (float)(r * d.z));
}

// The globe node is translated here every frame by renderer:updateAtTime:.
// Sharing the constant keeps the default camera aimed at the globe, not at a
// point on the instrument housing.
static simd_float3 OMDeviceGlobeCenter(void) {
    return simd_make_float3(0.14f, 0.18f, 0.55f);
}

static simd_float3 OMGlobusCameraTarget(void) {
    return OMDeviceGlobeCenter();
}

static void OMGlobusDefaultOrbit(float *yaw, float *pitch, float *distance) {
    // Front-on view. The camera is orthographic and looks straight down the
    // faceplate normal, so the 3D globe's projection is exactly the same
    // orthographic projection the 2D faceplate uses. Both views therefore
    // print the identical route in the identical place, not merely the same
    // samples under a perspective tilt.
    *yaw = 0.0f;
    *pitch = 0.0f;
    *distance = 4.2f;
}

// The orthographic scale is the vertical extent of the camera's view. It
// frames the globe large enough that its route reads at inset size while the
// surrounding bezel still provides the 3D context.
static const CGFloat OMGlobusDefaultOrthographicScale = 1.8;

static simd_float3 OMGlobusCameraPosition(float yaw, float pitch, float distance) {
    simd_float3 target = OMGlobusCameraTarget();
    float cp = cosf(pitch);
    return simd_make_float3(target.x + distance * sinf(yaw) * cp,
                            target.y + distance * sinf(pitch),
                            target.z + distance * cosf(yaw) * cp);
}

@interface OMGlobusSceneController () <SCNSceneRendererDelegate>
@property (nonatomic, strong) OMSimulationEngine *engine;
@property (nonatomic, strong) SCNView *sceneView;
@property (nonatomic, strong) SCNNode *cameraNode;
@property (nonatomic, strong) SCNNode *housingNode;
@property (nonatomic, strong) SCNNode *frontPanelNode;
@property (nonatomic, strong) SCNNode *globeNode;
@property (nonatomic, strong) SCNMaterial *globeMaterial;
@property (nonatomic, assign) NSInteger appliedMapStyle;
@property (nonatomic, assign) BOOL appliedGraticule;
@property (nonatomic, strong) SCNNode *routeTrackNode;
@property (nonatomic, copy) NSString *routeTrackSignature;
@property (nonatomic, strong) SCNNode *domeNode;
@property (nonatomic, strong) SCNNode *frameNode;          // rotates about housing axis X
@property (nonatomic, strong) SCNNode *axisRodNode;        // polar axis rod, child of frame
@property (nonatomic, strong) SCNNode *trimEquatorNode;
@property (nonatomic, strong) SCNNode *trimOrbitNode;
@property (nonatomic, strong) SCNText *longitudeText;
@property (nonatomic, strong) SCNText *latitudeText;
@property (nonatomic, strong) SCNText *orbitText;
@property (nonatomic, copy) NSString *lastLongitudeString;
@property (nonatomic, copy) NSString *lastLatitudeString;
@property (nonatomic, copy) NSString *lastOrbitString;
@property (nonatomic, strong) NSButton *resetButton;
@property (nonatomic, assign) float cameraYaw;
@property (nonatomic, assign) float cameraPitch;
@property (nonatomic, assign) float cameraDistance;
@end

@implementation OMGlobusSceneController

- (instancetype)initWithEngine:(OMSimulationEngine *)engine {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _engine = engine;
    }
    return self;
}

- (void)loadView {
    SCNView *view = [[SCNView alloc] initWithFrame:NSMakeRect(0, 0, 900, 600)];
    view.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    view.antialiasingMode = SCNAntialiasingModeMultisampling4X;
    view.backgroundColor = [NSColor colorWithWhite:0.045 alpha:1];
    // Orbit is driven by our own gesture so Reset can restore the camera
    // state as well as the transform; SCNView's built-in controller keeps
    // separate orbit state and would override the reset on the next drag.
    view.allowsCameraControl = NO;
    view.playing = YES;
    view.preferredFramesPerSecond = 60;
    view.delegate = self;
    [view setAccessibilityIdentifier:@"globus3DScene"];
    [view setAccessibilityLabel:OMLoc(@"globus3d.accessibility")];
    [view setAccessibilityElement:YES];
    NSPanGestureRecognizer *orbitPan = [[NSPanGestureRecognizer alloc]
                                        initWithTarget:self
                                                action:@selector(handleOrbitPan:)];
    [view addGestureRecognizer:orbitPan];
    [view setAccessibilityRole:NSAccessibilityGroupRole];
    _sceneView = view;

    SCNScene *scene = [SCNScene scene];
    scene.background.contents = [self studioBackdropImage];
    view.scene = scene;

    // Studio IBL for metal, glass and the globe.
    CGImageRef env = [OMMapTextureFactory studioEnvironmentImage];
    if (env) {
        scene.lightingEnvironment.contents = (__bridge id)env;
        scene.lightingEnvironment.intensity = 0.38;
        CGImageRelease(env);
    }

    // --- Camera ----------------------------------------------------------
    _cameraNode = [SCNNode node];
    _cameraNode.name = @"camera";
    SCNCamera *cam = [SCNCamera camera];
    cam.fieldOfView = 40;
    // Match the 2D faceplate's orthographic route projection. A perspective
    // camera made the same samples land at different screen positions.
    cam.usesOrthographicProjection = YES;
    cam.orthographicScale = OMGlobusDefaultOrthographicScale;
    cam.zNear = 0.05;
    cam.zFar = 100;
    cam.wantsHDR = YES;
    cam.bloomIntensity = 0.14;
    cam.bloomThreshold = 0.86;
    cam.bloomBlurRadius = 10;
    cam.wantsExposureAdaptation = NO;
    _cameraNode.camera = cam;
    [scene.rootNode addChildNode:_cameraNode];
    view.pointOfView = _cameraNode;
    [self resetCamera];

    // --- Lights ----------------------------------------------------------
    // Key: warm, high and to the left of the camera, aimed at the device.
    SCNNode *key = [SCNNode node];
    key.name = @"keyLight";
    key.light = [SCNLight light];
    key.light.type = SCNLightTypeDirectional;
    key.light.intensity = 880;
    key.light.temperature = 5400;
    key.light.castsShadow = YES;
    key.light.shadowMode = SCNShadowModeForward;
    key.light.shadowSampleCount = 16;
    key.light.shadowRadius = 5;
    key.light.shadowBias = 0.004;
    key.light.shadowColor = [NSColor colorWithWhite:0 alpha:0.48];
    key.light.orthographicScale = 4.2;
    key.simdTransform = [OMSceneFactory lookAtFrom:simd_make_float3(-3.6f, 4.4f, 5.2f)
                                                to:simd_make_float3(0.10f, 0.12f, 0.35f)
                                                up:simd_make_float3(0, 1, 0)];
    [scene.rootNode addChildNode:key];

    SCNNode *fill = [SCNNode node];
    fill.name = @"ambientLight";
    fill.light = [SCNLight light];
    fill.light.type = SCNLightTypeAmbient;
    fill.light.intensity = 90;
    fill.light.color = [NSColor colorWithCalibratedRed:0.62 green:0.68 blue:0.78 alpha:1];
    [scene.rootNode addChildNode:fill];

    // Cool rim from behind-right to separate the housing from the backdrop.
    SCNNode *rim = [SCNNode node];
    rim.name = @"rimLight";
    rim.light = [SCNLight light];
    rim.light.type = SCNLightTypeDirectional;
    rim.light.intensity = 460;
    rim.light.temperature = 8500;
    rim.simdTransform = [OMSceneFactory lookAtFrom:simd_make_float3(4.6f, 2.6f, -2.8f)
                                                to:simd_make_float3(0.0f, 0.15f, 0.40f)
                                                up:simd_make_float3(0, 1, 0)];
    [scene.rootNode addChildNode:rim];

    // Soft frontal fill, as if a bounce card sat just above the camera.
    SCNNode *frontFill = [SCNNode node];
    frontFill.name = @"frontFillLight";
    frontFill.light = [SCNLight light];
    frontFill.light.type = SCNLightTypeDirectional;
    frontFill.light.intensity = 130;
    frontFill.light.temperature = 6200;
    frontFill.simdTransform = [OMSceneFactory lookAtFrom:simd_make_float3(0.8f, 1.4f, 5.4f)
                                                      to:simd_make_float3(0.0f, 0.05f, 0.40f)
                                                      up:simd_make_float3(0, 1, 0)];
    [scene.rootNode addChildNode:frontFill];

    // Warm floor bounce under the panel lip.
    SCNNode *bounce = [SCNNode node];
    bounce.name = @"bounceLight";
    bounce.light = [SCNLight light];
    bounce.light.type = SCNLightTypeDirectional;
    bounce.light.intensity = 90;
    bounce.light.temperature = 4800;
    bounce.simdTransform = [OMSceneFactory lookAtFrom:simd_make_float3(0.2f, -3.4f, 2.8f)
                                                   to:simd_make_float3(0.0f, -0.2f, 0.50f)
                                                   up:simd_make_float3(0, 1, 0)];
    [scene.rootNode addChildNode:bounce];

    // Dedicated porthole lights. The deep bezel otherwise puts the recessed
    // globe in shadow; these only affect the globe (category 2).
    SCNNode *globeKey = [SCNNode node];
    globeKey.name = @"globeKeyLight";
    globeKey.light = [SCNLight light];
    globeKey.light.type = SCNLightTypeDirectional;
    globeKey.light.intensity = 400;
    globeKey.light.temperature = 5600;
    globeKey.light.castsShadow = NO;
    globeKey.light.categoryBitMask = 2;
    globeKey.simdTransform = [OMSceneFactory lookAtFrom:simd_make_float3(-2.2f, 3.0f, 4.0f)
                                                    to:simd_make_float3(0.14f, 0.18f, 0.55f)
                                                    up:simd_make_float3(0, 1, 0)];
    [scene.rootNode addChildNode:globeKey];

    SCNNode *globeFill = [SCNNode node];
    globeFill.name = @"globeFillLight";
    globeFill.light = [SCNLight light];
    globeFill.light.type = SCNLightTypeDirectional;
    globeFill.light.intensity = 95;
    globeFill.light.temperature = 7200;
    globeFill.light.castsShadow = NO;
    globeFill.light.categoryBitMask = 2;
    globeFill.simdTransform = [OMSceneFactory lookAtFrom:simd_make_float3(2.6f, 0.4f, 3.0f)
                                                     to:simd_make_float3(0.14f, 0.18f, 0.55f)
                                                     up:simd_make_float3(0, 1, 0)];
    [scene.rootNode addChildNode:globeFill];

    // --- Floor (shadow catcher) -----------------------------------------
    SCNFloor *floorGeo = [SCNFloor floor];
    floorGeo.reflectivity = 0.10;
    floorGeo.reflectionFalloffEnd = 5.0;
    SCNMaterial *floorMat = [SCNMaterial new];
    floorMat.lightingModelName = SCNLightingModelPhysicallyBased;
    floorMat.diffuse.contents = [NSColor colorWithCalibratedWhite:0.065 alpha:1];
    floorMat.metalness.contents = @0.05;
    floorMat.roughness.contents = @0.55;
    floorGeo.materials = @[floorMat];
    SCNNode *floor = [SCNNode node];
    floor.name = @"floor";
    floor.geometry = floorGeo;
    floor.position = SCNVector3Make(0, -1.13, 0);
    [scene.rootNode addChildNode:floor];

    // --- Housing ---------------------------------------------------------
    _housingNode = [SCNNode node];
    _housingNode.name = @"housing";
    SCNBox *box = [SCNBox boxWithWidth:2.48 height:2.22 length:1.46 chamferRadius:0.07];
    SCNMaterial *alu = [SCNMaterial new];
    alu.lightingModelName = SCNLightingModelPhysicallyBased;
    alu.diffuse.contents = [NSColor colorWithCalibratedRed:0.31 green:0.32 blue:0.30 alpha:1];
    alu.metalness.contents = @0.62;
    CGImageRef castRough = [OMMapTextureFactory castMetalRoughnessTexture];
    if (castRough) {
        alu.roughness.contents = (__bridge id)castRough;
        alu.roughness.contentsTransform = SCNMatrix4MakeScale(4.0, 4.0, 1.0);
        alu.roughness.wrapS = SCNWrapModeRepeat;
        alu.roughness.wrapT = SCNWrapModeRepeat;
        CGImageRelease(castRough);
    } else {
        alu.roughness.contents = @0.48;
    }
    box.materials = @[alu];
    _housingNode.geometry = box;
    _housingNode.castsShadow = YES;
    [scene.rootNode addChildNode:_housingNode];

    // Right-side access panel with fasteners, a small plate and louvres.
    SCNNode *sidePlate = [SCNNode node];
    sidePlate.name = @"sideAccessPanel";
    sidePlate.position = SCNVector3Make(1.247, 0.0, 0.0);
    SCNBox *sideBox = [SCNBox boxWithWidth:0.022 height:1.70 length:1.06 chamferRadius:0.018];
    SCNMaterial *sideMat = [SCNMaterial new];
    sideMat.lightingModelName = SCNLightingModelPhysicallyBased;
    sideMat.diffuse.contents = [NSColor colorWithCalibratedRed:0.27 green:0.28 blue:0.265 alpha:1];
    sideMat.metalness.contents = @0.56;
    sideMat.roughness.contents = @0.50;
    sideBox.materials = @[sideMat];
    sidePlate.geometry = sideBox;
    [scene.rootNode addChildNode:sidePlate];

    for (NSInteger sy = -1; sy <= 1; sy += 2) {
        for (NSInteger sz = -1; sz <= 1; sz += 2) {
            SCNNode *screw = [OMSceneFactory screwNodeWithRadius:0.026];
            screw.position = SCNVector3Make(1.260, sy * 0.78, sz * 0.44);
            screw.eulerAngles = SCNVector3Make(0, 0, -M_PI / 2.0);
            [scene.rootNode addChildNode:screw];
        }
    }

    SCNMaterial *louvreMat = [SCNMaterial new];
    louvreMat.lightingModelName = SCNLightingModelConstant;
    louvreMat.diffuse.contents = [NSColor colorWithCalibratedWhite:0.025 alpha:1];
    for (NSInteger i = 0; i < 6; i++) {
        SCNBox *slotGeo = [SCNBox boxWithWidth:0.008 height:0.013 length:0.40 chamferRadius:0.004];
        slotGeo.materials = @[louvreMat];
        SCNNode *slot = [SCNNode node];
        slot.geometry = slotGeo;
        slot.position = SCNVector3Make(1.259, -0.62 + i * 0.030, 0.0);
        [scene.rootNode addChildNode:slot];
    }

    SCNNode *sideLabel = [OMSceneFactory textNodeWithString:@"ИМП · 1961" size:0.055
                                                      color:[NSColor colorWithCalibratedWhite:0.58 alpha:1]];
    sideLabel.name = @"sideLabel";
    sideLabel.position = SCNVector3Make(1.260, 0.56, 0.0);
    sideLabel.eulerAngles = SCNVector3Make(0, M_PI / 2.0, 0);
    [scene.rootNode addChildNode:sideLabel];

    // Top-case fasteners.
    for (NSInteger sx = -1; sx <= 1; sx += 2) {
        for (NSInteger sz = -1; sz <= 1; sz += 2) {
            SCNNode *screw = [OMSceneFactory screwNodeWithRadius:0.024];
            screw.position = SCNVector3Make(sx * 1.05, 1.112, sz * 0.55);
            [scene.rootNode addChildNode:screw];
        }
    }

    const CGFloat globeX = 0.14;

    // Slightly proud metal trim around the front panel, built as a frame so
    // it never covers the porthole.
    SCNNode *panelTrim = [SCNNode node];
    panelTrim.name = @"panelTrim";
    panelTrim.position = SCNVector3Make(0, 0, 0.7125);
    NSBezierPath *trimPath = [NSBezierPath bezierPathWithRoundedRect:NSMakeRect(-1.2275, -1.0975, 2.455, 2.195)
                                                             xRadius:0.040 yRadius:0.040];
    NSBezierPath *trimInner = [NSBezierPath bezierPathWithRoundedRect:NSMakeRect(-1.20, -1.07, 2.40, 2.14)
                                                              xRadius:0.035 yRadius:0.035];
    [trimPath appendBezierPath:trimInner];
    trimPath.windingRule = NSWindingRuleEvenOdd;
    SCNShape *trimShape = [SCNShape shapeWithPath:trimPath extrusionDepth:0.055];
    trimShape.chamferRadius = 0.004;
    SCNMaterial *trimMat = [SCNMaterial new];
    trimMat.lightingModelName = SCNLightingModelPhysicallyBased;
    trimMat.diffuse.contents = [NSColor colorWithCalibratedRed:0.46 green:0.47 blue:0.45 alpha:1];
    trimMat.metalness.contents = @0.78;
    trimMat.roughness.contents = @0.34;
    trimShape.materials = @[trimMat];
    panelTrim.geometry = trimShape;
    [scene.rootNode addChildNode:panelTrim];

    // --- Front panel with a real circular porthole -----------------------
    _frontPanelNode = [SCNNode node];
    _frontPanelNode.name = @"frontPanel";
    _frontPanelNode.position = SCNVector3Make(0, 0, 0.7325);
    NSBezierPath *panelPath = [NSBezierPath bezierPathWithRoundedRect:NSMakeRect(-1.20, -1.07, 2.40, 2.14)
                                                              xRadius:0.035 yRadius:0.035];
    NSBezierPath *porthole = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(globeX - 0.685,
                                                                              0.18 - 0.685,
                                                                              1.37, 1.37)];
    [panelPath appendBezierPath:porthole];
    panelPath.windingRule = NSWindingRuleEvenOdd;
    SCNShape *panelShape = [SCNShape shapeWithPath:panelPath extrusionDepth:0.0325];
    panelShape.chamferRadius = 0.003;
    SCNMaterial *panelMat = [SCNMaterial new];
    panelMat.lightingModelName = SCNLightingModelPhysicallyBased;
    panelMat.diffuse.contents = [NSColor colorWithCalibratedRed:0.235 green:0.245 blue:0.230 alpha:1];
    panelMat.metalness.contents = @0.45;
    panelMat.roughness.contents = @0.43;
    panelShape.materials = @[panelMat];
    _frontPanelNode.geometry = panelShape;
    [scene.rootNode addChildNode:_frontPanelNode];

    [self buildPanelDecorations];

    // --- Globe, bezel, glass dome ---------------------------------------
    _globeNode = [SCNNode node];
    _globeNode.name = @"globe";
    SCNGeometry *globeGeo = [OMSceneFactory sphereGeometryWithRadius:OMDeviceGlobeRadius
                                                    latitudeSegments:96
                                                   longitudeSegments:144];
    SCNMaterial *gmat = [SCNMaterial new];
    gmat.lightingModelName = SCNLightingModelPhysicallyBased;
    _globeMaterial = gmat;
    [self applyGlobeMapTextureIfNeeded:YES];
    CGImageRef day = [OMMapTextureFactory dayTextureImage];
    if (day) {
        CGImageRef normal = [OMMapTextureFactory normalMapFromDayTexture:day strength:1.8];
        if (normal) {
            gmat.normal.contents = (__bridge id)normal;
            gmat.normal.wrapS = SCNWrapModeRepeat;
            gmat.normal.intensity = 0.90;
            CGImageRelease(normal);
        }
        CGImageRelease(day);
    }
    // No texture mirroring: sphere UVs, the printed route and the orientation
    // matrix below all use the same Earth-fixed longitude convention.
    gmat.diffuse.wrapS = SCNWrapModeRepeat;
    gmat.diffuse.mipFilter = SCNFilterModeLinear;
    gmat.diffuse.maxAnisotropy = 8;
    gmat.metalness.contents = @0.03;
    gmat.roughness.contents = @0.36;
    gmat.specular.contents = [NSColor colorWithWhite:0.12 alpha:1];
    gmat.clearCoat.contents = @0.16;
    gmat.clearCoatRoughness.contents = @0.08;
    globeGeo.materials = @[gmat];
    _globeNode.geometry = globeGeo;
    _globeNode.position = SCNVector3Make(globeX, 0.18, 0.55);
    _globeNode.castsShadow = NO;
    _globeNode.categoryBitMask = 2;
    [scene.rootNode addChildNode:_globeNode];
    [self rebuildRouteTrack];

    // Recessed collar around the globe opening.
    SCNNode *collar = [SCNNode node];
    collar.name = @"bezelCollar";
    SCNTube *collarGeo = [SCNTube tubeWithInnerRadius:0.685
                                         outerRadius:0.745
                                              height:0.14];
    collarGeo.radialSegmentCount = 96;
    SCNMaterial *bronze = [SCNMaterial new];
    bronze.lightingModelName = SCNLightingModelPhysicallyBased;
    bronze.diffuse.contents = [NSColor colorWithCalibratedRed:0.38 green:0.34 blue:0.245 alpha:1];
    bronze.metalness.contents = @0.86;
    bronze.roughness.contents = @0.36;
    collarGeo.materials = @[bronze];
    collar.geometry = collarGeo;
    collar.position = SCNVector3Make(globeX, 0.18, 0.075);
    collar.eulerAngles = SCNVector3Make(M_PI / 2.0, 0, 0);
    [_frontPanelNode addChildNode:collar];

    SCNNode *bezel = [SCNNode node];
    bezel.name = @"bezel";
    SCNTorus *bezelGeo = [SCNTorus torusWithRingRadius:0.715 pipeRadius:0.028];
    bezelGeo.ringSegmentCount = 128;
    bezelGeo.pipeSegmentCount = 24;
    bezelGeo.materials = @[bronze];
    bezel.geometry = bezelGeo;
    bezel.position = SCNVector3Make(globeX, 0.18, 0.150);
    bezel.eulerAngles = SCNVector3Make(M_PI / 2.0, 0, 0);
    [_frontPanelNode addChildNode:bezel];

    // Collar screws around the porthole.
    for (NSInteger i = 0; i < 8; i++) {
        double a = (double)i * M_PI / 4.0 + M_PI / 8.0;
        SCNNode *screw = [OMSceneFactory screwNodeWithRadius:0.018];
        screw.position = SCNVector3Make(globeX + cos(a) * 0.790,
                                        0.18 + sin(a) * 0.790,
                                        0.038);
        screw.eulerAngles = SCNVector3Make(M_PI / 2.0, 0, 0);
        [_frontPanelNode addChildNode:screw];
    }

    _domeNode = [SCNNode node];
    _domeNode.name = @"dome";
    SCNSphere *domeGeo = [SCNSphere sphereWithRadius:OMDeviceGlobeRadius * 1.075];
    domeGeo.segmentCount = 96;
    SCNMaterial *dmat = [SCNMaterial new];
    dmat.lightingModelName = SCNLightingModelConstant;
    dmat.diffuse.contents = [NSColor colorWithCalibratedWhite:0.86 alpha:0.055];
    dmat.transparency = 1.0;
    dmat.writesToDepthBuffer = NO;
    dmat.readsFromDepthBuffer = YES;
    dmat.blendMode = SCNBlendModeAlpha;
    dmat.doubleSided = NO;
    dmat.cullMode = SCNCullBack;
    domeGeo.materials = @[dmat];
    _domeNode.geometry = domeGeo;
    _domeNode.position = SCNVector3Make(globeX, 0.18, 0.55);
    _domeNode.castsShadow = NO;
    [scene.rootNode addChildNode:_domeNode];

    // Fixed crosshair, printed on the front of the dome.
    SCNNode *cross = [SCNNode node];
    cross.name = @"crosshair";
    SCNMaterial *rmat = [SCNMaterial new];
    rmat.lightingModelName = SCNLightingModelConstant;
    rmat.diffuse.contents = [NSColor colorWithCalibratedRed:0.92 green:0.18 blue:0.12 alpha:1];
    rmat.emission.contents = [NSColor colorWithCalibratedRed:0.48 green:0.03 blue:0.01 alpha:1];
    SCNBox *h1 = [SCNBox boxWithWidth:0.26 height:0.006 length:0.004 chamferRadius:0];
    SCNBox *v1 = [SCNBox boxWithWidth:0.006 height:0.26 length:0.004 chamferRadius:0];
    h1.materials = @[rmat];
    v1.materials = @[rmat];
    SCNNode *ch = [SCNNode node]; ch.geometry = h1;
    SCNNode *cv = [SCNNode node]; cv.geometry = v1;
    [cross addChildNode:ch];
    [cross addChildNode:cv];
    cross.position = SCNVector3Make(globeX, 0.18, 0.55 + OMDeviceGlobeRadius * 1.075 + 0.006);
    [scene.rootNode addChildNode:cross];

    // --- Frame + polar axis rod (rotates about the housing axis X) ------
    _frameNode = [SCNNode node];
    _frameNode.name = @"frame";
    _frameNode.position = _globeNode.position;
    SCNNode *rod = [SCNNode node];
    rod.name = @"axisRod";
    SCNCylinder *rodGeo = [SCNCylinder cylinderWithRadius:0.019 height:OMDeviceGlobeRadius * 2.35];
    rodGeo.radialSegmentCount = 24;
    SCNMaterial *steel = [SCNMaterial new];
    steel.lightingModelName = SCNLightingModelPhysicallyBased;
    steel.diffuse.contents = [NSColor colorWithWhite:0.58 alpha:1];
    steel.metalness.contents = @0.88;
    steel.roughness.contents = @0.28;
    steel.emission.contents = [NSColor colorWithWhite:0.10 alpha:1];
    rodGeo.materials = @[steel];
    rod.geometry = rodGeo;
    _axisRodNode = rod;
    [_frameNode addChildNode:rod];

    SCNNode *counterweight = [SCNNode node];
    counterweight.name = @"counterweight";
    SCNSphere *cwGeo = [SCNSphere sphereWithRadius:0.036];
    cwGeo.segmentCount = 24;
    cwGeo.materials = @[steel];
    counterweight.geometry = cwGeo;
    counterweight.position = SCNVector3Make(0, -OMDeviceGlobeRadius * 1.16, 0);
    [_frameNode addChildNode:counterweight];
    [scene.rootNode addChildNode:_frameNode];

    // --- Overlay controls ------------------------------------------------
    _resetButton = OMContrastOverlayButton(OMLoc(@"globus3d.reset"), self,
                                           @selector(resetCamera));
    _resetButton.buttonType = NSButtonTypeMomentaryPushIn;
    [_resetButton setAccessibilityIdentifier:@"resetCameraButton"];
    [view addSubview:_resetButton];

    // A single top-right overlay leaves the dark instrument scene unobstructed.
    [NSLayoutConstraint activateConstraints:@[
        [_resetButton.trailingAnchor constraintEqualToAnchor:view.trailingAnchor constant:-16],
        [_resetButton.topAnchor constraintEqualToAnchor:view.topAnchor constant:16],
        [_resetButton.widthAnchor constraintGreaterThanOrEqualToConstant:76.0],
        [_resetButton.heightAnchor constraintEqualToConstant:26.0],
    ]];

    self.view = view;
}

#pragma mark - Panel details

- (NSImage *)studioBackdropImage {
    NSImage *image = [[NSImage alloc] initWithSize:NSMakeSize(512, 512)];
    [image lockFocus];
    NSGradient *gradient = [[NSGradient alloc] initWithStartingColor:[NSColor colorWithCalibratedRed:0.055 green:0.062 blue:0.078 alpha:1]
                                                        endingColor:[NSColor colorWithCalibratedRed:0.135 green:0.145 blue:0.165 alpha:1]];
    [gradient drawInRect:NSMakeRect(0, 0, 512, 512) angle:90];
    [image unlockFocus];
    return image;
}

- (void)buildPanelDecorations {
    NSColor *labelColor = [NSColor colorWithCalibratedWhite:0.84 alpha:1];
    NSColor *dimColor = [NSColor colorWithCalibratedWhite:0.60 alpha:1];

    SCNNode *title = [OMSceneFactory textNodeWithString:OMLoc(@"globus3d.title") size:0.135 color:labelColor];
    title.name = @"titleText";
    title.position = SCNVector3Make(0, 0.978, 0.035);
    [_frontPanelNode addChildNode:title];

    SCNNode *subtitle = [OMSceneFactory textNodeWithString:OMLoc(@"globus3d.subtitle")
                                                      size:0.028
                                                     color:dimColor];
    subtitle.name = @"subtitleText";
    subtitle.position = SCNVector3Make(0.14, -1.00, 0.035);
    [_frontPanelNode addChildNode:subtitle];

    SCNNode *serial = [OMSceneFactory textNodeWithString:@"№ 1 · 1961" size:0.028 color:dimColor];
    serial.name = @"serialText";
    serial.position = SCNVector3Make(0.95, 0.905, 0.035);
    [_frontPanelNode addChildNode:serial];

    _longitudeText = [self addCounterAtX:-0.88 y:0.47 width:0.50 height:0.16
                                   label:OMLoc(@"globus3d.longitude") labelName:@"longitudeLabel"
                                 initial:@"+000.0" digitsSize:0.100
                                    color:[NSColor colorWithCalibratedWhite:0.96 alpha:1]];
    _latitudeText = [self addCounterAtX:-0.88 y:0.24 width:0.50 height:0.16
                                  label:OMLoc(@"globus3d.latitude") labelName:@"latitudeLabel"
                                initial:@"+000.0" digitsSize:0.100
                                   color:[NSColor colorWithCalibratedWhite:0.96 alpha:1]];
    _orbitText = [self addCounterAtX:0.66 y:-0.83 width:0.62 height:0.18
                               label:OMLoc(@"globus3d.orbits") labelName:@"orbitsLabel"
                             initial:@"00.0" digitsSize:0.130
                                color:[NSColor colorWithCalibratedWhite:0.97 alpha:1]];

    // Separate Э (equatorial longitude) and О (along-orbit) trim knobs,
    // matching the two small knurled knobs under the globe on the real
    // Voskhod panel.
    NSColor *knobColor = [NSColor colorWithCalibratedWhite:0.40 alpha:1];
    SCNNode *equatorMount = [SCNNode node];
    equatorMount.name = @"trimEquatorMount";
    equatorMount.position = SCNVector3Make(-1.00, -0.60, 0.065);
    equatorMount.eulerAngles = SCNVector3Make(M_PI / 2.0, 0, 0);
    _trimEquatorNode = [OMSceneFactory knurledKnobWithRadius:0.105 height:0.075 color:knobColor];
    _trimEquatorNode.name = @"trimEquatorKnob";
    [equatorMount addChildNode:_trimEquatorNode];
    [_frontPanelNode addChildNode:equatorMount];

    SCNNode *orbitMount = [SCNNode node];
    orbitMount.name = @"trimOrbitMount";
    orbitMount.position = SCNVector3Make(-0.76, -0.60, 0.065);
    orbitMount.eulerAngles = SCNVector3Make(M_PI / 2.0, 0, 0);
    _trimOrbitNode = [OMSceneFactory knurledKnobWithRadius:0.105 height:0.075 color:knobColor];
    _trimOrbitNode.name = @"trimOrbitKnob";
    [orbitMount addChildNode:_trimOrbitNode];
    [_frontPanelNode addChildNode:orbitMount];

    SCNNode *knobLabel = [OMSceneFactory textNodeWithString:OMLoc(@"globus3d.correction") size:0.042 color:labelColor];
    knobLabel.name = @"knobLabel";
    knobLabel.position = SCNVector3Make(-0.88, -0.40, 0.035);
    [_frontPanelNode addChildNode:knobLabel];

    SCNNode *equatorLabel = [OMSceneFactory textNodeWithString:OMLoc(@"instrument.trim.equator")
                                                          size:0.052
                                                         color:labelColor];
    equatorLabel.name = @"trimEquatorLabel";
    equatorLabel.position = SCNVector3Make(-1.00, -0.455, 0.035);
    [_frontPanelNode addChildNode:equatorLabel];

    SCNNode *orbitLabel = [OMSceneFactory textNodeWithString:OMLoc(@"instrument.trim.orbit")
                                                       size:0.052
                                                      color:labelColor];
    orbitLabel.name = @"trimOrbitLabel";
    orbitLabel.position = SCNVector3Make(-0.76, -0.455, 0.035);
    [_frontPanelNode addChildNode:orbitLabel];

    SCNNode *knobScale = [OMSceneFactory textNodeWithString:@"−180     0     +180"
                                                       size:0.024
                                                      color:dimColor];
    knobScale.name = @"knobScale";
    knobScale.position = SCNVector3Make(-0.88, -0.82, 0.035);
    [_frontPanelNode addChildNode:knobScale];

    // Corner screws.
    NSArray<NSValue *> *screws = @[
        [NSValue valueWithPoint:NSMakePoint(-1.06, 0.98)],
        [NSValue valueWithPoint:NSMakePoint(1.06, 0.98)],
        [NSValue valueWithPoint:NSMakePoint(-1.06, -0.98)],
        [NSValue valueWithPoint:NSMakePoint(1.06, -0.98)],
    ];
    for (NSValue *v in screws) {
        SCNNode *screw = [OMSceneFactory screwNodeWithRadius:0.032];
        NSPoint p = v.pointValue;
        screw.position = SCNVector3Make(p.x, p.y, 0.035);
        screw.eulerAngles = SCNVector3Make(M_PI / 2.0, 0, 0);
        [_frontPanelNode addChildNode:screw];
    }

    SCNNode *landingLamp = [SCNNode node];
    landingLamp.name = @"landingLamp";
    SCNCylinder *lampGeo = [SCNCylinder cylinderWithRadius:0.032 height:0.012];
    SCNMaterial *lampMat = [SCNMaterial new];
    lampMat.lightingModelName = SCNLightingModelConstant;
    lampMat.diffuse.contents = [NSColor colorWithCalibratedRed:0.18 green:0.55 blue:0.28 alpha:1];
    lampMat.emission.contents = [NSColor colorWithCalibratedRed:0.18 green:0.75 blue:0.35 alpha:1];
    lampGeo.materials = @[lampMat];
    landingLamp.geometry = lampGeo;
    landingLamp.eulerAngles = SCNVector3Make(M_PI / 2.0, 0, 0);
    landingLamp.position = SCNVector3Make(-0.88, 0.08, 0.04);
    [_frontPanelNode addChildNode:landingLamp];

    SCNNode *lampLabel = [OMSceneFactory textNodeWithString:OMLoc(@"globus3d.landing") size:0.028 color:labelColor];
    lampLabel.name = @"landingLabel";
    lampLabel.position = SCNVector3Make(-0.88, 0.035, 0.035);
    [_frontPanelNode addChildNode:lampLabel];

    SCNNode *powerLamp = [SCNNode node];
    powerLamp.name = @"powerLamp";
    SCNCylinder *powerGeo = [SCNCylinder cylinderWithRadius:0.026 height:0.012];
    SCNMaterial *powerMat = [SCNMaterial new];
    powerMat.lightingModelName = SCNLightingModelConstant;
    powerMat.diffuse.contents = [NSColor colorWithCalibratedRed:0.62 green:0.10 blue:0.06 alpha:1];
    powerMat.emission.contents = [NSColor colorWithCalibratedRed:0.90 green:0.16 blue:0.08 alpha:1];
    powerMat.emission.intensity = 0.42;
    powerGeo.materials = @[powerMat];
    powerLamp.geometry = powerGeo;
    powerLamp.eulerAngles = SCNVector3Make(M_PI / 2.0, 0, 0);
    powerLamp.position = SCNVector3Make(-0.88, -0.145, 0.04);
    [_frontPanelNode addChildNode:powerLamp];

    SCNNode *powerLabel = [OMSceneFactory textNodeWithString:OMLoc(@"globus3d.power") size:0.026 color:labelColor];
    powerLabel.name = @"powerLabel";
    powerLabel.position = SCNVector3Make(-0.88, -0.190, 0.035);
    [_frontPanelNode addChildNode:powerLabel];

    SCNNode *maker = [OMSceneFactory textNodeWithString:OMLoc(@"globus3d.madein") size:0.020 color:dimColor];
    maker.name = @"makerText";
    maker.position = SCNVector3Make(0.14, -1.040, 0.035);
    [_frontPanelNode addChildNode:maker];
}

- (void)applyLocalization {
    (void)self.view;   // ensure the scene exists if called before display
    _sceneView.accessibilityLabel = OMLoc(@"globus3d.accessibility");
    [_resetButton setTitle:OMLoc(@"globus3d.reset")];
    [self setTextNamed:@"titleText" string:OMLoc(@"globus3d.title")];
    [self setTextNamed:@"subtitleText" string:OMLoc(@"globus3d.subtitle")];
    [self setTextNamed:@"longitudeLabel" string:OMLoc(@"globus3d.longitude")];
    [self setTextNamed:@"latitudeLabel" string:OMLoc(@"globus3d.latitude")];
    [self setTextNamed:@"orbitsLabel" string:OMLoc(@"globus3d.orbits")];
    [self setTextNamed:@"knobLabel" string:OMLoc(@"globus3d.correction")];
    [self setTextNamed:@"trimEquatorLabel" string:OMLoc(@"instrument.trim.equator")];
    [self setTextNamed:@"trimOrbitLabel" string:OMLoc(@"instrument.trim.orbit")];
    [self setTextNamed:@"landingLabel" string:OMLoc(@"globus3d.landing")];
    [self setTextNamed:@"powerLabel" string:OMLoc(@"globus3d.power")];
    [self setTextNamed:@"makerText" string:OMLoc(@"globus3d.madein")];
}

- (void)setTextNamed:(NSString *)name string:(NSString *)string {
    SCNNode *node = [_sceneView.scene.rootNode childNodeWithName:name recursively:YES];
    if (![node.geometry isKindOfClass:[SCNText class]]) return;
    SCNText *text = (SCNText *)node.geometry;
    text.string = string;
    SCNVector3 min, max;
    if ([text getBoundingBoxMin:&min max:&max]) {
        node.pivot = SCNMatrix4MakeTranslation((min.x + max.x) * 0.5f,
                                               (min.y + max.y) * 0.5f,
                                               0.0f);
    }
}

- (SCNText *)addCounterAtX:(CGFloat)x
                         y:(CGFloat)y
                     width:(CGFloat)w
                    height:(CGFloat)h
                     label:(NSString *)label
                 labelName:(NSString *)labelName
                   initial:(NSString *)initial
                digitsSize:(CGFloat)digitsSize
                     color:(NSColor *)color {
    SCNBox *window = [SCNBox boxWithWidth:w height:h length:0.030 chamferRadius:0.018];
    SCNMaterial *glass = [SCNMaterial new];
    glass.lightingModelName = SCNLightingModelPhysicallyBased;
    glass.diffuse.contents = [NSColor colorWithCalibratedWhite:0.025 alpha:1];
    glass.metalness.contents = @0.1;
    glass.roughness.contents = @0.12;
    glass.emission.contents = [NSColor colorWithCalibratedWhite:0.01 alpha:1];
    window.materials = @[glass];
    SCNNode *windowNode = [SCNNode node];
    windowNode.geometry = window;
    windowNode.position = SCNVector3Make(x, y, 0.036);
    [_frontPanelNode addChildNode:windowNode];

    SCNNode *labelNode = [OMSceneFactory textNodeWithString:label
                                                       size:0.036
                                                      color:[NSColor colorWithCalibratedWhite:0.74 alpha:1]];
    labelNode.name = labelName;
    labelNode.position = SCNVector3Make(x, y + h * 0.5 + 0.030, 0.038);
    [_frontPanelNode addChildNode:labelNode];

    SCNText *digits = [SCNText textWithString:initial extrusionDepth:0.004];
    digits.font = [NSFont monospacedDigitSystemFontOfSize:digitsSize weight:NSFontWeightMedium];
    digits.flatness = 0.08;
    SCNMaterial *digitMat = [SCNMaterial new];
    digitMat.lightingModelName = SCNLightingModelConstant;
    digitMat.diffuse.contents = color;
    digitMat.emission.contents = color;
    digitMat.emission.intensity = 0.35;
    digits.materials = @[digitMat];
    SCNNode *digitNode = [SCNNode node];
    digitNode.name = @"counterDigits";
    digitNode.geometry = digits;
    SCNVector3 min, max;
    if ([digits getBoundingBoxMin:&min max:&max]) {
        digitNode.pivot = SCNMatrix4MakeTranslation((min.x + max.x) * 0.5f,
                                                    (min.y + max.y) * 0.5f,
                                                    0);
    }
    digitNode.position = SCNVector3Make(x, y - 0.005, 0.055);
    [_frontPanelNode addChildNode:digitNode];
    return digits;
}

#pragma mark - Camera

- (void)applyCameraOrbit {
    simd_float3 position = OMGlobusCameraPosition(_cameraYaw, _cameraPitch, _cameraDistance);
    _cameraNode.simdTransform = [OMSceneFactory lookAtFrom:position
                                                       to:OMGlobusCameraTarget()
                                                       up:simd_make_float3(0.0f, 1.0f, 0.0f)];
}

- (void)applyPointerOrbitDelta:(CGPoint)delta {
    _cameraYaw -= (float)delta.x * 0.008f;
    _cameraPitch = MAX(-1.25f, MIN(1.25f, _cameraPitch + (float)delta.y * 0.006f));
    [self applyCameraOrbit];
}

- (void)handleOrbitPan:(NSPanGestureRecognizer *)gesture {
    CGPoint translation = [gesture translationInView:self.sceneView];
    [self applyPointerOrbitDelta:translation];
    [gesture setTranslation:CGPointZero inView:self.sceneView];
}

- (void)resetCamera {
    // Restore the near-front isometric view of the same measured route. Reset the
    // orbit state too, otherwise a later drag snaps back to the old framing
    // instead of continuing here.
    float yaw = 0.0f, pitch = 0.0f, distance = 0.0f;
    OMGlobusDefaultOrbit(&yaw, &pitch, &distance);
    _cameraYaw = yaw;
    _cameraPitch = pitch;
    _cameraDistance = distance;
    [self applyCameraOrbit];
}

- (void)stepSceneAtTime:(NSTimeInterval)time {
    [self renderer:_sceneView updateAtTime:time];
}

#pragma mark - Map texture

// The 2D faceplate regenerates its globe image every draw from the live
// configuration. The inset used to bake Soviet + graticule once at load time,
// so the configuration checkboxes looked broken there. Rebuild the texture
// whenever the map style or graticule option changes.
- (void)applyGlobeMapTextureIfNeeded:(BOOL)force {
    OMGlobusConfiguration *cfg = _engine.globusModel.configuration;
    if (!force && cfg.mapStyle == _appliedMapStyle &&
        cfg.showGraticule == _appliedGraticule) return;

    _appliedMapStyle = cfg.mapStyle;
    _appliedGraticule = cfg.showGraticule;
    CGImageRef map = [OMMapTextureFactory imageForStyle:cfg.mapStyle
                                             graticule:cfg.showGraticule];
    if (map) {
        _globeMaterial.diffuse.contents = (__bridge id)map;
        CGImageRelease(map);
    } else {
        _globeMaterial.diffuse.contents = [NSColor brownColor];
    }
}

#pragma mark - Ground-track print

- (NSString *)routeTrackSignature {
    OMRouteTrack *route = _engine.routeTrack;
    if (!route) return @"";
    return [NSString stringWithFormat:@"%@|%.0f|%lu|%.0f",
            _engine.mission.name, _engine.mission.startDateIntervalSince1970,
            (unsigned long)route.waypoints.count, route.endMET];
}

- (void)rebuildRouteTrack {
    if (_routeTrackNode) [_routeTrackNode removeFromParentNode];
    _routeTrackNode = nil;

    OMRouteTrack *route = _engine.routeTrack;
    if (!route || !_globeNode) {
        _routeTrackSignature = [self routeTrackSignature];
        return;
    }

    NSMutableArray<NSValue *> *points = [NSMutableArray array];
    for (NSValue *v in [route pointsFromMET:route.startMET
                                      toMET:route.endMET
                                stepSeconds:30.0]) {
        OMRoutePoint p;
        [v getValue:&p];
        simd_float3 local = OMGlobusRouteLocalPoint(p);
        OMVec3 q = OMVec3Make(local.x, local.y, local.z);
        [points addObject:[NSValue valueWithBytes:&q objCType:@encode(OMVec3)]];
    }

    SCNGeometry *geometry = [OMSceneFactory lineGeometryWithPoints:points
                                                             color:[NSColor colorWithCalibratedRed:0.2 green:1.0 blue:0.4 alpha:0.95]];
    if (geometry) {
        _routeTrackNode = [SCNNode node];
        _routeTrackNode.name = @"routeTrack";
        _routeTrackNode.geometry = geometry;
        _routeTrackNode.categoryBitMask = 2;
        [_globeNode addChildNode:_routeTrackNode];
    }
    _routeTrackSignature = [self routeTrackSignature];
}

#pragma mark - Per-frame update

- (void)renderer:(id <SCNSceneRenderer>)renderer updateAtTime:(NSTimeInterval)time {
    (void)renderer;
    (void)time;
    OMSimulationEngine *engine = _engine;
    OMGlobusModel *gm = engine.globusModel;

    NSString *routeSignature = [self routeTrackSignature];
    if (![_routeTrackSignature isEqualToString:routeSignature]) {
        [self rebuildRouteTrack];
    }
    [self applyGlobeMapTextureIfNeeded:NO];

    // Globe orientation: M (earth -> device) as the node rotation. The globe
    // node's local frame is Earth-fixed, so world = M * local. The same
    // (latitude, longitude) under the crosshair is used by the 2D instrument
    // and by the Earth scene, so no longitude mirroring is applied here.
    double orientAlpha = gm.frameAngleDeg + (gm.landingMode ? gm.configuration.landingAngleDeg : 0.0);
    OMVec3 rows[3];
    [OMGlobusModel orientationRowsForSubpointLat:gm.displayLatitudeDeg
                                             lon:gm.displayLongitudeDeg
                                  alongOrbitDeg:orientAlpha
                                 inclinationDeg:gm.configuration.inclinationDeg
                                          rows:rows];
    OMVec3 r0 = rows[0], r1 = rows[1], r2 = rows[2];
    simd_float4x4 m;
    m.columns[0] = simd_make_float4((float)r0.x, (float)r1.x, (float)r2.x, 0.0f);
    m.columns[1] = simd_make_float4((float)r0.y, (float)r1.y, (float)r2.y, 0.0f);
    m.columns[2] = simd_make_float4((float)r0.z, (float)r1.z, (float)r2.z, 0.0f);
    simd_float3 center = OMDeviceGlobeCenter();
    m.columns[3] = simd_make_float4(center.x, center.y, center.z, 1.0f);
    _globeNode.simdTransform = m;

    // Frame rotation about the housing axis (X) by the along-orbit angle.
    double alpha = OMDegToRad(gm.frameAngleDeg);
    _frameNode.eulerAngles = SCNVector3Make(alpha, 0, 0);
    double i = OMDegToRad(gm.configuration.inclinationDeg);
    _axisRodNode.eulerAngles = SCNVector3Make(0, 0, -(M_PI / 2.0 - i));

    // Э and О trims: neutral points up, +90° right, −90° left, exactly like
    // the separate calibration knobs on the faceplate. The 3D spacecraft and
    // Earth scene stay on the untrimmed flown track.
    _trimEquatorNode.eulerAngles = SCNVector3Make(0, M_PI - OMDegToRad(engine.equatorTrimDeg), 0);
    _trimOrbitNode.eulerAngles = SCNVector3Make(0, M_PI - OMDegToRad(engine.orbitTrimDeg), 0);

    // Odometer digits.
    NSString *lonStr = [NSString stringWithFormat:@"%+06.1f", gm.longitudeDialDeg];
    NSString *latStr = [NSString stringWithFormat:@"%+06.1f", gm.latitudeDialDeg];
    NSString *orbitStr = [gm orbitDisplayString];
    if (![_lastLongitudeString isEqualToString:lonStr]) {
        _longitudeText.string = lonStr;
        _lastLongitudeString = [lonStr copy];
    }
    if (![_lastLatitudeString isEqualToString:latStr]) {
        _latitudeText.string = latStr;
        _lastLatitudeString = [latStr copy];
    }
    if (![_lastOrbitString isEqualToString:orbitStr]) {
        _orbitText.string = orbitStr;
        _lastOrbitString = [orbitStr copy];
    }
}

@end
