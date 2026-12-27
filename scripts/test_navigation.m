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
        assert(([content.layer animationForKey:@"ot.navigation"] != nil) == OTMotionEnabled());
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

static void checkRoutes(OTApp *app, NSMutableDictionary *state) {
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
    assert([lastEvent(app)[@"action"] isEqual:@"SelectRoom"] && [lastEvent(app)[@"number"] isEqual:@4]);
    state[@"search"] = @"";
    state[@"room_id"] = @4;
    state[@"selected_room"] = @3;
    present(app,state);
    assert(!control(app.conversation,NSButton.class,@"Back") && !control(app.conversation,NSButton.class,@"Forward"));
    [app enqueue:@"Back" number:0 value:nil extra:nil];
    assert([lastEvent(app)[@"number"] isEqual:@1]);
    state[@"room_id"] = @1;
    state[@"selected_room"] = @0;
    present(app,state);
    [app enqueue:@"ForwardHistory" number:0 value:nil extra:nil];
    assert([lastEvent(app)[@"number"] isEqual:@4]);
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
    present(app,state);
    assert(app.detail.superview && !app.sidebar.superview);
    assert([control(app.conversation,NSButton.class,@"Conversation info") isEnabled]);
    [app enqueue:@"SelectRoom" number:1 value:nil extra:nil];
    assert([lastEvent(app)[@"number"] isEqual:@1]);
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
    assert([lastEvent(app)[@"action"] isEqual:@"ToggleInfoPanel"]);
    state[@"panel"] = @"search";
    state[@"search_tab"] = @2;
    state[@"server_search"] = @"Plan";
    present(app,state);
    assert(app.sidebar.superview && !app.detail.superview && !app.sidebar.page.hidden);
    assert(control(app.sidebar,NSButton.class,@"Chats"));
    NSTableView *matches = control(app.sidebar.page,NSTableView.class,@"Matching chats");
    assert(matches && matches.numberOfRows==1);
    assert(NSWidth(matches.frame)==NSWidth(matches.superview.bounds));
    assert(matches.tableColumns.firstObject.width==NSWidth(app.sidebar.frame));
    [matches selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
    assert([lastEvent(app)[@"number"] isEqual:@4]);
    state[@"panel"] = @"";
    state[@"room_id"] = @4;
    state[@"selected_room"] = @3;
    present(app,state);
    assert(!app.sidebar.superview && app.detail.superview);
    [app enqueue:@"ToggleSidebar" number:0 value:nil extra:nil];
    assert([lastEvent(app)[@"action"] isEqual:@"SetSearchTab"] && [lastEvent(app)[@"number"] isEqual:@2]);
    state[@"panel"] = @"search";
    state[@"search_tab"] = @0;
    state[@"search_hits"] = @[@{@"id":@"remote-hit",@"chat":@"chat-ref",@"preview":@"Plan"}];
    present(app,state);
    NSButton *jump = control(app.sidebar.page,NSButton.class,@"Go to message");
    assert(jump);
    [jump performClick:nil];
    assert([lastEvent(app)[@"extra"] isEqual:@"remote-hit"] && [lastEvent(app)[@"value"] isEqual:@"chat-ref"]);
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
    [app.window setContentSize:NSMakeSize(470,650)];
    app.showList = YES;
    [app arrange];
    [app.split layoutSubtreeIfNeeded];
    NSButton *retry = control(app.sidebar,NSButton.class,@"Reconnect");
    assert(retry && retry.enabled && !app.detail.superview);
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
        checkRecovery(app,sample());
        return 0;
    }
}
