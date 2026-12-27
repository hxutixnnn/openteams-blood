#import <AppKit/AppKit.h>

static const CGFloat OTPaneInset = 10;
static const CGFloat OTPaneRadius = 28;

static inline void OTDrawPane(NSRect frame) {
    if (NSIsEmptyRect(frame)) return;
    NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(frame,.5,.5)
                                                       xRadius:OTPaneRadius-.5 yRadius:OTPaneRadius-.5];
    [NSColor.textBackgroundColor setFill];
    [path fill];
    BOOL contrast = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast;
    NSColor *edge = contrast ? NSColor.labelColor : NSColor.separatorColor;
    path.lineWidth = contrast ? 1 : .5;
    [edge setStroke];
    [path stroke];
}

static inline BOOL OTUseGlass(void) {
#if __MAC_OS_X_VERSION_MAX_ALLOWED >= 260000
    if (@available(macOS 26.0, *)) {
        NSWorkspace *workspace = NSWorkspace.sharedWorkspace;
        return !workspace.accessibilityDisplayShouldIncreaseContrast && !workspace.accessibilityDisplayShouldReduceTransparency;
    }
#endif
    return NO;
}

typedef void (^OTEmit)(NSString *action, unsigned long long number, NSString *value, NSString *extra);

@interface OTSegmentBar : NSView
@property (readonly) NSSegmentedControl *control;
- (instancetype)initWithLabels:(NSArray<NSString *> *)labels target:(id)target action:(SEL)action;
@end

@interface OTConversation : NSView
- (instancetype)initWithEmit:(OTEmit)emit;
- (void)apply:(NSDictionary *)model;
- (void)focusComposer;
@end

@interface OTInspector : NSView
- (instancetype)initWithEmit:(OTEmit)emit;
- (void)apply:(NSDictionary *)model;
@end

@interface OTSidebar : NSView
- (instancetype)initWithEmit:(OTEmit)emit;
- (void)apply:(NSDictionary *)model;
- (void)focusSearch;
@end
