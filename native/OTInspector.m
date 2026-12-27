#import "OTUI.h"

@interface OTInspectorDocument : NSView
@end

@implementation OTInspectorDocument
- (BOOL)isFlipped { return YES; }
@end

@interface OTInspectorButton : NSButton
@property(copy) NSString *event;
@property(copy) NSString *value;
@property(copy) NSString *extra;
@property(copy) NSString *confirmation;
@property unsigned long long number;
@end

@implementation OTInspectorButton
@end

@interface OTMessageResult : OTInspectorButton
@property(weak) NSView *previousResult;
@property(weak) OTMessageResult *nextResult;
@end

@implementation OTMessageResult
- (BOOL)acceptsFirstResponder { return YES; }
- (void)keyDown:(NSEvent *)event {
    if ([event.charactersIgnoringModifiers isEqual:@"\r"]) {
        [self performClick:nil];
        return;
    }
    if (event.keyCode == 125 || event.keyCode == 126) {
        NSView *next = event.keyCode == 125 ? _nextResult : _previousResult;
        if (next) {
            [self.window makeFirstResponder:next];
            [next scrollRectToVisible:next.bounds];
            return;
        }
    }
    [super keyDown:event];
}
@end

static NSAttributedString *OTResultPreview(NSString *preview, NSString *query, CGFloat width) {
    NSDictionary *base = @{NSFontAttributeName:[NSFont systemFontOfSize:13], NSForegroundColorAttributeName:NSColor.secondaryLabelColor};
    NSRange match = query.length ? [preview rangeOfString:query options:NSCaseInsensitiveSearch|NSDiacriticInsensitiveSearch] : NSMakeRange(NSNotFound,0);
    if (match.location == NSNotFound) return [[NSAttributedString alloc] initWithString:preview attributes:base];

    // Leave space for the matched word and the trailing symbol even in a narrow sidebar.
    if ([[preview substringToIndex:NSMaxRange(match)] sizeWithAttributes:base].width > width-48 && match.location) {
        NSUInteger start = match.location;
        while (start > 0) {
            NSRange cluster = [preview rangeOfComposedCharacterSequenceAtIndex:start-1];
            NSString *prefix = [preview substringWithRange:NSMakeRange(cluster.location,match.location-cluster.location)];
            if ([prefix sizeWithAttributes:base].width > width*.28) break;
            start = cluster.location;
        }
        NSRange space = [preview rangeOfCharacterFromSet:NSCharacterSet.whitespaceCharacterSet options:0 range:NSMakeRange(start,match.location-start)];
        if (space.location != NSNotFound) start = NSMaxRange(space);
        preview = [@"… " stringByAppendingString:[preview substringFromIndex:start]];
        match.location = match.location-start+2;
    }
    NSMutableAttributedString *line = [[NSMutableAttributedString alloc] initWithString:preview attributes:base];
    [line addAttributes:@{NSForegroundColorAttributeName:OTAccent(),NSFontAttributeName:[NSFont systemFontOfSize:13 weight:NSFontWeightBold]} range:match];
    return line;
}

static NSString *OTJoined(NSArray<NSString *> *parts) {
    NSMutableArray *visible = [NSMutableArray array];
    for (NSString *part in parts) if (part.length) [visible addObject:part];
    return [visible componentsJoinedByString:@" · "];
}

static BOOL OTFileLink(NSString *link) {
    if (![link hasPrefix:@"https://"] || [link lengthOfBytesUsingEncoding:NSUTF8StringEncoding] > 8192) return NO;
    NSMutableCharacterSet *invalid = [NSCharacterSet.whitespaceAndNewlineCharacterSet mutableCopy];
    [invalid formUnionWithCharacterSet:NSCharacterSet.controlCharacterSet];
    [invalid addCharactersInString:@"\"'<>\\`"];
    if ([link rangeOfCharacterFromSet:invalid].location != NSNotFound) return NO;
    NSURLComponents *url = [NSURLComponents componentsWithString:link];
    return url.host.length && !url.user && !url.password;
}

static const CGFloat OTInset = 16;

@interface OTInspector () <NSSearchFieldDelegate, NSTableViewDelegate, NSTableViewDataSource>
@end

@implementation OTInspector {
    OTEmit _emit;
    NSScrollView *_scroll;
    OTInspectorDocument *_body;
    NSTextField *_heading;
    OTSegmentBar *_tabs;
    NSTextField *_field;
    NSString *_changeEvent;
    NSString *_returnEvent;
    NSString *_fieldKey;
    NSString *_lastText;
    NSDictionary *_state;
    CGFloat _y, _bodyWidth;
    OTInspectorDocument *_searchHeader;
    NSBox *_line;
    NSBox *_edge;
    NSButton *_close;
    NSMutableDictionary *_positions;
    NSArray *_matches;
}

- (BOOL)isFlipped { return YES; }

- (instancetype)initWithEmit:(OTEmit)emit {
    self = [super initWithFrame:NSMakeRect(0, 0, 340, 500)];
    if (!self) return nil;
    _emit = [emit copy];
    _positions = [NSMutableDictionary dictionary];
    NSBox *edge = _edge = [[NSBox alloc] initWithFrame:NSMakeRect(0,0,1,NSHeight(self.bounds))];
    edge.boxType = NSBoxSeparator;
    edge.autoresizingMask = NSViewHeightSizable;
    [self addSubview:edge];
    _heading = [NSTextField labelWithString:@""];
    _heading.font = [NSFont systemFontOfSize:OTTitleSize weight:NSFontWeightSemibold];
    _heading.frame = NSMakeRect(50,18,240,22);
    _heading.alignment = NSTextAlignmentCenter;
    [self addSubview:_heading];

    NSButton *close = _close = [NSButton buttonWithImage:[NSImage imageWithSystemSymbolName:@"chevron.left"
                                                     accessibilityDescription:@"Close inspector"]
                                        target:self action:@selector(closePanel:)];
    close.frame = NSMakeRect(14, 13, 32, 32);
    close.bezelStyle = NSBezelStyleCircular;
    close.accessibilityLabel = @"Close inspector";
    close.toolTip = @"Back (Esc)";
    [NSWorkspace.sharedWorkspace.notificationCenter addObserver:self selector:@selector(refreshStyle:)
        name:NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification object:nil];
    [self refreshStyle:nil];
    [self addSubview:close];

    NSBox *line = _line = [[NSBox alloc] initWithFrame:NSMakeRect(OTInset, 57, 340 - 2 * OTInset, 1)];
    line.boxType = NSBoxSeparator;
    line.autoresizingMask = NSViewWidthSizable;
    [self addSubview:line];

    _scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(8, 58, 332, NSHeight(self.bounds) - 58 - 16)];
    _scroll.automaticallyAdjustsContentInsets = NO;
    _searchHeader = [OTInspectorDocument new];
    [self addSubview:_searchHeader];
    _scroll.hasVerticalScroller = YES;
    _scroll.drawsBackground = NO;
    _bodyWidth = 292;
    _body = [[OTInspectorDocument alloc] initWithFrame:NSMakeRect(0, 0, _bodyWidth + 2 * OTInset, 1)];
    _scroll.documentView = _body;
    [self addSubview:_scroll];
    return self;
}

- (void)setCompact:(BOOL)compact { _compact = compact; _edge.hidden = compact || _inSidebar; }
- (void)setInSidebar:(BOOL)inSidebar {
    _inSidebar = inSidebar;
    _edge.hidden = inSidebar || _compact;
    _close.image = [NSImage imageWithSystemSymbolName:inSidebar ? @"xmark" : @"chevron.left" accessibilityDescription:nil];
    if (inSidebar) {
        _close.bordered = NO;
        _close.contentTintColor = OTAccent();
    }
    _close.accessibilityLabel = inSidebar ? @"Close sidebar page" : @"Close inspector";
    self.needsLayout = YES;
}
- (void)setShowsChild:(BOOL)showsChild {
    if (_showsChild == showsChild) return;
    _showsChild = showsChild;
    _close.image = [NSImage imageWithSystemSymbolName:showsChild ? @"chevron.left" : @"xmark" accessibilityDescription:nil];
    _close.accessibilityLabel = showsChild ? @"Back" : @"Close sidebar page";
}
- (void)layout {
    [super layout];
    CGFloat width = NSWidth(self.bounds);
    CGFloat top = _inSidebar ? 46 : 58;
    CGFloat leading = _inSidebar ? 80 : 50;
    CGFloat titleWidth = MIN(MAX(1,width-leading-50),ceil(_heading.intrinsicContentSize.width)+6);
    _heading.frame = NSMakeRect(MAX(leading,floor((width-titleWidth)/2)),(top-22)/2,titleWidth,22);
    _close.frame = NSMakeRect(_inSidebar ? width-44 : 14,(top-32)/2,32,32);
    _line.frame = NSMakeRect(OTInset,top-1,MAX(1,width-2*OTInset),1);
    BOOL search = [_state[@"panel"] isEqual:@"search"];
    _line.hidden = search;
    _searchHeader.hidden = !search;
    _searchHeader.frame = NSMakeRect(0,top,width,OTFilterHeight+42);
    if (search) top += NSHeight(_searchHeader.frame);
    CGFloat inset = _inSidebar ? 0 : 8;
    _scroll.frame = NSMakeRect(inset,top,MAX(1,width-inset),MAX(1,NSHeight(self.bounds)-top-2*inset));
    CGFloat available = MAX(1,MIN(width-2*inset,_scroll.contentSize.width)-2*OTInset);
    if (_bodyWidth != available) {
        _bodyWidth = available;
        if (_state) [self renderBody];
    }
}
- (void)refreshStyle:(NSNotification *)note {
#if __MAC_OS_X_VERSION_MAX_ALLOWED >= 260000
    if (@available(macOS 26.0,*)) {
        _close.bezelStyle = OTUseGlass() ? NSBezelStyleGlass : NSBezelStyleCircular;
        _close.borderShape = NSControlBorderShapeCircle;
    }
#endif
}
- (void)focusField {
    if (!_field) return;
    [_field scrollRectToVisible:_field.bounds];
    [self.window makeFirstResponder:_field];
    [_field selectText:nil];
}
- (void)closePanel:(id)sender {
    if (_inSidebar) {
        _emit(@"Back",0,@"",@"");
        return;
    }
    NSString *action = @{
        @"tabs": @"ToggleTabsPanel", @"forward": @"CloseForward",
        @"schedule": @"ToggleSchedulePanel", @"manage": @"ToggleManagePanel", @"gif": @"ToggleGifPanel",
        @"file": @"CloseFilePreview", @"info": @"ToggleInfoPanel"
    }[_state[@"panel"] ?: @""];
    if (action) _emit(action, 0, @"", @"");
}

- (void)performButton:(OTInspectorButton *)button {
    if (!button.confirmation.length) {
        if ([button.event isEqual:_returnEvent] || [button.event isEqual:@"CreateScheduledDraft"]) _lastText = nil;
        _emit(button.event, button.number, button.value, button.extra);
        return;
    }
    NSAlert *alert = [NSAlert new];
    alert.messageText = button.confirmation;
    alert.alertStyle = NSAlertStyleWarning;
    [alert addButtonWithTitle:@"Cancel"];
    [alert addButtonWithTitle:button.title].hasDestructiveAction = YES;
    NSDictionary *context = _state;
    [alert beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse result) {
        if (result != NSAlertSecondButtonReturn || ![self->_state isEqual:context]) return;
        self->_emit(button.event, button.number, button.value, button.extra);
    }];
}

- (OTInspectorButton *)button:(NSString *)title event:(NSString *)event value:(NSString *)value {
    OTInspectorButton *b = [[OTInspectorButton alloc] initWithFrame:NSZeroRect];
    b.title = title;
    b.cell.lineBreakMode = NSLineBreakByTruncatingTail;
    b.toolTip = title;
    b.accessibilityLabel = title;
    b.bezelStyle = NSBezelStylePush;
    b.target = self;
    b.action = @selector(performButton:);
    b.event = event;
    b.value = value ?: @"";
    b.extra = @"";
    return b;
}

- (OTInspectorButton *)button:(NSString *)title event:(NSString *)event {
    return [self button:title event:event value:@""];
}

- (OTInspectorButton *)danger:(NSString *)title event:(NSString *)event value:(NSString *)value
                       prompt:(NSString *)prompt {
    OTInspectorButton *button = [self button:title event:event value:value];
    button.confirmation = prompt;
    button.hasDestructiveAction = YES;
    button.contentTintColor = NSColor.systemRedColor;
    return button;
}

- (void)buttons:(NSArray<OTInspectorButton *> *)buttons {
    CGFloat x = OTInset;
    for (OTInspectorButton *button in buttons) {
        CGFloat width = MIN(_bodyWidth, ceil(button.intrinsicContentSize.width) + 4);
        if (x + width > OTInset + _bodyWidth) {
            x = OTInset;
            _y += 32;
        }
        button.frame = NSMakeRect(x, _y, width, 32);
        [_body addSubview:button];
        x += width + 4;
    }
    _y += 39;
}

- (void)label:(NSString *)text heading:(BOOL)heading {
    if (!text.length) return;
    NSTextField *label = [NSTextField wrappingLabelWithString:text];
    label.font = heading ? [NSFont systemFontOfSize:13 weight:NSFontWeightSemibold] : [NSFont systemFontOfSize:13];
    label.textColor = heading ? NSColor.labelColor : NSColor.secondaryLabelColor;
    label.selectable = YES;
    label.lineBreakMode = NSLineBreakByWordWrapping;
    label.preferredMaxLayoutWidth = _bodyWidth;
    CGFloat height = ceil([label.cell cellSizeForBounds:NSMakeRect(0, 0, _bodyWidth, CGFLOAT_MAX)].height);
    label.frame = NSMakeRect(OTInset, _y, _bodyWidth, height + 2);
    [_body addSubview:label];
    _y += height + 7;
}

- (void)title:(NSString *)text { [self label:text heading:YES]; }
- (void)detail:(NSString *)text { [self label:text heading:NO]; }

- (void)separator {
    NSBox *line = [[NSBox alloc] initWithFrame:NSMakeRect(OTInset, _y + 4, _bodyWidth, 1)];
    line.boxType = NSBoxSeparator;
    [_body addSubview:line];
    _y += 18;
}

- (void)field:(NSString *)placeholder key:(NSString *)key event:(NSString *)event
       submit:(NSString *)submit title:(NSString *)title {
    _changeEvent = event;
    _returnEvent = submit;
    _fieldKey = key;
    if (!_field) {
        BOOL search = [key isEqual:@"server_search"] || [key isEqual:@"gif_query_field"];
        _field = search ? [NSSearchField new] : [NSTextField textFieldWithString:@""];
        if (!search) _field.bezelStyle = NSTextFieldRoundedBezel;
        _field.delegate = self;
        _field.usesSingleLineMode = YES;
        _field.lineBreakMode = NSLineBreakByTruncatingTail;
        [([key isEqual:@"server_search"] ? _searchHeader : _body) addSubview:_field];
    }
    _field.placeholderString = placeholder;
    [_field setAccessibilityLabel:placeholder];
    CGFloat width = _bodyWidth;
    if (title.length) {
        OTInspectorButton *button = [self button:title event:submit];
        CGFloat w = ceil(button.intrinsicContentSize.width) + 4;
        width -= w + 6;
        button.frame = NSMakeRect(OTInset + width + 6, _y - 2, w, 32);
        [_field.superview addSubview:button];
    }
    _field.frame = NSMakeRect(OTInset, _y, width, 28);
    _y += 40;
}

- (void)controlTextDidChange:(NSNotification *)note {
    if (note.object != _field || [(NSTextView *)_field.currentEditor hasMarkedText]) return;
    _lastText = _field.stringValue;
    _emit(_changeEvent, 0, _lastText, @"");
}

- (BOOL)control:(NSControl *)control textView:(NSTextView *)editor doCommandBySelector:(SEL)command {
    if (editor.hasMarkedText) return NO;
    if (command == @selector(cancelOperation:)) {
        [self closePanel:nil];
        return YES;
    }
    if (command == @selector(moveDown:)) {
        for (NSView *row in _body.subviews) {
            if (![row isKindOfClass:OTMessageResult.class]) continue;
            [row scrollRectToVisible:row.bounds];
            return [self.window makeFirstResponder:row];
        }
    }
    if (command == @selector(insertNewline:) && _returnEvent.length) {
        _lastText = nil;
        if ([_returnEvent isEqual:@"SelectRoom"]) {
            if (_matches.count) {
                _emit(@"SelectRoom",[_matches.firstObject[@"id"] unsignedLongLongValue],@"",@"");
                return YES;
            }
            NSBeep();
            return YES;
        }
        _emit(_returnEvent, 0, @"", @"");
        return YES;
    }
    return NO;
}

- (void)links:(NSString *)url title:(NSString *)title {
    if (![url length]) return;
    [self buttons:@[[self button:title event:@"OpenMsgUrl" value:url],
                    [self button:@"Copy link" event:@"CopyText" value:url]]];
}

- (void)selectSearchTab:(NSSegmentedControl *)sender {
    _emit(@"SetSearchTab", (sender.selectedSegment+2)%3, @"", @"");
    [self.window makeFirstResponder:_field];
}

- (void)messages:(NSArray *)items saved:(BOOL)saved {
    if (saved && !items.count && ![_state[@"loading"] boolValue]) [self detail:@"No saved messages yet."];
    NSString *query = saved ? @"" : [_state[@"server_search"] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    OTMessageResult *previous = nil;
    for (NSDictionary *item in items) {
        NSString *heading = OTJoined(@[item[@"title"] ?: @"", item[@"sender"] ?: @""]);
        NSString *preview = [item[@"preview"] stringByReplacingOccurrencesOfString:@"\n" withString:@" "] ?: @"";
        NSString *identifier = item[saved ? @"message_id" : @"id"];
        NSString *action = identifier.length ? @"Go to message" : @"Open conversation";
        OTMessageResult *jump = [[OTMessageResult alloc] initWithFrame:NSMakeRect(OTInset,_y,_bodyWidth,64)];
        jump.previousResult = previous ?: (saved ? nil : _field);
        previous.nextResult = jump;
        previous = jump;
        jump.event = @"JumpToHit";
        jump.value = item[saved ? @"chat_id" : @"chat"] ?: @"";
        jump.extra = identifier ?: @"";
        jump.target = self;
        jump.action = @selector(performButton:);
        jump.bordered = NO;
        jump.alignment = NSTextAlignmentLeft;
        jump.imagePosition = NSImageTrailing;
        jump.image = [NSImage imageWithSystemSymbolName:identifier.length ? @"arrow.turn.down.right" : @"chevron.right" accessibilityDescription:nil];
        jump.contentTintColor = OTAccent();
        jump.accessibilityLabel = action;
        jump.accessibilityValue = OTJoined(@[heading,preview]);
        jump.toolTip = OTJoined(@[action,heading,preview]);
        NSMutableParagraphStyle *style = [NSMutableParagraphStyle new];
        style.lineBreakMode = NSLineBreakByTruncatingTail;
        style.paragraphSpacing = 4;
        NSMutableAttributedString *text = [[NSMutableAttributedString alloc] initWithString:heading.length ? heading : action
            attributes:@{NSFontAttributeName:[NSFont systemFontOfSize:13 weight:NSFontWeightSemibold],NSForegroundColorAttributeName:NSColor.labelColor}];
        [text appendAttributedString:[[NSAttributedString alloc] initWithString:@"\n"]];
        [text appendAttributedString:OTResultPreview(preview,query,_bodyWidth)];
        [text addAttribute:NSParagraphStyleAttributeName value:style range:NSMakeRange(0,text.length)];
        jump.attributedTitle = text;
        [_body addSubview:jump];
        _y += 64;
        NSBox *line = [[NSBox alloc] initWithFrame:NSMakeRect(OTInset,_y,_bodyWidth,1)];
        line.boxType = NSBoxSeparator;
        [_body addSubview:line];
        _y++;
    }
}

- (NSInteger)numberOfRowsInTableView:(NSTableView *)table { return _matches.count; }
- (NSView *)tableView:(NSTableView *)table viewForTableColumn:(NSTableColumn *)column row:(NSInteger)row {
    OTRoomCell *cell = [table makeViewWithIdentifier:@"result" owner:self];
    if (!cell) {
        cell = [[OTRoomCell alloc] initWithFrame:NSMakeRect(0,0,_bodyWidth,OTRoomHeight)];
        cell.identifier = @"result";
    }
    [cell configure:_matches[row]];
    return cell;
}
- (void)tableViewSelectionDidChange:(NSNotification *)notification {
    NSTableView *table = notification.object;
    NSInteger row = table.selectedRow;
    if (row >= 0 && row < (NSInteger)_matches.count) _emit(@"SelectRoom",[_matches[row][@"id"] unsignedLongLongValue],@"",@"");
}
- (NSArray *)matchingChats {
    if (![_state[@"panel"] isEqual:@"search"] || [_state[@"search_tab"] integerValue] != 2) return nil;
    return _matches ?: @[];
}
- (void)search {
    NSInteger mode = [_state[@"search_tab"] integerValue];
    BOOL directory = mode == 1;
    if (!_tabs) {
        _tabs = [[OTSegmentBar alloc] initWithLabels:@[@"Chats", @"Messages", @"People"] target:self action:@selector(selectSearchTab:)];
        _tabs.control.accessibilityLabel = @"Search type";
        _tabs.control.segmentDistribution = NSSegmentDistributionFillEqually;
        [_searchHeader addSubview:_tabs];
    }
    _tabs.control.selectedSegment = (mode+1)%3;
    _y = 0;
    [self field:mode == 2 ? @"Search chats" : directory ? @"Search people" : @"Search messages"
            key:@"server_search" event:@"ServerSearchChange"
         submit:mode == 2 ? @"SelectRoom" : @"RunServerSearch" title:mode == 2 ? nil : @"Search"];
    _tabs.frame = NSMakeRect(OTInset,34,_bodyWidth,OTFilterHeight);
    _y = 0;
    if (mode == 2) {
        NSString *query = [_state[@"server_search"] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        NSMutableArray *matches = [NSMutableArray array];
        for (NSDictionary *room in _state[@"rooms"]) {
            if (query.length && ![room[@"title"] localizedCaseInsensitiveContainsString:query] &&
                ![room[@"topic"] localizedCaseInsensitiveContainsString:query] &&
                ![room[@"preview"] localizedCaseInsensitiveContainsString:query]) continue;
            [matches addObject:room];
        }
        _matches = matches;
        if (matches.count) {
            NSTableView *list = [[NSTableView alloc] initWithFrame:NSMakeRect(0,_y,_bodyWidth+2*OTInset,OTRoomHeight*matches.count)];
            list.headerView = nil;
            list.style = NSTableViewStylePlain;
            list.rowHeight = OTRoomHeight;
            list.intercellSpacing = NSZeroSize;
            list.backgroundColor = NSColor.clearColor;
            list.accessibilityLabel = @"Matching chats";
            NSTableColumn *column = [[NSTableColumn alloc] initWithIdentifier:@"chat"];
            column.resizingMask = NSTableColumnNoResizing;
            column.width = _bodyWidth + 2 * OTInset;
            list.columnAutoresizingStyle = NSTableViewNoColumnAutoresizing;
            [list addTableColumn:column];
            list.delegate = self;
            list.dataSource = self;
            [_body addSubview:list];
            [list reloadData];
            _y += OTRoomHeight*matches.count;
        } else {
            [self title:@"No matching chats"];
            [self buttons:@[[self button:@"Clear filters" event:@"ServerSearchChange"]]];
        }
        return;
    }
    if (![_state[@"search_complete"] boolValue]) {
        if (![_state[@"loading"] boolValue])
            [self detail:directory ? @"Find someone to start a one-on-one chat." : @"Search messages across Teams."];
        return;
    }
    NSArray *results = _state[directory ? @"people_hits" : @"search_hits"];
    if (!results.count) {
        [self title:@"No results"];
        [self buttons:@[[self button:@"Clear filters" event:@"ServerSearchChange"]]];
        return;
    }
    if (!directory) {
        [self messages:results saved:NO];
        return;
    }
    for (NSDictionary *p in results) {
        [self separator];
        [self title:p[@"name"]];
        [self detail:p[@"email"]];
        OTInspectorButton *start = [self button:@"Start chat" event:@"StartChatWith" value:p[@"id"]];
        start.extra = p[@"name"] ?: @"";
        [self buttons:@[start]];
    }
}

- (void)selectOption:(NSPopUpButton *)sender {
    NSString *value = sender.selectedItem.representedObject;
    _emit(value.length ? sender.identifier : @"ClearWorkLocation", 0, value ?: @"", @"");
}

- (void)options:(NSString *)label titles:(NSArray *)titles values:(NSArray *)values
         active:(NSString *)active event:(NSString *)event {
    [self title:label];
    NSPopUpButton *menu = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(OTInset, _y, _bodyWidth, 28) pullsDown:NO];
    [menu setAccessibilityLabel:label];
    [menu addItemsWithTitles:titles];
    for (NSUInteger i = 0; i < values.count; i++) [menu itemAtIndex:i].representedObject = values[i];
    NSUInteger index = [values indexOfObject:active ?: @""];
    [menu selectItemAtIndex:index == NSNotFound ? -1 : (NSInteger)index];
    menu.identifier = event;
    menu.target = self;
    menu.action = @selector(selectOption:);
    [_body addSubview:menu];
    _y += 40;
}

- (void)status {
    [self title:_state[@"account_label"]];
    [self detail:_state[@"status_detail"]];
    OTInspectorButton *sync = [self button:[_state[@"reconnect"] boolValue] ? @"Reconnect" : @"Sync" event:@"RefreshSession"];
    sync.enabled = ![_state[@"recovering"] boolValue] || [_state[@"reconnect"] boolValue];
    if ([_state[@"signed_out"] boolValue]) {
        [self buttons:@[[self button:@"Sign in" event:@"SignIn"], sync]];
    } else {
        [self buttons:@[sync, [self danger:@"Sign out" event:@"SignOut" value:@"" prompt:@"Sign out of Teams?"]]];
    }
    [self separator];
    [self options:@"Availability" titles:@[@"Available", @"Busy", @"Do not disturb", @"Away", @"Offline"]
           values:@[@"Available", @"Busy", @"DoNotDisturb", @"Away", @"Offline"]
           active:_state[@"own_availability"] event:@"SetOwnAvailability"];
    [self field:@"Set a status message" key:@"status_note_field" event:@"StatusNoteChange"
         submit:@"SaveOwnStatusNote" title:@"Save"];
    [self options:@"Work location" titles:@[@"No location", @"Office", @"Remote", @"Time off"]
           values:@[@"", @"Office", @"Remote", @"TimeOff"] active:_state[@"work_location"] event:@"SetWorkLocation"];
    [self separator];
    [self buttons:@[[self button:@"Meetings" event:@"ToggleMeetingsPanel"],[self button:@"Saved Messages" event:@"ToggleSavedPanel"],
                    [self button:[_state[@"dark_mode"] boolValue] ? @"Use light theme" : @"Use dark theme"
                           event:@"ToggleTheme"]]];
}

- (void)people {
    [self buttons:@[[self button:@"Find people" event:@"OpenNewChat"]]];
    [self field:@"Guest email" key:@"invite_email_field" event:@"InviteEmailChange" submit:@"InviteGuest" title:@"Invite"];
    NSDictionary *invite = _state[@"last_invitation"];
    if ([invite[@"email"] length]) {
        [self detail:[@"Invited " stringByAppendingString:invite[@"email"]]];
        [self links:invite[@"redeem_url"] title:@"Open invitation"];
    }
    NSDictionary *profile = _state[@"selected_profile"];
    if ([profile[@"display_name"] length] || [profile[@"email"] length]) {
        [self separator];
        [self title:profile[@"display_name"]];
        [self detail:profile[@"email"]];
        [self detail:OTJoined(@[profile[@"job_title"] ?: @"", profile[@"department"] ?: @"",
                                profile[@"company"] ?: @"", profile[@"office"] ?: @""])];
        for (NSString *phone in profile[@"phones"]) [self detail:phone];
    }
    [self separator];
    [self title:@"Contacts"];
    if (![_state[@"contacts_list"] count] && ![_state[@"loading"] boolValue]) [self detail:@"No contacts loaded."];
    for (NSDictionary *c in _state[@"contacts_list"]) {
        [self title:c[@"display_name"]];
        [self detail:OTJoined(@[c[@"email"] ?: @"", c[@"job_title"] ?: @""])];
        [self buttons:@[[self button:@"View profile" event:@"ViewPersonProfile" value:c[@"id"]],
                        [self button:@"Message" event:@"LookupPerson" value:[c[@"email"] length] ? c[@"email"] : c[@"display_name"]]]];
    }
}

- (void)meetings {
    [self field:@"Meeting subject" key:@"meeting_subject_field" event:@"MeetingSubjectChange"
         submit:@"CreateMeeting" title:@"Create 30 min"];
    NSDictionary *last = _state[@"last_meeting"];
    [self title:last[@"subject"]];
    [self links:last[@"join_web_url"] title:@"Join"];
    [self separator];
    [self title:@"Upcoming meetings"];
    if (![_state[@"calendar_events"] count] && ![_state[@"loading"] boolValue]) [self detail:@"No upcoming events."];
    for (NSDictionary *ev in _state[@"calendar_events"]) {
        NSDictionary *start = ev[@"start"];
        [self title:ev[@"subject"]];
        [self detail:OTJoined(@[start[@"date_time"] ?: @"", start[@"time_zone"] ?: @""])];
        [self links:ev[@"join_url"] title:@"Join"];
    }
}

- (void)tabs {
    [self field:@"Teams app ID" key:@"tab_app_field" event:@"TabAppChange" submit:@"AddChatTab" title:@"Add tab"];
    if (![_state[@"chat_tabs"] count] && ![_state[@"loading"] boolValue]) [self detail:@"No chat tabs."];
    for (NSDictionary *tab in _state[@"chat_tabs"]) {
        [self separator];
        [self title:tab[@"display_name"]];
        [self detail:tab[@"app_name"]];
        NSMutableArray *actions = [NSMutableArray array];
        if ([tab[@"web_url"] length]) [actions addObject:[self button:@"Open" event:@"OpenMsgUrl" value:tab[@"web_url"]]];
        NSString *prompt = [NSString stringWithFormat:@"Remove the tab “%@”?", tab[@"display_name"]];
        [actions addObject:[self danger:@"Remove" event:@"DeleteChatTab" value:tab[@"id"] prompt:prompt]];
        [self buttons:actions];
    }
}

- (void)forward {
    [self field:@"Optional note" key:@"forward_note" event:@"ForwardNoteChange" submit:nil title:nil];
    [self title:@"Send to"];
    if ([_state[@"rooms"] count] < 2) [self detail:@"No other conversations available."];
    for (NSDictionary *room in _state[@"rooms"]) {
        if ([room[@"index"] isEqual:_state[@"selected_room"]]) continue;
        [self separator];
        [self title:room[@"title"]];
        OTInspectorButton *send = [self button:@"Forward" event:@"ConfirmForward"];
        send.number = [room[@"id"] unsignedLongLongValue];
        [self buttons:@[send]];
    }
}

- (void)schedule:(BOOL)hasRoom {
    if (hasRoom) {
        [self field:@"Message to send later" key:@"schedule_field" event:@"ScheduleDraftFieldChange" submit:nil title:nil];
        OTInspectorButton *hour = [self button:@"In 1 hour" event:@"CreateScheduledDraft"];
        OTInspectorButton *day = [self button:@"In 24 hours" event:@"CreateScheduledDraft"];
        hour.number = 3600000;
        day.number = 86400000;
        [self buttons:@[hour, day]];
    }
    if (![_state[@"scheduled_drafts"] count] && ![_state[@"loading"] boolValue]) [self detail:@"No scheduled messages."];
    for (NSDictionary *draft in _state[@"scheduled_drafts"]) {
        [self separator];
        [self title:draft[@"content"]];
        NSDate *date = [NSDate dateWithTimeIntervalSince1970:[draft[@"send_at_ms"] doubleValue] / 1000.0];
        NSString *when = [NSDateFormatter localizedStringFromDate:date dateStyle:NSDateFormatterMediumStyle
                                                        timeStyle:NSDateFormatterShortStyle];
        [self detail:OTJoined(@[draft[@"room_title"] ?: draft[@"chat_id"] ?: @"", when])];
        [self buttons:@[[self danger:@"Delete" event:@"DeleteScheduledDraft" value:draft[@"id"]
                              prompt:@"Delete this scheduled message?"]]];
    }
}

- (void)manage {
    [self buttons:@[[self button:@"Mark unread" event:@"MarkUnread"]]];
    if ([_state[@"room_channel"] boolValue]) {
        [self detail:@"Rename, leave and delete are available for chats only."];
        return;
    }
    [self field:@"Group name" key:@"rename_field" event:@"RenameFieldChange" submit:@"ConfirmRenameGroup" title:@"Rename"];
    [self separator];
    NSString *room = _state[@"room_title"];
    [self buttons:@[[self danger:@"Leave" event:@"LeaveGroup" value:@""
                          prompt:[NSString stringWithFormat:@"Leave “%@”?", room]],
                    [self danger:@"Delete chat" event:@"DeleteCurrentChat" value:@""
                          prompt:[NSString stringWithFormat:@"Delete the chat “%@”?", room]]]];
}

- (void)gifs {
    [self detail:_state[@"gif_policy_label"]];
    [self field:@"Search GIFs" key:@"gif_query_field" event:@"GifQueryChange" submit:@"RunGifSearch" title:@"Search"];
    NSArray *results = _state[@"gif_results"];
    if (!results.count && ![_state[@"loading"] boolValue]) [self detail:@"Search for a GIF to send."];
    NSUInteger index = 0;
    for (NSDictionary *gif in results) {
        [self separator];
        [self title:[gif[@"title"] length] ? gif[@"title"] : @"GIF"];
        if ([gif[@"width"] integerValue] && [gif[@"height"] integerValue])
            [self detail:[NSString stringWithFormat:@"%@ × %@", gif[@"width"], gif[@"height"]]];
        NSMutableArray *actions = [NSMutableArray array];
        NSString *url = [gif[@"preview"] length] ? gif[@"preview"] : gif[@"src"];
        if (OTFileLink(url)) [actions addObject:[self button:@"Preview" event:@"OpenMsgUrl" value:url]];
        OTInspectorButton *send = [self button:@"Send" event:@"SendGif"];
        send.number = index++;
        [actions addObject:send];
        [self buttons:actions];
    }
}

- (void)file {
    [self title:_state[@"preview_file_name"]];
    NSString *mime = _state[@"preview_file_mime"];
    NSString *url = _state[@"preview_file_url"];
    if (OTFileLink(url)) [self links:url title:@"Open"];
    if ([_state[@"loading"] boolValue]) return;
    if ([_state[@"preview_file_error"] length]) {
        [self detail:_state[@"preview_file_error"]];
        return;
    }
    [self detail:mime];
    NSString *bytes = [NSString stringWithFormat:@"%@ bytes", _state[@"preview_file_bytes"]];
    if ([mime isEqual:@"text/plain"]) {
        NSString *text = _state[@"preview_file_text"] ?: @"";
        [self detail:[bytes stringByAppendingString:@" · UTF-8"]];
        [self buttons:@[[self button:@"Copy text" event:@"CopyText" value:text]]];
        NSRange range = [text rangeOfComposedCharacterSequencesForRange:NSMakeRange(0, MIN(1600, text.length))];
        [self detail:[text substringWithRange:range]];
        if (NSMaxRange(range) < text.length) [self detail:@"Preview shortened. Copy text includes the entire file."];
    } else if ([mime hasPrefix:@"image/"]) {
        [self detail:[bytes stringByAppendingString:@" · Signature verified"]];
    } else {
        [self detail:@"Preview supports text and image files."];
    }
}

- (void)info {
    [self buttons:@[[self button:@"Find in chat" event:@"Find"],[self button:@"Manage" event:@"ToggleManagePanel"]]];
    if (![_state[@"room_channel"] boolValue])
        [self buttons:@[[self button:@"Chat tabs" event:@"ToggleTabsPanel"],[self button:@"Scheduled" event:@"ToggleSchedulePanel"]]];
    for (NSString *section in @[@"Files",@"Links"]) {
        [self separator];
        [self title:section];
        BOOL found = NO;
        for (NSDictionary *message in [_state[@"messages"] reverseObjectEnumerator]) {
            if ([message[@"deleted"] boolValue]) continue;
            BOOL hasItem = NO;
            if ([section isEqual:@"Files"]) {
                for (NSDictionary *file in message[@"file_attachments"]) {
                    if (![file[@"url"] length]) continue;
                    [self detail:file[@"name"]];
                    OTInspectorButton *fileButton = [self button:@"Preview" event:@"OpenFilePreview" value:file[@"name"]];
                    fileButton.extra = file[@"url"];
                    [self buttons:@[fileButton]];
                    hasItem = YES;
                }
            } else if ([message[@"url"] length]) {
                [self detail:message[@"url"]];
                [self links:message[@"url"] title:@"Open link"];
                hasItem = YES;
            }
            if (hasItem) {
                OTInspectorButton *jump = [self button:@"Go to message" event:@"RevealMessage"];
                jump.number = [message[@"id"] unsignedLongLongValue];
                [self buttons:@[jump]];
                found = YES;
            }
        }
        if (!found) [self detail:@"None in loaded messages."];
    }
}

- (void)renderBody {
    NSString *panel = _state[@"panel"];
    NSDictionary *state = _state;
    BOOL hasRoom = [state[@"hasRoom"] boolValue];
    BOOL roomPanel = state[@"hasRoom"] != nil;
    for (NSView *view in _searchHeader.subviews.copy) if (view != _field && view != _tabs) [view removeFromSuperview];
    for (NSView *view in _body.subviews.copy) if (view != _field && view != _tabs) [view removeFromSuperview];
    _y = 16;
    if (roomPanel) [self title:hasRoom ? state[@"room_title"] : @"Select a conversation first."];
    if ([panel isEqual:@"search"]) [self search];
    if ([panel isEqual:@"info"] && hasRoom) [self info];
    if ([panel isEqual:@"status"]) [self status];
    if ([panel isEqual:@"people"]) [self people];
    if ([panel isEqual:@"meetings"]) [self meetings];
    if ([panel isEqual:@"tabs"] && hasRoom) [self tabs];
    if ([panel isEqual:@"forward"] && hasRoom) [self forward];
    if ([panel isEqual:@"schedule"]) [self schedule:hasRoom];
    if ([panel isEqual:@"manage"] && hasRoom) [self manage];
    if ([panel isEqual:@"gif"] && hasRoom) [self gifs];
    if ([panel isEqual:@"file"]) [self file];
    if ([panel isEqual:@"saved"]) [self messages:state[@"saved_entries"] saved:YES];
    if ([state[@"loading"] boolValue]) [self detail:@"Loading…"];
    [_body setFrameSize:NSMakeSize(_bodyWidth + 2 * OTInset, _y + 16)];
}

- (void)apply:(NSDictionary *)model {
    NSString *panel = model[@"panel"] ?: @"";
    NSDictionary *titles = @{
        @"search": @"Search", @"status": @"Account", @"people": @"People",
        @"meetings": @"Meetings", @"tabs": @"Chat tabs", @"forward": @"Forward message",
        @"schedule": @"Scheduled messages", @"manage": @"Manage conversation", @"gif": @"GIFs",
        @"file": @"File preview", @"saved": @"Saved Messages", @"info": @"Conversation Info"
    };
    BOOL roomPanel = [@[@"info", @"tabs", @"forward", @"schedule", @"manage", @"gif"] containsObject:panel];
    BOOL hasRoom = [model[@"selected_room"] unsignedIntegerValue] < [model[@"rooms"] count];
    BOOL switched = ![panel isEqual:_state[@"panel"]] ||
        (roomPanel && (![_state[@"room_id"] isEqual:model[@"room_id"]] ||
                       [_state[@"hasRoom"] boolValue] != hasRoom));
    if ([model[@"signed_out"] boolValue]) [_positions removeAllObjects];
    else if (switched && _state) _positions[_state[@"panel"]] = @(NSMinY(_scroll.documentVisibleRect));
    if (switched && (_state || panel.length)) {
        self.needsLayout = YES;
        _searchHeader.subviews = @[];
        _tabs = nil;
        _matches = nil;
        _field.delegate = nil;
        [_field removeFromSuperview];
        _field = nil;
        _fieldKey = nil;
        _lastText = nil;
    }
    if (!titles[panel]) {
        if (!_state) return;
        _state = nil;
        _body.subviews = @[];
        return;
    }
    NSDictionary *keys = @{
        @"info": @[@"messages"],
        @"search": @[@"rooms", @"server_search", @"search_tab", @"search_complete", @"search_hits", @"people_hits"],
        @"status": @[@"recovering", @"reconnect", @"account_label", @"status_detail", @"signed_out", @"dark_mode", @"own_availability", @"work_location"],
        @"people": @[@"last_invitation", @"contacts_list", @"selected_profile"],
        @"meetings": @[@"last_meeting", @"calendar_events"],
        @"tabs": @[@"chat_tabs"],
        @"forward": @[@"rooms", @"selected_room"],
        @"schedule": @[@"scheduled_drafts"],
        @"gif": @[@"gif_policy_label", @"gif_results"],
        @"file": @[@"preview_file_name", @"preview_file_url", @"preview_file_mime", @"preview_file_error",
                   @"preview_file_bytes", @"preview_file_text"],
        @"saved": @[@"saved_entries"]
    };
    NSMutableDictionary *state = [@{@"panel": panel, @"loading": model[@"loading"] ?: @NO} mutableCopy];
    for (NSString *key in keys[panel]) state[key] = model[key];
    if (roomPanel) {
        state[@"hasRoom"] = @(hasRoom);
        state[@"room_id"] = model[@"room_id"];
        state[@"room_title"] = model[@"room_title"];
        state[@"room_channel"] = model[@"room_channel"];
    }
    if (![_state isEqual:state]) {
        BOOL resetScroll = switched || ![state[@"search_tab"] ?: @0 isEqual:_state[@"search_tab"] ?: @0]
            || ![state[@"selected_profile"] ?: @{} isEqual:_state[@"selected_profile"] ?: @{}];
        _state = state;
        _heading.stringValue = titles[panel];
        [self renderBody];
        if (resetScroll || ([panel isEqual:@"search"] && _lastText))
            [_body scrollPoint:NSMakePoint(0,switched ? [_positions[panel] doubleValue] : 0)];
    }
    if (!_field) return;
    NSString *text = model[_fieldKey] ?: @"";
    if ([_lastText isEqual:text]) _lastText = nil;
    if (!_lastText && ![_field.stringValue isEqual:text] && ![(NSTextView *)_field.currentEditor hasMarkedText]) {
        _field.stringValue = text;
    }
    if (switched && (!_inSidebar || [panel isEqual:@"search"])) {
        __weak NSTextField *field = _field;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (field && !field.isHiddenOrHasHiddenAncestor) [field.window makeFirstResponder:field];
        });
    }
}

@end
