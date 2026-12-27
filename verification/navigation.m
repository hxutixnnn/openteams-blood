#define main original_main
#include "test_navigation.m"
#undef main

extern void checkFrames(void);
int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited];
        checkFrames();
        OTApp *app = [OTApp new];
        app.renderPath = @"offline";
        [app setup];
        [NSApp finishLaunching];
        NSMutableDictionary *state = sample();
        state[@"search_tab"] = @2;
        state[@"server_search"] = @"Plan";
        for (NSNumber *w in @[@390,@699,@700,@970,@971,@1260]) {
            [app.window setContentSize:NSMakeSize(w.doubleValue,720)];
            present(app,state);
            [app arrange];
            assert(app.sidebar.superview && !app.sidebar.page.hidden);
            assert((app.detail.superview == nil) == (w.intValue < 700));
        }
        NSTableView *matches = control(app.sidebar.page,NSTableView.class,@"Matching chats");
        assert(matches && matches.numberOfRows == 1);
        [app enqueue:@"JumpRoomSlot" number:0 value:nil extra:nil];
        NSDictionary *key = lastEvent(app);
        [matches selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
        NSDictionary *click = lastEvent(app);
        assert([key[@"action"] isEqual:@"SelectRoom"] && [click[@"action"] isEqual:@"SelectRoom"]);
        assert([key[@"number"] isEqual:@4] && [click[@"number"] isEqual:@4]);
        puts("N1 Plan only, shortcut=4 click=4");
        state[@"panel"] = @"";
        state[@"room_id"] = @4;
        state[@"selected_room"] = @3;
        present(app,state);
        assert(app.backStack.count == 1);
        state[@"panel"] = @"search";
        state[@"server_search"] = @"Jordan";
        present(app,state);
        [app enqueue:@"SelectRoom" number:2 value:nil extra:nil];
        state[@"panel"] = @"";
        state[@"room_id"] = @2;
        state[@"selected_room"] = @1;
        present(app,state);
        assert(app.backStack.count == 2);
        for (int i=0;i<2;i++) {
            [app.events removeAllObjects];
            [app travel:NO];
            assert(app.events.count == 4);
            NSArray *expected = @[@"SelectRoom",@"OpenSearch",@"ServerSearchChange",@"SetSearchTab"];
            for (int j=0;j<4;j++) {
                NSDictionary *ev = [NSJSONSerialization JSONObjectWithData:app.events[j] options:0 error:nil];
                assert([ev[@"action"] isEqual:expected[j]]);
                if (j==2) assert([ev[@"value"] isEqual:i ? @"Plan" : @"Jordan"]);
                else assert(![ev[@"value"] length]);
                if (j==0) assert([ev[@"number"] isEqual:i ? @1 : @4]);
            }
            state[@"room_id"] = @4;
            state[@"selected_room"] = @3;
            state[@"panel"] = @"search";
            present(app,state);
        }
        puts("N2 two histories, both returns restore their own query");
        client = app;
        [app.events removeAllObjects];
        NSString *large = [@"a" stringByPaddingToLength:8192 withString:@"b" startingAtIndex:0];
        [app enqueue:@"ComposerChange" number:0 value:large extra:nil];
        NSData *original = app.events.firstObject;
        uint8_t small[4096];
        int64_t needed = ot_app_next(0,small,sizeof(small));
        assert(needed > sizeof(small) && app.events.count == 1);
        NSMutableData *buffer = [NSMutableData dataWithLength:needed];
        assert(ot_app_next(0,buffer.mutableBytes,needed) == needed);
        assert([buffer isEqual:original] && app.events.count == 0);
        puts("P8 oversized event delivered intact once");
        return 0;
    }
}
