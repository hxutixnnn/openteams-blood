#import "OTUI.h"

@interface OTRoomRow : NSTableRowView
@end
@implementation OTRoomRow
- (NSBackgroundStyle)interiorBackgroundStyle {
    return self.selected ? NSBackgroundStyleEmphasized : NSBackgroundStyleNormal;
}
- (void)drawSelectionInRect:(NSRect)dirtyRect {
    [OTSelection() setFill];
    [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds,10,1) xRadius:13 yRadius:13] fill];
}
@end

@interface OTRoomCell ()
@property OTAvatar *avatar;
@property NSImageView *presence, *mute;
@property NSTextField *name, *detail, *badge, *time;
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
        _avatar = [OTAvatar new];
        _mute = [NSImageView new];
        _mute.image = [NSImage imageWithSystemSymbolName:@"bell.slash.fill" accessibilityDescription:@"Muted"];
        _presence = [NSImageView new];
        _presence.wantsLayer = YES;
        _presence.layer.cornerRadius = 7;
        _presence.imageScaling = NSImageScaleProportionallyUpOrDown;
        _name = line(14, NSFontWeightSemibold);
        _detail = line(13, NSFontWeightRegular);
        _badge = line(11, NSFontWeightSemibold);
        _badge.alignment = NSTextAlignmentCenter;
        _badge.wantsLayer = YES;
        _badge.layer.cornerRadius = 9;
        _badge.layer.masksToBounds = YES;
        _time = line(11,NSFontWeightRegular);
        _time.alignment = NSTextAlignmentRight;
        for (NSView *field in @[_avatar,_presence,_name,_mute,_detail,_badge,_time]) [self addSubview:field];
    }
    return self;
}
- (void)setBackgroundStyle:(NSBackgroundStyle)style {
    [super setBackgroundStyle:style];
    BOOL selected = style == NSBackgroundStyleEmphasized;
    [self updateLayerColors:selected];
    _name.textColor = selected ? NSColor.whiteColor : NSColor.labelColor;
    _mute.contentTintColor = _time.textColor = selected ? NSColor.whiteColor : OTSecondary();
    _detail.textColor = selected ? [NSColor.whiteColor colorWithAlphaComponent:.91] : _draft ? NSColor.systemRedColor : OTSecondary();
    _badge.textColor = selected ? OTRGB(0x304291) : OTColor(0xFFFFFF,0x232C51);
    self.needsDisplay = YES;
}
- (void)viewDidChangeEffectiveAppearance {
    [super viewDidChangeEffectiveAppearance];
    [self updateLayerColors:self.backgroundStyle == NSBackgroundStyleEmphasized];
}
- (void)updateLayerColors:(BOOL)selected {
    [self.effectiveAppearance performAsCurrentDrawingAppearance:^{
        self.presence.layer.backgroundColor = (selected ? OTSelection() : OTSidebarColor()).CGColor;
        self.badge.layer.backgroundColor = self.unread ? (selected ? NSColor.whiteColor : OTAccent()).CGColor : nil;
    }];
}
- (void)configure:(NSDictionary *)room {
    NSString *title = room[@"title"];
    [_avatar configure:title initials:room[@"initials"] channel:[room[@"channel"] boolValue]];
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
    _mute.hidden = ![room[@"muted"] boolValue];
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
    _badge.stringValue = count ? [room[@"unread"] stringValue] : @"";
    [self setBackgroundStyle:self.backgroundStyle];
    self.toolTip = [NSString stringWithFormat:@"%@  %@",title,room[@"availability"] ?: @""];
    self.accessibilityLabel = [NSString stringWithFormat:@"%@, %@, %ld unread%@",title,_detail.stringValue,(long)count,_mute.hidden ? @"" : @", muted"];
    self.needsLayout = YES;
}
- (void)layout {
    [super layout];
    CGFloat left = _contentInset, right = NSWidth(self.bounds)-_contentInset;
    CGFloat width = right-left;
    CGFloat badge = _badge.stringValue.length ? MAX(19,_badge.intrinsicContentSize.width+8) : 0;
    CGFloat time = _time.stringValue.length ? MIN(width*.36,ceil([_time.stringValue sizeWithAttributes:@{NSFontAttributeName:_time.font}].width)+9) : 0;
    _avatar.frame = NSMakeRect(left+2,8,44,44);
    _presence.frame = NSMakeRect(left+33,38,14,14);
    CGFloat name = MAX(1,width-64-time-(_mute.hidden ? 0 : 17));
    _name.frame = NSMakeRect(left+54,9,name,19);
    _mute.frame = NSMakeRect(left+58+MIN(name,ceil(_name.intrinsicContentSize.width)),12,13,13);
    _time.frame = NSMakeRect(right-6-time,11,time,16);
    _badge.frame = NSMakeRect(right-6-badge,31,badge,18);
    _detail.frame = NSMakeRect(left+54,31,MAX(1,width-64-badge),19);
}
- (BOOL)isFlipped { return YES; }
- (void)drawRect:(NSRect)dirty {
    [super drawRect:dirty];
    if (self.backgroundStyle == NSBackgroundStyleEmphasized) return;
    [[NSColor.separatorColor colorWithAlphaComponent:.12] setFill];
    NSRectFillUsingOperation(NSMakeRect(_contentInset+56,NSHeight(self.bounds)-.5,MAX(0,NSWidth(self.bounds)-2*_contentInset-64),.5),NSCompositingOperationSourceOver);
}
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

@interface OTTabCell : NSButtonCell
@end

@implementation OTTabCell
// Filled and outline symbols have different metrics. Keep the label on the same baseline.
- (NSRect)drawTitle:(NSAttributedString *)title withFrame:(NSRect)frame inView:(NSView *)view {
    frame.origin.y = 27;
    frame.size.height = 14;
    return [super drawTitle:title withFrame:frame inView:view];
}
- (void)drawImage:(NSImage *)image withFrame:(NSRect)frame inView:(NSView *)view {
    frame.origin.y = round(15-NSHeight(frame)/2);
    [super drawImage:image withFrame:frame inView:view];
}
@end

@implementation OTGlassBackground
- (void)drawRect:(NSRect)dirty {
    CGFloat r = NSHeight(self.bounds)/2;
    NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds,.5,.5) xRadius:r yRadius:r];
    [OTGlassFill() setFill];
    [path fill];
    [OTGlassEdge() setStroke];
    [path stroke];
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
        NSMutableArray *buttons = [NSMutableArray array];
        for (NSInteger i=0; i<3; i++) {
            NSButton *b = [NSButton new];
            b.cell = [[OTTabCell alloc] initTextCell:names[i]];
            b.target = target;
            b.action = @selector(navigate:);
            b.bordered = NO;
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
            glass.contentView = [[OTGlassBackground alloc] initWithFrame:self.bounds];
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
    if (!OTMotionEnabled() || NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast)
        [_indicator.layer removeAnimationForKey:@"ot.navigation"];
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
            self.material.layer.backgroundColor = OTControlFill().CGColor;
            self.material.layer.borderColor = (strong ? NSColor.labelColor : NSColor.separatorColor).CGColor;
        }
        NSColor *selected = OTAccent();
        self.indicator.layer.backgroundColor = strong ? NSColor.labelColor.CGColor : [OTAccent() colorWithAlphaComponent:0.13].CGColor;
        NSArray *icons = @[@"person.2",@"bubble.left.and.bubble.right",@"gearshape"];
        NSImageSymbolConfiguration *config = [NSImageSymbolConfiguration configurationWithPointSize:17 weight:NSFontWeightMedium];
        for (NSButton *b in self.buttons) {
            BOOL active = b.tag == self.selected;
            NSString *name = active ? [icons[b.tag] stringByAppendingString:@".fill"] : icons[b.tag];
            b.image = [[NSImage imageWithSystemSymbolName:name accessibilityDescription:nil] imageWithSymbolConfiguration:config];
            NSColor *ink = active ? (strong ? NSColor.textBackgroundColor : selected) : OTSecondary();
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
    BOOL adjacent = labs(index-_selected) == 1;
    CGFloat from = NSMidX(_indicator.frame);
    if ([_indicator.layer animationForKey:@"ot.navigation"] && _indicator.layer.presentationLayer)
        from = CGRectGetMidX(_indicator.layer.presentationLayer.frame);
    _selected = index;
    _indicator.frame = [self slot:index];
    [self updateColors];
    CGFloat delta = from-NSMidX(_indicator.frame);
    // Skipping a tab must not briefly highlight it.
    BOOL animate = OTMotionEnabled() && !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast;
    OTApplyMotion(_indicator,adjacent ? delta : copysign(18,delta),adjacent,animate);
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

@interface OTSearchButton : NSButton
@end
@implementation OTSearchButton
- (void)drawRect:(NSRect)dirty {
    NSBezierPath *background = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds,.5,.5) xRadius:15 yRadius:15];
    [(self.highlighted ? [OTAccent() colorWithAlphaComponent:.15] : OTColor(0xF0F2F7,0x303645)) setFill];
    [background fill];
    if (NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast) {
        [NSColor.labelColor setStroke];
        [background stroke];
    }
    CGFloat inset = MAX(0,floor((NSWidth(self.bounds)-self.cell.cellSize.width)/2));
    [self.cell drawInteriorWithFrame:NSInsetRect(self.bounds,inset,0) inView:self];
}
@end

@interface OTSidebarPanel : NSView
@end

@implementation OTSidebarPanel
- (NSView *)hitTest:(NSPoint)point { return nil; }
- (BOOL)wantsUpdateLayer { return YES; }
- (void)viewDidChangeBackingProperties {
    [super viewDidChangeBackingProperties];
    self.needsDisplay = YES;
}
#if __MAC_OS_X_VERSION_MAX_ALLOWED >= 270000
- (NSViewCornerConfiguration *)cornerConfiguration API_AVAILABLE(macos(27.0)) {
    return [NSViewCornerConfiguration configurationWithUniformRadius:NSViewCornerRadius.containerConcentricRadius];
}
- (void)viewDidChangeEffectiveCornerRadii API_AVAILABLE(macos(27.0)) {
    [super viewDidChangeEffectiveCornerRadii];
    self.needsDisplay = YES;
}
#endif
- (CGFloat)panelRadius {
#if __MAC_OS_X_VERSION_MAX_ALLOWED >= 270000
    if (@available(macOS 27.0,*)) {
        CGFloat radius = self.effectiveCornerRadii.topLeft;
        if (radius > 0) return radius;
    }
#endif
    // Keep the same inset when AppKit doesn't supply a rounded container.
    if (@available(macOS 26.0,*)) return 16 - OTSidebarInset;
    return 10 - OTSidebarInset;
}
- (void)updateLayer {
    BOOL contrast = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    self.layer.cornerRadius = self.panelRadius;
    self.layer.backgroundColor = (OTUseGlass() ? [OTSidebarColor() colorWithAlphaComponent:.9] : OTSidebarColor()).CGColor;
    self.layer.borderWidth = contrast ? 1 : 1/MAX(1,self.window.backingScaleFactor);
    self.layer.borderColor = (contrast ? NSColor.labelColor : [NSColor.separatorColor colorWithAlphaComponent:.13]).CGColor;
}
@end

@interface OTSidebar () <NSTableViewDataSource,NSTableViewDelegate,NSSearchFieldDelegate>
@property OTSidebarPanel *panel;
@property (copy) OTEmit emit;
@property OTChatBrowser *browser;
@property NSSearchField *search;
@property OTSegmentBar *filter;
@property OTTabBar *navigation;
@property NSInteger destination;
@property NSTextField *heading, *notice;
@property(copy) NSString *lookupNotice, *status;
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
        _panel = [OTSidebarPanel new];
        _panel.wantsLayer = YES;
        [self addSubview:_panel];
        _browser = [OTChatBrowser new];
        [self addSubview:_browser];
        _page = [[OTInspector alloc] initWithEmit:emit];
        _page.inSidebar = YES;
        _page.hidden = YES;
        [self addSubview:_page];
        _notice = [NSTextField wrappingLabelWithString:@""];
        _notice.font = [NSFont systemFontOfSize:12 weight:NSFontWeightMedium];
        _notice.accessibilityLabel = @"Status";
        _notice.textColor = OTSecondary();
        _notice.selectable = YES;
        _notice.hidden = YES;
        [self addSubview:_notice];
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
        _global = [OTSearchButton buttonWithTitle:@"  Search Teams (⌘K)" target:self action:@selector(openSearch:)];
        _global.image = [NSImage imageWithSystemSymbolName:@"magnifyingglass" accessibilityDescription:nil];
        _global.imagePosition = NSImageLeading;
        _global.bordered = NO;
        _global.accessibilityLabel = @"Search Teams";
        _global.toolTip = @"Search Teams (⌘K)";
        _global.contentTintColor = OTSecondary();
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
        _saved.font = [NSFont systemFontOfSize:13 weight:NSFontWeightMedium];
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
    _page.compact = listOnly;
    self.needsLayout = YES;
}
- (void)layout {
    [super layout];
    CGFloat width = self.bounds.size.width;
    _panel.frame = NSInsetRect(self.bounds,OTSidebarInset,OTSidebarInset);
    _panel.needsDisplay = YES;
    // In a single pane, chat warnings need a home alongside the current lookup's feedback.
    NSString *status = _listOnly ? _status : @"";
    BOOL both = _lookupNotice.length && status.length;
    NSString *text = both ? [NSString stringWithFormat:@"%@\n%@",_lookupNotice,status] :
        (_lookupNotice.length ? _lookupNotice : status);
    NSInteger lines = both ? 4 : 2;
    if (![_notice.stringValue isEqual:text] || _notice.maximumNumberOfLines != lines) {
        _notice.maximumNumberOfLines = lines;
        NSMutableParagraphStyle *paragraph = [NSMutableParagraphStyle new];
        paragraph.alignment = NSTextAlignmentCenter;
        paragraph.lineBreakStrategy = NSLineBreakStrategyPushOut;
        paragraph.paragraphSpacing = both ? 6 : 0;
        _notice.attributedStringValue = [[NSAttributedString alloc] initWithString:text ?: @"" attributes:@{
            NSFontAttributeName:_notice.font, NSForegroundColorAttributeName:_notice.textColor,
            NSParagraphStyleAttributeName:paragraph
        }];
        _notice.toolTip = text;
    }
    _notice.hidden = !text.length;
    CGFloat noticeWidth = MAX(1,width-32);
    CGFloat noticeHeight = _notice.hidden ? 0 : ceil([_notice.cell cellSizeForBounds:NSMakeRect(0,0,noticeWidth,CGFLOAT_MAX)].height);
    CGFloat contentHeight = NSHeight(self.bounds)-(_notice.hidden ? 0 : noticeHeight+8);
    _browser.frame = self.bounds;
    _page.frame = NSMakeRect(0,0,width,MAX(1,contentHeight-OTTabHeight-2*OTTabInset));
    _notice.frame = NSMakeRect(16,NSMaxY(_page.frame)+6,noticeWidth,noticeHeight);
    _heading.frame = NSMakeRect((width-100)/2,(OTTitlebarHeight-22)/2+2,100,22);
    _reconnect.hidden = !_reconnect.enabled || !_listOnly;
    _reconnect.frame = NSMakeRect(width-116,(OTTitlebarHeight-30)/2,108,30);
    _heading.hidden = !_reconnect.hidden && width < 340;
    _compose.hidden = !_reconnect.hidden;
    _compose.frame = NSMakeRect(width-46,(OTTitlebarHeight-34)/2,36,34);
    CGFloat top = 46, margin = OTSidebarInset + OTChatMargin;
    _global.frame = _search.frame = NSMakeRect(margin,top,width-2*margin,30);
    _filter.frame = NSMakeRect(margin,NSMaxY(_search.frame)+4,width-2*margin,OTFilterHeight);
    CGFloat listTop = NSMaxY(_filter.frame)+3;
    _saved.hidden = _search.stringValue.length || _filter.control.selectedSegment>0 || (!_saved.enabled && !_notice.hidden);
    _saved.frame = NSMakeRect(18,listTop,width-36,30);
    if (!_saved.hidden) listTop += 30;
    CGFloat bar = MIN(300,width-2*margin);
    _navigation.frame = NSMakeRect(floor((width-bar)/2),NSHeight(self.bounds)-OTTabHeight-16,bar,OTTabHeight);
    _scroll.frame = NSInsetRect(NSMakeRect(0,listTop,width,MAX(1,contentHeight-listTop-8)),OTSidebarInset+1,0);
    OTScrollEdges(_scroll,8,OTEdgeFade,OTTabHeight+OTTabInset);
    _empty.frame = NSMakeRect(OTSidebarInset,top+106,width-2*OTSidebarInset,22);
    _clear.frame = NSMakeRect((width-126)/2,top+136,126,30);
}
- (void)drawRect:(NSRect)dirty {
    OTDrawPane(self,OTCanvas(),.95);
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
- (NSView *)currentContent { return _page.hidden ? _browser : _page; }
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
- (CGFloat)tableView:(NSTableView *)tableView heightOfRow:(NSInteger)row { return _rows[row][@"section"] ? 24 : OTRoomHeight; }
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
        button.font = [NSFont systemFontOfSize:12 weight:NSFontWeightMedium];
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
    if (left != _browser.hidden) [self.currentContent.layer removeAnimationForKey:@"ot.navigation"];
    _browser.hidden = left;
    _page.hidden = !left;
    _lookupNotice = left ? model[@"lookup_notice"] ?: @"" : @"";
    _status = model[@"status_banner"] ?: @"";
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
