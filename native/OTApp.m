#import "OTUI.h"
#include <time.h>

static const CGFloat OTMinimumSidebar = 270;
static const CGFloat OTInspectorWidth = 340;
static const CGFloat OTMinimumConversation = 360;

@interface OTSegmentCell : NSSegmentedCell
@end

@implementation OTSegmentCell
- (void)drawWithFrame:(NSRect)cellFrame inView:(NSView *)controlView {
    BOOL dark = OTIsDarkAppearance(controlView.effectiveAppearance);
    BOOL contrast = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast;
    NSColor *track = OTColor(0xECEFF6,0x252B3B);
    CGFloat radius = NSHeight(cellFrame)/2;
    NSBezierPath *outer = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(cellFrame,0.5,0.5) xRadius:radius yRadius:radius];
    [track setFill];
    [outer fill];
    [OTControlStroke() setStroke];
    outer.lineWidth = contrast ? 1 : 0.5;
    [outer stroke];
    BOOL equal = [controlView isKindOfClass:NSSegmentedControl.class] && ((NSSegmentedControl *)controlView).segmentDistribution == NSSegmentDistributionFillEqually;
    NSInteger count = self.segmentCount;
    NSMutableArray<NSNumber *> *widths = [NSMutableArray arrayWithCapacity:count];
    CGFloat total = 0;
    for (NSInteger i = 0; i < count; i++) {
        NSString *label = [self labelForSegment:i] ?: @"";
        CGFloat w = equal ? 1 : ceil([label sizeWithAttributes:@{NSFontAttributeName:self.font}].width) + 12;
        [widths addObject:@(w)];
        total += w;
    }
    CGFloat x = NSMinX(cellFrame) + 2;
    CGFloat usable = MAX(1,NSWidth(cellFrame) - 4);
    for (NSInteger i = 0; i < count; i++) {
        CGFloat w = (i == count - 1) ? (NSMaxX(cellFrame) - 2 - x) : round(usable * widths[i].doubleValue / MAX(1,total));
        NSRect seg = NSMakeRect(x, NSMinY(cellFrame) + 2, MAX(1,w), MAX(1,NSHeight(cellFrame) - 4));
        BOOL selected = i == self.selectedSegment;
        if (selected) {
            CGFloat sr = NSHeight(seg)/2;
            NSBezierPath *pill = [NSBezierPath bezierPathWithRoundedRect:seg xRadius:sr yRadius:sr];
            [NSGraphicsContext saveGraphicsState];
            NSShadow *shadow = [NSShadow new];
            shadow.shadowOffset = NSMakeSize(0,-1);
            shadow.shadowBlurRadius = dark ? 3.0 : 2.5;
            shadow.shadowColor = [NSColor.blackColor colorWithAlphaComponent:dark ? 0.26 : 0.11];
            [shadow set];
            [OTColor(0xFFFFFF,0x3D4761) setFill];
            [pill fill];
            [NSGraphicsContext restoreGraphicsState];
            if (dark || contrast) {
                [(contrast ? NSColor.labelColor : [OTRGB(0xDCE6FF) colorWithAlphaComponent:0.18]) setStroke];
                pill.lineWidth = contrast ? 1 : 0.5;
                [pill stroke];
            }
        }
        NSString *title = [self labelForSegment:i] ?: @"";
        NSColor *ink = selected ? NSColor.labelColor : OTSecondary();
        NSDictionary *attrs = @{
            NSFontAttributeName:[NSFont systemFontOfSize:12 weight:selected ? NSFontWeightSemibold : NSFontWeightMedium],
            NSForegroundColorAttributeName:ink
        };
        NSSize sz = [title sizeWithAttributes:attrs];
        [title drawAtPoint:NSMakePoint(round(NSMidX(seg) - sz.width/2), round(NSMidY(seg) - sz.height/2)) withAttributes:attrs];
        x += w;
    }
}
@end

@implementation OTSegmentBar {
    NSView *_glass;
}
- (instancetype)initWithLabels:(NSArray<NSString *> *)labels target:(id)target action:(SEL)action {
    if ((self = [super initWithFrame:NSMakeRect(0,0,260,OTFilterHeight)])) {
        _control = [NSSegmentedControl new];
        OTSegmentCell *cell = [OTSegmentCell new];
        cell.trackingMode = NSSegmentSwitchTrackingSelectOne;
        cell.segmentCount = labels.count;
        for (NSInteger i = 0; i < (NSInteger)labels.count; i++) [cell setLabel:labels[i] forSegment:i];
        _control.cell = cell;
        _control.target = target;
        _control.action = action;
        _control.segmentDistribution = NSSegmentDistributionFill;
        _control.controlSize = NSControlSizeRegular;
        _control.selectedSegmentBezelColor = OTSelection();
        _control.font = [NSFont systemFontOfSize:12 weight:NSFontWeightMedium];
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
        _control.role = NSSegmentedControlRoleValueSelection;
        ((NSGlassEffectView *)_glass).effectIsInteractive = OTMotionEnabled();
    }
#endif
    if (!enabled) {
        [_glass removeFromSuperview];
        _glass = nil;
    }
    _control.needsDisplay = YES;
}
- (void)viewDidChangeEffectiveAppearance {
    [super viewDidChangeEffectiveAppearance];
    _control.needsDisplay = YES;
}
- (void)layout {
    [super layout];
    _glass.frame = NSInsetRect(self.bounds,1,1);
#if __MAC_OS_X_VERSION_MAX_ALLOWED >= 260000
    if (@available(macOS 26.0, *)) ((NSGlassEffectView *)_glass).cornerRadius = NSHeight(_glass.frame)/2;
#endif
    _control.frame = self.bounds;
    NSInteger count = _control.segmentCount;
    if (count > 0) {
        BOOL equal = _control.segmentDistribution == NSSegmentDistributionFillEqually;
        NSMutableArray<NSNumber *> *widths = [NSMutableArray arrayWithCapacity:count];
        CGFloat total = 0;
        for (NSInteger i = 0; i < count; i++) {
            NSString *label = [_control labelForSegment:i] ?: @"";
            CGFloat w = equal ? 1 : ceil([label sizeWithAttributes:@{NSFontAttributeName:_control.font}].width) + 12;
            [widths addObject:@(w)];
            total += w;
        }
        CGFloat usable = MAX(1, NSWidth(self.bounds) - 4);
        CGFloat used = 0;
        for (NSInteger i = 0; i < count; i++) {
            CGFloat w = (i == count - 1) ? MAX(1, usable - used) : round(usable * widths[i].doubleValue / MAX(1, total));
            [_control setWidth:w forSegment:i];
            used += w;
        }
    }
}
@end

@interface OTWorkspaceSplit : NSSplitView
@end

@implementation OTWorkspaceSplit
- (NSColor *)dividerColor { return OTCanvas(); }
@end

@interface OTDetail : NSView
@property CGFloat statusHeight;
@end

@implementation OTDetail
- (void)drawRect:(NSRect)rect {
    OTDrawPane(self,OTCanvas(),0.95);
    if (!_statusHeight) return;
    [NSGraphicsContext saveGraphicsState];
    NSRectClip(NSMakeRect(0,NSHeight(self.bounds)-_statusHeight,NSWidth(self.bounds),_statusHeight));
    OTDrawPane(self,OTCanvas(),.95);
    [NSGraphicsContext restoreGraphicsState];
}
@end

@interface OTRoomRequest : NSObject
@property NSNumber *roomID;     // Nil until a search result or new chat resolves.
@property NSDictionary *origin; // Nil for Back and Forward, which already recorded the return location.
@property NSData *lastEvent;
@end
@implementation OTRoomRequest
@end

@interface OTApp : NSObject <NSWindowDelegate, NSApplicationDelegate, NSSplitViewDelegate, NSMenuItemValidation>
@property NSWindow *window;
@property NSSplitView *split;
@property OTSidebar *sidebar;
@property OTDetail *detail;
@property NSView *backdrop;
@property OTConversation *conversation;
@property OTInspector *inspector;
@property NSTextField *banner, *authDetail;
@property NSStackView *welcome;
@property NSButton *signIn, *reconnect;
@property NSMutableArray<NSData *> *events;
@property NSDictionary *model;
@property NSString *renderPath;
@property BOOL closing, applying, shown, focusFilter;
@property CGFloat sidebarWidth;
@property BOOL showList, pendingFind, focusGlobal, pendingComposer, returning;
@property OTRoomRequest *roomRequest;
@property NSMutableArray *backStack, *forwardStack, *parentPanels;
@end

static OTApp *client;

static NSImage *OTResolveAppIcon(void) {
    NSString *bundled = [NSBundle.mainBundle pathForResource:@"AppIcon" ofType:@"icns"];
    if (bundled.length) {
        NSImage *img = [[NSImage alloc] initWithContentsOfFile:bundled];
        if (img && img.isValid) return img;
    }
    NSString *cwd = NSFileManager.defaultManager.currentDirectoryPath;
    NSMutableArray<NSString *> *candidates = [NSMutableArray array];
    if (cwd.length) [candidates addObject:[cwd stringByAppendingPathComponent:@"native/Resources/AppIcon.icns"]];
    NSString *dir = [NSBundle.mainBundle.executablePath stringByDeletingLastPathComponent];
    for (int i = 0; i < 4 && dir.length > 1; i++) {
        [candidates addObject:[dir stringByAppendingPathComponent:@"native/Resources/AppIcon.icns"]];
        dir = [dir stringByDeletingLastPathComponent];
    }
    for (NSString *path in candidates) {
        if ([NSFileManager.defaultManager fileExistsAtPath:path]) {
            NSImage *img = [[NSImage alloc] initWithContentsOfFile:path];
            if (img && img.isValid) return img;
        }
    }
    return NSApp.applicationIconImage;
}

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
- (BOOL)compact { return NSWidth(_split.bounds) < OTMinimumConversation + OTInspectorWidth; }

- (NSDictionary *)location:(NSDictionary *)model {
    return @{@"room":model[@"room_id"] ?: @0, @"thread":model[@"open_thread_msg_id"] ?: @0,
             @"panel":model[@"panel"] ?: @"", @"tab":model[@"search_tab"] ?: @0,
             @"query":[model[@"panel"] isEqual:@"search"] ? (model[@"server_search"] ?: @"") : @""};
}

- (NSData *)queue:(NSString *)action number:(uint64_t)number value:(NSString *)value extra:(NSString *)extra {
    NSDictionary *event = @{@"action":action, @"number":@(number), @"value":value ?: @"", @"extra":extra ?: @""};
    NSData *data = [NSJSONSerialization dataWithJSONObject:event options:0 error:nil];
    if (!data) return nil;
    if (!_events.count) [self wake];
    [_events addObject:data];
    return data;
}
- (void)route:(NSString *)action number:(uint64_t)number {
    [self queue:action number:number value:nil extra:nil];
}
- (void)cancelRoomRequest {
    // Only coalesce adjacent clicks. An intervening edit belongs to its original room.
    if (_roomRequest.origin && _roomRequest.roomID && _events.count && _events.lastObject == _roomRequest.lastEvent)
        [_events removeLastObject];
    _roomRequest = nil;
}
- (void)travel:(BOOL)forward {
    [self cancelRoomRequest];
    NSMutableArray *from = forward ? _forwardStack : _backStack;
    NSMutableArray *to = forward ? _backStack : _forwardStack;
    while (from.count) {
        NSDictionary *place = from.lastObject;
        [from removeLastObject];
        NSNumber *room = place[@"room"];
        if (![[_model[@"rooms"] valueForKey:@"id"] containsObject:room]) continue;
        _returning = !forward;
        NSDictionary *current = [self location:_model];
        [to addObject:current];
        NSString *panel = place[@"panel"];
        BOOL sameRoom = [room isEqual:_model[@"room_id"]];
        if (sameRoom) [self route:@"ShowConversation" number:0];
        else [self route:@"SelectRoom" number:room.unsignedLongLongValue];
        if (!panel.length && [current isEqual:place]) {
            _showList = NO;
            [self arrange];
            return;
        }
        if ([place[@"thread"] unsignedLongLongValue]) [self route:@"OpenThread" number:[place[@"thread"] unsignedLongLongValue]];
        else if (sameRoom && [_model[@"open_thread_msg_id"] unsignedLongLongValue]) [self route:@"CloseThread" number:0];
        NSString *open = @{@"search":@"OpenSearch", @"saved":@"ToggleSavedPanel", @"people":@"TogglePeoplePanel",
                           @"status":@"ToggleStatusPanel", @"info":@"ToggleInfoPanel", @"meetings":@"ToggleMeetingsPanel",
                           @"tabs":@"ToggleTabsPanel", @"manage":@"ToggleManagePanel", @"schedule":@"ToggleSchedulePanel"}[panel];
        if (open) [self route:open number:0];
        if ([panel isEqual:@"search"]) {
            [self queue:@"ServerSearchChange" number:0 value:place[@"query"] extra:nil];
            [self route:@"SetSearchTab" number:[place[@"tab"] unsignedLongLongValue]];
        }
        _roomRequest = [OTRoomRequest new];
        _roomRequest.roomID = room;
        _roomRequest.lastEvent = _events.lastObject;
        return;
    }
}
- (void)enqueue:(NSString *)action number:(uint64_t)number value:(NSString *)value extra:(NSString *)extra {
    if (_applying || _closing) return;
    if (_roomRequest && ([action hasSuffix:@"Panel"] || [@[@"OpenSearch",@"OpenNewChat",@"ShowConversation",
        @"ToggleSidebar",@"Back",@"EscapeKey",@"OpenThread",@"CloseThread",@"RevealMessage",@"LookupPerson",
        @"OpenFilePreview",@"CloseFilePreview",@"Find",@"Latest"] containsObject:action]))
        [self cancelRoomRequest];
    if ([action isEqual:@"ToggleSidebar"] && !_sidebar.superview && !_inspector.hidden && ![self fitsBothPanes]) {
        [self enqueue:@"ShowConversation" number:0 value:nil extra:nil];
        if ([_model[@"sidebar_visible"] boolValue]) return;
    }
    BOOL panel = [_model[@"panel"] length] > 0;
    BOOL left = OTInSidebar(_model[@"panel"]);
    if (left && [action isEqual:@"ToggleSidebar"]) {
        _showList = NO;
        [self route:@"ShowConversation" number:0];
        if (!self.compact && [_model[@"sidebar_visible"] boolValue]) [self route:@"ToggleSidebar" number:0];
        return;
    }
    if (left && [action isEqual:@"ShowConversation"]) _showList = YES;
    BOOL thread = [_model[@"open_thread_msg_id"] unsignedLongLongValue] != 0;
    if (panel && _parentPanels.count) {
        NSString *close = @{@"file":@"CloseFilePreview", @"saved":@"ToggleSavedPanel", @"search":@"ToggleSearchPanel",
                            @"tabs":@"ToggleTabsPanel", @"meetings":@"ToggleMeetingsPanel", @"manage":@"ToggleManagePanel",
                            @"schedule":@"ToggleSchedulePanel"}[_model[@"panel"]];
        if ([action isEqual:@"Back"] || [action isEqual:@"EscapeKey"] || [action isEqual:close]) {
            _returning = YES;
            NSString *parent = _parentPanels.lastObject;
            [_parentPanels removeLastObject];
            [self route:parent number:0];
            return;
        }
    }
    if ([action isEqual:@"JumpRoomSlot"] || [action isEqual:@"StepRoom"] || [action isEqual:@"StepUnread"]) {
        NSNumber *room = [_sidebar roomForCommand:action index:number];
        if (!room) { NSBeep(); return; }
        action = @"SelectRoom";
        number = room.unsignedLongLongValue;
    }
    if ([action isEqual:@"Find"]) {
        _showList = NO;
        if (panel) { _pendingFind = YES; [self route:@"ShowConversation" number:0]; }
        else { [self arrange]; [_conversation showFind]; }
        return;
    }
    if ([action isEqual:@"Latest"]) {
        _showList = NO;
        if (panel && self.compact) [self route:@"ShowConversation" number:0];
        [self arrange];
        [_conversation scrollToLatest];
        return;
    }
    if ([action isEqual:@"RevealMessage"]) {
        if (thread) [self route:@"CloseThread" number:0];
        if (panel) [self route:@"ShowConversation" number:0];
        _showList = NO;
        [_conversation revealMessage:@(number)];
        return;
    }
    if ([action isEqual:@"ForwardHistory"]) { [self travel:YES]; return; }
    if ([action isEqual:@"Back"] || [action isEqual:@"EscapeKey"]) {
        if (!panel && [_conversation closeFind]) return;
        if (left) {
            _showList = YES;
            [self route:@"ShowConversation" number:0];
            return;
        }
        if (panel || thread || [_model[@"editing_msg_id"] unsignedLongLongValue]) {
            [self route:@"EscapeKey" number:0]; return;
        }
        if (_sidebar.superview && [_sidebar clearSearch]) return;
        if (self.compact && !_showList && ![_backStack.lastObject[@"panel"] length]) {
            _showList = YES;
            [self arrange];
        } else if ([action isEqual:@"Back"] || [_backStack.lastObject[@"panel"] length]) [self travel:NO];
        else [_window makeFirstResponder:nil];
        return;
    }
    if (self.compact && [action isEqual:@"ToggleSidebar"]) {
        if ([_conversation closeFind]) return;
        if (thread && !_showList) [self route:@"CloseThread" number:0];
        else if (!_showList && [_backStack.lastObject[@"panel"] length]) [self travel:NO];
        else { _showList = !_showList; [self arrange]; }
        return;
    }
    if ([action isEqual:@"OpenSearch"] || [action isEqual:@"OpenNewChat"]) {
        if ([_model[@"panel"] isEqual:@"search"]) [_sidebar.page focusField];
        else _focusGlobal = YES;
    }
    if ([action isEqual:@"OpenThread"]) _showList = NO;
    BOOL select = [action isEqual:@"SelectRoom"];
    if (select && number == [_model[@"room_id"] unsignedLongLongValue] && !panel && !thread && !_roomRequest) {
        _showList = NO;
        [self arrange];
        return;
    }
    if ([action isEqual:@"ShowConversation"] && !panel) [_sidebar scrollToTop];
    if (select || [action isEqual:@"JumpToHit"] || [action isEqual:@"StartChatWith"]) {
        NSDictionary *origin = _roomRequest.origin ?: [self location:_model];
        [self cancelRoomRequest];
        _roomRequest = [OTRoomRequest new];
        _roomRequest.roomID = select ? @(number) : nil;
        _roomRequest.origin = origin;
        _roomRequest.lastEvent = [self queue:action number:number value:value extra:extra];
    } else [self queue:action number:number value:value extra:extra];
}
- (void)command:(id)sender {
    NSString *name = [sender representedObject];
    if ([name isEqual:@"FocusComposer"] || [name isEqual:@"FocusSearch"]) [self cancelRoomRequest];
    if ([name isEqual:@"FocusComposer"]) {
        _showList = NO;
        if (self.compact && [_model[@"panel"] length]) {
            _pendingComposer = YES;
            [self route:@"ShowConversation" number:0];
            return;
        }
        [self arrange];
        [_conversation focusComposer];
        return;
    }
    if ([name isEqual:@"FocusSearch"]) {
        if (self.compact) { _showList = YES; [self arrange]; }
        if (OTInSidebar(_model[@"panel"]) || !_sidebar.superview) {
            _focusFilter = YES;
            if ([_model[@"panel"] length]) [self route:@"ShowConversation" number:0];
            if (!self.compact && ![_model[@"sidebar_visible"] boolValue]) [self route:@"ToggleSidebar" number:0];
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
    if ([_model[@"recovering"] boolValue] && [@[@"OpenSearch",@"OpenNewChat",@"TogglePeoplePanel",
        @"ToggleMeetingsPanel",@"ToggleSavedPanel"] containsObject:action]) return NO;
    if ([action isEqual:@"SignIn"]) {
        BOOL reconnect = [_model[@"reconnect"] boolValue];
        item.title = reconnect ? @"Reconnect" : @"Sign In";
        return reconnect || [_model[@"signed_out"] boolValue];
    }
    if ([action isEqual:@"SignOut"]) return ![_model[@"signed_out"] boolValue];
    if (!_welcome.hidden) return NO;
    if ([action isEqual:@"ToggleTabsPanel"] && [_model[@"room_channel"] boolValue]) return NO;
    if ([action isEqual:@"ForwardHistory"]) return _forwardStack.count > 0;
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
    [self add:@"Filter Conversations" in:view action:@"FocusSearch" key:@"F"];
    [self add:@"Search Teams" in:view action:@"OpenSearch" key:@"k"];
    [self add:@"Find in Conversation" in:view action:@"Find" key:@"f"];
    [self add:@"Conversation Info" in:view action:@"ToggleInfoPanel" key:@"i"];
    [self add:@"Back" in:view action:@"Back" key:@"["];
    [self add:@"Forward" in:view action:@"ForwardHistory" key:@"]"];
    [self add:@"Latest Message" in:view action:@"Latest" key:@"j"];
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
    for (int i=0; i<9; i++) {
        [self add:[NSString stringWithFormat:@"Conversation %d",i+1] in:chat action:@"JumpRoomSlot" key:@(i+1).stringValue].tag = i;
    }
    for (int i=0; i<2; i++) {
        NSMenuItem *step = [self add:i ? @"Next Conversation" : @"Previous Conversation" in:chat action:@"StepRoom"
            key:[NSString stringWithFormat:@"%C",(unichar)(i ? NSDownArrowFunctionKey : NSUpArrowFunctionKey)]];
        step.tag = i;
        step.keyEquivalentModifierMask = NSEventModifierFlagOption;
        NSMenuItem *unread = [self add:i ? @"Next Unread" : @"Previous Unread" in:chat action:@"StepUnread" key:step.keyEquivalent];
        unread.tag = i;
        unread.keyEquivalentModifierMask = NSEventModifierFlagOption | NSEventModifierFlagShift;
    }
    NSMenu *window = submenu(bar,@"Window");
    [window addItemWithTitle:@"Minimize" action:@selector(performMiniaturize:) keyEquivalent:@"m"];
    [window addItemWithTitle:@"Close" action:@selector(performClose:) keyEquivalent:@"w"];
    NSApp.windowsMenu = window;
    NSApp.mainMenu = bar;
}
- (void)login:(id)sender { [self enqueue:@"SignIn" number:0 value:nil extra:nil]; }
- (void)setup {
    _events = [NSMutableArray array];
    _parentPanels = [NSMutableArray array];
    _backStack = [NSMutableArray array];
    _forwardStack = [NSMutableArray array];
    _showList = YES;
    _sidebarWidth = 300;
    NSRect rect = NSMakeRect(0,0,1260,756);
    _window = [[NSWindow alloc] initWithContentRect:rect styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskResizable|NSWindowStyleMaskFullSizeContentView|
        NSWindowStyleMaskClosable|NSWindowStyleMaskMiniaturizable backing:NSBackingStoreBuffered defer:NO];
    _window.title = @"OpenTeams Blood";
    _window.releasedWhenClosed = NO;
    _window.contentMinSize = NSMakeSize(390,520);
    _window.delegate = self;
    _window.titleVisibility = NSWindowTitleHidden;
    _window.titlebarAppearsTransparent = YES;
    _window.titlebarSeparatorStyle = NSTitlebarSeparatorStyleNone;
    _window.toolbarStyle = NSWindowToolbarStyleUnified;
    NSToolbar *toolbar = [[NSToolbar alloc] initWithIdentifier:@"Workspace"];
    toolbar.displayMode = NSToolbarDisplayModeIconOnly;
    if (@available(macOS 15.0,*)) toolbar.allowsDisplayModeCustomization = NO;
    _window.toolbar = toolbar;
    [_window center];
    [self buildMenu];
    __weak OTApp *weak = self;
    OTEmit emit = ^(NSString *action, unsigned long long number, NSString *value, NSString *extra) {
        [weak enqueue:action number:number value:value extra:extra];
    };
    _split = [[OTWorkspaceSplit alloc] initWithFrame:rect];
    _split.vertical = YES;
    _split.dividerStyle = NSSplitViewDividerStyleThin;
    _split.delegate = self;
    _sidebar = [[OTSidebar alloc] initWithEmit:emit];
    _sidebar.frame = NSMakeRect(0,0,_sidebarWidth,NSHeight(rect));
    _detail = [[OTDetail alloc] initWithFrame:NSMakeRect(_sidebarWidth+1,0,NSWidth(rect)-_sidebarWidth-1,NSHeight(rect))];
    _conversation = [[OTConversation alloc] initWithEmit:emit];
    _inspector = [[OTInspector alloc] initWithEmit:emit];
    _inspector.hidden = YES;
    _banner = caption(@"",12,NSFontWeightMedium);
    _banner.textColor = OTSecondary();
    _banner.selectable = YES;
    _banner.lineBreakMode = NSLineBreakByTruncatingTail;
    _reconnect = [NSButton buttonWithTitle:@"Reconnect" target:self action:@selector(login:)];
    _reconnect.hidden = YES;
    for (NSView *v in @[_conversation,_inspector,_banner,_reconnect]) [_detail addSubview:v];
    [_split addSubview:_sidebar];
    [_split addSubview:_detail];
    [_split setHoldingPriority:NSLayoutPriorityDefaultHigh forSubviewAtIndex:0];
    _split.wantsLayer = YES;
    NSView *root = [[NSView alloc] initWithFrame:rect];
    _window.contentView = root;
    _split.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    [root addSubview:_split];
    NSImage *icon = OTResolveAppIcon();
    NSImageView *image = [NSImageView imageViewWithImage:icon];
    image.imageScaling = NSImageScaleProportionallyUpOrDown;
    image.wantsLayer = YES;
    image.layer.shadowColor = NSColor.blackColor.CGColor;
    image.layer.shadowOpacity = 0.22;
    image.layer.shadowRadius = 12;
    image.layer.shadowOffset = NSMakeSize(0,-5);
    [image.widthAnchor constraintEqualToConstant:96].active = YES;
    [image.heightAnchor constraintEqualToConstant:96].active = YES;
    NSTextField *welcomeTitle = caption(@"OpenTeams Blood",26,NSFontWeightBold);
    _authDetail = caption(@"",13.5,NSFontWeightRegular);
    _authDetail.textColor = OTSecondary();
    _signIn = [NSButton buttonWithTitle:@"Sign in with Microsoft" target:self action:@selector(login:)];
    _signIn.controlSize = NSControlSizeLarge;
    _signIn.bezelColor = OTSelection();
    _signIn.contentTintColor = NSColor.whiteColor;
    _signIn.wantsLayer = YES;
    [_signIn.widthAnchor constraintGreaterThanOrEqualToConstant:232].active = YES;
    [_signIn.heightAnchor constraintEqualToConstant:38].active = YES;
    _signIn.keyEquivalent = @"\r";
    NSTextField *keychainHint = caption(@"Your credentials stay in macOS Keychain",11.5,NSFontWeightRegular);
    keychainHint.textColor = NSColor.tertiaryLabelColor;
    [NSWorkspace.sharedWorkspace.notificationCenter addObserver:self selector:@selector(updateMaterials:)
        name:NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification object:nil];
    [self updateMaterials:nil];
    _welcome = [NSStackView stackViewWithViews:@[image,welcomeTitle,_authDetail,_signIn,keychainHint]];
    _welcome.orientation = NSUserInterfaceLayoutOrientationVertical;
    _welcome.alignment = NSLayoutAttributeCenterX;
    _welcome.spacing = 12;
    [_welcome setCustomSpacing:18 afterView:image];
    [_welcome setCustomSpacing:22 afterView:_authDetail];
    [_welcome setCustomSpacing:14 afterView:_signIn];
    _welcome.translatesAutoresizingMaskIntoConstraints = NO;
    [_detail addSubview:_welcome];
    [NSLayoutConstraint activateConstraints:@[[_welcome.centerXAnchor constraintEqualToAnchor:_detail.centerXAnchor],
        [_welcome.centerYAnchor constraintEqualToAnchor:_detail.centerYAnchor],[_authDetail.widthAnchor constraintLessThanOrEqualToConstant:520]]];
}
- (void)updateMaterials:(NSNotification *)notification {
    [self useWindowGlass:OTUseGlass()];
}
- (void)styleSignInButton:(NSString *)title {
    _signIn.title = title;
    _signIn.attributedTitle = [[NSAttributedString alloc] initWithString:title attributes:@{
        NSFontAttributeName:[NSFont systemFontOfSize:14 weight:NSFontWeightSemibold],
        NSForegroundColorAttributeName:NSColor.whiteColor
    }];
    _signIn.bezelColor = OTSelection();
    _signIn.contentTintColor = NSColor.whiteColor;
    BOOL offline = NSApp.activationPolicy == NSApplicationActivationPolicyProhibited || !OTUseGlass();
    _signIn.bordered = !offline;
    _signIn.wantsLayer = YES;
    _signIn.layer.cornerRadius = 19;
    _signIn.layer.masksToBounds = YES;
    [_window.effectiveAppearance performAsCurrentDrawingAppearance:^{
        self->_signIn.layer.backgroundColor = offline ? OTSelection().CGColor : nil;
        self->_signIn.layer.borderWidth = offline ? 0.5 : 0;
        self->_signIn.layer.borderColor = offline ? [NSColor.whiteColor colorWithAlphaComponent:0.18].CGColor : nil;
    }];
}
- (void)useWindowGlass:(BOOL)glass {
    [_backdrop removeFromSuperview];
    _backdrop = nil;
#if __MAC_OS_X_VERSION_MAX_ALLOWED >= 260000
    if (@available(macOS 26.0, *)) {
        _signIn.bezelStyle = glass ? NSBezelStyleGlass : NSBezelStylePush;
        if (glass) {
            NSView *root = _window.contentView;
            NSVisualEffectView *base = [[NSVisualEffectView alloc] initWithFrame:root.bounds];
            base.material = NSVisualEffectMaterialSidebar;
            base.blendingMode = NSVisualEffectBlendingModeBehindWindow;
            base.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
            NSGlassEffectView *surface = [[NSGlassEffectView alloc] initWithFrame:base.bounds];
            surface.style = NSGlassEffectViewStyleClear;
            surface.cornerRadius = 0;
            surface.autoresizingMask = base.autoresizingMask;
            [base addSubview:surface];
            [root addSubview:base positioned:NSWindowBelow relativeTo:_split];
            _backdrop = base;
        }
    }
#endif
    [self styleSignInButton:_signIn.title.length ? _signIn.title : @"Sign in with Microsoft"];
    _window.opaque = !_backdrop;
    _sidebar.needsLayout = YES;
    _sidebar.page.needsLayout = YES;
    _inspector.needsLayout = YES;
    _inspector.needsDisplay = YES;
    _window.backgroundColor = _backdrop ? NSColor.clearColor : NSColor.windowBackgroundColor;
    if (!OTMotionEnabled()) [_welcome.layer removeAnimationForKey:@"ot.navigation"];
    for (NSView *view in @[_sidebar,_sidebar.currentContent,_detail,_conversation,_conversation.activeScroll,_inspector.transitionView,_banner]) {
        if (!OTMotionEnabled()) [view.layer removeAnimationForKey:@"ot.navigation"];
        view.needsDisplay = YES;
    }
}
- (BOOL)fitsBothPanes {
    return NSWidth(_split.bounds) >= OTMinimumSidebar + _split.dividerThickness + OTMinimumConversation + OTInspectorWidth;
}
- (CGFloat)splitView:(NSSplitView *)sv constrainMinCoordinate:(CGFloat)x ofSubviewAt:(NSInteger)i { return OTMinimumSidebar; }
- (CGFloat)splitView:(NSSplitView *)sv constrainMaxCoordinate:(CGFloat)x ofSubviewAt:(NSInteger)i {
    return MIN(400,NSWidth(sv.bounds)-sv.dividerThickness-OTMinimumConversation-(_inspector.hidden ? 0 : OTInspectorWidth));
}
- (BOOL)splitView:(NSSplitView *)sv shouldAdjustSizeOfSubview:(NSView *)view {
    return view != _sidebar || !_detail.superview;
}
- (void)splitViewDidResizeSubviews:(NSNotification *)notification {
    if (_model && !_applying && _detail.superview && _sidebar.superview && !self.compact && NSWidth(_sidebar.frame)>=OTMinimumSidebar) _sidebarWidth = NSWidth(_sidebar.frame);
    [self layoutDetail];
}
- (void)arrange {
    [self arrangePanes];
    // A queued click can arrive before AppKit draws the new header.
    [_split layoutSubtreeIfNeeded];
}
- (void)windowDidResize:(NSNotification *)notification { [self arrangePanes]; }
// At screen size AppKit can move the buttons without a resize notification.
- (void)windowDidEndLiveResize:(NSNotification *)notification { [self arrange]; }
- (void)windowDidEnterFullScreen:(NSNotification *)notification { [self arrange]; }
- (void)windowDidExitFullScreen:(NSNotification *)notification { [self arrange]; }
- (NSApplicationPresentationOptions)window:(NSWindow *)window willUseFullScreenPresentationOptions:(NSApplicationPresentationOptions)options {
    return options | NSApplicationPresentationAutoHideToolbar;
}
- (void)layoutDetail {
    CGFloat width = NSWidth(_detail.bounds), height = NSHeight(_detail.bounds);
    CGFloat titlebarInset = OTWindowControlsInset(_split);
    CGFloat bannerHeight = _reconnect.hidden ? 28 : 38;
    CGFloat inset = _banner.hidden ? 0 : (titlebarInset ? OTTitlebarHeight : bannerHeight);
    if (_detail.statusHeight != inset) {
        _detail.statusHeight = inset;
        _detail.needsDisplay = YES;
    }
    BOOL onlyPanel = self.compact && !_inspector.hidden;
    _inspector.compact = onlyPanel;
    _conversation.hidden = !_welcome.hidden || onlyPanel;
    CGFloat panel = onlyPanel ? width : OTInspectorWidth;
    CGFloat button = _reconnect.hidden ? 0 : 110;
    CGFloat left = MAX(titlebarInset-NSMinX(_detail.frame),12);
    _banner.frame = NSMakeRect(left,height-inset+floor((inset-18)/2),MAX(1,width-left-12-button),18);
    _reconnect.frame = NSMakeRect(width-116,height-(inset+30)/2,108,30);
    _conversation.sidebarHidden = !_sidebar.superview;
    CGFloat paneHeight = MAX(1,height-inset);
    if (!onlyPanel) _conversation.frame = NSMakeRect(0,0,_inspector.hidden ? width : MAX(1,width-panel),paneHeight);
    _inspector.frame = NSMakeRect(width-panel,0,panel,paneHeight);
}
- (void)arrangePanes {
    _sidebar.page.needsLayout = YES;
    _conversation.needsLayout = YES;
    _inspector.needsLayout = YES;
    BOOL left = OTInSidebar(_model[@"panel"]);
    BOOL listOnly = self.compact && _welcome.hidden && (left || (_showList && _inspector.hidden));
    BOOL rail = _welcome.hidden && !self.compact && (left || ([_model[@"sidebar_visible"] boolValue] &&
        (_inspector.hidden || [self fitsBothPanes])));
    BOOL wasList = _sidebar.listOnly;
    BOOL hadSidebar = _sidebar.superview != nil;
    _sidebar.listOnly = listOnly;
    if (listOnly) {
        if (!_sidebar.superview) [_split addSubview:_sidebar];
        [_detail removeFromSuperview];
        [_split adjustSubviews];
        if (!wasList && _shown) OTTransition(_sidebar.currentContent,0,NO);
        return;
    }
    if (!_detail.superview) [_split addSubview:_detail];
    if (rail && !_sidebar.superview) {
        [_split addSubview:_sidebar positioned:NSWindowBelow relativeTo:_detail];
        [_split setHoldingPriority:NSLayoutPriorityDefaultHigh forSubviewAtIndex:0];
    } else if (!rail && _sidebar.superview) [_sidebar removeFromSuperview];
    [_split adjustSubviews];
    if (rail) {
        CGFloat desired = MAX(OTMinimumSidebar,MIN(_sidebarWidth,[self splitView:_split constrainMaxCoordinate:NSWidth(_split.bounds) ofSubviewAt:0]));
        if (fabs(NSWidth(_sidebar.frame)-desired) > 0.5) [_split setPosition:desired ofDividerAtIndex:0];
    }
    [self layoutDetail];
    if (wasList && _shown) OTTransition(_conversation.activeScroll,28,NO);
    else if (rail && !hadSidebar && _shown) OTTransition(_sidebar.currentContent,0,NO);
}
- (void)apply:(NSDictionary *)model {
    BOOL signedOut = [model[@"signed_out"] boolValue];
    BOOL restoring = _roomRequest && !_roomRequest.origin;
    BOOL queued = _roomRequest.lastEvent && [_events indexOfObjectIdenticalTo:_roomRequest.lastEvent] != NSNotFound;
    // Back and Forward can restore a room, a panel, its query and its tab in separate events.
    // The last event supplies a complete model. Keep the old page visible until then.
    if (restoring && queued && !signedOut) return;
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
    NSDictionary *previous = _model;
    BOOL wasWelcome = !_welcome.hidden;
    BOOL returning = _returning;
    _returning = NO;
    NSString *previousPanel = _model[@"panel"] ?: @"";
    NSString *newPanel = model[@"panel"] ?: @"";
    BOOL panelChanged = ![previousPanel isEqual:newPanel];
    if (panelChanged) {
        if (!newPanel.length) [_parentPanels removeAllObjects];
        else if ([previousPanel isEqual:@"info"] && [@[@"file",@"manage",@"tabs",@"schedule"] containsObject:newPanel])
            [_parentPanels addObject:@"ToggleInfoPanel"];
        else if ([previousPanel isEqual:@"people"] && [newPanel isEqual:@"search"])
            [_parentPanels addObject:@"TogglePeoplePanel"];
        else if ([previousPanel isEqual:@"status"] && [@[@"saved",@"meetings"] containsObject:newPanel])
            [_parentPanels addObject:@"ToggleStatusPanel"];
        else [_parentPanels removeAllObjects];
    }
    BOOL moved = ![_model[@"room_id"] isEqual:model[@"room_id"]] || (previousPanel.length && !newPanel.length);
    // A refresh or an earlier click can produce the destination before the last click is delivered.
    BOOL arrived = _roomRequest && !queued && (restoring || !newPanel.length) &&
        (_roomRequest.roomID ? [_roomRequest.roomID isEqual:model[@"room_id"]] : moved);
    if (arrived) {
        _showList = OTInSidebar(newPanel);
        if (_roomRequest.origin && ![_roomRequest.origin isEqual:[self location:model]] && !signedOut) {
            [_backStack addObject:_roomRequest.origin];
            if (_backStack.count > 64) [_backStack removeObjectAtIndex:0];
            [_forwardStack removeAllObjects];
        }
        _roomRequest = nil;
    } else if (_roomRequest && !_roomRequest.roomID && !queued && newPanel.length) {
        // Only a completed lookup can reject a pending chat. While it runs, Back follows edits to Search.
        if (![model[@"loading"] boolValue] && ([model[@"lookup_notice"] length] || [previous[@"loading"] boolValue]))
            [self cancelRoomRequest];
        else if ([newPanel isEqual:@"search"]) _roomRequest.origin = [self location:model];
    } else if (_roomRequest.roomID && ![[model[@"rooms"] valueForKey:@"id"] containsObject:_roomRequest.roomID]) {
        [self cancelRoomRequest];
    }
    if ([_model isEqual:model]) {
        if (arrived) [self arrange];
        return;
    }
    _applying = YES;
    if (signedOut && _model && ![_model[@"signed_out"] boolValue]) {
        _roomRequest = nil;
        _pendingFind = _focusFilter = _pendingComposer = _focusGlobal = NO;
        [_window makeFirstResponder:nil];
        [_window.undoManager removeAllActions];
        [_events removeAllObjects];
        [_backStack removeAllObjects];
        [_forwardStack removeAllObjects];
        _showList = YES;
    }
    _model = model;
    BOOL welcome = signedOut || (![model[@"live"] boolValue] && ![model[@"rooms"] count]);
    _window.appearance = [NSAppearance appearanceNamed:[model[@"dark_mode"] boolValue] ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua];
    _welcome.hidden = !welcome;
    BOOL reconnect = [model[@"reconnect"] boolValue];
    _reconnect.hidden = !reconnect || welcome;
    [self styleSignInButton:reconnect ? @"Reconnect" : @"Sign in with Microsoft"];
    _signIn.enabled = signedOut || reconnect;
    _signIn.hidden = !_signIn.enabled;
    _authDetail.stringValue = [model[@"status_detail"] length] ? model[@"status_detail"] : @"Connect your Microsoft Teams account";
    _authDetail.toolTip = _authDetail.stringValue;
    _banner.stringValue = model[@"status_banner"];
    _banner.toolTip = _banner.stringValue;
    _banner.hidden = welcome || !_banner.stringValue.length;
    _conversation.hidden = welcome;
    BOOL left = OTInSidebar(newPanel);
    BOOL hadSidebar = _sidebar.superview != nil;
    _inspector.hidden = welcome || left || !newPanel.length;
    _sidebar.page.showsChild = left && _parentPanels.count;
    NSScrollView *previousScroll = _conversation.activeScroll;
    CGFloat previousHeight = _detail.statusHeight;
    [_sidebar apply:model];
    [_conversation apply:model];
    [_inspector apply:left ? @{} : model];
    [self arrangePanes];
    // Keep background refreshes coalesced when the same controls occupy the header.
    BOOL sidebarChanged = _sidebar.listOnly &&
        (reconnect != [previous[@"reconnect"] boolValue] ||
         ![model[@"status_banner"] isEqual:previous[@"status_banner"]] ||
         ![(model[@"lookup_notice"] ?: @"") isEqual:(previous[@"lookup_notice"] ?: @"")]);
    if (sidebarChanged || panelChanged || moved || welcome != wasWelcome || hadSidebar != (_sidebar.superview != nil) ||
        previousHeight != _detail.statusHeight || previousScroll != _conversation.activeScroll)
        [_split layoutSubtreeIfNeeded];
    if (previous) {
        if (welcome != wasWelcome) {
            OTTransition(welcome ? _welcome : _conversation.activeScroll,12,NO);
        } else if (panelChanged) {
            if (newPanel.length && !left) OTTransition(_inspector.transitionView,returning ? -24 : 24,NO);
            else if (hadSidebar && _sidebar.superview && (left || OTInSidebar(previousPanel)))
                OTTransition(_sidebar.currentContent,0,NO);
        }
        if (!_banner.hidden && ![model[@"status_banner"] isEqual:previous[@"status_banner"]]) OTTransition(_banner,0,NO);
    }
    if (_focusGlobal && [model[@"panel"] isEqual:@"search"]) { [_sidebar.page focusField]; _focusGlobal = NO; }
    if (_pendingComposer && _inspector.hidden) { [_conversation focusComposer]; _pendingComposer = NO; }
    if (_pendingFind && _inspector.hidden) { [_conversation showFind]; _pendingFind = NO; }
    if (_focusFilter && _sidebar.superview && !left) {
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
    NSView *view = _window.contentView.superview;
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
