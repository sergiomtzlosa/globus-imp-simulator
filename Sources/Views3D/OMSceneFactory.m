#import "OMSceneFactory.h"
#import <CoreGraphics/CoreGraphics.h>
#import <simd/simd.h>

@implementation OMSceneFactory

+ (SCNGeometry *)sphereGeometryWithRadius:(CGFloat)radius
                          latitudeSegments:(NSInteger)latSegs
                         longitudeSegments:(NSInteger)lonSegs {
    NSInteger rows = latSegs + 1, cols = lonSegs + 1;
    NSInteger vcount = rows * cols;
    vector_float3 *verts = (vector_float3 *)malloc(vcount * sizeof(vector_float3));
    vector_float3 *norms = (vector_float3 *)malloc(vcount * sizeof(vector_float3));
    vector_float2 *uvs = (vector_float2 *)malloc(vcount * sizeof(vector_float2));

    for (NSInteger r = 0; r < rows; r++) {
        double phi = (-90.0 + 180.0 * (double)r / (double)(rows - 1)) * M_PI / 180.0; // lat
        double sp = sin(phi), cp = cos(phi);
        // SceneKit samples textures with a top-left origin (Metal convention).
        // Our equirectangular maps store +90° latitude in the top row, so the
        // north pole must be v=0 and the south pole v=1.
        double v = 1.0 - (double)r / (double)(rows - 1);
        for (NSInteger c = 0; c < cols; c++) {
            double lam = (-180.0 + 360.0 * (double)c / (double)(cols - 1)) * M_PI / 180.0; // lon
            NSInteger idx = r * cols + c;
            verts[idx] = simd_make_float3((float)(radius * cp * cos(lam)),
                                     (float)(radius * sp),
                                     (float)(radius * cp * sin(lam)));
            norms[idx] = simd_make_float3((float)(cp * cos(lam)), (float)sp, (float)(cp * sin(lam)));
            uvs[idx] = simd_make_float2((float)((double)c / (double)(cols - 1)), (float)v);
        }
    }

    NSInteger quadCount = latSegs * lonSegs;
    NSInteger triCount = quadCount * 2;
    uint16_t *indices = (uint16_t *)malloc(triCount * 3 * sizeof(uint16_t));
    NSInteger k = 0;
    for (NSInteger r = 0; r < latSegs; r++) {
        for (NSInteger c = 0; c < lonSegs; c++) {
            uint16_t a = (uint16_t)(r * cols + c);
            uint16_t b = (uint16_t)(r * cols + c + 1);
            uint16_t d = (uint16_t)((r + 1) * cols + c);
            uint16_t e = (uint16_t)((r + 1) * cols + c + 1);
            indices[k++] = a; indices[k++] = d; indices[k++] = e;
            indices[k++] = a; indices[k++] = e; indices[k++] = b;
        }
    }

    SCNGeometrySource *vSrc = [SCNGeometrySource geometrySourceWithData:[NSData dataWithBytesNoCopy:verts length:vcount * sizeof(vector_float3) freeWhenDone:YES]
                                                              semantic:SCNGeometrySourceSemanticVertex
                                                           vectorCount:vcount
                                                        floatComponents:YES
                                                      componentsPerVector:3
                                                        bytesPerComponent:sizeof(float)
                                                             dataOffset:0
                                                             dataStride:sizeof(vector_float3)];
    SCNGeometrySource *nSrc = [SCNGeometrySource geometrySourceWithData:[NSData dataWithBytesNoCopy:norms length:vcount * sizeof(vector_float3) freeWhenDone:YES]
                                                              semantic:SCNGeometrySourceSemanticNormal
                                                           vectorCount:vcount
                                                        floatComponents:YES
                                                      componentsPerVector:3
                                                        bytesPerComponent:sizeof(float)
                                                             dataOffset:0
                                                             dataStride:sizeof(vector_float3)];
    SCNGeometrySource *uvSrc = [SCNGeometrySource geometrySourceWithData:[NSData dataWithBytesNoCopy:uvs length:vcount * sizeof(vector_float2) freeWhenDone:YES]
                                                               semantic:SCNGeometrySourceSemanticTexcoord
                                                            vectorCount:vcount
                                                         floatComponents:YES
                                                       componentsPerVector:2
                                                         bytesPerComponent:sizeof(float)
                                                              dataOffset:0
                                                              dataStride:sizeof(vector_float2)];
    NSData *indexData = [NSData dataWithBytes:indices length:triCount * 3 * sizeof(uint16_t)];
    SCNGeometryElement *element = [SCNGeometryElement geometryElementWithData:indexData
                                                                primitiveType:SCNGeometryPrimitiveTypeTriangles
                                                               primitiveCount:triCount
                                                                bytesPerIndex:sizeof(uint16_t)];
    SCNGeometry *geo = [SCNGeometry geometryWithSources:@[vSrc, nSrc, uvSrc] elements:@[element]];
    free(indices);
    return geo;
}

+ (SCNGeometry *)lineGeometryWithPoints:(NSArray<NSValue *> *)points color:(NSColor *)color {
    NSInteger count = points.count;
    if (count < 2) return nil;
    vector_float3 *verts = (vector_float3 *)malloc(count * sizeof(vector_float3));
    for (NSInteger i = 0; i < count; i++) {
        OMVec3 p;
        [points[i] getValue:&p];
        verts[i] = simd_make_float3((float)p.x, (float)p.y, (float)p.z);
    }
    uint16_t *indices = (uint16_t *)malloc((count - 1) * 2 * sizeof(uint16_t));
    for (NSInteger i = 0; i < count - 1; i++) {
        indices[i * 2] = (uint16_t)i;
        indices[i * 2 + 1] = (uint16_t)(i + 1);
    }
    SCNGeometrySource *vSrc = [SCNGeometrySource geometrySourceWithData:[NSData dataWithBytesNoCopy:verts length:count * sizeof(vector_float3) freeWhenDone:YES]
                                                              semantic:SCNGeometrySourceSemanticVertex
                                                           vectorCount:count
                                                        floatComponents:YES
                                                      componentsPerVector:3
                                                        bytesPerComponent:sizeof(float)
                                                             dataOffset:0
                                                             dataStride:sizeof(vector_float3)];
    NSData *indexData = [NSData dataWithBytes:indices length:(count - 1) * 2 * sizeof(uint16_t)];
    SCNGeometryElement *element = [SCNGeometryElement geometryElementWithData:indexData
                                                                primitiveType:SCNGeometryPrimitiveTypeLine
                                                               primitiveCount:count - 1
                                                                bytesPerIndex:sizeof(uint16_t)];
    SCNGeometry *geo = [SCNGeometry geometryWithSources:@[vSrc] elements:@[element]];
    SCNMaterial *mat = [SCNMaterial new];
    mat.lightingModelName = SCNLightingModelConstant;
    mat.diffuse.contents = color;
    geo.materials = @[mat];
    free(indices);
    return geo;
}

+ (SCNNode *)starFieldWithRadius:(CGFloat)radius count:(NSInteger)count {
    vector_float3 *pts = (vector_float3 *)malloc(count * sizeof(vector_float3));
    for (NSInteger i = 0; i < count; i++) {
        double u = ((double)rand() / RAND_MAX) * 2.0 - 1.0;   // cos(theta)
        double a = ((double)rand() / RAND_MAX) * 2.0 * M_PI;
        double s = sqrt(1.0 - u * u);
        pts[i] = simd_make_float3((float)(radius * s * cos(a)), (float)(radius * u), (float)(radius * s * sin(a)));
    }
    SCNGeometrySource *vSrc = [SCNGeometrySource geometrySourceWithData:[NSData dataWithBytesNoCopy:pts length:count * sizeof(vector_float3) freeWhenDone:YES]
                                                              semantic:SCNGeometrySourceSemanticVertex
                                                           vectorCount:count
                                                        floatComponents:YES
                                                      componentsPerVector:3
                                                        bytesPerComponent:sizeof(float)
                                                             dataOffset:0
                                                             dataStride:sizeof(vector_float3)];
    SCNGeometryElement *element = [SCNGeometryElement geometryElementWithData:nil
                                                                primitiveType:SCNGeometryPrimitiveTypePoint
                                                               primitiveCount:count
                                                                bytesPerIndex:0];
    element.pointSize = 1.6;
    element.minimumPointScreenSpaceRadius = 0.6;
    element.maximumPointScreenSpaceRadius = 2.2;
    SCNGeometry *geo = [SCNGeometry geometryWithSources:@[vSrc] elements:@[element]];
    SCNMaterial *mat = [SCNMaterial new];
    mat.lightingModelName = SCNLightingModelConstant;
    mat.diffuse.contents = [NSColor colorWithWhite:0.95 alpha:1];
    geo.materials = @[mat];
    SCNNode *node = [SCNNode node];
    node.geometry = geo;
    return node;
}

static SCNMaterial *OMVostokMaterial(NSColor *color, CGFloat metalness, CGFloat roughness) {
    SCNMaterial *mat = [SCNMaterial new];
    mat.lightingModelName = SCNLightingModelPhysicallyBased;
    mat.diffuse.contents = color;
    mat.metalness.contents = @(metalness);
    mat.roughness.contents = @(roughness);
    mat.specular.contents = [NSColor colorWithWhite:0.55 alpha:1];
    return mat;
}

// Point a cylinder/cone's local +Y axis along an arbitrary direction.
static void OMOrientNodeAlongY(SCNNode *node, simd_float3 direction) {
    simd_float3 up = simd_make_float3(0, 1, 0);
    simd_float3 axis = simd_cross(up, direction);
    float dot = simd_clamp(simd_dot(up, direction), -1.0f, 1.0f);
    if (simd_length(axis) > 1e-5f) {
        node.simdOrientation = simd_quaternion(atan2f(simd_length(axis), dot),
                                               simd_normalize(axis));
    }
}

+ (SCNNode *)vostokNodeWithVisualScale:(CGFloat)scale {
    SCNNode *root = [SCNNode node];
    root.name = @"vostok";

    // Vostok 3KA reference: a 2.3 m spherical descent module strapped to a
    // 2.4 m double-cone instrument module with a TDU retrorocket, cold-gas
    // attitude jets, Vzor sight, ejection hatch and whip antennas. The scene
    // exaggerates the size (~400x) so the craft reads at orbital scale.
    SCNMaterial *white = OMVostokMaterial([NSColor colorWithCalibratedRed:0.84 green:0.84 blue:0.80 alpha:1],
                                          0.14, 0.46);
    SCNMaterial *foil = OMVostokMaterial([NSColor colorWithCalibratedRed:0.68 green:0.50 blue:0.19 alpha:1],
                                         0.88, 0.30);
    SCNMaterial *alu = OMVostokMaterial([NSColor colorWithCalibratedRed:0.66 green:0.68 blue:0.70 alpha:1],
                                        0.86, 0.27);
    SCNMaterial *steel = OMVostokMaterial([NSColor colorWithWhite:0.36 alpha:1], 0.92, 0.25);
    SCNMaterial *dark = OMVostokMaterial([NSColor colorWithWhite:0.13 alpha:1], 0.78, 0.38);
    SCNMaterial *ablative = OMVostokMaterial([NSColor colorWithCalibratedRed:0.21 green:0.15 blue:0.11 alpha:1],
                                             0.06, 0.92);
    SCNMaterial *panelMat = OMVostokMaterial([NSColor colorWithCalibratedRed:0.16 green:0.22 blue:0.27 alpha:1],
                                             0.55, 0.42);

    SCNMaterial *glass = [SCNMaterial new];
    glass.lightingModelName = SCNLightingModelPhysicallyBased;
    glass.diffuse.contents = [NSColor colorWithCalibratedRed:0.04 green:0.11 blue:0.18 alpha:1];
    glass.metalness.contents = @0.25;
    glass.roughness.contents = @0.06;
    glass.emission.contents = [NSColor colorWithCalibratedRed:0.05 green:0.20 blue:0.34 alpha:1];
    glass.emission.intensity = 0.45;

    SCNMaterial *reticle = [SCNMaterial new];
    reticle.lightingModelName = SCNLightingModelConstant;
    reticle.diffuse.contents = [NSColor colorWithCalibratedRed:1.0 green:0.32 blue:0.22 alpha:1];
    reticle.emission.contents = [NSColor colorWithCalibratedRed:0.8 green:0.12 blue:0.06 alpha:1];
    reticle.emission.intensity = 0.6;

    // --- Descent module («шарик») ------------------------------------------
    SCNNode *sphere = [SCNNode node];
    sphere.name = @"descentModule";
    SCNSphere *sphereGeo = [SCNSphere sphereWithRadius:0.075 * scale];
    sphereGeo.segmentCount = 64;
    sphereGeo.materials = @[white];
    sphere.geometry = sphereGeo;
    [root addChildNode:sphere];

    // Ablative heat shield on the Earth-facing side, with a metal retaining ring.
    SCNNode *heatShield = [SCNNode node];
    heatShield.name = @"heatShield";
    SCNCylinder *shieldGeo = [SCNCylinder cylinderWithRadius:0.050 * scale height:0.010 * scale];
    shieldGeo.radialSegmentCount = 48;
    shieldGeo.materials = @[ablative];
    heatShield.geometry = shieldGeo;
    heatShield.position = SCNVector3Make(0, -0.072 * scale, 0);
    [root addChildNode:heatShield];

    SCNTorus *shieldRimGeo = [SCNTorus torusWithRingRadius:0.050 * scale pipeRadius:0.0028 * scale];
    shieldRimGeo.materials = @[steel];
    SCNNode *shieldRim = [SCNNode node];
    shieldRim.geometry = shieldRimGeo;
    shieldRim.eulerAngles = SCNVector3Make(M_PI / 2.0, 0, 0);
    shieldRim.position = SCNVector3Make(0, -0.068 * scale, 0);
    [heatShield addChildNode:shieldRim];

    // Metal straps that hold the heat shield and blanket panels to the sphere.
    SCNNode *straps = [SCNNode node];
    straps.name = @"straps";
    for (NSInteger i = 0; i < 3; i++) {
        SCNTorus *band = [SCNTorus torusWithRingRadius:0.0754 * scale pipeRadius:0.0023 * scale];
        band.ringSegmentCount = 72;
        band.pipeSegmentCount = 8;
        band.materials = @[(i == 0) ? foil : steel];
        SCNNode *bandNode = [SCNNode node];
        bandNode.geometry = band;
        if (i == 0) bandNode.eulerAngles = SCNVector3Make(M_PI / 2.0, 0, 0);
        if (i == 2) bandNode.eulerAngles = SCNVector3Make(0, 0, M_PI / 2.0);
        [straps addChildNode:bandNode];
    }
    [root addChildNode:straps];

    // Vzor optical orientation device in the forward porthole.
    SCNNode *porthole = [SCNNode node];
    porthole.name = @"vzorSight";
    SCNTorus *rim = [SCNTorus torusWithRingRadius:0.023 * scale pipeRadius:0.0032 * scale];
    rim.materials = @[alu];
    SCNNode *rimNode = [SCNNode node];
    rimNode.geometry = rim;
    rimNode.eulerAngles = SCNVector3Make(M_PI / 2.0, 0, 0);
    [porthole addChildNode:rimNode];

    SCNCylinder *glassGeo = [SCNCylinder cylinderWithRadius:0.021 * scale height:0.004 * scale];
    glassGeo.materials = @[glass];
    SCNNode *glassNode = [SCNNode node];
    glassNode.geometry = glassGeo;
    glassNode.eulerAngles = SCNVector3Make(M_PI / 2.0, 0, 0);
    glassNode.position = SCNVector3Make(0, 0, 0.001 * scale);
    [porthole addChildNode:glassNode];

    for (NSInteger i = 0; i < 2; i++) {
        SCNBox *lineGeo = [SCNBox boxWithWidth:(i == 0 ? 0.034 : 0.0014) * scale
                                        height:(i == 0 ? 0.0014 : 0.034) * scale
                                        length:0.001 * scale
                                 chamferRadius:0];
        lineGeo.materials = @[reticle];
        SCNNode *line = [SCNNode node];
        line.geometry = lineGeo;
        line.position = SCNVector3Make(0, 0.014 * scale, 0.0035 * scale);
        [porthole addChildNode:line];
    }
    porthole.position = SCNVector3Make(0, 0.014 * scale, 0.0735 * scale);
    [root addChildNode:porthole];

    // Ejection hatch on the opposite side of the sphere.
    SCNNode *hatch = [SCNNode node];
    hatch.name = @"ejectionHatch";
    SCNTorus *hatchRim = [SCNTorus torusWithRingRadius:0.031 * scale pipeRadius:0.003 * scale];
    hatchRim.materials = @[alu];
    SCNNode *hatchRimNode = [SCNNode node];
    hatchRimNode.geometry = hatchRim;
    hatchRimNode.eulerAngles = SCNVector3Make(M_PI / 2.0, 0, 0);
    [hatch addChildNode:hatchRimNode];
    SCNCylinder *hatchGeo = [SCNCylinder cylinderWithRadius:0.029 * scale height:0.004 * scale];
    hatchGeo.materials = @[dark];
    SCNNode *hatchDisc = [SCNNode node];
    hatchDisc.geometry = hatchGeo;
    hatchDisc.eulerAngles = SCNVector3Make(M_PI / 2.0, 0, 0);
    [hatch addChildNode:hatchDisc];
    hatch.position = SCNVector3Make(0, 0.010 * scale, -0.0730 * scale);
    [root addChildNode:hatch];

    // --- Instrument module: double cone, gold thermal blanket, radiators ---
    SCNNode *module = [SCNNode node];
    module.name = @"instrumentModule";

    SCNCone *lowerGeo = [SCNCone coneWithTopRadius:0.058 * scale
                                      bottomRadius:0.072 * scale
                                            height:0.090 * scale];
    lowerGeo.radialSegmentCount = 48;
    lowerGeo.materials = @[foil];
    SCNNode *lower = [SCNNode node];
    lower.geometry = lowerGeo;
    lower.position = SCNVector3Make(0, 0.125 * scale, 0);
    [module addChildNode:lower];

    SCNCone *upperGeo = [SCNCone coneWithTopRadius:0.031 * scale
                                      bottomRadius:0.058 * scale
                                            height:0.100 * scale];
    upperGeo.radialSegmentCount = 48;
    upperGeo.materials = @[foil];
    SCNNode *upper = [SCNNode node];
    upper.geometry = upperGeo;
    upper.position = SCNVector3Make(0, 0.220 * scale, 0);
    [module addChildNode:upper];

    SCNCylinder *waistGeo = [SCNCylinder cylinderWithRadius:0.060 * scale height:0.022 * scale];
    waistGeo.radialSegmentCount = 48;
    waistGeo.materials = @[alu];
    SCNNode *waist = [SCNNode node];
    waist.geometry = waistGeo;
    waist.position = SCNVector3Make(0, 0.170 * scale, 0);
    [module addChildNode:waist];

    [root addChildNode:module];

    SCNNode *moduleRibs = [SCNNode node];
    moduleRibs.name = @"moduleRibs";
    NSArray<NSArray *> *ribSpecs = @[
        @[@0.101, @0.071], @[@0.170, @0.060], @[@0.225, @0.051],
    ];
    for (NSArray *spec in ribSpecs) {
        SCNTorus *ring = [SCNTorus torusWithRingRadius:[spec[1] doubleValue] * scale
                                           pipeRadius:0.0024 * scale];
        ring.materials = @[steel];
        SCNNode *rn = [SCNNode node];
        rn.geometry = ring;
        rn.position = SCNVector3Make(0, [spec[0] doubleValue] * scale, 0);
        [moduleRibs addChildNode:rn];
    }
    [root addChildNode:moduleRibs];

    SCNNode *radiators = [SCNNode node];
    radiators.name = @"radiators";
    for (NSInteger i = 0; i < 4; i++) {
        double ang = i * M_PI / 2.0;
        SCNBox *panelGeo = [SCNBox boxWithWidth:0.003 * scale
                                         height:0.088 * scale
                                         length:0.044 * scale
                                  chamferRadius:0.001 * scale];
        panelGeo.materials = @[panelMat];
        SCNNode *panel = [SCNNode node];
        panel.geometry = panelGeo;
        panel.position = SCNVector3Make(cos(ang) * 0.061 * scale, 0.165 * scale,
                                        sin(ang) * 0.061 * scale);
        panel.eulerAngles = SCNVector3Make(0, -ang, 0);
        [radiators addChildNode:panel];
    }
    [root addChildNode:radiators];

    // Separation collar and the four umbilical wires that failed to release
    // on Vostok 1.
    SCNNode *separation = [SCNNode node];
    separation.name = @"separationRing";
    SCNCylinder *sepGeo = [SCNCylinder cylinderWithRadius:0.0715 * scale height:0.014 * scale];
    sepGeo.materials = @[dark];
    separation.geometry = sepGeo;
    separation.position = SCNVector3Make(0, 0.080 * scale, 0);
    [root addChildNode:separation];

    SCNNode *umbilicals = [SCNNode node];
    umbilicals.name = @"umbilicals";
    for (NSInteger i = 0; i < 4; i++) {
        double ang = i * M_PI / 2.0 + M_PI / 4.0;
        SCNCylinder *wireGeo = [SCNCylinder cylinderWithRadius:0.0013 * scale height:0.105 * scale];
        wireGeo.materials = @[steel];
        SCNNode *wire = [SCNNode node];
        wire.geometry = wireGeo;
        simd_float3 dir = simd_make_float3((float)(cos(ang) * 0.35), 1.0f,
                                            (float)(sin(ang) * 0.35));
        dir = simd_normalize(dir);
        wire.simdPosition = simd_make_float3((float)(cos(ang) * 0.070 * scale),
                                             0.135 * scale,
                                             (float)(sin(ang) * 0.070 * scale));
        OMOrientNodeAlongY(wire, dir);
        [umbilicals addChildNode:wire];
    }
    [root addChildNode:umbilicals];

    // --- Cold-gas attitude jets -------------------------------------------
    SCNNode *rcs = [SCNNode node];
    rcs.name = @"rcs";
    for (NSInteger i = 0; i < 4; i++) {
        double ang = i * M_PI / 2.0 + M_PI / 4.0;
        simd_float3 dir = simd_normalize(simd_make_float3((float)cos(ang), 0.22f,
                                                          (float)sin(ang)));
        SCNCone *nozzleGeo = [SCNCone coneWithTopRadius:0.009 * scale
                                           bottomRadius:0.002 * scale
                                                 height:0.022 * scale];
        nozzleGeo.materials = @[dark];
        SCNNode *n = [SCNNode node];
        n.geometry = nozzleGeo;
        n.simdPosition = simd_make_float3((float)(cos(ang) * 0.070 * scale),
                                          0.195 * scale,
                                          (float)(sin(ang) * 0.070 * scale));
        OMOrientNodeAlongY(n, dir);
        [rcs addChildNode:n];
    }
    [root addChildNode:rcs];

    // --- TDU retrorocket ---------------------------------------------------
    SCNNode *nozzle = [SCNNode node];
    nozzle.name = @"nozzle";
    SCNCylinder *throatGeo = [SCNCylinder cylinderWithRadius:0.018 * scale height:0.030 * scale];
    throatGeo.materials = @[steel];
    SCNNode *throat = [SCNNode node];
    throat.geometry = throatGeo;
    throat.position = SCNVector3Make(0, 0.275 * scale, 0);
    [nozzle addChildNode:throat];

    SCNCone *bellGeo = [SCNCone coneWithTopRadius:0.052 * scale
                                     bottomRadius:0.018 * scale
                                           height:0.065 * scale];
    bellGeo.radialSegmentCount = 48;
    bellGeo.materials = @[dark];
    SCNNode *bell = [SCNNode node];
    bell.geometry = bellGeo;
    bell.position = SCNVector3Make(0, 0.318 * scale, 0);
    [nozzle addChildNode:bell];
    [root addChildNode:nozzle];

    SCNNode *flame = [SCNNode node];
    SCNCone *flameGeo = [SCNCone coneWithTopRadius:0.036 * scale
                                      bottomRadius:0.006 * scale
                                            height:0.16 * scale];
    SCNMaterial *fire = [SCNMaterial new];
    fire.lightingModelName = SCNLightingModelConstant;
    fire.diffuse.contents = [NSColor colorWithCalibratedRed:1.0 green:0.52 blue:0.10 alpha:0.88];
    fire.emission.contents = [NSColor colorWithCalibratedRed:1.0 green:0.48 blue:0.08 alpha:1];
    fire.blendMode = SCNBlendModeAdd;
    fire.writesToDepthBuffer = NO;
    flameGeo.materials = @[fire];
    flame.geometry = flameGeo;
    flame.position = SCNVector3Make(0, 0.43 * scale, 0);
    flame.name = @"flame";
    flame.hidden = YES;
    [root addChildNode:flame];

    SCNNode *core = [SCNNode node];
    SCNCone *coreGeo = [SCNCone coneWithTopRadius:0.015 * scale
                                     bottomRadius:0.003 * scale
                                           height:0.10 * scale];
    SCNMaterial *coreMat = [SCNMaterial new];
    coreMat.lightingModelName = SCNLightingModelConstant;
    coreMat.diffuse.contents = [NSColor colorWithCalibratedRed:1.0 green:0.95 blue:0.75 alpha:0.95];
    coreMat.emission.contents = [NSColor colorWithCalibratedRed:1.0 green:0.92 blue:0.7 alpha:1];
    coreMat.blendMode = SCNBlendModeAdd;
    coreMat.writesToDepthBuffer = NO;
    coreGeo.materials = @[coreMat];
    core.geometry = coreGeo;
    core.position = SCNVector3Make(0, 0.405 * scale, 0);
    core.name = @"flameCore";
    core.hidden = YES;
    [root addChildNode:core];

    // --- HF whip antennas with red tip beads ------------------------------
    SCNNode *antennae = [SCNNode node];
    antennae.name = @"antennae";
    for (NSInteger i = 0; i < 4; i++) {
        double ang = i * M_PI / 2.0 + M_PI / 4.0;
        simd_float3 dir = simd_normalize(simd_make_float3((float)(cos(ang) * 0.8), -1.0f,
                                                          (float)(sin(ang) * 0.8)));
        SCNCylinder *rodGeo = [SCNCylinder cylinderWithRadius:0.0018 * scale height:0.13 * scale];
        rodGeo.materials = @[steel];
        SCNNode *rod = [SCNNode node];
        rod.geometry = rodGeo;
        rod.simdPosition = dir * (float)(0.145 * scale);
        OMOrientNodeAlongY(rod, dir);
        [antennae addChildNode:rod];

        SCNSphere *tipGeo = [SCNSphere sphereWithRadius:0.0045 * scale];
        tipGeo.materials = @[reticle];
        SCNNode *tip = [SCNNode node];
        tip.geometry = tipGeo;
        tip.simdPosition = dir * (float)(0.215 * scale);
        [antennae addChildNode:tip];
    }
    [root addChildNode:antennae];

    return root;
}

+ (SCNNode *)groundMarkerWithLabel:(NSString *)label color:(NSColor *)color {
    SCNNode *root = [SCNNode node];
    root.name = @"groundMarker";

    SCNNode *cone = [SCNNode node];
    SCNCone *geo = [SCNCone coneWithTopRadius:0.0 bottomRadius:0.045 height:0.12];
    SCNMaterial *mat = [SCNMaterial new];
    mat.lightingModelName = SCNLightingModelConstant;
    mat.diffuse.contents = color;
    mat.emission.contents = color;
    mat.emission.intensity = 0.5;
    geo.materials = @[mat];
    cone.geometry = geo;
    cone.position = SCNVector3Make(0, 0.06, 0);
    cone.name = @"markerCone";
    [root addChildNode:cone];

    SCNNode *textNode = [SCNNode node];
    SCNText *text = [SCNText textWithString:label extrusionDepth:0.0];
    text.font = [NSFont systemFontOfSize:12 weight:NSFontWeightSemibold];
    text.flatness = 0.2;
    SCNMaterial *tmat = [SCNMaterial new];
    tmat.lightingModelName = SCNLightingModelConstant;
    tmat.diffuse.contents = [NSColor whiteColor];
    tmat.emission.contents = [NSColor colorWithWhite:0.85 alpha:1];
    tmat.emission.intensity = 0.3;
    text.materials = @[tmat];
    textNode.geometry = text;
    textNode.position = SCNVector3Make(0, 0.22, 0);
    textNode.scale = SCNVector3Make(0.010, 0.010, 0.010);
    textNode.name = @"markerLabel";
    SCNBillboardConstraint *billboard = [SCNBillboardConstraint billboardConstraint];
    billboard.freeAxes = SCNBillboardAxisAll;
    textNode.constraints = @[billboard];
    [root addChildNode:textNode];
    return root;
}

#pragma mark - Detail helpers

+ (SCNNode *)textNodeWithString:(NSString *)string size:(CGFloat)size color:(NSColor *)color {
    SCNText *text = [SCNText textWithString:string extrusionDepth:size * 0.035];
    text.font = [NSFont systemFontOfSize:size weight:NSFontWeightSemibold];
    text.flatness = 0.08;
    text.chamferRadius = size * 0.006;
    SCNMaterial *mat = [SCNMaterial new];
    mat.lightingModelName = SCNLightingModelConstant;
    mat.diffuse.contents = color;
    mat.emission.contents = color;
    mat.emission.intensity = 0.18;
    mat.doubleSided = YES;
    text.materials = @[mat];

    SCNNode *node = [SCNNode node];
    node.geometry = text;
    node.name = @"text";
    node.castsShadow = NO;
    SCNVector3 min, max;
    if ([text getBoundingBoxMin:&min max:&max]) {
        node.pivot = SCNMatrix4MakeTranslation((min.x + max.x) * 0.5f,
                                               (min.y + max.y) * 0.5f,
                                               0.0f);
    }
    return node;
}

+ (SCNNode *)knurledKnobWithRadius:(CGFloat)radius
                            height:(CGFloat)height
                             color:(NSColor *)color {
    SCNNode *knob = [SCNNode node];
    knob.name = @"knob";

    SCNCylinder *bodyGeo = [SCNCylinder cylinderWithRadius:radius height:height];
    bodyGeo.radialSegmentCount = 64;
    SCNMaterial *mat = [SCNMaterial new];
    mat.lightingModelName = SCNLightingModelPhysicallyBased;
    mat.diffuse.contents = color;
    mat.metalness.contents = @0.85;
    mat.roughness.contents = @0.30;
    bodyGeo.materials = @[mat];
    knob.geometry = bodyGeo;

    SCNNode *knurls = [SCNNode node];
    knurls.name = @"knurls";
    NSInteger count = 28;
    for (NSInteger i = 0; i < count; i++) {
        double a = (double)i * 2.0 * M_PI / (double)count;
        SCNBox *ridgeGeo = [SCNBox boxWithWidth:radius * 0.10
                                         height:height * 0.82
                                         length:radius * 0.075
                                  chamferRadius:radius * 0.012];
        SCNMaterial *rm = [SCNMaterial new];
        rm.lightingModelName = SCNLightingModelPhysicallyBased;
        rm.diffuse.contents = [color blendedColorWithFraction:0.35 ofColor:[NSColor blackColor]] ?: color;
        rm.metalness.contents = @0.9;
        rm.roughness.contents = @0.38;
        ridgeGeo.materials = @[rm];
        SCNNode *ridge = [SCNNode node];
        ridge.geometry = ridgeGeo;
        ridge.position = SCNVector3Make(cos(a) * radius * 0.985, 0, sin(a) * radius * 0.985);
        ridge.eulerAngles = SCNVector3Make(0, M_PI / 2.0 - a, 0);
        [knurls addChildNode:ridge];
    }
    [knob addChildNode:knurls];

    SCNBox *pointerGeo = [SCNBox boxWithWidth:radius * 0.09
                                       height:height * 0.055
                                       length:radius * 0.72
                                chamferRadius:radius * 0.01];
    SCNMaterial *pointerMat = [SCNMaterial new];
    pointerMat.lightingModelName = SCNLightingModelConstant;
    pointerMat.diffuse.contents = [NSColor colorWithCalibratedRed:0.92 green:0.16 blue:0.12 alpha:1];
    pointerMat.emission.contents = [NSColor colorWithCalibratedRed:0.55 green:0.04 blue:0.02 alpha:1];
    pointerGeo.materials = @[pointerMat];
    SCNNode *pointer = [SCNNode node];
    pointer.geometry = pointerGeo;
    pointer.position = SCNVector3Make(0, height * 0.5 + height * 0.02, radius * 0.34);
    pointer.name = @"pointer";
    [knob addChildNode:pointer];

    return knob;
}

+ (SCNNode *)screwNodeWithRadius:(CGFloat)radius {
    SCNNode *screw = [SCNNode node];
    screw.name = @"screw";

    SCNCylinder *headGeo = [SCNCylinder cylinderWithRadius:radius height:radius * 0.42];
    headGeo.radialSegmentCount = 32;
    SCNMaterial *mat = [SCNMaterial new];
    mat.lightingModelName = SCNLightingModelPhysicallyBased;
    mat.diffuse.contents = [NSColor colorWithWhite:0.46 alpha:1];
    mat.metalness.contents = @0.9;
    mat.roughness.contents = @0.3;
    headGeo.materials = @[mat];
    screw.geometry = headGeo;

    SCNBox *slotGeo = [SCNBox boxWithWidth:radius * 1.55
                                    height:radius * 0.10
                                    length:radius * 0.22
                             chamferRadius:radius * 0.02];
    SCNMaterial *slotMat = [SCNMaterial new];
    slotMat.lightingModelName = SCNLightingModelConstant;
    slotMat.diffuse.contents = [NSColor colorWithWhite:0.04 alpha:1];
    slotGeo.materials = @[slotMat];
    SCNNode *slot = [SCNNode node];
    slot.geometry = slotGeo;
    slot.position = SCNVector3Make(0, radius * 0.22, 0);
    slot.eulerAngles = SCNVector3Make(0, 0.45, 0);
    [screw addChildNode:slot];
    return screw;
}

+ (SCNNode *)sunGlowNodeWithRadius:(CGFloat)radius {
    const size_t S = 256;
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(NULL, S, S, 8, S * 4, cs,
                                             (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGImageRef image = NULL;
    if (ctx) {
        CGContextClearRect(ctx, CGRectMake(0, 0, S, S));
        CGFloat comps[16] = {1.0, 1.0, 1.0, 1.0,
                             1.0, 0.92, 0.70, 0.92,
                             1.0, 0.60, 0.20, 0.42,
                             0.8, 0.25, 0.05, 0.0};
        CGFloat locs[4] = {0.0, 0.16, 0.46, 1.0};
        CGGradientRef grad = CGGradientCreateWithColorComponents(cs, comps, locs, 4);
        if (grad) {
            CGPoint c = CGPointMake(S / 2.0, S / 2.0);
            CGContextDrawRadialGradient(ctx, grad, c, 0, c, S / 2.0, 0);
            CGGradientRelease(grad);
        }
        image = CGBitmapContextCreateImage(ctx);
        CGContextRelease(ctx);
    }
    CGColorSpaceRelease(cs);

    SCNNode *node = [SCNNode node];
    node.name = @"sunGlow";
    SCNPlane *plane = [SCNPlane planeWithWidth:radius * 2.0 height:radius * 2.0];
    SCNMaterial *mat = [SCNMaterial new];
    mat.lightingModelName = SCNLightingModelConstant;
    if (image) {
        mat.diffuse.contents = (__bridge id)image;
        CGImageRelease(image);
    } else {
        mat.diffuse.contents = [NSColor orangeColor];
    }
    mat.blendMode = SCNBlendModeAdd;
    mat.writesToDepthBuffer = NO;
    mat.readsFromDepthBuffer = NO;
    mat.doubleSided = YES;
    plane.materials = @[mat];
    node.geometry = plane;
    node.castsShadow = NO;
    SCNBillboardConstraint *billboard = [SCNBillboardConstraint billboardConstraint];
    billboard.freeAxes = SCNBillboardAxisAll;
    node.constraints = @[billboard];
    return node;
}

+ (simd_float4x4)lookAtFrom:(simd_float3)from to:(simd_float3)to up:(simd_float3)up {
    simd_float3 f = simd_normalize(simd_make_float3(to.x - from.x, to.y - from.y, to.z - from.z));
    simd_float3 r = simd_normalize(simd_cross(f, up));
    simd_float3 u = simd_cross(r, f);
    // Column-major node transform: X = right, Y = up, Z = back (-forward),
    // W = position. (Camera and directional light look along local -Z.)
    simd_float4x4 m;
    m.columns[0] = simd_make_float4(r.x, r.y, r.z, 0.0f);
    m.columns[1] = simd_make_float4(u.x, u.y, u.z, 0.0f);
    m.columns[2] = simd_make_float4(-f.x, -f.y, -f.z, 0.0f);
    m.columns[3] = simd_make_float4(from.x, from.y, from.z, 1.0f);
    return m;
}

@end
