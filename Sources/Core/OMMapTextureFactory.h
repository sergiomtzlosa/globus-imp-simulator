#import <AppKit/AppKit.h>
#import <CoreGraphics/CoreGraphics.h>

NS_ASSUME_NONNULL_BEGIN

// Builds the globe map textures:
//  - "modern": the bundled NASA Blue Marble day texture
//  - "soviet": a duotone paper/olive map with graticule, like the printed
//    map on the real Globus (generated in code from the day texture)
@interface OMMapTextureFactory : NSObject

// Returns the source day texture bundled with the app (equirectangular).
+ (nullable CGImageRef)dayTextureImage CF_RETURNS_RETAINED;

// NASA-derived equirectangular maps used by the 3D Earth. Each returns NULL
// when the bundled resource is missing so callers can fall back to procedural
// textures without interrupting the scene.
+ (nullable CGImageRef)nightTextureImage CF_RETURNS_RETAINED;
+ (nullable CGImageRef)cloudTextureImage CF_RETURNS_RETAINED;
+ (nullable CGImageRef)normalTextureImage CF_RETURNS_RETAINED;
+ (nullable CGImageRef)specularTextureImage CF_RETURNS_RETAINED;

// Soviet-style duotone globe map with optional graticule.
+ (nullable CGImageRef)sovietMapFromDayTexture:(CGImageRef)day
                                    graticule:(BOOL)graticule CF_RETURNS_RETAINED;

// Texture for the requested built-in style (0 Soviet, otherwise modern).
+ (nullable CGImageRef)imageForStyle:(NSInteger)style
                        graticule:(BOOL)graticule CF_RETURNS_RETAINED;

// --- Realism helpers -----------------------------------------------------

// Warm city lights on the land masses, black elsewhere (emission map for the
// night side of the 3D Earth). Deterministic, generated from the day texture.
+ (nullable CGImageRef)nightLightsFromDayTexture:(CGImageRef)day CF_RETURNS_RETAINED;

// Ocean-only specular mask (white ocean, black land) for the 3D Earth.
+ (nullable CGImageRef)oceanSpecularMaskFromDayTexture:(CGImageRef)day CF_RETURNS_RETAINED;

// Tangent-space normal map derived from terrain luminance, for surface relief.
+ (nullable CGImageRef)normalMapFromDayTexture:(CGImageRef)day
                                     strength:(CGFloat)strength CF_RETURNS_RETAINED;

// Procedural cloud layer with alpha (white clouds, transparent sky).
// Seam-free: the noise is sampled on the sphere.
+ (nullable CGImageRef)cloudTexture CF_RETURNS_RETAINED;

// Equirectangular studio environment used for PBR metal/glass reflections.
+ (nullable CGImageRef)studioEnvironmentImage CF_RETURNS_RETAINED;

// Fine horizontal brushed-metal grain (grayscale).
+ (nullable CGImageRef)brushedMetalTexture CF_RETURNS_RETAINED;

// Low-contrast cast-metal roughness variation (grayscale, tileable).
+ (nullable CGImageRef)castMetalRoughnessTexture CF_RETURNS_RETAINED;

// Extract a fast RGBA byte buffer (8 bits per component) for the 2D sampler.
// Caller frees with free(); returns 0 and fills sizes on failure.
+ (nullable uint8_t *)rgbaBufferForImage:(CGImageRef)image
                                   width:(NSInteger *)outWidth
                                  height:(NSInteger *)outHeight;

@end

NS_ASSUME_NONNULL_END
