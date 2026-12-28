#import "OTUI.h"
#include <assert.h>

@interface OTConversation (ConversationTest)
- (BOOL)useGlass;
- (NSMenu *)emojiMenuForMessage:(NSNumber *)mid;
@end

@interface TestConversation : OTConversation
@property BOOL forceSolid;
@end
@implementation TestConversation
- (BOOL)useGlass { return !self.forceSolid && [super useGlass]; }
@end

static id find(NSView *root, Class type, NSString *text) {
    if (root.hidden) return nil;
    if ([root isKindOfClass:type]) {
        if (!text) return root;
        if ([root isKindOfClass:NSButton.class] && [[(NSButton *)root title] isEqual:text]) return root;
        if ([root isKindOfClass:NSTextField.class] && [[(NSTextField *)root stringValue] isEqual:text]) return root;
    }
    for (NSView *child in root.subviews) {
        id result = find(child,type,text);
        if (result) return result;
    }
    return nil;
}

static NSView *glassGroup(NSView *control) {
    Class glass = NSClassFromString(@"NSGlassEffectView");
    for (NSView *parent = control.superview; parent; parent = parent.superview)
        if ([parent isKindOfClass:glass]) return parent;
    return nil;
}

static NSDictionary *message(int n, NSString *body) {
    return @{@"id":@(n), @"sender":@"Avery", @"initials":@"AV", @"time":@"10:14", @"body":body,
             @"reactions":@[], @"replies":@[], @"arrival_ms":@1798340400000};
}

static NSDictionary *model(int room, NSArray *messages) {
    return @{@"rooms":@[@{@"index":@0,@"initials":@"AB"}], @"selected_room":@0, @"room_id":@(room),
             @"messages":messages, @"room_title":@"Test", @"room_loaded":@YES, @"composer":@"",
             @"open_thread_msg_id":@0, @"thread_composer":@"", @"edit_field":@""};
}

static void render(OTConversation *view, NSDictionary *state) {
    [view apply:state];
    [view layoutSubtreeIfNeeded];
    [view.window displayIfNeeded];
}

static NSData *pixels(NSView *view) {
    NSBitmapImageRep *image = [view bitmapImageRepForCachingDisplayInRect:view.bounds];
    [view cacheDisplayInRect:view.bounds toBitmapImageRep:image];
    return [image representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
}

static void checkActions(NSButton *button) {
    NSWorkspace *workspace = NSWorkspace.sharedWorkspace;
    if (workspace.accessibilityDisplayShouldIncreaseContrast || workspace.isVoiceOverEnabled) return;
    NSView *row = button.superview;
    NSRect frame = button.frame;
    NSData *idle = pixels(button);
    NSEvent *enter = [NSEvent enterExitEventWithType:NSEventTypeMouseEntered location:NSZeroPoint modifierFlags:0
        timestamp:0 windowNumber:row.window.windowNumber context:nil eventNumber:1 trackingNumber:0 userData:NULL];
    [row mouseEntered:enter];
    NSData *hover = pixels(button);
    assert(![hover isEqual:idle] && NSEqualRects(frame,button.frame));
    [row mouseExited:[NSEvent enterExitEventWithType:NSEventTypeMouseExited location:NSZeroPoint modifierFlags:0
        timestamp:1 windowNumber:row.window.windowNumber context:nil eventNumber:2 trackingNumber:0 userData:NULL]];
    assert([idle isEqual:pixels(button)]);
    assert([button.window makeFirstResponder:button]);
    assert([hover isEqual:pixels(button)]);
    [button.window makeFirstResponder:nil];
    assert([idle isEqual:pixels(button)]);
    [row mouseEntered:enter];
    [row prepareForReuse];
    assert([idle isEqual:pixels(button)]);
    puts("PASS message actions on hover, keyboard focus and row reuse without reflow");
}

static void checkHoverIdentity(OTConversation *view) {
    NSWorkspace *workspace = NSWorkspace.sharedWorkspace;
    if (workspace.accessibilityDisplayShouldIncreaseContrast || workspace.isVoiceOverEnabled) return;
    int room = 3, messageID = 16;
    render(view,model(room,@[message(messageID,@"First")]));
    NSButton *button = find(view,NSButton.class,@"Message actions");
    NSData *idle = pixels(button);
    for (NSArray *next in @[@[@4,@16],@[@4,@17]]) {
        [button.superview mouseEntered:[NSEvent enterExitEventWithType:NSEventTypeMouseEntered
            location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:view.window.windowNumber
            context:nil eventNumber:1 trackingNumber:0 userData:NULL]];
        NSData *hover = pixels(button);
        assert(![idle isEqual:hover]);
        render(view,model(room,@[message(messageID,@"Updated")]));
        assert([hover isEqual:pixels(find(view,NSButton.class,@"Message actions"))]);
        room = [next[0] intValue];
        messageID = [next[1] intValue];
        render(view,model(room,@[message(messageID,@"Other")]));
        button = find(view,NSButton.class,@"Message actions");
        assert([idle isEqual:pixels(button)]);
    }
    puts("PASS replacing a message or its room clears the old hover action");
}

static void checkFocus(OTConversation *view) {
    NSWindow *window = view.window;
    NSMutableDictionary *state = [model(8,@[message(18,@"An earlier message")]) mutableCopy];
    state[@"editing_msg_id"] = @0;
    render(view,[state copy]);
    [window makeFirstResponder:nil];
    [view layoutSubtreeIfNeeded];
    NSView *tray = [find(view,NSButton.class,@"Emoji") superview];
    NSData *idle = pixels(tray);
    [view focusComposer];
    [view layoutSubtreeIfNeeded];
    assert([[(NSView *)window.firstResponder accessibilityLabel] isEqual:@"Write a message"]);
    assert(![idle isEqual:pixels(tray)]);
    [window makeFirstResponder:nil];
    [view layoutSubtreeIfNeeded];
    assert([idle isEqual:pixels(tray)]);
    state[@"edit_field"] = @"Editing a message";
    state[@"editing_msg_id"] = @18;
    render(view,[state copy]);
    assert([[(NSView *)window.firstResponder accessibilityLabel] isEqual:@"Edit message"]);
    state[@"open_thread_msg_id"] = @18;
    render(view,[state copy]);
    assert([[(NSView *)window.firstResponder accessibilityLabel] isEqual:@"Reply in thread"]);
    state[@"open_thread_msg_id"] = @0;
    render(view,[state copy]);
    assert([[(NSView *)window.firstResponder accessibilityLabel] isEqual:@"Edit message"]);
    assert([[(NSTextView *)window.firstResponder string] isEqual:@"Editing a message"]);
    puts("PASS composer ring before typing and opening and closing a thread during an edit");
}

static void checkStatusActions(OTConversation *view) {
    NSMutableDictionary *failed = [message(18,@"Retry this one") mutableCopy];
    failed[@"from_me"] = @YES;
    failed[@"delivery_state"] = @2;
    NSMutableDictionary *urgent = [message(19,@"Please confirm") mutableCopy];
    urgent[@"importance"] = @2;
    NSMutableDictionary *quoted = [urgent mutableCopy];
    quoted[@"id"] = @20;
    quoted[@"reply_to_sender"] = @"Morgan";
    NSMutableDictionary *state = [model(8,@[failed,urgent,quoted]) mutableCopy];
    NSSize original = view.bounds.size;
    for (NSNumber *channel in @[@YES,@NO]) {
        state[@"room_channel"] = channel;
        for (NSNumber *width in @[@360,@390,@400,@680,@930]) {
            [view.window setContentSize:NSMakeSize(width.doubleValue,610)];
            render(view,[state copy]);
            NSTableView *table = find(view,NSTableView.class,nil);
            for (NSInteger row=1;row<=3;row++) {
                NSView *cell = [table viewAtColumn:0 row:row makeIfNecessary:YES];
                NSButton *action = find(cell,NSButton.class,row==1 ? @"Retry" : @"Acknowledge");
                assert(action);
                if (channel.boolValue)
                    assert(find(cell,NSButton.class,@"Reply") && find(cell,NSButton.class,@"Message actions"));
                for (NSView *child in action.superview.subviews) {
                    assert(NSContainsRect(action.superview.bounds,child.frame));
                    if (child!=action) assert(!NSIntersectsRect(child.frame,action.frame));
                }
                NSView *card = action.superview;
                NSPoint edge = NSMakePoint(NSMaxX(action.frame)-6,NSMinY(action.frame)+2);
                assert([card hitTest:[card convertPoint:edge toView:card.superview]] == action);
            }
        }
    }
    [view.window setContentSize:original];
    puts("PASS Retry and Acknowledge have distinct hit areas from labels and channel actions");
}

static void checkBubbles(OTConversation *view) {
    NSMutableDictionary *urgent = [message(31,@"OK") mutableCopy];
    urgent[@"importance"] = @2;
    urgent[@"replies"] = @[message(34,@"Why?")];
    NSMutableDictionary *failed = [message(32,@"No") mutableCopy];
    failed[@"from_me"] = @YES;
    failed[@"delivery_state"] = @2;
    NSMutableDictionary *sent = [message(33,@"This line has enough text to wrap in the smallest chat pane.") mutableCopy];
    sent[@"from_me"] = sent[@"read"] = @YES;
    sent[@"likes"] = @1;
    NSMutableDictionary *shortLines = [message(35,@"A\nB") mutableCopy];
    shortLines[@"from_me"] = shortLines[@"read"] = @YES;
    shortLines[@"time"] = @"12:26 AM";
    NSArray *messages = @[urgent,failed,sent,shortLines];
    NSSize original = view.bounds.size;
    for (NSNumber *width in @[@360,@390,@400,@680,@930]) {
        [view.window setContentSize:NSMakeSize(width.doubleValue,610)];
        render(view,model(9,messages));
        NSTableView *table = find(view,NSTableView.class,nil);
        for (NSInteger i=1; i<=(NSInteger)messages.count; i++) {
            NSView *row = [table viewAtColumn:0 row:i makeIfNecessary:YES];
            NSButton *menu = find(row,NSButton.class,@"Message actions");
            NSTextField *text = find(row,NSTextField.class,messages[i-1][@"body"]);
            NSView *card = text.superview;
            assert(menu && card.menu == menu.menu && NSContainsRect(row.bounds,menu.frame));
            assert(!NSIntersectsRect(card.frame,menu.frame));
            for (NSView *child in card.subviews) assert(NSContainsRect(card.bounds,child.frame));
        }
        for (NSString *name in @[@"Acknowledge",@"Retry",@"1 reply"])
            assert(find(table,NSButton.class,name));
        NSTextField *stamp = find(table,NSTextField.class,@"10:14  ✓✓");
        assert([stamp.accessibilityLabel isEqual:@"10:14, Seen"]);
    }
    [view.window setContentSize:original];
    puts("PASS message controls stay inside their rows at 360–930 points and expose read state");
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited];
        [NSApp finishLaunching];
        NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,900,670)
            styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
        __block NSString *action;
        __block unsigned long long target;
        TestConversation *view = [[TestConversation alloc] initWithEmit:^(NSString *name, unsigned long long mid, NSString *value, NSString *extra) {
            action = name;
            target = mid;
        }];
        window.contentView = view;
        checkHoverIdentity(view);
        checkFocus(view);
        checkStatusActions(view);
        checkBubbles(view);
        NSMutableDictionary *second = [message(2,@"A follow-up") mutableCopy];
        second[@"continues_sender"] = @YES;
        render(view,model(7,@[message(1,@"Hello"),[second copy]]));
        NSTableView *groupTable = find(view,NSTableView.class,nil);
        NSView *followUp = [groupTable viewAtColumn:0 row:2 makeIfNecessary:YES];
        NSView *first = [groupTable viewAtColumn:0 row:1 makeIfNecessary:YES];
        assert(!find(first,OTAvatar.class,nil) && find(followUp,OTAvatar.class,nil));
        assert(find(followUp,NSTextField.class,@"A follow-up"));
        assert(!find(followUp,NSTextField.class,@"Avery"));
        assert(find(followUp,NSButton.class,@"Message actions"));
        CGFloat grouped = NSHeight([groupTable rectOfRow:2]);
        second[@"continues_sender"] = @NO;
        render(view,model(7,@[message(1,@"Hello"),[second copy]]));
        assert(find([groupTable viewAtColumn:0 row:2 makeIfNecessary:YES],NSTextField.class,@"Avery"));
        assert(find([groupTable viewAtColumn:0 row:1 makeIfNecessary:YES],OTAvatar.class,nil));
        assert(NSHeight([groupTable rectOfRow:2])>grouped);
        second[@"continues_sender"] = @YES;
        second[@"arrival_ms"] = @1798426800000;
        render(view,model(7,@[message(1,@"Hello"),[second copy]]));
        assert(find([groupTable viewAtColumn:0 row:3 makeIfNecessary:YES],NSTextField.class,@"Avery"));
        puts("PASS nearby chat groups, sender changes and day boundaries");
        NSMutableArray *messages = [NSMutableArray array];
        for (int i=1; i<=160; i++)
            [messages addObject:message(i,[NSString stringWithFormat:@"Message %d",i])];
        render(view,model(1,[messages copy]));
        NSTableView *table = find(view,NSTableView.class,nil);
        assert(table.numberOfRows==161);
        assert(![table viewAtColumn:0 row:1 makeIfNecessary:NO]);
        NSView *last = [table viewAtColumn:0 row:160 makeIfNecessary:NO];
        assert(find(last,NSTextField.class,@"Message 160"));
        [view revealMessage:@82];
        [view layoutSubtreeIfNeeded];
        NSRect hit = [table rectOfRow:82];
        assert(NSContainsRect(NSInsetRect(table.visibleRect,0,12),hit));
        [table scrollRowToVisible:1];
        [view layoutSubtreeIfNeeded];
        assert(find(table,NSTextField.class,@"Message 1"));
        [messages addObject:message(161,@"Later")];
        render(view,model(1,[messages copy]));
        assert(NSMinY(table.visibleRect)<100);
        render(view,model(2,@[message(200,@"Temporary room")]));
        render(view,model(1,[messages copy]));
        assert(NSMinY(table.visibleRect)<100);
        [view scrollToLatest];
        assert(NSMaxY(table.visibleRect)>=NSHeight(table.frame)-2);
        [table scrollRowToVisible:161];
        [view layoutSubtreeIfNeeded];
        [messages addObject:message(162,@"Final")];
        render(view,model(1,[messages copy]));
        assert(find(table,NSTextField.class,@"Final"));

        render(view,model(2,@[message(200,@"First")]));
        NSView *locatedCard = [find(table,NSTextField.class,@"First") superview];
        NSData *normal = pixels(locatedCard);
        [view revealMessage:@200];
        [view layoutSubtreeIfNeeded];
        assert(![normal isEqual:pixels(locatedCard)]);
        [view scrollToLatest];
        assert([normal isEqual:pixels(locatedCard)]);
        NSButton *more = find(table,NSButton.class,@"Message actions");
        assert(more.menu.delegate);
        checkActions(more);
        NSMutableDictionary *other = [model(3,@[message(300,@"Other")]) mutableCopy];
        other[@"reaction_keys"] = @[@{@"key":@"like",@"glyph":@"👍",@"label":@"Like"}];
        render(view,other);
        assert(more==find(table,NSButton.class,@"Message actions"));
        [more.menu.delegate menuNeedsUpdate:more.menu];
        NSMenuItem *reply = [more.menu itemWithTitle:@"Reply in thread"];
        [NSApp sendAction:reply.action to:reply.target from:reply];
        assert([action isEqual:@"OpenThread"] && target==300);
        NSMenuItem *pin = [more.menu itemWithTitle:@"Pin"];
        assert(pin);
        [NSApp sendAction:pin.action to:pin.target from:pin];
        assert([action isEqual:@"TogglePinMessage"] && target==300);

        NSMenuItem *react = [more.menu itemWithTitle:@"Add reaction"].submenu.itemArray.firstObject;
        [NSApp sendAction:react.action to:react.target from:react];
        assert([action isEqual:@"React"] && target==300);
        CGFloat shortHeight = NSHeight([table rectOfRow:1]);
        for (NSNumber *mine in @[@YES,@NO]) {
            NSMutableDictionary *reacted = [message(300,@"Other") mutableCopy];
            reacted[@"reactions"] = @[@{@"key":@"like", @"count":@2, @"by_me":mine}];
            NSMutableDictionary *update = [other mutableCopy];
            update[@"messages"] = @[reacted];
            render(view,update);
            NSButton *like = find(table,NSButton.class,@"👍  2");
            assert(like && like.isAccessibilitySelected == mine.boolValue);
            assert([like.accessibilityLabel hasPrefix:mine.boolValue ? @"Remove" : @"Add"]);
        }
        NSString *longBody = [@"More text " stringByPaddingToLength:850 withString:@"wrap here " startingAtIndex:0];
        render(view,model(3,@[message(300,longBody)]));
        assert(NSHeight([table rectOfRow:1]) > shortHeight);
        assert(find(table,NSTextField.class,longBody));
        NSMutableDictionary *post = [model(3,@[message(300,@"Channel post")]) mutableCopy];
        post[@"room_channel"] = @YES;
        render(view,post);
        [find(table,NSButton.class,@"Reply") performClick:nil];
        assert([action isEqual:@"OpenThread"] && target==300);
        assert(!find(table,NSButton.class,@"Reply in thread"));

        NSMutableDictionary *rich = [message(400,@"See the new design") mutableCopy];
        rich[@"file_attachments"] = @[@{@"name":@"Draft.pdf",@"url":@"https://example.org/draft"}];
        rich[@"link_preview"] = @{@"title":@"Design",@"url":@"https://example.org/",@"description":@"A long preview."};
        rich[@"reactions"] = @[@{@"key":@"like",@"count":@2}];
        NSMutableDictionary *replyWithFile = [message(401,@"Thread response") mutableCopy];
        replyWithFile[@"file_attachments"] = @[@{@"name":@"Reply.txt",@"url":@"https://example.org/reply"}];
        rich[@"replies"] = @[replyWithFile];
        NSMutableDictionary *thread = [model(4,@[rich]) mutableCopy];
        thread[@"open_thread_msg_id"] = @400;
        thread[@"thread_reply_target_id"] = @401;
        render(view,[thread copy]);
        assert(find(view,NSTextField.class,@"Reply unavailable"));
        [find(view,NSButton.class,@"Clear reply target") performClick:nil];
        assert([action isEqual:@"SetThreadReplyTarget"] && target==0);
        thread[@"thread_reply_target_id"] = @0;
        thread[@"quoted_reply_id"] = @401;
        render(view,[thread copy]);
        assert(find(view,NSTextField.class,@"Replying to Avery"));
        NSMutableDictionary *fileOnly = [replyWithFile mutableCopy];
        fileOnly[@"body"] = @"";
        NSMutableDictionary *root = [rich mutableCopy];
        root[@"replies"] = @[fileOnly];
        thread[@"messages"] = @[root];
        render(view,[thread copy]);
        assert(find(view,NSTextField.class,@"Reply.txt"));
        thread[@"messages"] = @[rich];
        render(view,[thread copy]);
        NSScrollView *replies = [find(view,NSButton.class,@"Reply.txt") enclosingScrollView];
        assert(find(replies,NSTextField.class,@"Thread response"));
        NSRect chat = table.enclosingScrollView.frame;
        assert(NSMinX(replies.frame)-NSMaxX(chat)==1);
        assert(NSMaxX(replies.frame)==NSWidth(view.bounds));
        assert(NSMinY(replies.frame)<=NSMinY(chat));
        for (NSString *title in @[@"Send message", @"Send reply"]) {
            NSButton *sendButton = find(view,NSButton.class,title);
            NSView *surface = glassGroup(sendButton) ?: sendButton.superview;
            NSRect frame = [surface convertRect:surface.bounds toView:view];
            NSRect pane = [title isEqual:@"Send reply"] ? replies.frame : chat;
            assert(NSMaxX(pane)-NSMaxX(frame)==OTChatMargin && NSWidth(frame)==44);
            assert(NSHeight(view.bounds)-NSMaxY(frame)==OTChatMargin);
            assert([[surface valueForKey:glassGroup(sendButton) ? @"cornerRadius" : @"radius"] doubleValue]==22);
        }
        NSButton *preview = find(table,NSButton.class,@"Draft.pdf");
        assert(preview.image && [preview.accessibilityLabel isEqual:@"Preview Draft.pdf"]);
        [preview performClick:nil];
        assert([action isEqual:@"OpenFilePreview"]);
        NSButton *quote = find(view,NSButton.class,@"Quote reply");
        [quote performClick:nil];
        assert([action isEqual:@"SetThreadReplyTarget"] && target==401);
        [window setContentSize:NSMakeSize(510,640)];
        [view layoutSubtreeIfNeeded];
        assert(find(view,NSTextField.class,@"Thread response"));
        assert(find(replies,NSButton.class,@"Draft.pdf"));
        assert(find(replies,NSButton.class,@"Reply.txt"));
        assert(NSWidth(replies.frame)==NSWidth(view.bounds));
        assert(!find(view,NSButton.class,@"Send message"));
        thread[@"thread_composer"] = @"Reply draft";
        render(view,[thread copy]);
        NSButton *sendReply = find(view,NSButton.class,@"Send reply");
        assert(sendReply.enabled && (glassGroup(sendReply)!=nil)==[view useGlass]);
        [sendReply performClick:nil];
        assert([action isEqual:@"SendThreadReply"]);
        thread[@"messages"] = @[message(400,@"New thread")];
        render(view,[thread copy]);
        assert(find(view,NSTextField.class,@"No replies yet"));
        [find(view,NSButton.class,@"Close thread") performClick:nil];
        assert([action isEqual:@"CloseThread"]);
        thread[@"open_thread_msg_id"] = @0;
        render(view,[thread copy]);
        assert(find(view,NSButton.class,@"Send message") && !find(view,NSButton.class,@"Send reply"));
        assert(NSWidth(table.enclosingScrollView.frame)==NSWidth(view.bounds));
        NSMutableDictionary *draft = [model(7,@[message(700,@"Original")]) mutableCopy];
        draft[@"composer"] = @"First line\nSecond line";
        render(view,[draft copy]);
        [view focusComposer];
        NSTextView *editor = (NSTextView *)window.firstResponder;
        assert([editor isKindOfClass:NSTextView.class] && [editor.string isEqual:draft[@"composer"]]);
        editor.selectedRange = NSMakeRange(3,4);
        NSButton *send = find(view,NSButton.class,@"Send message");
        assert(send.enabled && find(view,NSButton.class,@"Find in chat"));
        NSView *group = glassGroup(find(view,NSButton.class,@"Find in chat"));
        NSView *tray = glassGroup(send);
        if ([view useGlass]) assert(group && tray && group!=tray && !glassGroup(table));
        [window setContentSize:NSMakeSize(410,640)];
        [view layoutSubtreeIfNeeded];
        assert(!find(view,NSButton.class,@"Meetings"));
        NSButton *options = find(view,NSButton.class,@"Conversation options");
        for (NSString *title in @[@"People",@"Meetings",@"Account",@"New chat",@"Saved messages",@"Search Teams",@"Switch appearance"])
            assert(![options.menu itemWithTitle:title]);
        NSMenuItem *tabs = [options.menu itemWithTitle:@"Chat tabs"];
        assert(tabs && [options.menu itemWithTitle:@"Conversation info"]);
        [NSApp sendAction:tabs.action to:tabs.target from:tabs];
        assert([action isEqual:@"ToggleTabsPanel"]);
        assert(find(view,NSButton.class,@"Send message")==send);
        assert(glassGroup(options)==group && glassGroup(send)==tray);

        for (NSNumber *solid in @[@YES,@NO]) {
            view.forceSolid = solid.boolValue;
            [NSWorkspace.sharedWorkspace.notificationCenter
                postNotificationName:NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification object:NSWorkspace.sharedWorkspace];
            [view layoutSubtreeIfNeeded];
            NSButton *currentSend = find(view,NSButton.class,@"Send message");
            assert(currentSend.enabled && (glassGroup(currentSend)!=nil)==[view useGlass]);
            assert((glassGroup(find(view,NSButton.class,@"Conversation options"))!=nil)==[view useGlass]);
            assert(window.firstResponder==editor && NSEqualRanges(editor.selectedRange,NSMakeRange(3,4)));
            assert([editor.string isEqual:draft[@"composer"]]);
            NSButton *attach = find(view,NSButton.class,@"Attachments and options");
            NSMenuItem *file = [attach.menu itemWithTitle:@"Attach file"];
            assert(file && [attach.menu itemWithTitle:@"Attach image"] && [attach.menu itemWithTitle:@"Schedule a message"]);
            [NSApp sendAction:file.action to:file.target from:file];
            assert([action isEqual:@"PickFile"]);
            action = nil;
            [currentSend performClick:nil];
            assert([action isEqual:@"SendMessage"]);
        }
        draft[@"editing_msg_id"] = @700;
        draft[@"edit_field"] = @"Updated";
        render(view,[draft copy]);
        assert(!find(view,NSButton.class,@"Send message"));
        NSButton *save = find(view,NSButton.class,@"Save");
        assert(save.enabled && (glassGroup(save)!=nil)==[view useGlass]);
        [save performClick:nil];
        assert([action isEqual:@"CommitEdit"]);
        [window setContentSize:NSMakeSize(900,670)];
        puts("PASS composer focus, selection, compact menu, accessibility changes and editing");
        render(view,model(5,@[@{@"id":@500,@"deleted":@YES,@"body":@"Removed"}]));
        assert(find(view,NSTextField.class,@"Removed"));
        assert(!find(view,NSButton.class,@"Message actions"));
        NSMutableDictionary *picker = [model(6,@[]) mutableCopy];
        picker[@"emoji_catalog"] = @[@{@"glyph":@"🔥",@"label":@"Fire"}];
        picker[@"reaction_keys"] = @[@{@"glyph":@"👍",@"label":@"Like",@"key":@"like"}];
        picker[@"recent_emojis"] = @[@"party_cat",@"🔥"];
        picker[@"custom_emoji_notice"] = @"Custom emoji unavailable for this account";
        picker[@"messages"] = @[message(42,@"Hello")];
        render(view,[picker copy]);
        NSButton *actions = find(view,NSButton.class,@"Message actions");
        [actions.menu.delegate menuNeedsUpdate:actions.menu];
        assert([[actions.menu itemWithTitle:@"Add reaction"].submenu itemWithTitle:picker[@"custom_emoji_notice"]]);
        NSMenu *menu = [view emojiMenuForMessage:nil];
        assert(![menu itemWithTitle:@"party_cat"] && [menu itemWithTitle:@"🔥"]);
        NSMenuItem *notice = [menu itemWithTitle:picker[@"custom_emoji_notice"]];
        assert(notice && !notice.enabled && !notice.action);
        NSMenuItem *fire = [menu itemWithTitle:@"🔥  Fire"];
        [NSApp sendAction:fire.action to:fire.target from:fire];
        assert([action isEqual:@"InsertShortcode"]);
        NSMenuItem *like = [[view emojiMenuForMessage:@42] itemWithTitle:@"👍  Like"];
        [NSApp sendAction:like.action to:like.target from:like];
        assert([action isEqual:@"React"] && target==42);
        picker[@"custom_emojis"] = @[@{@"display_name":@"party_cat"}];
        picker[@"custom_emoji_notice"] = @"";
        render(view,[picker copy]);
        actions = find(view,NSButton.class,@"Message actions");
        [actions.menu.delegate menuNeedsUpdate:actions.menu];
        NSMenu *updated = [actions.menu itemWithTitle:@"Add reaction"].submenu;
        NSMenuItem *cat = [updated itemWithTitle:@":party_cat:"];
        assert(cat && ![updated itemWithTitle:@"Custom emoji unavailable for this account"]);
        [NSApp sendAction:cat.action to:cat.target from:cat];
        assert([action isEqual:@"ReactCustom"] && target==42);
        puts("PASS restricted picker, standard emoji and reactions, restored custom emoji");
        render(view,model(6,@[]));
        assert(find(view,NSTextField.class,@"No messages yet"));
        NSMutableDictionary *loading = [model(6,@[]) mutableCopy];
        loading[@"room_loaded"] = @NO;
        render(view,loading);
        assert(find(view,NSTextField.class,@"Loading messages…"));
        NSMutableDictionary *localTime = [message(801,@"Local stamp") mutableCopy];
        localTime[@"time"] = @"";
        NSMutableDictionary *localReply = [message(802,@"Local reply") mutableCopy];
        localReply[@"time"] = @"";
        localTime[@"replies"] = @[localReply];
        NSString *expectedLocal = [NSDateFormatter localizedStringFromDate:[NSDate dateWithTimeIntervalSince1970:1798340400]
            dateStyle:NSDateFormatterNoStyle timeStyle:NSDateFormatterShortStyle];
        NSMutableDictionary *localModel = [model(10,@[localTime]) mutableCopy];
        localModel[@"open_thread_msg_id"] = @801;
        render(view,[localModel copy]);
        NSTableView *mainList = find(view,NSTableView.class,@"Messages") ?: find(view,NSTableView.class,nil);
        assert(find(mainList,NSTextField.class,expectedLocal));
        NSView *replyText = find(view,NSTextField.class,@"Local reply");
        NSView *replyCard = replyText.superview;
        assert(find(replyCard,NSTextField.class,expectedLocal));
        assert(replyCard.menu && [replyCard.menu itemWithTitle:@"Copy text"] && [replyCard.menu itemWithTitle:@"Quote reply"]);
        NSMenuItem *copyReply = [replyCard.menu itemWithTitle:@"Copy text"];
        [NSApp sendAction:copyReply.action to:copyReply.target from:copyReply];
        assert([action isEqual:@"CopyText"]);
        localModel[@"room_channel"] = @YES;
        render(view,[localModel copy]);
        NSView *chanReplyCard = [find(view,NSTextField.class,@"Local reply") superview];
        assert(chanReplyCard.menu && [chanReplyCard.menu itemWithTitle:@"Copy text"] && ![chanReplyCard.menu itemWithTitle:@"Quote reply"]);
        puts("PASS local timestamps for messages and replies and thread reply context menus");

        NSMutableDictionary *gifMsg = [message(810,@"Party time") mutableCopy];
        gifMsg[@"url"] = @"https://media2.giphy.com/media/abc/giphy.gif";
        gifMsg[@"attachments"] = @[@"GIF: Party"];
        render(view,model(11,@[gifMsg]));
        NSTableView *gifList = find(view,NSTableView.class,nil);
        NSView *gifCard = [find(gifList,NSTextField.class,@"Party time") superview];
        NSImageView *gifView = find(gifCard,NSImageView.class,nil);
        assert(gifView && NSContainsRect(gifCard.bounds,[gifView convertRect:gifView.bounds toView:gifCard]));
        assert(!find(gifCard,NSTextField.class,@"GIF: Party"));
        NSButton *openMedia = find(gifCard,NSButton.class,@"");
        assert(openMedia && [openMedia.accessibilityLabel isEqual:@"Open media"]);
        puts("PASS public GIF renders rounded image container without redundant attachment label");

        NSMutableArray<NSPasteboardItem *> *savedPB = [NSMutableArray array];
        for (NSPasteboardItem *item in NSPasteboard.generalPasteboard.pasteboardItems) {
            NSPasteboardItem *copy = [NSPasteboardItem new];
            for (NSPasteboardType type in item.types) {
                NSData *data = [item dataForType:type];
                if (data) [copy setData:data forType:type];
            }
            [savedPB addObject:copy];
        }
        render(view,model(12,@[message(820,@"Paste room")]));
        [view focusComposer];
        NSTextView *pasteEditor = (NSTextView *)window.firstResponder;
        assert([pasteEditor isKindOfClass:NSTextView.class]);
        NSImage *sampleImg = [[NSImage alloc] initWithSize:NSMakeSize(2,2)];
        [sampleImg lockFocus];
        [NSColor.redColor setFill];
        NSRectFill(NSMakeRect(0,0,2,2));
        [sampleImg unlockFocus];
        __block NSString *pastedPath = nil;
        TestConversation *pasteView = [[TestConversation alloc] initWithEmit:^(NSString *name, unsigned long long mid, NSString *value, NSString *extra) {
            action = name;
            target = mid;
            if ([name isEqual:@"AttachFile"]) pastedPath = value;
        }];
        window.contentView = pasteView;
        render(pasteView,model(12,@[message(820,@"Paste room")]));
        [pasteView focusComposer];
        pasteEditor = (NSTextView *)window.firstResponder;
        [NSPasteboard.generalPasteboard clearContents];
        [NSPasteboard.generalPasteboard writeObjects:@[sampleImg]];
        [pasteEditor paste:nil];
        assert([action isEqual:@"AttachFile"] && pastedPath.length);
        assert([NSFileManager.defaultManager fileExistsAtPath:pastedPath]);
        [NSFileManager.defaultManager removeItemAtPath:pastedPath error:nil];
        action = nil;
        [NSPasteboard.generalPasteboard clearContents];
        [NSPasteboard.generalPasteboard setString:@"Plain paste" forType:NSPasteboardTypeString];
        [pasteEditor paste:nil];
        assert([pasteEditor.string isEqual:@"Plain paste"]);
        [NSPasteboard.generalPasteboard clearContents];
        if (savedPB.count) [NSPasteboard.generalPasteboard writeObjects:savedPB];
        window.contentView = view;
        puts("PASS clipboard PNG paste emits AttachFile and plain text paste inserts text");

        render(view,@{@"rooms":@[],@"composer":@"",@"thread_composer":@"",@"edit_field":@""});
        assert(!find(view,NSTableView.class,nil));
        puts("PASS conversation scrolling, reuse, menu actions, thread, resize and empty states");
    }
}
