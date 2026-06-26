#import <SceneKit/SceneKit.h>
#import <AppKit/AppKit.h>
#import "OMConstants.h"

NS_ASSUME_NONNULL_BEGIN

// Procedural SceneKit geometry helpers.
// Earth-fixed coordinate convention shared with the Core math:
//   x -> lon 0 (Greenwich), y -> north pole, z -> lon 90E.
// Scene mapping (proper rotation): sceneX = eciX, sceneY = eciZ, sceneZ = -eciY.
@interface OMSceneFactory : NSObject

// UV sphere with explicit equirectangular texture mapping
// (u = (lon+180)/360, v = (90-lat)/180, matching SceneKit's top-left V origin)
// — deterministic, unlike SCNSphere.
+ (SCNGeometry *)sphereGeometryWithRadius:(CGFloat)radius
                          latitudeSegments:(NSInteger)latSegs
                         longitudeSegments:(NSInteger)lonSegs;

// Line geometry from OMVec3 points (NSValue-encoded), rendered unlit.
+ (SCNGeometry *)lineGeometryWithPoints:(NSArray<NSValue *> *)points color:(NSColor *)color;

// Random star field (point cloud).
+ (SCNNode *)starFieldWithRadius:(CGFloat)radius count:(NSInteger)count;

// Procedural Vostok 3KA (descent sphere + instrument module + retro nozzle).
// Rendered much larger than true scale; -Y points at the planet (nadir).
+ (SCNNode *)vostokNodeWithVisualScale:(CGFloat)scale;

// Small marker cone + label for ground sites.
+ (SCNNode *)groundMarkerWithLabel:(NSString *)label color:(NSColor *)color;

// --- Detail helpers ------------------------------------------------------

// Flat extruded text for engraved panel labels and dial digits.
+ (SCNNode *)textNodeWithString:(NSString *)string size:(CGFloat)size color:(NSColor *)color;

// Knurled control knob with a pointer mark.
+ (SCNNode *)knurledKnobWithRadius:(CGFloat)radius
                            height:(CGFloat)height
                             color:(NSColor *)color;

// Slotted panel screw.
+ (SCNNode *)screwNodeWithRadius:(CGFloat)radius;

// Additive sun glow billboard.
+ (SCNNode *)sunGlowNodeWithRadius:(CGFloat)radius;

// Look-at transform helper.
+ (simd_float4x4)lookAtFrom:(simd_float3)from to:(simd_float3)to up:(simd_float3)up;

@end

NS_ASSUME_NONNULL_END
