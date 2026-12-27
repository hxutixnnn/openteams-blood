#import "OTUI.h"

@interface OTRoomRow : NSTableRowView
@end
@implementation OTRoomRow
- (NSBackgroundStyle)interiorBackgroundStyle {
    return self.selected ? NSBackgroundStyleEmphasized : NSBackgroundStyleNormal;
}
- (void)drawSelectionInRect:(NSRect)dirtyRect {
    [OTColor(0x564BC4,0x5148A2) setFill];
    [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds,9,1) xRadius:12 yRadius:12] fill];
}
@end

@interface OTRoomCell ()
@property NSView *disc;
@property NSImageView *presence;
@property NSColor *identity;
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
        _avatar = line(14, NSFontWeightSemibold);
        _avatar.alignment = NSTextAlignmentCenter;
        _presence = [NSImageView new];
        _presence.wantsLayer = YES;
        _presence.layer.cornerRadius = 7;
        _presence.imageScaling = NSImageScaleProportionallyUpOrDown;
        _disc = [NSView new];
        _disc.wantsLayer = YES;
        [_disc addSubview:_avatar];
        _disc.layer.cornerRadius = 20;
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
        for (NSView *field in @[_disc,_presence,_name,_detail,_badge,_time]) [self addSubview:field];
    }
    return self;
}
- (void)setBackgroundStyle:(NSBackgroundStyle)style {
    [super setBackgroundStyle:style];
    BOOL selected = style == NSBackgroundStyleEmphasized;
    _avatar.textColor = _identity;
    [self updateLayerColors:selected];
    _name.textColor = selected ? NSColor.whiteColor : NSColor.labelColor;
    _time.textColor = selected ? NSColor.whiteColor : NSColor.secondaryLabelColor;
    _detail.textColor = selected ? NSColor.whiteColor : _draft ? NSColor.systemRedColor : NSColor.secondaryLabelColor;
    _badge.textColor = _unread ? (selected ? OTColor(0x413689,0x413689) : OTColor(0xFFFFFF,0x262044)) :
        selected ? NSColor.whiteColor : NSColor.secondaryLabelColor;
}
- (void)viewDidChangeEffectiveAppearance {
    [super viewDidChangeEffectiveAppearance];
    [self updateLayerColors:self.backgroundStyle == NSBackgroundStyleEmphasized];
}
- (void)updateLayerColors:(BOOL)selected {
    [self.effectiveAppearance performAsCurrentDrawingAppearance:^{
        self.disc.layer.backgroundColor = (selected ? OTColor(0xFAFAFF,0x292744) : [self.identity colorWithAlphaComponent:.15]).CGColor;
        self.presence.layer.backgroundColor = (selected ? OTColor(0x564BC4,0x5148A2) : NSColor.textBackgroundColor).CGColor;
        self.badge.layer.backgroundColor = self.unread ? (selected ? NSColor.whiteColor : OTColor(0x564BC4,0xC3BBFF)).CGColor : nil;
    }];
}
- (void)configure:(NSDictionary *)room {
    NSString *title = room[@"title"];
    _identity = OTAvatarColor(title);
    NSString *status = room[@"availability"];
    NSString *icon = nil;
    if ([status isEqual:@"Available"] || [status isEqual:@"AvailableIdle"]) {
        icon = @"checkmark.circle.fill";
        _presence.contentTintColor = NSColor.systemGreenColor;
    } else if ([status isEqual:@"Busy"] || [status isEqual:@"BusyIdle"] || [status isEqual:@"DoNotDisturb"]) {
        icon = [status isEqual:@"DoNotDisturb"] ? @"minus.circle.fill" : @"circle.fill";
        _presence.contentTintColor = NSColor.systemRedColor;
    } else if ([status isEqual:@"Away"] || [status isEqual:@"BeRightBack"]) {
        icon = @"clock.fill";
        _presence.contentTintColor = NSColor.systemOrangeColor;
    }
    _presence.hidden = !icon || [room[@"channel"] boolValue];
    _presence.image = icon ? [NSImage imageWithSystemSymbolName:icon accessibilityDescription:status] : nil;
    _avatar.stringValue = [room[@"channel"] boolValue] ? @"#" : room[@"initials"];
    _disc.layer.cornerRadius = [room[@"channel"] boolValue] ? 12 : 20;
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
    _disc.frame = NSMakeRect(4,11,40,40);
    _avatar.frame = NSMakeRect(0,11,40,18);
    _presence.frame = NSMakeRect(31,38,14,14);
    _name.frame = NSMakeRect(52,10,MAX(1,width-62-time),19);
    _time.frame = NSMakeRect(width-6-time,12,time,16);
    _badge.frame = NSMakeRect(width-6-badge,32,badge,18);
    _detail.frame = NSMakeRect(52,32,MAX(1,width-62-badge),19);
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

@interface OTTabBar : NSView
@property(nonatomic) NSInteger selected;
@property NSArray<NSButton *> *buttons;
@property NSView *indicator, *material;
- (instancetype)initWithTarget:(id)target;
@end

@implementation OTTabBar
- (instancetype)initWithTarget:(id)target {
    if ((self = [super initWithFrame:NSMakeRect(0,0,270,OTTabHeight)])) {
        self.wantsLayer = YES;
        self.accessibilityLabel = @"Navigation";
        _selected = 1;
        _indicator = [NSView new];
        _indicator.wantsLayer = YES;
        [self addSubview:_indicator];
        NSArray *names = @[@"People",@"Chats",@"Account"];
        NSArray *icons = @[@"person.2.fill",@"bubble.left.and.bubble.right.fill",@"gearshape.fill"];
        NSMutableArray *buttons = [NSMutableArray array];
        for (NSInteger i=0; i<3; i++) {
            NSImage *image = [NSImage imageWithSystemSymbolName:icons[i] accessibilityDescription:nil];
            NSButton *b = [NSButton buttonWithTitle:names[i] target:target action:@selector(navigate:)];
            b.bordered = NO;
            b.image = [image imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:18 weight:NSFontWeightMedium]];
            b.imagePosition = NSImageAbove;
            b.font = [NSFont systemFontOfSize:11 weight:NSFontWeightSemibold];
            b.tag = i;
            b.accessibilityLabel = names[i];
            [buttons addObject:b];
            [self addSubview:b];
        }
        _buttons = buttons;
        [NSWorkspace.sharedWorkspace.notificationCenter addObserver:self selector:@selector(refresh:)
            name:NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification object:nil];
        [self refresh:nil];
    }
    return self;
}
- (void)refresh:(NSNotification *)note {
    [_material removeFromSuperview];
    _material = nil;
#if __MAC_OS_X_VERSION_MAX_ALLOWED >= 260000
    if (@available(macOS 26.0,*)) {
        if (OTUseGlass()) {
            NSGlassEffectView *glass = [[NSGlassEffectView alloc] initWithFrame:self.bounds];
            glass.cornerRadius = OTTabHeight/2;
            _material = glass;
        }
    }
#endif
    if (!_material) {
        _material = [[NSView alloc] initWithFrame:self.bounds];
        _material.wantsLayer = YES;
        _material.layer.cornerRadius = OTTabHeight/2;
        _material.layer.borderWidth = 1;
    }
    [self addSubview:_material positioned:NSWindowBelow relativeTo:_indicator];
    if (!OTMotionEnabled()) [_indicator.layer removeAnimationForKey:@"ot.navigation"];
    [self updateColors];
}
- (void)viewDidChangeEffectiveAppearance {
    [super viewDidChangeEffectiveAppearance];
    [self updateColors];
}
- (void)updateColors {
    BOOL strong = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast;
    [self.effectiveAppearance performAsCurrentDrawingAppearance:^{
        if (self.material.layer.borderWidth) {
            self.material.layer.backgroundColor = NSColor.windowBackgroundColor.CGColor;
            self.material.layer.borderColor = (strong ? NSColor.labelColor : NSColor.separatorColor).CGColor;
        }
        NSColor *selected = OTAccent();
        self.indicator.layer.backgroundColor = strong ? NSColor.labelColor.CGColor : [OTAccent() colorWithAlphaComponent:0.16].CGColor;
        for (NSButton *b in self.buttons) {
            BOOL active = b.tag == self.selected;
            NSColor *ink = active ? (strong ? NSColor.textBackgroundColor : selected) : NSColor.labelColor;
            b.contentTintColor = ink;
            b.attributedTitle = [[NSAttributedString alloc] initWithString:b.accessibilityLabel
                attributes:@{NSFontAttributeName:b.font,NSForegroundColorAttributeName:ink}];
            b.accessibilitySelected = active;
        }
    }];
}
- (NSRect)slot:(NSInteger)i {
    CGFloat width = (NSWidth(self.bounds)-10)/3;
    return NSMakeRect(5+round(i*width),5,round((i+1)*width)-round(i*width),NSHeight(self.bounds)-10);
}
- (void)setSelected:(NSInteger)index {
    if (index == _selected) return;
    CGFloat from = NSMidX(_indicator.frame);
    if ([_indicator.layer animationForKey:@"ot.navigation"] && _indicator.layer.presentationLayer)
        from = CGRectGetMidX(_indicator.layer.presentationLayer.frame);
    _selected = index;
    _indicator.frame = [self slot:index];
    [self updateColors];
    OTTransition(_indicator,from-NSMidX(_indicator.frame),YES);
}
- (void)layout {
    [super layout];
    _material.frame = self.bounds;
    _indicator.frame = [self slot:_selected];
    _indicator.layer.cornerRadius = NSHeight(_indicator.frame)/2;
    for (NSButton *b in _buttons) b.frame = [self slot:b.tag];
}
@end

@interface OTChatBrowser : NSView
@end
@implementation OTChatBrowser
- (BOOL)isFlipped { return YES; }
@end

@interface OTSidebar () <NSTableViewDataSource,NSTableViewDelegate,NSSearchFieldDelegate>
@property (copy) OTEmit emit;
@property OTChatBrowser *browser;
@property NSSearchField *search;
@property OTSegmentBar *filter;
@property OTTabBar *navigation;
@property NSInteger destination;
@property NSTextField *heading;
@property NSButton *compose, *global, *reconnect;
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
        _browser = [OTChatBrowser new];
        [self addSubview:_browser];
        _page = [[OTInspector alloc] initWithEmit:emit];
        _page.inSidebar = YES;
        _page.hidden = YES;
        [self addSubview:_page];
        _heading = line(OTTitleSize,NSFontWeightSemibold);
        _heading.stringValue = @"Chats";
        _heading.alignment = NSTextAlignmentCenter;
        _compose = [NSButton buttonWithImage:[NSImage imageWithSystemSymbolName:@"square.and.pencil" accessibilityDescription:@"New Chat"]
                                     target:self action:@selector(newChat:)];
        _compose.bordered = NO;
        _compose.contentTintColor = OTAccent();
        _compose.toolTip = _compose.accessibilityLabel = @"New Chat";
        _compose.image = [_compose.image imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:17 weight:NSFontWeightMedium]];
        _navigation = [[OTTabBar alloc] initWithTarget:self];
        _global = [NSButton buttonWithTitle:@"  Search Teams    ⌘K" target:self action:@selector(openSearch:)];
        _global.image = [NSImage imageWithSystemSymbolName:@"magnifyingglass" accessibilityDescription:nil];
        _global.imagePosition = NSImageLeading;
        _global.bezelStyle = NSBezelStyleRounded;
        _global.accessibilityLabel = @"Search Teams";
        _global.toolTip = @"Search Teams (⌘K)";
        _global.contentTintColor = NSColor.secondaryLabelColor;
        [_browser addSubview:_global];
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
        _saved.image = [_saved.image imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:18 weight:NSFontWeightMedium]];
        _saved.imagePosition = NSImageLeading;
        _saved.bordered = NO;
        _saved.alignment = NSTextAlignmentLeft;
        _saved.contentTintColor = OTAccent();
        _saved.font = [NSFont systemFontOfSize:13 weight:NSFontWeightSemibold];
        _saved.accessibilityLabel = @"Saved Messages";
        [_browser addSubview:_saved];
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
        _scroll.automaticallyAdjustsContentInsets = NO;
        _scroll.contentInsets = NSEdgeInsetsMake(0,0,OTTabHeight+2*OTTabInset,0);
        _scroll.scrollerInsets = NSEdgeInsetsMake(0,0,OTTabHeight+OTTabInset,0);
        _scroll.hasVerticalScroller = YES;
        _scroll.documentView = _list;
        _empty = line(13,NSFontWeightMedium);
        _empty.alignment = NSTextAlignmentCenter;
        _empty.textColor = NSColor.secondaryLabelColor;
        _clear = [NSButton buttonWithTitle:@"Clear filters" target:self action:@selector(clearFilter:)];
        _reconnect = [NSButton buttonWithTitle:@"Reconnect" target:self action:@selector(reconnectAccount:)];
        _reconnect.accessibilityLabel = @"Reconnect";
        _reconnect.hidden = YES;
        for (NSView *v in @[_heading,_reconnect,_compose,_search,_filter,_scroll,_empty,_clear]) [_browser addSubview:v];
        [self addSubview:_navigation];
    }
    return self;
}
- (BOOL)isFlipped { return YES; }
- (void)setListOnly:(BOOL)listOnly {
    if (_listOnly == listOnly) return;
    _listOnly = listOnly;
    self.needsLayout = YES;
}
- (void)layout {
    [super layout];
    CGFloat width = self.bounds.size.width;
    _browser.frame = self.bounds;
    _page.frame = NSMakeRect(0,0,width,MAX(1,NSHeight(self.bounds)-OTTabHeight-2*OTTabInset));
    _heading.frame = NSMakeRect((width-100)/2,11,100,22);
    _reconnect.hidden = !_reconnect.enabled || !_listOnly;
    _reconnect.frame = NSMakeRect(width-116,7,108,30);
    _heading.hidden = !_reconnect.hidden && width < 340;
    _compose.hidden = !_reconnect.hidden;
    _compose.frame = NSMakeRect(width-44,5,36,34);
    CGFloat top = 46;
    _global.frame = _search.frame = NSMakeRect(12,top,width-24,28);
    _filter.frame = NSMakeRect(OTTabInset,NSMaxY(_search.frame)+6,width-2*OTTabInset,OTFilterHeight);
    CGFloat listTop = NSMaxY(_filter.frame)+8;
    _saved.frame = NSMakeRect(18,listTop,width-36,35);
    if (!_saved.hidden) listTop += 35;
    CGFloat bar = MIN(300,width-2*OTTabInset);
    _navigation.frame = NSMakeRect(floor((width-bar)/2),NSHeight(self.bounds)-OTTabHeight-OTTabInset,bar,OTTabHeight);
    _scroll.frame = NSMakeRect(0,listTop,width,MAX(1,NSHeight(self.bounds)-listTop));
    _empty.frame = NSMakeRect(5,top+106,width-10,22);
    _clear.frame = NSMakeRect((width-126)/2,top+136,126,30);
}
- (void)drawRect:(NSRect)dirty {
    OTDrawPane(self,OTColor(0xF1F1F7,0x232329),0.78);
}
- (void)reconnectAccount:(id)sender { _emit(@"SignIn",0,@"",@""); }
- (void)newChat:(id)sender { _emit(@"OpenNewChat",0,@"",@""); }
- (void)navigate:(id)sender {
    NSInteger index = [sender tag];
    if (index < 0 || (index == _destination && index != 1 && !_page.showsChild)) return;
    _emit(@[@"TogglePeoplePanel",@"ShowConversation",@"ToggleStatusPanel"][index],0,@"",@"");
}
- (void)openSearch:(id)sender { _emit(@"OpenSearch",0,@"",@""); }
- (void)savedMessages:(id)sender { _emit(@"ToggleSavedPanel",0,@"",@""); }
- (void)scrollToTop { [_list scrollPoint:NSZeroPoint]; }
- (void)showFilter:(BOOL)filter {
    _search.hidden = !filter;
    _global.hidden = filter;
}
- (void)focusSearch {
    [self showFilter:YES];
    [self.window makeFirstResponder:_search];
    [_search.currentEditor selectAll:nil];
}
- (void)controlTextDidEndEditing:(NSNotification *)note {
    [self showFilter:_search.stringValue.length || !_global.enabled];
}
- (BOOL)clearSearch {
    if (!_search.stringValue.length) {
        if (!_search.currentEditor) return NO;
        [self.window makeFirstResponder:nil];
        return YES;
    }
    _search.stringValue = @"";
    [self searchChanged:nil];
    return YES;
}
- (NSNumber *)roomForCommand:(NSString *)command index:(NSInteger)index {
    NSArray *matches = _page.hidden ? nil : _page.matchingChats;
    NSArray *rows = matches ?: _rows;
    NSInteger count = rows.count, selected = _list.selectedRow;
    if (matches) {
        selected = -1;
        NSNumber *current = _list.selectedRow >= 0 && _list.selectedRow < (NSInteger)_rows.count
            ? _rows[_list.selectedRow][@"id"] : nil;
        for (NSInteger i = 0; i < count; i++)
            if ([rows[i][@"id"] isEqual:current]) { selected = i; break; }
    }
    NSInteger direction = index ? 1 : -1;
    if ([command isEqual:@"JumpRoomSlot"]) {
        for (NSDictionary *item in rows) if (item[@"id"] && index-- == 0) return item[@"id"];
        return nil;
    }
    if (selected < 0 && direction < 0) selected = 0;
    for (NSInteger step=1; step<=count; step++) {
        NSDictionary *item = rows[(count+selected+direction*step)%count];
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
- (CGFloat)tableView:(NSTableView *)tableView heightOfRow:(NSInteger)row { return _rows[row][@"section"] ? 27 : OTRoomHeight; }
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
    NSString *panel = model[@"panel"];
    BOOL left = OTInSidebar(panel);
    _browser.hidden = left;
    _page.hidden = !left;
    [_page apply:left || [model[@"signed_out"] boolValue] ? model : @{}];
    _reconnect.enabled = [model[@"reconnect"] boolValue];
    _compose.enabled = _global.enabled = ![model[@"recovering"] boolValue];
    if (!_page.showsChild)
        _destination = [panel isEqual:@"people"] ? 0 : [panel isEqual:@"status"] ? 2 : 1;
    _navigation.selected = _destination;
    _navigation.buttons.firstObject.enabled = _saved.enabled = ![model[@"recovering"] boolValue];
    NSString *query = model[@"search"];
    if (![_search.stringValue isEqual:query] && !_search.currentEditor) _search.stringValue = query;
    [self showFilter:query.length || _search.currentEditor || !_global.enabled];
    NSInteger tab = [model[@"filter_tab"] integerValue];
    _filter.control.selectedSegment = tab;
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
