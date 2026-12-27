#import "OTUI.h"
#include <time.h>

static const CGFloat OTPaneInset = 10;
static const CGFloat OTPaneRadius = 22;
static const CGFloat OTMinimumSidebar = 250 + 2 * OTPaneInset;
static const CGFloat OTInspectorWidth = 340 + 2 * OTPaneInset;
static const CGFloat OTMinimumConversation = 600;

@interface OTSplitView : NSSplitView
@end
@implementation OTSplitView
- (NSColor *)dividerColor { return NSColor.clearColor; }
@end

// Keep the field editor and scrolling content attached when the material changes.
@interface OTNavigationPane : NSView
- (instancetype)initWithContent:(NSView *)content;
- (void)useGlass:(BOOL)enabled;
@end

@implementation OTNavigationPane {
    NSView *_content;
    NSView *_glass;
}
- (instancetype)initWithContent:(NSView *)content {
    NSSize size = content.frame.size;
    if ((self = [super initWithFrame:NSMakeRect(0,0,size.width+2*OTPaneInset,size.height+2*OTPaneInset)])) {
        _content = content;
        [self addSubview:content];
    }
    return self;
}
- (void)layout {
    [super layout];
    NSRect frame = NSInsetRect(self.bounds,OTPaneInset,OTPaneInset);
    frame.size.width = MAX(1,frame.size.width);
    frame.size.height = MAX(1,frame.size.height);
    _content.frame = frame;
    _glass.frame = frame;
}
- (void)useGlass:(BOOL)enabled {
#if __MAC_OS_X_VERSION_MAX_ALLOWED >= 260000
    if (@available(macOS 26.0, *)) {
        if (enabled && !_glass) {
            NSGlassEffectView *glass = [[NSGlassEffectView alloc] initWithFrame:_content.frame];
            glass.cornerRadius = OTPaneRadius;
            glass.style = NSGlassEffectViewStyleRegular;
            [self addSubview:glass positioned:NSWindowBelow relativeTo:_content];
            _glass = glass;
        }
    }
#endif
    if (!enabled) {
        [_glass removeFromSuperview];
        _glass = nil;
    }
    self.needsDisplay = YES;
}
- (void)drawRect:(NSRect)rect {
    [NSColor.textBackgroundColor setFill];
    NSRectFill(self.bounds);
    if (_glass) return;
    NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds,OTPaneInset,OTPaneInset)
                                                       xRadius:OTPaneRadius yRadius:OTPaneRadius];
    [NSColor.windowBackgroundColor setFill];
    [path fill];
    NSColor *border = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast ? NSColor.labelColor : NSColor.separatorColor;
    [border setStroke];
    [path stroke];
}
@end

@implementation OTSegmentBar {
    NSView *_glass;
}
- (instancetype)initWithLabels:(NSArray<NSString *> *)labels target:(id)target action:(SEL)action {
    if ((self = [super initWithFrame:NSMakeRect(0,0,260,32)])) {
        _control = [NSSegmentedControl segmentedControlWithLabels:labels trackingMode:NSSegmentSwitchTrackingSelectOne
                                                         target:target action:action];
        _control.segmentDistribution = NSSegmentDistributionFill;
        _control.controlSize = NSControlSizeLarge;
        [self addSubview:_control];
        [NSWorkspace.sharedWorkspace.notificationCenter addObserver:self selector:@selector(updateMaterial:)
            name:NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification object:nil];
        [self updateMaterial:nil];
    }
    return self;
}
- (void)updateMaterial:(NSNotification *)note { [self useGlass:OTUseGlass()]; }
- (void)useGlass:(BOOL)enabled {
#if __MAC_OS_X_VERSION_MAX_ALLOWED >= 260000
    if (@available(macOS 26.0, *)) {
        _control.borderShape = NSControlBorderShapeCapsule;
        if (enabled && !_glass) {
            NSGlassEffectView *glass = [[NSGlassEffectView alloc] initWithFrame:self.bounds];
            glass.cornerRadius = NSHeight(self.bounds)/2;
            [self addSubview:glass positioned:NSWindowBelow relativeTo:_control];
            _glass = glass;
        }
    }
#endif
#if __MAC_OS_X_VERSION_MAX_ALLOWED >= 270000
    if (@available(macOS 27.0, *)) {
        _control.role = enabled ? NSSegmentedControlRoleTabs : NSSegmentedControlRoleValueSelection;
        ((NSGlassEffectView *)_glass).effectIsInteractive = YES;
    }
#endif
    if (!enabled) {
        [_glass removeFromSuperview];
        _glass = nil;
    }
}
- (void)layout {
    [super layout];
    _glass.frame = self.bounds;
    _control.frame = NSInsetRect(self.bounds,2,0);
}
@end

@interface OTDetail : NSView
@end

@implementation OTDetail
- (void)drawRect:(NSRect)rect {
    [NSColor.windowBackgroundColor setFill];
    NSRectFill(self.bounds);
}
@end

@interface OTApp : NSObject <NSWindowDelegate, NSApplicationDelegate, NSToolbarDelegate, NSSplitViewDelegate, NSMenuItemValidation>
@property NSWindow *window;
@property NSSplitView *split;
@property OTNavigationPane *rail, *panel;
@property OTSidebar *sidebar;
@property NSView *detail;
@property OTConversation *conversation;
@property OTInspector *inspector;
@property NSTextField *banner, *authDetail;
@property NSStackView *welcome;
@property NSButton *signIn;
@property NSMutableArray<NSData *> *events;
@property NSDictionary *model;
@property NSString *renderPath;
@property BOOL closing, applying, shown, focusFilter;
@property CGFloat sidebarWidth;
@end

static OTApp *client;

static NSTextField *caption(NSString *text, CGFloat size, NSFontWeight weight) {
    NSTextField *field = [NSTextField labelWithString:text];
    field.font = [NSFont systemFontOfSize:size weight:weight];
    field.alignment = NSTextAlignmentCenter;
    field.lineBreakMode = NSLineBreakByTruncatingTail;
    return field;
}

static NSMenu *submenu(NSMenu *parent, NSString *name) {
    NSMenu *menu = [[NSMenu alloc] initWithTitle:name];
    [parent addItemWithTitle:name action:nil keyEquivalent:@""].submenu = menu;
    return menu;
}

@implementation OTApp
- (void)wake {
    [NSApp postEvent:[NSEvent otherEventWithType:NSEventTypeApplicationDefined location:NSZeroPoint modifierFlags:0
        timestamp:0 windowNumber:0 context:nil subtype:0 data1:0 data2:0] atStart:NO];
}
- (void)enqueue:(NSString *)action number:(uint64_t)number value:(NSString *)value extra:(NSString *)extra {
    if (_applying || _closing) return;
    NSDictionary *event = @{@"action":action, @"number":@(number), @"value":value ?: @"", @"extra":extra ?: @""};
    NSData *data = [NSJSONSerialization dataWithJSONObject:event options:0 error:nil];
    if (!data) return;
    if (!_events.count) [self wake];
    [_events addObject:data];
}
- (void)command:(id)sender {
    NSString *name = [sender isKindOfClass:NSToolbarItem.class] ? [sender itemIdentifier] : [sender representedObject];
    if ([name isEqual:@"ToggleSidebar"] && !_rail.superview && !_panel.hidden && ![self fitsBothPanes]) {
        [self enqueue:@"ShowConversation" number:0 value:nil extra:nil];
        if ([_model[@"sidebar_visible"] boolValue]) return;
    }
    if ([name isEqual:@"FocusComposer"]) { [_conversation focusComposer]; return; }
    if ([name isEqual:@"FocusSearch"]) {
        if (!_rail.superview) {
            _focusFilter = YES;
            if (![_model[@"sidebar_visible"] boolValue]) [self enqueue:@"ToggleSidebar" number:0 value:nil extra:nil];
            if (!_panel.hidden) [self enqueue:@"ShowConversation" number:0 value:nil extra:nil];
        }
        else [_sidebar focusSearch];
        return;
    }
    if ([name isEqual:@"SignOut"]) {
        NSAlert *alert = [NSAlert new];
        alert.messageText = @"Sign out of OpenTeams?";
        alert.informativeText = @"This clears the saved session on this Mac.";
        [alert addButtonWithTitle:@"Sign Out"];
        [alert addButtonWithTitle:@"Cancel"];
        [alert beginSheetModalForWindow:_window completionHandler:^(NSModalResponse response) {
            if (response == NSAlertFirstButtonReturn) [self enqueue:@"SignOut" number:0 value:nil extra:nil];
        }];
        return;
    }
    [self enqueue:name number:[sender tag] value:nil extra:nil];
}
- (BOOL)validateMenuItem:(NSMenuItem *)item {
    NSString *action = item.representedObject;
    if ([action isEqual:@"ToggleTheme"]) return YES;
    if ([action isEqual:@"SignIn"]) return [_model[@"signed_out"] boolValue];
    if ([action isEqual:@"SignOut"]) return ![_model[@"signed_out"] boolValue];
    if (_conversation.hidden) return NO;
    if ([action isEqual:@"TogglePinRoom"]) item.title = [_model[@"room_pinned"] boolValue] ? @"Unpin Conversation" : @"Pin Conversation";
    if ([action isEqual:@"ToggleMuteRoom"]) item.title = [_model[@"room_muted"] boolValue] ? @"Unmute Conversation" : @"Mute Conversation";
    return YES;
}
- (NSMenuItem *)add:(NSString *)title in:(NSMenu *)menu action:(NSString *)action key:(NSString *)key {
    NSMenuItem *item = [menu addItemWithTitle:title action:@selector(command:) keyEquivalent:key];
    item.representedObject = action;
    item.target = self;
    return item;
}
- (void)buildMenu {
    NSMenu *bar = [NSMenu new];
    NSMenu *app = submenu(bar,@"OpenTeams Blood");
    [app addItemWithTitle:@"About OpenTeams Blood" action:@selector(orderFrontStandardAboutPanel:) keyEquivalent:@""];
    [app addItem:NSMenuItem.separatorItem];
    [self add:@"Account & Status" in:app action:@"ToggleStatusPanel" key:@","];
    [self add:@"Sign In" in:app action:@"SignIn" key:@""];
    [self add:@"Sign Out…" in:app action:@"SignOut" key:@""];
    [app addItem:NSMenuItem.separatorItem];
    [app addItemWithTitle:@"Hide OpenTeams Blood" action:@selector(hide:) keyEquivalent:@"h"];
    [app addItemWithTitle:@"Quit OpenTeams Blood" action:@selector(terminate:) keyEquivalent:@"q"];
    NSMenu *edit = submenu(bar,@"Edit");
    for (NSArray *entry in @[@[@"Undo",@"undo:",@"z"],@[@"Redo",@"redo:",@"Z"],@[@"Cut",@"cut:",@"x"],
        @[@"Copy",@"copy:",@"c"],@[@"Paste",@"paste:",@"v"],@[@"Select All",@"selectAll:",@"a"]])
        [edit addItemWithTitle:entry[0] action:NSSelectorFromString(entry[1]) keyEquivalent:entry[2]];
    NSMenu *view = submenu(bar,@"View");
    [self add:@"Toggle Sidebar" in:view action:@"ToggleSidebar" key:@"\\"];
    [self add:@"Switch Appearance" in:view action:@"ToggleTheme" key:@"L"];
    [self add:@"Filter Conversations" in:view action:@"FocusSearch" key:@"f"];
    [self add:@"Search Teams" in:view action:@"ToggleSearchPanel" key:@"k"];
    [self add:@"Saved Messages" in:view action:@"ToggleSavedPanel" key:@""];
    [self add:@"People" in:view action:@"TogglePeoplePanel" key:@""];
    [self add:@"Meetings" in:view action:@"ToggleMeetingsPanel" key:@""];
    NSMenu *chat = submenu(bar,@"Conversation");
    [self add:@"New Chat" in:chat action:@"OpenNewChat" key:@"n"];
    [self add:@"Write a Message" in:chat action:@"FocusComposer" key:@"l"];
    [self add:@"Pin Conversation" in:chat action:@"TogglePinRoom" key:@""];
    [self add:@"Mute Conversation" in:chat action:@"ToggleMuteRoom" key:@""];
    [self add:@"Mark Unread" in:chat action:@"MarkUnread" key:@""];
    [self add:@"Mark All Read" in:chat action:@"MarkAllRead" key:@""];
    [self add:@"Scheduled Messages" in:chat action:@"ToggleSchedulePanel" key:@""];
    [self add:@"Chat Tabs" in:chat action:@"ToggleTabsPanel" key:@""];
    [self add:@"Manage Chat" in:chat action:@"ToggleManagePanel" key:@""];
    [chat addItem:NSMenuItem.separatorItem];
    for (int i=0; i<5; i++) {
        [self add:[NSString stringWithFormat:@"Conversation %d",i+1] in:chat action:@"JumpRoomSlot" key:@(i+1).stringValue].tag = i;
    }
    for (int i=0; i<2; i++) {
        NSMenuItem *step = [self add:i ? @"Next Conversation" : @"Previous Conversation" in:chat action:@"StepRoom"
            key:[NSString stringWithFormat:@"%C",(unichar)(i ? NSDownArrowFunctionKey : NSUpArrowFunctionKey)]];
        step.tag = i;
        step.keyEquivalentModifierMask = NSEventModifierFlagOption;
    }
    NSMenu *window = submenu(bar,@"Window");
    [window addItemWithTitle:@"Minimize" action:@selector(performMiniaturize:) keyEquivalent:@"m"];
    [window addItemWithTitle:@"Close" action:@selector(performClose:) keyEquivalent:@"w"];
    NSApp.windowsMenu = window;
    NSApp.mainMenu = bar;
}
- (NSArray *)toolbarDefaultItemIdentifiers:(NSToolbar *)toolbar {
    return @[@"ToggleSidebar",@"OpenNewChat",NSToolbarFlexibleSpaceItemIdentifier,@"ToggleSearchPanel",
        @"TogglePeoplePanel",@"ToggleMeetingsPanel",@"ToggleSavedPanel",@"ToggleTheme",
        NSToolbarSpaceItemIdentifier,@"ToggleStatusPanel"];
}
- (NSArray *)toolbarAllowedItemIdentifiers:(NSToolbar *)toolbar { return [self toolbarDefaultItemIdentifiers:toolbar]; }
- (NSToolbarItem *)toolbar:(NSToolbar *)toolbar itemForItemIdentifier:(NSString *)name willBeInsertedIntoToolbar:(BOOL)flag {
    NSArray *spec = @{@"ToggleSidebar":@[@"Sidebar",@"sidebar.left"],@"OpenNewChat":@[@"New Chat",@"square.and.pencil"],
        @"ToggleSearchPanel":@[@"Search Teams",@"magnifyingglass"],@"TogglePeoplePanel":@[@"People",@"person.2"],
        @"ToggleMeetingsPanel":@[@"Meetings",@"calendar"],@"ToggleSavedPanel":@[@"Saved Messages",@"bookmark"],
        @"ToggleTheme":@[@"Switch Appearance",@"circle.lefthalf.filled"],@"ToggleStatusPanel":@[@"Account & Status",@"person.crop.circle"]}[name];
    if (!spec) return nil;
    NSToolbarItem *item = [[NSToolbarItem alloc] initWithItemIdentifier:name];
    item.bordered = YES;
    item.label = item.toolTip = spec[0];
    item.image = [NSImage imageWithSystemSymbolName:spec[1] accessibilityDescription:spec[0]];
    item.target = self;
    item.action = @selector(command:);
    return item;
}
- (void)login:(id)sender { [self enqueue:@"SignIn" number:0 value:nil extra:nil]; }
- (void)setup {
    _events = [NSMutableArray array];
    _sidebarWidth = 300;
    NSRect rect = NSMakeRect(0,0,1260,756);
    _window = [[NSWindow alloc] initWithContentRect:rect styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskResizable|
        NSWindowStyleMaskClosable|NSWindowStyleMaskMiniaturizable backing:NSBackingStoreBuffered defer:NO];
    _window.title = @"OpenTeams Blood";
    _window.releasedWhenClosed = NO;
    _window.contentMinSize = NSMakeSize(960,560);
    _window.delegate = self;
    _window.toolbarStyle = NSWindowToolbarStyleUnified;
    NSToolbar *toolbar = [[NSToolbar alloc] initWithIdentifier:@"OpenTeams"];
    toolbar.delegate = self;
    toolbar.displayMode = NSToolbarDisplayModeIconOnly;
    _window.toolbar = toolbar;
    [_window center];
    [self buildMenu];
    __weak OTApp *weak = self;
    OTEmit emit = ^(NSString *action, unsigned long long number, NSString *value, NSString *extra) {
        [weak enqueue:action number:number value:value extra:extra];
    };
    _split = [[OTSplitView alloc] initWithFrame:rect];
    _split.vertical = YES;
    _split.dividerStyle = NSSplitViewDividerStyleThin;
    _split.delegate = self;
    _sidebar = [[OTSidebar alloc] initWithEmit:emit];
    _rail = [[OTNavigationPane alloc] initWithContent:_sidebar];
    _rail.frame = NSMakeRect(0,0,_sidebarWidth,NSHeight(rect));
    _detail = [[OTDetail alloc] initWithFrame:NSMakeRect(_sidebarWidth+1,0,NSWidth(rect)-_sidebarWidth-1,NSHeight(rect))];
    _conversation = [[OTConversation alloc] initWithEmit:emit];
    _inspector = [[OTInspector alloc] initWithEmit:emit];
    _panel = [[OTNavigationPane alloc] initWithContent:_inspector];
    _panel.hidden = YES;
    _banner = caption(@"",12,NSFontWeightMedium);
    _banner.textColor = NSColor.secondaryLabelColor;
    _banner.selectable = YES;
    for (NSView *v in @[_conversation,_panel,_banner]) [_detail addSubview:v];
    [_split addSubview:_rail];
    [_split addSubview:_detail];
    [_split setHoldingPriority:NSLayoutPriorityDefaultHigh forSubviewAtIndex:0];
    _window.contentView = _split;
    NSImage *icon = NSApp.applicationIconImage;
    NSImageView *image = [NSImageView imageViewWithImage:icon];
    image.imageScaling = NSImageScaleProportionallyUpOrDown;
    [image.widthAnchor constraintEqualToConstant:88].active = YES;
    [image.heightAnchor constraintEqualToConstant:88].active = YES;
    _authDetail = caption(@"",13,NSFontWeightRegular);
    _authDetail.textColor = NSColor.secondaryLabelColor;
    _signIn = [NSButton buttonWithTitle:@"Sign in with Microsoft" target:self action:@selector(login:)];
    _signIn.controlSize = NSControlSizeLarge;
    [_signIn.widthAnchor constraintGreaterThanOrEqualToConstant:214].active = YES;
    _signIn.keyEquivalent = @"\r";
    [NSWorkspace.sharedWorkspace.notificationCenter addObserver:self selector:@selector(updateMaterials:)
        name:NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification object:nil];
    [self updateMaterials:nil];
    _welcome = [NSStackView stackViewWithViews:@[image,caption(@"OpenTeams Blood",24,NSFontWeightSemibold),_authDetail,_signIn]];
    _welcome.orientation = NSUserInterfaceLayoutOrientationVertical;
    _welcome.alignment = NSLayoutAttributeCenterX;
    _welcome.spacing = 14;
    _welcome.translatesAutoresizingMaskIntoConstraints = NO;
    [_detail addSubview:_welcome];
    [NSLayoutConstraint activateConstraints:@[[_welcome.centerXAnchor constraintEqualToAnchor:_detail.centerXAnchor],
        [_welcome.centerYAnchor constraintEqualToAnchor:_detail.centerYAnchor],[_authDetail.widthAnchor constraintLessThanOrEqualToConstant:560]]];
}
- (void)updateMaterials:(NSNotification *)notification {
    BOOL glass = OTUseGlass();
    [_rail useGlass:glass];
    [_panel useGlass:glass];
#if __MAC_OS_X_VERSION_MAX_ALLOWED >= 260000
    if (@available(macOS 26.0, *)) _signIn.bezelStyle = glass ? NSBezelStyleGlass : NSBezelStylePush;
#endif
}
- (BOOL)fitsBothPanes {
    return NSWidth(_split.bounds) >= OTMinimumSidebar + _split.dividerThickness + OTMinimumConversation + OTInspectorWidth;
}
- (CGFloat)splitView:(NSSplitView *)sv constrainMinCoordinate:(CGFloat)x ofSubviewAt:(NSInteger)i { return OTMinimumSidebar; }
- (CGFloat)splitView:(NSSplitView *)sv constrainMaxCoordinate:(CGFloat)x ofSubviewAt:(NSInteger)i {
    return MIN(400,NSWidth(sv.bounds)-sv.dividerThickness-OTMinimumConversation-(_panel.hidden ? 0 : OTInspectorWidth));
}
- (void)splitViewDidResizeSubviews:(NSNotification *)notification {
    if (!_applying && _rail.superview && NSWidth(_rail.frame)>=OTMinimumSidebar) _sidebarWidth = NSWidth(_rail.frame);
    [self layoutDetail];
}
- (void)windowDidResize:(NSNotification *)notification { [self arrange]; }
- (void)layoutDetail {
    CGFloat width = NSWidth(_detail.bounds), height = NSHeight(_detail.bounds);
    CGFloat inset = _banner.hidden ? 0 : 26;
    CGFloat panel = _panel.hidden ? 0 : OTInspectorWidth;
    _banner.frame = NSMakeRect(12,height-inset,MAX(1,width-24),inset);
    _conversation.frame = NSMakeRect(0,0,MAX(1,width-panel),MAX(1,height-inset));
    _panel.frame = NSMakeRect(width-panel,0,OTInspectorWidth,MAX(1,height-inset));
}
- (void)arrange {
    BOOL rail = !_conversation.hidden && [_model[@"sidebar_visible"] boolValue] && (_panel.hidden || [self fitsBothPanes]);
    if (rail && !_rail.superview) {
        [_split addSubview:_rail positioned:NSWindowBelow relativeTo:_detail];
        [_split setHoldingPriority:NSLayoutPriorityDefaultHigh forSubviewAtIndex:0];
    } else if (!rail && _rail.superview) [_rail removeFromSuperview];
    if (rail) {
        CGFloat desired = MAX(OTMinimumSidebar,MIN(_sidebarWidth,[self splitView:_split constrainMaxCoordinate:NSWidth(_split.bounds) ofSubviewAt:0]));
        if (fabs(NSWidth(_rail.frame)-desired) > 0.5) [_split setPosition:desired ofDividerAtIndex:0];
    }
    [_split adjustSubviews];
    [self layoutDetail];
}
- (void)apply:(NSDictionary *)model {
    if ([model[@"editor_update"] boolValue]) {
        NSMutableDictionary *next = [_model mutableCopy];
        [next addEntriesFromDictionary:model];
        [next removeObjectForKey:@"editor_update"];
        NSUInteger index = [next[@"selected_room"] unsignedIntegerValue];
        NSArray *rooms = next[@"rooms"];
        BOOL draft = [next[@"composer"] length] > 0;
        if (index < rooms.count && [rooms[index][@"draft"] boolValue] != draft) {
            NSMutableDictionary *room = [rooms[index] mutableCopy];
            room[@"draft"] = @(draft);
            NSMutableArray *updated = [rooms mutableCopy];
            updated[index] = room;
            next[@"rooms"] = updated;
            [_sidebar apply:next];
        }
        _model = next;
        [_conversation apply:next];
        return;
    }
    if ([_model isEqual:model]) return;
    _applying = YES;
    BOOL signedOut = [model[@"signed_out"] boolValue];
    if (signedOut && _model && ![_model[@"signed_out"] boolValue]) {
        [_window makeFirstResponder:nil];
        [_window.undoManager removeAllActions];
        [_events removeAllObjects];
    }
    _model = model;
    BOOL welcome = signedOut || (![model[@"live"] boolValue] && ![model[@"rooms"] count]);
    _window.appearance = [NSAppearance appearanceNamed:[model[@"dark_mode"] boolValue] ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua];
    _window.toolbar.visible = !welcome;
    _welcome.hidden = !welcome;
    _signIn.enabled = signedOut;
    _signIn.hidden = !signedOut;
    _authDetail.stringValue = [model[@"status_detail"] length] ? model[@"status_detail"] : @"Connect your Microsoft Teams account.";
    _authDetail.toolTip = _authDetail.stringValue;
    _banner.stringValue = model[@"status_banner"];
    _banner.toolTip = _banner.stringValue;
    _banner.hidden = !_banner.stringValue.length;
    _conversation.hidden = welcome;
    _panel.hidden = welcome || ![model[@"panel"] length];
    [self arrange];
    [_sidebar apply:model];
    [_conversation apply:model];
    [_inspector apply:model];
    if (_focusFilter && _rail.superview) {
        [_sidebar focusSearch];
        _focusFilter = NO;
    }
    _applying = NO;
    if (!_shown && !_renderPath) {
        [_window makeKeyAndOrderFront:nil];
        _shown = YES;
    }
    [NSApp updateWindows];
}
- (void)windowWillClose:(NSNotification *)note { _closing = YES; [self wake]; }
- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)sender {
    _closing = YES; [self wake];
    return NSTerminateCancel;
}
- (void)application:(NSApplication *)app openURLs:(NSArray<NSURL *> *)urls {
    for (NSURL *url in urls) if ([url.scheme.lowercaseString isEqual:@"msteams"])
        [self enqueue:@"OpenMsgUrl" number:0 value:url.absoluteString extra:nil];
}
- (BOOL)writeSnapshot {
    NSView *view = _window.contentView;
    [view layoutSubtreeIfNeeded];
    NSBitmapImageRep *rep = [view bitmapImageRepForCachingDisplayInRect:view.bounds];
    if (!rep) return NO;
    [view cacheDisplayInRect:view.bounds toBitmapImageRep:rep];
    NSData *png = [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    return [png writeToFile:_renderPath options:NSDataWritingAtomic error:nil];
}
@end

uint64_t ot_app_now_ms(void) {
    return clock_gettime_nsec_np(CLOCK_MONOTONIC) / NSEC_PER_MSEC;
}

int32_t ot_app_open(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        client = [OTApp new];
        NSArray *args = NSProcessInfo.processInfo.arguments;
        NSUInteger index = [args indexOfObject:@"--headless-render"];
        if (index != NSNotFound) {
            if (index + 1 >= args.count) return 0;
            client.renderPath = args[index + 1];
        }
        [NSApp setActivationPolicy:client.renderPath ? NSApplicationActivationPolicyProhibited : NSApplicationActivationPolicyRegular];
        NSApp.delegate = client;
        [client setup];
        [NSApp finishLaunching];
        return client.window != nil;
    }
}

int32_t ot_app_present(const uint8_t *data, uint64_t length) {
    @autoreleasepool {
        NSData *bytes = [NSData dataWithBytesNoCopy:(void *)data length:length freeWhenDone:NO];
        NSDictionary *model = [NSJSONSerialization JSONObjectWithData:bytes options:0 error:nil];
        if (![model isKindOfClass:NSDictionary.class]) return 0;
        [client apply:model];
        if (client.renderPath) {
            client.closing = YES;
            return [client writeSnapshot];
        }
        return 1;
    }
}

int64_t ot_app_next(uint64_t waitMS, uint8_t *out, uint64_t capacity) {
    @autoreleasepool {
        NSDate *limit = waitMS == UINT64_MAX ? NSDate.distantFuture : [NSDate dateWithTimeIntervalSinceNow:waitMS / 1000.0];
        while (!client.closing && !client.events.count) {
            @autoreleasepool {
                NSEvent *event = [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:limit inMode:NSDefaultRunLoopMode dequeue:YES];
                if (!event) return 0;
                if (event.type == NSEventTypeKeyDown && event.keyCode == 53 && event.window == client.window &&
                    !([client.window.firstResponder isKindOfClass:NSTextView.class] && [(NSTextView *)client.window.firstResponder hasMarkedText])) {
                    [client enqueue:@"EscapeKey" number:0 value:nil extra:nil];
                } else {
                    [NSApp sendEvent:event];
                }
                [NSApp updateWindows];
            }
            if (!client.events.count && limit.timeIntervalSinceNow <= 0) break;
        }
        if (client.closing) return -1;
        NSData *event = client.events.firstObject;
        if (!event || event.length > capacity) return (int64_t)event.length;
        [event getBytes:out length:event.length];
        [client.events removeObjectAtIndex:0];
        return (int64_t)event.length;
    }
}

void ot_app_close(void) {
    @autoreleasepool {
        client.window.delegate = nil;
        [client.window orderOut:nil];
        NSApp.delegate = nil;
        client = nil;
    }
}
