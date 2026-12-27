#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>

static const CGFloat OTFilterHeight = 28;
static const CGFloat OTTabHeight = 62;
static const CGFloat OTTabInset = 12;
static const CGFloat OTTitleSize = 16;
static const CGFloat OTActionRadius = 22;
static inline NSColor *OTAccent(void) { return NSColor.systemBlueColor; }

static inline BOOL OTMotionEnabled(void) {
    return !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
}

static inline void OTApplyMotion(NSView *view, CGFloat distance, BOOL selection, BOOL enabled) {
    if (!view.window || view.hidden || view.inLiveResize || !enabled) {
        [view.layer removeAnimationForKey:@"ot.navigation"];
        return;
    }
    view.wantsLayer = YES;
    CABasicAnimation *slide = [CABasicAnimation animationWithKeyPath:@"transform.translation.x"];
    slide.additive = YES;
    slide.fromValue = @(distance);
    slide.toValue = @0;
    slide.duration = selection ? 0.22 : 0.17;
    CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
    fade.fromValue = @0.55;
    fade.toValue = @1;
    fade.duration = 0.13;
    CAAnimationGroup *group = [CAAnimationGroup animation];
    group.animations = selection ? @[slide] : @[slide,fade];
    group.duration = slide.duration;
    group.timingFunction = [CAMediaTimingFunction functionWithControlPoints:0.2 :0.8 :0.2 :1];
    [view.layer addAnimation:group forKey:@"ot.navigation"];
}

static inline void OTTransition(NSView *view, CGFloat distance, BOOL selection) {
    OTApplyMotion(view,distance,selection,OTMotionEnabled());
}


static const CGFloat OTChatMargin = 10;

static inline NSColor *OTAvatarColor(NSString *name) {
    NSArray *colors = @[NSColor.systemIndigoColor,NSColor.systemTealColor,NSColor.systemPurpleColor,
                        NSColor.systemPinkColor,NSColor.systemBlueColor,NSColor.systemOrangeColor,NSColor.systemGreenColor];
    return colors[name.hash % colors.count];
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

static inline void OTDrawPane(NSView *view, NSColor *color, CGFloat alpha) {
    NSColor *fill = OTUseGlass() ? [color colorWithAlphaComponent:alpha] : color;
    [fill setFill];
    NSRectFillUsingOperation(view.bounds,NSCompositingOperationSourceOver);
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
@property(readonly) NSArray *matchingChats;
@property(nonatomic) BOOL compact;
@property(nonatomic) BOOL inSidebar, showsChild;
- (void)focusField;
- (instancetype)initWithEmit:(OTEmit)emit;
- (void)apply:(NSDictionary *)model;
@end

@interface OTRoomCell : NSTableCellView
- (void)configure:(NSDictionary *)room;
@end

@interface OTSidebar : NSView
@property(nonatomic) BOOL listOnly;
@property(readonly) OTInspector *page;
- (instancetype)initWithEmit:(OTEmit)emit;
- (void)apply:(NSDictionary *)model;
- (void)focusSearch;
- (NSNumber *)roomForCommand:(NSString *)command index:(NSInteger)index;
- (BOOL)clearSearch;
- (void)scrollToTop;
@end
