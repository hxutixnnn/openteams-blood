#import "OTUI.h"

@implementation OTPresenceBadge
- (BOOL)isOpaque { return NO; }
- (NSView *)hitTest:(NSPoint)point { return nil; }
- (void)drawRect:(NSRect)dirty {
    if (!_availability.length) return;
    NSColor *ring = _ringColor ?: (_selectedRow ? OTSelection() : OTSidebarColor());
    [ring setFill];
    [[NSBezierPath bezierPathWithOvalInRect:self.bounds] fill];
    CGFloat inset = NSWidth(self.bounds) >= 13.0 ? 2.0 : 1.5;
    NSRect dot = NSInsetRect(self.bounds,inset,inset);
    CGFloat s = NSWidth(dot);
    if ([_availability isEqual:@"Available"] || [_availability isEqual:@"AvailableIdle"]) {
        [OTColor(0x1E9E56,0x2DC76D) setFill];
        [[NSBezierPath bezierPathWithOvalInRect:dot] fill];
        NSBezierPath *check = [NSBezierPath bezierPath];
        [check moveToPoint:NSMakePoint(NSMinX(dot)+s*0.24,NSMinY(dot)+s*0.48)];
        [check lineToPoint:NSMakePoint(NSMinX(dot)+s*0.44,NSMinY(dot)+s*0.28)];
        [check lineToPoint:NSMakePoint(NSMinX(dot)+s*0.78,NSMinY(dot)+s*0.72)];
        check.lineWidth = MAX(1.1,s*0.15);
        check.lineCapStyle = NSLineCapStyleRound;
        check.lineJoinStyle = NSLineJoinStyleRound;
        [NSColor.whiteColor setStroke];
        [check stroke];
    } else if ([_availability isEqual:@"Busy"] || [_availability isEqual:@"BusyIdle"] || [_availability isEqual:@"DoNotDisturb"]) {
        [OTColor(0xD93845,0xF0525E) setFill];
        [[NSBezierPath bezierPathWithOvalInRect:dot] fill];
        if ([_availability isEqual:@"DoNotDisturb"]) {
            [NSColor.whiteColor setFill];
            CGFloat barW = s*0.56;
            CGFloat barH = MAX(1.3,s*0.18);
            [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(NSMidX(dot)-barW/2,NSMidY(dot)-barH/2,barW,barH) xRadius:barH/2 yRadius:barH/2] fill];
        }
    } else if ([_availability isEqual:@"Away"] || [_availability isEqual:@"BeRightBack"]) {
        [OTColor(0xE08B1A,0xF2A93B) setFill];
        [[NSBezierPath bezierPathWithOvalInRect:dot] fill];
        NSBezierPath *hands = [NSBezierPath bezierPath];
        [hands moveToPoint:NSMakePoint(NSMidX(dot),NSMinY(dot)+s*0.76)];
        [hands lineToPoint:NSMakePoint(NSMidX(dot),NSMidY(dot))];
        [hands lineToPoint:NSMakePoint(NSMinX(dot)+s*0.72,NSMinY(dot)+s*0.36)];
        hands.lineWidth = MAX(1.05,s*0.14);
        hands.lineCapStyle = NSLineCapStyleRound;
        hands.lineJoinStyle = NSLineJoinStyleRound;
        [NSColor.whiteColor setStroke];
        [hands stroke];
    }
}
@end

@interface OTUnreadBadge : NSView
@property(nonatomic,copy) NSString *countText;
@property(nonatomic) BOOL selectedRow;
@end

@implementation OTUnreadBadge
- (BOOL)isOpaque { return NO; }
- (CGSize)fittingSize {
    if (!_countText.length) return NSZeroSize;
    NSDictionary *attrs = @{NSFontAttributeName:OTTabularFont(11,NSFontWeightBold)};
    CGFloat textW = ceil([_countText sizeWithAttributes:attrs].width);
    return NSMakeSize(MAX(18,textW+10),18);
}
- (void)drawRect:(NSRect)dirty {
    if (!_countText.length) return;
    CGFloat r = NSHeight(self.bounds)/2;
    NSColor *fill = _selectedRow ? NSColor.whiteColor : OTSelection();
    NSColor *ink = _selectedRow ? OTRGB(0x304291) : NSColor.whiteColor;
    [fill setFill];
    [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:r yRadius:r] fill];
    NSDictionary *attrs = @{NSFontAttributeName:OTTabularFont(11,NSFontWeightBold), NSForegroundColorAttributeName:ink};
    NSSize sz = [_countText sizeWithAttributes:attrs];
    [_countText drawAtPoint:NSMakePoint(round((NSWidth(self.bounds)-sz.width)/2),round((NSHeight(self.bounds)-sz.height)/2)-0.5) withAttributes:attrs];
}
@end

@interface OTSidebarHoverButton : NSButton
@property BOOL hovered;
@property BOOL circular;
@property CGFloat cornerRadius;
@end

@implementation OTSidebarHoverButton
- (instancetype)initWithFrame:(NSRect)frame {
    if ((self = [super initWithFrame:frame])) {
        NSTrackingAreaOptions options = NSTrackingMouseEnteredAndExited | NSTrackingInVisibleRect | NSTrackingActiveInKeyWindow;
        [self addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect options:options owner:self userInfo:nil]];
    }
    return self;
}
- (void)mouseEntered:(NSEvent *)event { _hovered = YES; self.needsDisplay = YES; }
- (void)mouseExited:(NSEvent *)event { _hovered = NO; self.needsDisplay = YES; }
- (void)drawRect:(NSRect)dirty {
    if (_hovered || self.highlighted) {
        CGFloat r = _circular ? MIN(NSWidth(self.bounds),NSHeight(self.bounds))/2 : (_cornerRadius ?: 8);
        NSColor *fill = self.highlighted ? [OTAccent() colorWithAlphaComponent:0.14] : OTHoverFill();
        [fill setFill];
        [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:r yRadius:r] fill];
    }
    [super drawRect:dirty];
}
@end

@interface OTRoomRow : NSTableRowView
@property BOOL hovered;
@end
@implementation OTRoomRow
- (instancetype)initWithFrame:(NSRect)frame {
    if ((self = [super initWithFrame:frame])) {
        NSTrackingAreaOptions options = NSTrackingMouseEnteredAndExited | NSTrackingInVisibleRect | NSTrackingActiveInKeyWindow;
        [self addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect options:options owner:self userInfo:nil]];
    }
    return self;
}
- (void)mouseEntered:(NSEvent *)event { _hovered = YES; self.needsDisplay = YES; }
- (void)mouseExited:(NSEvent *)event { _hovered = NO; self.needsDisplay = YES; }
- (void)prepareForReuse {
    [super prepareForReuse];
    _hovered = NO;
}
- (NSBackgroundStyle)interiorBackgroundStyle {
    return self.selected ? NSBackgroundStyleEmphasized : NSBackgroundStyleNormal;
}
- (void)drawBackgroundInRect:(NSRect)dirtyRect {
    [super drawBackgroundInRect:dirtyRect];
    if (_hovered && !self.selected) {
        [OTHoverFill() setFill];
        [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds,8,1) xRadius:12 yRadius:12] fill];
    }
}
- (void)drawSelectionInRect:(NSRect)dirtyRect {
    [OTSelection() setFill];
    [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds,8,1) xRadius:12 yRadius:12] fill];
}
@end

@interface OTRoomCell ()
@property OTAvatar *avatar;
@property OTPresenceBadge *presence;
@property NSImageView *mute;
@property NSTextField *name, *detail, *time;
@property OTUnreadBadge *badge;
@property BOOL unread, draft, typing, muted, hideSeparator;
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
        NSImage *muteIcon = [NSImage imageWithSystemSymbolName:@"bell.slash" accessibilityDescription:@"Muted"];
        _mute.image = [muteIcon imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:11.5 weight:NSFontWeightMedium]];
        _presence = [OTPresenceBadge new];
        _name = line(13.5, NSFontWeightSemibold);
        _detail = line(12.5, NSFontWeightRegular);
        _badge = [OTUnreadBadge new];
        _time = line(11, NSFontWeightRegular);
        _time.font = OTTabularFont(11, NSFontWeightRegular);
        _time.alignment = NSTextAlignmentRight;
        for (NSView *field in @[_avatar,_presence,_name,_mute,_detail,_badge,_time]) [self addSubview:field];
    }
    return self;
}
- (void)setBackgroundStyle:(NSBackgroundStyle)style {
    [super setBackgroundStyle:style];
    BOOL selected = style == NSBackgroundStyleEmphasized;
    [self updateLayerColors:selected];
    BOOL strongUnread = _unread && !selected;
    _name.font = [NSFont systemFontOfSize:13.5 weight:strongUnread ? NSFontWeightBold : NSFontWeightSemibold];
    _detail.font = [NSFont systemFontOfSize:12.5 weight:strongUnread ? NSFontWeightMedium : NSFontWeightRegular];
    _time.font = OTTabularFont(11, strongUnread ? NSFontWeightSemibold : NSFontWeightRegular);
    _name.textColor = selected ? NSColor.whiteColor : NSColor.labelColor;
    _mute.contentTintColor = selected ? [NSColor.whiteColor colorWithAlphaComponent:.88] : OTSecondary();
    _time.textColor = selected ? [NSColor.whiteColor colorWithAlphaComponent:.88] : strongUnread ? OTColor(0x3647B8,0xC9D2FF) : OTSecondary();
    _detail.textColor = selected ? [NSColor.whiteColor colorWithAlphaComponent:.90]
        : _draft ? OTColor(0xAD2446,0xFF91A6)
        : _typing ? OTAccent()
        : strongUnread ? OTColor(0x1E2536,0xE2E7F5)
        : _muted ? [OTSecondary() colorWithAlphaComponent:0.72] : OTSecondary();
    self.needsDisplay = YES;
}
- (void)viewDidChangeEffectiveAppearance {
    [super viewDidChangeEffectiveAppearance];
    [self updateLayerColors:self.backgroundStyle == NSBackgroundStyleEmphasized];
}
- (void)updateLayerColors:(BOOL)selected {
    _avatar.selectedRing = selected;
    _avatar.needsDisplay = YES;
    _presence.selectedRow = selected;
    _presence.needsDisplay = YES;
    _badge.selectedRow = selected;
    _badge.needsDisplay = YES;
}
- (void)configure:(NSDictionary *)room {
    NSString *title = room[@"title"];
    [_avatar configure:title initials:room[@"initials"] channel:[room[@"channel"] boolValue] userID:room[@"avatar_id"]];
    NSString *status = room[@"availability"];
    BOOL knownStatus = OTPresenceKnown(status);
    NSString *displayStatus = OTPresenceDisplayName(status);
    _presence.hidden = !knownStatus || [room[@"channel"] boolValue];
    _presence.availability = _presence.hidden ? nil : status;
    _presence.accessibilityLabel = displayStatus;
    _presence.needsDisplay = YES;
    _mute.hidden = ![room[@"muted"] boolValue];
    _muted = [room[@"muted"] boolValue];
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
    NSString *who = room[@"typing_who"];
    _typing = !_draft && who.length > 0;
    NSString *excerpt = OTStripMarkdownSummary(preview);
    _detail.stringValue = _draft ? (excerpt.length ? [@"Draft · " stringByAppendingString:excerpt] : @"Draft") : _typing
        ? ([who isEqualToString:title] ? @"Typing…" : [NSString stringWithFormat:@"%@ is typing…",who])
        : excerpt;
    NSInteger count = [room[@"unread"] integerValue];
    _unread = count > 0;
    _badge.countText = count ? [room[@"unread"] stringValue] : @"";
    _badge.hidden = !_unread;
    _badge.needsDisplay = YES;
    [self setBackgroundStyle:self.backgroundStyle];
    self.toolTip = displayStatus.length ? [NSString stringWithFormat:@"%@  %@",title,displayStatus] : title;
    self.accessibilityLabel = [NSString stringWithFormat:@"%@, %@, %ld unread%@",title,_detail.stringValue,(long)count,_mute.hidden ? @"" : @", muted"];
    self.needsLayout = YES;
}
- (void)layout {
    [super layout];
    CGFloat left = _contentInset, right = NSWidth(self.bounds)-_contentInset;
    CGFloat width = right-left;
    CGFloat badge = _unread ? [_badge fittingSize].width : 0;
    CGFloat time = _time.stringValue.length ? MIN(width*.36,ceil([_time.stringValue sizeWithAttributes:@{NSFontAttributeName:_time.font}].width)+6) : 0;
    _avatar.frame = NSMakeRect(left+4,9,42,42);
    _presence.frame = NSMakeRect(left+33,38,14,14);
    CGFloat textX = left+55;
    CGFloat name = MAX(1,width-66-time-(_mute.hidden ? 0 : 18));
    _name.frame = NSMakeRect(textX,10,name,19);
    _mute.frame = NSMakeRect(textX+MIN(name,ceil(_name.intrinsicContentSize.width))+7,12.5,13,13);
    _time.frame = NSMakeRect(right-9-time,12,time,16);
    _badge.frame = NSMakeRect(right-9-badge,31,badge,18);
    _detail.frame = NSMakeRect(textX,31,MAX(1,width-66-badge-(_unread ? 4 : 0)),18);
}
- (BOOL)isFlipped { return YES; }
- (void)drawRect:(NSRect)dirty {
    [super drawRect:dirty];
    if (_hideSeparator || self.backgroundStyle == NSBackgroundStyleEmphasized) return;
    [[NSColor.separatorColor colorWithAlphaComponent:.10] setFill];
    NSRectFillUsingOperation(NSMakeRect(_contentInset+55,NSHeight(self.bounds)-.5,MAX(0,NSWidth(self.bounds)-2*_contentInset-64),.5),NSCompositingOperationSourceOver);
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
    frame.origin.y = 26;
    frame.size.height = 14;
    return [super drawTitle:title withFrame:frame inView:view];
}
- (void)drawImage:(NSImage *)image withFrame:(NSRect)frame inView:(NSView *)view {
    frame.origin.y = round(13-NSHeight(frame)/2);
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
            b.font = [NSFont systemFontOfSize:10.5 weight:NSFontWeightSemibold];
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
            self.material.layer.backgroundColor = OTColor(0xFFFFFF,0x252B3B).CGColor;
            self.material.layer.borderWidth = strong ? 1 : 0.5;
            self.material.layer.borderColor = (strong ? NSColor.labelColor : OTControlStroke()).CGColor;
        }
        BOOL dark = OTIsDarkAppearance(self.effectiveAppearance);
        NSColor *selected = OTAccent();
        self.indicator.layer.backgroundColor = strong ? NSColor.labelColor.CGColor : [OTAccent() colorWithAlphaComponent:dark ? 0.22 : 0.13].CGColor;
        self.indicator.layer.borderWidth = strong ? 0 : 0.5;
        self.indicator.layer.borderColor = strong ? nil : [OTAccent() colorWithAlphaComponent:dark ? 0.30 : 0.16].CGColor;
        NSArray *icons = @[@"person.2",@"bubble.left.and.bubble.right",@"person"];
        for (NSButton *b in self.buttons) {
            BOOL active = b.tag == self.selected;
            NSString *name = active ? [icons[b.tag] stringByAppendingString:@".fill"] : icons[b.tag];
            NSImageSymbolConfiguration *config = [NSImageSymbolConfiguration configurationWithPointSize:15.5 weight:NSFontWeightMedium];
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
    CGFloat width = (NSWidth(self.bounds)-8)/3;
    return NSMakeRect(4+round(i*width),3,round((i+1)*width)-round(i*width),NSHeight(self.bounds)-6);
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
@property BOOL hovered;
@end
@implementation OTSearchButton
- (instancetype)initWithFrame:(NSRect)frame {
    if ((self = [super initWithFrame:frame])) {
        NSTrackingAreaOptions options = NSTrackingMouseEnteredAndExited | NSTrackingInVisibleRect | NSTrackingActiveInKeyWindow;
        [self addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect options:options owner:self userInfo:nil]];
    }
    return self;
}
- (void)mouseEntered:(NSEvent *)event { _hovered = YES; self.needsDisplay = YES; }
- (void)mouseExited:(NSEvent *)event { _hovered = NO; self.needsDisplay = YES; }
- (void)drawRect:(NSRect)dirty {
    NSBezierPath *background = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds,.5,.5) xRadius:15 yRadius:15];
    NSColor *fill = self.highlighted ? [OTAccent() colorWithAlphaComponent:.16] :
        _hovered ? OTColor(0xE6EBF3,0x373E52) : OTColor(0xF0F2F7,0x2C3344);
    [fill setFill];
    [background fill];
    [OTControlStroke() setStroke];
    background.lineWidth = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast ? 1 : 0.5;
    [background stroke];
    NSImage *rawIcon = [NSImage imageWithSystemSymbolName:@"magnifyingglass" accessibilityDescription:nil];
    rawIcon = [rawIcon imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:12.5 weight:NSFontWeightMedium]];
    NSSize iconSize = rawIcon.size;
    NSDictionary *textAttrs = @{NSFontAttributeName:[NSFont systemFontOfSize:13 weight:NSFontWeightRegular], NSForegroundColorAttributeName:OTSecondary()};
    NSString *placeholder = @"Search Teams";
    NSSize textSize = [placeholder sizeWithAttributes:textAttrs];
    CGFloat midY = NSHeight(self.bounds)/2;
    NSImage *icon = [[NSImage alloc] initWithSize:iconSize];
    [icon lockFocusFlipped:NO];
    [rawIcon drawInRect:NSMakeRect(0,0,iconSize.width,iconSize.height) fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1.0 respectFlipped:NO hints:nil];
    [OTSecondary() set];
    NSRectFillUsingOperation(NSMakeRect(0,0,iconSize.width,iconSize.height),NSCompositingOperationSourceAtop);
    [icon unlockFocus];
    [icon drawInRect:NSMakeRect(12,round(midY-iconSize.height/2),iconSize.width,iconSize.height)
            fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1.0 respectFlipped:YES hints:nil];
    [placeholder drawAtPoint:NSMakePoint(12+iconSize.width+7,round(midY-textSize.height/2)) withAttributes:textAttrs];
    NSDictionary *keyAttrs = @{NSFontAttributeName:OTTabularFont(10.5,NSFontWeightMedium), NSForegroundColorAttributeName:OTSecondary()};
    NSString *shortcut = @"⌘K";
    NSSize keySize = [shortcut sizeWithAttributes:keyAttrs];
    NSRect chip = NSMakeRect(NSWidth(self.bounds)-keySize.width-21,round(midY-9),keySize.width+10,18);
    NSBezierPath *chipPath = [NSBezierPath bezierPathWithRoundedRect:chip xRadius:6 yRadius:6];
    [[NSColor.labelColor colorWithAlphaComponent:OTIsDarkAppearance(self.effectiveAppearance) ? 0.10 : 0.06] setFill];
    [chipPath fill];
    [shortcut drawAtPoint:NSMakePoint(round(NSMidX(chip)-keySize.width/2),round(NSMidY(chip)-keySize.height/2)) withAttributes:keyAttrs];
}
@end

@interface OTSavedRowButton : OTSidebarHoverButton
@end
@implementation OTSavedRowButton
- (void)drawRect:(NSRect)dirty {
    if (self.hovered || self.highlighted) {
        NSColor *fill = self.highlighted ? [OTAccent() colorWithAlphaComponent:0.14] : OTHoverFill();
        [fill setFill];
        [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds,2,1) xRadius:8 yRadius:8] fill];
    }
    NSImage *raw = [NSImage imageWithSystemSymbolName:@"bookmark" accessibilityDescription:nil];
    raw = [raw imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:13 weight:NSFontWeightMedium]];
    CGFloat midY = NSHeight(self.bounds)/2;
    NSImage *icon = [[NSImage alloc] initWithSize:raw.size];
    [icon lockFocusFlipped:NO];
    [raw drawInRect:NSMakeRect(0,0,raw.size.width,raw.size.height) fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1.0 respectFlipped:NO hints:nil];
    [OTAccent() set];
    NSRectFillUsingOperation(NSMakeRect(0,0,raw.size.width,raw.size.height),NSCompositingOperationSourceAtop);
    [icon unlockFocus];
    [icon drawInRect:NSMakeRect(1,round(midY-raw.size.height/2),raw.size.width,raw.size.height)
            fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1.0 respectFlipped:YES hints:nil];
    NSDictionary *attrs = @{NSFontAttributeName:[NSFont systemFontOfSize:13 weight:NSFontWeightMedium], NSForegroundColorAttributeName:NSColor.labelColor};
    NSString *title = @"Saved Messages";
    NSSize tsz = [title sizeWithAttributes:attrs];
    [title drawAtPoint:NSMakePoint(24,round(midY-tsz.height/2)) withAttributes:attrs];
    NSImage *rawChev = [NSImage imageWithSystemSymbolName:@"chevron.right" accessibilityDescription:nil];
    rawChev = [rawChev imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:10.5 weight:NSFontWeightSemibold]];
    NSImage *chev = [[NSImage alloc] initWithSize:rawChev.size];
    [chev lockFocusFlipped:NO];
    [rawChev drawInRect:NSMakeRect(0,0,rawChev.size.width,rawChev.size.height) fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1.0 respectFlipped:NO hints:nil];
    [OTChevronTint() set];
    NSRectFillUsingOperation(NSMakeRect(0,0,rawChev.size.width,rawChev.size.height),NSCompositingOperationSourceAtop);
    [chev unlockFocus];
    [chev drawInRect:NSMakeRect(NSWidth(self.bounds)-rawChev.size.width-8,round(midY-rawChev.size.height/2),rawChev.size.width,rawChev.size.height)
            fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1.0 respectFlipped:YES hints:nil];
}
@end

@interface OTSectionHeaderButton : OTSidebarHoverButton
@end
@implementation OTSectionHeaderButton
- (void)drawRect:(NSRect)dirty {
    if (self.hovered) {
        [OTHoverFill() setFill];
        [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds,0,2) xRadius:6 yRadius:6] fill];
    }
    NSRect shifted = NSMakeRect(4,0,MAX(1,NSWidth(self.bounds)-8),NSHeight(self.bounds));
    [self.cell drawWithFrame:shifted inView:self];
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
@property NSArray *filteredRooms;
@property NSNumber *selectedRoomIndex;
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
        _compose = [OTSidebarHoverButton buttonWithImage:[NSImage imageWithSystemSymbolName:@"square.and.pencil" accessibilityDescription:@"New Chat"]
                                                  target:self action:@selector(newChat:)];
        ((OTSidebarHoverButton *)_compose).circular = YES;
        _compose.bordered = NO;
        _compose.contentTintColor = OTAccent();
        _compose.toolTip = _compose.accessibilityLabel = @"New Chat";
        _compose.image = [_compose.image imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:16 weight:NSFontWeightMedium]];
        _navigation = [[OTTabBar alloc] initWithTarget:self];
        _global = [OTSearchButton buttonWithTitle:@"Search Teams" target:self action:@selector(openSearch:)];
        _global.image = [NSImage imageWithSystemSymbolName:@"magnifyingglass" accessibilityDescription:nil];
        _global.imagePosition = NSImageLeading;
        _global.bordered = NO;
        _global.accessibilityLabel = @"Search Teams";
        _global.toolTip = @"Search Teams (⌘K)";
        _global.contentTintColor = OTSecondary();
        [_browser addSubview:_global];
        OTCleanSearchField *sf = [[OTCleanSearchField alloc] initWithFrame:NSZeroRect];
        sf.cornerRadius = 15;
        sf.surfaceFill = OTColor(0xF1F3F8, 0x262D3F);
        OTStyleSearchPlaceholder(sf, @"Filter chats");
        sf.accessibilityLabel = @"Filter conversations";
        sf.delegate = self;
        sf.target = self;
        sf.action = @selector(searchChanged:);
        _search = sf;
        _filter = [[OTSegmentBar alloc] initWithLabels:@[@"All",@"Unread",@"Chats",@"Channels"]
                                               target:self action:@selector(filterChanged:)];
        _filter.control.accessibilityLabel = @"Conversation type";
        _saved = [OTSavedRowButton buttonWithTitle:@"Saved Messages" target:self action:@selector(savedMessages:)];
        _saved.bordered = NO;
        _saved.alignment = NSTextAlignmentLeft;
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
        _scroll.contentInsets = NSEdgeInsetsMake(0,0,OTTabHeight+2*OTTabInset+4,0);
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
    _page.frame = NSMakeRect(0,0,width,MAX(1,contentHeight-OTTabHeight-2*OTTabInset-4));
    _notice.frame = NSMakeRect(16,NSMaxY(_page.frame)+6,noticeWidth,noticeHeight);
    _heading.frame = NSMakeRect((width-100)/2,(OTTitlebarHeight-22)/2,100,22);
    _reconnect.hidden = !_reconnect.enabled || !_listOnly;
    _reconnect.frame = NSMakeRect(width-116,(OTTitlebarHeight-30)/2,108,30);
    _heading.hidden = !_reconnect.hidden && width < 340;
    _compose.hidden = !_reconnect.hidden;
    _compose.frame = NSMakeRect(width-46,(OTTitlebarHeight-34)/2,36,34);
    CGFloat top = 46, margin = OTSidebarInset + OTChatMargin;
    _global.frame = _search.frame = NSMakeRect(margin,top,width-2*margin,30);
    _filter.frame = NSMakeRect(margin,NSMaxY(_search.frame)+5,width-2*margin,OTFilterHeight);
    CGFloat listTop = NSMaxY(_filter.frame)+4;
    _saved.hidden = _search.stringValue.length || _filter.control.selectedSegment>0 || (!_saved.enabled && !_notice.hidden);
    _saved.frame = NSMakeRect(margin,listTop,width-2*margin,28);
    if (!_saved.hidden) listTop += 28;
    CGFloat bar = MIN(300,width-2*margin);
    _navigation.frame = NSMakeRect(floor((width-bar)/2),NSHeight(self.bounds)-OTTabHeight-14,bar,OTTabHeight);
    _scroll.frame = NSInsetRect(NSMakeRect(0,listTop,width,MAX(1,contentHeight-listTop-8)),OTSidebarInset+1,0);
    OTScrollEdges(_scroll,8,OTEdgeFade,OTTabHeight+OTTabInset+4);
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
    BOOL unreadOnly = [command isEqual:@"StepUnread"];
    NSArray *rows = matches ?: (unreadOnly ? _filteredRooms : _rows);
    NSInteger count = rows.count, selected = _list.selectedRow;
    if (unreadOnly) {
        selected = -1;
        for (NSInteger i = 0; i < count; i++)
            if ([rows[i][@"index"] isEqual:_selectedRoomIndex]) { selected = i; break; }
    } else if (matches) {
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
        if (item[@"id"] && (!unreadOnly || [item[@"unread"] integerValue]>0)) return item[@"id"];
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
        OTSectionHeaderButton *button = [OTSectionHeaderButton buttonWithTitle:item[@"title"] target:self action:@selector(section:)];
        button.bordered = NO;
        button.alignment = NSTextAlignmentLeft;
        button.font = [NSFont systemFontOfSize:11.5 weight:NSFontWeightSemibold];
        button.contentTintColor = OTSecondary();
        button.tag = [item[@"section"] integerValue];
        button.accessibilityLabel = [button.title stringByAppendingString:[item[@"closed"] boolValue] ? @", collapsed" : @", expanded"];
        NSImage *chevron = [NSImage imageWithSystemSymbolName:[item[@"closed"] boolValue] ? @"chevron.right" : @"chevron.down" accessibilityDescription:nil];
        button.image = [chevron imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:9.5 weight:NSFontWeightSemibold]];
        button.imagePosition = NSImageLeft;
        return button;
    }
    OTRoomCell *cell = [tableView makeViewWithIdentifier:@"room" owner:self];
    if (!cell) {
        cell = [[OTRoomCell alloc] initWithFrame:NSMakeRect(0,0,240,48)];
        cell.identifier = @"room";
    }
    [cell configure:item];
    cell.hideSeparator = (row + 1 >= (NSInteger)_rows.count) || (_rows[row + 1][@"section"] != nil) || (row + 1 == _list.selectedRow);
    return cell;
}
- (void)tableViewSelectionDidChange:(NSNotification *)notification {
    [_list enumerateAvailableRowViewsUsingBlock:^(NSTableRowView *rowView, NSInteger row) {
        OTRoomCell *cell = [rowView viewAtColumn:0];
        if ([cell isKindOfClass:OTRoomCell.class]) {
            BOOL hide = (row + 1 >= (NSInteger)self->_rows.count) || (self->_rows[row + 1][@"section"] != nil) || (row + 1 == self->_list.selectedRow);
            if (cell.hideSeparator != hide) {
                cell.hideSeparator = hide;
                cell.needsDisplay = YES;
            }
        }
    }];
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
    _filteredRooms = [[groups[0] arrayByAddingObjectsFromArray:groups[1]] arrayByAddingObjectsFromArray:groups[2]];
    _selectedRoomIndex = model[@"selected_room"];
    NSArray *titles = @[@"Pinned",@"Chats",@"Channels"];
    NSArray *fields = @[@"collapsed_pinned",@"collapsed_chats",@"collapsed_channels"];
    NSMutableArray *rows = [NSMutableArray array];
    NSInteger selected = -1;
    for (NSInteger i = 0; i < 3; i++) {
        if (![groups[i] count]) continue;
        if (tab != 1) {
            BOOL collapsed = [model[fields[i]] boolValue] && !query.length;
            NSString *title = titles[i];
            if (collapsed) {
                NSUInteger unread = 0;
                for (NSDictionary *room in groups[i]) unread += [room[@"unread"] unsignedIntegerValue];
                if (unread) title = [NSString stringWithFormat:@"%@ · %lu unread",title,(unsigned long)unread];
            }
            [rows addObject:@{@"section":@(i),@"title":title,@"closed":@(collapsed)}];
            if (collapsed) continue;
        }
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
