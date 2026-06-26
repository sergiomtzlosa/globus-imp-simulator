#import "OMHelpWindowController.h"
#import "OMLocalization.h"

@interface OMHelpWindowController ()
@property (nonatomic, strong, readwrite) NSTextView *helpTextView;
@end

@implementation OMHelpWindowController

- (instancetype)init {
    NSRect frame = NSMakeRect(0, 0, 680, 540);
    NSWindow *window = [[NSWindow alloc] initWithContentRect:frame
                                                    styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                                                            | NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable
                                                      backing:NSBackingStoreBuffered
                                                        defer:NO];
    [window center];
    window.minSize = NSMakeSize(480, 380);
    [window setAccessibilityIdentifier:@"helpWindow"];

    self = [super initWithWindow:window];
    if (self) {
        [self buildUI];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(languageDidChange:)
                                                     name:OMLanguageDidChangeNotification
                                                   object:nil];
        [self applyLocalization];
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

#pragma mark - UI

- (void)buildUI {
    NSView *content = self.window.contentView;

    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSZeroRect];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.hasVerticalScroller = YES;
    scroll.autohidesScrollers = NO;
    scroll.borderType = NSBezelBorder;
    [scroll setAccessibilityIdentifier:@"helpScrollView"];
    [content addSubview:scroll];

    NSTextView *text = [[NSTextView alloc] initWithFrame:NSZeroRect];
    text.editable = NO;
    text.selectable = YES;
    text.richText = NO;
    text.font = [NSFont systemFontOfSize:13];
    text.textColor = [NSColor labelColor];
    text.backgroundColor = [NSColor windowBackgroundColor];
    text.textContainerInset = NSMakeSize(18.0, 14.0);
    text.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    [text setAccessibilityIdentifier:@"helpTextView"];
    [text setAccessibilityRole:NSAccessibilityTextAreaRole];
    [text setAccessibilityLabel:OMLoc(@"menu.help")];
    _helpTextView = text;
    scroll.documentView = text;

    [NSLayoutConstraint activateConstraints:@[
        [scroll.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:12],
        [scroll.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-12],
        [scroll.topAnchor constraintEqualToAnchor:content.topAnchor constant:12],
        [scroll.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-12],
    ]];
}

- (void)applyLocalization {
    self.window.title = OMLoc(@"help.title");
    [_helpTextView setAccessibilityLabel:OMLoc(@"menu.help")];

    NSString *body = OMLoc(@"help.body");
    NSMutableAttributedString *rich = [[NSMutableAttributedString alloc] initWithString:body
                                                                             attributes:@{
        NSFontAttributeName: [NSFont systemFontOfSize:13],
        NSForegroundColorAttributeName: [NSColor labelColor],
    }];

    // Section headings are the all-capital lines; bold them for scanability.
    NSRange remaining = NSMakeRange(0, rich.length);
    while (remaining.length > 0) {
        NSRange lineRange = [body rangeOfString:@"\n" options:0 range:remaining];
        if (lineRange.location == NSNotFound) lineRange = NSMakeRange(remaining.location, remaining.length);
        NSString *line = [body substringWithRange:lineRange];
        NSCharacterSet *lowercase = [NSCharacterSet lowercaseLetterCharacterSet];
        if (line.length > 3 && [line rangeOfCharacterFromSet:lowercase].location == NSNotFound) {
            [rich addAttribute:NSFontAttributeName
                         value:[NSFont systemFontOfSize:13 weight:NSFontWeightBold]
                         range:lineRange];
            [rich addAttribute:NSForegroundColorAttributeName
                         value:[NSColor controlAccentColor]
                         range:lineRange];
        }
        if (NSMaxRange(lineRange) >= NSMaxRange(remaining)) break;
        remaining = NSMakeRange(NSMaxRange(lineRange) + 1,
                                NSMaxRange(remaining) - NSMaxRange(lineRange) - 1);
    }
    [_helpTextView.textStorage setAttributedString:rich];
}

- (void)languageDidChange:(NSNotification *)notification {
    (void)notification;
    [self applyLocalization];
}

@end
