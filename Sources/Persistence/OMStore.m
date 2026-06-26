#import "OMStore.h"
#import "OMLocalization.h"

#pragma mark - Shared helpers

static NSDictionary *OMJSONFromFile(NSURL *url, NSError **error) {
    NSError *readError = nil;
    NSData *data = [NSData dataWithContentsOfURL:url options:0 error:&readError];
    if (!data) {
        if (error) *error = readError;
        return nil;
    }
    NSError *jsonError = nil;
    id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:&jsonError];
    if (error) *error = jsonError;
    return [obj isKindOfClass:[NSDictionary class]] ? obj : nil;
}

static BOOL OMJSONToFile(NSDictionary *json, NSURL *url, NSError **error) {
    NSError *jsonError = nil;
    NSData *data = [NSJSONSerialization dataWithJSONObject:json options:NSJSONWritingPrettyPrinted error:&jsonError];
    if (!data) {
        if (error) *error = jsonError;
        return NO;
    }
    return [data writeToURL:url options:NSDataWritingAtomic error:error];
}

static NSString *OMEnsureDir(NSString *subpath) {
    NSString *base = [OMRouteStore libraryDirectory];
    NSString *path = [base stringByAppendingPathComponent:subpath];
    [[NSFileManager defaultManager] createDirectoryAtPath:path
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:NULL];
    return path;
}

static NSString *OMRouteFileName(NSString *name) {
    NSString *file = [name stringByReplacingOccurrencesOfString:@"/" withString:@"-"];
    file = [file stringByReplacingOccurrencesOfString:@":" withString:@"-"];
    return [file stringByAppendingPathExtension:@"json"];
}

static NSString *OMConfigurationFileName(NSString *name) {
    NSString *file = [name stringByReplacingOccurrencesOfString:@"/" withString:@"-"];
    file = [file stringByReplacingOccurrencesOfString:@":" withString:@"-"];
    return [file stringByAppendingPathExtension:@"globusconfig"];
}

// Unit/UI tests used to leave "Test route <epoch>.json" files in the user
// library. Hide those artifacts (and the older "Delete selection" rows) from
// the Missions sidebar without deleting any user-authored route.
static BOOL OMIsAutomatedTestRouteName(NSString *name) {
    NSString *key = [[name stringByTrimmingCharactersInSet:
                      [NSCharacterSet whitespaceAndNewlineCharacterSet]] lowercaseString];
    return [key hasPrefix:@"test"] || [key hasPrefix:@"delete selection"]
        || [key hasPrefix:@"тест"];
}

#pragma mark - OMRouteStore

@implementation OMRouteStore

+ (NSString *)libraryDirectory {
    NSArray *dirs = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES);
    NSString *base = dirs.firstObject;
    NSString *path = [base stringByAppendingPathComponent:@"GlobusIMPSimulator"];
    [[NSFileManager defaultManager] createDirectoryAtPath:path
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:NULL];
    return path;
}

+ (NSArray<OMMission *> *)savedRoutes {
    NSString *dir = OMEnsureDir(@"Routes");
    NSMutableArray<OMMission *> *routes = [NSMutableArray array];
    NSArray *files = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:dir error:NULL];
    for (NSString *f in files) {
        if (![f.pathExtension isEqualToString:@"json"]) continue;
        NSDictionary *json = OMJSONFromFile([NSURL fileURLWithPath:[dir stringByAppendingPathComponent:f]], NULL);
        if (!json) continue;
        OMMission *m = [[OMMission alloc] init];
        if ([m loadFromJSON:json] && !OMIsAutomatedTestRouteName(m.name)) {
            [routes addObject:m];
        }
    }
    return routes;
}

+ (BOOL)saveRoute:(OMMission *)route error:(NSError **)error {
    NSString *dir = OMEnsureDir(@"Routes");
    NSURL *url = [NSURL fileURLWithPath:
                  [dir stringByAppendingPathComponent:OMRouteFileName(route.name)]];
    return OMJSONToFile([route jsonRepresentation], url, error);
}

+ (OMMission *)routeNamed:(NSString *)name {
    for (OMMission *m in [self savedRoutes]) {
        if ([m.name isEqualToString:name]) return m;
    }
    return nil;
}

+ (BOOL)deleteRouteNamed:(NSString *)name error:(NSError **)error {
    NSString *dir = OMEnsureDir(@"Routes");
    NSString *path = [dir stringByAppendingPathComponent:OMRouteFileName(name)];
    NSFileManager *fm = [NSFileManager defaultManager];
    if (![fm fileExistsAtPath:path]) {
        if (error) {
            *error = [NSError errorWithDomain:NSCocoaErrorDomain
                                        code:NSFileNoSuchFileError
                                    userInfo:@{NSFilePathErrorKey: path}];
        }
        return NO;
    }
    return [fm removeItemAtPath:path error:error];
}

+ (BOOL)exportRoute:(OMMission *)route toURL:(NSURL *)url error:(NSError **)error {
    return OMJSONToFile([route jsonRepresentation], url, error);
}

+ (OMMission *)routeFromURL:(NSURL *)url error:(NSError **)error {
    NSDictionary *json = OMJSONFromFile(url, error);
    if (!json) return nil;
    OMMission *m = [[OMMission alloc] init];
    if (![m loadFromJSON:json]) return nil;
    return m;
}

@end

#pragma mark - OMConfigStore

// Both saved entries and disk files may be a {name, config} wrapper or a raw
// configuration dictionary. Requiring the two core numbers keeps arbitrary
// JSON from silently resetting every mechanical setting to zero.
static OMGlobusConfiguration *OMConfigurationFromJSON(id json) {
    if (![json isKindOfClass:[NSDictionary class]]) return nil;
    NSDictionary *d = json;
    NSDictionary *configJSON = d[@"config"];
    if (![configJSON isKindOfClass:[NSDictionary class]]) configJSON = d;
    if (![configJSON[@"inclinationDeg"] isKindOfClass:[NSNumber class]] ||
        ![configJSON[@"nominalPeriodMinutes"] isKindOfClass:[NSNumber class]]) {
        return nil;
    }
    OMGlobusConfiguration *config = [[OMGlobusConfiguration alloc] init];
    return [config loadFromJSON:configJSON] ? config : nil;
}

@implementation OMConfigStore

+ (NSArray<NSDictionary *> *)savedConfigurations {
    NSString *dir = OMEnsureDir(@"Configurations");
    NSMutableArray<NSDictionary *> *items = [NSMutableArray array];
    NSArray *files = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:dir error:NULL];
    for (NSString *f in files) {
        NSString *ext = f.pathExtension;
        if (![ext isEqualToString:@"json"] && ![ext isEqualToString:@"globusconfig"]) continue;
        NSDictionary *json = OMJSONFromFile([NSURL fileURLWithPath:[dir stringByAppendingPathComponent:f]], NULL);
        if (!json) continue;
        [items addObject:json];
    }
    [items sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        NSString *an = [a[@"name"] isKindOfClass:[NSString class]] ? a[@"name"] : @"";
        NSString *bn = [b[@"name"] isKindOfClass:[NSString class]] ? b[@"name"] : @"";
        return [an localizedStandardCompare:bn];
    }];
    return items;
}

+ (OMGlobusConfiguration *)configurationNamed:(NSString *)name {
    for (NSDictionary *item in [self savedConfigurations]) {
        if ([item[@"name"] isEqualToString:name]) {
            OMGlobusConfiguration *config = OMConfigurationFromJSON(item);
            if (config) return config;
        }
    }
    return nil;
}

+ (BOOL)saveConfiguration:(OMGlobusConfiguration *)config name:(NSString *)name error:(NSError **)error {
    NSString *savedName = [name stringByTrimmingCharactersInSet:
                           [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (savedName.length == 0) savedName = OMLoc(@"settings.defaultName");
    NSString *dir = OMEnsureDir(@"Configurations");
    NSURL *url = [NSURL fileURLWithPath:
                  [dir stringByAppendingPathComponent:OMConfigurationFileName(savedName)]];
    return OMJSONToFile(@{ @"name": savedName, @"config": [config jsonRepresentation] }, url, error);
}

+ (BOOL)deleteConfigurationNamed:(NSString *)name error:(NSError **)error {
    NSString *dir = OMEnsureDir(@"Configurations");
    NSString *path = [dir stringByAppendingPathComponent:OMConfigurationFileName(name)];
    NSFileManager *fm = [NSFileManager defaultManager];
    if (![fm fileExistsAtPath:path]) {
        if (error) {
            *error = [NSError errorWithDomain:NSCocoaErrorDomain
                                        code:NSFileNoSuchFileError
                                    userInfo:@{NSFilePathErrorKey: path}];
        }
        return NO;
    }
    return [fm removeItemAtPath:path error:error];
}

+ (OMGlobusConfiguration *)configurationFromURL:(NSURL *)url error:(NSError **)error {
    NSError *readError = nil;
    NSDictionary *json = OMJSONFromFile(url, &readError);
    OMGlobusConfiguration *config = OMConfigurationFromJSON(json);
    if (!config) {
        if (error) {
            *error = readError ?: [NSError errorWithDomain:NSCocoaErrorDomain
                                                     code:NSFileReadCorruptFileError
                                                 userInfo:@{NSLocalizedDescriptionKey:
                                                     @"The file does not contain a Globus configuration."}];
        }
        return nil;
    }
    return config;
}

+ (BOOL)exportConfiguration:(OMGlobusConfiguration *)config name:(NSString *)name toURL:(NSURL *)url error:(NSError **)error {
    return OMJSONToFile(@{ @"name": name ?: @"", @"config": [config jsonRepresentation] }, url, error);
}

@end
