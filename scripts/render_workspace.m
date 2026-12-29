#import "OTApp.m"

static NSNumber *arrival(NSInteger minute) {
    NSCalendar *calendar = NSCalendar.currentCalendar;
    NSDate *date = [calendar dateBySettingHour:10 minute:minute second:0 ofDate:NSDate.date options:0];
    return @(llround(date.timeIntervalSince1970 * 1000));
}

static NSDictionary *room(int index, NSString *title, NSString *initials, NSString *preview, NSInteger minute, NSDictionary *flags) {
    NSMutableDictionary *row = [@{@"index":@(index), @"id":@(index+1), @"title":title, @"initials":initials,
                                  @"preview":preview, @"last_arrival_ms":arrival(minute)} mutableCopy];
    [row addEntriesFromDictionary:flags];
    return row;
}

static NSDictionary *message(int minute, NSString *sender, NSString *initials, NSString *body, NSDictionary *flags) {
    NSMutableDictionary *row = [@{@"id":@(minute), @"sender":sender, @"initials":initials,
                                  @"from_me":@([sender isEqual:@"You"]), @"body":body,
                                  @"time":[NSString stringWithFormat:@"10:%02d",minute],
                                  @"arrival_ms":arrival(minute), @"reactions":@[], @"replies":@[]} mutableCopy];
    [row addEntriesFromDictionary:flags];
    return row;
}

static NSArray *sampleReplies(void) {
    return @[
        message(17,@"You",@"YO",@"Here’s the set from the last build.",@{
            @"file_attachments":@[@{@"name":@"Icon sizes.pdf", @"url":@"https://example.org/icons.pdf"}]}),
        message(18,@"Morgan Chen",@"MC",@"Thanks! The outline reads much better at 16 pt.",@{}),
        message(19,@"Avery Kim",@"AK",@"I’ll check it against a dark wallpaper too.",@{})
    ];
}

static NSMutableDictionary *workspace(void) {
    NSArray *messages = @[
        message(8,@"You",@"YO",@"Can we settle on an icon before lunch?",@{@"read":@YES}),
        message(10,@"Avery Kim",@"AK",@"I’ve got the last round of feedback.",@{}),
        message(11,@"Avery Kim",@"AK",@"Is the new icon ready to share?",@{@"continues_sender":@YES}),
        message(12,@"You",@"YO",@"Yes, I bumped up the contrast on the dark version.",@{
            @"reactions":@[@{@"key":@"like",@"count":@2},@{@"key":@"heart",@"count":@1}], @"read":@YES}),
        message(13,@"You",@"YO",@"The outline was getting lost against the Dock.",@{@"continues_sender":@YES,@"read":@YES}),
        message(16,@"Morgan Chen",@"MC",@"Could we check the small sizes too?",@{@"replies":sampleReplies()}),
        message(21,@"Avery Kim",@"AK",@"Here are both versions side by side.",@{
            @"file_attachments":@[@{@"name":@"Icon comparison.pdf", @"url":@"https://example.org/comparison.pdf"}]}),
        message(22,@"Avery Kim",@"AK",@"The second one is easier to spot at a glance.",@{@"continues_sender":@YES}),
        message(24,@"You",@"YO",@"Agreed. The extra space helps.",@{@"read":@YES}),
        message(25,@"Morgan Chen",@"MC",@"Let’s go with the second one.",@{})
    ];
    return [@{
        @"live":@YES, @"sidebar_visible":@YES, @"panel":@"", @"status_banner":@"", @"search":@"",
        @"account_label":@"Alex Garcia", @"status_detail":@"Connected", @"own_availability":@"Available", @"work_location":@"Office",
        @"collapsed_pinned":@NO, @"collapsed_chats":@NO, @"collapsed_channels":@NO,
        @"rooms":@[
            room(0,@"Design review",@"DR",@"Let’s go with the second one.",25,@{@"pinned":@YES}),
            room(1,@"Jordan Lee",@"JL",@"The slides are ready.",20,@{@"availability":@"Available",@"unread":@3}),
            room(2,@"Morgan Chen",@"MC",@"See you at ten.",15,@{@"availability":@"Busy",@"typing_who":@"Morgan Chen"}),
            room(3,@"Planning",@"PL",@"I moved the review to Friday.",10,@{@"muted":@YES,@"draft":@YES}),
            room(4,@"Mac client",@"MC",@"New build available",5,@{@"channel":@YES,@"unread":@6}),
            room(5,@"Announcements",@"AN",@"Welcome to the team!",0,@{@"channel":@YES})
        ],
        @"room_title":@"Design review", @"room_topic":@"Mac client", @"room_pinned":@YES,
        @"room_loaded":@YES, @"room_id":@1, @"selected_room":@0, @"open_thread_msg_id":@0,
        @"messages":messages, @"editing_msg_id":@0, @"composer":@"", @"thread_composer":@"", @"edit_field":@"",
        @"reaction_keys":@[@{@"key":@"like",@"glyph":@"👍",@"label":@"Like"},@{@"key":@"heart",@"glyph":@"❤️",@"label":@"Heart"}],
        @"server_search":@"review", @"search_complete":@YES, @"search_tab":@0,
        @"search_hits":@[
            @{@"sender":@"Avery Kim",@"title":@"Design review",@"preview":@"Ready for the icon review?",@"chat":@"1",@"id":@"11"},
            @{@"sender":@"Morgan Chen",@"title":@"Planning",@"preview":@"I moved the review to Friday.",@"chat":@"4",@"id":@"2"}],
        @"contacts_list":@[
            @{@"id":@"a",@"display_name":@"Avery Kim",@"email":@"avery@example.org"},
            @{@"id":@"b",@"display_name":@"Jordan Lee",@"email":@"jordan@example.org"},
            @{@"id":@"c",@"display_name":@"Morgan Chen",@"email":@"morgan@example.org"}]
    } mutableCopy];
}

static BOOL render(OTApp *app, NSString *directory, NSString *name, NSSize size, NSDictionary *state) {
    app.renderPath = [directory stringByAppendingPathComponent:[name stringByAppendingPathExtension:@"png"]];
    [app.window setContentSize:size];
    [app apply:[state copy]];
    [app arrange];
    [app.split layoutSubtreeIfNeeded];
    [app.window displayIfNeeded];
    if (![app writeSnapshot]) {
        fprintf(stderr,"Could not write %s\n",app.renderPath.fileSystemRepresentation);
        return NO;
    }
    return YES;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc != 2) {
            fprintf(stderr, "Usage: %s output-directory\n",argv[0]);
            return 1;
        }
        NSString *out = [NSString stringWithUTF8String:argv[1]];
        if (![NSFileManager.defaultManager createDirectoryAtPath:out withIntermediateDirectories:YES attributes:nil error:nil]) return 1;
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited];
        OTApp *app = [OTApp new];
        [app setup];
        [NSApp finishLaunching];
        app.showList = NO;
        NSMutableDictionary *state = workspace();
        NSSize wide = NSMakeSize(1160,760);
        for (NSString *theme in @[@"light",@"dark"]) {
            state[@"dark_mode"] = @([theme isEqual:@"dark"]);
            if (!render(app,out, [@"chat-" stringByAppendingString:theme], wide, state)) return 1;
        }
        state[@"open_thread_msg_id"] = @16;
        state[@"quoted_reply_id"] = @18;
        state[@"thread_reply_target_id"] = @18;
        state[@"thread_composer"] = @"I’ll check the menu bar as well.";
        if (!render(app,out,@"thread",NSMakeSize(1260,760),state)) return 1;
        if (!render(app,out,@"compact-thread",NSMakeSize(390,520),state)) return 1;
        state[@"open_thread_msg_id"] = @0;
        state[@"quoted_reply_id"] = @0;
        state[@"thread_reply_target_id"] = @0;
        state[@"dark_mode"] = @NO;
        state[@"composer"] = @"I’ll update the release notes.";
        for (NSString *page in @[@"search",@"people",@"status",@"info"]) {
            state[@"panel"] = page;
            if (!render(app,out,page,NSMakeSize(1090,710),state)) return 1;
        }
        state[@"panel"] = @"";
        app.showList = YES;
        if (!render(app,out,@"compact-list",NSMakeSize(390,520),state)) return 1;
        app.showList = NO;
        if (!render(app,out,@"compact",NSMakeSize(390,620),state)) return 1;
        [app.conversation revealMessage:@21];
        if (!render(app,out,@"located",NSMakeSize(390,520),state)) return 1;
        state[@"room_id"] = @5;
        state[@"selected_room"] = @4;
        state[@"room_title"] = @"Mac client";
        state[@"room_topic"] = @"Builds and releases";
        state[@"room_pinned"] = @NO;
        state[@"room_channel"] = @YES;
        state[@"composer"] = @"";
        state[@"messages"] = @[
            message(3,@"Jordan Lee",@"JL",@"Here are the sizes we’re testing for the menu bar.",@{
                @"file_attachments":@[@{@"name":@"Menu bar icons.pdf",@"url":@"https://example.org/menu.pdf"}],
                @"reactions":@[@{@"key":@"like",@"count":@3,@"by_me":@YES}]}),
            message(4,@"You",@"YO",@"I’ve updated the notes with both variants.",@{
                @"url":@"https://example.org/release",
                @"link_preview":@{@"title":@"Release notes", @"url":@"https://example.org/release",
                                @"description":@"What’s changed in our latest Mac build."}}),
            message(5,@"Morgan Chen",@"MC",@"The new build is ready. Please check the menu bar icon in both light and dark mode before Friday.",@{
                @"pinned":@YES, @"replies":sampleReplies()})];
        if (!render(app,out,@"channel",NSMakeSize(1040,700),state)) return 1;
        return 0;
    }
}
