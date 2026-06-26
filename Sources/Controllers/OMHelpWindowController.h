#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Standalone, localized Help window. It explains the playback controls, the
/// three views, and how to create/save a Globus configuration.
@interface OMHelpWindowController : NSWindowController

/// Exposed for tests and accessibility checks.
@property (nonatomic, strong, readonly) NSTextView *helpTextView;

@end

NS_ASSUME_NONNULL_END
