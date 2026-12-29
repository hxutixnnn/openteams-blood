#import "OTUI.h"
#include <assert.h>
#include <arpa/inet.h>
#include <netinet/in.h>
#include <pthread.h>
#include <sys/socket.h>
#include <unistd.h>

@interface OTConversation (ConversationTest)
- (BOOL)useGlass;
- (NSMenu *)emojiMenuForMessage:(NSNumber *)mid;
- (NSViewController *)emojiPopoverControllerForMessage:(NSNumber *)mid;
- (NSViewController *)emojiPopoverControllerForMessage:(NSNumber *)mid threadComposer:(BOOL)threadComposer;
- (BOOL)textView:(NSTextView *)textView doCommandBySelector:(SEL)commandSelector;
@end

@interface OTChatInput : NSTextView
- (BOOL)toggleMarkdownWrapper:(NSString *)delim;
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

static NSData *makeTestPNG(NSInteger w, NSInteger h) {
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc]
        initWithBitmapDataPlanes:NULL pixelsWide:w pixelsHigh:h bitsPerSample:8 samplesPerPixel:4
        hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
    NSGraphicsContext *ctx = [NSGraphicsContext graphicsContextWithBitmapImageRep:rep];
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext = ctx;
    [NSColor.systemBlueColor setFill];
    NSRectFill(NSMakeRect(0, 0, w, h));
    [NSGraphicsContext restoreGraphicsState];
    return [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
}

typedef struct {
    int listen_fd;
    volatile int stop;
    int authz_calls;
    int obj1_calls;
    int obj401_calls;
    int objfb_full_calls;
    int objfb_orig_calls;
    int objbad_calls;
    int objredir_calls;
    int avatar_ok_calls;
    int avatar_404_calls;
    const void *png_bytes;
    size_t png_len;
} OTMediaMockServer;

static void sendHTTP(int conn, int status, const char *ct, const char *extra_hdr, const void *body, size_t len) {
    char header[512];
    int hlen = snprintf(header, sizeof(header),
        "HTTP/1.1 %d OK\r\nContent-Type: %s\r\nContent-Length: %zu\r\n%sConnection: close\r\n\r\n",
        status, ct, len, extra_hdr ? extra_hdr : "");
    (void)write(conn, header, (size_t)hlen);
    if (body && len > 0) (void)write(conn, body, len);
}

static void *mediaMockLoop(void *arg) {
    OTMediaMockServer *srv = arg;
    while (!srv->stop) {
        fd_set fds;
        FD_ZERO(&fds);
        FD_SET(srv->listen_fd, &fds);
        struct timeval tv = {0, 40000};
        if (select(srv->listen_fd + 1, &fds, NULL, NULL, &tv) <= 0) continue;
        int conn = accept(srv->listen_fd, NULL, NULL);
        if (conn < 0) continue;
        char buf[4096];
        ssize_t n = read(conn, buf, sizeof(buf) - 1);
        if (n <= 0) { close(conn); continue; }
        buf[n] = '\0';
        if (strstr(buf, "POST /api/authsvc/v1.0/authz ")) {
            srv->authz_calls += 1;
            assert(strstr(buf, "Bearer dir-tok-1") != NULL || strstr(buf, "bearer dir-tok-1") != NULL);
            const char *resp = srv->authz_calls == 1
                ? "{\"tokens\":{\"skypeToken\":\"sk-1\",\"expiresIn\":3600}}"
                : "{\"tokens\":{\"skypeToken\":\"sk-2\",\"expiresIn\":3600}}";
            sendHTTP(conn, 200, "application/json", NULL, resp, strlen(resp));
        } else if (strstr(buf, "GET /v1/objects/obj1/views/imgpsh_fullsize ")) {
            srv->obj1_calls += 1;
            assert(strstr(buf, "skype_token sk-1") != NULL);
            sendHTTP(conn, 200, "image/png", NULL, srv->png_bytes, srv->png_len);
        } else if (strstr(buf, "GET /v1/objects/obj401/views/imgpsh_fullsize ")) {
            srv->obj401_calls += 1;
            if (strstr(buf, "skype_token sk-2") != NULL) {
                sendHTTP(conn, 200, "image/png", NULL, srv->png_bytes, srv->png_len);
            } else {
                sendHTTP(conn, 401, "text/plain", NULL, "", 0);
            }
        } else if (strstr(buf, "GET /v1/objects/objfb/views/imgpsh_fullsize ")) {
            srv->objfb_full_calls += 1;
            sendHTTP(conn, 400, "text/plain", NULL, "", 0);
        } else if (strstr(buf, "GET /v1/objects/objfb/views/imgo ")) {
            srv->objfb_orig_calls += 1;
            sendHTTP(conn, 200, "image/png", NULL, srv->png_bytes, srv->png_len);
        } else if (strstr(buf, "GET /v1/objects/objbad/views/imgpsh_fullsize ")) {
            srv->objbad_calls += 1;
            const char *bad = "not-an-image-bytes";
            sendHTTP(conn, 200, "application/octet-stream", NULL, bad, strlen(bad));
        } else if (strstr(buf, "GET /v1/objects/objredir/views/imgpsh_fullsize ")) {
            srv->objredir_calls += 1;
            sendHTTP(conn, 302, "text/plain", "Location: https://evil.example/a.png\r\n", "", 0);
        } else if (strstr(buf, "GET /v1.0/users/11111111-2222-3333-4444-555555555555/photos/96x96/$value ")) {
            srv->avatar_ok_calls += 1;
            assert(strstr(buf, "Bearer graph-tok-1") != NULL || strstr(buf, "bearer graph-tok-1") != NULL);
            sendHTTP(conn, 200, "image/png", NULL, srv->png_bytes, srv->png_len);
        } else if (strstr(buf, "GET /v1.0/users/aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee/photos/96x96/$value ")) {
            srv->avatar_404_calls += 1;
            sendHTTP(conn, 404, "text/plain", NULL, "", 0);
        } else {
            sendHTTP(conn, 404, "text/plain", NULL, "", 0);
        }
        close(conn);
    }
    return NULL;
}

static BOOL waitForMediaCondition(BOOL (^check)(void)) {
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:5.0];
    while (limit.timeIntervalSinceNow > 0) {
        if (check()) return YES;
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
    }
    return check();
}

static void checkMediaURLHelpersAndStore(void) {
    assert(OTSkypeMediaURL(@"https://as-prod.asyncgw.teams.microsoft.com/v1/objects/a/views/imgo"));
    assert(OTSkypeMediaURL(@"https://asyncgw.teams.microsoft.com/v1/objects/a/views/imgo"));
    assert(OTSkypeMediaURL(@"https://eu.asm.skype.com/v1/objects/im-1_2/views/imgo"));
    assert(!OTSkypeMediaURL(@"http://eu.asm.skype.com/v1/objects/a/views/imgo"));
    assert(!OTSkypeMediaURL(@"https://asyncgw.teams.microsoft.com.evil.example/v1/objects/a/views/imgo"));
    assert(!OTSkypeMediaURL(@"https://evil.example@eu.asm.skype.com/v1/objects/a/views/imgo"));
    assert(!OTSkypeMediaURL(@"https://eu.asm.skype.com/other/path"));
    assert(!OTSkypeMediaURL(@"https://eu.asm.skype.com:8443/v1/objects/a/views/imgo"));
    assert(OTPublicMediaURL(@"https://media2.giphy.com/media/abc/giphy.gif"));
    assert(OTPublicMediaURL(@"https://statics.teams.cdn.office.net/evergreen-assets/x.png"));
    assert(OTInlineMediaURL(@"https://eu.asm.skype.com/v1/objects/a/views/imgo"));
    assert(!OTInlineMediaURL(@"https://example.org/a.png"));
    assert([OTFullsizeImageURL(@"https://eu.asm.skype.com/v1/objects/x/views/imgo?q=1")
            isEqual:@"https://eu.asm.skype.com/v1/objects/x/views/imgpsh_fullsize?q=1"]);
    assert([OTFullsizeImageURL(@"https://eu.asm.skype.com/v1/objects/x/views/imgo_anim")
            isEqual:@"https://eu.asm.skype.com/v1/objects/x/views/imgpsh_fullsize_anim"]);
    NSString *sp = OTSharePointGraphImageURL(@"shot.PNG", @"https://contoso.sharepoint.com/sites/a/shot.PNG");
    assert(sp && [sp hasPrefix:@"https://graph.microsoft.com/v1.0/shares/u!"] && [sp hasSuffix:@"/driveItem/content"]);
    assert(!OTSharePointGraphImageURL(@"notes.txt", @"https://contoso.sharepoint.com/sites/a/notes.txt"));
    assert(!OTSharePointGraphImageURL(@"shot.png", @"https://evil.example/shot.png"));
    assert(!OTSharePointGraphImageURL(@"shot.png", @"https://contoso.sharepoint.com.evil.example/shot.png"));

    NSData *png = makeTestPNG(16, 12);
    OTMediaMockServer srv = {0};
    srv.listen_fd = socket(AF_INET, SOCK_STREAM, 0);
    assert(srv.listen_fd >= 0);
    struct sockaddr_in addr = {0};
    addr.sin_family = AF_INET;
    addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    assert(bind(srv.listen_fd, (struct sockaddr *)&addr, sizeof(addr)) == 0);
    assert(listen(srv.listen_fd, 16) == 0);
    socklen_t alen = sizeof(addr);
    assert(getsockname(srv.listen_fd, (struct sockaddr *)&addr, &alen) == 0);
    int port = ntohs(addr.sin_port);
    srv.png_bytes = png.bytes;
    srv.png_len = png.length;
    pthread_t tid;
    pthread_create(&tid, NULL, mediaMockLoop, &srv);

    [OTMediaStore.shared resetForTesting];
    [OTMediaStore.shared setTestEndpointBase:[NSString stringWithFormat:@"http://127.0.0.1:%d", port]];
    ot_app_set_media_auth("acct-1", "dir-tok-1", "", "");

    NSString *u1 = @"https://as-prod.asyncgw.teams.microsoft.com/v1/objects/obj1/views/imgo";
    NSString *u401 = @"https://as-prod.asyncgw.teams.microsoft.com/v1/objects/obj401/views/imgo";
    NSString *ufb = @"https://as-prod.asyncgw.teams.microsoft.com/v1/objects/objfb/views/imgo";
    NSString *ubad = @"https://as-prod.asyncgw.teams.microsoft.com/v1/objects/objbad/views/imgo";
    NSString *uredir = @"https://as-prod.asyncgw.teams.microsoft.com/v1/objects/objredir/views/imgo";

    [OTMediaStore.shared loadURL:u1 graphURL:nil forceRetry:NO];
    assert(waitForMediaCondition(^BOOL { return [OTMediaStore.shared cachedImageForURL:u1] != nil; }));
    assert([[OTMediaStore.shared cachedDataForURL:u1] isEqual:png]);

    [OTMediaStore.shared loadURL:u401 graphURL:nil forceRetry:NO];
    assert(waitForMediaCondition(^BOOL { return [OTMediaStore.shared cachedImageForURL:u401] != nil; }));
    assert(srv.authz_calls == 2 && srv.obj401_calls == 2);

    [OTMediaStore.shared loadURL:ufb graphURL:nil forceRetry:NO];
    assert(waitForMediaCondition(^BOOL { return [OTMediaStore.shared cachedImageForURL:ufb] != nil; }));
    assert(srv.objfb_full_calls == 1 && srv.objfb_orig_calls == 1);

    [OTMediaStore.shared loadURL:ubad graphURL:nil forceRetry:NO];
    assert(waitForMediaCondition(^BOOL { return [OTMediaStore.shared didFailURL:ubad]; }));
    assert(![OTMediaStore.shared cachedImageForURL:ubad]);

    [OTMediaStore.shared loadURL:uredir graphURL:nil forceRetry:NO];
    assert(waitForMediaCondition(^BOOL { return [OTMediaStore.shared didFailURL:uredir]; }));
    assert(![OTMediaStore.shared cachedImageForURL:uredir]);

    ot_app_set_media_auth("acct-2", "dir-tok-2", "", "");
    assert(![OTMediaStore.shared cachedImageForURL:u1]);
    [OTMediaStore.shared seedImage:[[NSImage alloc] initWithData:png] data:png forURL:u1];
    assert([OTMediaStore.shared cachedImageForURL:u1] != nil);
    ot_app_set_media_auth("", "", "", "");
    assert(![OTMediaStore.shared cachedImageForURL:u1]);

    NSString *okUUID = @"11111111-2222-3333-4444-555555555555";
    NSString *missUUID = @"aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee";
    NSString *okURL = OTAvatarPhotoURL([@"https://teams.cloud.microsoft/api/chatsvc/amer/v1/users/ME/contacts/8:orgid:" stringByAppendingString:okUUID.uppercaseString]);
    assert([okURL isEqual:@"https://graph.microsoft.com/v1.0/users/11111111-2222-3333-4444-555555555555/photos/96x96/$value"]);
    assert([OTAvatarPhotoURL([@"8:orgid:" stringByAppendingString:missUUID]) isEqual:@"https://graph.microsoft.com/v1.0/users/aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee/photos/96x96/$value"]);
    assert(!OTAvatarPhotoURL(@"transport-only"));
    assert(!OTAvatarPhotoURL(@"8:orgid:11111111-2222-3333-4444-555555555555-extra"));
    assert(!OTIsGraphAvatarURL(@"https://graph.microsoft.com/v1.0/users/bad/photos/96x96/$value"));

    ot_app_set_media_auth("acct-pfp", "dir-tok-1", "", "graph-tok-1");
    OTAvatar *av = [[OTAvatar alloc] initWithFrame:NSMakeRect(0, 0, 40, 40)];
    [av configure:@"Jordan Lee" initials:@"JL" channel:NO userID:nil];
    NSData *monoPixels = pixels(av);
    __block BOOL sawAvatarFlag = NO;
    id obs = [NSNotificationCenter.defaultCenter addObserverForName:OTMediaDidUpdateNotification
        object:OTMediaStore.shared queue:nil usingBlock:^(NSNotification *note) {
            if ([note.userInfo[@"avatar"] boolValue] && [note.userInfo[@"url"] isEqual:okURL]) sawAvatarFlag = YES;
        }];
    [av configure:@"Jordan Lee" initials:@"JL" channel:NO userID:okUUID];
    assert(waitForMediaCondition(^BOOL { return [OTMediaStore.shared cachedImageForURL:okURL] != nil && sawAvatarFlag; }));
    [NSNotificationCenter.defaultCenter removeObserver:obs];
    NSData *photoPixels = pixels(av);
    assert(![monoPixels isEqual:photoPixels]);
    assert(srv.avatar_ok_calls == 1);

    NSString *missURL = OTAvatarPhotoURL(missUUID);
    [OTMediaStore.shared loadAvatarURL:missURL];
    assert(waitForMediaCondition(^BOOL { return [OTMediaStore.shared didFailURL:missURL]; }));
    assert(![OTMediaStore.shared cachedImageForURL:missURL] && srv.avatar_404_calls == 1);

    ot_app_set_media_auth("acct-other", "", "", "");
    assert(![OTMediaStore.shared cachedImageForURL:okURL]);
    assert([pixels(av) isEqual:monoPixels]);

    [OTMediaStore.shared resetForTesting];
    srv.stop = 1;
    pthread_join(tid, NULL);
    close(srv.listen_fd);
    puts("PASS media URL validators, authz/refresh/fallback/bad/redirect loopback, Graph avatar loading, and account isolation");
}

static NSUInteger countImageViews(NSView *root) {
    NSUInteger total = 0;
    if ([root isKindOfClass:NSImageView.class]) total += 1;
    for (NSView *child in root.subviews) total += countImageViews(child);
    return total;
}

static NSWindow *findLightboxWindow(void) {
    for (NSWindow *w in NSApp.windows) {
        if ([w.title isEqual:@"Image Viewer"] && w.visible) return w;
    }
    return nil;
}

static void checkInlineMediaUI(OTConversation *view) {
    [OTMediaStore.shared resetForTesting];
    NSData *png = makeTestPNG(220, 140);
    NSImage *sample = [[NSImage alloc] initWithData:png];
    NSString *ams1 = @"https://as-prod.asyncgw.teams.microsoft.com/v1/objects/demo1/views/imgo";
    NSString *ams2 = @"https://eu.asm.skype.com/v1/objects/demo2/views/imgo";
    NSString *amsFail = @"https://eu.asm.skype.com/v1/objects/demofail/views/imgo";
    NSString *gifUrl = @"https://media2.giphy.com/media/abc/giphy.gif";
    [OTMediaStore.shared seedImage:sample data:png forURL:ams1];
    [OTMediaStore.shared seedImage:sample data:png forURL:ams2];
    [OTMediaStore.shared seedImage:sample data:png forURL:gifUrl];

    NSMutableDictionary *single = [message(901, @"[Attachment]") mutableCopy];
    single[@"url"] = ams1;
    single[@"image_urls"] = @[ams1];
    single[@"attachments"] = @[@"Image"];
    render(view, model(21, @[single]));
    NSTableView *list = find(view, NSTableView.class, nil);
    NSView *singleRow = [list viewAtColumn:0 row:1 makeIfNecessary:YES];
    assert(countImageViews(singleRow) == 1);
    assert(!find(singleRow, NSTextField.class, @"[Attachment]"));
    assert(!find(singleRow, NSTextField.class, @"Image"));
    assert(!find(singleRow, NSTextField.class, ams1));
    assert(!find(singleRow, NSButton.class, @"Preview"));
    NSButton *openAms = find(singleRow, NSButton.class, @"");
    assert(openAms && [openAms.accessibilityLabel isEqual:@"Open media"]);
    [openAms performClick:nil];
    NSWindow *lb = findLightboxWindow();
    assert(lb);
    assert(find(lb.contentView, NSButton.class, @"Copy Image"));
    assert(find(lb.contentView, NSButton.class, @"Save As…"));
    assert(!find(lb.contentView, NSButton.class, @"Open in Browser"));
    NSButton *zoomBtn = find(lb.contentView, NSButton.class, @"200%");
    NSImageView *lbImg = find(lb.contentView, NSImageView.class, nil);
    assert(zoomBtn && lbImg);
    NSSize beforeZoom = lbImg.frame.size;
    [zoomBtn performClick:nil];
    NSSize afterZoom = lbImg.frame.size;
    assert(afterZoom.width > beforeZoom.width && afterZoom.height > beforeZoom.height);

    NSMutableDictionary *pub = [message(902, @"GIF time") mutableCopy];
    pub[@"url"] = gifUrl;
    pub[@"image_urls"] = @[gifUrl];
    pub[@"attachments"] = @[@"GIF"];
    render(view, model(22, @[pub]));
    NSView *pubRow = [find(view, NSTableView.class, nil) viewAtColumn:0 row:1 makeIfNecessary:YES];
    NSButton *openGif = find(pubRow, NSButton.class, @"");
    assert(openGif && [openGif.accessibilityLabel isEqual:@"Open media"]);
    [openGif performClick:nil];
    lb = findLightboxWindow();
    assert(lb && find(lb.contentView, NSButton.class, @"Open in Browser"));
    render(view, @{@"rooms": @[], @"signed_out": @YES, @"composer": @"", @"thread_composer": @"", @"edit_field": @""});
    assert(!findLightboxWindow());

    NSMutableDictionary *multi = [message(903, @"Two shots") mutableCopy];
    multi[@"image_urls"] = @[ams1, ams2];
    multi[@"url"] = ams1;
    NSMutableDictionary *unloaded = [message(904, @"Missing shot") mutableCopy];
    unloaded[@"image_urls"] = @[amsFail];
    unloaded[@"url"] = amsFail;
    NSSize original = view.bounds.size;
    for (NSNumber *w in @[@360, @680, @930]) {
        [view.window setContentSize:NSMakeSize(w.doubleValue, 700)];
        render(view, model(23, @[multi, unloaded]));
        NSTableView *mlist = find(view, NSTableView.class, nil);
        NSView *multiCard = [find([mlist viewAtColumn:0 row:1 makeIfNecessary:YES], NSTextField.class, @"Two shots") superview];
        assert(countImageViews(multiCard) == 2);
        for (NSView *child in multiCard.subviews) assert(NSContainsRect(multiCard.bounds, child.frame));
        NSView *failCard = [find([mlist viewAtColumn:0 row:2 makeIfNecessary:YES], NSTextField.class, @"Missing shot") superview];
        assert(find(failCard, NSButton.class, @"Retry"));
        for (NSView *child in failCard.subviews) assert(NSContainsRect(failCard.bounds, child.frame));
    }
    [view.window setContentSize:original];

    NSMutableDictionary *reply = [message(906, @"Shot in reply") mutableCopy];
    reply[@"image_urls"] = @[ams1];
    reply[@"url"] = ams1;
    NSMutableDictionary *root = [message(905, @"Check replies") mutableCopy];
    root[@"replies"] = @[reply];
    NSMutableDictionary *thState = [model(24, @[root]) mutableCopy];
    thState[@"open_thread_msg_id"] = @905;
    render(view, thState);
    assert(find(view, NSTextField.class, @"Shot in reply"));
    NSView *replyCard = [find(view, NSTextField.class, @"Shot in reply") superview];
    assert(countImageViews(replyCard) == 1);
    [OTMediaStore.shared resetForTesting];
    puts("PASS inline AMS images, multi-image grid, thread reply media, Retry placeholder, and lightbox");
}

static void checkRichFormattingAndLinks(NSWindow *window, TestConversation *restoreView) {
    __block NSString *emittedName = nil;
    __block NSString *emittedValue = nil;
    TestConversation *view = [[TestConversation alloc] initWithEmit:^(NSString *name, unsigned long long mid, NSString *value, NSString *extra) {
        (void)mid;
        (void)extra;
        emittedName = name;
        emittedValue = value;
    }];
    window.contentView = view;
    NSString *code = @"fn hi() {\n    let x = 1\n}";
    NSString *fenced = [NSString stringWithFormat:@"Check this:\n```swift\n%@\n```\nLooks good.", code];
    NSSize original = view.bounds.size;
    for (NSNumber *w in @[@360, @680, @930]) {
        [window setContentSize:NSMakeSize(w.doubleValue, 700)];
        render(view, model(31, @[message(910, fenced)]));
        NSTableView *list = find(view, NSTableView.class, nil);
        NSView *row = [list viewAtColumn:0 row:1 makeIfNecessary:YES];
        NSButton *copyBtn = find(row, NSButton.class, @"Copy");
        assert(copyBtn && find(row, NSTextField.class, @"Swift"));
        NSView *codeCard = copyBtn.superview;
        assert(NSContainsRect(codeCard.superview.bounds, codeCard.frame));
        emittedName = emittedValue = nil;
        [copyBtn performClick:nil];
        assert([emittedName isEqual:@"CopyText"] && [emittedValue isEqual:code]);
    }
    [window setContentSize:original];

    NSString *md = @"Make **bold**, *italic*, `swift build`, ~~strike~~, keep 2 * 3 * 4";
    render(view, model(32, @[message(911, md)]));
    NSView *mdRow = [find(view, NSTableView.class, nil) viewAtColumn:0 row:1 makeIfNecessary:YES];
    NSTextField *mdField = find(mdRow, NSTextField.class, @"Make bold, italic, swift build, strike, keep 2 * 3 * 4");
    assert(mdField);
    NSAttributedString *attr = mdField.attributedStringValue;
    NSRange rBold = [attr.string rangeOfString:@"bold"];
    NSRange rItalic = [attr.string rangeOfString:@"italic"];
    NSRange rCode = [attr.string rangeOfString:@"swift build"];
    NSRange rStrike = [attr.string rangeOfString:@"strike"];
    NSFont *fBold = [attr attribute:NSFontAttributeName atIndex:rBold.location effectiveRange:NULL];
    NSFont *fItalic = [attr attribute:NSFontAttributeName atIndex:rItalic.location effectiveRange:NULL];
    NSFont *fCode = [attr attribute:NSFontAttributeName atIndex:rCode.location effectiveRange:NULL];
    NSNumber *strike = [attr attribute:NSStrikethroughStyleAttributeName atIndex:rStrike.location effectiveRange:NULL];
    assert([NSFontManager.sharedFontManager traitsOfFont:fBold] & NSBoldFontMask);
    assert([NSFontManager.sharedFontManager traitsOfFont:fItalic] & NSItalicFontMask);
    assert(fCode.isFixedPitch);
    assert(strike.integerValue == NSUnderlineStyleSingle);

    render(view, model(33, @[message(912, @"> Quoted passage\nFollow-up line")]));
    NSView *qRow = [find(view, NSTableView.class, nil) viewAtColumn:0 row:1 makeIfNecessary:YES];
    NSTextField *qText = find(qRow, NSTextField.class, @"Quoted passage");
    NSTextField *afterText = find(qRow, NSTextField.class, @"Follow-up line");
    assert(qText && afterText && NSMaxY([qText convertRect:qText.bounds toView:qRow]) < NSMinY([afterText convertRect:afterText.bounds toView:qRow]) + 20);

    NSString *linksText = @"One https://example.org/first two https://example.org/second end";
    render(view, model(34, @[message(913, linksText)]));
    NSView *linkRow = [find(view, NSTableView.class, nil) viewAtColumn:0 row:1 makeIfNecessary:YES];
    NSTextField *linkField = find(linkRow, NSTextField.class, linksText);
    assert(linkField && [linkField isKindOfClass:NSClassFromString(@"OTParagraph")]);
    NSAttributedString *linkAttr = linkField.attributedStringValue;
    NSRange secondRange = [linkAttr.string rangeOfString:@"https://example.org/second"];
    assert([[linkAttr attribute:@"OTInlineLinkURL" atIndex:secondRange.location effectiveRange:NULL] isEqual:@"https://example.org/second"]);
    NSRect textRect = [linkField.cell titleRectForBounds:linkField.bounds];
    NSTextStorage *storage = [[NSTextStorage alloc] initWithAttributedString:linkAttr];
    NSLayoutManager *lm = [NSLayoutManager new];
    NSTextContainer *tc = [[NSTextContainer alloc] initWithContainerSize:NSMakeSize(MAX(1, NSWidth(textRect)), CGFLOAT_MAX)];
    tc.lineFragmentPadding = 2.0;
    [lm addTextContainer:tc];
    [storage addLayoutManager:lm];
    [lm ensureLayoutForTextContainer:tc];
    NSRange gr = [lm glyphRangeForCharacterRange:secondRange actualCharacterRange:NULL];
    NSRect secondRect = [lm boundingRectForGlyphRange:gr inTextContainer:tc];
    NSPoint localPt = NSMakePoint(NSMinX(textRect) + NSMidX(secondRect), NSMinY(textRect) + NSMidY(secondRect));
    NSPoint winPt = [linkField convertPoint:localPt toView:nil];
    NSEvent *click = [NSEvent mouseEventWithType:NSEventTypeLeftMouseDown location:winPt modifierFlags:0 timestamp:0
                                    windowNumber:window.windowNumber context:nil eventNumber:1 clickCount:1 pressure:1];
    emittedName = emittedValue = nil;
    [linkField mouseDown:click];
    assert([emittedName isEqual:@"OpenMsgUrl"] && [emittedValue isEqual:@"https://example.org/second"]);

    NSMutableDictionary *chanMsg = [message(914, @"Body copy for channel post") mutableCopy];
    chanMsg[@"subject"] = @"Release v2.4 Headline";
    NSMutableDictionary *chanState = [model(35, @[chanMsg]) mutableCopy];
    chanState[@"room_channel"] = @YES;
    for (NSNumber *w in @[@360, @680, @930]) {
        [window setContentSize:NSMakeSize(w.doubleValue, 700)];
        render(view, chanState);
        NSView *cRow = [find(view, NSTableView.class, nil) viewAtColumn:0 row:1 makeIfNecessary:YES];
        NSTextField *subjField = find(cRow, NSTextField.class, @"Release v2.4 Headline");
        NSTextField *bodyField = find(cRow, NSTextField.class, @"Body copy for channel post");
        assert(subjField && bodyField);
        assert(NSMaxY([subjField convertRect:subjField.bounds toView:cRow]) <= NSMinY([bodyField convertRect:bodyField.bounds toView:cRow]) + 2);
        assert(NSContainsRect(cRow.bounds, [subjField convertRect:subjField.bounds toView:cRow]));
    }
    [window setContentSize:original];
    window.contentView = restoreView;
    puts("PASS fenced code Copy, inline markdown, quote blocks, clickable inline URLs, and channel subject");
}

static void checkPass6ConversationUX(NSWindow *window, TestConversation *restoreView) {
    __block NSString *emittedName = nil;
    __block unsigned long long emittedID = 0;
    __block NSString *emittedValue = nil;
    TestConversation *view = [[TestConversation alloc] initWithEmit:^(NSString *name, unsigned long long mid, NSString *value, NSString *extra) {
        (void)extra;
        emittedName = name;
        emittedID = mid;
        emittedValue = value;
    }];
    window.contentView = view;
    [window setContentSize:NSMakeSize(900, 700)];

    NSMutableDictionary *m1 = [message(920, @"Earlier read") mutableCopy];
    NSMutableDictionary *m2 = [message(921, @"First unread") mutableCopy];
    NSMutableDictionary *m3 = [message(922, @"Second unread") mutableCopy];
    NSMutableDictionary *m4 = [message(923, @"Third unread") mutableCopy];
    NSMutableDictionary *unreadModel = [model(41, @[m1, m2, m3, m4]) mutableCopy];
    unreadModel[@"room_unread_divider"] = @921;
    unreadModel[@"room_unread_count"] = @3;
    unreadModel[@"reaction_keys"] = @[
        @{@"key": @"like", @"glyph": @"👍", @"label": @"Like"},
        @{@"key": @"heart", @"glyph": @"❤️", @"label": @"Heart"},
        @{@"key": @"laugh", @"glyph": @"😄", @"label": @"Laugh"},
        @{@"key": @"surprised", @"glyph": @"😮", @"label": @"Wow"}
    ];
    unreadModel[@"emoji_catalog"] = @[
        @{@"code": @"fire", @"glyph": @"🔥", @"label": @"Fire"},
        @{@"code": @"rocket", @"glyph": @"🚀", @"label": @"Rocket"}
    ];
    unreadModel[@"recent_emojis"] = @[@"🔥", @"party_cat"];
    unreadModel[@"custom_emojis"] = @[@{@"display_name": @"party_cat"}];
    unreadModel[@"room_members"] = @[@"Casey Park", @"Alex Garcia"];
    unreadModel[@"mention_names"] = @[@"Jordan Lee"];
    unreadModel[@"account_label"] = @"Alex Garcia";
    render(view, [unreadModel copy]);
    NSTableView *list = find(view, NSTableView.class, nil);
    assert(find(list, NSTextField.class, @"3 new messages"));
    NSRect unreadRowRect = [list rectOfRow:2];
    NSRect firstUnreadRect = [list rectOfRow:3];
    assert(NSMaxY(unreadRowRect) <= NSMinY(firstUnreadRect) + 1);

    unreadModel[@"room_unread_divider"] = @0;
    unreadModel[@"room_unread_count"] = @0;
    render(view, [unreadModel copy]);
    assert(!find(list, NSTextField.class, @"3 new messages"));

    NSView *rowView = [list viewAtColumn:0 row:1 makeIfNecessary:YES];
    NSView *card = [find(rowView, NSTextField.class, @"Earlier read") superview];
    NSEvent *enter = [NSEvent enterExitEventWithType:NSEventTypeMouseEntered location:NSZeroPoint modifierFlags:0
        timestamp:0 windowNumber:window.windowNumber context:nil eventNumber:1 trackingNumber:0 userData:NULL];
    [rowView mouseEntered:enter];
    NSButton *heartBtn = find(rowView, NSButton.class, @"❤️");
    assert(heartBtn && [heartBtn.accessibilityLabel isEqual:@"React with Heart"]);
    assert(NSContainsRect(rowView.bounds, heartBtn.frame) && !NSIntersectsRect(card.frame, heartBtn.frame));
    emittedName = emittedValue = nil;
    emittedID = 0;
    [heartBtn performClick:nil];
    assert([emittedName isEqual:@"React"] && emittedID == 920 && [emittedValue isEqual:@"heart"]);

    [window setContentSize:NSMakeSize(390, 640)];
    render(view, [unreadModel copy]);
    NSView *narrowRow = [find(view, NSTableView.class, nil) viewAtColumn:0 row:1 makeIfNecessary:YES];
    NSView *narrowCard = [find(narrowRow, NSTextField.class, @"Earlier read") superview];
    NSButton *narrowMore = find(narrowRow, NSButton.class, @"Message actions");
    assert(narrowMore && NSContainsRect(narrowRow.bounds, narrowMore.frame) && !NSIntersectsRect(narrowCard.frame, narrowMore.frame));
    [window setContentSize:NSMakeSize(900, 700)];

    NSViewController *popVC = [view emojiPopoverControllerForMessage:nil];
    NSView *popRoot = popVC.view;
    assert(popRoot);
    NSSearchField *emojiSearch = find(popRoot, NSSearchField.class, nil);
    assert(emojiSearch && find(popRoot, NSTextField.class, @"Recent") && find(popRoot, NSTextField.class, @"Custom"));
    NSButton *rocketBtn = nil;
    NSButton *customBtn = nil;
    NSMutableArray<NSView *> *q = [NSMutableArray arrayWithObject:popRoot];
    while (q.count) {
        NSView *v = q.firstObject;
        [q removeObjectAtIndex:0];
        if ([v isKindOfClass:NSButton.class]) {
            if ([v.accessibilityLabel containsString:@"Rocket"]) rocketBtn = (NSButton *)v;
            if ([v.accessibilityLabel isEqual:@":party_cat:"]) customBtn = (NSButton *)v;
        }
        [q addObjectsFromArray:v.subviews];
    }
    assert(rocketBtn && customBtn);
    emittedName = emittedValue = nil;
    [rocketBtn performClick:nil];
    assert([emittedName isEqual:@"InsertShortcode"] && [emittedValue isEqual:@"🚀"]);
    emittedName = emittedValue = nil;
    [customBtn performClick:nil];
    assert([emittedName isEqual:@"InsertCustomEmoji"] && [emittedValue isEqual:@"party_cat"]);
    emojiSearch.stringValue = @"rock";
    [NSNotificationCenter.defaultCenter postNotificationName:NSControlTextDidChangeNotification object:emojiSearch];
    BOOL sawFire = NO, sawRocket = NO;
    q = [NSMutableArray arrayWithObject:popRoot];
    while (q.count) {
        NSView *v = q.firstObject;
        [q removeObjectAtIndex:0];
        if ([v isKindOfClass:NSButton.class]) {
            if ([v.accessibilityLabel containsString:@"Fire"]) sawFire = YES;
            if ([v.accessibilityLabel containsString:@"Rocket"]) sawRocket = YES;
        }
        [q addObjectsFromArray:v.subviews];
    }
    assert(!sawFire && sawRocket);

    unreadModel[@"composer"] = @"hello";
    render(view, [unreadModel copy]);
    [view focusComposer];
    OTChatInput *editor = (OTChatInput *)window.firstResponder;
    editor.selectedRange = NSMakeRange(0, 5);
    assert([editor toggleMarkdownWrapper:@"**"] && [editor.string isEqual:@"**hello**"]);
    assert([editor toggleMarkdownWrapper:@"**"] && [editor.string isEqual:@"hello"]);
    editor.selectedRange = NSMakeRange(0, 5);
    assert([editor toggleMarkdownWrapper:@"`"] && [editor.string isEqual:@"`hello`"]);
    editor.selectedRange = NSMakeRange(0, 7);
    assert([editor toggleMarkdownWrapper:@"`"] && [editor.string isEqual:@"hello"]);

    unreadModel[@"composer"] = @"@Ca";
    render(view, [unreadModel copy]);
    [view focusComposer];
    editor = (OTChatInput *)window.firstResponder;
    NSButton *caseyChip = find(view, NSButton.class, @"@Casey Park");
    assert(caseyChip && caseyChip.isAccessibilitySelected);
    emittedName = emittedValue = nil;
    assert([view textView:editor doCommandBySelector:@selector(insertTab:)]);
    assert([emittedName isEqual:@"InsertMention"] && [emittedValue isEqual:@"Casey Park"]);

    unreadModel[@"composer"] = @"@a";
    render(view, [unreadModel copy]);
    [view focusComposer];
    editor = (OTChatInput *)window.firstResponder;
    assert(find(view, NSButton.class, @"@Casey Park") && !find(view, NSButton.class, @"@Alex Garcia"));
    assert([view textView:editor doCommandBySelector:@selector(cancelOperation:)]);
    [view layoutSubtreeIfNeeded];
    assert(!find(view, NSButton.class, @"@Casey Park"));

    NSMutableDictionary *ownMsg = [message(930, @"My last sent message") mutableCopy];
    ownMsg[@"from_me"] = @YES;
    ownMsg[@"delivery_state"] = @0;
    unreadModel[@"messages"] = @[m1, ownMsg];
    unreadModel[@"composer"] = @"";
    unreadModel[@"room_channel"] = @NO;
    render(view, [unreadModel copy]);
    [view focusComposer];
    editor = (OTChatInput *)window.firstResponder;
    emittedName = emittedValue = nil;
    emittedID = 0;
    assert([view textView:editor doCommandBySelector:@selector(moveUp:)]);
    assert([emittedName isEqual:@"StartEdit"] && emittedID == 930);

    unreadModel[@"room_channel"] = @YES;
    render(view, [unreadModel copy]);
    [view focusComposer];
    editor = (OTChatInput *)window.firstResponder;
    emittedName = nil;
    assert(![view textView:editor doCommandBySelector:@selector(moveUp:)]);
    assert(!emittedName);

    window.contentView = restoreView;
    puts("PASS unread divider, quick-reaction hover bar, emoji popover, composer shortcuts, mention nav, and up-arrow edit");
}

static void checkPass7ConversationCraft(NSWindow *window, NSView *restoreView) {
    __block NSString *emittedName = nil;
    __block NSString *emittedValue = nil;
    TestConversation *view = [[TestConversation alloc] initWithEmit:^(NSString *name, unsigned long long mid, NSString *value, NSString *extra) {
        emittedName = name;
        emittedValue = value;
    }];
    window.contentView = view;
    [window setContentSize:NSMakeSize(960, 720)];

    NSString *swiftBody = [NSString stringWithFormat:
        @"```swift\n%c%c Parse message\nfunc greet(user: UserProfile) -> String {\n    let count = 42\n    return \"hi\"\n}\n```",
        '/', '/'];
    NSString *jsonBody = @"```json\n{\"status\": \"ok\", \"retries\": 3, \"live\": true}\n```";
    NSMutableDictionary *mSwift = [message(940, swiftBody) mutableCopy];
    mSwift[@"reactions"] = @[@{@"key": @"like", @"count": @2, @"by_me": @YES}];
    mSwift[@"replies"] = @[@{@"id": @941, @"sender": @"Jordan", @"body": @"Nice"}];
    NSMutableDictionary *mJson = [message(942, jsonBody) mutableCopy];
    NSMutableDictionary *st = [model(41, @[mSwift, mJson]) mutableCopy];
    st[@"room_unread_count"] = @4;
    st[@"reaction_keys"] = @[
        @{@"key": @"like", @"glyph": @"👍", @"label": @"Like"},
        @{@"key": @"heart", @"glyph": @"❤️", @"label": @"Heart"},
        @{@"key": @"laugh", @"glyph": @"😄", @"label": @"Laugh"},
        @{@"key": @"surprised", @"glyph": @"😮", @"label": @"Wow"}
    ];
    st[@"custom_emojis"] = @[@{@"display_name": @"ship_it"}];
    render(view, [st copy]);

    NSTableView *list = find(view, NSTableView.class, nil);
    NSView *swiftRow = [list viewAtColumn:0 row:1 makeIfNecessary:YES];
    NSView *jsonRow = [list viewAtColumn:0 row:2 makeIfNecessary:YES];
    NSTextField *swiftField = nil;
    for (NSView *card in swiftRow.subviews) {
        for (NSView *sub in card.subviews) {
            if ([sub isKindOfClass:NSClassFromString(@"OTChatSurface")]) {
                for (NSView *leaf in sub.subviews) {
                    if ([leaf isKindOfClass:NSTextField.class] && [((NSTextField *)leaf).stringValue containsString:@"func greet"]) {
                        swiftField = (NSTextField *)leaf;
                    }
                }
            }
        }
    }
    assert(swiftField);
    NSAttributedString *sa = swiftField.attributedStringValue;
    NSColor *cComment = [sa attribute:NSForegroundColorAttributeName atIndex:0 effectiveRange:NULL];
    NSColor *cKeyword = [sa attribute:NSForegroundColorAttributeName atIndex:[sa.string rangeOfString:@"func"].location effectiveRange:NULL];
    NSColor *cType = [sa attribute:NSForegroundColorAttributeName atIndex:[sa.string rangeOfString:@"UserProfile"].location effectiveRange:NULL];
    NSColor *cNumber = [sa attribute:NSForegroundColorAttributeName atIndex:[sa.string rangeOfString:@"42"].location effectiveRange:NULL];
    NSColor *cString = [sa attribute:NSForegroundColorAttributeName atIndex:[sa.string rangeOfString:@"\"hi\""].location effectiveRange:NULL];
    assert(cComment && cKeyword && cType && cNumber && cString);
    assert(![cComment isEqual:cKeyword] && ![cKeyword isEqual:cString] && ![cType isEqual:cNumber]);

    NSTextField *jsonField = nil;
    for (NSView *card in jsonRow.subviews) {
        for (NSView *sub in card.subviews) {
            if ([sub isKindOfClass:NSClassFromString(@"OTChatSurface")]) {
                for (NSView *leaf in sub.subviews) {
                    if ([leaf isKindOfClass:NSTextField.class] && [((NSTextField *)leaf).stringValue containsString:@"\"status\""]) {
                        jsonField = (NSTextField *)leaf;
                    }
                }
            }
        }
    }
    assert(jsonField);
    NSAttributedString *ja = jsonField.attributedStringValue;
    NSColor *jKey = [ja attribute:NSForegroundColorAttributeName atIndex:[ja.string rangeOfString:@"\"status\""].location effectiveRange:NULL];
    NSColor *jVal = [ja attribute:NSForegroundColorAttributeName atIndex:[ja.string rangeOfString:@"\"ok\""].location effectiveRange:NULL];
    assert(jKey && jVal && ![jKey isEqual:jVal]);

    NSButton *copyBtn = find(swiftRow, NSButton.class, @"Copy");
    assert(copyBtn);
    emittedName = emittedValue = nil;
    [copyBtn performClick:nil];
    assert([emittedName isEqual:@"CopyText"] && [emittedValue containsString:@"func greet"]);
    assert([copyBtn.title isEqual:@"Copied"]);

    NSButton *addReactBtn = find(swiftRow, NSButton.class, @"Add reaction");
    assert(addReactBtn && [addReactBtn.superview isKindOfClass:NSClassFromString(@"OTChatSurface")]);

    NSEvent *enter = [NSEvent enterExitEventWithType:NSEventTypeMouseEntered location:NSZeroPoint modifierFlags:0
        timestamp:0 windowNumber:window.windowNumber context:nil eventNumber:1 trackingNumber:0 userData:NULL];
    [swiftRow mouseEntered:enter];
    NSButton *moreReactBtn = find(swiftRow, NSButton.class, @"More reactions");
    NSView *card = [find(swiftRow, NSTextField.class, @"Avery") superview];
    assert(moreReactBtn && card && NSContainsRect(swiftRow.bounds, moreReactBtn.frame) && !NSIntersectsRect(card.frame, moreReactBtn.frame));

    NSViewController *msgPop = [view emojiPopoverControllerForMessage:@940];
    assert(msgPop.view && msgPop.preferredContentSize.height < 356);
    BOOL foundActiveLike = NO;
    NSMutableArray<NSView *> *q = [NSMutableArray arrayWithObject:msgPop.view];
    while (q.count) {
        NSView *v = q.firstObject;
        [q removeObjectAtIndex:0];
        if ([v isKindOfClass:NSButton.class] && [v.accessibilityLabel isEqual:@"React with Like"]) {
            foundActiveLike = ((NSButton *)v).isAccessibilitySelected;
        }
        [q addObjectsFromArray:v.subviews];
    }
    assert(foundActiveLike);

    [view showFind];
    NSSearchField *findField = find(view, NSSearchField.class, nil);
    assert(findField && [findField isKindOfClass:NSClassFromString(@"OTCleanSearchField")]);
    findField.stringValue = @"greet";
    [NSNotificationCenter.defaultCenter postNotificationName:NSControlTextDidChangeNotification object:findField];
    [view layoutSubtreeIfNeeded];
    NSView *hlRow = [(NSTableView *)find(view, NSTableView.class, nil) viewAtColumn:0 row:1 makeIfNecessary:YES];
    NSTextField *hlSwift = nil;
    for (NSView *c in hlRow.subviews) {
        for (NSView *sub in c.subviews) {
            if ([sub isKindOfClass:NSClassFromString(@"OTChatSurface")]) {
                for (NSView *leaf in sub.subviews) {
                    if ([leaf isKindOfClass:NSTextField.class] && [((NSTextField *)leaf).stringValue containsString:@"func greet"]) {
                        hlSwift = (NSTextField *)leaf;
                    }
                }
            }
        }
    }
    assert(hlSwift && [hlSwift.attributedStringValue attribute:NSBackgroundColorAttributeName atIndex:[hlSwift.stringValue rangeOfString:@"greet"].location effectiveRange:NULL]);
    [view closeFind];

    NSButton *latestBtn = nil;
    for (NSView *sub in view.subviews) {
        if ([sub isKindOfClass:NSClassFromString(@"OTLatestButton")]) latestBtn = (NSButton *)sub;
    }
    assert(latestBtn && NSWidth(latestBtn.frame) >= 80 && [latestBtn.accessibilityLabel containsString:@"4 new messages"]);
    st[@"room_unread_count"] = @0;
    render(view, [st copy]);
    assert(NSWidth(latestBtn.frame) == 32 && NSHeight(latestBtn.frame) == 32);

    window.contentView = restoreView;
    puts("PASS syntax-highlighted code cards, Copied feedback, More reactions popover, footer +, OTCleanSearchField find, and unread jump pill");
}

static id findViewA11y(NSView *root, Class cls, NSString *label) {
    if (root.hidden) return nil;
    if ([root isKindOfClass:cls] && [root.accessibilityLabel isEqual:label]) return root;
    for (NSView *child in root.subviews) {
        id result = findViewA11y(child, cls, label);
        if (result) return result;
    }
    return nil;
}

static NSButton *findByA11y(NSView *root, NSString *label) {
    return findViewA11y(root, NSButton.class, label);
}

static void checkPass8CraftAndParity(NSWindow *window, NSView *restoreView) {
    __block NSString *emittedName = nil;
    __block NSString *emittedValue = nil;
    TestConversation *view = [[TestConversation alloc] initWithEmit:^(NSString *name, unsigned long long mid, NSString *value, NSString *extra) {
        emittedName = name;
        emittedValue = value;
    }];
    window.contentView = view;
    [window setContentSize:NSMakeSize(1020, 720)];

    NSMutableDictionary *mFooter = [message(950, @"Footer alignment check") mutableCopy];
    mFooter[@"reactions"] = @[@{@"key": @"like", @"count": @2, @"by_me": @YES}, @{@"key": @"heart", @"count": @1, @"by_me": @NO}];
    mFooter[@"replies"] = @[@{@"id": @951, @"sender": @"Jordan", @"initials": @"JL", @"body": @"Agreed"}];
    mFooter[@"time"] = @"11:40";

    NSString *longLine = @"const timelineResult = await fetchConversationTimelineWithCursor(roomId, cursorToken, maxPageSizeLimit, includeReactionsAndReplies);";
    NSString *longCodeBody = [NSString stringWithFormat:@"```ts\n%@\nconst ok = true;\n```", longLine];
    NSMutableDictionary *mCode = [message(952, longCodeBody) mutableCopy];

    NSMutableDictionary *mMultiFind = [message(953, @"First parse check and second parse check") mutableCopy];
    NSMutableDictionary *mSingleFind = [message(954, @"Third parse check") mutableCopy];

    NSMutableDictionary *st = [model(42, @[mFooter, mCode, mMultiFind, mSingleFind]) mutableCopy];
    st[@"room_members"] = @[@"Casey Park", @"Jordan Lee"];
    st[@"emoji_catalog"] = @[@{@"code": @"rocket", @"glyph": @"🚀", @"label": @"Rocket"}];
    st[@"reaction_keys"] = @[
        @{@"key": @"like", @"glyph": @"👍", @"label": @"Like"},
        @{@"key": @"heart", @"glyph": @"❤️", @"label": @"Heart"}
    ];
    render(view, [st copy]);

    NSTableView *list = find(view, NSTableView.class, nil);
    NSView *footerRow = [list viewAtColumn:0 row:1 makeIfNecessary:YES];
    NSButton *likeChip = find(footerRow, NSButton.class, @"👍  2");
    NSButton *replyBtn = find(footerRow, NSButton.class, @"1 reply");
    NSTextField *timeLbl = find(footerRow, NSTextField.class, @"11:40");
    assert(likeChip && replyBtn && timeLbl);
    NSRect likeInRow = [likeChip convertRect:likeChip.bounds toView:footerRow];
    NSRect replyInRow = [replyBtn convertRect:replyBtn.bounds toView:footerRow];
    NSRect timeInRow = [timeLbl convertRect:timeLbl.bounds toView:footerRow];
    assert(NSMinY(replyInRow) >= NSMaxY(likeInRow) - 2);
    assert(fabs(NSMidY(timeInRow) - NSMidY(replyInRow)) <= 4.0);
    assert(NSMaxX(replyInRow) < NSMinX(timeInRow));

    [window setContentSize:NSMakeSize(390, 720)];
    render(view, [st copy]);
    NSTableView *narrowList = find(view, NSTableView.class, nil);
    NSMutableDictionary *narrowMsg = [message(955, @"Many reactions") mutableCopy];
    narrowMsg[@"reactions"] = @[
        @{@"key": @"like", @"count": @12, @"by_me": @YES},
        @{@"key": @"heart", @"count": @8, @"by_me": @NO}
    ];
    narrowMsg[@"time"] = @"11:41";
    NSMutableDictionary *narrowSt = [st mutableCopy];
    narrowSt[@"messages"] = @[narrowMsg];
    render(view, [narrowSt copy]);
    NSView *narrowRow = [narrowList viewAtColumn:0 row:1 makeIfNecessary:YES];
    NSButton *narrowLike = find(narrowRow, NSButton.class, @"👍  12");
    NSTextField *narrowTime = find(narrowRow, NSTextField.class, @"11:41");
    assert(narrowLike && narrowTime);
    NSRect nlR = [narrowLike convertRect:narrowLike.bounds toView:narrowRow];
    NSRect ntR = [narrowTime convertRect:narrowTime.bounds toView:narrowRow];
    assert(!NSIntersectsRect(nlR, ntR));

    [window setContentSize:NSMakeSize(1020, 720)];
    render(view, [st copy]);
    list = find(view, NSTableView.class, nil);
    NSView *codeRow = [list viewAtColumn:0 row:2 makeIfNecessary:YES];
    Class codeScrollCls = NSClassFromString(@"OTCodeScrollView");
    assert(codeScrollCls);
    NSScrollView *codeScroll = nil;
    NSMutableArray<NSView *> *q = [NSMutableArray arrayWithObject:codeRow];
    while (q.count) {
        NSView *v = q.firstObject;
        [q removeObjectAtIndex:0];
        if ([v isKindOfClass:codeScrollCls]) { codeScroll = (NSScrollView *)v; break; }
        [q addObjectsFromArray:v.subviews];
    }
    assert(codeScroll && NSWidth(codeScroll.documentView.frame) > NSWidth(codeScroll.contentView.bounds));
    assert(find(codeScroll.documentView, NSTextField.class, nil) && [((NSTextField *)find(codeScroll.documentView, NSTextField.class, nil)).stringValue containsString:longLine]);
    NSButton *copyCodeBtn = find(codeRow, NSButton.class, @"Copy");
    assert(copyCodeBtn);
    emittedName = emittedValue = nil;
    [copyCodeBtn performClick:nil];
    assert([emittedName isEqual:@"CopyText"] && [emittedValue containsString:longLine]);

    [view showFind];
    NSSearchField *findField = find(view, NSSearchField.class, nil);
    findField.stringValue = @"parse";
    [NSNotificationCenter.defaultCenter postNotificationName:NSControlTextDidChangeNotification object:findField];
    [view layoutSubtreeIfNeeded];
    assert(find(view, NSTextField.class, @"3 of 3"));
    NSButton *prevBtn = findByA11y(view, @"Previous match");
    assert(prevBtn);
    [prevBtn performClick:nil];
    assert(find(view, NSTextField.class, @"2 of 3"));
    NSView *multiRow = [list viewAtColumn:0 row:3 makeIfNecessary:YES];
    NSTextField *multiField = find(multiRow, NSTextField.class, @"First parse check and second parse check");
    assert(multiField);
    NSAttributedString *ma = multiField.attributedStringValue;
    NSRange firstHit = [ma.string rangeOfString:@"parse"];
    NSRange secondHit = [ma.string rangeOfString:@"parse" options:0 range:NSMakeRange(NSMaxRange(firstHit), ma.length - NSMaxRange(firstHit))];
    NSColor *secBg = [ma attribute:NSBackgroundColorAttributeName atIndex:firstHit.location effectiveRange:NULL];
    NSColor *actBg = [ma attribute:NSBackgroundColorAttributeName atIndex:secondHit.location effectiveRange:NULL];
    assert(secBg && actBg && ![secBg isEqual:actBg]);
    [prevBtn performClick:nil];
    assert(find(view, NSTextField.class, @"1 of 3"));
    [view closeFind];

    st[@"open_thread_msg_id"] = @950;
    st[@"thread_composer"] = @"";
    render(view, [st copy]);
    NSView *threadPane = findViewA11y(view, NSScrollView.class, @"Thread replies");
    assert(threadPane);
    assert(find(threadPane, NSButton.class, @"👍  2") && find(threadPane, NSButton.class, @"Add reaction"));
    assert(!find(threadPane, NSButton.class, @"1 reply"));
    assert(findByA11y(view, @"Reply emoji"));

    NSViewController *replyPop = [view emojiPopoverControllerForMessage:nil threadComposer:YES];
    (void)replyPop.view;
    NSButton *rocketBtn = nil;
    q = [NSMutableArray arrayWithObject:replyPop.view];
    while (q.count) {
        NSView *v = q.firstObject;
        [q removeObjectAtIndex:0];
        if ([v isKindOfClass:NSButton.class] && [v.accessibilityLabel containsString:@"Rocket"]) {
            rocketBtn = (NSButton *)v;
            break;
        }
        [q addObjectsFromArray:v.subviews];
    }
    assert(rocketBtn);
    emittedName = emittedValue = nil;
    [rocketBtn performClick:nil];
    assert([emittedName isEqual:@"ThreadComposerChange"] && [emittedValue isEqual:@"🚀"]);

    st[@"thread_composer"] = @"@Ca";
    render(view, [st copy]);
    [view focusComposer];
    OTChatInput *replyEditor = (OTChatInput *)window.firstResponder;
    NSButton *caseyChip = find(view, NSButton.class, @"@Casey Park");
    assert(caseyChip && caseyChip.isAccessibilitySelected);
    emittedName = emittedValue = nil;
    assert([view textView:replyEditor doCommandBySelector:@selector(insertTab:)]);
    assert([emittedName isEqual:@"ThreadComposerChange"] && [emittedValue isEqual:@"@Casey Park "]);

    window.contentView = restoreView;
    puts("PASS footer alignment, horizontal code scroll, occurrence find highlights, thread parent reactions, and thread composer parity");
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

        checkMediaURLHelpersAndStore();
        checkInlineMediaUI(view);
        checkRichFormattingAndLinks(window, view);
        checkPass6ConversationUX(window, view);
        checkPass7ConversationCraft(window, view);
        checkPass8CraftAndParity(window, view);
        render(view,@{@"rooms":@[],@"composer":@"",@"thread_composer":@"",@"edit_field":@""});
        assert(!find(view,NSTableView.class,nil));
        puts("PASS conversation scrolling, reuse, menu actions, thread, resize and empty states");
    }
}
