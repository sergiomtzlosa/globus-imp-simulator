#import <AppKit/AppKit.h>
#import "OMSimulationEngine.h"
#import "OMEarthSceneController.h"

NS_ASSUME_NONNULL_BEGIN

// Main window: tabs (Globus 2D with a 3D Globus inset / Vostok & Earth 3D /
// Missions) + shared playback bar (play, speed, scrubber, clock, live mode).
@interface OMWindowController : NSWindowController <NSWindowDelegate, OMSimulationEngineDelegate>

- (instancetype)init;

// Test / integration hooks.
@property (nonatomic, readonly) OMSimulationEngine *engine;
@property (nonatomic, readonly, nullable) NSViewController *currentChild;
@property (nonatomic, readonly) BOOL configurationPanelVisible;
@property (nonatomic, readonly) BOOL globus3DPipVisible;
@property (nonatomic, readonly) BOOL autoTourActive;
- (void)selectTab:(NSInteger)index;
- (void)setConfigurationPanelVisible:(BOOL)visible;
- (void)setConfigurationPanelVisible:(BOOL)visible animated:(BOOL)animated;
- (void)toggleConfigurationPanel:(nullable id)sender;
- (void)setGlobus3DPipVisible:(BOOL)visible;
- (void)startAutoTour;
- (void)stopAutoTour;
- (void)togglePlay:(nullable id)sender;
- (void)advanceAutoTourWithElapsedWallTime:(NSTimeInterval)elapsed;

@end

NS_ASSUME_NONNULL_END
