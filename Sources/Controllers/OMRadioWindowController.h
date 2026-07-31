#import <AppKit/AppKit.h>
#import "OMRadioTranscript.h"

NS_ASSUME_NONNULL_BEGIN

/// Separate, scrollable window with the complete bilingual Vostok-1 radio
/// record. Every transmission is shown with the speaker's portrait, Moscow
/// mission time, the Russian original and the English translation.
@interface OMRadioWindowController : NSWindowController

@property (nonatomic, strong, readonly, nullable) OMRadioTranscript *transcript;
@property (nonatomic, strong, readonly) NSScrollView *scrollView;
@property (nonatomic, copy, readonly) NSArray<NSView *> *phaseViews;
@property (nonatomic, copy, readonly) NSArray<NSView *> *turnViews;

- (instancetype)init;
- (instancetype)initWithTranscript:(nullable OMRadioTranscript *)transcript;

@end

NS_ASSUME_NONNULL_END
