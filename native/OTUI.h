#import <AppKit/AppKit.h>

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
- (void)updateHistoryBack:(BOOL)back forward:(BOOL)forward;
@end

@interface OTInspector : NSView
@property(nonatomic) BOOL compact;
- (void)focusField;
- (instancetype)initWithEmit:(OTEmit)emit;
- (void)apply:(NSDictionary *)model;
@end

@interface OTRoomCell : NSTableCellView
- (void)configure:(NSDictionary *)room;
@end

@interface OTSidebar : NSView
- (instancetype)initWithEmit:(OTEmit)emit;
- (void)apply:(NSDictionary *)model;
- (void)focusSearch;
- (NSNumber *)roomForCommand:(NSString *)command index:(NSInteger)index;
- (BOOL)clearSearch;
- (void)scrollToTop;
@end
