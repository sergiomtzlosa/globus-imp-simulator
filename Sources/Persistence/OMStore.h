#import <Foundation/Foundation.h>
#import "OMMission.h"
#import "OMGlobusConfiguration.h"

NS_ASSUME_NONNULL_BEGIN

// Save/load missions (routes) and globus configurations as JSON in
// ~/Library/Application Support/GlobusIMPSimulator/{Routes,Configurations},
// plus import/export via NSOpenPanel/NSSavePanel.
@interface OMRouteStore : NSObject

+ (NSString *)libraryDirectory;
+ (NSArray<OMMission *> *)savedRoutes;
+ (BOOL)saveRoute:(OMMission *)route error:(NSError **)error;
+ (OMMission *)routeNamed:(NSString *)name;
+ (BOOL)deleteRouteNamed:(NSString *)name error:(NSError **)error;

+ (BOOL)exportRoute:(OMMission *)route toURL:(NSURL *)url error:(NSError **)error;
+ (nullable OMMission *)routeFromURL:(NSURL *)url error:(NSError **)error;

@end

@interface OMConfigStore : NSObject

+ (NSArray<NSDictionary *> *)savedConfigurations;   // [{name, config:{...}}]
+ (nullable OMGlobusConfiguration *)configurationNamed:(NSString *)name;
+ (BOOL)saveConfiguration:(OMGlobusConfiguration *)config name:(NSString *)name error:(NSError **)error;
+ (BOOL)deleteConfigurationNamed:(NSString *)name error:(NSError **)error;

// Accepts either an exported {name, config} wrapper or a raw config JSON file.
+ (nullable OMGlobusConfiguration *)configurationFromURL:(NSURL *)url error:(NSError **)error;
+ (BOOL)exportConfiguration:(OMGlobusConfiguration *)config name:(NSString *)name toURL:(NSURL *)url error:(NSError **)error;

@end

NS_ASSUME_NONNULL_END
