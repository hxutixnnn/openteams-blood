#import "OTUI.h"

@interface OTRoomCell : NSTableCellView
@property NSView *disc;
@property NSTextField *avatar, *name, *detail, *badge;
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
        _avatar = line(12, NSFontWeightSemibold);
        _avatar.alignment = NSTextAlignmentCenter;
        _avatar.textColor = NSColor.whiteColor;
        _disc = [NSView new];
        _disc.wantsLayer = YES;
        [_disc addSubview:_avatar];
        _disc.layer.cornerRadius = 16;
        _disc.layer.masksToBounds = YES;
        _name = line(13, NSFontWeightMedium);
        _detail = line(11, NSFontWeightRegular);
        _badge = line(11, NSFontWeightSemibold);
        _badge.alignment = NSTextAlignmentRight;
        for (NSView *field in @[_disc,_name,_detail,_badge]) [self addSubview:field];
    }
    return self;
}
- (void)setBackgroundStyle:(NSBackgroundStyle)style {
    [super setBackgroundStyle:style];
    BOOL selected = style == NSBackgroundStyleEmphasized;
    _name.textColor = selected ? NSColor.alternateSelectedControlTextColor : NSColor.labelColor;
    _detail.textColor = selected ? NSColor.alternateSelectedControlTextColor : NSColor.secondaryLabelColor;
    _badge.textColor = selected ? NSColor.alternateSelectedControlTextColor : NSColor.controlAccentColor;
}
- (void)configure:(NSDictionary *)room {
    NSArray *palette = @[NSColor.systemIndigoColor,NSColor.systemTealColor,NSColor.systemPinkColor,
                         NSColor.systemBlueColor,NSColor.systemPurpleColor,NSColor.systemGreenColor];
    NSString *title = room[@"title"];
    _disc.layer.backgroundColor = [palette[title.hash % palette.count] CGColor];
    _avatar.stringValue = [room[@"channel"] boolValue] ? @"#" : room[@"initials"];
    _disc.layer.cornerRadius = [room[@"channel"] boolValue] ? 8 : 16;
    _name.stringValue = title;
    BOOL draft = [room[@"draft"] boolValue];
    NSString *preview = [room[@"preview"] length] ? room[@"preview"] : room[@"topic"];
    _detail.stringValue = draft ? @"Draft" : [preview stringByReplacingOccurrencesOfString:@"\n" withString:@" "];
    NSInteger count = [room[@"unread"] integerValue];
    _badge.stringValue = count ? [room[@"unread"] stringValue] : ([room[@"muted"] boolValue] ? @"Muted" : @"");
    _name.font = [NSFont systemFontOfSize:13 weight:count ? NSFontWeightBold : NSFontWeightMedium];
    self.toolTip = [NSString stringWithFormat:@"%@  %@",title,room[@"availability"]];
    self.accessibilityLabel = [NSString stringWithFormat:@"%@, %@, %ld unread",title,_detail.stringValue,(long)count];
    self.needsLayout = YES;
}
- (void)layout {
    [super layout];
    CGFloat width = NSWidth(self.bounds);
    CGFloat badge = _badge.stringValue.length ? _badge.intrinsicContentSize.width + 7 : 0;
    _disc.frame = NSMakeRect(3,8,32,32);
    _avatar.frame = NSMakeRect(0,8,32,16);
    _name.frame = NSMakeRect(43,6,MAX(1,width-47-badge),18);
    _badge.frame = NSMakeRect(width-4-badge,7,badge,17);
    _detail.frame = NSMakeRect(43,25,MAX(1,width-47),17);
}
- (BOOL)isFlipped { return YES; }
@end

@interface OTSidebar () <NSTableViewDataSource,NSTableViewDelegate,NSSearchFieldDelegate>
@property (copy) OTEmit emit;
@property NSSearchField *search;
@property NSSegmentedControl *filter;
@property NSScrollView *scroll;
@property NSTableView *list;
@property NSTextField *empty;
@property NSButton *clear;
@property NSArray *rows;
@property BOOL applying;
@end

@implementation OTSidebar
- (instancetype)initWithEmit:(OTEmit)emit {
    if ((self = [super initWithFrame:NSMakeRect(0,0,280,700)])) {
        _emit = [emit copy];
        _search = [NSSearchField new];
        _search.placeholderString = @"Filter conversations";
        _search.accessibilityLabel = @"Filter conversations";
        _search.delegate = self;
        _search.target = self;
        _search.action = @selector(searchChanged:);
        _filter = [NSSegmentedControl segmentedControlWithLabels:@[@"All",@"Unread",@"Chats",@"Channels"]
            trackingMode:NSSegmentSwitchTrackingSelectOne target:self action:@selector(filterChanged:)];
        _filter.controlSize = NSControlSizeSmall;
        _filter.segmentDistribution = NSSegmentDistributionFill;
        _filter.accessibilityLabel = @"Conversation type";
        _list = [[NSTableView alloc] initWithFrame:self.bounds];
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
        for (NSView *v in @[_search,_filter,_scroll,_empty,_clear]) [self addSubview:v];
    }
    return self;
}
- (BOOL)isFlipped { return YES; }
- (void)layout {
    [super layout];
    CGFloat width = self.bounds.size.width;
    CGFloat top = self.safeAreaInsets.top + 14;
    _search.frame = NSMakeRect(12,top,width-24,28);
    _filter.frame = NSMakeRect(10,NSMaxY(_search.frame)+8,width-20,24);
    CGFloat listTop = NSMaxY(_filter.frame)+8;
    _scroll.frame = NSMakeRect(0,listTop,width,MAX(1,NSHeight(self.bounds)-listTop-14));
    _empty.frame = NSMakeRect(5,top+106,width-10,22);
    _clear.frame = NSMakeRect((width-126)/2,top+136,126,30);
}
- (void)focusSearch { [self.window makeFirstResponder:_search]; }
- (void)controlTextDidChange:(NSNotification *)note { [self searchChanged:_search]; }
- (void)searchChanged:(id)sender {
    if (!_applying && ![(NSTextView *)_search.currentEditor hasMarkedText])
        _emit(@"SearchChange",0,_search.stringValue,@"");
}
- (void)filterChanged:(id)sender { _emit(@"SetFilter",_filter.selectedSegment,@"",@""); }
- (void)clearFilter:(id)sender {
    _search.stringValue = @"";
    _emit(@"SearchChange",0,@"",@"");
    _emit(@"SetFilter",0,@"",@"");
}
- (void)section:(NSButton *)sender { _emit(@"ToggleSection",sender.tag,@"",@""); }
- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView { return _rows.count; }
- (CGFloat)tableView:(NSTableView *)tableView heightOfRow:(NSInteger)row { return _rows[row][@"section"] ? 27 : 48; }
- (BOOL)tableView:(NSTableView *)tableView shouldSelectRow:(NSInteger)row { return !_rows[row][@"section"]; }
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
    NSInteger row = _list.selectedRow;
    if (!_applying && row >= 0 && row < (NSInteger)_rows.count && _rows[row][@"index"])
        _emit(@"SelectRoom",[_rows[row][@"id"] unsignedLongLongValue],@"",@"");
}
- (void)apply:(NSDictionary *)model {
    _applying = YES;
    NSString *query = model[@"search"];
    if (![_search.stringValue isEqual:query] && !_search.currentEditor) _search.stringValue = query;
    NSInteger tab = [model[@"filter_tab"] integerValue];
    _filter.selectedSegment = tab;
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
        [rows addObject:@{@"section":@(i),@"title":titles[i],@"closed":closed}];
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
