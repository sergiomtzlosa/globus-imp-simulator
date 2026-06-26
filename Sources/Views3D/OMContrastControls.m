#import "OMContrastControls.h"

static NSFont *OMContrastControlFont(void) {
    return [NSFont systemFontOfSize:11.0 weight:NSFontWeightMedium];
}

static BOOL OMContrastButtonCellIsActive(NSButtonCell *cell) {
    BOOL showsState = cell.showsStateBy != NSNoCellMask;
    return (showsState && cell.state == NSControlStateValueOn) || cell.isHighlighted;
}

static void OMContrastStrokeRect(NSRect frame, NSColor *color) {
    NSBezierPath *path = [NSBezierPath bezierPathWithRect:NSInsetRect(frame, 0.5, 0.5)];
    path.lineWidth = 1.0;
    [color setStroke];
    [path stroke];
}

@implementation OMContrastSegmentedCell

- (void)drawSegment:(NSInteger)segment
            inFrame:(NSRect)frame
           withView:(NSView *)controlView {
    NSInteger selectedSegment = [controlView isKindOfClass:[NSSegmentedControl class]]
        ? ((NSSegmentedControl *)controlView).selectedSegment : self.selectedSegment;
    BOOL selected = (segment == selectedSegment);
    NSColor *background = selected ? [NSColor whiteColor] : [NSColor blackColor];
    NSColor *foreground = selected ? [NSColor blackColor] : [NSColor whiteColor];

    [background setFill];
    NSRectFill(frame);
    OMContrastStrokeRect(frame, [NSColor whiteColor]);

    NSString *label = [self labelForSegment:segment] ?: @"";
    NSDictionary *attributes = @{
        NSFontAttributeName: OMContrastControlFont(),
        NSForegroundColorAttributeName: foreground,
    };
    NSSize size = [label sizeWithAttributes:attributes];
    [label drawAtPoint:NSMakePoint(NSMidX(frame) - size.width / 2.0,
                                   NSMidY(frame) - size.height / 2.0 + 0.5)
        withAttributes:attributes];
}

@end

@implementation OMContrastButtonCell

- (instancetype)init {
    self = [super init];
    if (self) {
        _cornerRadius = 5.0;
    }
    return self;
}

- (instancetype)initWithCoder:(NSCoder *)coder {
    self = [super initWithCoder:coder];
    if (self) {
        _cornerRadius = 5.0;
    }
    return self;
}

- (void)drawBezelWithFrame:(NSRect)frame inView:(NSView *)controlView {
    BOOL active = OMContrastButtonCellIsActive(self);
    NSColor *background = active ? [NSColor whiteColor] : [NSColor blackColor];
    NSRect bezel = NSInsetRect(frame, 0.75, 0.75);
    BOOL rounded = self.cornerRadius > 0.0;
    NSBezierPath *path = rounded
        ? [NSBezierPath bezierPathWithRoundedRect:bezel
                                          xRadius:self.cornerRadius
                                          yRadius:self.cornerRadius]
        : [NSBezierPath bezierPathWithRect:bezel];
    [background setFill];
    [path fill];
    // A square bezel mirrors the single-pixel frame of the camera tab.
    path.lineWidth = rounded ? 1.5 : 1.0;
    [[NSColor whiteColor] setStroke];
    [path stroke];
}

- (NSRect)drawTitle:(NSAttributedString *)title
          withFrame:(NSRect)frame
             inView:(NSView *)controlView {
    BOOL active = OMContrastButtonCellIsActive(self);
    NSMutableAttributedString *styled = [title mutableCopy];
    NSRange range = NSMakeRange(0, styled.length);
    [styled addAttribute:NSForegroundColorAttributeName
                  value:(active ? [NSColor blackColor] : [NSColor whiteColor])
                  range:range];
    [styled addAttribute:NSFontAttributeName value:OMContrastControlFont() range:range];
    return [super drawTitle:styled withFrame:frame inView:controlView];
}

@end
