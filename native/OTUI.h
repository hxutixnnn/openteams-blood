#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>

static const CGFloat OTFilterHeight = 28;
static const CGFloat OTRoomHeight = 60;
static const CGFloat OTTabHeight = 56;
static const CGFloat OTTabInset = 12;
static const CGFloat OTSidebarInset = 5;
static const CGFloat OTEdgeFade = 18;
static const CGFloat OTTitleSize = 16;
static const CGFloat OTTitlebarHeight = 52;
static const CGFloat OTActionRadius = 22;
static const CGFloat OTChatMargin = 10;

static inline CGFloat OTWindowControlsInset(NSView *view) {
    if (view.window.styleMask & NSWindowStyleMaskFullScreen) return 0;
    NSButton *zoom = [view.window standardWindowButton:NSWindowZoomButton];
    if (!zoom || zoom.window != view.window || zoom.hiddenOrHasHiddenAncestor) return 0;
    NSRect button = [view convertRect:zoom.bounds fromView:zoom];
    return NSIntersectsRect(button,view.bounds) ? NSMaxX(button)+OTChatMargin : 0;
}

static inline NSRect OTBackButtonFrame(NSView *view) {
    CGFloat left = MAX(OTChatMargin,OTWindowControlsInset(view));
    return NSMakeRect(left,(OTTitlebarHeight-40)/2,40,40);
}

static inline NSColor *OTRGB(unsigned rgb) {
    return [NSColor colorWithSRGBRed:(rgb>>16)/255. green:((rgb>>8)&255)/255. blue:(rgb&255)/255. alpha:1];
}
static inline NSColor *OTColor(unsigned light, unsigned dark) {
    return [NSColor colorWithName:nil dynamicProvider:^NSColor *(NSAppearance *appearance) {
        BOOL night = [[appearance bestMatchFromAppearancesWithNames:@[NSAppearanceNameAqua,NSAppearanceNameDarkAqua]] isEqual:NSAppearanceNameDarkAqua];
        return OTRGB(night ? dark : light);
    }];
}
static inline NSColor *OTAccent(void) { return OTColor(0x404FC0,0xB5BFFF); }
static inline NSColor *OTSelection(void) { return OTColor(0x495BC3,0x4055AE); }
static inline NSColor *OTCanvas(void) { return OTColor(0xF0F3F9,0x141722); }
static inline NSColor *OTSidebarColor(void) { return OTColor(0xFFFFFF,0x202532); }
static inline NSColor *OTControlFill(void) { return OTColor(0xFBFCFF,0x272E40); }
static inline NSColor *OTGlassFill(void) { return [OTColor(0xFBFCFF,0x394769) colorWithAlphaComponent:.34]; }
static inline NSColor *OTGlassEdge(void) { return [NSColor.whiteColor colorWithAlphaComponent:.1]; }
static inline NSColor *OTSecondary(void) {
    return NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast
        ? NSColor.labelColor : OTColor(0x586177,0xB6BDCE);
}

static inline BOOL OTMotionEnabled(void) {
    return !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
}

static inline void OTApplyMotion(NSView *view, CGFloat distance, BOOL selection, BOOL enabled) {
    if (!view.window || view.hidden || view.inLiveResize || !enabled) {
        [view.layer removeAnimationForKey:@"ot.navigation"];
        return;
    }
    view.wantsLayer = YES;
    CAMediaTimingFunction *curve = [CAMediaTimingFunction functionWithControlPoints:0.2 :0.8 :0.2 :1];
    CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
    fade.fromValue = @0.88;
    fade.toValue = @1;
    fade.duration = 0.13;
    if (!selection && distance == 0) {
        fade.timingFunction = curve;
        [view.layer addAnimation:fade forKey:@"ot.navigation"];
        return;
    }
    CABasicAnimation *slide = [CABasicAnimation animationWithKeyPath:@"transform.translation.x"];
    slide.additive = YES;
    slide.fromValue = @(selection ? distance : distance * .4);
    slide.toValue = @0;
    slide.duration = selection ? 0.16 : 0.17;
    CAAnimationGroup *group = [CAAnimationGroup animation];
    group.animations = selection ? @[slide] : @[slide,fade];
    group.duration = slide.duration;
    group.timingFunction = curve;
    [view.layer addAnimation:group forKey:@"ot.navigation"];
}

static inline void OTTransition(NSView *view, CGFloat distance, BOOL selection) {
    OTApplyMotion(view,distance,selection,OTMotionEnabled());
}

@interface OTGlassBackground : NSView
@end

@interface OTAvatar : NSView
- (void)configure:(NSString *)name initials:(NSString *)initials channel:(BOOL)channel;
@end

static inline BOOL OTUseGlass(void) {
#if __MAC_OS_X_VERSION_MAX_ALLOWED >= 260000
    if (@available(macOS 26.0, *)) {
        NSWorkspace *workspace = NSWorkspace.sharedWorkspace;
        return !workspace.accessibilityDisplayShouldIncreaseContrast && !workspace.accessibilityDisplayShouldReduceTransparency;
    }
#endif
    return NO;
}

static inline void OTStyleCircle(NSButton *button, BOOL glass) {
    NSBezelStyle style = NSBezelStyleCircular;
#if __MAC_OS_X_VERSION_MAX_ALLOWED >= 260000
    if (@available(macOS 26.0,*)) {
        if (glass && NSApp.activationPolicy != NSApplicationActivationPolicyProhibited) style = NSBezelStyleGlass;
        if (button.borderShape != NSControlBorderShapeCircle) button.borderShape = NSControlBorderShapeCircle;
    }
#endif
    if (button.bezelStyle != style) button.bezelStyle = style;
}

static inline void OTStyleBackButton(NSButton *button, BOOL prominent) {
    NSImage *icon = [NSImage imageWithSystemSymbolName:@"chevron.left" accessibilityDescription:nil];
    if (prominent) icon = [icon imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:18 weight:NSFontWeightRegular]];
    button.image = icon;
    button.imagePosition = NSImageOnly;
    button.contentTintColor = prominent ? NSColor.labelColor : OTAccent();
    button.bordered = prominent;
}

static inline void OTDrawPane(NSView *view, NSColor *color, CGFloat alpha) {
    NSColor *fill = OTUseGlass() ? [color colorWithAlphaComponent:alpha] : color;
    [fill setFill];
    NSRectFillUsingOperation(view.bounds,NSCompositingOperationSourceOver);
}

static inline void OTScrollEdges(NSScrollView *scroll, CGFloat top, CGFloat bottom, CGFloat covered) {
    CALayer *existing = scroll.layer.mask;
    if (existing && ![existing isKindOfClass:CAGradientLayer.class]) return;
    CGFloat height = NSHeight(scroll.bounds);
    if (!OTUseGlass()) top = bottom = 0;
    if (height < 1 || (!top && !bottom && !covered)) {
        if (existing) scroll.layer.mask = nil;
        return;
    }
    if (!scroll.wantsLayer) scroll.wantsLayer = YES;
    CAGradientLayer *mask = (CAGradientLayer *)existing;
    CGFloat end = MAX(0,1-covered/height);
    CGFloat start = MAX(end/2,end-bottom/height);
    NSArray *locations = @[@0,@(MIN(end/2,top/height)),@(start),@(end)];
    if (mask && CGRectEqualToRect(mask.frame,scroll.bounds) && [mask.locations isEqual:locations]) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (!mask) {
        mask = [CAGradientLayer layer];
        mask.startPoint = CGPointMake(.5,scroll.isFlipped ? 0 : 1);
        mask.endPoint = CGPointMake(.5,scroll.isFlipped ? 1 : 0);
        id clear = (id)NSColor.clearColor.CGColor, solid = (id)NSColor.blackColor.CGColor;
        mask.colors = @[clear,solid,solid,clear];
        scroll.layer.mask = mask;
    }
    mask.frame = scroll.bounds;
    mask.locations = locations;
    [CATransaction commit];
}

typedef void (^OTEmit)(NSString *action, unsigned long long number, NSString *value, NSString *extra);

@interface OTSegmentBar : NSView
@property (readonly) NSSegmentedControl *control;
- (instancetype)initWithLabels:(NSArray<NSString *> *)labels target:(id)target action:(SEL)action;
@end

@interface OTConversation : NSView
@property(readonly) NSScrollView *activeScroll;
- (instancetype)initWithEmit:(OTEmit)emit;
- (void)apply:(NSDictionary *)model;
- (void)focusComposer;
@property(nonatomic) BOOL sidebarHidden;
- (void)showFind;
- (BOOL)closeFind;
- (void)revealMessage:(NSNumber *)mid;
- (void)scrollToLatest;
@end

static inline BOOL OTInSidebar(NSString *panel) {
    return [@[@"search", @"people", @"status", @"meetings", @"saved"] containsObject:panel];
}

@interface OTInspector : NSView
@property(readonly) NSView *transitionView;
@property(readonly) NSArray *matchingChats;
@property(nonatomic) BOOL compact;
@property(nonatomic) BOOL inSidebar, showsChild;
- (void)focusField;
- (instancetype)initWithEmit:(OTEmit)emit;
- (void)apply:(NSDictionary *)model;
@end

@interface OTRoomCell : NSTableCellView
@property CGFloat contentInset;
- (void)configure:(NSDictionary *)room;
@end

@interface OTSidebar : NSView
@property(nonatomic) BOOL listOnly;
@property(readonly) OTInspector *page;
@property(readonly) NSView *currentContent;
- (instancetype)initWithEmit:(OTEmit)emit;
- (void)apply:(NSDictionary *)model;
- (void)focusSearch;
- (NSNumber *)roomForCommand:(NSString *)command index:(NSInteger)index;
- (BOOL)clearSearch;
- (void)scrollToTop;
@end
