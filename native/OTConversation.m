#import "OTUI.h"

typedef struct {
    unsigned light, dark, tint;
} OTIdentity;

static OTIdentity identity(NSString *name) {
    static const OTIdentity palette[] = {
        {0x5843AD,0xC2B3FF,0x8975E8}, {0x0C707A,0x79DBDF,0x22A6AB},
        {0xB03558,0xFF9EB8,0xDF6386}, {0xA1345E,0xFFAACA,0xE36E8E},
        {0x2A59AA,0x9BC8FF,0x609EEC}, {0x994C1D,0xFFC18E,0xED945C},
        {0x156F58,0x80E1C0,0x39B79F}, {0x3A5699,0xA8C0FF,0x688CE0},
        {0x7A4B14,0xF2C98A,0xD4924A}, {0x61449E,0xCAB7FF,0x9478D6}
    };
    const char *utf8 = name.UTF8String ?: "";
    uint32_t h = 2166136261u;
    for (const unsigned char *p = (const unsigned char *)utf8; *p; p++) {
        h ^= *p;
        h *= 16777619u;
    }
    return palette[h % (sizeof(palette)/sizeof(palette[0]))];
}

static NSColor *senderColor(NSString *name) {
    OTIdentity colors = identity(name);
    return OTColor(colors.light,colors.dark);
}

static NSString *nameInitials(NSString *name) {
    NSMutableString *letters = [NSMutableString string];
    int count = 0;
    for (NSString *word in [name componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]) {
        if (!word.length) continue;
        [letters appendString:[word substringWithRange:[word rangeOfComposedCharacterSequenceAtIndex:0]]];
        if (++count == 2) break;
    }
    return letters.length ? letters.uppercaseString : @"?";
}

@implementation OTAvatar {
    NSString *_initials;
    OTIdentity _colors;
    BOOL _channel;
}
- (NSView *)hitTest:(NSPoint)point { return nil; }
- (void)configure:(NSString *)name initials:(NSString *)initials channel:(BOOL)channel {
    _colors = identity(name);
    BOOL useInitials = initials.length && ![initials isEqual:@"?"] && [name canBeConvertedToEncoding:NSASCIIStringEncoding];
    _initials = channel ? @"#" : useInitials ? initials : nameInitials(name);
    _channel = channel;
    self.needsDisplay = YES;
}
- (void)drawRect:(NSRect)dirty {
    CGFloat size = NSWidth(self.bounds);
    CGFloat radius = _channel ? size*.32 : size/2;
    NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:radius yRadius:radius];
    NSColor *base = OTRGB(_colors.light);
    NSColor *top = OTRGB(_colors.tint);
    NSGradient *gradient = [[NSGradient alloc] initWithStartingColor:top endingColor:base];
    [gradient drawInBezierPath:path angle:-78];
    if (self.selectedRing) {
        NSBezierPath *ring = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds,0.75,0.75) xRadius:MAX(0,radius-0.75) yRadius:MAX(0,radius-0.75)];
        ring.lineWidth = 1.25;
        [[NSColor.whiteColor colorWithAlphaComponent:0.45] setStroke];
        [ring stroke];
    }
    CGFloat pointSize = round(size*(_channel ? .50 : .36));
    NSFont *font = [NSFont systemFontOfSize:pointSize weight:NSFontWeightSemibold];
    CGFloat width = [_initials sizeWithAttributes:@{NSFontAttributeName:font}].width;
    if (width>size*.82) font = [NSFont systemFontOfSize:floor(pointSize*size*.82/width) weight:NSFontWeightSemibold];
    NSDictionary *attributes = @{NSFontAttributeName:font, NSForegroundColorAttributeName:NSColor.whiteColor};
    NSSize text = [_initials sizeWithAttributes:attributes];
    [_initials drawAtPoint:NSMakePoint(round((size-text.width)/2),round((size-text.height)/2)) withAttributes:attributes];
}
@end

@interface OTChatSurface : NSView
@property NSColor *fill;
@property NSColor *stroke;
@property NSColor *accentStripeColor;
@property (weak) NSView *focusOwner;
@property CGFloat radius;
@property NSBezierPath *outline;
@property BOOL elevated;
@property CGFloat strokeWidth;
- (id)reuse:(Class)type;
- (void)finish;
@end

@implementation OTChatSurface {
    NSUInteger _used;
}

// Rebind children in layout order. A different kind of control starts a new suffix.
- (id)reuse:(Class)type {
    NSArray<NSView *> *children = self.subviews;
    NSUInteger index = _used++;
    if (index >= children.count) return nil;
    NSView *child = children[index];
    if ([child isMemberOfClass:type]) return child;
    for (NSUInteger i=index; i<children.count; i++) [children[i] removeFromSuperview];
    return nil;
}
- (void)finish {
    NSArray<NSView *> *children = self.subviews;
    for (NSUInteger i=0; i<children.count; i++) {
        NSView *child = children[i];
        if (i>=_used) {
            [child removeFromSuperview];
            continue;
        }
#if __MAC_OS_X_VERSION_MAX_ALLOWED >= 260000
        if (@available(macOS 26.0, *)) {
            if ([child isKindOfClass:NSGlassEffectView.class]) child = [(NSGlassEffectView *)child contentView];
        }
#endif
        if ([child isKindOfClass:OTChatSurface.class]) [(OTChatSurface *)child finish];
    }
    _used = 0;
}
- (BOOL)isFlipped { return YES; }
- (void)drawRect:(NSRect)dirty {
    BOOL focused = _focusOwner && self.window.firstResponder == _focusOwner;
    BOOL dark = OTIsDarkAppearance(self.effectiveAppearance);
    NSColor *stroke = focused ? [OTAccent() colorWithAlphaComponent:dark ? 0.65 : 0.72] : _stroke;
    if (!_fill && !stroke && !_accentStripeColor) return;
    CGFloat lw = focused ? 1.5 : (_strokeWidth > 0 ? _strokeWidth : 1.0);
    NSRect rect = NSInsetRect(self.bounds,lw/2,lw/2);
    NSBezierPath *path = _outline ?: [NSBezierPath bezierPathWithRoundedRect:rect xRadius:_radius yRadius:_radius];
    if (_elevated && !dark) {
        [NSGraphicsContext saveGraphicsState];
        NSShadow *shadow = [NSShadow new];
        shadow.shadowOffset = NSMakeSize(0,-0.5);
        shadow.shadowBlurRadius = 2.0;
        shadow.shadowColor = [NSColor.blackColor colorWithAlphaComponent:0.04];
        [shadow set];
        if (_fill) { [_fill setFill]; [path fill]; }
        [NSGraphicsContext restoreGraphicsState];
    } else if (_fill) {
        [_fill setFill];
        [path fill];
    }
    if (_accentStripeColor) {
        [NSGraphicsContext saveGraphicsState];
        [path addClip];
        NSRect bar = _outline ? NSMakeRect(4.5,0,3.5,NSHeight(self.bounds))
                              : NSMakeRect(4.5,6,3,MAX(6,NSHeight(self.bounds)-12));
        NSBezierPath *pill = _outline ? [NSBezierPath bezierPathWithRect:bar]
                                      : [NSBezierPath bezierPathWithRoundedRect:bar xRadius:1.5 yRadius:1.5];
        [_accentStripeColor setFill];
        [pill fill];
        [NSGraphicsContext restoreGraphicsState];
    }
    if (stroke) {
        path.lineWidth = lw;
        [stroke setStroke];
        [path stroke];
    }
}
@end

static OTChatSurface *surface(OTChatSurface *parent, NSRect frame, NSColor *fill, CGFloat radius) {
    if (!parent) return nil;
    OTChatSurface *view = [parent reuse:OTChatSurface.class];
    BOOL dirty = NO;
    if (!view) {
        view = [[OTChatSurface alloc] initWithFrame:frame];
        [parent addSubview:view];
        dirty = YES;
    }
    if (view.stroke != nil) { view.stroke = nil; dirty = YES; }
    if (view.strokeWidth != 0) { view.strokeWidth = 0; dirty = YES; }
    if (view.accentStripeColor != nil) { view.accentStripeColor = nil; dirty = YES; }
    if (view.elevated) { view.elevated = NO; dirty = YES; }
    if (view.focusOwner != nil) { view.focusOwner = nil; dirty = YES; }
    if (view.menu != nil) view.menu = nil;
    if (view.outline != nil) { view.outline = nil; dirty = YES; }
    if (!NSEqualRects(view.frame,frame)) { view.frame = frame; dirty = YES; }
    if (!(view.fill == fill || (view.fill && fill && [view.fill isEqual:fill]))) { view.fill = fill; dirty = YES; }
    if (view.radius != radius) { view.radius = radius; dirty = YES; }
    if (dirty) view.needsDisplay = YES;
    return view;
}

static NSBezierPath *bubbleOutline(NSSize size, BOOL outgoing, BOOL joinsAbove, BOOL joinsBelow) {
    CGFloat right = size.width - 1.0, base = size.height - 1.0;
    NSBezierPath *path = [NSBezierPath bezierPath];
    [path moveToPoint:NSMakePoint(4.5,base-15)];
    [path appendBezierPathWithArcFromPoint:NSMakePoint(4.5,1.0) toPoint:NSMakePoint(right,1.0) radius:joinsAbove ? 6 : 15];
    [path appendBezierPathWithArcFromPoint:NSMakePoint(right,1.0) toPoint:NSMakePoint(right,base) radius:15];
    [path appendBezierPathWithArcFromPoint:NSMakePoint(right,base) toPoint:NSMakePoint(4.5,base) radius:15];
    if (joinsBelow) {
        [path appendBezierPathWithArcFromPoint:NSMakePoint(4.5,base) toPoint:NSMakePoint(4.5,1.0) radius:6];
    } else {
        [path lineToPoint:NSMakePoint(17,base)];
        [path curveToPoint:NSMakePoint(8.5,base-2.5) controlPoint1:NSMakePoint(13,base) controlPoint2:NSMakePoint(10,base-1)];
        [path curveToPoint:NSMakePoint(1.0,base) controlPoint1:NSMakePoint(6.5,base-.5) controlPoint2:NSMakePoint(3.5,base)];
        [path curveToPoint:NSMakePoint(4.5,base-15) controlPoint1:NSMakePoint(4.5,base-4) controlPoint2:NSMakePoint(4.5,base-8)];
    }
    [path closePath];
    if (outgoing) {
        NSAffineTransform *flip = [NSAffineTransform transform];
        [flip translateXBy:size.width yBy:0];
        [flip scaleXBy:-1 yBy:1];
        [path transformUsingAffineTransform:flip];
    }
    return path;
}

static NSTextField *label(OTChatSurface *parent, NSString *text, NSRect frame, CGFloat size,
                          NSFontWeight weight, NSColor *color) {
    if (!parent) return nil;
    NSTextField *field = [parent reuse:NSTextField.class];
    if (!field) {
        field = [NSTextField labelWithString:@""];
        [parent addSubview:field];
    }
    if (field.alignment != NSTextAlignmentNatural) field.alignment = NSTextAlignmentNatural;
    if (field.toolTip) field.toolTip = nil;
    field.accessibilityLabel = nil;
    if (![field.stringValue isEqual:text]) field.stringValue = text ?: @"";
    NSFont *font = [NSFont systemFontOfSize:size weight:weight];
    if (![field.font isEqual:font]) field.font = font;
    if (![field.textColor isEqual:color]) field.textColor = color;
    field.lineBreakMode = NSLineBreakByTruncatingTail;
    field.allowsExpansionToolTips = YES;
    field.frame = frame;
    return field;
}

@interface OTParagraph : NSTextField
@end
@implementation OTParagraph
@end

static NSDataDetector *OTLinkDetector(void) {
    static NSDataDetector *detector;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        detector = [NSDataDetector dataDetectorWithTypes:NSTextCheckingTypeLink error:nil];
    });
    return detector;
}

static BOOL OTIsMentionBoundaryBefore(NSString *text, NSUInteger idx) {
    if (idx == 0) return YES;
    unichar c = [text characterAtIndex:idx-1];
    return [NSCharacterSet.whitespaceAndNewlineCharacterSet characterIsMember:c] || c == '(' || c == '[' || c == '"';
}

static BOOL OTIsMentionBoundaryAfter(NSString *text, NSUInteger idx) {
    if (idx >= text.length) return YES;
    unichar c = [text characterAtIndex:idx];
    return ![NSCharacterSet.alphanumericCharacterSet characterIsMember:c] && c != '_';
}

static NSAttributedString *OTStyledMessageBody(NSString *value, CGFloat size, NSColor *color,
                                               NSArray<NSString *> *mentionNames, NSString *accountLabel,
                                               BOOL outgoingBubble, NSString *highlightQuery) {
    NSFont *base = [NSFont systemFontOfSize:size];
    NSMutableParagraphStyle *ps = [NSMutableParagraphStyle new];
    ps.lineSpacing = 1.5;
    NSMutableAttributedString *attr = [[NSMutableAttributedString alloc] initWithString:value attributes:@{
        NSFontAttributeName:base, NSForegroundColorAttributeName:color, NSParagraphStyleAttributeName:ps
    }];
    if ([value containsString:@":"]) {
        NSArray<NSTextCheckingResult *> *matches = [OTLinkDetector() matchesInString:value options:0 range:NSMakeRange(0,value.length)];
        NSColor *linkColor = outgoingBubble ? OTColor(0x233587,0xDCE5FF) : OTColor(0x2F44AD,0xA8BCFF);
        for (NSTextCheckingResult *match in matches) {
            NSString *scheme = match.URL.scheme.lowercaseString;
            if ([scheme isEqual:@"http"] || [scheme isEqual:@"https"]) {
                [attr addAttributes:@{
                    NSForegroundColorAttributeName:linkColor,
                    NSUnderlineStyleAttributeName:@(NSUnderlineStyleSingle)
                } range:match.range];
            }
        }
    }
    if ([value containsString:@"@"]) {
        NSMutableSet<NSString *> *unique = [NSMutableSet setWithArray:@[@"everyone",@"channel",@"team"]];
        for (NSString *n in mentionNames) {
            if ([n isKindOfClass:NSString.class]) {
                NSString *trimmed = [n stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
                if (trimmed.length) [unique addObject:trimmed];
            }
        }
        NSString *acct = [accountLabel isKindOfClass:NSString.class]
            ? [accountLabel stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] : @"";
        if (acct.length) [unique addObject:acct];
        NSArray<NSString *> *candidates = [[unique allObjects] sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
            if (a.length != b.length) return a.length > b.length ? NSOrderedAscending : NSOrderedDescending;
            return [a localizedCaseInsensitiveCompare:b];
        }];
        NSMutableIndexSet *used = [NSMutableIndexSet indexSet];
        NSColor *mentionColor = outgoingBubble ? OTColor(0x1E2E73,0xE6ECFF) : OTAccent();
        NSColor *selfColor = outgoingBubble ? OTColor(0x142266,0xF2F5FF) : OTColor(0x2F40C2,0xC6CFFF);
        NSFont *mentionFont = [NSFont systemFontOfSize:size weight:NSFontWeightSemibold];
        for (NSString *name in candidates) {
            NSString *needle = [@"@" stringByAppendingString:name];
            NSString *lower = name.lowercaseString;
            BOOL isSelf = (acct.length && [lower isEqual:acct.lowercaseString])
                || [lower isEqual:@"everyone"] || [lower isEqual:@"channel"] || [lower isEqual:@"team"];
            NSRange searchRange = NSMakeRange(0,value.length);
            while (searchRange.location < value.length) {
                NSRange hit = [value rangeOfString:needle options:NSCaseInsensitiveSearch range:searchRange];
                if (hit.location == NSNotFound || hit.length == 0) break;
                NSUInteger end = NSMaxRange(hit);
                if (OTIsMentionBoundaryBefore(value,hit.location) && OTIsMentionBoundaryAfter(value,end) && ![used intersectsIndexesInRange:hit]) {
                    NSDictionary *attrs = @{
                        NSFontAttributeName:mentionFont,
                        NSForegroundColorAttributeName:isSelf ? selfColor : mentionColor
                    };
                    [attr addAttributes:attrs range:hit];
                    [used addIndexesInRange:hit];
                }
                searchRange = NSMakeRange(end,value.length-end);
            }
        }
    }
    if (highlightQuery.length) {
        NSRange searchRange = NSMakeRange(0,value.length);
        NSColor *markBg = OTColor(0xFFE58F,0xF5C242);
        NSColor *markFg = OTColor(0x161B26,0x161B26);
        NSFont *markFont = [NSFont systemFontOfSize:size weight:NSFontWeightSemibold];
        while (searchRange.location < value.length) {
            NSRange hit = [value rangeOfString:highlightQuery options:NSCaseInsensitiveSearch range:searchRange];
            if (hit.location == NSNotFound || hit.length == 0) break;
            [attr addAttributes:@{
                NSBackgroundColorAttributeName:markBg,
                NSForegroundColorAttributeName:markFg,
                NSFontAttributeName:markFont
            } range:hit];
            searchRange = NSMakeRange(NSMaxRange(hit),value.length-NSMaxRange(hit));
        }
    }
    return attr;
}

static CGFloat paragraphRich(OTChatSurface *parent, NSString *text, CGFloat x, CGFloat y, CGFloat width,
                             CGFloat size, NSColor *color, BOOL italic, NSString *highlightQuery,
                             NSArray<NSString *> *mentionNames, NSString *accountLabel,
                             BOOL outgoingBubble) {
    static NSTextFieldCell *sizing;
    if (!sizing) sizing = [[OTParagraph wrappingLabelWithString:@""].cell copy];
    OTParagraph *field = [parent reuse:OTParagraph.class];
    if (parent && !field) {
        field = [OTParagraph wrappingLabelWithString:@""];
        field.selectable = YES;
        [parent addSubview:field];
    }
    NSTextFieldCell *cell = field ? field.cell : sizing;
    NSFont *base = [NSFont systemFontOfSize:size];
    NSFont *font = italic ? [NSFontManager.sharedFontManager convertFont:base toHaveTrait:NSItalicFontMask] : base;
    NSString *value = text ?: @"";
    BOOL styled = !italic && value.length && (highlightQuery.length || [value containsString:@"@"] || [value containsString:@":"]);
    if (styled) {
        NSAttributedString *attr = OTStyledMessageBody(value,size,color,mentionNames,accountLabel,outgoingBubble,highlightQuery);
        if (field) {
            if (field.preferredMaxLayoutWidth != width) field.preferredMaxLayoutWidth = width;
            if (field.tag != 9001 || ![field.attributedStringValue isEqualToAttributedString:attr]) {
                field.attributedStringValue = attr;
                field.tag = 9001;
            }
        } else {
            cell.attributedStringValue = attr;
        }
    } else if (field) {
        if (![field.font isEqual:font]) field.font = font;
        if (![field.textColor isEqual:color]) field.textColor = color;
        if (field.preferredMaxLayoutWidth != width) field.preferredMaxLayoutWidth = width;
        if (field.tag == 9001 || ![field.stringValue isEqual:value] || field.attributedStringValue.length != value.length) {
            field.stringValue = value;
            field.tag = 0;
        }
    } else {
        cell.font = font;
        cell.stringValue = value;
    }
    CGFloat height = ceil([cell cellSizeForBounds:NSMakeRect(0,0,width,CGFLOAT_MAX)].height);
    if (!field) cell.stringValue = @"";
    field.frame = NSMakeRect(x,y,width,height);
    return y + height;
}

static CGFloat paragraph(OTChatSurface *parent, NSString *text, CGFloat x, CGFloat y, CGFloat width,
                         CGFloat size, NSColor *color) {
    return paragraphRich(parent, text, x, y, width, size, color, NO, nil, nil, nil, NO);
}

static void avatar(OTChatSurface *parent, NSString *initials, NSString *name, NSRect frame, BOOL channel) {
    if (!parent) return;
    OTAvatar *view = [parent reuse:OTAvatar.class];
    if (!view) {
        view = [OTAvatar new];
        [parent addSubview:view];
    }
    view.frame = frame;
    [view configure:name initials:initials channel:channel];
}

static NSScrollView *scrollView(NSView *parent, NSView *document, NSString *name) {
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0,0,200,50)];
    scroll.hasVerticalScroller = YES;
    scroll.autohidesScrollers = YES;
    scroll.drawsBackground = NO;
    scroll.documentView = document;
    [scroll setAccessibilityLabel:name];
    [parent addSubview:scroll];
    return scroll;
}

static NSDictionary *findBy(NSArray *items, NSString *key, id value) {
    for (NSDictionary *item in items) if ([item[key] isEqual:value]) return item;
    return nil;
}

static NSString *replyCount(NSArray *replies) {
    if (!replies.count) return @"No replies yet";
    return replies.count == 1 ? @"1 reply" : [NSString stringWithFormat:@"%lu replies", (unsigned long)replies.count];
}

static NSString *messageTime(NSDictionary *msg) {
    NSString *existing = msg[@"time"];
    if ([existing length]) return existing;
    double ms = [msg[@"arrival_ms"] doubleValue];
    if (ms <= 0) return @"";
    NSDate *date = [NSDate dateWithTimeIntervalSince1970:ms / 1000.0];
    return [NSDateFormatter localizedStringFromDate:date dateStyle:NSDateFormatterNoStyle timeStyle:NSDateFormatterShortStyle];
}

static NSString *messageExcerpt(NSDictionary *message) {
    if ([message[@"deleted"] boolValue]) return @"Message deleted";
    NSString *text = [message[@"body"] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!text.length) text = [message[@"file_attachments"] firstObject][@"name"];
    if (!text.length) text = message[@"link_preview"][@"title"];
    if (!text.length) text = message[@"url"];
    if (!text.length) text = [message[@"attachments"] firstObject];
    return text.length ? [text stringByReplacingOccurrencesOfString:@"\n" withString:@" "] : @"Attachment";
}

@interface OTChatInput : NSTextView
@property (weak) NSView *tray;
@property NSString *placeholder;
@property NSString *change;
@property NSString *submit;
@property (copy) void (^onAttachFile)(NSString *path);
@end

@implementation OTChatInput
- (BOOL)becomeFirstResponder { _tray.needsDisplay = YES; return [super becomeFirstResponder]; }
- (BOOL)resignFirstResponder { _tray.needsDisplay = YES; return [super resignFirstResponder]; }
- (void)paste:(id)sender {
    if (_onAttachFile) {
        NSPasteboard *pb = NSPasteboard.generalPasteboard;
        if (![pb stringForType:NSPasteboardTypeString].length) {
            NSArray<NSURL *> *urls = [pb readObjectsForClasses:@[NSURL.class] options:@{NSPasteboardURLReadingFileURLsOnlyKey:@YES}];
            NSURL *fileURL = urls.firstObject;
            BOOL isDir = NO;
            if (fileURL.isFileURL && [NSFileManager.defaultManager fileExistsAtPath:fileURL.path isDirectory:&isDir] && !isDir) {
                _onAttachFile(fileURL.path);
                return;
            }
            if ([NSImage canInitWithPasteboard:pb]) {
                NSImage *image = [[NSImage alloc] initWithPasteboard:pb];
                NSData *tiff = image.TIFFRepresentation;
                NSBitmapImageRep *rep = tiff ? [NSBitmapImageRep imageRepWithData:tiff] : nil;
                NSData *png = [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
                if (png.length) {
                    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:
                        [NSString stringWithFormat:@"openteams-blood-paste-%@.png", NSUUID.UUID.UUIDString]];
                    if ([png writeToFile:path options:NSDataWritingAtomic error:nil]) {
                        _onAttachFile(path);
                        return;
                    }
                }
            }
        }
    }
    [super paste:sender];
}
- (void)drawRect:(NSRect)rect {
    [super drawRect:rect];
    if (!self.string.length) {
        [_placeholder drawAtPoint:NSMakePoint(5, 3)
                   withAttributes:@{NSFontAttributeName:self.font, NSForegroundColorAttributeName:NSColor.placeholderTextColor}];
    }
}
@end

@interface OTMessageRow : OTChatSurface
@property (weak) NSButton *actions;
@property NSRect actionBarFrame;
@property NSArray<NSButton *> *hoverButtons;
@property BOOL hovered;
@end

@implementation OTMessageRow
- (instancetype)initWithFrame:(NSRect)frame {
    if ((self = [super initWithFrame:frame])) {
        NSTrackingAreaOptions options = NSTrackingMouseEnteredAndExited | NSTrackingInVisibleRect | NSTrackingActiveInKeyWindow;
        [self addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect options:options owner:self userInfo:nil]];
    }
    return self;
}
- (BOOL)showsActionBar {
    NSWorkspace *workspace = NSWorkspace.sharedWorkspace;
    if (_hovered || workspace.accessibilityDisplayShouldIncreaseContrast || workspace.isVoiceOverEnabled) return YES;
    NSResponder *fr = self.window.firstResponder;
    if (fr && fr == _actions) return YES;
    for (NSButton *b in _hoverButtons) if (fr && fr == b) return YES;
    return NO;
}
- (void)clearHover {
    if (!_hovered) return;
    _hovered = NO;
    _actions.needsDisplay = YES;
    for (NSButton *b in _hoverButtons) b.needsDisplay = YES;
    if (!NSIsEmptyRect(_actionBarFrame)) self.needsDisplay = YES;
}
- (void)mouseEntered:(NSEvent *)event {
    NSTableView *table = nil;
    for (NSView *v = self.superview; v; v = v.superview) {
        if ([v isKindOfClass:NSTableView.class]) { table = (NSTableView *)v; break; }
    }
    if (table) {
        [table enumerateAvailableRowViewsUsingBlock:^(NSTableRowView *rowView, NSInteger row) {
            NSView *cell = [rowView viewAtColumn:0];
            if ([cell isKindOfClass:OTMessageRow.class] && cell != self)
                [(OTMessageRow *)cell clearHover];
        }];
    }
    _hovered = YES;
    _actions.needsDisplay = YES;
    for (NSButton *b in _hoverButtons) b.needsDisplay = YES;
    if (!NSIsEmptyRect(_actionBarFrame)) self.needsDisplay = YES;
}
- (void)mouseExited:(NSEvent *)event {
    _hovered = NO;
    _actions.needsDisplay = YES;
    for (NSButton *b in _hoverButtons) b.needsDisplay = YES;
    if (!NSIsEmptyRect(_actionBarFrame)) self.needsDisplay = YES;
}
- (void)prepareForReuse {
    [super prepareForReuse];
    _hovered = NO;
    _actionBarFrame = NSZeroRect;
    _hoverButtons = nil;
}
- (void)drawRect:(NSRect)dirty {
    [super drawRect:dirty];
    if (!NSIsEmptyRect(_actionBarFrame) && [self showsActionBar]) {
        BOOL dark = OTIsDarkAppearance(self.effectiveAppearance);
        NSRect pillRect = NSInsetRect(_actionBarFrame,0.5,0.5);
        CGFloat r = NSHeight(pillRect)/2;
        NSBezierPath *pill = [NSBezierPath bezierPathWithRoundedRect:pillRect xRadius:r yRadius:r];
        [NSGraphicsContext saveGraphicsState];
        NSShadow *shadow = [NSShadow new];
        shadow.shadowOffset = NSMakeSize(0,-1.5);
        shadow.shadowBlurRadius = dark ? 6 : 4;
        shadow.shadowColor = [NSColor.blackColor colorWithAlphaComponent:dark ? 0.30 : 0.10];
        [shadow set];
        [OTColor(0xFFFFFF,0x2F374C) setFill];
        [pill fill];
        [NSGraphicsContext restoreGraphicsState];
        NSColor *border = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast
            ? NSColor.labelColor : [OTColor(0x1E2942,0xDCE6FF) colorWithAlphaComponent:dark ? 0.16 : 0.12];
        [border setStroke];
        pill.lineWidth = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast ? 1 : 0.5;
        [pill stroke];
    }
}
@end

@interface OTTypingDots : NSView
@end
@implementation OTTypingDots
- (BOOL)isOpaque { return NO; }
- (void)drawRect:(NSRect)dirty {
    CGFloat alphas[3] = {0.40, 0.68, 1.0};
    CGFloat cy = NSHeight(self.bounds)/2;
    for (int i = 0; i < 3; i++) {
        [[OTAccent() colorWithAlphaComponent:alphas[i]] setFill];
        [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(i*7,cy-2,4,4)] fill];
    }
}
@end

@interface OTChatButton : NSButton
@property NSString *symbol;
@property BOOL hovered;
@property BOOL hoverCircle;
@property BOOL prominentSend;
@property NSColor *pillTint;
@end
@implementation OTChatButton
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
    if (_prominentSend) {
        BOOL active = self.enabled;
        NSRect disc = NSInsetRect(self.bounds,1,1);
        CGFloat r = NSHeight(disc)/2;
        if (active) {
            NSBezierPath *circle = [NSBezierPath bezierPathWithRoundedRect:disc xRadius:r yRadius:r];
            NSColor *base = OTSelection();
            if (self.highlighted) base = [base blendedColorWithFraction:0.18 ofColor:NSColor.blackColor];
            else if (_hovered) base = [base blendedColorWithFraction:0.10 ofColor:NSColor.whiteColor];
            [base setFill];
            [circle fill];
            [[NSColor.whiteColor colorWithAlphaComponent:0.18] setStroke];
            circle.lineWidth = 0.5;
            [circle stroke];
        }
        NSColor *fg = active ? NSColor.whiteColor : OTColor(0xA8B0C2,0x6C768E);
        if (self.imagePosition == NSImageOnly && self.image) {
            NSSize isz = self.image.size;
            NSImage *icon = [[NSImage alloc] initWithSize:isz];
            [icon lockFocusFlipped:NO];
            [self.image drawInRect:NSMakeRect(0,0,isz.width,isz.height) fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1.0 respectFlipped:NO hints:nil];
            [fg set];
            NSRectFillUsingOperation(NSMakeRect(0,0,isz.width,isz.height),NSCompositingOperationSourceAtop);
            [icon unlockFocus];
            [icon drawInRect:NSMakeRect(round(NSMidX(self.bounds)-isz.width/2),round(NSMidY(self.bounds)-isz.height/2),isz.width,isz.height)
                    fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1.0 respectFlipped:YES hints:nil];
        } else {
            NSDictionary *attrs = @{
                NSFontAttributeName:[NSFont systemFontOfSize:13 weight:NSFontWeightSemibold],
                NSForegroundColorAttributeName:fg
            };
            NSSize tsz = [self.title sizeWithAttributes:attrs];
            [self.title drawAtPoint:NSMakePoint(round(NSMidX(self.bounds)-tsz.width/2),round(NSMidY(self.bounds)-tsz.height/2)) withAttributes:attrs];
        }
        return;
    }
    if (_pillTint) {
        BOOL dark = OTIsDarkAppearance(self.effectiveAppearance);
        NSRect pillRect = NSInsetRect(self.bounds,0.5,1.5);
        CGFloat r = NSHeight(pillRect)/2;
        NSBezierPath *pill = [NSBezierPath bezierPathWithRoundedRect:pillRect xRadius:r yRadius:r];
        CGFloat alpha = self.highlighted ? 0.28 : (_hovered ? 0.22 : (dark ? 0.18 : 0.12));
        [[_pillTint colorWithAlphaComponent:alpha] setFill];
        [pill fill];
        [[_pillTint colorWithAlphaComponent:0.40] setStroke];
        pill.lineWidth = 0.5;
        [pill stroke];
        NSDictionary *attrs = @{
            NSFontAttributeName:[NSFont systemFontOfSize:11.5 weight:NSFontWeightSemibold],
            NSForegroundColorAttributeName:_pillTint
        };
        NSSize tsz = [self.title sizeWithAttributes:attrs];
        [self.title drawAtPoint:NSMakePoint(round(NSMidX(self.bounds)-tsz.width/2),round(NSMidY(self.bounds)-tsz.height/2)) withAttributes:attrs];
        return;
    }
    if ([self.superview isKindOfClass:OTMessageRow.class]) {
        OTMessageRow *row = (OTMessageRow *)self.superview;
        BOOL isRowAction = row.actions == self || [row.hoverButtons containsObject:self];
        if (isRowAction && ![row showsActionBar]) return;
        if (isRowAction && _hovered) {
            [OTHoverFill() setFill];
            [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds,2,2) xRadius:11 yRadius:11] fill];
        }
    } else if (_hoverCircle && (_hovered || self.highlighted)) {
        NSColor *fill = self.highlighted ? [OTAccent() colorWithAlphaComponent:0.14] : OTHoverFill();
        [fill setFill];
        [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds,3,3) xRadius:15 yRadius:15] fill];
    }
    [super drawRect:dirty];
}
- (BOOL)becomeFirstResponder {
    self.needsDisplay = YES;
    if ([self.superview isKindOfClass:OTMessageRow.class]) self.superview.needsDisplay = YES;
    return [super becomeFirstResponder];
}
- (BOOL)resignFirstResponder {
    self.needsDisplay = YES;
    if ([self.superview isKindOfClass:OTMessageRow.class]) self.superview.needsDisplay = YES;
    return [super resignFirstResponder];
}
@end

static NSString *OTFileSubtitle(NSString *name) {
    NSString *ext = name.pathExtension.lowercaseString;
    if ([ext isEqual:@"pdf"]) return @"PDF document";
    if ([ext isEqual:@"zip"] || [ext isEqual:@"tar"] || [ext isEqual:@"gz"]) return @"Archive";
    if ([ext isEqual:@"png"] || [ext isEqual:@"jpg"] || [ext isEqual:@"jpeg"] || [ext isEqual:@"webp"] || [ext isEqual:@"gif"]) return @"Image";
    if ([ext isEqual:@"txt"] || [ext isEqual:@"md"]) return @"Text file";
    if ([ext isEqual:@"doc"] || [ext isEqual:@"docx"]) return @"Word document";
    if ([ext isEqual:@"xls"] || [ext isEqual:@"xlsx"]) return @"Spreadsheet";
    if ([ext isEqual:@"ppt"] || [ext isEqual:@"pptx"]) return @"Presentation";
    return ext.length ? [ext.uppercaseString stringByAppendingString:@" file"] : @"Document";
}

@interface OTFileButton : OTChatButton
@property NSColor *iconTileColor;
@end
@implementation OTFileButton
- (void)drawRect:(NSRect)dirty {
    if (self.hovered) {
        [OTHoverFill() setFill];
        [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:10 yRadius:10] fill];
    }
    NSRect iconRect = NSMakeRect(8,floor((NSHeight(self.bounds)-30)/2),30,30);
    if (_iconTileColor) {
        [_iconTileColor setFill];
        [[NSBezierPath bezierPathWithRoundedRect:iconRect xRadius:8 yRadius:8] fill];
    }
    if (self.image) {
        NSSize isz = self.image.size;
        NSImage *icon = [[NSImage alloc] initWithSize:isz];
        [icon lockFocusFlipped:NO];
        [self.image drawInRect:NSMakeRect(0,0,isz.width,isz.height) fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1.0 respectFlipped:NO hints:nil];
        [OTAccent() set];
        NSRectFillUsingOperation(NSMakeRect(0,0,isz.width,isz.height),NSCompositingOperationSourceAtop);
        [icon unlockFocus];
        [icon drawInRect:NSMakeRect(round(NSMidX(iconRect)-isz.width/2),round(NSMidY(iconRect)-isz.height/2),isz.width,isz.height)
                fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1.0 respectFlipped:YES hints:nil];
    }
    NSImage *rawChev = [NSImage imageWithSystemSymbolName:@"chevron.right" accessibilityDescription:nil];
    rawChev = [rawChev imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:10.5 weight:NSFontWeightSemibold]];
    NSImage *chev = [[NSImage alloc] initWithSize:rawChev.size];
    [chev lockFocusFlipped:NO];
    [rawChev drawInRect:NSMakeRect(0,0,rawChev.size.width,rawChev.size.height) fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1.0 respectFlipped:NO hints:nil];
    [OTSecondary() set];
    NSRectFillUsingOperation(NSMakeRect(0,0,rawChev.size.width,rawChev.size.height),NSCompositingOperationSourceAtop);
    [chev unlockFocus];
    [chev drawInRect:NSMakeRect(NSWidth(self.bounds)-rawChev.size.width-10,round((NSHeight(self.bounds)-rawChev.size.height)/2),rawChev.size.width,rawChev.size.height)
            fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1.0 respectFlipped:YES hints:nil];
    NSMutableParagraphStyle *style = [NSMutableParagraphStyle new];
    style.lineBreakMode = NSLineBreakByTruncatingMiddle;
    NSDictionary *attrs = @{
        NSFontAttributeName:[NSFont systemFontOfSize:12.5 weight:NSFontWeightMedium],
        NSForegroundColorAttributeName:NSColor.labelColor,
        NSParagraphStyleAttributeName:style
    };
    CGFloat textX = NSMaxX(iconRect)+9;
    CGFloat textW = MAX(1,NSWidth(self.bounds)-textX-24);
    [self.title drawInRect:NSMakeRect(textX,7,textW,16) withAttributes:attrs];
    NSDictionary *subAttrs = @{
        NSFontAttributeName:[NSFont systemFontOfSize:11 weight:NSFontWeightRegular],
        NSForegroundColorAttributeName:OTSecondary(),
        NSParagraphStyleAttributeName:style
    };
    [OTFileSubtitle(self.title) drawInRect:NSMakeRect(textX,23,textW,14) withAttributes:subAttrs];
}
@end

@interface OTMessageMenu : NSMenu
@property NSDictionary *message;
@end
@implementation OTMessageMenu
@end

@interface OTTimeline : NSTableView
@property NSArray *rows;
@property NSArray<NSNumber *> *heights;
@property NSArray *contentKey;
@property NSNumber *highlight;
@end
@implementation OTTimeline
- (instancetype)init {
    if ((self = [super initWithFrame:NSZeroRect])) {
        self.headerView = nil;
        self.style = NSTableViewStylePlain;
        self.intercellSpacing = NSZeroSize;
        self.backgroundColor = NSColor.clearColor;
        self.selectionHighlightStyle = NSTableViewSelectionHighlightStyleNone;
        self.columnAutoresizingStyle = NSTableViewNoColumnAutoresizing;
        [self addTableColumn:[[NSTableColumn alloc] initWithIdentifier:@"content"]];
    }
    return self;
}
@end

typedef struct {
    NSRect chat, thread;
} OTConversationFrames;

static OTConversationFrames conversationFrames(NSRect bounds, BOOL threadOpen) {
    if (!threadOpen) return (OTConversationFrames){bounds, NSZeroRect};
    CGFloat width = NSWidth(bounds) - 1;
    CGFloat minimumChat = 390, minimumThread = 280;
    if (width < minimumChat + minimumThread) return (OTConversationFrames){NSZeroRect, bounds};
    CGFloat thread = MIN(395,MAX(minimumThread,floor(width*.37)));
    return (OTConversationFrames){
        NSMakeRect(0,0,width-thread,NSHeight(bounds)),
        NSMakeRect(NSWidth(bounds)-thread,0,thread,NSHeight(bounds))
    };
}

@interface OTConversation () <NSTextViewDelegate, NSTableViewDelegate, NSTableViewDataSource, NSMenuDelegate, NSSearchFieldDelegate, NSDraggingDestination>
@end

@implementation OTConversation {
    OTEmit _emit;
    NSDictionary *_model, *_parent, *_room;
    OTChatSurface *_chrome;
    NSScrollView *_mainScroll, *_threadScroll;
    OTChatInput *_composer, *_reply, *_edit;
    NSDateFormatter *_dayFormat;
    OTChatInput *_focusOnLayout;
    BOOL _refresh;
    NSMutableDictionary *_offsets;
    NSSearchField *_find;
    NSTextField *_count;
    NSButton *_latest, *_back, *_findPrev, *_findNext;
    NSView *_findBar;
    NSNumber *_pendingJump;
    NSScrollView *_jumpScroll;
    NSInteger _match;
    BOOL _draggingFile;
}

- (BOOL)isFlipped { return YES; }

- (OTChatInput *)input:(NSString *)placeholder change:(NSString *)change submit:(NSString *)submit {
    OTChatInput *input = [[OTChatInput alloc] initWithFrame:NSMakeRect(0,0,200,24)];
    input.change = change;
    input.submit = submit;
    input.placeholder = placeholder;
    [input setAccessibilityLabel:placeholder];
    input.delegate = self;
    input.richText = NO;
    input.importsGraphics = NO;
    input.allowsUndo = YES;
    input.drawsBackground = NO;
    input.font = [NSFont systemFontOfSize:14];
    input.textContainerInset = NSMakeSize(0,3);
    input.verticallyResizable = YES;
    input.horizontallyResizable = NO;
    input.autoresizingMask = NSViewWidthSizable;
    input.textContainer.containerSize = NSMakeSize(200, CGFLOAT_MAX);
    input.textContainer.widthTracksTextView = YES;
    scrollView(self,input,placeholder).hidden = YES;
    return input;
}

- (instancetype)initWithEmit:(OTEmit)emit {
    if ((self = [super initWithFrame:NSZeroRect])) {
        _emit = [emit copy];
        _chrome = [OTChatSurface new];
        [self addSubview:_chrome];
        _back = [NSButton new];
        OTStyleBackButton(_back,YES);
        _back.target = self;
        _back.action = @selector(performAction:);
        _back.hidden = YES;
        [self addSubview:_back];
        _dayFormat = [NSDateFormatter new];
        _dayFormat.dateStyle = NSDateFormatterMediumStyle;
        _dayFormat.doesRelativeDateFormatting = YES;
        _mainScroll = scrollView(self,[self newTimeline],@"Messages");
        _threadScroll = scrollView(self,[self newTimeline],@"Thread replies");
        _offsets = [NSMutableDictionary dictionary];
        _latest = [NSButton buttonWithImage:[NSImage imageWithSystemSymbolName:@"chevron.down" accessibilityDescription:@"Latest message"]
                                      target:self action:@selector(scrollToLatest)];
        _latest.accessibilityLabel = _latest.toolTip = @"Latest message";
        _latest.hidden = YES;
        [self addSubview:_latest];
        for (NSScrollView *scroll in @[_mainScroll,_threadScroll]) {
            scroll.contentView.postsBoundsChangedNotifications = YES;
            [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(scrolled:)
                name:NSViewBoundsDidChangeNotification object:scroll.contentView];
        }
        _composer = [self input:@"Write a message" change:@"ComposerChange" submit:@"SendMessage"];
        __weak OTConversation *weakSelf = self;
        _composer.onAttachFile = ^(NSString *path) {
            [weakSelf attachFileFromUser:path];
        };
        _reply = [self input:@"Reply in thread" change:@"ThreadComposerChange" submit:@"SendThreadReply"];
        _edit = [self input:@"Edit message" change:@"EditFieldChange" submit:@"CommitEdit"];
        [self registerForDraggedTypes:@[NSPasteboardTypeFileURL]];
        [NSWorkspace.sharedWorkspace.notificationCenter addObserver:self selector:@selector(displayOptionsChanged:)
            name:NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification object:nil];
    }
    return self;
}

- (void)attachFileFromUser:(NSString *)path {
    if (!path.length || !_room || [_model[@"room_channel"] boolValue] || [_model[@"recovering"] boolValue]) return;
    _emit(@"AttachFile", 0, path, @"");
}

- (NSString *)draggedFilePath:(id<NSDraggingInfo>)sender {
    if (!_room || [_model[@"room_channel"] boolValue] || [_model[@"recovering"] boolValue]) return nil;
    NSArray<NSURL *> *urls = [sender.draggingPasteboard readObjectsForClasses:@[NSURL.class]
        options:@{NSPasteboardURLReadingFileURLsOnlyKey:@YES}];
    NSURL *url = urls.firstObject;
    BOOL isDir = NO;
    if (url.isFileURL && [NSFileManager.defaultManager fileExistsAtPath:url.path isDirectory:&isDir] && !isDir)
        return url.path;
    return nil;
}

- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)sender {
    BOOL ok = [self draggedFilePath:sender] != nil;
    if (_draggingFile != ok) { _draggingFile = ok; self.needsDisplay = YES; }
    return ok ? NSDragOperationCopy : NSDragOperationNone;
}

- (NSDragOperation)draggingUpdated:(id<NSDraggingInfo>)sender {
    return [self draggedFilePath:sender] != nil ? NSDragOperationCopy : NSDragOperationNone;
}

- (void)draggingExited:(id<NSDraggingInfo>)sender {
    if (_draggingFile) { _draggingFile = NO; self.needsDisplay = YES; }
}

- (BOOL)performDragOperation:(id<NSDraggingInfo>)sender {
    NSString *path = [self draggedFilePath:sender];
    if (_draggingFile) { _draggingFile = NO; self.needsDisplay = YES; }
    if (!path) return NO;
    [self attachFileFromUser:path];
    return YES;
}

- (void)displayOptionsChanged:(NSNotification *)note {
    if (!OTMotionEnabled()) [_findBar.layer removeAnimationForKey:@"ot.navigation"];
    _refresh = YES;
    self.needsDisplay = YES;
    self.needsLayout = YES;
}

- (void)setSidebarHidden:(BOOL)hidden {
    if (hidden == _sidebarHidden) return;
    _sidebarHidden = hidden;
    _refresh = YES;
    self.needsLayout = YES;
}

- (void)drawRect:(NSRect)dirty {
    OTDrawPane(self,OTCanvas(),0.95);
    if (_parent) {
        NSRect thread = conversationFrames(self.bounds,YES).thread;
        [[OTSidebarColor() colorWithAlphaComponent:.55] setFill];
        NSRectFillUsingOperation(thread,NSCompositingOperationSourceOver);
        [NSColor.separatorColor setFill];
        NSRectFillUsingOperation(NSMakeRect(NSMinX(thread)-1,0,1,NSHeight(thread)),NSCompositingOperationSourceOver);
    }
    if (_draggingFile) {
        NSBezierPath *drop = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds,6,6) xRadius:12 yRadius:12];
        [[OTAccent() colorWithAlphaComponent:.08] setFill];
        [drop fill];
        CGFloat pattern[] = {6, 4};
        [drop setLineDash:pattern count:2 phase:0];
        drop.lineWidth = 2;
        [[OTAccent() colorWithAlphaComponent:.7] setStroke];
        [drop stroke];
    }
}

- (void)sync:(OTChatInput *)input text:(NSString *)text reset:(BOOL)reset {
    if (reset) {
        [input unmarkText];
        [input.undoManager removeAllActionsWithTarget:input];
    }
    if (input.hasMarkedText || [input.string isEqualToString:text]) return;
    input.string = text ?: @"";
    input.selectedRange = NSMakeRange(input.string.length,0);
    [input scrollRangeToVisible:input.selectedRange];
}

- (void)apply:(NSDictionary *)model {
    if ([_model isEqual:model]) return;
    BOOL roomChanged = ![_model[@"room_id"] isEqual:model[@"room_id"]];
    uint64_t edit = [model[@"editing_msg_id"] unsignedLongLongValue];
    uint64_t thread = [model[@"open_thread_msg_id"] unsignedLongLongValue];
    BOOL editChanged = roomChanged || [_model[@"editing_msg_id"] unsignedLongLongValue] != edit;
    BOOL threadChanged = roomChanged || [_model[@"open_thread_msg_id"] unsignedLongLongValue] != thread;
    if (threadChanged || [model[@"signed_out"] boolValue]) [self closeFind];
    if (roomChanged || (threadChanged && thread)) ((OTTimeline *)_mainScroll.documentView).highlight = nil;
    if ([model[@"signed_out"] boolValue]) _latest.hidden = YES;
    if (roomChanged || (threadChanged && _jumpScroll == _threadScroll)) _pendingJump = nil;

    if ([model[@"jump_id"] unsignedLongLongValue] && ![model[@"jump_serial"] isEqual:_model[@"jump_serial"]]) {
        _pendingJump = model[@"jump_id"];
        _jumpScroll = thread ? _threadScroll : _mainScroll;
    }
    BOOL hadThread = _parent != nil;
    if ([_model[@"dark_mode"] boolValue] != [model[@"dark_mode"] boolValue]) self.needsDisplay = YES;
    _model = model;
    _room = findBy(model[@"rooms"], @"index", model[@"selected_room"]);
    _parent = thread ? findBy(model[@"messages"], @"id", model[@"open_thread_msg_id"]) : nil;
    if (hadThread != (_parent != nil)) self.needsDisplay = YES;
    if (threadChanged && _parent == nil && hadThread) {
        OTTimeline *previous = _threadScroll.documentView;
        if (previous.contentKey && NSMaxY(_threadScroll.documentVisibleRect) < NSHeight(previous.frame)-12)
            _offsets[@[previous.contentKey[0],previous.contentKey[1]]] = @(NSMinY(_threadScroll.documentVisibleRect));
    }
    if (!_room && ((OTTimeline *)_mainScroll.documentView).contentKey)
        _mainScroll.documentView = [self newTimeline];
    if (!_parent && ((OTTimeline *)_threadScroll.documentView).contentKey)
        _threadScroll.documentView = [self newTimeline];
    if ([model[@"signed_out"] boolValue]) [_offsets removeAllObjects];
    [self sync:_composer text:model[@"composer"] reset:roomChanged];
    [self sync:_reply text:model[@"thread_composer"] reset:threadChanged];
    [self sync:_edit text:model[@"edit_field"] reset:editChanged];
    if (roomChanged) _focusOnLayout = nil;
    else if (threadChanged && _parent) _focusOnLayout = _reply;
    else if (editChanged || threadChanged) _focusOnLayout = edit ? _edit : _parent ? _reply : _composer;
    _refresh = YES;
    self.needsLayout = YES;
}

- (void)focusComposer {
    [self layoutSubtreeIfNeeded];
    if (!_room) return;
    OTChatInput *input = _parent ? _reply : !_edit.enclosingScrollView.hidden ? _edit : _composer;
    [self.window makeFirstResponder:input];
}

- (void)textDidChange:(NSNotification *)note {
    OTChatInput *input = note.object;
    if (!input.hasMarkedText) _emit(input.change,0,input.string,@"");
}

- (BOOL)textView:(NSTextView *)view doCommandBySelector:(SEL)command {
    if (view.hasMarkedText) return NO;
    OTChatInput *input = (OTChatInput *)view;
    if (command == @selector(insertNewline:)) {
        if (NSApp.currentEvent.modifierFlags & NSEventModifierFlagShift) [view insertText:@"\n" replacementRange:view.selectedRange];
        else if (![_model[@"recovering"] boolValue] && [input.string stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length)
            _emit(input.submit,0,@"",@"");
        return YES;
    }
    if (command == @selector(cancelOperation:)) {
        _emit(@"EscapeKey",0,@"",@"");
        return YES;
    }
    return NO;
}

static NSArray *action(NSString *name, NSNumber *mid, NSString *value) {
    return @[name, mid ?: @0, value ?: @""];
}

- (void)performAction:(id)sender {
    NSArray *args = [sender isKindOfClass:NSMenuItem.class] ? [sender representedObject] : [[sender cell] representedObject];
    NSString *name = args[0];
    if ([name isEqual:@"DeleteMsg"]) {
        NSAlert *alert = [NSAlert new];
        alert.messageText = @"Delete this message?";
        alert.informativeText = @"This removes the message from the conversation.";
        [alert addButtonWithTitle:@"Cancel"];
        [alert addButtonWithTitle:@"Delete"].hasDestructiveAction = YES;
        NSNumber *roomID = _model[@"room_id"];
        [alert beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse result) {
            if (result == NSAlertSecondButtonReturn && [roomID isEqual:self->_model[@"room_id"]])
                self->_emit(name,[args[1] unsignedLongLongValue],@"",@"");
        }];
        return;
    }
    _emit(name,[args[1] unsignedLongLongValue],args[2],args.count > 3 ? args[3] : @"");
    if ([name hasPrefix:@"Insert"] || [name isEqual:@"SendMessage"]) [self.window makeFirstResponder:_composer];
    if ([name isEqual:@"SetThreadReplyTarget"] || [name isEqual:@"SendThreadReply"]) [self.window makeFirstResponder:_reply];
}

- (NSButton *)button:(OTChatSurface *)parent frame:(NSRect)rect title:(NSString *)title icon:(NSString *)symbol event:(NSArray *)event {
    if (!parent) return nil;
    OTChatButton *button = [parent reuse:OTChatButton.class];
    if (!button) {
        button = [[OTChatButton alloc] initWithFrame:rect];
        button.bezelStyle = NSBezelStyleSmallSquare;
        button.bordered = NO;
        button.target = self;
        button.font = [NSFont systemFontOfSize:12 weight:NSFontWeightMedium];
        [parent addSubview:button];
    }
    button.prominentSend = NO;
    button.hoverCircle = NO;
    button.pillTint = nil;
    button.action = @selector(performAction:);
    button.cell.representedObject = event;
    if (button.isAccessibilitySelected) button.accessibilitySelected = NO;
    if (button.menu) button.menu = nil;
    button.frame = rect;
    if (!button.enabled) button.enabled = YES;
    button.cell.lineBreakMode = NSLineBreakByTruncatingTail;
    if (![button.title isEqual:title] || ![button.symbol isEqual:symbol]) {
        button.title = title;
        button.symbol = symbol;
        button.alignment = NSTextAlignmentCenter;
        NSImage *icon = symbol ? [NSImage imageWithSystemSymbolName:symbol accessibilityDescription:title] : nil;
        CGFloat points = NSHeight(rect) >= 36 ? 18 : 13;
        button.image = [icon imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:points weight:NSFontWeightRegular]];
        button.imagePosition = symbol ? NSImageOnly : NSNoImage;
    }
    if (![button.toolTip isEqual:title]) button.toolTip = title;
    if (![button.accessibilityLabel isEqual:title]) button.accessibilityLabel = title;
    NSColor *tint = symbol ? (NSHeight(rect) >= 36 ? NSColor.labelColor : OTSecondary()) : OTAccent();
    if (![button.contentTintColor isEqual:tint]) button.contentTintColor = tint;
    return button;
}

- (void)item:(NSMenu *)menu title:(NSString *)title icon:(NSString *)icon event:(NSArray *)event {
    NSMenuItem *item = [menu addItemWithTitle:title action:@selector(performAction:) keyEquivalent:@""];
    item.target = self;
    item.representedObject = event;
    if (icon) item.image = [NSImage imageWithSystemSymbolName:icon accessibilityDescription:nil];
}

- (void)showMenu:(NSButton *)button {
    [button.menu popUpMenuPositioningItem:nil atLocation:NSMakePoint(0,NSHeight(button.bounds)) inView:button];
}

- (void)menuNeedsUpdate:(NSMenu *)menu {
    if (![menu isKindOfClass:OTMessageMenu.class] || menu.numberOfItems) return;
    NSDictionary *msg = ((OTMessageMenu *)menu).message;
    NSNumber *mid = msg[@"id"];
    [self item:menu title:@"Reply in thread" icon:@"arrowshape.turn.up.left" event:action(@"OpenThread",mid,nil)];
    NSMenuItem *reactions = [menu addItemWithTitle:@"Add reaction" action:nil keyEquivalent:@""];
    reactions.image = [NSImage imageWithSystemSymbolName:@"face.smiling" accessibilityDescription:nil];
    reactions.submenu = [self emojiMenuForMessage:mid];
    [self item:menu title:@"Forward…" icon:@"arrowshape.turn.up.right" event:action(@"OpenForward",mid,nil)];
    [self item:menu title:@"Copy text" icon:@"doc.on.doc" event:action(@"CopyText",nil,msg[@"body"])];
    [self item:menu title:@"Copy message link" icon:@"link" event:action(@"CopyMsgLink",mid,nil)];
    [menu addItem:NSMenuItem.separatorItem];
    [self item:menu title:[msg[@"pinned"] boolValue] ? @"Unpin" : @"Pin" icon:@"pin" event:action(@"TogglePinMessage",mid,nil)];
    [self item:menu title:[msg[@"saved"] boolValue] ? @"Remove from saved" : @"Save" icon:@"bookmark" event:action(@"ToggleSaveMessage",mid,nil)];
    [self item:menu title:[msg[@"translated_body"] length] ? @"Hide translation" : @"Translate" icon:@"globe" event:action(@"TranslateMsg",mid,nil)];
    [self item:menu title:[msg[@"reminder_due_ms"] longLongValue] ? @"Remove reminder" : @"Remind me" icon:@"bell" event:action(@"ToggleReminder",mid,nil)];
    if ([msg[@"from_me"] boolValue]) {
        [menu addItem:NSMenuItem.separatorItem];
        [self item:menu title:@"Edit…" icon:@"pencil" event:action(@"StartEdit",mid,nil)];
        [self item:menu title:@"Delete…" icon:@"trash" event:action(@"DeleteMsg",mid,nil)];
    }
}

- (NSMenu *)emojiMenuForMessage:(NSNumber *)mid {
    NSMenu *menu = [NSMenu new];
    if (!mid) {
        for (NSString *recent in _model[@"recent_emojis"]) {
            NSString *glyph = findBy(_model[@"reaction_keys"],@"key",recent)[@"glyph"];
            BOOL custom = findBy(_model[@"custom_emojis"],@"display_name",recent) != nil;
            if (!custom && !glyph && !findBy(_model[@"emoji_catalog"],@"glyph",recent)) continue;
            NSString *title = custom ? [NSString stringWithFormat:@":%@:",recent] : glyph ?: recent;
            [self item:menu title:title icon:nil event:action(custom ? @"InsertCustomEmoji" : @"InsertShortcode",nil,custom ? recent : title)];
            if (menu.numberOfItems == 6) break;
        }
        if (menu.numberOfItems) [menu addItem:NSMenuItem.separatorItem];
    }
    for (NSDictionary *entry in _model[mid ? @"reaction_keys" : @"emoji_catalog"]) {
        NSString *title = [NSString stringWithFormat:@"%@  %@",entry[@"glyph"],entry[@"label"]];
        if (![menu itemWithTitle:title])
            [self item:menu title:title icon:nil event:action(mid ? @"React" : @"InsertShortcode",mid,entry[mid ? @"key" : @"glyph"])];
    }
    NSArray *custom = _model[@"custom_emojis"];
    if (custom.count) [menu addItem:NSMenuItem.separatorItem];
    for (NSUInteger i=0; i<custom.count; i++) {
        NSString *name = custom[i][@"display_name"];
        [self item:menu title:[NSString stringWithFormat:@":%@:",name] icon:nil
             event:mid ? action(@"ReactCustom",mid,@(i).stringValue) : action(@"InsertCustomEmoji",nil,name)];
    }
    NSString *notice = _model[@"custom_emoji_notice"];
    if (!custom.count && notice.length) {
        [menu addItem:NSMenuItem.separatorItem];
        NSMenuItem *item = [menu addItemWithTitle:notice action:NULL keyEquivalent:@""];
        item.enabled = NO;
    }
    return menu;
}

- (void)chooseEmoji:(NSButton *)button {
    NSMenu *menu = [self emojiMenuForMessage:button.cell.representedObject];
    [menu popUpMenuPositioningItem:nil atLocation:NSMakePoint(0,NSHeight(button.bounds)) inView:button];
}

static NSImage *OTMonoSymbol(NSString *name, CGFloat points, NSFontWeight weight, NSString *desc) {
    NSImage *icon = [NSImage imageWithSystemSymbolName:name accessibilityDescription:desc];
    if (!icon) return nil;
    NSImageSymbolConfiguration *size = [NSImageSymbolConfiguration configurationWithPointSize:points weight:weight];
    if (@available(macOS 13.0, *)) {
        size = [size configurationByApplyingConfiguration:[NSImageSymbolConfiguration configurationPreferringMonochrome]];
    }
    return [icon imageWithSymbolConfiguration:size];
}

static CGFloat textSpan(NSString *text, CGFloat size, NSFontWeight weight) {
    return ceil([text sizeWithAttributes:@{NSFontAttributeName:[NSFont systemFontOfSize:size weight:weight]}].width);
}

static CGFloat fileWidth(NSString *name) {
    return MAX(196, textSpan(name,12.5,NSFontWeightMedium)+76);
}

- (CGFloat)attachments:(NSDictionary *)msg in:(OTChatSurface *)card x:(CGFloat)x y:(CGFloat)y width:(CGFloat)width {
    NSDictionary *preview = msg[@"link_preview"];
    BOOL loaded = [preview[@"url"] length] > 0;
    NSString *url = loaded ? preview[@"url"] : msg[@"url"];
    BOOL inlineMedia = !loaded && OTPublicMediaURL(url);
    if (inlineMedia) {
        CGFloat mediaW = MIN(width, 240);
        CGFloat mediaH = 140;
        OTChatSurface *mediaCard = surface(card, NSMakeRect(x, y + 6, mediaW, mediaH), [OTAccent() colorWithAlphaComponent:.06], 10);
        if (mediaCard) {
            NSImageView *img = [mediaCard reuse:NSImageView.class];
            if (!img) {
                img = [NSImageView new];
                img.imageScaling = NSImageScaleProportionallyUpOrDown;
                img.wantsLayer = YES;
                img.layer.cornerRadius = 10;
                img.layer.masksToBounds = YES;
                [mediaCard addSubview:img];
            }
            img.frame = mediaCard.bounds;
            img.animates = OTMotionEnabled();
            img.accessibilityLabel = msg[@"body"] ?: @"Media";
            OTLoadPublicImage(url, img);
            NSButton *open = [self button:mediaCard frame:mediaCard.bounds title:@"" icon:nil event:action(@"OpenMsgUrl", nil, url)];
            open.accessibilityLabel = @"Open media";
            open.toolTip = url;
        }
        y += mediaH + 6;
    } else if (url.length) {
        OTChatSurface *link = surface(card,NSMakeRect(x,y+6,width,30),OTColor(0xF5F7FC,0x202636),9);
        if (link) {
            link.stroke = OTControlStroke();
            link.strokeWidth = 0.5;
            link.accentStripeColor = OTAccent();
        }
        CGFloat top = 6;
        if ([preview[@"title"] length]) {
            label(link,preview[@"title"],NSMakeRect(13,top+1,width-22,17),13,NSFontWeightSemibold,NSColor.labelColor);
            top += 19;
        }
        if ([preview[@"description"] length])
            top = paragraph(link,preview[@"description"],13,top+2,width-22,12,OTSecondary());
        BOOL canPreview = !loaded && ([url.lowercaseString hasPrefix:@"https://"] || [url.lowercaseString hasPrefix:@"http://"]);
        NSButton *open = [self button:link frame:NSMakeRect(13,top+2,width-(canPreview?88:22),22) title:url icon:nil event:action(@"OpenMsgUrl",nil,url)];
        if (open) {
            NSMutableParagraphStyle *lp = [NSMutableParagraphStyle new];
            lp.lineBreakMode = NSLineBreakByTruncatingTail;
            lp.alignment = NSTextAlignmentLeft;
            BOOL outBubble = !([_model[@"room_channel"] boolValue]) && [msg[@"from_me"] boolValue] && ![msg[@"deleted"] boolValue] && [msg[@"delivery_state"] integerValue] != 2;
            NSColor *linkInk = outBubble ? OTColor(0x233587,0xDCE5FF) : OTColor(0x2F44AD,0xA8BCFF);
            open.attributedTitle = [[NSAttributedString alloc] initWithString:url attributes:@{
                NSFontAttributeName:[NSFont systemFontOfSize:12 weight:NSFontWeightMedium],
                NSForegroundColorAttributeName:linkInk,
                NSUnderlineStyleAttributeName:@(NSUnderlineStyleSingle),
                NSParagraphStyleAttributeName:lp
            }];
            open.alignment = NSTextAlignmentLeft;
        }
        if (canPreview) {
            OTChatButton *prevBtn = (OTChatButton *)[self button:link frame:NSMakeRect(width-74,top+2,66,22) title:@"Preview" icon:nil event:action(@"FetchMsgPreview",msg[@"id"],url)];
            prevBtn.pillTint = OTAccent();
        }
        CGFloat linkHeight = top + 29;
        [link setFrameSize:NSMakeSize(width,linkHeight)];
        y += linkHeight+6;
    }
    for (NSDictionary *file in msg[@"file_attachments"]) {
        NSString *name = file[@"name"];
        CGFloat span = MIN(width,fileWidth(name));
        OTChatSurface *tile = surface(card,NSMakeRect(x,y+6,span,44),OTColor(0xF4F6FB,0x202636),10);
        if (tile) {
            tile.stroke = OTControlStroke();
            tile.strokeWidth = 0.5;
        }
        NSString *lower = name.lowercaseString;
        NSString *sym = ([lower hasSuffix:@".png"] || [lower hasSuffix:@".jpg"] || [lower hasSuffix:@".jpeg"] || [lower hasSuffix:@".webp"] || [lower hasSuffix:@".gif"]) ? @"photo" :
                        ([lower hasSuffix:@".zip"] || [lower hasSuffix:@".tar"] || [lower hasSuffix:@".gz"]) ? @"doc.zipper" : @"doc.text.fill";
        OTFileButton *button = tile ? [tile reuse:OTFileButton.class] : nil;
        if (tile && !button) {
            button = [[OTFileButton alloc] initWithFrame:tile.bounds];
            button.bordered = NO;
            button.target = self;
            button.action = @selector(performAction:);
            [tile addSubview:button];
        }
        if (button) {
            button.frame = tile.bounds;
            button.title = name;
            button.symbol = sym;
            button.cell.representedObject = @[@"OpenFilePreview",@0,name,file[@"url"]];
            button.iconTileColor = [OTAccent() colorWithAlphaComponent:OTIsDarkAppearance(self.effectiveAppearance) ? 0.18 : 0.11];
            button.image = OTMonoSymbol(sym,14,NSFontWeightMedium,nil);
            button.accessibilityLabel = [@"Preview " stringByAppendingString:name];
            button.toolTip = button.accessibilityLabel;
            button.needsDisplay = YES;
        }
        y += 50;
    }
    for (NSString *text in msg[@"attachments"]) {
        if ([msg[@"file_attachments"] count] && [text hasPrefix:@"File: "]) continue;
        if (inlineMedia && ([text isEqual:@"GIF"] || [text isEqual:@"Image"] || [text hasPrefix:@"GIF: "] || [text hasPrefix:@"Image: "])) continue;
        y = paragraph(card,text,x,y+4,width,12,NSColor.secondaryLabelColor);
    }
    return y;
}

- (CGFloat)footer:(NSDictionary *)msg in:(OTChatSurface *)card x:(CGFloat)originX y:(CGFloat)y width:(CGFloat)width {
    NSMutableArray *reactions = [NSMutableArray arrayWithArray:msg[@"reactions"]];
    if ([msg[@"likes"] integerValue] && !findBy(reactions,@"key",@"like"))
        [reactions addObject:@{@"key":@"like",@"count":msg[@"likes"],@"by_me":msg[@"liked_by_me"] ?: @NO}];
    CGFloat x = 0;
    for (NSDictionary *entry in reactions) {
        if (![entry[@"count"] integerValue]) continue;
        NSString *key = entry[@"key"];
        NSString *glyph = findBy(_model[@"reaction_keys"],@"key",key)[@"glyph"] ?: [NSString stringWithFormat:@":%@:",key];
        NSString *text = [NSString stringWithFormat:@"%@  %@",glyph,entry[@"count"]];
        CGFloat w = MIN(width,textSpan(text,13,NSFontWeightRegular)+20);
        if (x+w > width) { x=0; y+=28; }
        BOOL mine = [entry[@"by_me"] boolValue];
        BOOL dark = OTIsDarkAppearance(self.effectiveAppearance);
        NSColor *fill = mine ? OTSelection() : (dark ? [NSColor.whiteColor colorWithAlphaComponent:0.09] : [NSColor.blackColor colorWithAlphaComponent:0.045]);
        OTChatSurface *chip = surface(card,NSMakeRect(originX+x,y+5,w,24),fill,12);
        if (chip) {
            chip.stroke = mine ? (dark ? [OTRGB(0x9FB0FF) colorWithAlphaComponent:0.35] : nil) : OTControlStroke();
            chip.strokeWidth = chip.stroke ? 0.5 : 0;
        }
        NSButton *button = [self button:chip frame:chip.bounds title:text icon:nil event:action(@"React",msg[@"id"],key)];
        button.font = OTTabularFont(12, mine ? NSFontWeightSemibold : NSFontWeightMedium);
        button.contentTintColor = mine ? NSColor.whiteColor : OTColor(0x3D4761,0xD7DDF0);
        button.accessibilitySelected = mine;
        button.toolTip = [NSString stringWithFormat:@"%@ %@ reaction",mine ? @"Remove" : @"Add",key];
        [button setAccessibilityLabel:[NSString stringWithFormat:@"%@, %@ total",button.toolTip,entry[@"count"]]];
        x+=w+5;
    }
    if ([msg[@"replies"] count]) {
        if (x+108 > width && x>0) { y+=28; x=0; }
        NSString *title = replyCount(msg[@"replies"]);
        NSButton *button = [self button:card frame:NSMakeRect(originX+x,y+5,MIN(width-x,108),24) title:title icon:nil event:action(@"OpenThread",msg[@"id"],nil)];
        button.image = OTMonoSymbol(@"bubble.left.and.bubble.right",11.5,NSFontWeightMedium,nil);
        button.imagePosition = NSImageLeading;
        button.alignment = NSTextAlignmentLeft;
        x++;
    }
    return y+(x>0?29:0);
}

static NSString *messageStatus(NSDictionary *msg) {
    NSMutableArray *tags = [NSMutableArray array];
    NSInteger importance = [msg[@"importance"] integerValue];
    if (importance) [tags addObject:importance==2 ? @"Urgent" : @"Important"];
    if ([msg[@"urgent_acked"] boolValue]) [tags addObject:@"Acknowledged"];
    if ([msg[@"pinned"] boolValue]) [tags addObject:@"Pinned"];
    if ([msg[@"saved"] boolValue]) [tags addObject:@"Saved"];
    if ([msg[@"reminder_due_ms"] longLongValue]>0) [tags addObject:@"Reminder set"];
    NSInteger delivery = [msg[@"delivery_state"] integerValue];
    if (delivery == 1) [tags addObject:@"Sending…"];
    if (delivery == 2) [tags addObject:@"Failed"];
    return [tags componentsJoinedByString:@"  ·  "];
}

- (CGFloat)message:(NSDictionary *)msg in:(OTMessageRow *)doc width:(CGFloat)roomWidth at:(CGFloat)y thread:(BOOL)thread parent:(BOOL)parent continued:(BOOL)continued continues:(BOOL)continues {
    NSNumber *mid = msg[@"id"];
    BOOL mine = [msg[@"from_me"] boolValue];
    BOOL channel = [_model[@"room_channel"] boolValue];
    BOOL deleted = [msg[@"deleted"] boolValue];
    BOOL target = thread && !parent && [mid isEqual:_model[@"thread_reply_target_id"]];
    BOOL threadRoot = !thread && [mid isEqual:_parent[@"id"]];
    BOOL selected = target || (!thread && [mid isEqual:_model[@"editing_msg_id"]]);
    BOOL bubble = !thread && !channel;
    CGFloat margin = roomWidth < 430 ? OTChatMargin : MIN(24,floor(roomWidth*.035));
    if (bubble && !continued) y += 7;
    BOOL face = !thread && (!mine || channel) && roomWidth >= 400;
    BOOL threadFace = thread && roomWidth >= 320;
    CGFloat avatarLead = face ? 38 : (threadFace ? 34 : 0);
    CGFloat width = roomWidth-margin*2-avatarLead;
    NSString *baseTime = messageTime(msg);
    BOOL edited = !deleted && [msg[@"edited"] boolValue];
    NSString *stamp = edited ? [NSString stringWithFormat:@"Edited · %@", baseTime] : baseTime;
    BOOL sent = mine && bubble && !deleted && ![msg[@"delivery_state"] integerValue];
    BOOL read = sent && [msg[@"read"] boolValue];
    if (sent) stamp = [stamp stringByAppendingString:read ? @"  ✓✓" : @"  ✓"];
    CGFloat timeWidth = MIN(156,ceil([stamp sizeWithAttributes:@{NSFontAttributeName:OTTabularFont(11,NSFontWeightRegular)}].width)+(read ? 2 : 6));
    BOOL files = [msg[@"file_attachments"] count] > 0;
    BOOL preview = [msg[@"url"] length] || [msg[@"link_preview"][@"url"] length] || [msg[@"translated_body"] length]
                   || (!files && [msg[@"attachments"] count]);
    BOOL hasFooter = [msg[@"replies"] count] || [msg[@"likes"] integerValue] || [msg[@"reactions"] count];
    BOOL quickReply = channel && !thread && !deleted;
    CGFloat menuWidth = channel && !thread && !deleted ? (quickReply ? 54 : 24) : 0;
    NSInteger importance = [msg[@"importance"] integerValue];
    BOOL failed = [msg[@"delivery_state"] integerValue] == 2;
    BOOL retry = !thread && failed;
    BOOL acknowledge = !thread && !mine && importance == 2 && ![msg[@"urgent_acked"] boolValue];
    NSString *status = deleted ? nil : messageStatus(msg);
    BOOL statusIcon = !deleted && (failed || importance > 0 || [msg[@"pinned"] boolValue] || [msg[@"saved"] boolValue]);
    NSString *replyTo = deleted ? nil : msg[@"reply_to_sender"];
    NSString *rawExcerpt = deleted ? nil : msg[@"reply_to_excerpt"];
    NSString *replyExcerpt = [rawExcerpt isKindOfClass:NSString.class] && rawExcerpt.length ? rawExcerpt : nil;
    CGFloat actionWidth = retry ? 54 : acknowledge ? 96 : 0;
    BOOL inlineTime = NO;
    if (bubble) {
        CGFloat natural = textSpan(msg[@"body"],14,NSFontWeightRegular);
        width = MIN(width-30,MIN(570,floor(roomWidth*.82)));
        CGFloat padded = natural + 30;
        inlineTime = !files && !preview && !hasFooter && padded+timeWidth+8 <= width && ![msg[@"body"] containsString:@"\n"];
        if (inlineTime) padded += timeWidth+8;
        CGFloat senderWidth = mine || continued ? 0 : textSpan(msg[@"sender"],13,NSFontWeightSemibold);
        CGFloat minimum = preview ? 390 : MAX(78,MIN(360,senderWidth+30));
        if (!inlineTime) minimum = MAX(minimum,timeWidth+28);
        if (status.length) {
            CGFloat tagWidth = textSpan(status,11,NSFontWeightRegular) + (statusIcon ? 16 : 0);
            minimum = MAX(minimum,MIN(390,tagWidth+actionWidth+40));
        }
        if (replyTo.length) {
            if (replyExcerpt.length) {
                CGFloat replyWidth = MAX(textSpan(replyTo,11.5,NSFontWeightSemibold),MIN(260,textSpan(replyExcerpt,11.5,NSFontWeightRegular)));
                minimum = MAX(minimum,MIN(360,replyWidth+52));
            } else {
                CGFloat replyWidth = textSpan(replyTo,12,NSFontWeightMedium);
                minimum = MAX(minimum,MIN(320,replyWidth+47));
            }
        }
        for (NSDictionary *file in msg[@"file_attachments"])
            minimum = MAX(minimum,MIN(390,fileWidth(file[@"name"])+30));
        if (hasFooter) minimum = MAX(minimum,180);
        width = MIN(width,MAX(minimum,padded));
    }
    CGFloat x = bubble && mine ? roomWidth-margin-width : margin+avatarLead;
    BOOL dark = OTIsDarkAppearance(self.effectiveAppearance);
    NSColor *accent = OTAccent();
    NSColor *fill = deleted ? [OTColor(0x1D2742,0xE6ECFF) colorWithAlphaComponent:0.04]
        : (thread && !parent) ? nil : OTColor(0xFFFFFF,0x272D3D);
    if (!deleted && bubble && mine) fill = failed ? OTColor(0xFDECEF,0x3A2129) : OTColor(0xDBE4FF,0x344474);
    if (!deleted && threadRoot) fill = mine && bubble ? OTColor(0xCEDAFF,0x41538C) : OTColor(0xE7EDFF,0x303B5C);
    if (!deleted && thread && selected) fill = [OTSelection() colorWithAlphaComponent:dark ? 0.22 : 0.10];
    OTTimeline *timeline = thread ? _threadScroll.documentView : _mainScroll.documentView;
    BOOL found = [mid isEqual:timeline.highlight];
    if (found) fill = OTColor(0xE8EEFF,0x293660);
    OTChatSurface *card = surface(doc,NSMakeRect(x,y,width,50),fill,bubble ? 15 : 12);
    card.accessibilityLabel = continued && !mine ? msg[@"sender"] : nil;
    if (card && !thread && !deleted && fill) card.elevated = YES;
    if (card && deleted) {
        card.stroke = [OTColor(0x1D2742,0xE6ECFF) colorWithAlphaComponent:0.14];
        card.strokeWidth = 0.5;
    }
    if (card && !deleted && failed) {
        card.stroke = [OTColor(0xD93845,0xF0525E) colorWithAlphaComponent:0.50];
        card.strokeWidth = 1.0;
    }
    if (card && !deleted && importance == 2 && !thread) card.accentStripeColor = OTColor(0xC2243A,0xF0525E);
    else if (card && !deleted && importance == 1 && !thread) card.accentStripeColor = OTColor(0xC26800,0xF2A93B);
    if (card && threadRoot) { card.stroke = [accent colorWithAlphaComponent:.32]; card.strokeWidth = 1.0; }
    if (card && thread && target) {
        card.accentStripeColor = accent;
        card.stroke = [accent colorWithAlphaComponent:0.30];
        card.strokeWidth = 0.5;
    }
    if (card && found) { card.stroke = accent; card.strokeWidth = 1.5; }
    if (card && ((selected && !(thread && target)) || (!thread && NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast))) {
        card.stroke = selected || threadRoot ? accent : NSColor.labelColor;
        card.strokeWidth = selected ? 1.5 : 1.0;
    }
    BOOL hasAccentStripe = !deleted && ((importance > 0 && !thread) || (thread && target));
    CGFloat bodyX = hasAccentStripe ? 15 : (thread ? 12 : (bubble && !mine ? 13 : 10));
    CGFloat inner = width - bodyX - (bubble ? 12 : (thread ? 14 : 12));
    CGFloat top = 8;
    NSString *senderIdentity = mine && [_model[@"account_label"] length] ? _model[@"account_label"] : msg[@"sender"];
    if (!bubble || (!mine && !continued)) {
        CGFloat reserved = bubble ? 0 : timeWidth+menuWidth+(thread && !parent && !channel ? 36 : 0);
        label(card,msg[@"sender"],NSMakeRect(bodyX,top,MAX(1,inner-reserved),18),13,NSFontWeightSemibold,
              bubble || thread ? senderColor(senderIdentity) : NSColor.labelColor);
        top += 19;
    }
    NSRect postMenu = NSMakeRect(width-29,5,24,24);
    NSButton *quoteBtn = nil;
    if (thread && !deleted && !parent && !channel) {
        NSRect quote = NSMakeRect(width-32,4,24,24);
        OTChatButton *qb = (OTChatButton *)[self button:card frame:quote title:@"Quote reply" icon:@"arrowshape.turn.up.left"
                          event:action(@"SetThreadReplyTarget",target ? @0 : mid,nil)];
        qb.hoverCircle = YES;
        qb.contentTintColor = target ? OTAccent() : OTSecondary();
        quoteBtn = qb;
        top = MAX(top,NSMaxY(quote));
    }
    if (menuWidth) top = MAX(top,NSMaxY(postMenu));
    if (replyTo.length) {
        if (replyExcerpt.length) {
            NSColor *quoteFill = (mine && bubble)
                ? [OTColor(0x1D2D5C,0x162040) colorWithAlphaComponent:dark ? 0.42 : 0.08]
                : [OTColor(0x1D2742,0xE6ECFF) colorWithAlphaComponent:dark ? 0.08 : 0.05];
            OTChatSurface *quoteCard = surface(card,NSMakeRect(bodyX,top,inner,38),quoteFill,8);
            quoteCard.accentStripeColor = (mine && bubble) ? OTColor(0x3D52A6,0x9BB2FF) : accent;
            NSTextField *qSender = label(quoteCard,replyTo,NSMakeRect(12,4,MAX(1,inner-18),15),11.5,NSFontWeightSemibold,
                                         (mine && bubble) ? OTColor(0x283B78,0xDCE5FF) : accent);
            qSender.maximumNumberOfLines = 1;
            qSender.lineBreakMode = NSLineBreakByTruncatingTail;
            NSTextField *qBody = label(quoteCard,replyExcerpt,NSMakeRect(12,19,MAX(1,inner-18),15),11.5,NSFontWeightRegular,
                                       (mine && bubble) ? OTColor(0x374875,0xC4D1F4) : OTSecondary());
            qBody.maximumNumberOfLines = 1;
            qBody.lineBreakMode = NSLineBreakByTruncatingTail;
            quoteCard.toolTip = quoteCard.accessibilityLabel = [NSString stringWithFormat:@"Reply to %@: %@",replyTo,replyExcerpt];
            top += 43;
        } else {
            NSString *relation = [@"↳  " stringByAppendingString:replyTo];
            NSTextField *reply = label(card,relation,NSMakeRect(bodyX,top,inner,17),12,NSFontWeightMedium,OTAccent());
            reply.toolTip = reply.accessibilityLabel = [@"Reply to " stringByAppendingString:replyTo];
            top += 19;
        }
    }
    if (status.length) {
        NSColor *tone = failed || importance==2 ? OTColor(0xB3273E,0xFFAFBC) :
                        importance ? OTColor(0x914700,0xFFC175) : OTSecondary();
        CGFloat line = top;
        CGFloat iconOff = 0;
        if (card && statusIcon) {
            NSString *sym = failed ? @"exclamationmark.circle.fill"
                : importance == 2 ? @"exclamationmark.triangle.fill"
                : importance == 1 ? @"exclamationmark.circle.fill"
                : [msg[@"pinned"] boolValue] ? @"pin.fill" : @"bookmark.fill";
            NSImageView *sIcon = [card reuse:NSImageView.class];
            if (!sIcon) {
                sIcon = [NSImageView new];
                sIcon.imageScaling = NSImageScaleProportionallyDown;
                [card addSubview:sIcon];
            }
            sIcon.image = OTMonoSymbol(sym,10.5,NSFontWeightSemibold,nil);
            sIcon.contentTintColor = [msg[@"pinned"] boolValue] && !failed && !importance ? accent : tone;
            sIcon.frame = NSMakeRect(bodyX,line+(actionWidth ? 5 : 2),12,12);
            iconOff = 16;
        }
        top = paragraph(card,status,bodyX+iconOff,line+(actionWidth ? 4 : 0),MAX(1,inner-actionWidth-iconOff),11,tone)+(actionWidth ? 3 : 5);
        if (actionWidth) {
            NSRect actionFrame = NSMakeRect(bodyX+inner-actionWidth,line,actionWidth,22);
            OTChatButton *button = (OTChatButton *)[self button:card frame:actionFrame
                                      title:retry ? @"Retry" : @"Acknowledge" icon:nil
                                      event:action(retry ? @"RetryFailed" : @"AckUrgent",mid,nil)];
            button.pillTint = tone;
            button.contentTintColor = tone;
            top = MAX(top,NSMaxY(actionFrame));
        }
    }
    CGFloat bodyWidth = inner - (inlineTime ? timeWidth+6 : 0);
    NSString *findQuery = !deleted && _find && _find.stringValue.length ? _find.stringValue : nil;
    if ([msg[@"body"] length] || deleted || !(files || preview)) {
        NSMutableArray<NSString *> *mentions = [NSMutableArray array];
        if ([_model[@"mention_names"] isKindOfClass:NSArray.class]) [mentions addObjectsFromArray:_model[@"mention_names"]];
        if ([_model[@"room_members"] isKindOfClass:NSArray.class]) [mentions addObjectsFromArray:_model[@"room_members"]];
        top = paragraphRich(card,msg[@"body"],bodyX,top,bodyWidth,deleted ? 13 : 14,deleted ? OTSecondary() : NSColor.labelColor,
                            deleted,findQuery,mentions,_model[@"account_label"],bubble && mine && !deleted && !failed);
    } else top -= 4;
    CGFloat bodyBottom = top;
    if (!deleted && !thread && [msg[@"translated_body"] length]) {
        CGFloat subW = inner;
        CGFloat contentW = MAX(1,subW-22);
        CGFloat textH = paragraph(nil,msg[@"translated_body"],0,0,contentW,13,NSColor.labelColor);
        CGFloat subH = 24 + textH + 8;
        NSColor *subFill = (mine && bubble)
            ? [OTColor(0x1D2D5C,0x162040) colorWithAlphaComponent:dark ? 0.42 : 0.08]
            : [OTColor(0x1D2742,0xE6ECFF) colorWithAlphaComponent:dark ? 0.08 : 0.05];
        OTChatSurface *tCard = surface(card,NSMakeRect(bodyX,top+6,subW,subH),subFill,8);
        if (tCard) {
            tCard.stroke = OTControlStroke();
            tCard.strokeWidth = 0.5;
            NSImageView *globe = [tCard reuse:NSImageView.class];
            if (!globe) {
                globe = [NSImageView new];
                globe.imageScaling = NSImageScaleProportionallyDown;
                [tCard addSubview:globe];
            }
            globe.image = OTMonoSymbol(@"globe",10.5,NSFontWeightMedium,nil);
            globe.contentTintColor = OTSecondary();
            globe.frame = NSMakeRect(10,6,13,13);
            NSString *lang = [msg[@"translated_lang"] length] ? msg[@"translated_lang"] : @"";
            NSString *tHeader = lang.length ? [NSString stringWithFormat:@"Translated · %@",lang] : @"Translated";
            label(tCard,tHeader,NSMakeRect(26,5,MAX(1,subW-34),15),11,NSFontWeightSemibold,OTSecondary());
            paragraph(tCard,msg[@"translated_body"],10,23,contentW,13,NSColor.labelColor);
        }
        top += subH + 6;
    }
    if (!deleted) top = [self attachments:msg in:card x:bodyX y:top width:inner];
    BOOL footerTime = bubble && !inlineTime;
    BOOL shareLine = footerTime && hasFooter && !deleted && inner-timeWidth >= 106;
    CGFloat metaY = footerTime ? top+(shareLine ? 8 : 3) : inlineTime ? bodyBottom-15 : 9;
    if (footerTime && !shareLine) top += 16;
    CGFloat trailing = thread && !parent && !channel ? 34 : bubble ? 4 : menuWidth;
    NSColor *metadata = sent ? OTColor(0x3C5292,0xD0DBFF) : OTSecondary();
    NSTextField *time = label(card,stamp,NSMakeRect(width-timeWidth-trailing-8,metaY,timeWidth,16),11,
                               NSFontWeightRegular,metadata);
    time.font = OTTabularFont(11,NSFontWeightRegular);
    time.alignment = NSTextAlignmentRight;
    if (time && read) {
        NSMutableAttributedString *value = [time.attributedStringValue mutableCopy];
        [value addAttribute:NSKernAttributeName value:@(-3.5) range:NSMakeRange(stamp.length-2,1)];
        time.attributedStringValue = value;
    }
    time.accessibilityLabel = sent ? [NSString stringWithFormat:@"%@, %@",baseTime,[msg[@"read"] boolValue] ? @"Seen" : @"Sent"] : stamp;
    if (quickReply) {
        NSRect reply = NSMakeRect(width-58,NSMinY(postMenu),26,NSHeight(postMenu));
        OTChatButton *replyBtn = (OTChatButton *)[self button:card frame:reply title:@"Reply" icon:@"arrowshape.turn.up.left" event:action(@"OpenThread",mid,nil)];
        replyBtn.hoverCircle = YES;
    }
    if (!deleted && !thread) top = [self footer:msg in:card x:bodyX y:top width:shareLine ? inner-timeWidth-6 : inner];
    if (shareLine) top = MAX(top,metaY+16);
    CGFloat cardH = top + 8;
    [card setFrameSize:NSMakeSize(width,cardH)];
    doc.actions = nil;
    doc.actionBarFrame = NSZeroRect;
    doc.hoverButtons = nil;
    if (!thread && !deleted && card) {
        BOOL wideSide = bubble && ((mine && x >= 98) || (!mine && roomWidth - (x + width) >= 98));
        CGFloat pillY = cardH <= 48 ? y + floor((cardH - 28)/2) : y + 6;
        if (bubble) {
            NSMutableArray<NSButton *> *group = [NSMutableArray array];
            NSColor *barInk = OTColor(0x454F69,0xCFD7EC);
            if (wideSide) {
                CGFloat barW = 84;
                CGFloat barX = mine ? x - barW - 6 : x + width + 6;
                doc.actionBarFrame = NSMakeRect(barX,pillY,barW,28);
                NSButton *reactBtn = [self button:doc frame:NSMakeRect(barX+2,pillY+1,26,26)
                                            title:@"Quick like" icon:@"hand.thumbsup" event:action(@"React",mid,@"like")];
                NSButton *replyBtn = [self button:doc frame:NSMakeRect(barX+29,pillY+1,26,26)
                                            title:@"Reply" icon:@"arrowshape.turn.up.left" event:action(@"OpenThread",mid,nil)];
                NSButton *more = [self button:doc frame:NSMakeRect(barX+56,pillY+1,26,26)
                                        title:@"Message actions" icon:@"ellipsis" event:nil];
                [group addObjectsFromArray:@[reactBtn,replyBtn,more]];
                for (NSButton *b in group) {
                    b.image = OTMonoSymbol(((OTChatButton *)b).symbol,13.5,NSFontWeightMedium,b.title);
                    b.contentTintColor = barInk;
                    b.needsDisplay = YES;
                }
                doc.actions = more;
                doc.hoverButtons = group;
                more.action = @selector(showMenu:);
                OTMessageMenu *menu = [OTMessageMenu new];
                menu.message = msg;
                menu.delegate = self;
                more.menu = menu;
                card.menu = menu;
            } else {
                NSRect buttonFrame = NSMakeRect(mine ? x-32 : x+width+4,pillY+1,28,26);
                doc.actionBarFrame = NSMakeRect(NSMinX(buttonFrame),pillY,NSWidth(buttonFrame),28);
                NSButton *more = [self button:doc frame:buttonFrame
                                        title:@"Message actions" icon:@"ellipsis" event:nil];
                more.image = OTMonoSymbol(@"ellipsis",13.5,NSFontWeightMedium,@"Message actions");
                more.contentTintColor = barInk;
                doc.actions = more;
                doc.hoverButtons = @[more];
                more.action = @selector(showMenu:);
                OTMessageMenu *menu = [OTMessageMenu new];
                menu.message = msg;
                menu.delegate = self;
                more.menu = menu;
                card.menu = menu;
                more.needsDisplay = YES;
            }
        } else {
            OTChatButton *more = (OTChatButton *)[self button:card frame:postMenu
                                    title:@"Message actions" icon:@"ellipsis" event:nil];
            more.hoverCircle = YES;
            more.action = @selector(showMenu:);
            OTMessageMenu *menu = [OTMessageMenu new];
            menu.message = msg;
            menu.delegate = self;
            more.menu = menu;
            card.menu = menu;
        }
    } else if (thread && !deleted && card) {
        if (quoteBtn) doc.hoverButtons = @[quoteBtn];
        NSMenu *replyMenu = [NSMenu new];
        if (!parent && !channel)
            [self item:replyMenu title:@"Quote reply" icon:@"arrowshape.turn.up.left"
                 event:action(@"SetThreadReplyTarget",target ? @0 : mid,nil)];
        [self item:replyMenu title:@"Copy text" icon:@"doc.on.doc" event:action(@"CopyText",nil,msg[@"body"])];
        card.menu = replyMenu;
    }
    if (card && bubble) {
        card.outline = bubbleOutline(card.bounds.size,mine,continued,continues);
        if (!card.stroke) {
            card.stroke = [OTColor(0x1E2942,0xDCE6FF) colorWithAlphaComponent:dark ? 0.08 : 0.08];
            card.strokeWidth = 0.5;
        }
    }
    if (face && !continues) {
        CGFloat faceY = bubble ? y+cardH-32 : y+1;
        avatar(doc,mine ? nil : msg[@"initials"],senderIdentity,NSMakeRect(margin,faceY,32,32),NO);
    } else if (threadFace) {
        avatar(doc,mine ? nil : msg[@"initials"],senderIdentity,NSMakeRect(margin,y+6,24,24),NO);
    }
    return y + cardH + (bubble ? 2 : thread ? 3 : 7);
}

- (void)divider:(OTChatSurface *)doc text:(NSString *)text y:(CGFloat)y {
    CGFloat w = NSWidth(doc.bounds);
    NSFont *font = [NSFont systemFontOfSize:12 weight:NSFontWeightMedium];
    CGFloat span = MIN(w-20,ceil([text sizeWithAttributes:@{NSFontAttributeName:font}].width)+24);
    OTChatSurface *badge = surface(doc,NSMakeRect(floor((w-span)/2),y,span,24),OTColor(0xE2E7F1,0x262B3B),12);
    label(badge,text,NSMakeRect(0,4,span,17),12,NSFontWeightMedium,OTSecondary()).alignment = NSTextAlignmentCenter;
}

- (OTTimeline *)newTimeline {
    OTTimeline *list = [OTTimeline new];
    list.delegate = self;
    list.dataSource = self;
    return list;
}

- (NSInteger)numberOfRowsInTableView:(OTTimeline *)table { return table.rows.count; }
- (BOOL)tableView:(NSTableView *)table shouldSelectRow:(NSInteger)row { return NO; }

- (CGFloat)layoutRow:(NSInteger)row table:(OTTimeline *)table view:(OTChatSurface *)view {
    id item = table.rows[row];
    CGFloat y = row == 0 ? 12 : 0;
    CGFloat width = table.tableColumns.firstObject.width;
    BOOL thread = table == _threadScroll.documentView;
    if (item == NSNull.null) {
        NSScrollView *host = thread ? _threadScroll : _mainScroll;
        CGFloat hostH = MAX(180, NSHeight(host.bounds));
        CGFloat centerY = floor(hostH/2) - 12;
        NSString *empty = [_model[@"room_loaded"] boolValue] ? @"No messages yet" : @"Loading messages…";
        NSString *sub = [_model[@"room_loaded"] boolValue] ? @"Send a message below to start the conversation." : @"";
        if ([_model[@"recovering"] boolValue] && ![_model[@"room_loaded"] boolValue]) {
            empty = @"Reconnect to load messages";
            sub = @"Your saved messages will appear once connected.";
        }
        BOOL dark = OTIsDarkAppearance(self.effectiveAppearance);
        OTChatSurface *medallion = surface(view,NSMakeRect(floor((width-56)/2),centerY-68,56,56),[OTAccent() colorWithAlphaComponent:dark ? 0.14 : 0.09],28);
        NSImageView *glyph = medallion ? [medallion reuse:NSImageView.class] : nil;
        if (medallion && !glyph) {
            glyph = [NSImageView new];
            glyph.imageScaling = NSImageScaleProportionallyDown;
            [medallion addSubview:glyph];
        }
        if (glyph) {
            NSString *sym = [_model[@"room_loaded"] boolValue] ? @"bubble.left.and.bubble.right" : @"arrow.triangle.2.circlepath";
            glyph.image = OTMonoSymbol(sym,24,NSFontWeightMedium,nil);
            glyph.contentTintColor = OTAccent();
            glyph.frame = NSMakeRect(12,12,32,32);
        }
        label(view,empty,NSMakeRect(20,centerY,MAX(1,width-40),22),16,NSFontWeightSemibold,NSColor.labelColor).alignment = NSTextAlignmentCenter;
        if (sub.length)
            label(view,sub,NSMakeRect(20,centerY+26,MAX(1,width-40),18),13,NSFontWeightRegular,OTSecondary()).alignment = NSTextAlignmentCenter;
        return hostH;
    }
    if ([item isKindOfClass:NSString.class]) {
        if (view) [self divider:view text:item y:y];
        y += thread ? 35 : 30;
    } else {
        BOOL continued = !thread && ![_model[@"room_channel"] boolValue] && [item[@"continues_sender"] boolValue] && row>0 &&
                         [table.rows[row-1] isKindOfClass:NSDictionary.class];
        id next = row+1 < (NSInteger)table.rows.count ? table.rows[row+1] : nil;
        BOOL continues = !thread && ![_model[@"room_channel"] boolValue] && [next isKindOfClass:NSDictionary.class] &&
                         [next[@"continues_sender"] boolValue];
        y = [self message:item in:(OTMessageRow *)view width:width at:y thread:thread parent:thread && row==0
                continued:continued continues:continues];
        if (thread && row==0) y+=4;
    }
    return y + (row+1 == (NSInteger)table.rows.count ? 4 : 0);
}

- (CGFloat)tableView:(OTTimeline *)table heightOfRow:(NSInteger)row {
    return table.heights[row].doubleValue;
}

- (NSView *)tableView:(OTTimeline *)table viewForTableColumn:(NSTableColumn *)column row:(NSInteger)row {
    id item = table.rows[row];
    NSString *kind = [item isKindOfClass:NSDictionary.class] ? @"message" : @"separator";
    OTChatSurface *view = [table makeViewWithIdentifier:kind owner:self];
    if (!view) {
        view = [item isKindOfClass:NSDictionary.class] ? [OTMessageRow new] : [OTChatSurface new];
        view.identifier = kind;
    }
    [view setFrameSize:NSMakeSize(column.width,NSHeight(view.frame))];
    [self layoutRow:row table:table view:view];
    [view finish];
    return view;
}

- (void)timeline:(NSScrollView *)scroll frame:(NSRect)frame thread:(BOOL)thread {
    OTTimeline *table = scroll.documentView;
    CGFloat oldY = NSMinY(scroll.documentVisibleRect);
    BOOL atBottom = NSMaxY(scroll.documentVisibleRect) >= NSHeight(table.frame)-12;
    scroll.frame = frame;
    CGFloat width = floor(scroll.contentSize.width);
    NSArray *old = table.contentKey;
    NSArray *key = @[_model[@"room_id"] ?: @0,thread ? _parent[@"id"] : @0,@(width),
                     thread ? _parent : (_model[@"messages"] ?: @[]),
                     _model[@"room_channel"] ?: @NO, _model[@"room_loaded"] ?: @NO,
                     _model[thread ? @"thread_reply_target_id" : @"editing_msg_id"] ?: @0,
                     _model[@"open_thread_msg_id"] ?: @0, _model[@"dark_mode"] ?: @NO,
                     _model[@"reaction_keys"] ?: @[], _model[@"custom_emojis"] ?: @[],
                     _model[@"custom_emoji_notice"] ?: @"", _model[@"recovering"] ?: @NO,
                     @(NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast), _model[@"account_label"] ?: @"",
                     _model[@"mention_names"] ?: @[], _model[@"room_members"] ?: @[]];
    BOOL changed = ![old.firstObject isEqual:key[0]] || ![old[1] isEqual:key[1]];
    NSArray *place = @[key[0],key[1]];
    if (changed && old) {
        NSArray *previous = @[old[0],old[1]];
        _offsets[previous] = atBottom ? nil : @(oldY);
        table.highlight = nil;
    }
    if (![old isEqual:key]) {
        NSMutableArray *rows = [NSMutableArray array];
        if (thread) {
            [rows addObject:_parent];
            [rows addObject:replyCount(_parent[@"replies"])];
            [rows addObjectsFromArray:_parent[@"replies"]];
        } else {
            NSString *previous = nil;
            for (NSDictionary *message in _model[@"messages"]) {
                long long ms = [message[@"arrival_ms"] longLongValue];
                if (ms > 0) {
                    NSString *day = [_dayFormat stringFromDate:[NSDate dateWithTimeIntervalSince1970:ms/1000.]];
                    if (![previous isEqual:day]) [rows addObject:day];
                    previous = day;
                }
                [rows addObject:message];
            }
            if (!rows.count) [rows addObject:NSNull.null];
        }
        table.contentKey = key;
        table.tableColumns.firstObject.width = width;
        NSArray *previousRows = table.rows;
        BOOL sameGeometry = previousRows.count == rows.count && [old[2] isEqual:key[2]] && [old[4] isEqual:key[4]];
        BOOL sameReactions = [old[9] isEqual:key[9]];
        table.rows = rows;
        NSMutableArray *heights = [NSMutableArray arrayWithCapacity:rows.count];
        for (NSUInteger i=0; i<rows.count; i++) {
            if (sameGeometry && [previousRows[i] isKindOfClass:NSDictionary.class] != [rows[i] isKindOfClass:NSDictionary.class])
                sameGeometry = NO;
            BOOL unchanged = sameGeometry && sameReactions && [previousRows[i] isEqual:rows[i]];
            [heights addObject:unchanged ? table.heights[i] : @([self layoutRow:i table:table view:nil])];
        }
        if (sameGeometry && [table.heights isEqual:heights]) {
            [table enumerateAvailableRowViewsUsingBlock:^(NSTableRowView *rowView, NSInteger row) {
                OTChatSurface *view = [rowView viewAtColumn:0];
                if (!view || row<0 || row>=(NSInteger)rows.count) return;
                if ([view isKindOfClass:OTMessageRow.class] &&
                    (changed || ![previousRows[row][@"id"] isEqual:rows[row][@"id"]]))
                    ((OTMessageRow *)view).hovered = NO;
                [self layoutRow:row table:table view:view];
                [view finish];
            }];
        } else {
            table.heights = heights;
            [table reloadData];
        }
    }
    if (!thread && table.rows.count && table.rows.firstObject != NSNull.null && ![_model[@"room_channel"] boolValue]) {
        CGFloat used = NSMaxY([table rectOfRow:table.rows.count-1]);
        if (used > 0 && used < NSHeight(frame))
            scroll.frame = NSMakeRect(NSMinX(frame),NSMaxY(frame)-used,NSWidth(frame),used);
    }
    CGFloat bottom = MAX(0,NSHeight(table.frame)-scroll.contentSize.height);
    CGFloat position = changed ? (_offsets[place] ? [_offsets[place] doubleValue] : bottom) : (atBottom ? bottom : oldY);
    [table scrollPoint:NSMakePoint(0,MIN(position,bottom))];
    [self updateEdges:scroll];
}

- (void)updateEdges:(NSScrollView *)scroll {
    NSRect visible = scroll.documentVisibleRect;
    CGFloat top = MIN(28,MAX(0,NSMinY(visible)));
    CGFloat bottom = MIN(24,MAX(0,NSHeight([scroll.documentView frame])-NSMaxY(visible)));
    OTScrollEdges(scroll,top,bottom,0);
}
- (NSScrollView *)activeScroll { return _parent ? _threadScroll : _mainScroll; }
- (void)scrolled:(NSNotification *)notification {
    if (notification) [self updateEdges:[notification.object enclosingScrollView]];
    NSScrollView *scroll = self.activeScroll;
    _latest.hidden = !_room || scroll.hidden || NSMaxY(scroll.documentVisibleRect) >= NSHeight([scroll.documentView frame])-42;
}
- (void)scrollToLatest {
    OTTimeline *table = self.activeScroll.documentView;
    if (table.numberOfRows) [table scrollRowToVisible:table.numberOfRows-1];
    [self highlight:nil];
}
- (void)highlight:(NSNumber *)mid {
    [self highlight:mid in:self.activeScroll.documentView];
}
- (void)highlight:(NSNumber *)mid in:(OTTimeline *)table {
    table.highlight = mid;
    if (mid) {
        NSInteger row = 0;
        for (id item in table.rows) {
            if ([item isKindOfClass:NSDictionary.class] && [item[@"id"] isEqual:mid]) {
                [table scrollRectToVisible:NSInsetRect([table rectOfRow:row],0,-OTEdgeFade)];
                break;
            }
            row++;
        }
    }
    [table enumerateAvailableRowViewsUsingBlock:^(NSTableRowView *rowView, NSInteger row) {
        OTChatSurface *view = [rowView viewAtColumn:0];
        if (!view || row<0 || row>=(NSInteger)table.rows.count) return;
        [self layoutRow:row table:table view:view];
        [view finish];
    }];
}
- (void)revealMessage:(NSNumber *)mid {
    _pendingJump = mid;
    _jumpScroll = _mainScroll;
    self.needsLayout = _refresh = YES;
}
- (void)findStep:(NSInteger)step {
    NSMutableArray *matches = [NSMutableArray array];
    OTTimeline *table = self.activeScroll.documentView;
    NSString *query = _find.stringValue;
    if (query.length) for (id item in table.rows) {
        if ([item isKindOfClass:NSDictionary.class] && ![item[@"deleted"] boolValue] &&
            [item[@"body"] localizedCaseInsensitiveContainsString:query]) [matches addObject:item[@"id"]];
    }
    NSInteger count = matches.count;
    _match = count ? (step ? (_match+step+count)%count : count-1) : 0;
    _count.stringValue = count ? [NSString stringWithFormat:@"%ld of %ld",(long)_match+1,(long)count] : query.length ? @"No results" : @"";
    _findPrev.enabled = _findNext.enabled = count > 1;
    _findPrev.contentTintColor = count > 1 ? OTSecondary() : [OTSecondary() colorWithAlphaComponent:0.35];
    _findNext.contentTintColor = count > 1 ? OTSecondary() : [OTSecondary() colorWithAlphaComponent:0.35];
    [self highlight:count ? matches[_match] : nil];
}
- (void)controlTextDidChange:(NSNotification *)note {
    if (![(NSTextView *)_find.currentEditor hasMarkedText]) [self findStep:0];
}
- (BOOL)control:(NSControl *)control textView:(NSTextView *)editor doCommandBySelector:(SEL)selector {
    if (editor.hasMarkedText) return NO;
    if (selector == @selector(cancelOperation:)) return [self closeFind];
    if (selector != @selector(insertNewline:)) return NO;
    [self findStep:NSApp.currentEvent.modifierFlags & NSEventModifierFlagShift ? 1 : -1];
    return YES;
}
- (void)matchButton:(NSButton *)button {
    if (!button.tag) [self closeFind];
    else [self findStep:button.tag];
}
- (BOOL)closeFind {
    if (!_findBar) return NO;
    [_findBar removeFromSuperview];
    _findBar = nil;
    _find = nil;
    _count = nil;
    _findPrev = _findNext = nil;
    [self highlight:nil];
    self.needsLayout = _refresh = YES;
    return YES;
}
- (void)showFind {
    if (!_room) return;
    if (!_findBar) {
        OTChatSurface *bar = [[OTChatSurface alloc] initWithFrame:NSMakeRect(0,0,350,42)];
        bar.fill = OTControlFill();
        bar.stroke = OTControlStroke();
        bar.strokeWidth = 0.5;
        bar.radius = 13;
        bar.elevated = YES;
        _findBar = bar;
        _find = [[NSSearchField alloc] initWithFrame:NSMakeRect(8,7,174,28)];
        _find.delegate = self;
        _find.placeholderString = _find.accessibilityLabel = _parent ? @"Find in thread" : @"Find in chat";
        _find.autoresizingMask = NSViewWidthSizable;
        [_findBar addSubview:_find];
        _count = [NSTextField labelWithString:@""];
        _count.frame = NSMakeRect(186,13,68,16);
        _count.font = OTTabularFont(12,NSFontWeightMedium);
        _count.textColor = OTSecondary();
        _count.alignment = NSTextAlignmentCenter;
        _count.autoresizingMask = NSViewMinXMargin;
        [_findBar addSubview:_count];
        NSInteger i = 0;
        for (NSString *icon in @[@"chevron.up",@"chevron.down",@"xmark"]) {
            NSString *name = @[@"Previous match",@"Next match",@"Close find"][i];
            OTChatButton *b = [OTChatButton buttonWithImage:[NSImage imageWithSystemSymbolName:icon accessibilityDescription:name]
                                                     target:self action:@selector(matchButton:)];
            b.hoverCircle = YES;
            b.contentTintColor = OTSecondary();
            b.accessibilityLabel = b.toolTip = name;
            b.bordered = NO;
            b.frame = NSMakeRect(256+i*29,7,28,28);
            b.tag = (NSInteger[]){-1,1,0}[i];
            if (i == 0) { _findPrev = b; b.enabled = NO; b.contentTintColor = [OTSecondary() colorWithAlphaComponent:0.35]; }
            if (i == 1) { _findNext = b; b.enabled = NO; b.contentTintColor = [OTSecondary() colorWithAlphaComponent:0.35]; }
            i++;
            b.autoresizingMask = NSViewMinXMargin;
            [_findBar addSubview:b];
        }
        [self addSubview:_findBar];
        OTTransition(_findBar,8,NO);
    }
    self.needsLayout = _refresh = YES;
    [self layoutSubtreeIfNeeded];
    [self.window makeFirstResponder:_find];
    [_find selectText:nil];
}

- (BOOL)useGlass { return OTUseGlass(); }

- (OTChatSurface *)controlGroup:(NSRect)frame radius:(CGFloat)radius interactive:(BOOL)interactive {
#if __MAC_OS_X_VERSION_MAX_ALLOWED >= 260000
    if (@available(macOS 26.0, *)) {
        if ([self useGlass]) {
            NSGlassEffectView *glass = [_chrome reuse:NSGlassEffectView.class];
            if (!glass) {
                glass = [[NSGlassEffectView alloc] initWithFrame:frame];
                glass.style = NSGlassEffectViewStyleRegular;
                glass.contentView = [[OTChatSurface alloc] initWithFrame:glass.bounds];
                [_chrome addSubview:glass];
            }
            if (!NSEqualRects(glass.frame,frame)) glass.frame = frame;
            glass.cornerRadius = radius;
#if __MAC_OS_X_VERSION_MAX_ALLOWED >= 270000
            if (@available(macOS 27.0, *))
                glass.effectIsInteractive = interactive && !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
#endif
            OTChatSurface *content = glass.contentView;
            BOOL dirty = (content.focusOwner != nil || content.radius != radius ||
                ![content.fill isEqual:OTGlassFill()] || ![content.stroke isEqual:OTGlassEdge()]);
            content.focusOwner = nil;
            content.radius = radius;
            content.fill = OTGlassFill();
            content.stroke = OTGlassEdge();
            if (dirty) content.needsDisplay = YES;
            return content;
        }
    }
#endif
    OTChatSurface *content = surface(_chrome,frame,OTControlFill(),radius);
    content.stroke = OTControlStroke();
    content.strokeWidth = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast ? 1 : 0.5;
    content.elevated = YES;
    return content;
}

- (CGFloat)header:(CGFloat)width leading:(CGFloat)left {
    BOOL channel = [_model[@"room_channel"] boolValue];
    BOOL pinned = [_model[@"room_pinned"] boolValue];
    BOOL muted = [_model[@"room_muted"] boolValue];
    CGFloat top = OTTitlebarHeight/2-OTActionRadius;
    CGFloat x = width-98;
    OTChatSurface *group = [self controlGroup:NSMakeRect(x,top,88,44) radius:OTActionRadius interactive:YES];
    ((OTChatButton *)[self button:group frame:NSMakeRect(4,2,38,40) title:@"Find in chat" icon:@"magnifyingglass" event:action(@"Find",nil,nil)]).hoverCircle = YES;
    NSMenu *menu = [NSMenu new];
    NSArray *actions = @[
        @[@"Conversation info",@"info.circle",@"ToggleInfoPanel"],
        @[@"Chat tabs",@"rectangle.split.3x1",@"ToggleTabsPanel"],
        @[@"Toggle sidebar",@"sidebar.left",@"ToggleSidebar"]
    ];
    for (NSArray *item in actions) if (!channel || ![item[2] isEqual:@"ToggleTabsPanel"])
        [self item:menu title:item[0] icon:item[1] event:action(item[2],nil,nil)];
    [menu addItem:NSMenuItem.separatorItem];
    [self item:menu title:pinned ? @"Unpin conversation" : @"Pin conversation" icon:@"pin" event:action(@"TogglePinRoom",nil,nil)];
    [self item:menu title:muted ? @"Unmute" : @"Mute" icon:@"bell.slash" event:action(@"ToggleMuteRoom",nil,nil)];
    [self item:menu title:@"Mark unread" icon:@"envelope.badge" event:action(@"MarkUnread",nil,nil)];
    [self item:menu title:@"Manage…" icon:@"gearshape" event:action(@"ToggleManagePanel",nil,nil)];
    OTChatButton *more = (OTChatButton *)[self button:group frame:NSMakeRect(46,2,38,40) title:@"Conversation options" icon:@"ellipsis" event:nil];
    more.hoverCircle = YES;
    more.action = @selector(showMenu:);
    more.menu = menu;
    BOOL isDirect = !channel && [_model[@"room_members"] count] <= 2;
    NSMutableArray *details = [NSMutableArray array];
    NSString *headerPresence = isDirect ? _model[@"room_presence"] : nil;
    NSString *displayPresence = OTPresenceDisplayName(headerPresence);
    if (displayPresence.length) [details addObject:displayPresence];
    if ([_model[@"room_topic"] length] && ![_model[@"room_topic"] isEqual:_model[@"room_title"]]) [details addObject:_model[@"room_topic"]];
    if (pinned) [details addObject:@"Pinned"];
    if (muted) [details addObject:@"Muted"];
    if (!details.count) [details addObject:channel ? @"Posts" : @"Chat"];
    CGFloat titleWidth = x-left-8;
    BOOL compact = titleWidth < 185;
    CGFloat titleSize = compact ? 14 : 15;
    CGFloat titleLength = textSpan(_model[@"room_title"],titleSize,NSFontWeightSemibold);
    BOOL showAvatar = !compact || titleLength <= titleWidth-55;
    CGFloat start = showAvatar ? (channel ? (compact ? 40 : 45) : (compact ? 40 : 46)) : 12;
    NSString *subtitle = [details componentsJoinedByString:@"  ·  "];
    CGFloat subtitleLength = textSpan(subtitle,12,NSFontWeightRegular);
    if (subtitleLength > titleWidth-start-15) {
        subtitle = details.firstObject;
        subtitleLength = textSpan(subtitle,12,NSFontWeightRegular);
    }
    if (!compact) titleWidth = MIN(titleWidth,start+MAX(titleLength,subtitleLength)+(channel ? 20 : 18));
    CGFloat textWidth = titleWidth-start-11;
    OTChatSurface *title = [self controlGroup:NSMakeRect(left,top,titleWidth,44) radius:OTActionRadius interactive:NO];
    if (showAvatar) {
        NSRect avFrame = channel
            ? (compact ? NSMakeRect(8,9,26,26) : NSMakeRect(8,7,30,30))
            : (compact ? NSMakeRect(6,7,30,30) : NSMakeRect(5,5,34,34));
        avatar(title,_room[@"initials"],_model[@"room_title"],avFrame,channel);
        if (isDirect && OTPresenceKnown(headerPresence)) {
            OTPresenceBadge *badge = title ? [title reuse:OTPresenceBadge.class] : nil;
            if (title && !badge) {
                badge = [OTPresenceBadge new];
                [title addSubview:badge];
            }
            if (badge) {
                badge.frame = compact ? NSMakeRect(26,27,11,11) : NSMakeRect(28,28,12,12);
                badge.availability = headerPresence;
                badge.ringColor = OTControlFill();
                badge.accessibilityLabel = displayPresence;
                badge.needsDisplay = YES;
            }
        }
    }
    label(title,_model[@"room_title"],NSMakeRect(start,4,textWidth,19),titleSize,NSFontWeightSemibold,NSColor.labelColor);
    label(title,subtitle,NSMakeRect(start,22,textWidth,17),12,NSFontWeightRegular,OTSecondary());
    NSButton *info = [self button:title frame:NSMakeRect(0,0,titleWidth,44) title:@"" icon:nil event:action(@"ToggleInfoPanel",nil,nil)];
    info.accessibilityLabel = @"Conversation info";
    info.toolTip = [NSString stringWithFormat:@"%@\n%@",_model[@"room_title"],[details componentsJoinedByString:@"  ·  "]];
    CGFloat y = 59;
    NSString *rawStatusNote = _model[@"room_status_note"];
    if (isDirect && [rawStatusNote isKindOfClass:NSString.class] && rawStatusNote.length) {
        NSString *lowNote = rawStatusNote.lowercaseString;
        BOOL oof = [lowNote containsString:@"out of office"] || [lowNote containsString:@"ooo"] || [lowNote containsString:@"pto"];
        OTChatSurface *noteBar = surface(_chrome,NSMakeRect(OTChatMargin,y+4,MAX(1,width-2*OTChatMargin),32),
                                         oof ? OTColor(0xF1E8F5,0x2B2133) : OTColor(0xEAEFF8,0x212738),10);
        if (noteBar) {
            noteBar.stroke = oof ? [OTColor(0x8A3B99,0xD39CE0) colorWithAlphaComponent:0.20] : OTControlStroke();
            noteBar.strokeWidth = 0.5;
        }
        NSImageView *noteIcon = noteBar ? [noteBar reuse:NSImageView.class] : nil;
        if (noteBar && !noteIcon) {
            noteIcon = [NSImageView new];
            noteIcon.imageScaling = NSImageScaleProportionallyDown;
            [noteBar addSubview:noteIcon];
        }
        if (noteIcon) {
            noteIcon.image = OTMonoSymbol(oof ? @"moon.zzz.fill" : @"quote.bubble.fill",11.5,NSFontWeightMedium,nil);
            noteIcon.contentTintColor = oof ? OTColor(0x8A3B99,0xD39CE0) : OTAccent();
            noteIcon.frame = NSMakeRect(10,9,14,14);
        }
        NSTextField *noteLabel = label(noteBar,rawStatusNote,NSMakeRect(28,8,MAX(1,width-2*OTChatMargin-38),16),12,NSFontWeightRegular,OTSecondary());
        noteLabel.maximumNumberOfLines = 1;
        noteLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        noteLabel.toolTip = rawStatusNote;
        noteLabel.accessibilityLabel = [@"Status message, " stringByAppendingString:rawStatusNote];
        y += 38;
    }
    for (NSDictionary *msg in _model[@"messages"]) {
        if ([msg[@"pinned"] boolValue] && ![msg[@"deleted"] boolValue]) {
            CGFloat bannerW = MAX(1,width-2*OTChatMargin);
            OTChatSurface *pinnedGroup = [self controlGroup:NSMakeRect(OTChatMargin,y+4,bannerW,32) radius:10 interactive:YES];
            NSImageView *pinIcon = pinnedGroup ? [pinnedGroup reuse:NSImageView.class] : nil;
            if (pinnedGroup && !pinIcon) {
                pinIcon = [NSImageView new];
                pinIcon.imageScaling = NSImageScaleProportionallyDown;
                [pinnedGroup addSubview:pinIcon];
            }
            if (pinIcon) {
                pinIcon.image = OTMonoSymbol(@"pin.fill",11.5,NSFontWeightSemibold,nil);
                pinIcon.contentTintColor = OTAccent();
                pinIcon.frame = NSMakeRect(10,8,14,16);
            }
            CGFloat pinPrefixW = textSpan(@"Pinned ·",11.5,NSFontWeightSemibold)+4;
            label(pinnedGroup,@"Pinned ·",NSMakeRect(28,8.5,pinPrefixW,15),11.5,NSFontWeightSemibold,OTAccent());
            NSString *excerpt = messageExcerpt(msg);
            CGFloat excerptX = 28 + pinPrefixW + 4;
            NSButton *pin = [self button:pinnedGroup frame:NSMakeRect(excerptX,0,MAX(1,bannerW-excerptX-26),32) title:excerpt icon:nil event:action(@"RevealMessage",msg[@"id"],nil)];
            pin.font = [NSFont systemFontOfSize:12.5 weight:NSFontWeightMedium];
            pin.contentTintColor = NSColor.labelColor;
            pin.accessibilityLabel = [@"Pinned message, " stringByAppendingString:excerpt];
            pin.alignment = NSTextAlignmentLeft;
            NSImageView *chev = pinnedGroup ? [pinnedGroup reuse:NSImageView.class] : nil;
            if (pinnedGroup && !chev) {
                chev = [NSImageView new];
                chev.imageScaling = NSImageScaleProportionallyDown;
                [pinnedGroup addSubview:chev];
            }
            if (chev) {
                chev.image = OTMonoSymbol(@"chevron.right",10.5,NSFontWeightSemibold,nil);
                chev.contentTintColor = OTChevronTint();
                chev.frame = NSMakeRect(bannerW-22,9,12,14);
            }
            y+=38;
            break;
        }
    }
    if ([_model[@"show_undo"] boolValue]) {
        CGFloat bannerW = MAX(1,width-2*OTChatMargin);
        OTChatSurface *undoBar = surface(_chrome,NSMakeRect(OTChatMargin,y+4,bannerW,32),OTColor(0xEAEFF8,0x232A3C),10);
        if (undoBar) {
            undoBar.stroke = OTControlStroke();
            undoBar.strokeWidth = 0.5;
            NSImageView *trashIcon = [undoBar reuse:NSImageView.class];
            if (!trashIcon) {
                trashIcon = [NSImageView new];
                trashIcon.imageScaling = NSImageScaleProportionallyDown;
                [undoBar addSubview:trashIcon];
            }
            trashIcon.image = OTMonoSymbol(@"trash",12.5,NSFontWeightMedium,nil);
            trashIcon.contentTintColor = OTSecondary();
            trashIcon.frame = NSMakeRect(10,9,14,14);
            label(undoBar,@"Message deleted",NSMakeRect(30,7,MAX(1,bannerW-110),18),12.5,NSFontWeightMedium,NSColor.labelColor);
            OTChatButton *undoBtn = (OTChatButton *)[self button:undoBar frame:NSMakeRect(bannerW-68,4,60,24) title:@"Undo" icon:nil event:action(@"UndoDeleteMsg",nil,nil)];
            undoBtn.pillTint = OTAccent();
        }
        y+=38;
    }
    return y+1;
}

- (NSArray *)suggestions {
    NSString *text = _model[@"composer"];
    NSRange range = [text rangeOfString:@"(?:^|[\\s(])(:[a-zA-Z0-9_+\\-]{2,}|@[^\\s@]+)$" options:NSRegularExpressionSearch];
    if (!text.length || range.location == NSNotFound) return @[];
    NSString *token = [text substringFromIndex:range.location];
    if (![token hasPrefix:@"@"] && ![token hasPrefix:@":"]) token = [token substringFromIndex:1];
    NSString *query = [token substringFromIndex:1];
    NSMutableArray *matches = [NSMutableArray array];
    if ([token hasPrefix:@":"]) {
        for (NSDictionary *entry in _model[@"emoji_catalog"]) {
            if ([entry[@"code"] localizedCaseInsensitiveContainsString:query])
                [matches addObject:@[[NSString stringWithFormat:@"%@  %@",entry[@"glyph"],entry[@"code"]],action(@"InsertShortcode",nil,entry[@"glyph"])]];
            if (matches.count==6) break;
        }
    } else {
        for (NSString *name in _model[@"mention_names"]) {
            if ([name localizedCaseInsensitiveContainsString:query])
                [matches addObject:@[[@"@" stringByAppendingString:name],action(@"InsertMention",nil,name)]];
            if (matches.count==4) break;
        }
    }
    return matches;
}

- (CGFloat)contextFor:(OTChatInput *)input x:(CGFloat)x y:(CGFloat)y width:(CGFloat)w {
    if (input == _reply) {
        if ([_model[@"room_channel"] boolValue]) return y;
        BOOL picked = [_model[@"thread_reply_target_id"] unsignedLongLongValue] != 0;
        NSDictionary *quote = findBy(_parent[@"replies"],@"id",_model[@"quoted_reply_id"]);
        if (!quote && !picked && ![_parent[@"replies"] count]) return y;
        if (!quote && !picked) quote = _parent;
        NSString *name = [quote[@"from_me"] boolValue] ? @"yourself" : quote[@"sender"];
        NSString *title = quote ? [NSString stringWithFormat:@"Replying to %@",name] : @"Reply unavailable";
        NSString *excerpt = quote ? messageExcerpt(quote) : @"Clear the selection or choose another reply.";
        OTChatSurface *strip = surface(_chrome,NSMakeRect(x,y-48,w,44),OTColor(0xE8EDF7,0x22283A),11);
        if (strip) { strip.stroke = OTControlStroke(); strip.strokeWidth = 0.5; strip.accentStripeColor = OTAccent(); }
        CGFloat textWidth = MAX(1,w-(picked ? 48 : 20));
        label(strip,title,NSMakeRect(12,5,textWidth,16),11.5,NSFontWeightSemibold,OTAccent());
        label(strip,excerpt,NSMakeRect(12,22,textWidth,16),12,NSFontWeightRegular,OTSecondary()).toolTip = excerpt;
        if (picked) {
            OTChatButton *clear = (OTChatButton *)[self button:strip frame:NSMakeRect(w-32,10,24,24) title:@"Clear reply target" icon:@"xmark.circle.fill" event:action(@"SetThreadReplyTarget",@0,nil)];
            clear.hoverCircle = YES;
        }
        return y-54;
    }
    if (input == _edit) {
        OTChatSurface *strip = surface(_chrome,NSMakeRect(x,y-36,w,32),OTColor(0xE8EDF7,0x22283A),10);
        if (strip) { strip.stroke = OTControlStroke(); strip.strokeWidth = 0.5; strip.accentStripeColor = OTAccent(); }
        label(strip,@"Editing message",NSMakeRect(12,7,MAX(1,w-92),18),12,NSFontWeightSemibold,OTAccent());
        NSButton *cancel = [self button:strip frame:NSMakeRect(w-74,4,68,24) title:@"Cancel" icon:nil event:action(@"CancelEdit",nil,nil)];
        cancel.contentTintColor = OTSecondary();
        return y-42;
    }
    NSArray *suggestions = [self suggestions];
    NSDictionary *preview = _model[@"composer_preview"];
    NSString *url = _model[@"composer_url"];
    if (suggestions.count) {
        OTChatSurface *strip = surface(_chrome,NSMakeRect(x,y-36,w,32),OTControlFill(),12);
        if (strip) {
            strip.stroke = OTControlStroke();
            strip.strokeWidth = 0.5;
            strip.elevated = YES;
            CGFloat cx = 6;
            for (NSArray *match in suggestions) {
                CGFloat cw = MIN(MAX(48,w-12),textSpan(match[0],11.5,NSFontWeightSemibold)+22);
                if (cx + cw > w - 6 && cx > 6) break;
                OTChatButton *chip = (OTChatButton *)[self button:strip frame:NSMakeRect(cx,4,cw,24) title:match[0] icon:nil event:match[1]];
                chip.pillTint = OTAccent();
                cx += cw + 5;
            }
            [strip setFrameSize:NSMakeSize(MIN(w,MAX(60,cx+1)),32)];
        }
        y-=40;
    } else if ([preview[@"url"] length]) {
        NSString *pTitle = [preview[@"title"] length] ? preview[@"title"] : preview[@"url"];
        NSString *pSub = [preview[@"description"] length] ? preview[@"description"] : preview[@"url"];
        OTChatSurface *pCard = surface(_chrome,NSMakeRect(x,y-48,w,44),OTColor(0xE8EDF7,0x22283A),11);
        if (pCard) {
            pCard.stroke = OTControlStroke();
            pCard.strokeWidth = 0.5;
            pCard.accentStripeColor = OTAccent();
            CGFloat tw = MAX(1,w-48);
            label(pCard,pTitle,NSMakeRect(12,5,tw,16),12,NSFontWeightSemibold,NSColor.labelColor).toolTip = preview[@"url"];
            label(pCard,pSub,NSMakeRect(12,22,tw,16),11.5,NSFontWeightRegular,OTSecondary()).toolTip = preview[@"url"];
            OTChatButton *rm = (OTChatButton *)[self button:pCard frame:NSMakeRect(w-32,10,24,24) title:@"Remove preview" icon:@"xmark.circle.fill" event:action(@"ClearComposerPreview",nil,nil)];
            rm.hoverCircle = YES;
        }
        y-=52;
    } else if ([url.lowercaseString hasPrefix:@"http://"] || [url.lowercaseString hasPrefix:@"https://"]) {
        OTChatSurface *uBar = surface(_chrome,NSMakeRect(x,y-36,w,32),OTColor(0xE8EDF7,0x22283A),10);
        if (uBar) {
            uBar.stroke = OTControlStroke();
            uBar.strokeWidth = 0.5;
            NSImageView *lIcon = [uBar reuse:NSImageView.class];
            if (!lIcon) {
                lIcon = [NSImageView new];
                lIcon.imageScaling = NSImageScaleProportionallyDown;
                [uBar addSubview:lIcon];
            }
            lIcon.image = OTMonoSymbol(@"link",11.5,NSFontWeightMedium,nil);
            lIcon.contentTintColor = OTAccent();
            lIcon.frame = NSMakeRect(10,9,14,14);
            label(uBar,url,NSMakeRect(28,8,MAX(1,w-108),16),12,NSFontWeightRegular,OTSecondary()).toolTip = url;
            OTChatButton *prevBtn = (OTChatButton *)[self button:uBar frame:NSMakeRect(w-74,5,66,22) title:@"Preview" icon:nil event:action(@"FetchComposerPreview",nil,url)];
            prevBtn.pillTint = OTAccent();
        }
        y-=40;
    }
    if ([_model[@"room_typing"] length]) {
        NSString *typing = [NSString stringWithFormat:@"%@ is typing…",_model[@"room_typing"]];
        CGFloat textW = textSpan(typing,11.5,NSFontWeightMedium)+8;
        CGFloat pillW = MIN(w,32+textW+12);
        OTChatSurface *tPill = surface(_chrome,NSMakeRect(x,y-26,pillW,22),OTColor(0xE6EBF5,0x23293A),11);
        if (tPill) {
            OTTypingDots *dots = [tPill reuse:OTTypingDots.class];
            if (!dots) {
                dots = [OTTypingDots new];
                [tPill addSubview:dots];
            }
            dots.frame = NSMakeRect(10,5,18,12);
            label(tPill,typing,NSMakeRect(32,3,MAX(1,pillW-42),16),11.5,NSFontWeightMedium,OTSecondary());
        }
        y-=30;
    }
    return y;
}

- (CGFloat)compose:(OTChatInput *)input x:(CGFloat)x width:(CGFloat)width {
    CGFloat pad = OTChatMargin;
    BOOL main = input == _composer;
    BOOL editing = input == _edit;
    CGFloat sendWidth = editing ? 72 : 44;
    CGFloat left = x+pad+(main ? 52 : 0);
    CGFloat sendX = x+width-pad-sendWidth;
    CGFloat w = sendX-8-left;
    CGFloat textWidth = w-(main ? 54 : 24);
    NSScrollView *scroll = input.enclosingScrollView;
    scroll.hidden = NO;
    [scroll setFrameSize:NSMakeSize(textWidth,NSHeight(scroll.frame))];
    NSLayoutManager *manager = input.layoutManager;
    [manager ensureLayoutForTextContainer:input.textContainer];
    CGFloat h = MIN(92,MAX(26,ceil(NSHeight([manager usedRectForTextContainer:input.textContainer]))+8));
    CGFloat trayHeight = h+18;
    CGFloat y = NSHeight(self.bounds)-trayHeight-pad;
    CGFloat bottom = NSHeight(self.bounds)-44-pad;
    OTChatSurface *tray = [self controlGroup:NSMakeRect(left,y,w,trayHeight) radius:OTActionRadius interactive:NO];
    tray.focusOwner = input;
    input.tray = tray;
    scroll.frame = NSMakeRect(left+11,y+(h == 26 ? 10 : 9),textWidth,h);
    if (main) {
        OTChatButton *emoji = (OTChatButton *)[self button:tray frame:NSMakeRect(w-40,trayHeight-40,36,36)
                                  title:@"Emoji" icon:@"face.smiling" event:nil];
        emoji.hoverCircle = YES;
        emoji.image = OTMonoSymbol(@"face.smiling",16.5,NSFontWeightMedium,@"Emoji");
        emoji.contentTintColor = OTSecondary();
        emoji.action = @selector(chooseEmoji:);
        NSInteger priority = [_model[@"composer_importance"] integerValue];
        NSString *title = priority==2 ? @"Urgent" : priority==1 ? @"Important" : @"Normal";
        NSMenu *menu = [NSMenu new];
        [self item:menu title:@"Attach file" icon:@"doc" event:action(@"PickFile",nil,nil)];
        [self item:menu title:@"Attach image" icon:@"photo" event:action(@"PickImage",nil,nil)];
        [self item:menu title:@"GIF" icon:@"film" event:action(@"ToggleGifPanel",nil,nil)];
        [menu addItem:NSMenuItem.separatorItem];
        [self item:menu title:@"Schedule a message" icon:@"clock" event:action(@"ToggleSchedulePanel",nil,nil)];
        [self item:menu title:[@"Change importance · " stringByAppendingString:title] icon:@"exclamationmark.circle" event:action(@"CycleImportance",nil,nil)];
        OTChatSurface *group = [self controlGroup:NSMakeRect(x+pad,bottom,44,44) radius:OTActionRadius interactive:YES];
        OTChatButton *attach = (OTChatButton *)[self button:group frame:NSMakeRect(0,0,44,44) title:@"Attachments and options" icon:@"paperclip" event:nil];
        attach.hoverCircle = YES;
        attach.image = OTMonoSymbol(@"paperclip",14.5,NSFontWeightMedium,@"Attachments and options");
        attach.contentTintColor = OTSecondary();
        attach.action = @selector(showMenu:);
        attach.menu = menu;
        if (priority) {
            NSColor *tone = priority==2 ? OTColor(0xC2243A,0xFF8E9F) : OTColor(0xA65200,0xFFC175);
            attach.toolTip = attach.accessibilityLabel = [@"Attachments and options · " stringByAppendingString:title];
            CGFloat textW = textSpan(title,11.5,NSFontWeightSemibold)+8;
            CGFloat pillW = 24+textW+22;
            OTChatSurface *pill = surface(_chrome,NSMakeRect(x+pad,y-30,pillW,24),[tone colorWithAlphaComponent:OTIsDarkAppearance(self.effectiveAppearance) ? 0.18 : 0.14],12);
            if (pill) { pill.stroke = [tone colorWithAlphaComponent:0.32]; pill.strokeWidth = 0.5; }
            NSImageView *pIcon = pill ? [pill reuse:NSImageView.class] : nil;
            if (pill && !pIcon) {
                pIcon = [NSImageView new];
                pIcon.imageScaling = NSImageScaleProportionallyDown;
                [pill addSubview:pIcon];
            }
            if (pIcon) {
                pIcon.image = OTMonoSymbol(priority==2 ? @"exclamationmark.triangle.fill" : @"exclamationmark.circle.fill",11,NSFontWeightSemibold,nil);
                pIcon.contentTintColor = tone;
                pIcon.frame = NSMakeRect(7,5,14,14);
            }
            label(pill,title,NSMakeRect(24,4,textW,16),11.5,NSFontWeightSemibold,tone);
            OTChatButton *clearImp = (OTChatButton *)[self button:pill frame:NSMakeRect(pillW-22,2,20,20)
                                                           title:@"Change importance" icon:@"chevron.up.chevron.down" event:action(@"CycleImportance",nil,nil)];
            clearImp.image = OTMonoSymbol(@"chevron.up.chevron.down",9.5,NSFontWeightSemibold,@"Change importance");
            clearImp.contentTintColor = tone;
            clearImp.toolTip = clearImp.accessibilityLabel = priority == 2
                ? @"Cycle importance (Urgent → Normal)"
                : @"Cycle importance (Important → Urgent → Normal)";
            y -= 32;
        }
    }
    OTChatSurface *sendGroup = [self controlGroup:NSMakeRect(sendX,bottom,sendWidth,44) radius:OTActionRadius interactive:YES];
    OTChatButton *send = (OTChatButton *)[self button:sendGroup frame:NSMakeRect(0,0,sendWidth,44)
                           title:editing ? @"Save" : main ? @"Send message" : @"Send reply"
                            icon:editing ? nil : @"arrow.up" event:action(input.submit,nil,nil)];
    send.enabled = ![_model[@"recovering"] boolValue] && [input.string stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length>0 && !input.hasMarkedText;
    send.prominentSend = YES;
    send.contentTintColor = send.enabled ? NSColor.whiteColor : OTSecondary();
    if (!editing) send.image = OTMonoSymbol(@"arrow.up",15.5,NSFontWeightBold,send.title);
    send.needsDisplay = YES;
    return [self contextFor:input x:x+pad y:y width:width-2*pad]-5;
}

- (void)textDidBeginEditing:(NSNotification *)note { _refresh = YES; self.needsLayout = YES; }
- (void)textDidEndEditing:(NSNotification *)note { _refresh = YES; self.needsLayout = YES; }

- (void)layout {
    [super layout];
    CGFloat width = NSWidth(self.bounds), height = NSHeight(self.bounds);
    if (!_model || width < 200 || height < 280) return;
    NSRect back = _sidebarHidden ? OTBackButtonFrame(self) : NSZeroRect;
    if (!_refresh && NSEqualRects(_chrome.frame,self.bounds) &&
        (!_sidebarHidden || NSEqualRects(_back.frame,back))) return;
    _refresh = NO;
    _chrome.frame = self.bounds;

    OTConversationFrames frames = conversationFrames(self.bounds, _parent != nil);
    BOOL threadOnly = NSIsEmptyRect(frames.chat);
    BOOL editing = [_model[@"editing_msg_id"] unsignedLongLongValue] > 0;
    _mainScroll.hidden = !_room || threadOnly;
    _threadScroll.hidden = !_room || !_parent;
    _composer.enclosingScrollView.hidden = _mainScroll.hidden || editing;
    _edit.enclosingScrollView.hidden = _mainScroll.hidden || !editing;
    _reply.enclosingScrollView.hidden = _threadScroll.hidden;
    CGFloat leading = OTChatMargin;
    _back.hidden = !_sidebarHidden;
    if (_sidebarHidden) {
        _back.frame = back;
        OTStyleCircle(_back,[self useGlass]);
        _back.accessibilityLabel = _back.toolTip = threadOnly ? @"Close thread" : @"Show chats";
        _back.cell.representedObject = action(threadOnly ? @"CloseThread" : @"ToggleSidebar",nil,nil);
        leading = NSMaxX(_back.frame)+8;
    }
    if (!_room) {
        _latest.hidden = YES;
        NSImageView *icon = [_chrome reuse:NSImageView.class];
        if (!icon) {
            icon = [NSImageView imageViewWithImage:[NSImage imageWithSystemSymbolName:@"bubble.left.and.bubble.right.fill" accessibilityDescription:@"Conversations"]];
            [_chrome addSubview:icon];
        }
        icon.contentTintColor = OTAccent();
        icon.imageScaling = NSImageScaleProportionallyUpOrDown;
        icon.frame = NSMakeRect((width-48)/2,height/2-72,48,48);
        label(_chrome,@"No conversation selected",NSMakeRect(0,height/2-8,width,24),17,NSFontWeightSemibold,NSColor.labelColor).alignment = NSTextAlignmentCenter;
        OTChatSurface *start = [self controlGroup:NSMakeRect(width/2-76,height/2+30,152,38) radius:19 interactive:YES];
        [self button:start frame:NSMakeRect(0,0,152,38) title:@"Start a new chat" icon:nil event:action(@"OpenNewChat",nil,nil)];
        [_chrome finish];
        return;
    }
    if (!threadOnly) {
        CGFloat mainWidth = NSWidth(frames.chat);
        CGFloat top = [self header:mainWidth leading:leading];
        if (_findBar && !_parent) {
            CGFloat fw = MIN(mainWidth-28,380);
            _findBar.frame = NSMakeRect(mainWidth-fw-14,top+2,fw,42);
            top += 50;
        }
        CGFloat bottom = [self compose:editing ? _edit : _composer x:0 width:mainWidth];
        [self timeline:_mainScroll frame:NSMakeRect(0,top,mainWidth,MAX(1,bottom-top)) thread:NO];
    }
    if (_parent) {
        CGFloat x = NSMinX(frames.thread), threadWidth = NSWidth(frames.thread);
        BOOL hasBack = threadOnly && _sidebarHidden;
        CGFloat left = hasBack ? leading : x+10;
        CGFloat titleY = (OTTitlebarHeight-36)/2;
        CGFloat w = width-left-(hasBack ? 24 : 58);
        label(_chrome,@"Thread",NSMakeRect(left+6,titleY,w,19),15,NSFontWeightSemibold,NSColor.labelColor);
        label(_chrome,_model[@"room_title"],NSMakeRect(left+6,titleY+19,w,16),12,NSFontWeightRegular,OTSecondary());
        surface(_chrome,NSMakeRect(x,OTTitlebarHeight-0.5,threadWidth,0.5),OTControlStroke(),0);
        if (!hasBack) {
            OTChatButton *closeBtn = (OTChatButton *)[self button:_chrome frame:NSMakeRect(width-42,(OTTitlebarHeight-32)/2,32,32)
                                                           title:@"Close thread" icon:@"xmark" event:action(@"CloseThread",nil,nil)];
            closeBtn.hoverCircle = YES;
            closeBtn.image = OTMonoSymbol(@"xmark",13.5,NSFontWeightMedium,@"Close thread");
            closeBtn.contentTintColor = OTSecondary();
        }
        CGFloat bottom = [self compose:_reply x:x width:threadWidth];
        CGFloat top = OTTitlebarHeight+4;
        if (_findBar) {
            _findBar.frame = NSMakeRect(x+10,top+2,threadWidth-20,42);
            top += 50;
        }
        [self timeline:_threadScroll frame:NSMakeRect(x,top,threadWidth,MAX(1,bottom-top)) thread:YES];
    }
    [_chrome finish];
    NSRect visible = self.activeScroll.frame;
    _latest.frame = NSMakeRect(NSMaxX(visible)-44,NSMaxY(visible)-52,32,32);
    _latest.image = OTMonoSymbol(@"chevron.down",13.5,NSFontWeightSemibold,@"Latest message");
    _latest.contentTintColor = NSColor.labelColor;
    BOOL liveGlass = [self useGlass] && NSApp.activationPolicy != NSApplicationActivationPolicyProhibited;
    OTStyleCircle(_latest,[self useGlass]);
    if (!liveGlass) {
        _latest.layer.shadowColor = NSColor.blackColor.CGColor;
        _latest.layer.shadowOpacity = OTIsDarkAppearance(self.effectiveAppearance) ? 0.52 : 0.24;
        _latest.layer.shadowRadius = 8;
        _latest.layer.shadowOffset = NSMakeSize(0,-2);
        _latest.layer.masksToBounds = NO;
    }
    // Closing a thread and dismissing an inspector can take separate updates.
    if (_pendingJump && _jumpScroll == self.activeScroll && ![_model[@"panel"] length]) {
        [self highlight:_pendingJump in:_jumpScroll.documentView];
        _pendingJump = nil;
    }
    [self scrolled:nil];
    if (_focusOnLayout && !_findBar && ![_model[@"panel"] length]) {
        [self.window makeFirstResponder:threadOnly ? _reply : _focusOnLayout];
        _focusOnLayout = nil;
    }
}
@end
