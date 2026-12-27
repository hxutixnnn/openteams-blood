#import "OTUI.h"

@interface OTRoomRow : NSTableRowView
@end
@implementation OTRoomRow
- (NSBackgroundStyle)interiorBackgroundStyle {
    return self.selected ? NSBackgroundStyleEmphasized : NSBackgroundStyleNormal;
}
- (void)drawSelectionInRect:(NSRect)dirtyRect {
    [NSColor.systemBlueColor setFill];
    [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds,0,1) xRadius:12 yRadius:12] fill];
}
@end

@interface OTRoomCell ()
@property NSView *disc;
@property NSTextField *avatar, *name, *detail, *badge, *time;
@property BOOL unread, draft;
@end

static NSTextField *line(CGFloat size, NSFontWeight weight) {
    NSTextField *field = [NSTextField labelWithString:@""];
    field.font = [NSFont systemFontOfSize:size weight:weight];
    field.lineBreakMode = NSLineBreakByTruncatingTail;
    field.maximumNumberOfLines = 1;
    return field;
}

@implementation OTRoomCell
- (instancetype)initWithFrame:(NSRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _avatar = line(16, NSFontWeightSemibold);
        _avatar.alignment = NSTextAlignmentCenter;
        _avatar.textColor = NSColor.whiteColor;
        _disc = [NSView new];
        _disc.wantsLayer = YES;
        [_disc addSubview:_avatar];
        _disc.layer.cornerRadius = 23;
        _disc.layer.masksToBounds = YES;
        _name = line(14, NSFontWeightSemibold);
        _detail = line(13, NSFontWeightRegular);
        _badge = line(11, NSFontWeightSemibold);
        _badge.alignment = NSTextAlignmentCenter;
        _badge.wantsLayer = YES;
        _badge.layer.cornerRadius = 9;
        _badge.layer.masksToBounds = YES;
        _time = line(11,NSFontWeightRegular);
        _time.alignment = NSTextAlignmentRight;
        for (NSView *field in @[_disc,_name,_detail,_badge,_time]) [self addSubview:field];
    }
    return self;
}
- (void)setBackgroundStyle:(NSBackgroundStyle)style {
    [super setBackgroundStyle:style];
    BOOL selected = style == NSBackgroundStyleEmphasized;
    _name.textColor = selected ? NSColor.whiteColor : NSColor.labelColor;
    _time.textColor = selected ? NSColor.whiteColor : NSColor.secondaryLabelColor;
    _detail.textColor = selected ? NSColor.whiteColor : _draft ? NSColor.systemRedColor : NSColor.secondaryLabelColor;
    _badge.textColor = selected && _unread ? NSColor.systemBlueColor : selected || _unread ? NSColor.whiteColor : NSColor.secondaryLabelColor;
    _badge.layer.backgroundColor = _unread ? (selected ? NSColor.whiteColor : NSColor.systemBlueColor).CGColor : nil;
}
- (void)configure:(NSDictionary *)room {
    NSString *title = room[@"title"];
    _disc.layer.backgroundColor = OTAvatarColor(title).CGColor;
    _avatar.stringValue = [room[@"channel"] boolValue] ? @"#" : room[@"initials"];
    _disc.layer.cornerRadius = [room[@"channel"] boolValue] ? 14 : 23;
    _name.stringValue = title;
    _draft = [room[@"draft"] boolValue];
    NSTimeInterval seconds = [room[@"last_arrival_ms"] doubleValue]/1000.;
    _time.stringValue = @"";
    if (seconds > 0) {
        NSDate *date = [NSDate dateWithTimeIntervalSince1970:seconds];
        BOOL today = [NSCalendar.currentCalendar isDateInToday:date];
        _time.stringValue = [NSDateFormatter localizedStringFromDate:date
            dateStyle:today ? NSDateFormatterNoStyle : NSDateFormatterShortStyle
            timeStyle:today ? NSDateFormatterShortStyle : NSDateFormatterNoStyle];
    }
    NSString *preview = [room[@"preview"] length] ? room[@"preview"] : room[@"topic"];
    _detail.stringValue = _draft ? @"Draft" : [preview stringByReplacingOccurrencesOfString:@"\n" withString:@" "];
    NSInteger count = [room[@"unread"] integerValue];
    _unread = count > 0;
    _badge.stringValue = count ? [room[@"unread"] stringValue] : ([room[@"muted"] boolValue] ? @"Muted" : @"");
    [self setBackgroundStyle:self.backgroundStyle];
    self.toolTip = [NSString stringWithFormat:@"%@  %@",title,room[@"availability"] ?: @""];
    self.accessibilityLabel = [NSString stringWithFormat:@"%@, %@, %ld unread",title,_detail.stringValue,(long)count];
    self.needsLayout = YES;
}
- (void)layout {
    [super layout];
    CGFloat width = NSWidth(self.bounds);
    CGFloat badge = _badge.stringValue.length ? MAX(19,_badge.intrinsicContentSize.width+8) : 0;
    CGFloat time = _time.stringValue.length ? MIN(width*.36,ceil([_time.stringValue sizeWithAttributes:@{NSFontAttributeName:_time.font}].width)+9) : 0;
    _disc.frame = NSMakeRect(6,12,46,46);
    _avatar.frame = NSMakeRect(0,13,46,20);
    _name.frame = NSMakeRect(60,13,MAX(1,width-73-time),19);
    _time.frame = NSMakeRect(width-9-time,15,time,16);
    _badge.frame = NSMakeRect(width-9-badge,37,badge,18);
    _detail.frame = NSMakeRect(60,36,MAX(1,width-74-badge),19);
}
- (BOOL)isFlipped { return YES; }
@end

@interface OTChatList : NSTableView
@property(copy) void (^reopen)(NSInteger);
@property(copy) NSMenu *(^roomMenu)(NSInteger);
@end

@implementation OTChatList
- (NSMenu *)menuForEvent:(NSEvent *)event {
    return _roomMenu([self rowAtPoint:[self convertPoint:event.locationInWindow fromView:nil]]);
}
- (void)mouseDown:(NSEvent *)event {
    NSInteger row = [self rowAtPoint:[self convertPoint:event.locationInWindow fromView:nil]];
    BOOL reopen = row >= 0 && row == self.selectedRow;
    [super mouseDown:event];
    if (reopen && self.selectedRow == row && event.clickCount == 1) _reopen(row);
}
@end

@interface OTSidebar () <NSTableViewDataSource,NSTableViewDelegate,NSSearchFieldDelegate>
@property (copy) OTEmit emit;
@property NSSearchField *search;
@property OTSegmentBar *filter, *navigation;
@property NSInteger destination;
@property NSTextField *heading;
@property NSButton *compose, *global;
@property NSScrollView *scroll;
@property OTChatList *list;
@property NSButton *saved;
@property NSTextField *empty;
@property NSButton *clear;
@property NSArray *rows;
@property BOOL applying;
@end

@implementation OTSidebar
- (instancetype)initWithEmit:(OTEmit)emit {
    if ((self = [super initWithFrame:NSMakeRect(0,0,280,700)])) {
        _emit = [emit copy];
        _heading = line(16,NSFontWeightSemibold);
        _heading.stringValue = @"Chats";
        _heading.alignment = NSTextAlignmentCenter;
        _compose = [NSButton buttonWithImage:[NSImage imageWithSystemSymbolName:@"square.and.pencil" accessibilityDescription:@"New Chat"]
                                     target:self action:@selector(newChat:)];
        _compose.bordered = NO;
        _compose.contentTintColor = NSColor.systemBlueColor;
        _compose.toolTip = _compose.accessibilityLabel = @"New Chat";
        _compose.image = [_compose.image imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:17 weight:NSFontWeightMedium]];
        _navigation = [[OTSegmentBar alloc] initWithLabels:@[@"",@"",@""] target:self action:@selector(navigate:)];
        _navigation.control.accessibilityLabel = @"Navigation";
        NSArray *names = @[@"People",@"Chats",@"Account"];
        NSArray *icons = @[@"person.crop.circle.fill",@"bubble.left.and.bubble.right.fill",@"gearshape.fill"];
        for (NSInteger i=0; i<3; i++) {
            NSImage *image = [NSImage imageWithSystemSymbolName:icons[i] accessibilityDescription:names[i]];
            image = [image imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:18 weight:NSFontWeightMedium]];
            [_navigation.control setImage:image forSegment:i];
            [_navigation.control setToolTip:names[i] forSegment:i];
        }
        _global = [NSButton buttonWithImage:[NSImage imageWithSystemSymbolName:@"magnifyingglass" accessibilityDescription:@"Search Teams"]
                                    target:self action:@selector(openSearch:)];
        _global.bordered = NO;
        _global.toolTip = @"Search Teams (⌘K)";
        _global.contentTintColor = NSColor.systemBlueColor;
        [self addSubview:_global];
        _search = [NSSearchField new];
        _search.placeholderString = @"Filter chats";
        _search.accessibilityLabel = @"Filter conversations";
        _search.delegate = self;
        _search.target = self;
        _search.action = @selector(searchChanged:);
        _filter = [[OTSegmentBar alloc] initWithLabels:@[@"All",@"Unread",@"Chats",@"Channels"]
                                               target:self action:@selector(filterChanged:)];
        _filter.control.accessibilityLabel = @"Conversation type";
        _saved = [NSButton buttonWithTitle:@"  Saved Messages" target:self action:@selector(savedMessages:)];
        _saved.image = [NSImage imageWithSystemSymbolName:@"bookmark.circle.fill" accessibilityDescription:nil];
        _saved.image = [_saved.image imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:23 weight:NSFontWeightMedium]];
        _saved.imagePosition = NSImageLeading;
        _saved.bordered = NO;
        _saved.alignment = NSTextAlignmentLeft;
        _saved.contentTintColor = NSColor.systemBlueColor;
        _saved.font = [NSFont systemFontOfSize:13 weight:NSFontWeightSemibold];
        _saved.accessibilityLabel = @"Saved Messages";
        [self addSubview:_saved];
        _list = [[OTChatList alloc] initWithFrame:self.bounds];
        __weak OTSidebar *weak = self;
        _list.roomMenu = ^NSMenu *(NSInteger row) { return [weak menuForRow:row]; };
        _list.reopen = ^(NSInteger row) { [weak openRow:row]; };
        NSTableColumn *col = [[NSTableColumn alloc] initWithIdentifier:@"conversations"];
        col.resizingMask = NSTableColumnAutoresizingMask;
        [_list addTableColumn:col];
        _list.headerView = nil;
        _list.style = NSTableViewStyleInset;
        _list.backgroundColor = NSColor.clearColor;
        _list.dataSource = self;
        _list.delegate = self;
        _list.accessibilityLabel = @"Conversations";
        _list.allowsEmptySelection = YES;
        _list.columnAutoresizingStyle = NSTableViewUniformColumnAutoresizingStyle;
        _scroll = [NSScrollView new];
        _scroll.drawsBackground = NO;
        _scroll.hasVerticalScroller = YES;
        _scroll.documentView = _list;
        _empty = line(13,NSFontWeightMedium);
        _empty.alignment = NSTextAlignmentCenter;
        _empty.textColor = NSColor.secondaryLabelColor;
        _clear = [NSButton buttonWithTitle:@"Clear filters" target:self action:@selector(clearFilter:)];
        for (NSView *v in @[_heading,_compose,_search,_filter,_scroll,_empty,_clear,_navigation]) [self addSubview:v];
    }
    return self;
}
- (BOOL)isFlipped { return YES; }
- (void)layout {
    [super layout];
    CGFloat width = self.bounds.size.width;
    _heading.frame = NSMakeRect((width-100)/2,11,100,22);
    _global.frame = NSMakeRect(width-75,5,32,34);
    _compose.frame = NSMakeRect(width-44,5,36,34);
    CGFloat top = 46;
    _search.frame = NSMakeRect(12,top,width-24,28);
    _filter.frame = NSMakeRect(10,NSMaxY(_search.frame)+6,width-20,38);
    CGFloat listTop = NSMaxY(_filter.frame)+8;
    _saved.frame = NSMakeRect(18,listTop,width-36,35);
    if (!_saved.hidden) listTop += 35;
    CGFloat bar = MIN(250,width-28);
    _navigation.frame = NSMakeRect(floor((width-bar)/2),NSHeight(self.bounds)-53,bar,36);
    _scroll.frame = NSMakeRect(0,listTop,width,MAX(1,NSMinY(_navigation.frame)-listTop-6));
    _empty.frame = NSMakeRect(5,top+106,width-10,22);
    _clear.frame = NSMakeRect((width-126)/2,top+136,126,30);
}
- (void)drawRect:(NSRect)dirty {
    [NSColor.textBackgroundColor setFill];
    NSRectFill(self.bounds);
}
- (void)newChat:(id)sender { _emit(@"OpenNewChat",0,@"",@""); }
- (void)navigate:(id)sender {
    NSInteger index = _navigation.control.selectedSegment;
    if (index < 0 || (index == _destination && index != 1)) return;
    _emit(@[@"TogglePeoplePanel",@"ShowConversation",@"ToggleStatusPanel"][index],0,@"",@"");
}
- (void)openSearch:(id)sender { _emit(@"OpenSearch",0,@"",@""); }
- (void)savedMessages:(id)sender { _emit(@"ToggleSavedPanel",0,@"",@""); }
- (void)scrollToTop { [_list scrollPoint:NSZeroPoint]; }
- (void)focusSearch { [self.window makeFirstResponder:_search]; [_search selectText:nil]; }
- (BOOL)clearSearch {
    if (!_search.stringValue.length) return NO;
    _search.stringValue = @"";
    [self searchChanged:nil];
    return YES;
}
- (NSNumber *)roomForCommand:(NSString *)command index:(NSInteger)index {
    NSInteger count = _rows.count, selected = _list.selectedRow;
    NSInteger direction = index ? 1 : -1;
    if ([command isEqual:@"JumpRoomSlot"]) {
        for (NSDictionary *item in _rows) if (item[@"id"] && index-- == 0) return item[@"id"];
        return nil;
    }
    if (selected < 0 && direction < 0) selected = 0;
    for (NSInteger step=1; step<=count; step++) {
        NSDictionary *item = _rows[(count+selected+direction*step)%count];
        if (item[@"id"] && (![command isEqual:@"StepUnread"] || [item[@"unread"] integerValue]>0)) return item[@"id"];
    }
    return nil;
}
- (BOOL)control:(NSControl *)control textView:(NSTextView *)editor doCommandBySelector:(SEL)selector {
    if (editor.hasMarkedText) return NO;
    if (selector == @selector(insertNewline:) || selector == @selector(moveDown:)) {
        NSNumber *room = [self roomForCommand:@"JumpRoomSlot" index:0];
        if (room) _emit(@"SelectRoom",room.unsignedLongLongValue,@"",@"");
        else NSBeep();
        return YES;
    }
    return NO;
}
- (void)openRow:(NSInteger)row {
    if (row >= 0 && row < (NSInteger)_rows.count && _rows[row][@"id"])
        _emit(@"SelectRoom",[_rows[row][@"id"] unsignedLongLongValue],@"",@"");
}
- (NSMenu *)menuForRow:(NSInteger)row {
    if (row < 0 || row >= (NSInteger)_rows.count || !_rows[row][@"id"]) return nil;
    NSDictionary *room = _rows[row];
    NSMenu *menu = [NSMenu new];
    for (NSArray *entry in @[@[@"Open conversation",@"SelectRoom"],
                             @[[room[@"pinned"] boolValue] ? @"Unpin" : @"Pin",@"TogglePinRoom"],
                             @[[room[@"muted"] boolValue] ? @"Unmute" : @"Mute",@"ToggleMuteRoom"],
                             @[[room[@"unread"] integerValue] ? @"Mark as read" : @"Mark as unread",
                               [room[@"unread"] integerValue] ? @"MarkRead" : @"MarkUnread"]]) {
        NSMenuItem *item = [menu addItemWithTitle:entry[0] action:@selector(roomCommand:) keyEquivalent:@""];
        item.target = self;
        item.representedObject = @[entry[1],room[@"id"]];
    }
    return menu;
}
- (void)roomCommand:(NSMenuItem *)item {
    NSArray *route = item.representedObject;
    _emit(route[0],[route[1] unsignedLongLongValue],@"",@"");
}
- (void)controlTextDidChange:(NSNotification *)note { [self searchChanged:_search]; }
- (void)searchChanged:(id)sender {
    if (!_applying && ![(NSTextView *)_search.currentEditor hasMarkedText])
        _emit(@"SearchChange",0,_search.stringValue,@"");
}
- (void)filterChanged:(id)sender { _emit(@"SetFilter",_filter.control.selectedSegment,@"",@""); }
- (void)clearFilter:(id)sender {
    _search.stringValue = @"";
    _emit(@"SearchChange",0,@"",@"");
    _emit(@"SetFilter",0,@"",@"");
}
- (void)section:(NSButton *)sender { _emit(@"ToggleSection",sender.tag,@"",@""); }
- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView { return _rows.count; }
- (CGFloat)tableView:(NSTableView *)tableView heightOfRow:(NSInteger)row { return _rows[row][@"section"] ? 25 : 70; }
- (BOOL)tableView:(NSTableView *)tableView shouldSelectRow:(NSInteger)row { return !_rows[row][@"section"]; }
- (NSTableRowView *)tableView:(NSTableView *)tableView rowViewForRow:(NSInteger)row {
    OTRoomRow *view = [tableView makeViewWithIdentifier:@"chatRow" owner:self];
    if (!view) {
        view = [OTRoomRow new];
        view.identifier = @"chatRow";
    }
    return view;
}
- (NSView *)tableView:(NSTableView *)tableView viewForTableColumn:(NSTableColumn *)column row:(NSInteger)row {
    NSDictionary *item = _rows[row];
    if (item[@"section"]) {
        NSButton *button = [NSButton buttonWithTitle:item[@"title"] target:self action:@selector(section:)];
        button.bordered = NO;
        button.alignment = NSTextAlignmentLeft;
        button.font = [NSFont systemFontOfSize:12 weight:NSFontWeightSemibold];
        button.contentTintColor = NSColor.secondaryLabelColor;
        button.tag = [item[@"section"] integerValue];
        button.image = [NSImage imageWithSystemSymbolName:[item[@"closed"] boolValue] ? @"chevron.right" : @"chevron.down" accessibilityDescription:nil];
        button.imagePosition = NSImageLeft;
        return button;
    }
    OTRoomCell *cell = [tableView makeViewWithIdentifier:@"room" owner:self];
    if (!cell) {
        cell = [[OTRoomCell alloc] initWithFrame:NSMakeRect(0,0,240,48)];
        cell.identifier = @"room";
    }
    [cell configure:item];
    return cell;
}
- (void)tableViewSelectionDidChange:(NSNotification *)notification {
    if (!_applying) [self openRow:_list.selectedRow];
}
- (void)apply:(NSDictionary *)model {
    _applying = YES;
    _destination = [model[@"panel"] isEqual:@"people"] ? 0 : [model[@"panel"] isEqual:@"status"] ? 2 : 1;
    _navigation.control.selectedSegment = _destination;
    NSString *query = model[@"search"];
    if (![_search.stringValue isEqual:query] && !_search.currentEditor) _search.stringValue = query;
    NSInteger tab = [model[@"filter_tab"] integerValue];
    if (_filter.control.selectedSegment != tab) _filter.control.selectedSegment = tab;
    _saved.hidden = query.length || tab;
    self.needsLayout = YES;
    NSArray *groups = @[[NSMutableArray array],[NSMutableArray array],[NSMutableArray array]];
    query = [query stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    for (NSDictionary *room in model[@"rooms"]) {
        BOOL channel = [room[@"channel"] boolValue];
        if ((tab == 1 && ![room[@"unread"] integerValue]) || (tab == 2 && channel) || (tab == 3 && !channel)) continue;
        if (query.length && ![room[@"title"] localizedCaseInsensitiveContainsString:query] &&
            ![room[@"topic"] localizedCaseInsensitiveContainsString:query] &&
            ![room[@"preview"] localizedCaseInsensitiveContainsString:query]) continue;
        [groups[[room[@"pinned"] boolValue] ? 0 : channel ? 2 : 1] addObject:room];
    }
    NSArray *titles = @[@"Pinned",@"Chats",@"Channels"];
    NSArray *fields = @[@"collapsed_pinned",@"collapsed_chats",@"collapsed_channels"];
    NSMutableArray *rows = [NSMutableArray array];
    NSInteger selected = -1;
    for (NSInteger i = 0; i < 3; i++) {
        if (![groups[i] count]) continue;
        NSNumber *closed = model[fields[i]];
        [rows addObject:@{@"section":@(i),@"title":titles[i],@"closed":query.length ? @NO : closed}];
        if (closed.boolValue && !query.length) continue;
        for (NSDictionary *room in groups[i]) {
            if ([room[@"index"] isEqual:model[@"selected_room"]]) selected = rows.count;
            [rows addObject:room];
        }
    }
    if (![_rows isEqual:rows]) {
        _rows = rows;
        [_list reloadData];
    }
    if (_list.selectedRow != selected) {
        if (selected < 0) [_list deselectAll:nil];
        else {
            [_list selectRowIndexes:[NSIndexSet indexSetWithIndex:selected] byExtendingSelection:NO];
            [_list scrollRowToVisible:selected];
        }
    }
    _empty.hidden = rows.count != 0;
    _empty.stringValue = query.length || tab ? @"No matches" : @"No conversations";
    _clear.hidden = rows.count || (!query.length && !tab);
    _applying = NO;
}
@end
