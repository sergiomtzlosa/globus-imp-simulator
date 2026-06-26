#import "OMMapTextureFactory.h"
#import <CoreGraphics/CoreGraphics.h>
#import "OMConstants.h"

@implementation OMMapTextureFactory

static CGImageRef OMResourceImage(NSString *name, NSString *extension) {
    NSURL *url = [[NSBundle mainBundle] URLForResource:name withExtension:extension];
    if (!url) return NULL;
    CGImageSourceRef src = CGImageSourceCreateWithURL((__bridge CFURLRef)url, NULL);
    if (!src) return NULL;
    CGImageRef img = CGImageSourceCreateImageAtIndex(src, 0, NULL);
    CFRelease(src);
    return img;
}

+ (nullable CGImageRef)dayTextureImage CF_RETURNS_RETAINED {
    return OMResourceImage(@"earth_day", @"jpg");
}

+ (nullable CGImageRef)nightTextureImage CF_RETURNS_RETAINED {
    return OMResourceImage(@"earth_night", @"png");
}

+ (nullable CGImageRef)cloudTextureImage CF_RETURNS_RETAINED {
    return OMResourceImage(@"earth_clouds", @"png");
}

+ (nullable CGImageRef)normalTextureImage CF_RETURNS_RETAINED {
    return OMResourceImage(@"earth_normal", @"jpg");
}

+ (nullable CGImageRef)specularTextureImage CF_RETURNS_RETAINED {
    return OMResourceImage(@"earth_specular", @"jpg");
}

// Downsample an image to width x height with an RGBA8 context.
static CGImageRef OMResampleRGBA8(CGImageRef src, NSInteger width, NSInteger height) {
    CGContextRef ctx = CGBitmapContextCreate(NULL, width, height, 8, width * 4,
                                             CGColorSpaceCreateDeviceRGB(),
                                             (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    if (!ctx) return NULL;
    CGContextSetInterpolationQuality(ctx, kCGInterpolationHigh);
    CGContextDrawImage(ctx, CGRectMake(0, 0, width, height), src);
    CGImageRef out = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    return out; // RGBA8, big-endian byte order (R,G,B,A in memory)
}

+ (nullable CGImageRef)sovietMapFromDayTexture:(CGImageRef)day
                                    graticule:(BOOL)graticule CF_RETURNS_RETAINED {
    if (!day) return NULL;
    NSInteger w = 2048, h = 1024;
    CGImageRef rgba = OMResampleRGBA8(day, w, h);
    if (!rgba) return NULL;

    CGContextRef ctx = CGBitmapContextCreate(NULL, w, h, 8, w * 4,
                                             CGColorSpaceCreateDeviceRGB(),
                                             (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    if (!ctx) { CGImageRelease(rgba); return NULL; }

    uint8_t *px = (uint8_t *)CGBitmapContextGetData(ctx);
    uint8_t *oceanMask = (uint8_t *)calloc((size_t)(w * h), 1);
    uint8_t *luma = (uint8_t *)calloc((size_t)(w * h), 1);
    if (!oceanMask || !luma) {
        free(oceanMask); free(luma);
        CGContextRelease(ctx);
        CGImageRelease(rgba);
        return NULL;
    }
    CFDataRef srcData = CGDataProviderCopyData(CGImageGetDataProvider(rgba));
    const uint8_t *sp = CFDataGetBytePtr(srcData);

    // 1) Classify each texel and paint an aged Soviet globe palette:
    //    pale blue-green paper oceans, olive/ochre continents, ivory ice.
    for (NSInteger y = 0; y < h; y++) {
        // Bitmap row 0 is the north (top) row of an equirectangular map.
        double lat = 90.0 - ((double)y / (double)(h - 1)) * 180.0;
        double absLat = fabs(lat);
        for (NSInteger x = 0; x < w; x++) {
            CFIndex i = (y * w + x) * 4;
            double r = sp[i] / 255.0, g = sp[i + 1] / 255.0, b = sp[i + 2] / 255.0;
            double lum = 0.299 * r + 0.587 * g + 0.114 * b;
            double maxc = fmax(r, fmax(g, b));
            double minc = fmin(r, fmin(g, b));
            double sat = maxc > 0.0 ? (maxc - minc) / maxc : 0.0;
            double blueDominance = b - fmax(r, g);
            BOOL ocean = (blueDominance > 0.015 && b > 0.06);
            NSInteger idx = y * w + x;
            oceanMask[idx] = ocean ? 1 : 0;
            luma[idx] = (uint8_t)lrint(fmin(255.0, fmax(0.0, lum * 255.0)));

            double R, G, B;
            if (ocean) {
                // Deep ocean is slightly cooler and darker than shelf water.
                double depth = OMSmoothStep(0.0, 0.28, blueDominance);
                R = 0.48 - 0.07 * depth;
                G = 0.60 - 0.05 * depth;
                B = 0.58 - 0.03 * depth;
            } else if (absLat > 64.0 && lum > 0.55 && sat < 0.35) {
                // Permanent polar ice.
                R = 0.91; G = 0.89; B = 0.81;
            } else {
                double t = OMSmoothStep(0.10, 0.60, lum);
                R = 0.52 - 0.14 * t;
                G = 0.45 - 0.15 * t;
                B = 0.26 - 0.10 * t;
                // Preserve a little of the desert warmth and forest green
                // from the source so the continents are not a flat tan.
                double warm = fmax(0.0, r - b) * 0.55;
                double greenness = fmax(0.0, g - r);
                R += warm * 0.20 - greenness * 0.10;
                G += warm * 0.08 + greenness * 0.12;
                B -= greenness * 0.02;
            }
            px[i] = (uint8_t)lrint(fmin(255.0, fmax(0.0, R * 255.0)));
            px[i + 1] = (uint8_t)lrint(fmin(255.0, fmax(0.0, G * 255.0)));
            px[i + 2] = (uint8_t)lrint(fmin(255.0, fmax(0.0, B * 255.0)));
            px[i + 3] = 255;
        }
    }
    CFRelease(srcData);
    CGImageRelease(rgba);

    // 2) Engraved coastline: darken land texels that touch the ocean.
    for (NSInteger y = 0; y < h; y++) {
        for (NSInteger x = 0; x < w; x++) {
            NSInteger idx = y * w + x;
            if (oceanMask[idx]) continue;
            BOOL nearOcean = NO;
            for (NSInteger dy = -1; dy <= 1 && !nearOcean; dy++) {
                NSInteger yy = y + dy;
                if (yy < 0 || yy >= h) continue;
                for (NSInteger dx = -1; dx <= 1; dx++) {
                    NSInteger xx = (x + dx + w) % w;
                    if (oceanMask[yy * w + xx]) { nearOcean = YES; break; }
                }
            }
            if (!nearOcean) continue;
            CFIndex i = idx * 4;
            px[i] = (uint8_t)(px[i] * 0.52);
            px[i + 1] = (uint8_t)(px[i + 1] * 0.48);
            px[i + 2] = (uint8_t)(px[i + 2] * 0.42);
        }
    }

    // 3) Bake a subtle relief hillshade into the land so mountains and
    //    highlands read even when the globe is viewed from a distance.
    for (NSInteger y = 0; y < h; y++) {
        NSInteger ym = MAX(0, y - 1), yp = MIN(h - 1, y + 1);
        for (NSInteger x = 0; x < w; x++) {
            NSInteger idx = y * w + x;
            if (oceanMask[idx]) continue;
            NSInteger xm = (x - 1 + w) % w, xp = (x + 1) % w;
            double dx = ((double)luma[y * w + xp] - (double)luma[y * w + xm]) / 255.0;
            double dy = ((double)luma[yp * w + x] - (double)luma[ym * w + x]) / 255.0;
            double shade = 1.0 + dx * 1.15 + dy * 1.15;
            shade = shade < 0.74 ? 0.74 : (shade > 1.26 ? 1.26 : shade);
            CFIndex i = idx * 4;
            px[i] = (uint8_t)lrint(fmin(255.0, px[i] * shade));
            px[i + 1] = (uint8_t)lrint(fmin(255.0, px[i + 1] * shade));
            px[i + 2] = (uint8_t)lrint(fmin(255.0, px[i + 2] * shade));
        }
    }
    free(oceanMask);
    free(luma);

    // 4) Fine paper grain so the globe is not a flat digital texture.
    for (NSInteger y = 0; y < h; y++) {
        for (NSInteger x = 0; x < w; x++) {
            uint32_t g = (uint32_t)(x * 73856093) ^ (uint32_t)(y * 19349663);
            g ^= g >> 13; g *= 0x5bd1e995u; g ^= g >> 15;
            double n = ((double)(g & 0xFFFF) / 65535.0 - 0.5) * 7.0;
            CFIndex i = (y * w + x) * 4;
            for (NSInteger c = 0; c < 3; c++) {
                double v = (double)px[i + c] + n;
                px[i + c] = (uint8_t)lrint(fmin(255.0, fmax(0.0, v)));
            }
        }
    }

    // 5) Graticule, with a deep-red equator like the orbit reference line.
    if (graticule) {
        CGColorRef grid = [[NSColor colorWithCalibratedWhite:0.20 alpha:0.62] CGColor];
        for (NSInteger lon = -180; lon <= 180; lon += 15) {
            CGFloat x = (CGFloat)((lon + 180.0) / 360.0) * w;
            BOOL major = (lon % 90 == 0);
            CGContextSetStrokeColorWithColor(ctx, grid);
            CGContextSetLineWidth(ctx, major ? 3.0 : 1.1);
            CGContextMoveToPoint(ctx, x, 0);
            CGContextAddLineToPoint(ctx, x, h);
            CGContextStrokePath(ctx);
        }
        for (NSInteger lat = -75; lat <= 75; lat += 15) {
            CGFloat y = (CGFloat)((lat + 90.0) / 180.0) * h;
            BOOL major = (lat == 0);
            CGContextSetStrokeColorWithColor(ctx, grid);
            CGContextSetLineWidth(ctx, major ? 3.0 : 1.1);
            CGContextMoveToPoint(ctx, 0, y);
            CGContextAddLineToPoint(ctx, w, y);
            CGContextStrokePath(ctx);
        }
        CGContextSetStrokeColorWithColor(ctx, [[NSColor colorWithCalibratedRed:0.62 green:0.09 blue:0.05 alpha:0.85] CGColor]);
        CGContextSetLineWidth(ctx, 2.4);
        CGContextMoveToPoint(ctx, 0, h / 2.0);
        CGContextAddLineToPoint(ctx, w, h / 2.0);
        CGContextStrokePath(ctx);
    }

    CGImageRef out = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    return out;
}

+ (nullable CGImageRef)imageForStyle:(NSInteger)style
                        graticule:(BOOL)graticule CF_RETURNS_RETAINED {
    CGImageRef day = [self dayTextureImage];
    if (!day) return NULL;
    if (style == 0 /* OMMapStyleSoviet */) {
        CGImageRef soviet = [self sovietMapFromDayTexture:day graticule:graticule];
        CGImageRelease(day);
        return soviet;
    }
    return day;
}

+ (nullable uint8_t *)rgbaBufferForImage:(CGImageRef)image
                                   width:(NSInteger *)outWidth
                                  height:(NSInteger *)outHeight {
    if (!image) return NULL;
    NSInteger w = 1024, h = 512;
    CGImageRef rgba = OMResampleRGBA8(image, w, h);
    if (!rgba) return NULL;
    CGDataProviderRef provider = CGImageGetDataProvider(rgba);
    CFDataRef data = CGDataProviderCopyData(provider);
    const uint8_t *bytes = CFDataGetBytePtr(data);
    uint8_t *buffer = (uint8_t *)malloc(w * h * 4);
    if (buffer) memcpy(buffer, bytes, w * h * 4);
    CFRelease(data);
    CGImageRelease(rgba);
    if (outWidth) *outWidth = w;
    if (outHeight) *outHeight = h;
    return buffer;
}

#pragma mark - Procedural realism textures

static inline uint32_t OMHashInt(uint32_t x) {
    x ^= x >> 16; x *= 0x7feb352du;
    x ^= x >> 15; x *= 0x846ca68bu;
    x ^= x >> 16;
    return x;
}

static inline double OMHash3(int x, int y, int z) {
    uint32_t h = OMHashInt((uint32_t)x * 374761393u
                         ^ OMHashInt((uint32_t)y * 668265263u)
                         ^ OMHashInt((uint32_t)z * 2246822519u));
    return (double)(h & 0xFFFFFF) / (double)0x1000000;
}

// Trilinear value noise on the unit lattice.
static double OMValueNoise3(double x, double y, double z) {
    int xi = (int)floor(x), yi = (int)floor(y), zi = (int)floor(z);
    double fx = x - xi, fy = y - yi, fz = z - zi;
    double ux = fx * fx * (3 - 2 * fx);
    double uy = fy * fy * (3 - 2 * fy);
    double uz = fz * fz * (3 - 2 * fz);
    double c000 = OMHash3(xi, yi, zi);
    double c100 = OMHash3(xi + 1, yi, zi);
    double c010 = OMHash3(xi, yi + 1, zi);
    double c110 = OMHash3(xi + 1, yi + 1, zi);
    double c001 = OMHash3(xi, yi, zi + 1);
    double c101 = OMHash3(xi + 1, yi, zi + 1);
    double c011 = OMHash3(xi, yi + 1, zi + 1);
    double c111 = OMHash3(xi + 1, yi + 1, zi + 1);
    double x00 = c000 + (c100 - c000) * ux;
    double x10 = c010 + (c110 - c010) * ux;
    double x01 = c001 + (c101 - c001) * ux;
    double x11 = c011 + (c111 - c011) * ux;
    double y0 = x00 + (x10 - x00) * uy;
    double y1 = x01 + (x11 - x01) * uy;
    return y0 + (y1 - y0) * uz;
}

static double OMFBM3(double x, double y, double z, int octaves) {
    double sum = 0, amp = 0.5, freq = 1.0, norm = 0;
    for (int i = 0; i < octaves; i++) {
        sum += amp * OMValueNoise3(x * freq, y * freq, z * freq);
        norm += amp;
        amp *= 0.5;
        freq *= 2.0;
    }
    return norm > 0 ? sum / norm : 0;
}

+ (nullable CGImageRef)nightLightsFromDayTexture:(CGImageRef)day CF_RETURNS_RETAINED {
    if (!day) return NULL;
    NSInteger w = 1024, h = 512;
    CGImageRef rgba = OMResampleRGBA8(day, w, h);
    if (!rgba) return NULL;
    CGContextRef ctx = CGBitmapContextCreate(NULL, w, h, 8, w * 4,
                                             CGColorSpaceCreateDeviceRGB(),
                                             (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    if (!ctx) { CGImageRelease(rgba); return NULL; }
    uint8_t *px = (uint8_t *)CGBitmapContextGetData(ctx);
    CFDataRef srcData = CGDataProviderCopyData(CGImageGetDataProvider(rgba));
    const uint8_t *sp = CFDataGetBytePtr(srcData);

    for (NSInteger y = 0; y < h; y++) {
        // Bitmap row 0 is the north (top) row of an equirectangular map.
        double lat = 90.0 - ((double)y / (double)(h - 1)) * 180.0;
        double phi = OMDegToRad(lat);
        for (NSInteger x = 0; x < w; x++) {
            const uint8_t *s = sp + (y * w + x) * 4;
            double r = s[0] / 255.0, g = s[1] / 255.0, b = s[2] / 255.0;
            double brightness = fmax(r, fmax(g, b));
            BOOL ocean = (b > r * 1.12 && b > g * 1.05);
            uint8_t *p = px + (y * w + x) * 4;
            p[0] = p[1] = p[2] = 0;
            p[3] = 255;
            if (ocean || brightness < 0.05 || lat < -60.0) continue;

            double lon = ((double)x / (double)(w - 1)) * 360.0 - 180.0;
            double lam = OMDegToRad(lon);
            double cx = cos(phi) * cos(lam), cy = sin(phi), cz = cos(phi) * sin(lam);
            // City clusters: high-frequency noise on the sphere + broad mask.
            double cluster = OMFBM3(cx * 26.0 + 11.0, cy * 26.0 + 3.0, cz * 26.0 + 7.0, 4);
            double region = OMFBM3(cx * 3.2 + 41.0, cy * 3.2, cz * 3.2 + 5.0, 3);
            double city = OMSmoothStep(0.52, 0.74, cluster) * OMSmoothStep(0.38, 0.62, region);
            double intensity = city * (0.30 + 0.85 * brightness);
            if (intensity < 0.02) continue;
            if (intensity > 1.0) intensity = 1.0;
            // Warm sodium-vapour / tungsten palette.
            p[0] = (uint8_t)(255 * intensity);
            p[1] = (uint8_t)(198 * intensity);
            p[2] = (uint8_t)(118 * intensity);
        }
    }
    CFRelease(srcData);
    CGImageRelease(rgba);
    CGImageRef out = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    return out;
}

+ (nullable CGImageRef)oceanSpecularMaskFromDayTexture:(CGImageRef)day CF_RETURNS_RETAINED {
    if (!day) return NULL;
    NSInteger w = 1024, h = 512;
    CGImageRef rgba = OMResampleRGBA8(day, w, h);
    if (!rgba) return NULL;
    CGContextRef ctx = CGBitmapContextCreate(NULL, w, h, 8, w * 4,
                                             CGColorSpaceCreateDeviceRGB(),
                                             (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    if (!ctx) { CGImageRelease(rgba); return NULL; }
    uint8_t *px = (uint8_t *)CGBitmapContextGetData(ctx);
    CFDataRef srcData = CGDataProviderCopyData(CGImageGetDataProvider(rgba));
    const uint8_t *sp = CFDataGetBytePtr(srcData);
    for (NSInteger i = 0; i < w * h; i++) {
        const uint8_t *s = sp + i * 4;
        double r = s[0] / 255.0, g = s[1] / 255.0, b = s[2] / 255.0;
        BOOL ocean = (b > r * 1.10 && b > g * 1.04);
        uint8_t v = ocean ? 255 : 24;
        uint8_t *p = px + i * 4;
        p[0] = p[1] = p[2] = v;
        p[3] = 255;
    }
    CFRelease(srcData);
    CGImageRelease(rgba);
    CGImageRef out = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    return out;
}

+ (nullable CGImageRef)normalMapFromDayTexture:(CGImageRef)day
                                      strength:(CGFloat)strength CF_RETURNS_RETAINED {
    if (!day) return NULL;
    NSInteger w = 1024, h = 512;
    CGImageRef rgba = OMResampleRGBA8(day, w, h);
    if (!rgba) return NULL;
    CFDataRef srcData = CGDataProviderCopyData(CGImageGetDataProvider(rgba));
    const uint8_t *sp = CFDataGetBytePtr(srcData);
    uint8_t *luma = (uint8_t *)malloc((size_t)(w * h));
    if (!luma) { CFRelease(srcData); CGImageRelease(rgba); return NULL; }
    for (NSInteger i = 0; i < w * h; i++) {
        const uint8_t *s = sp + i * 4;
        luma[i] = (uint8_t)(0.299 * s[0] + 0.587 * s[1] + 0.114 * s[2]);
    }
    CFRelease(srcData);
    CGImageRelease(rgba);

    CGContextRef ctx = CGBitmapContextCreate(NULL, w, h, 8, w * 4,
                                             CGColorSpaceCreateDeviceRGB(),
                                             (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    if (!ctx) { free(luma); return NULL; }
    uint8_t *px = (uint8_t *)CGBitmapContextGetData(ctx);
    for (NSInteger y = 0; y < h; y++) {
        NSInteger ym = MAX(0, y - 1), yp = MIN(h - 1, y + 1);
        for (NSInteger x = 0; x < w; x++) {
            NSInteger xm = (x - 1 + w) % w, xp = (x + 1) % w;
            double dx = ((double)luma[y * w + xp] - (double)luma[y * w + xm]) / 255.0;
            double dy = ((double)luma[yp * w + x] - (double)luma[ym * w + x]) / 255.0;
            double nx = -dx * strength;
            double ny = -dy * strength;
            double nz = 1.0;
            double inv = 1.0 / sqrt(nx * nx + ny * ny + nz * nz);
            nx *= inv; ny *= inv; nz *= inv;
            uint8_t *p = px + (y * w + x) * 4;
            p[0] = (uint8_t)round((nx * 0.5 + 0.5) * 255.0);
            p[1] = (uint8_t)round((ny * 0.5 + 0.5) * 255.0);
            p[2] = (uint8_t)round((nz * 0.5 + 0.5) * 255.0);
            p[3] = 255;
        }
    }
    free(luma);
    CGImageRef out = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    return out;
}

+ (nullable CGImageRef)cloudTexture CF_RETURNS_RETAINED {
    NSInteger w = 1024, h = 512;
    CGContextRef ctx = CGBitmapContextCreate(NULL, w, h, 8, w * 4,
                                             CGColorSpaceCreateDeviceRGB(),
                                             (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    if (!ctx) return NULL;
    uint8_t *px = (uint8_t *)CGBitmapContextGetData(ctx);
    for (NSInteger y = 0; y < h; y++) {
        // Bitmap row 0 is the north (top) row of an equirectangular map.
        double lat = 90.0 - ((double)y / (double)(h - 1)) * 180.0;
        double phi = OMDegToRad(lat);
        for (NSInteger x = 0; x < w; x++) {
            double lon = ((double)x / (double)(w - 1)) * 360.0 - 180.0;
            double lam = OMDegToRad(lon);
            double cx = cos(phi) * cos(lam), cy = sin(phi), cz = cos(phi) * sin(lam);
            // Two octave sets: broad bands + billowy detail, sampled on the
            // sphere so the texture wraps without a seam.
            double bands = OMFBM3(cx * 2.6 + 7.0, cy * 2.6 + 1.0, cz * 2.6 + 3.0, 3);
            double detail = OMFBM3(cx * 9.0 + 19.0, cy * 9.0 + 4.0, cz * 9.0 + 11.0, 5);
            double n = bands * 0.62 + detail * 0.38;
            double a = OMSmoothStep(0.50, 0.68, n);
            // Thin the cloud deck near the poles slightly.
            a *= 0.75 + 0.25 * cos(phi);
            uint8_t *p = px + (y * w + x) * 4;
            p[0] = p[1] = p[2] = 255;
            p[3] = (uint8_t)(a * 235.0);
        }
    }
    CGImageRef out = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    return out;
}

+ (nullable CGImageRef)studioEnvironmentImage CF_RETURNS_RETAINED {
    NSInteger w = 1024, h = 512;
    CGContextRef ctx = CGBitmapContextCreate(NULL, w, h, 8, w * 4,
                                             CGColorSpaceCreateDeviceRGB(),
                                             (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    if (!ctx) return NULL;
    // Broad studio backdrop: bright enough for PBR metal to read as metal
    // rather than black. This image is only used by the Globus 3D scene.
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGFloat baseComponents[16] = {0.045, 0.050, 0.060, 1.0,
                                  0.150, 0.160, 0.180, 1.0,
                                  0.220, 0.230, 0.250, 1.0,
                                  0.110, 0.120, 0.140, 1.0};
    CGFloat baseLocs[4] = {0.0, 0.45, 0.78, 1.0};
    CGGradientRef base = CGGradientCreateWithColorComponents(cs, baseComponents, baseLocs, 4);
    CGContextDrawLinearGradient(ctx, base, CGPointMake(0, 0), CGPointMake(0, h), 0);
    CGGradientRelease(base);

    // Large warm key softbox (upper left).
    CGFloat warmComponents[8] = {1.0, 0.90, 0.74, 1.0, 1.0, 0.88, 0.70, 0.0};
    CGGradientRef warm = CGGradientCreateWithColorComponents(cs, warmComponents, NULL, 2);
    CGContextDrawRadialGradient(ctx, warm,
                                CGPointMake(w * 0.27, h * 0.76), 0,
                                CGPointMake(w * 0.27, h * 0.76), w * 0.40,
                                kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation);
    CGGradientRelease(warm);

    // Large cool fill (right).
    CGFloat coolComponents[8] = {0.62, 0.78, 1.0, 0.9, 0.60, 0.76, 1.0, 0.0};
    CGGradientRef cool = CGGradientCreateWithColorComponents(cs, coolComponents, NULL, 2);
    CGContextDrawRadialGradient(ctx, cool,
                                CGPointMake(w * 0.78, h * 0.58), 0,
                                CGPointMake(w * 0.78, h * 0.58), w * 0.32,
                                kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation);
    CGGradientRelease(cool);

    // Soft frontal scrim so panel faces pick up an even sheen.
    CGFloat frontComponents[8] = {0.80, 0.84, 0.90, 0.55, 0.72, 0.78, 0.86, 0.0};
    CGGradientRef front = CGGradientCreateWithColorComponents(cs, frontComponents, NULL, 2);
    CGContextDrawRadialGradient(ctx, front,
                                CGPointMake(w * 0.52, h * 0.38), 0,
                                CGPointMake(w * 0.52, h * 0.38), w * 0.55,
                                kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation);
    CGGradientRelease(front);

    // Warm floor bounce.
    CGFloat floorComponents[8] = {0.38, 0.32, 0.26, 0.7, 0.30, 0.26, 0.22, 0.0};
    CGGradientRef floor = CGGradientCreateWithColorComponents(cs, floorComponents, NULL, 2);
    CGContextDrawRadialGradient(ctx, floor,
                                CGPointMake(w * 0.5, h * 0.04), 0,
                                CGPointMake(w * 0.5, h * 0.04), w * 0.55,
                                kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation);
    CGGradientRelease(floor);
    CGColorSpaceRelease(cs);

    // Faint pin points for reflection interest.
    uint32_t seed = 0x51ED270Bu;
    for (NSInteger i = 0; i < 220; i++) {
        seed = OMHashInt(seed + (uint32_t)i);
        CGFloat x = (CGFloat)(seed & 0x3FF) / 1023.0 * w;
        CGFloat y = (CGFloat)((seed >> 10) & 0x1FF) / 511.0 * h;
        CGFloat a = 0.05 + 0.22 * (CGFloat)((seed >> 19) & 0xFF) / 255.0;
        CGContextSetRGBFillColor(ctx, 1, 1, 1, a);
        CGContextFillRect(ctx, CGRectMake(x, y, 1.5, 1.5));
    }

    CGImageRef out = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    return out;
}

+ (nullable CGImageRef)castMetalRoughnessTexture CF_RETURNS_RETAINED {
    NSInteger w = 512, h = 512;
    CGContextRef ctx = CGBitmapContextCreate(NULL, w, h, 8, w * 4,
                                             CGColorSpaceCreateDeviceRGB(),
                                             (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    if (!ctx) return NULL;
    uint8_t *px = (uint8_t *)CGBitmapContextGetData(ctx);
    for (NSInteger y = 0; y < h; y++) {
        for (NSInteger x = 0; x < w; x++) {
            double broad = OMFBM3((double)x * 0.022, (double)y * 0.022, 13.7, 4);
            double fine = OMFBM3((double)x * 0.110 + 31.0, (double)y * 0.110 + 7.0, 5.1, 2);
            double v = 0.44 + (broad - 0.5) * 0.20 + (fine - 0.5) * 0.07;
            // A few faint handling marks.
            double mark = sin((double)x * 0.013 + (double)y * 0.0041 + 1.7);
            if (mark > 0.9993) v -= 0.10;
            v = v < 0.05 ? 0.05 : (v > 0.95 ? 0.95 : v);
            uint8_t *p = px + (y * w + x) * 4;
            p[0] = p[1] = p[2] = (uint8_t)(v * 255.0);
            p[3] = 255;
        }
    }
    CGImageRef out = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    return out;
}

+ (nullable CGImageRef)brushedMetalTexture CF_RETURNS_RETAINED {
    NSInteger w = 512, h = 512;
    CGContextRef ctx = CGBitmapContextCreate(NULL, w, h, 8, w * 4,
                                             CGColorSpaceCreateDeviceRGB(),
                                             (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    if (!ctx) return NULL;
    uint8_t *px = (uint8_t *)CGBitmapContextGetData(ctx);
    uint32_t seed = 0x1BADC0DEu;
    // Per-row base tone with fine horizontal streaks.
    for (NSInteger y = 0; y < h; y++) {
        double base = 0.44 + 0.10 * sin((double)y * 0.11) + 0.03 * sin((double)y * 1.7);
        for (NSInteger x = 0; x < w; x++) {
            seed = OMHashInt(seed + 1);
            double grain = ((double)(seed & 0xFF) / 255.0 - 0.5) * 0.08;
            double streak = 0.035 * sin((double)x * 0.35 + (double)y * 7.0);
            double v = base + grain + streak;
            v = v < 0 ? 0 : (v > 1 ? 1 : v);
            uint8_t *p = px + (y * w + x) * 4;
            p[0] = p[1] = p[2] = (uint8_t)(v * 255.0);
            p[3] = 255;
        }
    }
    CGImageRef out = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    return out;
}

@end
