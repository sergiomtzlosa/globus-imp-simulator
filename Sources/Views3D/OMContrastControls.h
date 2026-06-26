#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

// High-contrast cells for overlay controls drawn over dark 3D scenes.
// Unselected: white text/border on black. Selected or pressed: black text on
// white. Both cells keep the standard AppKit target/action and accessibility
// behavior; only their drawing is customized.
@interface OMContrastSegmentedCell : NSSegmentedCell
@end

@interface OMContrastButtonCell : NSButtonCell
// Defaults to 5.0 for a rounded inset-style button. Set to 0 for a square
// bezel that matches a single segment of OMContrastSegmentedCell.
@property (nonatomic, assign) CGFloat cornerRadius;
@end

NS_ASSUME_NONNULL_END
