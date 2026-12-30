#import "OTApp.m"
#include <assert.h>

static id control(NSView *root, Class type, NSString *name) {
    if (root.hidden) return nil;
    if ([root isKindOfClass:type] && (!name || [root.accessibilityLabel isEqual:name])) return root;
    for (NSView *child in root.subviews) {
        id match = control(child,type,name);
        if (match) return match;
    }
    return nil;
}

static NSDictionary *room(int index, NSString *name, NSString *initials, NSString *preview) {
    return @{@"index":@(index), @"id":@(index+1), @"title":name, @"initials":initials, @"preview":preview, @"last_arrival_ms":@1798340400000,
             @"pinned":@(index==0), @"channel":@(index>=4), @"unread":@(index==1 ? 3 : 0)};
}

static NSDictionary *message(int index, NSString *body) {
    return @{@"id":@(index), @"sender":index==2 ? @"You" : @"Avery", @"initials":@"AV", @"body":body,
             @"from_me":@(index==2), @"time":[NSString stringWithFormat:@"10:%02d",14+index],
             @"arrival_ms":@1798340400000, @"reactions":@[], @"replies":@[]};
}

static NSMutableDictionary *sample(void) {
    return [@{@"live":@YES, @"sidebar_visible":@YES, @"search":@"", @"panel":@"search",
              @"status_banner":@"", @"collapsed_pinned":@NO, @"collapsed_chats":@NO, @"collapsed_channels":@NO,
              @"rooms":@[room(0,@"Design review",@"DR",@"Let’s check the new icon."),
                         room(1,@"Jordan Lee",@"JL",@"The slides are ready."),
                         room(2,@"Morgan Chen",@"MC",@"See you at ten."),
                         room(3,@"Planning",@"PL",@"I moved the review to Friday."),
                         room(4,@"Mac client",@"MC",@"New build available"),
                         room(5,@"Announcements",@"AN",@"Welcome to the team!")],
              @"room_title":@"Design review", @"room_topic":@"Mac client", @"room_loaded":@YES,
              @"room_id":@1, @"selected_room":@0, @"open_thread_msg_id":@0, @"editing_msg_id":@0,
              @"messages":@[message(1,@"Is the icon ready for review?"),
                            message(2,@"Yes, I added the light and dark versions."),
                            message(3,@"Could we check it at Dock size, too?")],
              @"composer":@"I’ll add a screenshot.", @"thread_composer":@"", @"edit_field":@"",
              @"server_search":@"review", @"search_complete":@YES, @"search_tab":@0,
              @"search_hits":@[@{@"sender":@"Avery",@"title":@"Design review",@"preview":@"Is the icon ready for review?",@"chat":@"1"},
                                @{@"sender":@"Morgan",@"title":@"Planning",@"preview":@"I moved the review to Friday.",@"chat":@"4"}]}
            mutableCopy];
}

static void present(OTApp *app, NSDictionary *state) {
    [app apply:[state copy]];
    [app.split layoutSubtreeIfNeeded];
    [app.window displayIfNeeded];
}

static NSRect buttonRect(NSButton *button) {
    assert(button.window && button.enabled && !button.hiddenOrHasHiddenAncestor);
    NSRect rect = [button convertRect:button.bounds toView:nil];
    NSView *hit = [button.window.contentView.superview hitTest:NSMakePoint(NSMidX(rect),NSMidY(rect))];
    assert([hit isDescendantOf:button]);
    return rect;
}

static void checkSidebarFade(NSView *view) {
    CAAnimation *motion = [view.layer animationForKey:@"ot.navigation"];
    if (OTMotionEnabled()) {
        assert([motion isKindOfClass:CAPropertyAnimation.class]);
        assert([((CAPropertyAnimation *)motion).keyPath isEqual:@"opacity"]);
    } else assert(!motion);
}

static void checkSidebarCorners(OTApp *app) {
    NSMutableDictionary *state = sample();
    state[@"panel"] = @"";
    app.showList = YES;
    for (NSNumber *width in @[@1160, @390]) {
        [app.window setContentSize:NSMakeSize(width.doubleValue,600)];
        [app arrange];
        for (NSNumber *dark in @[@NO, @YES]) {
            state[@"dark_mode"] = dark;
            present(app,state);
            NSView *view = app.sidebar;
            NSTableView *list = control(view,NSTableView.class,@"Conversations");
            NSRect viewport = [list.enclosingScrollView convertRect:list.enclosingScrollView.bounds toView:view];
            assert(NSMinX(viewport) >= 6 && NSMaxX(viewport) <= NSWidth(view.bounds)-6);
            NSButton *search = control(view,NSButton.class,@"Search Teams");
            OTSegmentBar *filters = control(view,OTSegmentBar.class,nil);
            assert(NSMidX(search.frame)==NSMidX(view.bounds) && NSMidX(filters.frame)==NSMidX(view.bounds));
            NSBitmapImageRep *image = [view bitmapImageRepForCachingDisplayInRect:view.bounds];
            [view cacheDisplayInRect:view.bounds toBitmapImageRep:image];
            CGFloat scale = image.pixelsWide / NSWidth(view.bounds);
            for (int i=0; i<4; i++) {
                CGFloat (^shade)(NSInteger,NSInteger) = ^CGFloat(NSInteger x, NSInteger y) {
                    NSInteger px = i&1 ? image.pixelsWide-1-x*scale : x*scale;
                    NSInteger py = i&2 ? image.pixelsHigh-1-y*scale : y*scale;
                    return [[image colorAtX:px y:py] colorUsingColorSpace:NSColorSpace.sRGBColorSpace].greenComponent;
                };
                CGFloat canvas = shade(2,34), panel = shade(12,34);
                assert(fabs(panel-canvas) > .02);
                assert(fabs(shade(4,34)-canvas) < .01 && fabs(shade(34,4)-canvas) < .01);
                assert(fabs(shade(6,34)-panel) < .01 && fabs(shade(34,6)-panel) < .01);
                // The 16 pt window corner crosses the diagonal near 4.7 pt.
                // A parallel 5 pt inset puts the inner edge near 8.2 pt on each axis.
                if (@available(macOS 26.0,*)) {
                    assert(fabs(shade(7,7)-canvas) < .01);
                    assert(fabs(shade(9,9)-panel) < .01);
                }
            }
        }
    }
    puts("PASS sidebar follows all four window corners in light and dark, wide and compact");
}

static void checkWindowControls(OTApp *app) {
    NSWindow *window = app.window;
    NSMutableDictionary *state = sample();
    state[@"panel"] = @"";
    app.showList = NO;
    for (NSNumber *width in @[@1160,@390,@1160]) {
        [window setContentSize:NSMakeSize(width.doubleValue,600)];
        [app arrange];
        present(app,state);
        NSRect red = buttonRect([window standardWindowButton:NSWindowCloseButton]);
        NSRect yellow = buttonRect([window standardWindowButton:NSWindowMiniaturizeButton]);
        NSRect green = buttonRect([window standardWindowButton:NSWindowZoomButton]);
        assert(NSMidY(red)==NSMidY(yellow) && NSMidY(yellow)==NSMidY(green));
        BOOL compact = width.intValue==390;
        NSRect neighbor = buttonRect(control(app.split,NSButton.class,compact ? @"Show chats" : @"New Chat"));
        if (@available(macOS 26.0,*)) {
            assert(fabs(NSMidY(green)-NSMidY(neighbor)) <= 1);
            assert(fabs(NSMidX(red)-26) <= 1);
            assert(fabs((NSMidX(yellow)-NSMidX(red))-23) <= 1);
            assert(fabs((NSMidX(green)-NSMidX(yellow))-23) <= 1);
            assert(fabs(NSMidX(red)-(NSHeight(window.frame)-NSMidY(red))) <= 1);
        }
        assert(NSMinX(neighbor)-NSMaxX(green) >= 10);
        for (NSString *label in @[@"Conversation info",@"Find in chat",@"Conversation options"])
            assert(NSMidY(buttonRect(control(app.split,NSButton.class,label))) == NSMidY(neighbor));
        if (!compact) {
            state[@"panel"] = @"info";
            present(app,state);
            assert(NSMidY(buttonRect(control(app.inspector,NSButton.class,@"Close inspector"))) == NSMidY(neighbor));
            state[@"panel"] = @"";
            present(app,state);
        }
        state[@"status_banner"] = @"Offline";
        for (NSNumber *retry in @[@YES, @NO]) {
            state[@"reconnect"] = retry;
            present(app,state);
            NSRect banner = [app.banner convertRect:app.banner.bounds toView:nil];
            assert(NSMinY(green) >= NSMaxY(app.conversation.frame));
            assert(NSMinX(banner) > NSMaxX(green));
            if (!compact) assert(NSMinX(app.banner.frame)==12);
            if (retry.boolValue) {
                NSRect reconnect = buttonRect(app.reconnect);
                assert(NSMidY(reconnect)==NSMidY(neighbor));
                assert(NSMaxX(banner)<=NSMinX(reconnect));
            }
            assert(fabs(NSMidY(banner)-NSMidY(neighbor)) <= 1);
        }
        state[@"status_banner"] = @"";
    }
    NSApplicationPresentationOptions proposed = NSApplicationPresentationFullScreen|NSApplicationPresentationAutoHideDock;
    NSApplicationPresentationOptions options = [window.delegate window:window willUseFullScreenPresentationOptions:proposed];
    assert((options & proposed) == proposed && (options & NSApplicationPresentationAutoHideToolbar));
    puts("PASS native window buttons align with chat actions and offline controls and hide in full screen");
}

// AppKit only lets the window server set the full-screen bit. Model the first
// layout, when the buttons can still be attached to the original window.
@interface OTTransitionWindow : NSWindow
@property BOOL entering;
@property NSButton *detachedZoom;
@end

@implementation OTTransitionWindow
- (NSWindowStyleMask)styleMask {
    return [super styleMask] | (_entering ? NSWindowStyleMaskFullScreen : 0);
}
- (NSButton *)standardWindowButton:(NSWindowButton)button {
    if (button == NSWindowZoomButton && _detachedZoom) return _detachedZoom;
    return [super standardWindowButton:button];
}
@end

static void checkTransitionInset(void) {
    OTTransitionWindow *window = [[OTTransitionWindow alloc] initWithContentRect:NSMakeRect(0,0,700,520)
        styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskResizable|NSWindowStyleMaskClosable|NSWindowStyleMaskFullSizeContentView
        backing:NSBackingStoreBuffered defer:NO];
    [window.contentView.superview layoutSubtreeIfNeeded];
    CGFloat inset = OTWindowControlsInset(window.contentView);
    assert(inset > 0);
    window.entering = YES;
    assert(OTWindowControlsInset(window.contentView)==0);
    window.entering = NO;
    window.detachedZoom = [[NSButton alloc] initWithFrame:NSMakeRect(65,490,14,14)];
    assert(OTWindowControlsInset(window.contentView)==0);
    window.detachedZoom = nil;
    assert(OTWindowControlsInset(window.contentView)==inset);
    puts("PASS full-screen style and detached zoom release the inset before any resize");
}

static void setWindowControls(OTApp *app, BOOL visible, NSNotificationName name) {
    for (NSNumber *type in @[@(NSWindowCloseButton),@(NSWindowMiniaturizeButton),@(NSWindowZoomButton)])
        [app.window standardWindowButton:type.integerValue].hidden = !visible;
    [NSNotificationCenter.defaultCenter postNotificationName:name object:app.window];
}

static void checkFixedPaneInsets(OTApp *app) {
    NSWindow *window = app.window;
    NSMutableDictionary *state = sample();
    state[@"sidebar_visible"] = @NO;
    app.showList = NO;
    for (NSString *panel in @[@"",@"info"]) {
        [window setContentSize:panel.length ? NSMakeSize(390,520) : NSMakeSize(1160,760)];
        state[@"panel"] = panel;
        present(app,state);
        NSButton *back = control(app.split,NSButton.class,panel.length ? @"Close inspector" : @"Show chats");
        NSRect pane = back.superview.bounds;
        NSRect original = buttonRect(back);
        NSRect green = buttonRect([window standardWindowButton:NSWindowZoomButton]);
        assert(NSMinX(original) >= NSMaxX(green)+10);
        setWindowControls(app,NO,NSWindowDidEnterFullScreenNotification);
        assert(NSEqualRects(pane,back.superview.bounds));
        assert(NSMinX(buttonRect(back))==10);
        state[@"dark_mode"] = @(![state[@"dark_mode"] boolValue]);
        present(app,state);
        assert(NSMinX(buttonRect(back))==10);
        setWindowControls(app,YES,NSWindowDidExitFullScreenNotification);
        assert(NSEqualRects(pane,back.superview.bounds));
        assert(NSEqualRects(buttonRect(back),original));
        // Hit-test immediately, before either full-screen completion callback.
        setWindowControls(app,NO,NSWindowDidEndLiveResizeNotification);
        assert(NSMinX(buttonRect(back))==10);
        setWindowControls(app,YES,NSWindowDidEndLiveResizeNotification);
        assert(NSEqualRects(buttonRect(back),original));
    }
    state[@"panel"] = @"saved";
    state[@"sidebar_visible"] = @YES;
    state[@"status_banner"] = @"Offline · Saved chats";
    state[@"reconnect"] = @YES;
    for (NSNumber *width in @[@270,@300]) {
        [window setContentSize:NSMakeSize(1260,760)];
        present(app,state);
        [app.split setPosition:width.doubleValue ofDividerAtIndex:0];
        [app.split layoutSubtreeIfNeeded];
        NSTextField *title = control(app.sidebar.page,NSTextField.class,nil);
        assert([title.stringValue isEqual:@"Saved Messages"]);
        NSRect pane = app.sidebar.page.bounds, original = title.frame;
        CGFloat retryY = NSMidY(buttonRect(app.reconnect));
        assert(NSWidth(pane)==width.doubleValue);
        setWindowControls(app,NO,NSWindowDidEnterFullScreenNotification);
        assert(fabs(NSMidX(title.frame)-NSMidX(pane)) <= 1);
        assert(NSMidY(buttonRect(app.reconnect)) > retryY);
        [window setContentSize:NSMakeSize(1160,760)];
        setWindowControls(app,YES,NSWindowDidExitFullScreenNotification);
        assert(NSEqualRects(pane,app.sidebar.page.bounds));
        assert(NSEqualRects(title.frame,original));
        assert(NSMidY(buttonRect(app.reconnect))==retryY);
        NSRect green = buttonRect([window standardWindowButton:NSWindowZoomButton]);
        assert(NSMinX([title convertRect:title.bounds toView:nil]) >= NSMaxX(green)+10);
    }
    puts("PASS Back hit targets and Saved Messages release and restore clearance without resizing their pane");
}

static void checkSplitThreadHeader(OTApp *app) {
    NSMutableDictionary *state = sample();
    state[@"panel"] = @"";
    state[@"open_thread_msg_id"] = @1;
    for (NSNumber *width in @[@671,@699,@1160,@1260]) {
        [app.window setContentSize:NSMakeSize(width.doubleValue,660)];
        state[@"sidebar_visible"] = @(width.intValue==1260);
        [app arrange];
        present(app,state);
        NSRect find = buttonRect(control(app.split,NSButton.class,@"Find in chat"));
        NSRect close = buttonRect(control(app.split,NSButton.class,@"Close thread"));
        assert(NSMidY(find)==NSMidY(close));
        if (!app.sidebar.superview) {
            NSRect back = buttonRect(control(app.split,NSButton.class,@"Show chats"));
            assert(NSMidY(back)==NSMidY(close));
        }
    }
    puts("PASS split thread actions share a center line with chat actions with or without the sidebar");
}

static void checkImmediateBackTarget(OTApp *app) {
    NSMutableDictionary *state = sample();
    state[@"panel"] = @"";
    state[@"sidebar_visible"] = @NO;
    app.showList = NO;
    [app.window setContentSize:NSMakeSize(390,520)];
    present(app,state);
    NSRect original = buttonRect(control(app.conversation,NSButton.class,@"Show chats"));
    for (NSNumber *thread in @[@1,@0]) {
        state[@"open_thread_msg_id"] = thread;
        [app apply:[state copy]];
        NSString *label = thread.boolValue ? @"Close thread" : @"Show chats";
        assert(NSEqualRects(buttonRect(control(app.conversation,NSButton.class,label)),original));
    }
    // An input event can already be queued. Don't let present() force layout before hit-testing.
    for (NSString *panel in @[@"info",@""]) {
        state[@"panel"] = panel;
        NSString *label = panel.length ? @"Close inspector" : @"Show chats";
        [app apply:[state copy]];
        NSButton *back = control(app.split,NSButton.class,label);
        assert(NSEqualRects(buttonRect(back),original));
        state[@"status_banner"] = @"Offline";
        state[@"reconnect"] = @YES;
        [app apply:[state copy]];
        assert(NSMaxY(buttonRect(back)) < NSMinY(buttonRect(app.reconnect)));
        state[@"status_banner"] = @"";
        state[@"reconnect"] = @NO;
        [app apply:[state copy]];
        assert(NSEqualRects(buttonRect(back),original));
    }
    state[@"status_banner"] = @"Offline";
    present(app,state);
    [app enqueue:@"ToggleSidebar" number:0 value:nil extra:nil];
    assert(!app.detail.superview);
    state[@"reconnect"] = @YES;
    [app apply:[state copy]];
    buttonRect(control(app.sidebar,NSButton.class,@"Reconnect"));
    assert(control(app.sidebar,NSTextField.class,@"Status"));
    state[@"status_banner"] = @"";
    state[@"reconnect"] = @NO;
    [app apply:[state copy]];
    buttonRect(control(app.sidebar,NSButton.class,@"New Chat"));
    assert(!control(app.sidebar,NSTextField.class,@"Status"));
    [app enqueue:@"SelectRoom" number:1 value:nil extra:nil];
    assert(NSEqualRects(buttonRect(control(app.conversation,NSButton.class,@"Show chats")),original));
    puts("PASS Back receives the next click in a thread, in Info and after clearing a warning");
}

static void checkTitlebarNavigation(OTApp *app) {
    NSMutableDictionary *state = sample();
    state[@"panel"] = @"";
    app.showList = NO;
    for (NSNumber *width in @[@390,@699,@1160]) {
        [app.window setContentSize:NSMakeSize(width.doubleValue,520)];
        [app arrange];
        present(app,state);
        NSRect title = buttonRect(control(app.conversation,NSButton.class,@"Conversation info"));
        if (!app.compact) {
            NSPoint middle = [app.conversation convertPoint:NSMakePoint(NSMidX(app.conversation.bounds),30) toView:nil];
            NSView *hit = [app.window.contentView.superview hitTest:middle];
            assert(NSMaxX(title) < middle.x && ![hit isKindOfClass:NSControl.class]);
            continue;
        }
        NSRect back = buttonRect(control(app.conversation,NSButton.class,@"Show chats"));
        assert(NSMaxX(back) < NSMinX(title));
        app.shown = YES;
        [app enqueue:@"ToggleSidebar" number:0 value:nil extra:nil];
        assert(app.sidebar.superview && ![app.sidebar.layer animationForKey:@"ot.navigation"]);
        checkSidebarFade(app.sidebar.currentContent);
        [app enqueue:@"ToggleSidebar" number:0 value:nil extra:nil];
        assert(app.detail.superview && ![app.detail.layer animationForKey:@"ot.navigation"]);
        state[@"panel"] = @"info";
        present(app,state);
        assert(NSEqualRects(app.inspector.frame,app.detail.bounds));
        assert(![app.inspector.layer animationForKey:@"ot.navigation"]);
        assert(NSEqualRects(back,buttonRect(control(app.inspector,NSButton.class,@"Close inspector"))));
        state[@"panel"] = @"";
        state[@"open_thread_msg_id"] = @1;
        present(app,state);
        if (width.intValue==390)
            assert(NSEqualRects(back,buttonRect(control(app.conversation,NSButton.class,@"Close thread"))));
        state[@"open_thread_msg_id"] = @0;
        app.shown = NO;
    }
    puts("PASS blank space for dragging the wide title bar and a stable Back button in single-pane views");
}

// A visible editor can still be painted over by a sibling during a full repaint.
static void checkConversationTitle(OTApp *app) {
    NSView *root = app.split;
    NSBitmapImageRep *image = [root bitmapImageRepForCachingDisplayInRect:root.bounds];
    [root cacheDisplayInRect:root.bounds toBitmapImageRep:image];
    NSRect title = [app.conversation convertRect:NSMakeRect(60,8,150,22) toView:root];
    CGFloat scale = image.pixelsWide / NSWidth(root.bounds);
    NSUInteger ink = 0;
    for (NSInteger x=NSMinX(title)*scale; x<NSMaxX(title)*scale; x++)
        for (NSInteger y=NSMinY(title)*scale; y<NSMaxY(title)*scale; y++) {
            NSColor *color = [[image colorAtX:x y:y] colorUsingColorSpace:NSColorSpace.genericGrayColorSpace];
            if (color && color.whiteComponent<0.5 && color.alphaComponent>0.5) ink++;
        }
    assert(ink>0);
}

static void checkSegments(OTApp *app, NSMutableDictionary *state, OTSegmentBar *bar, NSString *key, NSString *action, NSInteger count) {
    NSSegmentedControl *tabs = bar.control;
    assert(NSHeight(bar.frame) == OTFilterHeight && tabs.controlSize == NSControlSizeRegular);
    assert(tabs.segmentCount == count && tabs.trackingMode == NSSegmentSwitchTrackingSelectOne);
    assert(NSContainsRect(bar.bounds, tabs.frame) && !NSIsEmptyRect(tabs.visibleRect));
    for (NSInteger i=0; i<count; i++) {
        [app.events removeAllObjects];
        tabs.selectedSegment = i;
        [NSApp sendAction:tabs.action to:tabs.target from:tabs];
        NSDictionary *event = [NSJSONSerialization JSONObjectWithData:app.events.lastObject options:0 error:nil];
        NSNumber *expected = @(count==3 ? (i+2)%3 : i);
        assert([event[@"action"] isEqual:action] && [event[@"number"] isEqual:expected]);
        state[key] = expected;
        present(app,state);
        assert(tabs.window==app.window && tabs.selectedSegment==i);
    }
    state[key] = @0;
    present(app,state);
    assert(tabs.selectedSegment==(count==3 ? 1 : 0));
}

static void checkNavigation(OTApp *app, NSMutableDictionary *state) {
    NSString *email = @"alexandra.michelle.ocallaghan@example.org";
    state[@"contacts_list"] = @[@{@"display_name":@"Alexandra Michelle O’Callaghan",@"id":@"contact-a",
                                   @"email":email,@"job_title":@"Principal designer for mobile and desktop applications"}];
    NSArray *panels = @[@"search",@"status",@"people",@"meetings",@"tabs",@"forward",@"schedule",@"manage",@"gif",@"file",@"saved",@"info"];
    NSArray *actions = @[@"ToggleSearchPanel",@"ToggleStatusPanel",@"TogglePeoplePanel",@"ToggleMeetingsPanel",
        @"ToggleTabsPanel",@"CloseForward",@"ToggleSchedulePanel",@"ToggleManagePanel",@"ToggleGifPanel",
        @"CloseFilePreview",@"ToggleSavedPanel",@"ToggleInfoPanel"];
    for (NSInteger i=0; i<(NSInteger)panels.count; i++) {
        state[@"panel"] = panels[i];
        state[@"dark_mode"] = @(i%2);
        present(app,state);
        BOOL left = [@[@"search",@"people",@"status",@"meetings",@"saved"] containsObject:panels[i]];
        assert(app.sidebar.superview && app.inspector.hidden==left && app.sidebar.page.hidden!=left);
        assert((control(app.sidebar,NSTableView.class,@"Conversations")==nil)==left);
        NSScrollView *scroll = control(app.sidebar.currentContent,NSScrollView.class,nil);
        NSScroller *bar = scroll.verticalScroller;
        NSRect track = [bar convertRect:bar.bounds toView:app.sidebar];
        assert(bar && !NSIsEmptyRect(track) && NSMaxX(track) <= NSWidth(app.sidebar.bounds)-6);
        NSRect clip = [scroll.contentView convertRect:scroll.contentView.bounds toView:app.sidebar];
        assert(NSMinX(clip)>=6 && NSMaxX(clip)<=NSWidth(app.sidebar.bounds)-6);
        if (scroll.scrollerStyle == NSScrollerStyleLegacy) assert(!NSIntersectsRect(clip,track));
        if (i==0) checkConversationTitle(app);
        if ([panels[i] isEqual:@"people"]) {
            NSButton *contact = control(app.sidebar.page,NSButton.class,@"View profile");
            assert(contact);
            BOOL found = NO;
            for (NSView *line in contact.superview.subviews) {
                if (![line isKindOfClass:NSTextField.class] || ![[(NSTextField *)line stringValue] containsString:email]) continue;
                assert([line.toolTip containsString:email] && NSHeight(line.frame) <= 18);
                found = YES;
            }
            assert(found);
        }
        if (left) {
            assert(NSEqualRects(app.conversation.frame,app.detail.bounds));
            assert(NSWidth(app.sidebar.page.frame)==NSWidth(app.sidebar.frame));
            NSButton *tab = control(app.sidebar,NSButton.class,@"Chats");
            assert(tab && NSMaxY(app.sidebar.page.frame)<=NSMinY(tab.superview.frame));
        } else {
            assert(NSWidth(app.inspector.frame)==340 && NSWidth(app.conversation.frame)>=600);
            assert(!NSIntersectsRect(app.inspector.frame,app.conversation.frame));
        }
        NSButton *close = left ? control(app.sidebar.page,NSButton.class,@"Close sidebar page")
                               : control(app.inspector,NSButton.class,@"Close inspector");
        assert(close && !NSIsEmptyRect(close.visibleRect));
        [app.events removeAllObjects];
        [NSApp sendAction:close.action to:close.target from:close];
        NSDictionary *event = [NSJSONSerialization JSONObjectWithData:app.events.lastObject options:0 error:nil];
        assert([event[@"action"] isEqual:(left ? @"ShowConversation" : actions[i])]);
    }
    puts("PASS 5 sidebar pages and 7 contextual inspectors, bounds and close actions");
    state[@"panel"] = @"";
    present(app,state);
    checkSegments(app,state,control(app.sidebar,OTSegmentBar.class,nil),@"filter_tab",@"SetFilter",4);
    OTSegmentBar *filter = control(app.sidebar,OTSegmentBar.class,nil);
    NSButton *chats = control(app.sidebar,NSButton.class,@"Chats");
    assert(chats && chats.isAccessibilitySelected && NSHeight(chats.superview.frame)==OTTabHeight);
    NSView *nav = chats.superview;
    NSTableView *list = control(app.sidebar,NSTableView.class,@"Conversations");
    assert(list && list.enclosingScrollView.contentInsets.bottom >= NSHeight(nav.frame)+OTTabInset);
    NSArray *originalRooms = state[@"rooms"];
    NSMutableArray *roomsWithActivity = [originalRooms mutableCopy];
    for (NSArray *sample in @[@[@"Jordan Lee",@NO,@"Typing…"], @[@"Avery",@NO,@"Avery is typing…"],
                              @[@"Avery",@YES,@"Draft · Ready"], @[@"",@NO,@"Ready"]]) {
        NSMutableDictionary *activity = [room(1,@"Jordan Lee",@"JL",@"Ready") mutableCopy];
        activity[@"typing_who"] = sample[0];
        activity[@"draft"] = sample[1];
        roomsWithActivity[1] = activity;
        state[@"rooms"] = [roomsWithActivity copy];
        present(app,state);
        NSView *cell = [list viewAtColumn:0 row:3 makeIfNecessary:YES];
        assert([cell.accessibilityLabel containsString:sample[2]] && [cell.accessibilityLabel containsString:@"3 unread"]);
    }
    state[@"collapsed_chats"] = @YES;
    for (NSNumber *count in @[@3,@0]) {
        NSMutableDictionary *activity = [roomsWithActivity[1] mutableCopy];
        activity[@"unread"] = count;
        roomsWithActivity[1] = activity;
        state[@"rooms"] = [roomsWithActivity copy];
        present(app,state);
        NSButton *header = [list viewAtColumn:0 row:2 makeIfNecessary:YES];
        assert([header.title isEqual:(count.integerValue ? @"Chats · 3 unread" : @"Chats")]);
        assert([header.accessibilityLabel hasSuffix:@", collapsed"]);
        for (NSInteger direction = 0; direction <= 1; direction++) {
            NSNumber *hidden = [app.sidebar roomForCommand:@"StepUnread" index:direction];
            assert(count.integerValue ? [hidden isEqual:@2] : !hidden);
        }
        state[@"filter_tab"] = @1;
        present(app,state);
        assert(list.numberOfRows == (count.integerValue ? 1 : 0));
        NSNumber *target = [app.sidebar roomForCommand:@"StepUnread" index:1];
        assert(count.integerValue ? [target isEqual:@2] : !target);
        state[@"filter_tab"] = @0;
    }
    state[@"collapsed_chats"] = @NO;
    state[@"rooms"] = originalRooms;
    present(app,state);
    NSButton *expanded = [list viewAtColumn:0 row:2 makeIfNecessary:YES];
    assert([expanded.accessibilityLabel isEqual:@"Chats, expanded"]);
    NSScroller *bar = list.enclosingScrollView.verticalScroller;
    NSRect track = [bar convertRect:bar.bounds toView:app.sidebar];
    assert(NSMaxY(track) <= NSMinY(nav.frame) && NSMinY(nav.frame)-NSMaxY(track) <= OTEdgeFade);
    assert(NSIntersectsRect(list.enclosingScrollView.frame,nav.frame));
    NSSize originalSize = app.window.contentView.frame.size;
    [app.window setContentSize:NSMakeSize(originalSize.width,550)];
    [app.split layoutSubtreeIfNeeded];
    [list scrollRowToVisible:list.numberOfRows-1];
    NSRect last = [list convertRect:[list rectOfRow:list.numberOfRows-1] toView:app.sidebar];
    assert(NSMaxY(last)<=NSMinY(nav.frame));
    [list scrollRowToVisible:0];
    [app.window setContentSize:originalSize];
    [app.split layoutSubtreeIfNeeded];
    assert((app.backdrop!=nil)==OTUseGlass());
    [app useWindowGlass:NO];
    assert(!app.backdrop && app.window.opaque);
    [app useWindowGlass:OTUseGlass()];
    if (OTUseGlass()) {
        assert(!app.window.opaque && NSEqualRects(app.backdrop.frame,app.window.contentView.bounds));
        assert(control(app.backdrop,NSClassFromString(@"NSGlassEffectView"),nil));
    }
    NSArray *names = @[@"People",@"Chats",@"Account"];
    NSArray *events = @[@"TogglePeoplePanel",@"ShowConversation",@"ToggleStatusPanel"];
    NSArray *destinations = @[@"people",@"",@"status"];
    for (NSNumber *destination in @[@0,@1,@2,@1]) {
        NSInteger index = destination.integerValue;
        [app.events removeAllObjects];
        NSButton *tab = control(nav,NSButton.class,names[index]);
        assert(tab.image && [tab.title isEqual:names[index]] && NSHeight(tab.frame)>=44);
        [NSApp sendAction:tab.action to:tab.target from:tab];
        NSDictionary *event = [NSJSONSerialization JSONObjectWithData:app.events.lastObject options:0 error:nil];
        assert([event[@"action"] isEqual:events[index]]);
        state[@"panel"] = destinations[index];
        present(app,state);
        assert(tab.isAccessibilitySelected);
        NSView *content = index == 1 ? list.enclosingScrollView.superview : app.sidebar.page;
        assert(![app.sidebar.layer animationForKey:@"ot.navigation"] && ![nav.layer animationForKey:@"ot.navigation"]);
        checkSidebarFade(content);
    }
    OTApplyMotion(app.conversation,10,NO,NO);
    assert(![app.conversation.layer animationForKey:@"ot.navigation"]);
    state[@"composer"] = @"Typing";
    present(app,state);
    assert(![app.conversation.layer animationForKey:@"ot.navigation"]);
    NSButton *global = control(app.sidebar,NSButton.class,@"Search Teams");
    assert(global && NSWidth(global.frame)>220);
    [global performClick:nil];
    assert([[[NSJSONSerialization JSONObjectWithData:app.events.lastObject options:0 error:nil] objectForKey:@"action"] isEqual:@"OpenSearch"]);
    NSButton *compose = control(app.sidebar,NSButton.class,@"New Chat");
    [compose performClick:nil];
    NSDictionary *newChat = [NSJSONSerialization JSONObjectWithData:app.events.lastObject options:0 error:nil];
    assert([newChat[@"action"] isEqual:@"OpenNewChat"]);
    state[@"panel"] = @"search";
    present(app,state);
    puts("PASS People, Chats, Account and New Chat");
    checkSegments(app,state,control(app.sidebar.page,OTSegmentBar.class,nil),@"search_tab",@"SetSearchTab",3);
    puts("PASS all seven segment actions and selection after refresh");
    NSSearchField *search = control(app.sidebar.page,NSSearchField.class,@"Search messages");
    assert(search && [app.window makeFirstResponder:search]);
    [app.events removeAllObjects];
    [(NSTextView *)search.currentEditor doCommandBySelector:@selector(moveDown:)];
    NSButton *result = (NSButton *)app.window.firstResponder;
    assert([result isKindOfClass:NSButton.class] && [result.accessibilityLabel isEqual:@"Open conversation"]);
    NSEvent *down = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0
        windowNumber:app.window.windowNumber context:nil characters:@"\uF701" charactersIgnoringModifiers:@"\uF701" isARepeat:NO keyCode:125];
    [result keyDown:down];
    NSButton *next = (NSButton *)app.window.firstResponder;
    assert(next!=result && [next isKindOfClass:NSButton.class]);
    [next performClick:nil];
    NSDictionary *hit = [NSJSONSerialization JSONObjectWithData:app.events.lastObject options:0 error:nil];
    assert([hit[@"action"] isEqual:@"JumpToHit"] && [hit[@"value"] isEqual:@"4"]);
    assert([app.window makeFirstResponder:search]);
    NSTextView *editor = (NSTextView *)search.currentEditor;
    editor.selectedRange = NSMakeRange(1,3);
    for (OTSegmentBar *bar in @[filter,
                                control(app.sidebar.page,OTSegmentBar.class,nil)]) {
        assert(bar);
        [bar useGlass:NO];
        [app.split layoutSubtreeIfNeeded];
        assert(!control(bar,NSClassFromString(@"NSGlassEffectView"),nil));
        [bar useGlass:OTUseGlass()];
        [app.split layoutSubtreeIfNeeded];
        if (OTUseGlass()) {
            Class glass = NSClassFromString(@"NSGlassEffectView");
            assert([bar.subviews.firstObject isKindOfClass:glass]);
        }
        assert(bar.control.selectedSegment==(bar.control.segmentCount==3 ? 1 : 0));
        assert(editor && editor==search.currentEditor && NSEqualRanges(editor.selectedRange,NSMakeRange(1,3)));
        assert([search.stringValue isEqual:@"review"]);
    }
    [app.events removeAllObjects];
    [editor doCommandBySelector:@selector(insertNewline:)];
    NSDictionary *event = [NSJSONSerialization JSONObjectWithData:app.events.lastObject options:0 error:nil];
    assert([event[@"action"] isEqual:@"RunServerSearch"]);
    NSString *longPreview = @"Before our next team meeting, please send your 🧑🏼‍💻 notes for Réview tomorrow.";
    state[@"search_hits"] = @[@{@"title":@"Design", @"sender":@"Avery", @"preview":longPreview, @"chat":@"1", @"id":@"42"}];
    present(app,state);
    NSButton *match = control(app.sidebar.page,NSButton.class,@"Go to message");
    NSString *snippet = match.attributedTitle.string;
    assert(match && [snippet containsString:@"… "] && [snippet containsString:@"Réview"]);
    assert([match.toolTip containsString:longPreview]);
    NSPoint leading = NSMakePoint(32,NSMidY(match.frame));
    assert([match hitTest:leading]==match);
    state[@"search_hits"] = @[];
    state[@"search_complete"] = @NO;
    present(app,state);
    assert(!control(app.sidebar.page,NSButton.class,@"Clear filters"));
    state[@"search_complete"] = @YES;
    present(app,state);
    NSButton *clear = control(app.sidebar.page,NSButton.class,@"Clear filters");
    assert(clear);
    [NSApp sendAction:clear.action to:clear.target from:clear];
    event = [NSJSONSerialization JSONObjectWithData:app.events.lastObject options:0 error:nil];
    assert([event[@"action"] isEqual:@"ServerSearchChange"] && [event[@"value"] isEqual:@""]);
    state[@"server_search"] = @"";
    state[@"search_complete"] = @NO;
    present(app,state);
    assert(search.stringValue.length==0);
    for (NSNumber *width in @[@700,@748,@960,@1260]) {
        [app.window setContentSize:NSMakeSize(width.doubleValue,640)];
        [app arrange];
        for (NSNumber *size in @[@270,@300,@400]) {
            [app.split setPosition:MIN(size.doubleValue,width.doubleValue-361) ofDividerAtIndex:0];
            [app.split layoutSubtreeIfNeeded];
            assert(app.sidebar.superview && app.inspector.hidden);
            assert(NSEqualRects(app.conversation.frame,app.detail.bounds));
            assert(search.currentEditor==editor);
            NSButton *submit = control(app.sidebar.page,NSClassFromString(@"OTInspectorButton"),@"Search");
            assert(submit && NSMaxX(submit.frame)<=NSWidth(app.sidebar.frame));
            assert(NSWidth(search.frame)>100 && NSMaxX(search.frame)<NSMinX(submit.frame));
        }
    }
    state[@"panel"] = @"info";
    present(app,state);
    CGFloat threshold = OTMinimumSidebar+OTInspectorWidth+OTMinimumConversation+app.split.dividerThickness;
    for (NSNumber *width in @[@700,@748,@960,@(threshold-1),@(threshold),@1260,@1440,@960]) {
        [app.window setContentSize:NSMakeSize(width.doubleValue,640)];
        [app arrange];
        [app.split layoutSubtreeIfNeeded];
        assert((app.sidebar.superview!=nil)==(width.doubleValue>=threshold));
        NSRect chat = [app.conversation convertRect:app.conversation.bounds toView:app.split];
        NSRect panel = [app.inspector convertRect:app.inspector.bounds toView:app.split];
        CGFloat left = app.sidebar.superview ? NSMaxX(app.sidebar.frame)+app.split.dividerThickness : 0;
        assert(NSMinX(chat)==left && NSMinX(panel)-NSMaxX(chat)==0);
        assert(NSWidth(chat)>=OTMinimumConversation);
        assert(NSMinY(chat)==0 && NSMaxY(chat)==NSHeight(app.split.bounds));
        assert(NSMinY(panel)==NSMinY(chat) && NSMaxY(panel)==NSMaxY(chat));
        if (app.sidebar.superview) assert(NSWidth(app.sidebar.frame)>=OTMinimumSidebar);
    }
    state[@"status_banner"] = @"Offline";
    present(app,state);
    NSButton *back = control(app.conversation,NSButton.class,@"Show chats");
    assert(back && app.conversation.sidebarHidden);
    [app.events removeAllObjects];
    [back performClick:nil];
    NSDictionary *backEvent = [NSJSONSerialization JSONObjectWithData:app.events.lastObject options:0 error:nil];
    assert(app.events.count==1 && [backEvent[@"action"] isEqual:@"ShowConversation"]);
    state[@"panel"] = @"";
    state[@"status_banner"] = @"";
    state[@"sidebar_visible"] = @NO;
    present(app,state);
    assert(NSEqualRects(app.conversation.frame,app.detail.bounds));
    state[@"sidebar_visible"] = @YES;
    state[@"search"] = @"missing";
    present(app,state);
    assert(app.sidebar.superview && app.inspector.hidden);
    assert(control(app.sidebar,NSButton.class,@"Clear filters"));
    puts("PASS compact layout, search, solid fallback, selection and focus");
    present(app,@{@"signed_out":@YES,@"search":@"",@"status_banner":@""});
    assert(!app.sidebar.superview && app.inspector.hidden && !app.welcome.hidden && app.signIn.enabled);
#if __MAC_OS_X_VERSION_MAX_ALLOWED >= 260000
    if (@available(macOS 26.0, *)) {
        if (OTUseGlass()) assert(app.signIn.bezelStyle==NSBezelStyleGlass);
    }
#endif
    puts("PASS signed-out view");
}

static NSDictionary *lastEvent(OTApp *app) {
    assert(app.events.count);
    return [NSJSONSerialization JSONObjectWithData:app.events.lastObject options:0 error:nil];
}

static void checkReferences(void) {
    __block NSArray *sent;
    OTInspector *info = [[OTInspector alloc] initWithEmit:^(NSString *action, unsigned long long mid, NSString *value, NSString *extra) {
        sent = @[action,@(mid),value,extra];
    }];
    NSString *name = @"A presentation with a very long title for the final review.pdf";
    NSString *file = @"https://example.org/file.pdf", *url = @"https://example.org/notes?part=2";
    NSMutableDictionary *state = sample();
    state[@"panel"] = @"info";
    state[@"messages"] = @[@{@"id":@37,@"url":url,@"file_attachments":@[@{@"name":name,@"url":file}]},
                           @{@"id":@38,@"url":@"https://example.org/removed",@"deleted":@YES}];
    info.frame = NSMakeRect(0,0,340,620);
    [info apply:state];
    [info layoutSubtreeIfNeeded];
    NSButton *preview = control(info,NSButton.class,@"Preview");
    NSButton *jump = control(info,NSButton.class,@"Go to message");
    NSButton *open = control(info,NSButton.class,@"Open link");
    NSButton *copy = control(info,NSButton.class,@"Copy link");
    assert(preview && jump && open && copy);
    assert(!NSIntersectsRect(open.frame,copy.frame) && !NSIntersectsRect(preview.frame,jump.frame));
    assert([preview.toolTip containsString:name] && [open.toolTip containsString:url]);
    [NSApp sendAction:preview.action to:preview.target from:preview];
    assert(([sent isEqual:@[@"OpenFilePreview",@0,name,file]]));
    [NSApp sendAction:jump.action to:jump.target from:jump];
    assert(([sent isEqual:@[@"RevealMessage",@37,@"",@""]]));
    [NSApp sendAction:open.action to:open.target from:open];
    assert(([sent isEqual:@[@"OpenMsgUrl",@0,url,@""]]));
    [NSApp sendAction:copy.action to:copy.target from:copy];
    assert(([sent isEqual:@[@"CopyText",@0,url,@""]]));
    puts("PASS file preview, jump to message, open and copy link in Conversation Info");
}

static void selectRoom(NSMutableDictionary *state, NSInteger room) {
    state[@"room_id"] = @(room);
    state[@"selected_room"] = @(room-1);
    state[@"room_title"] = state[@"rooms"][room-1][@"title"];
    state[@"panel"] = @"";
}

static NSDictionary *takeEvent(OTApp *app, NSString *action) {
    assert(app.events.count);
    OTApp *previous = client;
    client = app;
    uint8_t bytes[1024];
    int64_t length = ot_app_next(0,bytes,sizeof(bytes));
    client = previous;
    assert(length>0 && length<=sizeof(bytes));
    NSData *payload = [NSData dataWithBytes:bytes length:length];
    NSDictionary *event = [NSJSONSerialization JSONObjectWithData:payload options:0 error:nil];
    assert([event[@"action"] isEqual:action]);
    return event;
}

static void finishSearchRestore(OTApp *app, NSMutableDictionary *state) {
    assert(app.detail.superview && !app.sidebar.superview);
    takeEvent(app,@"OpenSearch");
    state[@"panel"] = @"search";
    state[@"search_tab"] = @2;
    present(app,state);
    assert(app.detail.superview && !app.sidebar.superview);
    state[@"server_search"] = takeEvent(app,@"ServerSearchChange")[@"value"];
    present(app,state);
    assert(app.detail.superview && !app.sidebar.superview);
    state[@"search_tab"] = takeEvent(app,@"SetSearchTab")[@"number"];
    present(app,state);
    assert(app.sidebar.superview && !app.detail.superview && !app.sidebar.page.hidden);
    assert(!app.events.count);
}

static void checkPendingRooms(OTApp *app) {
    [app.window setContentSize:NSMakeSize(390,520)];
    NSMutableDictionary *state = sample();
    selectRoom(state,1);
    app.showList = YES;
    [app.events removeAllObjects];
    [app.backStack removeAllObjects];
    [app.forwardStack removeAllObjects];
    present(app,state);
    [app arrange];

    // A stale response must not turn a tap on Chats into a tap on a room.
    [app enqueue:@"SelectRoom" number:2 value:nil extra:nil];
    takeEvent(app,@"SelectRoom");
    [app enqueue:@"TogglePeoplePanel" number:0 value:nil extra:nil];
    takeEvent(app,@"TogglePeoplePanel");
    selectRoom(state,2);
    state[@"panel"] = @"people";
    present(app,state);
    [app enqueue:@"ShowConversation" number:0 value:nil extra:nil];
    takeEvent(app,@"ShowConversation");
    state[@"panel"] = @"";
    present(app,state);
    assert(app.sidebar.superview && !app.detail.superview);

    // A new selection can replace an undelivered click, but never an intervening edit.
    assert(!app.events.count);
    [app enqueue:@"SelectRoom" number:1 value:nil extra:nil];
    [app enqueue:@"SelectRoom" number:2 value:nil extra:nil];
    assert(app.events.count==1 && [lastEvent(app)[@"number"] isEqual:@2]);
    state[@"room_typing"] = @"Avery is typing";
    present(app,state);
    assert(app.sidebar.superview && !app.detail.superview);
    takeEvent(app,@"SelectRoom");
    present(app,state);
    assert(!app.sidebar.superview && app.detail.superview);

    [app enqueue:@"ToggleSidebar" number:0 value:nil extra:nil];
    [app enqueue:@"SelectRoom" number:1 value:nil extra:nil];
    [app enqueue:@"ComposerChange" number:0 value:@"A draft" extra:nil];
    [app enqueue:@"SelectRoom" number:3 value:nil extra:nil];
    [app enqueue:@"ComposerChange" number:0 value:@"Another draft" extra:nil];
    [app enqueue:@"SelectRoom" number:1 value:nil extra:nil];
    assert(app.events.count==5);
    for (NSString *draft in @[@"A draft",@"Another draft"]) {
        selectRoom(state,[takeEvent(app,@"SelectRoom")[@"number"] integerValue]);
        present(app,state);
        assert(app.sidebar.superview && !app.detail.superview);
        assert([takeEvent(app,@"ComposerChange")[@"value"] isEqual:draft]);
        [app apply:@{@"editor_update":@YES,@"composer":draft}];
        assert(app.sidebar.superview && !app.detail.superview);
    }
    selectRoom(state,[takeEvent(app,@"SelectRoom")[@"number"] integerValue]);
    present(app,state);
    assert(!app.sidebar.superview && app.detail.superview);
    assert(app.backStack.count==1 && [app.backStack.lastObject[@"room"] isEqual:@2]);
    [app.backStack removeAllObjects];

    [app enqueue:@"ToggleSidebar" number:0 value:nil extra:nil];
    [app enqueue:@"SelectRoom" number:2 value:nil extra:nil];
    [app enqueue:@"ComposerChange" number:0 value:@"Unsent" extra:nil];
    [app enqueue:@"SelectRoom" number:1 value:nil extra:nil];
    selectRoom(state,[takeEvent(app,@"SelectRoom")[@"number"] integerValue]);
    present(app,state);
    assert(app.sidebar.superview && !app.detail.superview);
    takeEvent(app,@"ComposerChange");
    selectRoom(state,[takeEvent(app,@"SelectRoom")[@"number"] integerValue]);
    present(app,state);
    assert(!app.sidebar.superview && app.detail.superview);
    assert(!app.backStack.count);
    puts("PASS superseded selections, delayed room updates and returning to Chats");

    for (NSString *action in @[@"JumpToHit",@"StartChatWith"]) {
        [app.backStack removeAllObjects];
        [app enqueue:@"ToggleSidebar" number:0 value:nil extra:nil];
        [app enqueue:@"OpenSearch" number:0 value:nil extra:nil];
        takeEvent(app,@"OpenSearch");
        state[@"panel"] = @"search";
        present(app,state);
        [app enqueue:action number:0 value:@"remote" extra:@"target"];
        takeEvent(app,action);
        state[@"status_banner"] = action;
        present(app,state);
        assert(app.sidebar.superview && !app.detail.superview);
        selectRoom(state,4);
        present(app,state);
        assert(!app.sidebar.superview && app.detail.superview);
    }
    puts("PASS search hits and new chats survive an unrelated status update");

    // Back restores a whole search. Do not display Chats or a different search tab along the way.
    [app enqueue:@"Back" number:0 value:nil extra:nil];
    takeEvent(app,@"ShowConversation");
    present(app,state);
    finishSearchRestore(app,state);
    assert([app.model[@"server_search"] isEqual:@"review"] && [app.model[@"search_tab"] isEqual:@0]);
    // The forward entry is the same room. No change of model is required to show it.
    [app enqueue:@"EscapeKey" number:0 value:nil extra:nil];
    takeEvent(app,@"ShowConversation");
    state[@"panel"] = @"";
    present(app,state);
    assert(app.sidebar.superview && !app.detail.superview);
    [app enqueue:@"ForwardHistory" number:0 value:nil extra:nil];
    takeEvent(app,@"ShowConversation");
    present(app,state);
    assert(app.detail.superview && !app.sidebar.superview);

    [app enqueue:@"SelectRoom" number:3 value:nil extra:nil];
    takeEvent(app,@"SelectRoom");
    selectRoom(state,3);
    present(app,state);
    [app enqueue:@"ToggleSidebar" number:0 value:nil extra:nil];
    [app enqueue:@"Back" number:0 value:nil extra:nil];
    state[@"room_typing"] = @"Morgan is typing";
    present(app,state);
    assert(!app.detail.superview && app.sidebar.superview);
    takeEvent(app,@"SelectRoom");
    selectRoom(state,4);
    present(app,state);
    assert(app.detail.superview && !app.sidebar.superview);
    [app enqueue:@"ForwardHistory" number:0 value:nil extra:nil];
    assert([lastEvent(app)[@"number"] isEqual:@3]);
    takeEvent(app,@"SelectRoom");
    selectRoom(state,3);
    present(app,state);
    puts("PASS same-room Forward, cross-room Back through a refresh and preserved forward history");

    // An account reset takes precedence even if more restoration events are queued.
    [app.backStack addObject:[app location:sample()]];
    [app enqueue:@"Back" number:0 value:nil extra:nil];
    assert(app.events.count==4);
    takeEvent(app,@"SelectRoom");
    present(app,@{@"signed_out":@YES,@"search":@"",@"status_banner":@""});
    assert(!app.welcome.hidden && app.conversation.hidden && !app.events.count);
    assert(!app.backStack.count && !app.forwardStack.count);
    puts("PASS account reset cancels an unfinished search restoration");
}

static void checkSearchAfterFailedLookup(OTApp *app) {
    [app.window setContentSize:NSMakeSize(390,520)];
    for (NSString *lookup in @[@"StartChatWith",@"JumpToHit"]) {
        BOOL people = [lookup isEqual:@"StartChatWith"];
        NSMutableDictionary *state = sample();
        state[@"search_tab"] = people ? @1 : @0;
        state[@"server_search"] = people ? @"Jordan" : @"review";
        present(app,state);
        [app enqueue:lookup number:0 value:@"unavailable" extra:@"target"];
        takeEvent(app,lookup);
        state[@"lookup_notice"] = people ? @"Sign in to start a chat" : @"Conversation unavailable in this account.";
        present(app,state);
        assert(app.sidebar.superview && !app.detail.superview);
        assert(control(app.sidebar,NSTextField.class,@"Status") && app.banner.hidden);

        // Either a tab change or a new query alone starts a different search.
        if (people) {
            [app enqueue:@"SetSearchTab" number:2 value:nil extra:nil];
            state[@"search_tab"] = takeEvent(app,@"SetSearchTab")[@"number"];
        } else {
            [app enqueue:@"ServerSearchChange" number:0 value:@"Jordan" extra:nil];
            state[@"server_search"] = takeEvent(app,@"ServerSearchChange")[@"value"];
        }
        state[@"lookup_notice"] = @"";
        present(app,state);
        assert(!control(app.sidebar,NSTextField.class,@"Status"));
        if (people) {
            NSTableView *matches = control(app.sidebar.page,NSTableView.class,@"Matching chats");
            assert(matches && matches.numberOfRows==1);
            [matches selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
            assert([takeEvent(app,@"SelectRoom")[@"number"] isEqual:@2]);
        } else {
            [app enqueue:@"JumpToHit" number:0 value:@"available" extra:@"target"];
            takeEvent(app,@"JumpToHit");
        }
        selectRoom(state,2);
        present(app,state);
        assert(app.detail.superview && !app.sidebar.superview);

        [app enqueue:@"Back" number:0 value:nil extra:nil];
        assert([takeEvent(app,@"SelectRoom")[@"number"] isEqual:@1]);
        selectRoom(state,1);
        present(app,state);
        finishSearchRestore(app,state);
        NSString *fieldName = people ? @"Search chats" : @"Search messages";
        NSSearchField *field = control(app.sidebar.page,NSSearchField.class,fieldName);
        assert([field.stringValue isEqual:@"Jordan"]);
    }
    puts("PASS Back remembers the latest search tab and query after a failed lookup");
}

static void checkPendingLookup(OTApp *app) {
    [app.window setContentSize:NSMakeSize(390,520)];
    app.showList = YES;
    NSMutableDictionary *state = sample();
    state[@"search_tab"] = @1;
    present(app,state);
    [app enqueue:@"StartChatWith" number:0 value:@"user" extra:@"Jordan"];
    takeEvent(app,@"StartChatWith");
    state[@"loading"] = @YES;
    present(app,state);
    [app enqueue:@"SetSearchTab" number:2 value:nil extra:nil];
    state[@"search_tab"] = takeEvent(app,@"SetSearchTab")[@"number"];
    present(app,state);
    [app enqueue:@"ServerSearchChange" number:0 value:@"Jordan" extra:nil];
    state[@"server_search"] = takeEvent(app,@"ServerSearchChange")[@"value"];
    present(app,state);
    assert(app.sidebar.superview && !app.detail.superview);
    state[@"loading"] = @NO;
    selectRoom(state,2);
    present(app,state);
    assert(!app.sidebar.superview && app.detail.superview);
    [app enqueue:@"Back" number:0 value:nil extra:nil];
    assert([takeEvent(app,@"SelectRoom")[@"number"] isEqual:@1]);
    selectRoom(state,1);
    present(app,state);
    finishSearchRestore(app,state);
    assert([state[@"search_tab"] isEqual:@2] && [state[@"server_search"] isEqual:@"Jordan"]);
    puts("PASS a pending new chat opens after a filter change and Back restores the last filter");
}

static void checkCompactStatus(OTApp *app) {
    [app.window setContentSize:NSMakeSize(390,520)];
    NSMutableDictionary *state = sample();
    state[@"search_tab"] = @2;
    present(app,state);
    NSView *tabs = control(app.sidebar,NSView.class,@"Navigation");
    NSRect bar = tabs.frame, page = app.sidebar.page.frame;
    NSSearchField *field = control(app.sidebar,NSSearchField.class,@"Search chats");
    [app.window makeFirstResponder:field];
    NSText *editor = field.currentEditor;
    assert(tabs && editor && !control(app.sidebar,NSTextField.class,@"Status"));
    state[@"lookup_notice"] = @"Sign in to start a chat";
    present(app,state);
    NSTextField *notice = control(app.sidebar,NSTextField.class,@"Status");
    assert(notice && [notice.stringValue isEqual:state[@"lookup_notice"]] && app.banner.hidden);
    assert(editor==field.currentEditor && NSEqualRects(bar,tabs.frame));
    assert(NSMaxY(app.sidebar.page.frame)<=NSMinY(notice.frame) && NSMaxY(notice.frame)<NSMinY(bar));
    CGFloat singleLine = NSHeight(notice.frame);
    state[@"status_banner"] = @"Channel post not confirmed. Check the conversation before retrying.";
    present(app,state);
    assert([notice.stringValue containsString:state[@"lookup_notice"]] && [notice.stringValue containsString:state[@"status_banner"]]);
    CGFloat combinedHeight = NSHeight(notice.frame);
    assert(NSMaxY(app.sidebar.page.frame)<=NSMinY(notice.frame) && NSMaxY(notice.frame)<NSMinY(bar));
    [app.window setContentSize:NSMakeSize(1160,520)];
    [app arrange];
    [app.split layoutSubtreeIfNeeded];
    assert(!notice.hidden && [notice.stringValue isEqual:state[@"lookup_notice"]]);
    assert(app.detail.superview && !app.banner.hidden && [app.banner.stringValue isEqual:state[@"status_banner"]]);
    [app.window setContentSize:NSMakeSize(390,520)];
    [app arrange];
    state[@"lookup_notice"] = @"";
    present(app,state);
    assert(NSHeight(notice.frame)>singleLine && [notice.toolTip isEqual:state[@"status_banner"]]);
    assert(NSMaxY(app.sidebar.page.frame)<=NSMinY(notice.frame) && NSMaxY(notice.frame)<NSMinY(bar));
    CGFloat twoLines = NSHeight(notice.frame);
    assert(combinedHeight>singleLine+twoLines && NSEqualRects(bar,tabs.frame));
    state[@"status_banner"] = [@"Long error detail " stringByPaddingToLength:1024 withString:@"from the service " startingAtIndex:0];
    present(app,state);
    assert(NSHeight(notice.frame)<=twoLines && [notice.toolTip isEqual:state[@"status_banner"]]);
    for (NSNumber *width in @[@1160,@390]) {
        [app.window setContentSize:NSMakeSize(width.doubleValue,520)];
        [app arrange];
        [app.split layoutSubtreeIfNeeded];
        assert(notice.hidden==(app.detail.superview!=nil));
        assert(app.sidebar.superview && !app.banner.hidden);
    }
    state[@"status_banner"] = @"";
    present(app,state);
    assert(notice.hidden && NSEqualRects(page,app.sidebar.page.frame));
    puts("PASS compact status stays between results and navigation and follows the visible pane");
}

static void checkSearchRefresh(OTApp *app) {
    [app.window setContentSize:NSMakeSize(390,520)];
    NSMutableDictionary *state = sample();
    state[@"search_complete"] = @NO;
    state[@"search_tab"] = @1;
    present(app,state);
    NSView *page = app.sidebar.page;
    NSSearchField *field = control(page,NSSearchField.class,@"Search people");
    Class action = NSClassFromString(@"OTInspectorButton");
    NSButton *button = control(page,action,@"Search");
    assert(button && field && [app.window makeFirstResponder:field]);
    NSText *editor = field.currentEditor;
    NSRect bounds = button.frame;
    NSScrollView *results = control(page,NSScrollView.class,nil);
    for (NSNumber *pending in @[@YES,@NO,@YES,@NO]) {
        state[@"loading"] = pending;
        state[@"lookup_notice"] = pending.boolValue ? @"" : @"Search failed. Try again shortly.";
        present(app,state);
        assert(editor && editor==field.currentEditor);
        assert(button==control(page,action,@"Search") && NSEqualRects(button.frame,bounds));
        NSTextField *hint = nil, *loading = nil;
        for (NSView *row in results.documentView.subviews) {
            if (row.hidden || ![row isKindOfClass:NSTextField.class]) continue;
            NSTextField *label = (NSTextField *)row;
            if ([label.stringValue containsString:@"Find someone"]) hint = label;
            if ([label.stringValue isEqual:@"Loading…"]) loading = label;
        }
        assert(hint && (loading != nil)==pending.boolValue);
        assert(!loading || NSMaxY(hint.frame)<NSMinY(loading.frame));
        NSPoint center = NSMakePoint(NSMidX(bounds),NSMidY(bounds));
        NSPoint target = [button.superview convertPoint:center toView:page.superview];
        assert([[page hitTest:target] isDescendantOf:button]);
    }
    state[@"search_tab"] = @2;
    state[@"lookup_notice"] = @"";
    present(app,state);
    assert(!control(page,action,@"Search") && NSMaxX(field.frame)>NSMinX(bounds));
    state[@"search_tab"] = @0;
    present(app,state);
    assert(button==control(page,action,@"Search") && NSMaxX(field.frame)<NSMinX(bounds));
    [button performClick:nil];
    assert([lastEvent(app)[@"action"] isEqual:@"RunServerSearch"]);
    puts("PASS Search stays mounted and clickable during retries and leaves the full field for local chats");
}

static void checkThreadJumps(OTApp *app) {
    [app.window setContentSize:NSMakeSize(1260,760)];
    NSMutableDictionary *state = sample();
    NSMutableArray *messages = [NSMutableArray array];
    for (int i=1;i<=40;i++) {
        NSMutableDictionary *m = [message(i,[NSString stringWithFormat:@"Message %d",i]) mutableCopy];
        if (i==5) {
            m[@"pinned"] = @YES;
            m[@"file_attachments"] = @[@{@"url":@"https://example.org/example.pdf",@"name":@"Example.pdf"}];
        }
        if (i==38) m[@"replies"] = @[message(43,@"A specific reply")];
        [messages addObject:m];
    }
    state[@"messages"] = messages;
    state[@"panel"] = @"";
    present(app,state);
    NSTableView *table = [(NSScrollView *)control(app.conversation,NSScrollView.class,@"Messages") documentView];
    assert(table.numberOfRows==41);
    for (NSString *panel in @[@"",@"info"]) {
        [app.conversation scrollToLatest];
        state[@"open_thread_msg_id"] = @38;
        state[@"panel"] = panel;
        present(app,state);
        assert(!NSIntersectsRect(table.visibleRect,[table rectOfRow:5]));
        NSButton *jump = panel.length ? control(app.inspector,NSButton.class,@"Go to message") :
                                        control(app.conversation,NSButton.class,@"Pinned message, Message 5");
        if (!panel.length) assert([jump.title isEqual:@"Message 5"]);
        assert(jump);
        [app.events removeAllObjects];
        [NSApp sendAction:jump.action to:jump.target from:jump];
        state[@"room_typing"] = @"Avery is typing";
        present(app,state);
        takeEvent(app,@"CloseThread");
        state[@"open_thread_msg_id"] = @0;
        present(app,state);
        if (panel.length) {
            takeEvent(app,@"ShowConversation");
            state[@"panel"] = @"";
            present(app,state);
        }
        assert(!app.events.count);
        assert(NSContainsRect(table.visibleRect,[table rectOfRow:5]));
        assert([[table valueForKey:@"highlight"] isEqual:@5]);
    }
    [app.conversation scrollToLatest];
    NSMutableArray *updated = [messages mutableCopy];
    NSMutableDictionary *file = [updated[4] mutableCopy];
    file[@"body"] = @"";
    updated[4] = file;
    state[@"messages"] = updated;
    present(app,state);
    NSButton *pin = control(app.conversation,NSButton.class,@"Pinned message, Example.pdf");
    assert([pin.title isEqual:@"Example.pdf"]);
    [NSApp sendAction:pin.action to:pin.target from:pin];
    [app.split layoutSubtreeIfNeeded];
    assert(NSContainsRect(table.visibleRect,[table rectOfRow:5]));
    assert([[table valueForKey:@"highlight"] isEqual:@5]);

    state[@"open_thread_msg_id"] = @38;
    state[@"jump_serial"] = @1;
    state[@"jump_id"] = @43;
    present(app,state);
    NSTableView *replies = [(NSScrollView *)control(app.conversation,NSScrollView.class,@"Thread replies") documentView];
    assert(![table valueForKey:@"highlight"] && [[replies valueForKey:@"highlight"] isEqual:@43]);
    puts("PASS pinned and file jumps return to the main chat, search can still target a reply");
}

static void checkRoutes(OTApp *app, NSMutableDictionary *state) {
    [app.events removeAllObjects];
    state[@"panel"] = @"";
    NSArray *rooms = state[@"rooms"];
    state[@"rooms"] = @[rooms[4], rooms[1], rooms[0], rooms[2], rooms[3], rooms[5]];
    present(app,state);
    assert([[app.sidebar roomForCommand:@"JumpRoomSlot" index:0] isEqual:@1]);
    assert([[app.sidebar roomForCommand:@"StepUnread" index:1] isEqual:@2]);
    state[@"collapsed_pinned"] = @YES;
    present(app,state);
    assert([[app.sidebar roomForCommand:@"JumpRoomSlot" index:0] isEqual:@2]);
    state[@"collapsed_pinned"] = @NO;
    state[@"rooms"] = rooms;
    state[@"search"] = @"Planning";
    present(app,state);
    [app enqueue:@"JumpRoomSlot" number:0 value:nil extra:nil];
    assert([takeEvent(app,@"SelectRoom")[@"number"] isEqual:@4]);
    state[@"search"] = @"";
    state[@"room_id"] = @4;
    state[@"selected_room"] = @3;
    present(app,state);
    assert(!control(app.conversation,NSButton.class,@"Back") && !control(app.conversation,NSButton.class,@"Forward"));
    [app enqueue:@"Back" number:0 value:nil extra:nil];
    assert([takeEvent(app,@"SelectRoom")[@"number"] isEqual:@1]);
    state[@"room_id"] = @1;
    state[@"selected_room"] = @0;
    present(app,state);
    [app enqueue:@"ForwardHistory" number:0 value:nil extra:nil];
    assert([takeEvent(app,@"SelectRoom")[@"number"] isEqual:@4]);
    selectRoom(state,4);
    present(app,state);
    assert([app.model[@"room_id"] isEqual:@4]);
    [app enqueue:@"Back" number:0 value:nil extra:nil];
    assert([takeEvent(app,@"SelectRoom")[@"number"] isEqual:@1]);
    selectRoom(state,1);
    present(app,state);
    puts("PASS visible-order slots, collapsed groups, unread and room history");
    [app.window setContentSize:NSMakeSize(390,520)];
    [app arrange];
    [app.split layoutSubtreeIfNeeded];
    assert(!app.sidebar.superview && app.detail.superview);
    [app enqueue:@"ToggleSidebar" number:0 value:nil extra:nil];
    [app.split layoutSubtreeIfNeeded];
    assert(app.sidebar.superview && !app.detail.superview && NSWidth(app.sidebar.frame)==390);
    NSTableView *list = control(app.sidebar,NSTableView.class,@"Conversations");
    NSView *nav = [control(app.sidebar,NSButton.class,@"Chats") superview];
    [app.sidebar scrollToTop];
    NSRect fourth = [list convertRect:[list rectOfRow:5] toView:app.sidebar];
    assert(NSMaxY(fourth) < NSMinY(nav.frame));
    NSPoint edge = [app.sidebar convertPoint:NSMakePoint(21,NSMidY(nav.frame)) toView:app.sidebar.superview];
    assert(![[app.sidebar hitTest:edge] isDescendantOf:list]);
    puts("PASS fourth chat above navigation and no clicks through its margins");
    [app enqueue:@"SelectRoom" number:1 value:nil extra:nil];
    [app.split layoutSubtreeIfNeeded];
    assert(!app.sidebar.superview && app.detail.superview && NSWidth(app.conversation.frame)==390);
    [app enqueue:@"ToggleSidebar" number:0 value:nil extra:nil];
    [app enqueue:@"SelectRoom" number:2 value:nil extra:nil];
    [app.split layoutSubtreeIfNeeded];
    assert(app.sidebar.superview && !app.detail.superview);
    // Two quick clicks can resolve back to the original model in a single update.
    [app enqueue:@"SelectRoom" number:1 value:nil extra:nil];
    assert([takeEvent(app,@"SelectRoom")[@"number"] isEqual:@1]);
    present(app,state);
    assert(app.detail.superview && !app.sidebar.superview);
    [app enqueue:@"ToggleSidebar" number:0 value:nil extra:nil];
    [app enqueue:@"SelectRoom" number:2 value:nil extra:nil];
    state[@"rooms"] = @[rooms[0],rooms[2],rooms[1],rooms[3],rooms[4],rooms[5]];
    present(app,state);
    [app arrange];
    assert(app.sidebar.superview && !app.detail.superview);
    state[@"rooms"] = rooms;
    state[@"room_id"] = @2;
    state[@"selected_room"] = @1;
    state[@"room_title"] = rooms[1][@"title"];
    assert([takeEvent(app,@"SelectRoom")[@"number"] isEqual:@2]);
    present(app,state);
    assert(app.detail.superview && !app.sidebar.superview);
    assert([control(app.conversation,NSButton.class,@"Conversation info") isEnabled]);
    [app enqueue:@"SelectRoom" number:1 value:nil extra:nil];
    assert([takeEvent(app,@"SelectRoom")[@"number"] isEqual:@1]);
    state[@"room_id"] = @1;
    state[@"selected_room"] = @0;
    state[@"room_title"] = rooms[0][@"title"];
    present(app,state);
    puts("PASS compact switches wait for the selected room");
    [app enqueue:@"Find" number:0 value:nil extra:nil];
    NSSearchField *find = control(app.conversation,NSSearchField.class,@"Find in chat");
    assert(find && NSWidth(find.frame)>100);
    find.stringValue = @"icon";
    [find.delegate controlTextDidChange:[NSNotification notificationWithName:NSControlTextDidChangeNotification object:find]];
    assert(control(app.conversation,NSButton.class,@"Next match"));
    [app enqueue:@"EscapeKey" number:0 value:nil extra:nil];
    assert(!control(app.conversation,NSSearchField.class,@"Find in chat"));
    state[@"panel"] = @"info";
    present(app,state);
    assert(app.conversation.hidden && !app.inspector.hidden && !app.sidebar.superview);
    state[@"panel"] = @"manage";
    present(app,state);
    [app enqueue:@"EscapeKey" number:0 value:nil extra:nil];
    takeEvent(app,@"ToggleInfoPanel");
    state[@"panel"] = @"search";
    state[@"search_tab"] = @2;
    state[@"server_search"] = @"Plan";
    present(app,state);
    assert(app.sidebar.superview && !app.detail.superview && !app.sidebar.page.hidden);
    assert(control(app.sidebar,NSButton.class,@"Chats"));
    NSTableView *matches = control(app.sidebar.page,NSTableView.class,@"Matching chats");
    assert(matches && matches.numberOfRows==1);
    assert(NSWidth(matches.frame)==NSWidth(matches.superview.bounds));
    assert(matches.tableColumns.firstObject.width==matches.enclosingScrollView.contentSize.width);
    NSView *cell = [matches viewAtColumn:0 row:0 makeIfNecessary:YES];
    NSView *avatar = control(cell,OTAvatar.class,nil);
    NSSearchField *query = control(app.sidebar.page,NSSearchField.class,@"Search chats");
    NSRect face = [avatar convertRect:avatar.bounds toView:app.sidebar];
    NSRect searchBox = [query convertRect:query.bounds toView:app.sidebar];
    assert(avatar && query && NSMinX(face)>=NSMinX(searchBox) && NSMinX(face)<=NSMinX(searchBox)+4);
    NSRect selected = [matches convertRect:[matches rectOfRow:0] toView:app.sidebar];
    NSRect strip = NSMakeRect(0,floor(NSMidY(selected)),NSWidth(app.sidebar.bounds),1);
    NSBitmapImageRep *before = [app.sidebar bitmapImageRepForCachingDisplayInRect:strip];
    NSBitmapImageRep *after = [app.sidebar bitmapImageRepForCachingDisplayInRect:strip];
    [app.sidebar cacheDisplayInRect:strip toBitmapImageRep:before];
    [matches selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
    [app.sidebar cacheDisplayInRect:strip toBitmapImageRep:after];
    NSInteger margin = before.pixelsWide * 6 / NSWidth(strip);
    for (NSInteger x=0; x<margin; x++) {
        NSInteger right = before.pixelsWide-1-x;
        assert([[before colorAtX:x y:0] isEqual:[after colorAtX:x y:0]]);
        assert([[before colorAtX:right y:0] isEqual:[after colorAtX:right y:0]]);
    }
    assert(NSMinX(selected)>=6 && NSMaxX(selected)<=NSWidth(app.sidebar.bounds)-6);
    assert([takeEvent(app,@"SelectRoom")[@"number"] isEqual:@4]);
    state[@"panel"] = @"";
    state[@"room_id"] = @4;
    state[@"selected_room"] = @3;
    present(app,state);
    assert(!app.sidebar.superview && app.detail.superview);
    [app enqueue:@"ToggleSidebar" number:0 value:nil extra:nil];
    assert([takeEvent(app,@"SelectRoom")[@"number"] isEqual:@1]);
    selectRoom(state,1);
    present(app,state);
    assert(!app.sidebar.superview && app.detail.superview && [app.model[@"room_id"] isEqual:@4]);
    finishSearchRestore(app,state);
    assert([app.model[@"server_search"] isEqual:@"Plan"] && [app.model[@"search_tab"] isEqual:@2]);
    puts("PASS Back restores the room, search field and tab without showing interim pages");
    state[@"search_tab"] = @0;
    state[@"search_hits"] = @[@{@"id":@"remote-hit",@"chat":@"chat-ref",@"preview":@"Plan"}];
    present(app,state);
    NSButton *jump = control(app.sidebar.page,NSButton.class,@"Go to message");
    assert(jump);
    [jump performClick:nil];
    NSDictionary *hit = takeEvent(app,@"JumpToHit");
    assert([hit[@"extra"] isEqual:@"remote-hit"] && [hit[@"value"] isEqual:@"chat-ref"]);
    state[@"panel"] = @"";
    present(app,state);
    [app.window setContentSize:NSMakeSize(1170,650)];
    [app arrange];
    assert(app.sidebar.superview && app.detail.superview && !app.conversation.hidden);
    puts("PASS single pane, nested Back, Find, global search, results and wide layout");
    state[@"sidebar_visible"] = @NO;
    state[@"panel"] = @"status";
    present(app,state);
    assert(app.sidebar.superview && app.inspector.hidden);
    state[@"panel"] = @"meetings";
    present(app,state);
    NSButton *account = control(app.sidebar,NSButton.class,@"Account");
    assert(account.isAccessibilitySelected && control(app.sidebar.page,NSButton.class,@"Back"));
    [account performClick:nil];
    assert([lastEvent(app)[@"action"] isEqual:@"ToggleStatusPanel"]);
    state[@"panel"] = @"status";
    present(app,state);
    [app enqueue:@"EscapeKey" number:0 value:nil extra:nil];
    assert([lastEvent(app)[@"action"] isEqual:@"ShowConversation"]);
    state[@"panel"] = @"";
    present(app,state);
    assert(!app.sidebar.superview && app.detail.superview);
    state[@"sidebar_visible"] = @YES;
    state[@"panel"] = @"people";
    present(app,state);
    state[@"panel"] = @"search";
    state[@"search_tab"] = @1;
    present(app,state);
    assert([(NSButton *)control(app.sidebar,NSButton.class,@"People") isAccessibilitySelected]);
    [app enqueue:@"EscapeKey" number:0 value:nil extra:nil];
    assert([lastEvent(app)[@"action"] isEqual:@"TogglePeoplePanel"]);
    state[@"panel"] = @"people";
    present(app,state);
    NSMenuItem *filter = [NSMenuItem new];
    filter.representedObject = @"FocusSearch";
    [app command:filter];
    assert([lastEvent(app)[@"action"] isEqual:@"ShowConversation"]);
    state[@"panel"] = @"";
    present(app,state);
    NSSearchField *field = control(app.sidebar,NSSearchField.class,@"Filter conversations");
    assert(field.currentEditor);
    [app enqueue:@"EscapeKey" number:0 value:nil extra:nil];
    assert(control(app.sidebar,NSButton.class,@"Search Teams"));
    puts("PASS hidden sidebar, nested Account and People, Escape and local filter shortcut");
}

static void checkRecovery(OTApp *app, NSMutableDictionary *state) {
    state[@"panel"] = @"";
    state[@"live"] = @NO;
    state[@"recovering"] = @YES;
    state[@"status_banner"] = @"Complete Microsoft login";
    present(app,state);
    assert(app.welcome.hidden && !app.conversation.hidden && app.reconnect.hidden);
    NSButton *send = control(app.conversation,NSButton.class,@"Send message");
    assert(send && !send.enabled);
    state[@"reconnect"] = @YES;
    state[@"status_banner"] = @"Offline · Saved chats";
    present(app,state);
    assert(!app.reconnect.hidden && app.reconnect.enabled && !app.banner.hidden);
    assert(NSMaxX(app.banner.frame) <= NSMinX(app.reconnect.frame));
    [app.reconnect performClick:nil];
    assert([lastEvent(app)[@"action"] isEqual:@"SignIn"]);
    [app.window setContentSize:NSMakeSize(390,520)];
    app.showList = YES;
    [app arrange];
    [app.split layoutSubtreeIfNeeded];
    NSButton *retry = control(app.sidebar,NSButton.class,@"Reconnect");
    assert(retry && retry.enabled && !app.detail.superview);
    NSTextField *notice = control(app.sidebar,NSTextField.class,@"Status");
    assert([notice.stringValue isEqual:state[@"status_banner"]]);
    NSTableView *list = control(app.sidebar,NSTableView.class,@"Conversations");
    [app.sidebar scrollToTop];
    NSRect fourth = [list convertRect:[list rectOfRow:5] toView:app.sidebar];
    assert(NSMaxY(fourth)<NSMinY(notice.frame));
    [list scrollRowToVisible:list.numberOfRows-1];
    NSRect last = [list convertRect:[list rectOfRow:list.numberOfRows-1] toView:app.sidebar];
    assert(NSMaxY(last)<=NSMinY(notice.frame));
    NSPoint edge = [app.sidebar convertPoint:NSMakePoint(20,NSMidY(notice.frame)) toView:app.sidebar.superview];
    assert(![[app.sidebar hitTest:edge] isDescendantOf:list]);
    [retry performClick:nil];
    assert([lastEvent(app)[@"action"] isEqual:@"SignIn"]);
    app.showList = NO;
    [app arrange];
    state[@"live"] = @YES;
    state[@"recovering"] = @NO;
    state[@"reconnect"] = @NO;
    state[@"status_banner"] = @"";
    present(app,state);
    assert(app.reconnect.hidden && app.banner.hidden);
    assert([(NSButton *)control(app.conversation,NSButton.class,@"Send message") isEnabled]);
    present(app,@{@"reconnect":@YES,@"recovering":@YES,@"search":@"",@"status_banner":@"Offline"});
    assert(!app.welcome.hidden && app.signIn.enabled && [app.signIn.title isEqual:@"Reconnect"]);
    present(app,@{@"signed_out":@YES,@"search":@"",@"status_banner":@""});
    assert(!app.welcome.hidden && [app.signIn.title isEqual:@"Sign in with Microsoft"]);
    assert(!app.events.count && !app.backStack.count && !app.forwardStack.count);
    puts("PASS automatic login, reconnect with and without rooms, compact retry, paused send and sign-out");
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited];
        OTApp *app = [OTApp new];
        app.renderPath = @"offline";
        [app setup];
        [NSApp finishLaunching];
        [app.window setContentSize:NSMakeSize(1160,760)];
        NSMutableDictionary *state = sample();
        state[@"panel"] = @"";
        present(app,state);
        CGFloat initialWidth = NSWidth(app.sidebar.frame);
        assert(initialWidth >= OTMinimumSidebar);
        state[@"open_thread_msg_id"] = @1;
        present(app,state);
        assert(NSWidth(app.sidebar.frame)==initialWidth);
        assert(![app.conversation.layer animationForKey:@"ot.navigation"]);
        state[@"open_thread_msg_id"] = @0;
        state[@"editing_msg_id"] = @1;
        present(app,state);
        assert(![app.conversation.layer animationForKey:@"ot.navigation"]);
        [app.split setPosition:332 ofDividerAtIndex:0];
        present(app,state);
        assert(NSWidth(app.sidebar.frame)==332);
        [app.split setPosition:initialWidth ofDividerAtIndex:0];
        [app.window setContentSize:NSMakeSize(1260,756)];
        assert(NSWidth(app.sidebar.frame)==initialWidth);
        puts("PASS initial sidebar width and stable conversation during reply and edit");
        checkNavigation(app,sample());
        checkReferences();
        checkRoutes(app,sample());
        checkPendingRooms(app);
        checkSearchAfterFailedLookup(app);
        checkPendingLookup(app);
        checkCompactStatus(app);
        checkSearchRefresh(app);
        checkThreadJumps(app);
        checkRecovery(app,sample());
        checkWindowControls(app);
        checkTitlebarNavigation(app);
        checkTransitionInset();
        checkFixedPaneInsets(app);
        checkSplitThreadHeader(app);
        checkImmediateBackTarget(app);
        checkSidebarCorners(app);

        NSBitmapImageRep *tiny = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:4 pixelsHigh:4
            bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace
            bytesPerRow:0 bitsPerPixel:0];
        NSData *png = [tiny representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
        NSMutableDictionary *fileState = sample();
        fileState[@"panel"] = @"file";
        fileState[@"preview_file_name"] = @"chart.png";
        fileState[@"preview_file_url"] = @"https://example.org/chart.png";
        fileState[@"preview_file_mime"] = @"image/png";
        fileState[@"preview_file_bytes"] = @(png.length);
        fileState[@"preview_file_image_b64"] = [png base64EncodedStringWithOptions:0];
        fileState[@"preview_file_error"] = @"";
        present(app,fileState);
        assert(control(app.inspector,NSImageView.class,nil));
        assert(control(app.inspector,NSButton.class,@"Copy image"));
        assert(control(app.inspector,NSButton.class,@"Save as…"));
        puts("PASS image file preview renders NSImageView with Copy image and Save as");

        NSMutableDictionary *infoState = sample();
        infoState[@"panel"] = @"info";
        infoState[@"room_members"] = @[@"Avery Kim",@"Jordan Lee",@"Morgan Chen"];
        present(app,infoState);
        BOOL sawMembersHeader = NO, sawAvery = NO, sawMorgan = NO;
        NSMutableArray<NSView *> *infoQueue = [NSMutableArray arrayWithObject:app.inspector];
        while (infoQueue.count) {
            NSView *v = infoQueue.firstObject;
            [infoQueue removeObjectAtIndex:0];
            if ([v isKindOfClass:NSTextField.class]) {
                NSString *txt = ((NSTextField *)v).stringValue;
                if ([txt isEqual:@"Members (3)"]) sawMembersHeader = YES;
                if ([txt isEqual:@"Avery Kim"]) sawAvery = YES;
                if ([txt isEqual:@"Morgan Chen"]) sawMorgan = YES;
            }
            [infoQueue addObjectsFromArray:v.subviews];
        }
        assert(sawMembersHeader && sawAvery && sawMorgan);
        puts("PASS Conversation Info renders room members");

        NSMutableDictionary *schedState = sample();
        schedState[@"panel"] = @"schedule";
        schedState[@"scheduled_drafts"] = @[
            @{@"id":@"s1",@"chat_id":@"19:design",@"room_title":@"Design review",@"send_at_ms":@1798340400000,@"content":@"Check icons"},
            @{@"id":@"s2",@"chat_id":@"19:fallback",@"room_title":@"",@"send_at_ms":@1798340400000,@"content":@"Fallback chat"}
        ];
        present(app,schedState);
        BOOL sawTitle = NO, sawFallback = NO;
        NSMutableArray<NSView *> *queue = [NSMutableArray arrayWithObject:app.inspector];
        while (queue.count) {
            NSView *v = queue.firstObject;
            [queue removeObjectAtIndex:0];
            if ([v isKindOfClass:NSTextField.class]) {
                NSString *txt = ((NSTextField *)v).stringValue;
                if ([txt containsString:@"Design review"]) sawTitle = YES;
                if ([txt containsString:@"19:fallback"]) sawFallback = YES;
            }
            [queue addObjectsFromArray:v.subviews];
        }
        assert(sawTitle && sawFallback);
        puts("PASS scheduled drafts display room_title with chat_id fallback");

        NSMutableDictionary *meetState = sample();
        meetState[@"panel"] = @"meetings";
        meetState[@"calendar_events"] = @[
            @{@"subject":@"Icon Sync",@"start":@{@"date_time":@"2026-12-28T14:30:00.0000000",@"time_zone":@"UTC"},@"join_url":@""}
        ];
        present(app,meetState);
        BOOL sawRaw = NO, sawFormatted = NO;
        queue = [NSMutableArray arrayWithObject:app.sidebar.page];
        while (queue.count) {
            NSView *v = queue.firstObject;
            [queue removeObjectAtIndex:0];
            if ([v isKindOfClass:NSTextField.class]) {
                NSString *txt = ((NSTextField *)v).stringValue;
                if ([txt containsString:@"2026-12-28T14:30:00"]) sawRaw = YES;
                if ([txt containsString:@"2026"] && [txt containsString:@"Dec"] && ![txt containsString:@"T14:30"]) sawFormatted = YES;
            }
            [queue addObjectsFromArray:v.subviews];
        }
        assert(!sawRaw && sawFormatted);
        puts("PASS meetings panel formats UTC ISO timestamps into local date and time");

        NSMutableDictionary *fwdState = sample();
        fwdState[@"panel"] = @"forward";
        fwdState[@"forward_msg_sender"] = @"Avery Kim";
        fwdState[@"forward_msg_excerpt"] = @"Quoted text to forward safely.";
        present(app, fwdState);
        BOOL sawFwdSender = NO, sawFwdExcerpt = NO;
        queue = [NSMutableArray arrayWithObject:app.inspector];
        while (queue.count) {
            NSView *v = queue.firstObject;
            [queue removeObjectAtIndex:0];
            if ([v isKindOfClass:NSTextField.class]) {
                NSString *txt = ((NSTextField *)v).stringValue;
                if ([txt isEqual:@"Avery Kim"]) sawFwdSender = YES;
                if ([txt isEqual:@"Quoted text to forward safely."]) sawFwdExcerpt = YES;
            }
            [queue addObjectsFromArray:v.subviews];
        }
        assert(sawFwdSender && sawFwdExcerpt);
        puts("PASS forward inspector renders quoted sender and excerpt card");

        NSString *amsURL = @"https://as-prod.asyncgw.teams.microsoft.com/v1/objects/info1/views/imgo";
        NSMutableDictionary *mediaInfoState = sample();
        mediaInfoState[@"panel"] = @"info";
        mediaInfoState[@"messages"] = @[
            @{@"id": @42, @"sender": @"Avery", @"body": @"[Attachment]", @"url": amsURL, @"image_urls": @[amsURL], @"reactions": @[], @"replies": @[]}
        ];
        present(app, mediaInfoState);
        BOOL sawMediaHeader = NO, sawRawAmsLink = NO;
        queue = [NSMutableArray arrayWithObject:app.inspector];
        while (queue.count) {
            NSView *v = queue.firstObject;
            [queue removeObjectAtIndex:0];
            if ([v isKindOfClass:NSTextField.class]) {
                NSString *txt = ((NSTextField *)v).stringValue;
                if ([txt isEqual:@"Media (1)"]) sawMediaHeader = YES;
                if ([txt containsString:@"asyncgw.teams.microsoft.com"]) sawRawAmsLink = YES;
            }
            if ([v isKindOfClass:NSButton.class]) {
                NSString *title = ((NSButton *)v).title;
                if ([title containsString:@"asyncgw.teams.microsoft.com"]) sawRawAmsLink = YES;
            }
            [queue addObjectsFromArray:v.subviews];
        }
        assert(sawMediaHeader && !sawRawAmsLink);
        puts("PASS Conversation Info shows Media grid and keeps AMS URLs out of Links");

        NSMutableDictionary *fwdMediaState = sample();
        fwdMediaState[@"panel"] = @"forward";
        fwdMediaState[@"room_title"] = @"Mac releases";
        fwdMediaState[@"forward_msg_sender"] = @"Avery Kim";
        fwdMediaState[@"forward_msg_subject"] = @"Release **v2.5** Ready";
        fwdMediaState[@"forward_msg_excerpt"] = @"Theme comparison `shots`.";
        fwdMediaState[@"forward_msg_image_url"] = amsURL;
        fwdMediaState[@"forward_msg_image_count"] = @3;
        present(app, fwdMediaState);
        NSView *thumbView = nil;
        NSTextField *excerptField = nil;
        NSTextField *subjectField = nil;
        BOOL sawFromHeading = NO;
        NSSearchField *fwdFilter = nil;
        Class thumbCls = NSClassFromString(@"OTForwardThumbView");
        queue = [NSMutableArray arrayWithObject:app.inspector];
        while (queue.count) {
            NSView *v = queue.firstObject;
            [queue removeObjectAtIndex:0];
            if ([v isKindOfClass:thumbCls]) thumbView = v;
            if ([v isKindOfClass:NSSearchField.class] && [v.accessibilityLabel isEqual:@"Filter conversations"]) fwdFilter = (NSSearchField *)v;
            if ([v isKindOfClass:NSTextField.class]) {
                NSString *txt = ((NSTextField *)v).stringValue;
                if ([txt isEqual:@"From Mac releases"]) sawFromHeading = YES;
                if ([txt isEqual:@"Release v2.5 Ready"]) subjectField = (NSTextField *)v;
                if ([txt isEqual:@"Theme comparison shots."]) excerptField = (NSTextField *)v;
            }
            [queue addObjectsFromArray:v.subviews];
        }
        assert(sawFromHeading && subjectField && thumbView && [[thumbView valueForKey:@"extraCount"] unsignedIntegerValue] == 2 && excerptField && fwdFilter);
        assert(!NSIntersectsRect(thumbView.frame, excerptField.frame) && !NSIntersectsRect(thumbView.frame, subjectField.frame));
        assert(NSMaxY(subjectField.frame) <= NSMinY(excerptField.frame) + 2);
        fwdFilter.stringValue = @"Jordan";
        [NSNotificationCenter.defaultCenter postNotificationName:NSControlTextDidChangeNotification object:fwdFilter];
        BOOL sawFwdJordan = NO, sawFwdMorgan = NO;
        queue = [NSMutableArray arrayWithObject:app.inspector];
        while (queue.count) {
            NSView *v = queue.firstObject;
            [queue removeObjectAtIndex:0];
            if ([v isKindOfClass:NSTextField.class]) {
                NSString *txt = ((NSTextField *)v).stringValue;
                if ([txt isEqual:@"Jordan Lee"]) sawFwdJordan = YES;
                if ([txt isEqual:@"Morgan Chen"]) sawFwdMorgan = YES;
            }
            [queue addObjectsFromArray:v.subviews];
        }
        assert(sawFwdJordan && !sawFwdMorgan);
        puts("PASS forward inspector shows From heading, bold subject, sanitized excerpt, thumbnail badge, and destination filter");

        NSMutableArray *manyMedia = [NSMutableArray array];
        for (int i = 0; i < 12; i++) {
            NSString *u = [NSString stringWithFormat:@"https://as-prod.asyncgw.teams.microsoft.com/v1/objects/m%d/views/imgo", i];
            [manyMedia addObject:@{@"id": @(200 + i), @"sender": @"Avery", @"body": @"[Attachment]", @"url": u, @"image_urls": @[u], @"reactions": @[], @"replies": @[]}];
        }
        NSMutableDictionary *expandInfo = sample();
        expandInfo[@"panel"] = @"info";
        expandInfo[@"messages"] = manyMedia;
        present(app, expandInfo);
        NSButton *showAllBtn = control(app.inspector, NSButton.class, @"Show all (12)");
        assert(showAllBtn);
        Class tileCls = NSClassFromString(@"OTMediaGridTile");
        NSUInteger tileCountBefore = 0;
        queue = [NSMutableArray arrayWithObject:app.inspector];
        while (queue.count) {
            NSView *v = queue.firstObject;
            [queue removeObjectAtIndex:0];
            if ([v isKindOfClass:tileCls]) tileCountBefore++;
            [queue addObjectsFromArray:v.subviews];
        }
        assert(tileCountBefore == 9);
        [showAllBtn performClick:nil];
        NSUInteger tileCountAfter = 0;
        queue = [NSMutableArray arrayWithObject:app.inspector];
        while (queue.count) {
            NSView *v = queue.firstObject;
            [queue removeObjectAtIndex:0];
            if ([v isKindOfClass:tileCls]) tileCountAfter++;
            [queue addObjectsFromArray:v.subviews];
        }
        assert(tileCountAfter == 12 && control(app.inspector, NSButton.class, @"Show less"));
        puts("PASS Conversation Info Media grid expands from 9 to 12 tiles");

        NSMutableDictionary *mdPreviewState = sample();
        NSMutableArray *mdRooms = [mdPreviewState[@"rooms"] mutableCopy];
        NSMutableDictionary *firstRoom = [mdRooms[0] mutableCopy];
        firstRoom[@"preview"] = @"Shipped **bold** and `swift build`";
        mdRooms[0] = firstRoom;
        mdPreviewState[@"rooms"] = mdRooms;
        mdPreviewState[@"panel"] = @"";
        present(app, mdPreviewState);
        BOOL sawCleanPreview = NO, sawRawMd = NO;
        queue = [NSMutableArray arrayWithObject:app.sidebar];
        while (queue.count) {
            NSView *v = queue.firstObject;
            [queue removeObjectAtIndex:0];
            if ([v isKindOfClass:NSTextField.class]) {
                NSString *txt = ((NSTextField *)v).stringValue;
                if ([txt isEqual:@"Shipped bold and swift build"]) sawCleanPreview = YES;
                if ([txt containsString:@"**"] || [txt containsString:@"`"]) sawRawMd = YES;
            }
            [queue addObjectsFromArray:v.subviews];
        }
        assert(sawCleanPreview && !sawRawMd);
        puts("PASS sidebar room preview strips markdown punctuation");

        Class cleanCls = NSClassFromString(@"OTCleanSearchField");
        assert(cleanCls);
        NSMutableDictionary *sState = sample();
        sState[@"panel"] = @"search";
        sState[@"search_tab"] = @0;
        present(app, sState);
        NSSearchField *srvField = control(app.sidebar.page, NSSearchField.class, @"Search messages");
        assert(srvField && [srvField isKindOfClass:cleanCls]);
        sState[@"panel"] = @"gif";
        present(app, sState);
        NSSearchField *gifField = control(app.inspector, NSSearchField.class, @"Search GIFs");
        assert(gifField && [gifField isKindOfClass:cleanCls]);
        sState[@"panel"] = @"";
        present(app, sState);
        [app.sidebar focusSearch];
        NSSearchField *sideField = control(app.sidebar, NSSearchField.class, @"Filter conversations");
        assert(sideField && [sideField isKindOfClass:cleanCls]);
        puts("PASS Search, GIFs, and Sidebar filter all use OTCleanSearchField");

        Class cleanTextCls = NSClassFromString(@"OTCleanTextField");
        assert(cleanTextCls);
        NSMutableDictionary *formState = sample();
        formState[@"panel"] = @"status";
        present(app, formState);
        NSTextField *statusField = control(app.sidebar.page, NSTextField.class, @"Set a status message");
        assert(statusField && [statusField isKindOfClass:cleanTextCls]);
        formState[@"panel"] = @"people";
        present(app, formState);
        NSTextField *guestField = control(app.sidebar.page, NSTextField.class, @"Guest email");
        assert(guestField && [guestField isKindOfClass:cleanTextCls]);
        formState[@"panel"] = @"forward";
        present(app, formState);
        NSTextField *noteField = control(app.inspector, NSTextField.class, @"Optional note");
        NSSearchField *fwdSearch = control(app.inspector, NSSearchField.class, @"Filter conversations");
        assert(noteField && [noteField isKindOfClass:cleanTextCls]);
        assert(fwdSearch && [fwdSearch isKindOfClass:cleanCls]);
        puts("PASS Account, People, and Forward forms use OTCleanTextField");

        NSString *pfpA = @"11111111-1111-1111-1111-111111111111";
        NSString *pfpB = @"22222222-2222-2222-2222-222222222222";
        NSImage *imgA = [[NSImage alloc] initWithSize:NSMakeSize(24, 24)];
        [imgA lockFocus];
        [NSColor.systemTealColor setFill];
        NSRectFill(NSMakeRect(0, 0, 24, 24));
        [imgA unlockFocus];
        [OTMediaStore.shared resetForTesting];
        [OTMediaStore.shared seedImage:imgA data:nil forURL:OTAvatarPhotoURL(pfpA)];
        [OTMediaStore.shared seedImage:imgA data:nil forURL:OTAvatarPhotoURL(pfpB)];
        NSMutableDictionary *pfpState = sample();
        pfpState[@"own_avatar_id"] = pfpA;
        pfpState[@"room_avatar_id"] = pfpB;
        pfpState[@"room_members"] = @[@"Ada", @"Ben"];
        pfpState[@"room_member_avatars"] = @[pfpA, pfpB];
        NSMutableArray *pfpRooms = [pfpState[@"rooms"] mutableCopy];
        NSMutableDictionary *pfpRoom0 = [pfpRooms[0] mutableCopy];
        pfpRoom0[@"avatar_id"] = pfpB;
        pfpRooms[0] = pfpRoom0;
        pfpState[@"rooms"] = pfpRooms;
        pfpState[@"panel"] = @"info";
        present(app, pfpState);
        assert([OTMediaStore.shared cachedImageForURL:OTAvatarPhotoURL(pfpA)] != nil);
        pfpState[@"panel"] = @"status";
        present(app, pfpState);
        pfpState[@"panel"] = @"people";
        present(app, pfpState);
        [OTMediaStore.shared resetForTesting];
        puts("PASS sidebar, Info, Account, and People accept profile photo IDs cleanly");
        return 0;
    }
}
