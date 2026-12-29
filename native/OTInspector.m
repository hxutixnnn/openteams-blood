#import "OTUI.h"

@interface OTInspectorDocument : NSView
@end

@implementation OTInspectorDocument
- (BOOL)isFlipped { return YES; }
@end

@interface OTInspectorCell : NSButtonCell
@end
@implementation OTInspectorCell
- (NSRect)drawTitle:(NSAttributedString *)title withFrame:(NSRect)frame inView:(NSView *)view {
    if (!self.bordered && self.imagePosition == NSImageLeading) {
        frame.origin.x = 30;
        frame.size.width = MAX(1,NSWidth(view.bounds)-32);
    }
    return [super drawTitle:title withFrame:frame inView:view];
}
- (void)drawImage:(NSImage *)image withFrame:(NSRect)frame inView:(NSView *)view {
    if (!self.bordered && self.imagePosition == NSImageLeading) frame.origin.x = round(12-NSWidth(frame)/2);
    [super drawImage:image withFrame:frame inView:view];
}
@end

@interface OTInspectorButton : NSButton
@property(copy) NSString *event;
@property(copy) NSString *value;
@property(copy) NSString *extra;
@property(copy) NSString *confirmation;
@property unsigned long long number;
@property BOOL hovered;
@property BOOL hoverPill;
@property BOOL hoverCircle;
@property BOOL primaryAction;
@end

@implementation OTInspectorButton
+ (Class)cellClass { return OTInspectorCell.class; }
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
    if (self.bordered && !self.image) {
        NSRect rect = NSInsetRect(self.bounds,0.5,0.5);
        NSBezierPath *pill = [NSBezierPath bezierPathWithRoundedRect:rect xRadius:8 yRadius:8];
        BOOL active = self.enabled;
        if (_primaryAction && active) {
            NSColor *fill = OTSelection();
            if (self.highlighted) fill = [fill blendedColorWithFraction:0.18 ofColor:NSColor.blackColor];
            else if (_hovered) fill = [fill blendedColorWithFraction:0.10 ofColor:NSColor.whiteColor];
            [fill setFill];
            [pill fill];
        } else if (self.hasDestructiveAction && active) {
            BOOL dark = OTIsDarkAppearance(self.effectiveAppearance);
            CGFloat alpha = self.highlighted ? 0.28 : (_hovered ? 0.22 : (dark ? 0.16 : 0.10));
            [[NSColor.systemRedColor colorWithAlphaComponent:alpha] setFill];
            [pill fill];
            [[NSColor.systemRedColor colorWithAlphaComponent:0.35] setStroke];
            pill.lineWidth = 0.5;
            [pill stroke];
        } else {
            NSColor *fill = _hovered && active ? OTColor(0xE1E6F0,0x353E54)
                : self.highlighted && active ? [OTAccent() colorWithAlphaComponent:0.16]
                : OTColor(0xECEFF6,0x2C3447);
            [fill setFill];
            [pill fill];
            [OTControlStroke() setStroke];
            pill.lineWidth = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast ? 1 : 0.5;
            [pill stroke];
        }
        NSColor *ink = !active ? OTSecondary()
            : _primaryAction ? NSColor.whiteColor
            : self.hasDestructiveAction ? OTColor(0xB3273E,0xFF8E9F)
            : NSColor.labelColor;
        NSMutableParagraphStyle *style = [NSMutableParagraphStyle new];
        style.alignment = NSTextAlignmentCenter;
        style.lineBreakMode = NSLineBreakByTruncatingTail;
        NSDictionary *attrs = @{
            NSFontAttributeName:[NSFont systemFontOfSize:12.5 weight:NSFontWeightMedium],
            NSForegroundColorAttributeName:ink,
            NSParagraphStyleAttributeName:style
        };
        NSSize tsz = [self.title sizeWithAttributes:attrs];
        [self.title drawInRect:NSMakeRect(6,round((NSHeight(self.bounds)-tsz.height)/2),MAX(1,NSWidth(self.bounds)-12),ceil(tsz.height)+1) withAttributes:attrs];
        return;
    }
    if (_hovered && !self.bordered) {
        if (_hoverCircle) {
            [OTHoverFill() setFill];
            [[NSBezierPath bezierPathWithOvalInRect:self.bounds] fill];
        } else if (_hoverPill) {
            [OTHoverFill() setFill];
            [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:8 yRadius:8] fill];
        }
    }
    [super drawRect:dirty];
}
@end

@interface OTMediaGridTile : OTInspectorButton
@property(nonatomic, strong) NSImage *thumbImage;
@property(nonatomic) BOOL failed;
@end

@implementation OTMediaGridTile
- (void)drawRect:(NSRect)dirty {
    CGFloat bw = NSWidth(self.bounds), bh = NSHeight(self.bounds);
    NSBezierPath *clip = [NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:8 yRadius:8];
    [OTColor(0xE8ECF5, 0x22283A) setFill];
    [clip fill];
    if (_thumbImage && _thumbImage.isValid && _thumbImage.size.width > 0 && _thumbImage.size.height > 0) {
        [NSGraphicsContext saveGraphicsState];
        [clip addClip];
        CGFloat iw = _thumbImage.size.width, ih = _thumbImage.size.height;
        CGFloat scale = (iw / ih > 1.55 || ih / iw > 1.55) ? MIN(bw / iw, bh / ih) : MAX(bw / iw, bh / ih);
        CGFloat dw = iw * scale, dh = ih * scale;
        NSRect dest = NSMakeRect((bw - dw) / 2.0, (bh - dh) / 2.0, dw, dh);
        [_thumbImage drawInRect:dest fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1.0 respectFlipped:YES hints:nil];
        if (self.hovered) {
            [[NSColor.blackColor colorWithAlphaComponent:0.12] setFill];
            NSRectFillUsingOperation(self.bounds, NSCompositingOperationSourceOver);
        }
        [NSGraphicsContext restoreGraphicsState];
    } else {
        NSString *sym = _failed ? @"photo.badge.exclamationmark" : @"photo";
        NSImage *raw = [[NSImage imageWithSystemSymbolName:sym accessibilityDescription:nil]
            imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:16 weight:NSFontWeightRegular]];
        if (raw) {
            NSSize isz = raw.size;
            NSImage *tinted = [[NSImage alloc] initWithSize:isz];
            [tinted lockFocusFlipped:NO];
            [raw drawInRect:NSMakeRect(0, 0, isz.width, isz.height) fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1.0 respectFlipped:NO hints:nil];
            [OTSecondary() set];
            NSRectFillUsingOperation(NSMakeRect(0, 0, isz.width, isz.height), NSCompositingOperationSourceAtop);
            [tinted unlockFocus];
            [tinted drawInRect:NSMakeRect(round((bw - isz.width) / 2), round((bh - isz.height) / 2), isz.width, isz.height)
                      fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1.0 respectFlipped:YES hints:nil];
        }
    }
    NSBezierPath *strokePath = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, 0.5, 0.5) xRadius:7.5 yRadius:7.5];
    strokePath.lineWidth = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast ? 1.0 : 0.5;
    [OTControlStroke() setStroke];
    [strokePath stroke];
}
@end

@interface OTMessageResult : OTInspectorButton
@property CGFloat textInset;
@property(weak) NSView *previousResult;
@property(weak) OTMessageResult *nextResult;
@end

@implementation OTMessageResult
- (void)drawRect:(NSRect)dirty {
    if (self.hovered) {
        [OTHoverFill() setFill];
        [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds,-4,2) xRadius:10 yRadius:10] fill];
    }
    self.contentTintColor = self.hovered ? OTAccent() : OTSecondary();
    [self.cell drawWithFrame:NSMakeRect(_textInset,0,NSWidth(self.bounds)-_textInset,NSHeight(self.bounds)) inView:self];
}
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
    NSDictionary *base = @{NSFontAttributeName:[NSFont systemFontOfSize:13], NSForegroundColorAttributeName:OTSecondary()};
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

static NSArray<NSString *> *OTNonempty(NSArray<NSString *> *parts) {
    NSMutableArray *visible = [NSMutableArray array];
    for (NSString *part in parts) if (part.length) [visible addObject:part];
    return visible;
}

static NSString *OTJoined(NSArray<NSString *> *parts) {
    return [OTNonempty(parts) componentsJoinedByString:@" · "];
}

static NSString *OTFormatMeetingStart(NSDictionary *start) {
    NSString *raw = start[@"date_time"] ?: @"";
    NSString *tzName = start[@"time_zone"] ?: @"";
    if (!raw.length) return @"";
    NSString *clean = raw;
    NSRange dot = [raw rangeOfString:@"."];
    if (dot.location != NSNotFound) {
        NSRange rest = NSMakeRange(NSMaxRange(dot), raw.length - NSMaxRange(dot));
        NSRange end = [raw rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet options:0 range:rest];
        clean = end.location == NSNotFound ? [raw substringToIndex:dot.location]
            : [[raw substringToIndex:dot.location] stringByAppendingString:[raw substringFromIndex:end.location]];
    }
    NSDate *date = nil;
    NSDateFormatter *parser = [NSDateFormatter new];
    parser.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    NSTimeZone *tz = [tzName.uppercaseString isEqual:@"UTC"] ? [NSTimeZone timeZoneForSecondsFromGMT:0]
        : (tzName.length ? [NSTimeZone timeZoneWithName:tzName] : nil);
    if (tz) {
        parser.timeZone = tz;
        for (NSString *fmt in @[@"yyyy-MM-dd'T'HH:mm:ss", @"yyyy-MM-dd'T'HH:mm:ssZZZZZ", @"yyyy-MM-dd'T'HH:mm:ssX"]) {
            parser.dateFormat = fmt;
            date = [parser dateFromString:clean];
            if (date) break;
        }
    } else {
        NSISO8601DateFormatter *iso = [NSISO8601DateFormatter new];
        date = [iso dateFromString:clean];
    }
    if (!date) return OTJoined(@[raw, tzName]);
    return [NSDateFormatter localizedStringFromDate:date dateStyle:NSDateFormatterMediumStyle timeStyle:NSDateFormatterShortStyle];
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

@interface OTInspectorHeaderLine : NSView
@end
@implementation OTInspectorHeaderLine
- (void)drawRect:(NSRect)dirty {
    [OTControlStroke() setFill];
    NSRectFillUsingOperation(self.bounds,NSCompositingOperationSourceOver);
}
@end

@interface OTInspectorCard : NSView
@end
@implementation OTInspectorCard
- (BOOL)isFlipped { return YES; }
- (void)drawRect:(NSRect)dirty {
    NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds,0.5,0.5) xRadius:10 yRadius:10];
    [OTColor(0xF5F7FC,0x252C3D) setFill];
    [path fill];
    [OTControlStroke() setStroke];
    path.lineWidth = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast ? 1 : 0.5;
    [path stroke];
}
@end

@interface OTInspectorQuoteCard : NSView
@end
@implementation OTInspectorQuoteCard
- (BOOL)isFlipped { return YES; }
- (void)drawRect:(NSRect)dirty {
    NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:10 yRadius:10];
    [OTColor(0xEAEFF8,0x1D2333) setFill];
    [path fill];
    NSBezierPath *bar = [NSBezierPath bezierPathWithRoundedRect:NSMakeRect(6,8,3,MAX(6,NSHeight(self.bounds)-16)) xRadius:1.5 yRadius:1.5];
    [OTAccent() setFill];
    [bar fill];
}
@end

@interface OTForwardThumbView : NSView
@property(nonatomic, strong) NSImage *thumbImage;
@property(nonatomic) NSUInteger extraCount;
@end

@implementation OTForwardThumbView
- (BOOL)isFlipped { return YES; }
- (void)drawRect:(NSRect)dirty {
    CGFloat bw = NSWidth(self.bounds), bh = NSHeight(self.bounds);
    NSBezierPath *clip = [NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:8 yRadius:8];
    [OTColor(0xDCE3F2, 0x262E44) setFill];
    [clip fill];
    if (_thumbImage && _thumbImage.isValid && _thumbImage.size.width > 0 && _thumbImage.size.height > 0) {
        [NSGraphicsContext saveGraphicsState];
        [clip addClip];
        CGFloat iw = _thumbImage.size.width, ih = _thumbImage.size.height;
        CGFloat scale = (iw / ih > 1.55 || ih / iw > 1.55) ? MIN(bw / iw, bh / ih) : MAX(bw / iw, bh / ih);
        CGFloat dw = iw * scale, dh = ih * scale;
        [_thumbImage drawInRect:NSMakeRect((bw - dw) / 2.0, (bh - dh) / 2.0, dw, dh)
                       fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1.0 respectFlipped:YES hints:nil];
        [NSGraphicsContext restoreGraphicsState];
    } else {
        NSImage *raw = [[NSImage imageWithSystemSymbolName:@"photo" accessibilityDescription:nil]
            imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:15 weight:NSFontWeightRegular]];
        if (raw) {
            NSSize isz = raw.size;
            NSImage *tinted = [[NSImage alloc] initWithSize:isz];
            [tinted lockFocusFlipped:NO];
            [raw drawInRect:NSMakeRect(0, 0, isz.width, isz.height) fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1.0 respectFlipped:NO hints:nil];
            [OTSecondary() set];
            NSRectFillUsingOperation(NSMakeRect(0, 0, isz.width, isz.height), NSCompositingOperationSourceAtop);
            [tinted unlockFocus];
            [tinted drawInRect:NSMakeRect(round((bw - isz.width) / 2), round((bh - isz.height) / 2), isz.width, isz.height)
                      fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1.0 respectFlipped:YES hints:nil];
        }
    }
    NSBezierPath *strokePath = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, 0.5, 0.5) xRadius:7.5 yRadius:7.5];
    strokePath.lineWidth = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast ? 1.0 : 0.5;
    [OTControlStroke() setStroke];
    [strokePath stroke];
    if (_extraCount > 0) {
        NSString *badge = [NSString stringWithFormat:@"+%lu", (unsigned long)_extraCount];
        NSDictionary *attrs = @{
            NSFontAttributeName: OTTabularFont(9.5, NSFontWeightBold),
            NSForegroundColorAttributeName: NSColor.whiteColor
        };
        NSSize tsz = [badge sizeWithAttributes:attrs];
        CGFloat pw = MAX(18, ceil(tsz.width) + 8), ph = 14;
        NSRect pill = NSMakeRect(bw - pw - 3.5, bh - ph - 3.5, pw, ph);
        [[NSColor colorWithSRGBRed:0.08 green:0.10 blue:0.16 alpha:0.84] setFill];
        NSBezierPath *pillPath = [NSBezierPath bezierPathWithRoundedRect:pill xRadius:ph / 2 yRadius:ph / 2];
        [pillPath fill];
        [[NSColor.whiteColor colorWithAlphaComponent:0.25] setStroke];
        pillPath.lineWidth = 0.5;
        [pillPath stroke];
        [badge drawAtPoint:NSMakePoint(round(NSMidX(pill) - tsz.width / 2), round(NSMidY(pill) - tsz.height / 2)) withAttributes:attrs];
    }
}
@end

@interface OTInspectorCodeBox : NSView
@end
@implementation OTInspectorCodeBox
- (BOOL)isFlipped { return YES; }
- (void)drawRect:(NSRect)dirty {
    NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds,0.5,0.5) xRadius:8 yRadius:8];
    [OTColor(0xF0F3FA,0x161B26) setFill];
    [path fill];
    [OTControlStroke() setStroke];
    path.lineWidth = 0.5;
    [path stroke];
}
@end

@interface OTInspectorFieldSurface : NSView
@end
@implementation OTInspectorFieldSurface
- (BOOL)isFlipped { return YES; }
- (void)drawRect:(NSRect)dirty {
    NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds,0.5,0.5) xRadius:8 yRadius:8];
    [OTColor(0xF3F5FA,0x262C3D) setFill];
    [path fill];
    [OTControlStroke() setStroke];
    path.lineWidth = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast ? 1 : 0.5;
    [path stroke];
}
@end

static NSImage *OTAvailabilityMenuImage(NSString *availability) {
    NSImage *img = [NSImage imageWithSize:NSMakeSize(12,12) flipped:NO drawingHandler:^BOOL(NSRect rect) {
        NSRect dot = NSInsetRect(rect,1,1);
        CGFloat s = NSWidth(dot);
        if ([availability isEqual:@"Available"]) {
            [OTRGB(0x23A55A) setFill];
            [[NSBezierPath bezierPathWithOvalInRect:dot] fill];
            NSBezierPath *check = [NSBezierPath bezierPath];
            [check moveToPoint:NSMakePoint(NSMinX(dot)+s*0.24,NSMinY(dot)+s*0.48)];
            [check lineToPoint:NSMakePoint(NSMinX(dot)+s*0.44,NSMinY(dot)+s*0.28)];
            [check lineToPoint:NSMakePoint(NSMinX(dot)+s*0.78,NSMinY(dot)+s*0.72)];
            check.lineWidth = 1.3;
            check.lineCapStyle = NSLineCapStyleRound;
            check.lineJoinStyle = NSLineJoinStyleRound;
            [NSColor.whiteColor setStroke];
            [check stroke];
        } else if ([availability isEqual:@"Busy"] || [availability isEqual:@"DoNotDisturb"]) {
            [OTRGB(0xE0434E) setFill];
            [[NSBezierPath bezierPathWithOvalInRect:dot] fill];
            if ([availability isEqual:@"DoNotDisturb"]) {
                [NSColor.whiteColor setFill];
                [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(NSMidX(dot)-s*0.28,NSMidY(dot)-0.85,s*0.56,1.7) xRadius:0.85 yRadius:0.85] fill];
            }
        } else if ([availability isEqual:@"Away"]) {
            [OTRGB(0xEA9A28) setFill];
            [[NSBezierPath bezierPathWithOvalInRect:dot] fill];
            NSBezierPath *hands = [NSBezierPath bezierPath];
            [hands moveToPoint:NSMakePoint(NSMidX(dot),NSMinY(dot)+s*0.76)];
            [hands lineToPoint:NSMakePoint(NSMidX(dot),NSMidY(dot))];
            [hands lineToPoint:NSMakePoint(NSMinX(dot)+s*0.72,NSMinY(dot)+s*0.36)];
            hands.lineWidth = 1.2;
            hands.lineCapStyle = NSLineCapStyleRound;
            hands.lineJoinStyle = NSLineJoinStyleRound;
            [NSColor.whiteColor setStroke];
            [hands stroke];
        } else {
            [OTRGB(0x8E95A8) setStroke];
            NSBezierPath *ring = [NSBezierPath bezierPathWithOvalInRect:NSInsetRect(dot,0.75,0.75)];
            ring.lineWidth = 1.5;
            [ring stroke];
        }
        return YES;
    }];
    img.template = NO;
    return img;
}

@interface OTInspectorCloseButton : NSButton
@property BOOL hovered;
@property BOOL compactCircle;
@end
@implementation OTInspectorCloseButton
- (instancetype)initWithFrame:(NSRect)frame {
    if ((self = [super initWithFrame:frame])) {
        NSTrackingAreaOptions options = NSTrackingMouseEnteredAndExited | NSTrackingInVisibleRect | NSTrackingActiveInKeyWindow;
        [self addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect options:options owner:self userInfo:nil]];
    }
    return self;
}
- (void)mouseEntered:(NSEvent *)event {
    _hovered = YES;
    if (!_compactCircle) self.contentTintColor = NSColor.labelColor;
    self.needsDisplay = YES;
}
- (void)mouseExited:(NSEvent *)event {
    _hovered = NO;
    if (!_compactCircle) self.contentTintColor = OTSecondary();
    self.needsDisplay = YES;
}
- (void)drawRect:(NSRect)dirty {
    if (!_compactCircle && (_hovered || self.highlighted)) {
        NSColor *fill = self.highlighted ? [OTAccent() colorWithAlphaComponent:0.14] : OTHoverFill();
        [fill setFill];
        [[NSBezierPath bezierPathWithOvalInRect:self.bounds] fill];
    }
    [super drawRect:dirty];
}
@end

@interface OTInspector () <NSSearchFieldDelegate, NSTableViewDelegate, NSTableViewDataSource>
@end

@implementation OTInspector {
    OTEmit _emit;
    NSScrollView *_scroll;
    OTInspectorDocument *_body;
    NSTextField *_heading;
    OTSegmentBar *_tabs;
    NSTextField *_field;
    OTInspectorButton *_fieldButton;
    NSTextField *_searchHint;
    NSString *_changeEvent;
    NSString *_returnEvent;
    NSString *_fieldKey;
    NSString *_lastText;
    NSDictionary *_state;
    CGFloat _y, _bodyWidth;
    OTInspectorDocument *_searchHeader;
    OTInspectorHeaderLine *_line;
    NSBox *_edge;
    OTInspectorCloseButton *_close;
    NSMutableDictionary *_positions;
    NSArray *_matches;
    NSImage *_previewImage;
    NSData *_previewImageData;
    NSSearchField *_forwardFilterField;
    NSString *_forwardFilter;
    BOOL _showAllMedia;
}

- (BOOL)isFlipped { return YES; }
- (void)drawRect:(NSRect)dirty {
    if (!_inSidebar) OTDrawPane(self,OTSidebarColor(),.94);
}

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
    _heading.alignment = NSTextAlignmentCenter;
    [self addSubview:_heading];

    OTInspectorCloseButton *close = _close = [[OTInspectorCloseButton alloc] initWithFrame:NSZeroRect];
    close.target = self;
    close.action = @selector(closePanel:);
    close.bordered = NO;
    close.imagePosition = NSImageOnly;
    close.contentTintColor = OTSecondary();
    close.accessibilityLabel = @"Close inspector";
    close.toolTip = @"Close (Esc)";
    [self addSubview:close];
    [self updateCloseGlyph];

    OTInspectorHeaderLine *line = _line = [[OTInspectorHeaderLine alloc] initWithFrame:NSZeroRect];
    line.autoresizingMask = NSViewWidthSizable;
    [self addSubview:line];

    _scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(8, OTTitlebarHeight, 332, NSHeight(self.bounds) - OTTitlebarHeight - 16)];
    _scroll.automaticallyAdjustsContentInsets = NO;
    _searchHeader = [OTInspectorDocument new];
    [self addSubview:_searchHeader];
    _scroll.hasVerticalScroller = YES;
    _scroll.drawsBackground = NO;
    _bodyWidth = 292;
    _body = [[OTInspectorDocument alloc] initWithFrame:NSMakeRect(0, 0, _bodyWidth + 2 * OTInset, 1)];
    _scroll.documentView = _body;
    [self addSubview:_scroll];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(mediaUpdated:)
        name:OTMediaDidUpdateNotification object:OTMediaStore.shared];
    return self;
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (void)mediaUpdated:(NSNotification *)note {
    if ([note.userInfo[@"avatar"] boolValue]) return;
    NSString *panel = _state[@"panel"];
    BOOL authChanged = [note.userInfo[@"authChanged"] boolValue];
    NSString *url = note.userInfo[@"url"];
    if ([panel isEqual:@"forward"]) {
        NSString *fwdURL = _state[@"forward_msg_image_url"];
        if ([fwdURL isKindOfClass:NSString.class] && fwdURL.length && (authChanged || [url isEqual:fwdURL])) {
            [self renderBody];
        }
        return;
    }
    if (![panel isEqual:@"info"]) return;
    for (NSDictionary *msg in _state[@"messages"]) {
        if ([msg[@"deleted"] boolValue]) continue;
        NSArray<NSString *> *images = OTMessageInlineImages(msg);
        if (authChanged && images.count) { [self renderBody]; return; }
        if (url.length && [images containsObject:url]) { [self renderBody]; return; }
    }
}

- (void)updateCloseGlyph {
    if (_compact && !_inSidebar) {
        _close.compactCircle = YES;
        OTStyleBackButton(_close,YES);
        return;
    }
    _close.compactCircle = NO;
    _close.bordered = NO;
    _close.layer.backgroundColor = nil;
    _close.layer.borderWidth = 0;
    _close.layer.borderColor = nil;
    _close.layer.cornerRadius = 0;
    NSString *sym = _showsChild ? @"chevron.left" : @"xmark";
    _close.image = [[NSImage imageWithSystemSymbolName:sym accessibilityDescription:nil]
        imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:13 weight:NSFontWeightMedium]];
    _close.contentTintColor = _close.hovered ? NSColor.labelColor : OTSecondary();
}
- (NSView *)transitionView { return _compact ? _scroll : self; }
- (void)setCompact:(BOOL)compact {
    if (_compact == compact) return;
    [self.transitionView.layer removeAnimationForKey:@"ot.navigation"];
    _compact = compact;
    _edge.hidden = compact || _inSidebar;
    [self updateCloseGlyph];
    self.needsLayout = YES;
}
- (void)setInSidebar:(BOOL)inSidebar {
    _inSidebar = inSidebar;
    _edge.hidden = inSidebar || _compact;
    _close.accessibilityLabel = inSidebar ? @"Close sidebar page" : @"Close inspector";
    [self updateCloseGlyph];
    self.needsLayout = YES;
}
- (void)setShowsChild:(BOOL)showsChild {
    if (_showsChild == showsChild) return;
    _showsChild = showsChild;
    _close.accessibilityLabel = showsChild ? @"Back" : (_inSidebar ? @"Close sidebar page" : @"Close inspector");
    [self updateCloseGlyph];
    self.needsLayout = YES;
}
- (CGFloat)bodyInset {
    return _inSidebar ? OTInset - (OTSidebarInset+1) : OTInset;
}
- (void)layout {
    [super layout];
    CGFloat width = NSWidth(self.bounds);
    CGFloat top = OTTitlebarHeight;
    CGFloat controls = OTWindowControlsInset(self);
    _close.frame = (_compact && !_inSidebar) ? OTBackButtonFrame(self)
        : _showsChild ? NSMakeRect(MAX(14,controls),(top-28)/2,28,28)
        : NSMakeRect(width-42,(top-28)/2,28,28);
    if (_compact && !_inSidebar) {
        _close.compactCircle = YES;
        OTStyleCircle(_close,OTUseGlass());
    } else {
        _close.compactCircle = NO;
        _close.bordered = NO;
        _close.layer.backgroundColor = nil;
        _close.layer.borderWidth = 0;
        _close.layer.borderColor = nil;
        _close.layer.cornerRadius = 0;
    }
    CGFloat leading = (_showsChild || (_compact && !_inSidebar)) ? NSMaxX(_close.frame)+8 : MAX(14,controls);
    CGFloat trailing = _showsChild ? 14 : 50;
    CGFloat titleWidth = MIN(MAX(1,width-leading-trailing),ceil(_heading.intrinsicContentSize.width)+6);
    CGFloat centeredX = floor((width-titleWidth)/2);
    CGFloat maxX = MAX(leading,width-trailing-titleWidth);
    _heading.frame = NSMakeRect(MIN(maxX,MAX(leading,centeredX)),(top-22)/2,titleWidth,22);
    BOOL search = [_state[@"panel"] isEqual:@"search"];
    _searchHeader.hidden = !search;
    CGFloat edge = _inSidebar ? OTSidebarInset+1 : 0;
    _searchHeader.frame = NSMakeRect(edge,top,MAX(1,width-2*edge),OTFilterHeight+44);
    if (search) top += NSHeight(_searchHeader.frame);
    _line.hidden = NO;
    _line.frame = NSMakeRect(edge,top-0.5,MAX(1,width-2*edge),0.5);
    CGFloat inset = _inSidebar ? 0 : 8;
    _scroll.frame = NSMakeRect(inset+edge,top,MAX(1,width-inset-2*edge),MAX(1,NSHeight(self.bounds)-top-2*inset));
    if (_inSidebar) OTScrollEdges(_scroll,0,_compact ? 8 : 0,0);
    CGFloat available = MAX(1,MIN(width-2*inset,_scroll.contentSize.width)-2*self.bodyInset);
    if (_bodyWidth != available) {
        _bodyWidth = available;
        if (_state) [self renderBody];
    }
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
    b.hoverPill = YES;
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
    CGFloat x = self.bodyInset;
    for (OTInspectorButton *button in buttons) {
        CGFloat width = MIN(_bodyWidth, ceil(button.intrinsicContentSize.width) + 4);
        if (x + width > self.bodyInset + _bodyWidth) {
            x = self.bodyInset;
            _y += 32;
        }
        button.frame = NSMakeRect(x, _y, width, 32);
        [_body addSubview:button];
        x += width + 4;
    }
    _y += 39;
}

- (void)actionRow:(OTInspectorButton *)button symbol:(NSString *)symbol disclosure:(BOOL)disclosure {
    button.frame = NSMakeRect(self.bodyInset,_y,_bodyWidth,34);
    button.bordered = NO;
    button.alignment = NSTextAlignmentLeft;
    button.imagePosition = NSImageLeading;
    NSImage *icon = [NSImage imageWithSystemSymbolName:symbol accessibilityDescription:nil];
    button.image = [icon imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:14.5 weight:NSFontWeightMedium]];
    button.font = [NSFont systemFontOfSize:13 weight:NSFontWeightMedium];
    NSColor *labelInk = button.hasDestructiveAction ? NSColor.systemRedColor : NSColor.labelColor;
    button.contentTintColor = button.hasDestructiveAction ? NSColor.systemRedColor : OTAccent();
    NSMutableParagraphStyle *style = [NSMutableParagraphStyle new];
    style.lineBreakMode = NSLineBreakByTruncatingTail;
    button.attributedTitle = [[NSAttributedString alloc] initWithString:button.title attributes:@{
        NSFontAttributeName:button.font, NSForegroundColorAttributeName:labelInk, NSParagraphStyleAttributeName:style
    }];
    [_body addSubview:button];
    if (disclosure) {
        NSImageView *chev = [[NSImageView alloc] initWithFrame:NSMakeRect(self.bodyInset+_bodyWidth-16,_y+10,12,14)];
        chev.image = [[NSImage imageWithSystemSymbolName:@"chevron.right" accessibilityDescription:nil]
            imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:10.5 weight:NSFontWeightSemibold]];
        chev.contentTintColor = OTChevronTint();
        [_body addSubview:chev];
    }
    _y += 35;
}

- (void)actionRow:(OTInspectorButton *)button symbol:(NSString *)symbol {
    [self actionRow:button symbol:symbol disclosure:NO];
}

- (void)placeActions:(NSArray<OTInspectorButton *> *)actions at:(CGFloat)y context:(NSString *)name {
    CGFloat right = self.bodyInset+_bodyWidth;
    for (OTInspectorButton *button in actions.reverseObjectEnumerator) {
        right -= 32;
        button.frame = NSMakeRect(right,y,32,32);
        button.bordered = NO;
        button.hoverCircle = YES;
        button.contentTintColor = OTSecondary();
        button.imagePosition = NSImageOnly;
        if (button.image) {
            button.image = [button.image imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:14.5 weight:NSFontWeightMedium]];
        }
        button.accessibilityValue = name;
        button.toolTip = OTJoined(@[button.title,name ?: @""]);
        [_body addSubview:button];
    }
}

- (NSDictionary<NSString *, NSString *> *)presenceByName {
    NSMutableDictionary<NSString *, NSString *> *map = [NSMutableDictionary dictionary];
    NSString *acct = _state[@"account_label"];
    NSString *ownAvail = _state[@"own_availability"];
    if ([acct isKindOfClass:NSString.class] && acct.length && [ownAvail isKindOfClass:NSString.class] && ownAvail.length)
        map[acct] = ownAvail;
    for (NSDictionary *room in _state[@"rooms"]) {
        if (![room isKindOfClass:NSDictionary.class] || [room[@"channel"] boolValue]) continue;
        NSString *title = room[@"title"];
        NSString *avail = room[@"availability"];
        if ([title isKindOfClass:NSString.class] && title.length && [avail isKindOfClass:NSString.class] && avail.length)
            map[title] = avail;
    }
    return map;
}

- (NSDictionary<NSString *, NSString *> *)avatarByName {
    NSMutableDictionary<NSString *, NSString *> *map = [NSMutableDictionary dictionary];
    for (NSDictionary *room in _state[@"rooms"]) {
        if (![room isKindOfClass:NSDictionary.class] || [room[@"channel"] boolValue]) continue;
        NSString *title = room[@"title"];
        NSString *aid = room[@"avatar_id"];
        if ([title isKindOfClass:NSString.class] && title.length && [aid isKindOfClass:NSString.class] && aid.length)
            map[title] = aid;
    }
    NSArray *members = _state[@"room_members"];
    NSArray *memberAvatars = _state[@"room_member_avatars"];
    for (NSUInteger i = 0; i < members.count && i < memberAvatars.count; i++) {
        NSString *member = members[i];
        NSString *aid = memberAvatars[i];
        if ([member isKindOfClass:NSString.class] && member.length && [aid isKindOfClass:NSString.class] && aid.length)
            map[member] = aid;
    }
    for (NSDictionary *c in _state[@"contacts_list"]) {
        if (![c isKindOfClass:NSDictionary.class]) continue;
        NSString *name = c[@"display_name"];
        NSString *aid = c[@"id"];
        if ([name isKindOfClass:NSString.class] && name.length && [aid isKindOfClass:NSString.class] && aid.length)
            map[name] = aid;
    }
    NSString *ownName = _state[@"account_label"];
    NSString *ownID = _state[@"own_avatar_id"];
    if ([ownName isKindOfClass:NSString.class] && ownName.length && [ownID isKindOfClass:NSString.class] && ownID.length)
        map[ownName] = ownID;
    return map;
}

- (void)identity:(NSString *)name details:(NSArray<NSString *> *)details channel:(BOOL)channel actions:(NSArray<OTInspectorButton *> *)actions {
    [self identity:name details:details channel:channel actions:actions presence:nil userID:nil];
}

- (void)identity:(NSString *)name details:(NSArray<NSString *> *)details channel:(BOOL)channel actions:(NSArray<OTInspectorButton *> *)actions presence:(NSString *)presence {
    [self identity:name details:details channel:channel actions:actions presence:presence userID:nil];
}

- (void)identity:(NSString *)name details:(NSArray<NSString *> *)details channel:(BOOL)channel actions:(NSArray<OTInspectorButton *> *)actions presence:(NSString *)presence userID:(NSString *)userID {
    details = OTNonempty(details);
    CGFloat size = actions.count ? 38 : 46;
    CGFloat x = self.bodyInset+size+8;
    CGFloat w = MAX(1,_bodyWidth-size-10-actions.count*32);
    CGFloat start = _y;
    OTAvatar *avatar = [[OTAvatar alloc] initWithFrame:NSMakeRect(self.bodyInset,start,size,size)];
    [avatar configure:name initials:nil channel:channel userID:userID];
    [_body addSubview:avatar];
    if (!channel && OTPresenceKnown(presence)) {
        CGFloat bs = size >= 44 ? 15 : 13;
        OTPresenceBadge *badge = [[OTPresenceBadge alloc] initWithFrame:NSMakeRect(self.bodyInset+size-bs+2,start+size-bs+2,bs,bs)];
        badge.availability = presence;
        badge.ringColor = OTSidebarColor();
        badge.accessibilityLabel = OTPresenceDisplayName(presence);
        [_body addSubview:badge];
    }
    NSTextField *title = [NSTextField wrappingLabelWithString:name ?: @""];
    title.font = [NSFont systemFontOfSize:actions.count ? 14 : 16 weight:NSFontWeightSemibold];
    title.selectable = YES;
    if (actions.count) {
        title.maximumNumberOfLines = 2;
        title.toolTip = name;
    }
    CGFloat h = ceil([title.cell cellSizeForBounds:NSMakeRect(0,0,w,CGFLOAT_MAX)].height);
    title.frame = NSMakeRect(x,start+(details.count ? 1 : MAX(0,floor((size-h)/2))),w,h);
    [_body addSubview:title];
    CGFloat bottom = NSMaxY(title.frame);
    for (NSString *line in details) {
        if (bottom+2 >= start+size) w = MAX(1,_bodyWidth-size-10);
        NSTextField *subtitle = [NSTextField wrappingLabelWithString:line];
        if (actions.count) {
            subtitle.maximumNumberOfLines = 1;
            subtitle.lineBreakMode = [line containsString:@"@"] ? NSLineBreakByTruncatingMiddle : NSLineBreakByTruncatingTail;
            subtitle.toolTip = line;
        }
        subtitle.font = [NSFont systemFontOfSize:12];
        subtitle.textColor = OTSecondary();
        subtitle.selectable = YES;
        CGFloat height = ceil([subtitle.cell cellSizeForBounds:NSMakeRect(0,0,w,CGFLOAT_MAX)].height);
        subtitle.frame = NSMakeRect(x,bottom+2,w,height);
        [_body addSubview:subtitle];
        bottom = NSMaxY(subtitle.frame);
    }
    [self placeActions:actions at:start+floor((size-32)/2) context:name];
    _y = MAX(start+size,bottom)+14;
}

- (NSTextField *)label:(NSString *)text heading:(BOOL)heading reusing:(NSTextField *)label {
    if (!text.length) return nil;
    if (!label) label = [NSTextField wrappingLabelWithString:text];
    else if (![label.stringValue isEqual:text]) label.stringValue = text;
    label.font = heading ? [NSFont systemFontOfSize:13 weight:NSFontWeightSemibold] : [NSFont systemFontOfSize:13];
    label.textColor = heading ? NSColor.labelColor : OTSecondary();
    label.selectable = YES;
    label.lineBreakMode = NSLineBreakByWordWrapping;
    label.preferredMaxLayoutWidth = _bodyWidth;
    CGFloat height = ceil([label.cell cellSizeForBounds:NSMakeRect(0, 0, _bodyWidth, CGFLOAT_MAX)].height);
    label.frame = NSMakeRect(self.bodyInset, _y, _bodyWidth, height + 2);
    if (!label.superview) [_body addSubview:label];
    _y += height + 7;
    return label;
}

- (void)title:(NSString *)text { [self label:text heading:YES reusing:nil]; }
- (void)detail:(NSString *)text { [self label:text heading:NO reusing:nil]; }

- (void)separator {
    OTInspectorHeaderLine *line = [[OTInspectorHeaderLine alloc] initWithFrame:NSMakeRect(self.bodyInset,_y+5,_bodyWidth,0.5)];
    [_body addSubview:line];
    _y += 14;
}

- (void)field:(NSString *)placeholder key:(NSString *)key event:(NSString *)event
       submit:(NSString *)submit title:(NSString *)title {
    _changeEvent = event;
    _returnEvent = submit;
    _fieldKey = key;
    if (!_field) {
        BOOL search = [key isEqual:@"server_search"] || [key isEqual:@"gif_query_field"];
        if (search) {
            OTCleanSearchField *sf = [[OTCleanSearchField alloc] initWithFrame:NSZeroRect];
            sf.cornerRadius = 8;
            sf.surfaceFill = OTColor(0xFFFFFF, 0x1A2030);
            _field = sf;
        } else {
            OTCleanTextField *tf = [[OTCleanTextField alloc] initWithFrame:NSZeroRect];
            tf.cornerRadius = 8;
            tf.surfaceFill = OTColor(0xFFFFFF, 0x1A2030);
            _field = tf;
        }
        _field.delegate = self;
        _field.usesSingleLineMode = YES;
        _field.lineBreakMode = NSLineBreakByTruncatingTail;
        [([key isEqual:@"server_search"] ? _searchHeader : _body) addSubview:_field];
    }
    if ([_field isKindOfClass:NSSearchField.class]) {
        OTStyleSearchPlaceholder((NSSearchField *)_field, placeholder);
    } else {
        OTStyleTextPlaceholder(_field, placeholder);
    }
    [_field setAccessibilityLabel:placeholder];
    CGFloat width = _bodyWidth;
    CGFloat fieldHeight = ([key isEqual:@"server_search"] || [key isEqual:@"gif_query_field"]) ? 30 : 30;
    if (title.length && !_fieldButton) {
        _fieldButton = [self button:title event:submit];
        _fieldButton.primaryAction = YES;
        [_field.superview addSubview:_fieldButton];
    }
    _fieldButton.hidden = !title.length;
    if (title.length) {
        _fieldButton.controlSize = NSControlSizeRegular;
        CGFloat w = MAX(58, ceil(_fieldButton.intrinsicContentSize.width) + 12);
        width -= w + 8;
        _fieldButton.frame = NSMakeRect(self.bodyInset + width + 8, _y, w, fieldHeight);
        [self updateFieldButtonEnabled];
    }
    _field.frame = NSMakeRect(self.bodyInset, _y, width, fieldHeight);
    _y += 42;
}

- (void)updateFieldButtonEnabled {
    if (!_fieldButton || !_field) return;
    if ([_fieldKey isEqual:@"server_search"] || [_fieldKey isEqual:@"gif_query_field"]) {
        _fieldButton.enabled = YES;
        return;
    }
    BOOL hasText = [[_field.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] length] > 0;
    BOOL canClearNote = [_fieldKey isEqual:@"status_note_field"] && [_state[@"own_status_note"] length] > 0;
    _fieldButton.enabled = hasText || canClearNote;
    _fieldButton.needsDisplay = YES;
}

- (void)controlTextDidChange:(NSNotification *)note {
    if (note.object == _forwardFilterField) {
        if (![(NSTextView *)_forwardFilterField.currentEditor hasMarkedText]) {
            _forwardFilter = [_forwardFilterField.stringValue copy];
            [self renderBody];
        }
        return;
    }
    if (note.object != _field || [(NSTextView *)_field.currentEditor hasMarkedText]) return;
    _lastText = _field.stringValue;
    [self updateFieldButtonEnabled];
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
    NSDictionary<NSString *, NSString *> *avatarMap = [self avatarByName];
    OTMessageResult *previous = nil;
    for (NSDictionary *item in items) {
        NSString *roomName = item[@"title"] ?: @"";
        NSString *senderName = item[@"sender"] ?: @"";
        NSString *heading = OTJoined(@[roomName, senderName]);
        NSString *preview = OTStripMarkdownSummary(item[@"preview"]);
        NSString *identifier = item[saved ? @"message_id" : @"id"];
        NSString *action = identifier.length ? @"Go to message" : @"Open conversation";
        CGFloat offset = _bodyWidth >= 258 ? 44 : 0;
        OTMessageResult *jump = [[OTMessageResult alloc] initWithFrame:NSMakeRect(self.bodyInset,_y,_bodyWidth,64)];
        jump.textInset = offset;
        if (offset) {
            OTAvatar *avatar = [[OTAvatar alloc] initWithFrame:NSMakeRect(0,14,36,36)];
            NSString *uid = avatarMap[senderName] ?: avatarMap[roomName];
            [avatar configure:senderName.length ? senderName : roomName initials:nil channel:NO userID:uid];
            [jump addSubview:avatar];
        }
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
        jump.image = [[NSImage imageWithSystemSymbolName:@"chevron.right" accessibilityDescription:nil]
            imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:11.5 weight:NSFontWeightSemibold]];
        jump.contentTintColor = OTChevronTint();
        jump.accessibilityLabel = action;
        jump.accessibilityValue = OTJoined(@[heading,preview]);
        jump.toolTip = OTJoined(@[action,heading,preview]);
        NSMutableParagraphStyle *style = [NSMutableParagraphStyle new];
        style.lineBreakMode = NSLineBreakByTruncatingTail;
        style.paragraphSpacing = 4;
        NSMutableAttributedString *text = [NSMutableAttributedString new];
        if (roomName.length) {
            [text appendAttributedString:[[NSAttributedString alloc] initWithString:roomName
                attributes:@{NSFontAttributeName:[NSFont systemFontOfSize:13 weight:NSFontWeightSemibold],NSForegroundColorAttributeName:NSColor.labelColor}]];
            if (senderName.length) {
                [text appendAttributedString:[[NSAttributedString alloc] initWithString:[@" · " stringByAppendingString:senderName]
                    attributes:@{NSFontAttributeName:[NSFont systemFontOfSize:12.5 weight:NSFontWeightRegular],NSForegroundColorAttributeName:OTSecondary()}]];
            }
        } else {
            [text appendAttributedString:[[NSAttributedString alloc] initWithString:heading.length ? heading : action
                attributes:@{NSFontAttributeName:[NSFont systemFontOfSize:13 weight:NSFontWeightSemibold],NSForegroundColorAttributeName:NSColor.labelColor}]];
        }
        [text appendAttributedString:[[NSAttributedString alloc] initWithString:@"\n"]];
        [text appendAttributedString:OTResultPreview(preview,query,_bodyWidth-offset)];
        [text addAttribute:NSParagraphStyleAttributeName value:style range:NSMakeRange(0,text.length)];
        jump.attributedTitle = text;
        [_body addSubview:jump];
        _y += 64;
        NSBox *line = [[NSBox alloc] initWithFrame:NSMakeRect(self.bodyInset+offset,_y,_bodyWidth-offset,1)];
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
        cell.contentInset = self.bodyInset;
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
    _tabs.frame = NSMakeRect(self.bodyInset,36,_bodyWidth,OTFilterHeight);
    _y = 0;
    BOOL showHint = mode != 2 && ![_state[@"search_complete"] boolValue];
    _searchHint.hidden = !showHint;
    if (showHint) {
        NSString *hint = directory ? @"Find someone to start a one-on-one chat." : @"Search messages across Teams.";
        _searchHint = [self label:hint heading:NO reusing:_searchHint];
        if ([_state[@"loading"] boolValue]) [self detail:@"Loading…"];
        return;
    }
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
            NSTableView *list = [[NSTableView alloc] initWithFrame:NSMakeRect(0,_y,_bodyWidth+2*self.bodyInset,OTRoomHeight*matches.count)];
            list.headerView = nil;
            list.style = NSTableViewStylePlain;
            list.rowHeight = OTRoomHeight;
            list.intercellSpacing = NSZeroSize;
            list.backgroundColor = NSColor.clearColor;
            list.accessibilityLabel = @"Matching chats";
            NSTableColumn *column = [[NSTableColumn alloc] initWithIdentifier:@"chat"];
            column.resizingMask = NSTableColumnNoResizing;
            column.width = _bodyWidth + 2 * self.bodyInset;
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
        OTInspectorButton *start = [self button:@"Start chat" event:@"StartChatWith" value:p[@"id"]];
        start.extra = p[@"name"] ?: @"";
        start.image = [NSImage imageWithSystemSymbolName:@"bubble.left" accessibilityDescription:nil];
        [self identity:p[@"name"] details:@[p[@"email"] ?: @""] channel:NO actions:@[start] presence:nil userID:p[@"id"]];
    }
}

- (void)selectOption:(NSPopUpButton *)sender {
    NSString *value = sender.selectedItem.representedObject;
    _emit(value.length ? sender.identifier : @"ClearWorkLocation", 0, value ?: @"", @"");
}

- (void)options:(NSString *)label titles:(NSArray *)titles values:(NSArray *)values
         images:(NSArray<NSImage *> *)images active:(NSString *)active event:(NSString *)event {
    [self title:label];
    OTInspectorFieldSurface *frameView = [[OTInspectorFieldSurface alloc] initWithFrame:NSMakeRect(self.bodyInset,_y,_bodyWidth,30)];
    NSPopUpButton *menu = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(4,0,MAX(1,_bodyWidth-8),30) pullsDown:NO];
    menu.bordered = NO;
    menu.font = [NSFont systemFontOfSize:13 weight:NSFontWeightRegular];
    [menu setAccessibilityLabel:label];
    [menu addItemsWithTitles:titles];
    for (NSUInteger i = 0; i < values.count; i++) {
        NSMenuItem *item = [menu itemAtIndex:i];
        item.representedObject = values[i];
        if (i < images.count && images[i]) item.image = images[i];
    }
    NSUInteger index = [values indexOfObject:active ?: @""];
    [menu selectItemAtIndex:index == NSNotFound ? -1 : (NSInteger)index];
    menu.identifier = event;
    menu.target = self;
    menu.action = @selector(selectOption:);
    [frameView addSubview:menu];
    [_body addSubview:frameView];
    _y += 42;
}

- (void)statusPill:(NSString *)note {
    if (![note isKindOfClass:NSString.class] || !note.length) return;
    NSString *lowNote = note.lowercaseString;
    BOOL oof = [lowNote containsString:@"out of office"] || [lowNote containsString:@"ooo"] || [lowNote containsString:@"pto"];
    NSBox *pill = [NSBox new];
    pill.boxType = NSBoxCustom;
    pill.borderWidth = 0;
    pill.cornerRadius = 10;
    pill.contentViewMargins = NSZeroSize;
    pill.fillColor = oof ? OTColor(0xF1E8F5,0x2B2133) : OTColor(0xEAEFF8,0x212738);
    NSImageView *icon = [NSImageView new];
    icon.image = [[NSImage imageWithSystemSymbolName:oof ? @"moon.zzz.fill" : @"quote.bubble.fill" accessibilityDescription:nil]
        imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:11 weight:NSFontWeightMedium]];
    icon.contentTintColor = oof ? OTColor(0x8A3B99,0xD39CE0) : OTAccent();
    [pill.contentView addSubview:icon];
    NSTextField *noteLabel = [NSTextField wrappingLabelWithString:note];
    noteLabel.font = [NSFont systemFontOfSize:12];
    noteLabel.textColor = OTSecondary();
    noteLabel.selectable = YES;
    CGFloat textW = MAX(1,_bodyWidth-36);
    CGFloat textH = ceil([noteLabel.cell cellSizeForBounds:NSMakeRect(0,0,textW,CGFLOAT_MAX)].height);
    CGFloat pillH = MAX(28,textH+12);
    noteLabel.frame = NSMakeRect(28,6,textW,textH);
    icon.frame = NSMakeRect(8,floor((pillH-14)/2),14,14);
    [pill.contentView addSubview:noteLabel];
    pill.frame = NSMakeRect(self.bodyInset,_y,_bodyWidth,pillH);
    [_body addSubview:pill];
    _y += NSHeight(pill.frame)+12;
}

- (void)cardWithIcon:(NSString *)symbol heading:(NSString *)heading subtitle:(NSString *)subtitle actions:(NSArray<OTInspectorButton *> *)actions {
    OTInspectorCard *card = [OTInspectorCard new];
    CGFloat pad = 12;
    CGFloat textX = symbol.length ? pad+22 : pad;
    CGFloat textW = MAX(1,_bodyWidth-textX-pad);
    CGFloat cy = 10;
    if (symbol.length) {
        NSImageView *icon = [[NSImageView alloc] initWithFrame:NSMakeRect(pad,cy+1,15,15)];
        icon.image = [[NSImage imageWithSystemSymbolName:symbol accessibilityDescription:nil]
            imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:12.5 weight:NSFontWeightMedium]];
        icon.contentTintColor = OTAccent();
        [card addSubview:icon];
    }
    NSTextField *title = [NSTextField wrappingLabelWithString:heading.length ? heading : @""];
    title.font = [NSFont systemFontOfSize:13 weight:NSFontWeightSemibold];
    title.textColor = NSColor.labelColor;
    title.selectable = YES;
    CGFloat th = heading.length ? ceil([title.cell cellSizeForBounds:NSMakeRect(0,0,textW,CGFLOAT_MAX)].height) : 0;
    if (heading.length) {
        title.frame = NSMakeRect(textX,cy,textW,th+1);
        [card addSubview:title];
        cy += th + 4;
    }
    if (subtitle.length) {
        NSTextField *sub = [NSTextField wrappingLabelWithString:subtitle];
        sub.font = [NSFont systemFontOfSize:12];
        sub.textColor = OTSecondary();
        sub.selectable = YES;
        CGFloat sh = ceil([sub.cell cellSizeForBounds:NSMakeRect(0,0,textW,CGFLOAT_MAX)].height);
        sub.frame = NSMakeRect(textX,cy,textW,sh+1);
        [card addSubview:sub];
        cy += sh + 6;
    } else if (heading.length) {
        cy += 4;
    }
    if (actions.count) {
        CGFloat ax = textX;
        for (OTInspectorButton *b in actions) {
            CGFloat bw = MIN(textW,MAX(62,ceil(b.intrinsicContentSize.width)+12));
            if (ax + bw > textX + textW && ax > textX) {
                ax = textX;
                cy += 34;
            }
            b.frame = NSMakeRect(ax,cy,bw,28);
            [card addSubview:b];
            ax += bw + 6;
        }
        cy += 34;
    }
    card.frame = NSMakeRect(self.bodyInset,_y,_bodyWidth,cy+4);
    [_body addSubview:card];
    _y += NSHeight(card.frame)+10;
}

- (void)status {
    [self identity:_state[@"account_label"] details:@[_state[@"status_detail"] ?: @""] channel:NO actions:nil presence:_state[@"own_availability"] userID:_state[@"own_avatar_id"]];
    [self statusPill:_state[@"own_status_note"]];
    OTInspectorButton *sync = [self button:[_state[@"reconnect"] boolValue] ? @"Reconnect" : @"Sync" event:@"RefreshSession"];
    sync.enabled = ![_state[@"recovering"] boolValue] || [_state[@"reconnect"] boolValue];
    if ([_state[@"signed_out"] boolValue]) {
        [self buttons:@[[self button:@"Sign in" event:@"SignIn"], sync]];
    } else [self actionRow:sync symbol:@"arrow.clockwise"];
    [self separator];
    NSArray *availValues = @[@"Available", @"Busy", @"DoNotDisturb", @"Away", @"Offline"];
    NSMutableArray<NSImage *> *availIcons = [NSMutableArray array];
    for (NSString *v in availValues) [availIcons addObject:OTAvailabilityMenuImage(v)];
    [self options:@"Availability" titles:@[@"Available", @"Busy", @"Do not disturb", @"Away", @"Offline"]
           values:availValues images:availIcons
           active:_state[@"own_availability"] event:@"SetOwnAvailability"];
    [self field:@"Set a status message" key:@"status_note_field" event:@"StatusNoteChange"
         submit:@"SaveOwnStatusNote" title:@"Save"];
    NSImageSymbolConfiguration *locCfg = [NSImageSymbolConfiguration configurationWithPointSize:11.5 weight:NSFontWeightMedium];
    NSArray<NSImage *> *locIcons = @[
        [[NSImage imageWithSystemSymbolName:@"circle.slash" accessibilityDescription:nil] imageWithSymbolConfiguration:locCfg],
        [[NSImage imageWithSystemSymbolName:@"building.2" accessibilityDescription:nil] imageWithSymbolConfiguration:locCfg],
        [[NSImage imageWithSystemSymbolName:@"house" accessibilityDescription:nil] imageWithSymbolConfiguration:locCfg],
        [[NSImage imageWithSystemSymbolName:@"moon.zzz" accessibilityDescription:nil] imageWithSymbolConfiguration:locCfg]
    ];
    [self options:@"Work location" titles:@[@"No location", @"Office", @"Remote", @"Time off"]
           values:@[@"", @"Office", @"Remote", @"TimeOff"] images:locIcons
           active:_state[@"work_location"] event:@"SetWorkLocation"];
    [self separator];
    [self actionRow:[self button:@"Meetings" event:@"ToggleMeetingsPanel"] symbol:@"calendar" disclosure:YES];
    [self actionRow:[self button:@"Saved Messages" event:@"ToggleSavedPanel"] symbol:@"bookmark" disclosure:YES];
    BOOL dark = [_state[@"dark_mode"] boolValue];
    [self actionRow:[self button:dark ? @"Use light theme" : @"Use dark theme" event:@"ToggleTheme"] symbol:dark ? @"sun.max" : @"moon"];
    if (![_state[@"signed_out"] boolValue]) {
        [self separator];
        [self actionRow:[self danger:@"Sign out" event:@"SignOut" value:@"" prompt:@"Sign out of Teams?"] symbol:@"rectangle.portrait.and.arrow.right"];
    }
}

- (void)people {
    [self actionRow:[self button:@"Find people" event:@"OpenNewChat"] symbol:@"magnifyingglass" disclosure:YES];
    [self separator];
    [self field:@"Guest email" key:@"invite_email_field" event:@"InviteEmailChange" submit:@"InviteGuest" title:@"Invite"];
    NSDictionary *invite = _state[@"last_invitation"];
    if ([invite[@"email"] length]) {
        [self detail:[@"Invited " stringByAppendingString:invite[@"email"]]];
        [self links:invite[@"redeem_url"] title:@"Open invitation"];
    }
    NSDictionary<NSString *, NSString *> *presenceMap = [self presenceByName];
    NSDictionary<NSString *, NSString *> *avatarMap = [self avatarByName];
    NSDictionary *profile = _state[@"selected_profile"];
    if ([profile[@"display_name"] length] || [profile[@"email"] length]) {
        [self separator];
        NSString *profileID = [profile[@"id"] length] ? profile[@"id"] : avatarMap[profile[@"display_name"]];
        [self identity:profile[@"display_name"] details:@[profile[@"email"] ?: @""] channel:NO actions:nil presence:presenceMap[profile[@"display_name"]] userID:profileID];
        [self detail:OTJoined(@[profile[@"job_title"] ?: @"", profile[@"department"] ?: @"",
                                profile[@"company"] ?: @"", profile[@"office"] ?: @""])];
        for (NSString *phone in profile[@"phones"]) [self detail:phone];
    }
    [self separator];
    NSArray *contacts = _state[@"contacts_list"];
    [self title:contacts.count ? [NSString stringWithFormat:@"Contacts (%lu)",(unsigned long)contacts.count] : @"Contacts"];
    if (!contacts.count && ![_state[@"loading"] boolValue]) [self detail:@"No contacts loaded."];
    for (NSDictionary *c in contacts) {
        OTInspectorButton *info = [self button:@"View profile" event:@"ViewPersonProfile" value:c[@"id"]];
        info.image = [NSImage imageWithSystemSymbolName:@"info.circle" accessibilityDescription:nil];
        OTInspectorButton *chat = [self button:@"Message" event:@"LookupPerson" value:[c[@"email"] length] ? c[@"email"] : c[@"display_name"]];
        chat.image = [NSImage imageWithSystemSymbolName:@"bubble.left" accessibilityDescription:nil];
        NSString *contactID = [c[@"id"] length] ? c[@"id"] : avatarMap[c[@"display_name"]];
        [self identity:c[@"display_name"] details:@[c[@"email"] ?: @"", c[@"job_title"] ?: @""]
               channel:NO actions:@[info,chat] presence:presenceMap[c[@"display_name"]] userID:contactID];
    }
}

- (void)meetings {
    [self field:@"Meeting subject" key:@"meeting_subject_field" event:@"MeetingSubjectChange"
         submit:@"CreateMeeting" title:@"Create 30 min"];
    NSDictionary *last = _state[@"last_meeting"];
    if ([last[@"subject"] length] || [last[@"join_web_url"] length]) {
        NSMutableArray<OTInspectorButton *> *actions = [NSMutableArray array];
        if ([last[@"join_web_url"] length]) {
            OTInspectorButton *join = [self button:@"Join" event:@"OpenMsgUrl" value:last[@"join_web_url"]];
            join.primaryAction = YES;
            [actions addObject:join];
            [actions addObject:[self button:@"Copy link" event:@"CopyText" value:last[@"join_web_url"]]];
        }
        [self cardWithIcon:@"video.fill" heading:last[@"subject"] ?: @"Meeting created" subtitle:@"Ready to join" actions:actions];
    }
    [self separator];
    NSArray *events = _state[@"calendar_events"];
    [self title:events.count ? [NSString stringWithFormat:@"Upcoming meetings (%lu)",(unsigned long)events.count] : @"Upcoming meetings"];
    if (!events.count && ![_state[@"loading"] boolValue]) [self detail:@"No upcoming events."];
    for (NSDictionary *ev in events) {
        NSDictionary *start = ev[@"start"];
        NSMutableArray<OTInspectorButton *> *actions = [NSMutableArray array];
        if ([ev[@"join_url"] length]) {
            OTInspectorButton *join = [self button:@"Join" event:@"OpenMsgUrl" value:ev[@"join_url"]];
            join.primaryAction = YES;
            [actions addObject:join];
            [actions addObject:[self button:@"Copy link" event:@"CopyText" value:ev[@"join_url"]]];
        }
        [self cardWithIcon:@"calendar" heading:ev[@"subject"] subtitle:OTFormatMeetingStart(start) actions:actions];
    }
}

- (void)tabs {
    [self field:@"Teams app ID" key:@"tab_app_field" event:@"TabAppChange" submit:@"AddChatTab" title:@"Add tab"];
    NSArray *chatTabs = _state[@"chat_tabs"];
    if (!chatTabs.count && ![_state[@"loading"] boolValue]) [self detail:@"No chat tabs."];
    for (NSDictionary *tab in chatTabs) {
        NSMutableArray<OTInspectorButton *> *actions = [NSMutableArray array];
        if ([tab[@"web_url"] length]) [actions addObject:[self button:@"Open" event:@"OpenMsgUrl" value:tab[@"web_url"]]];
        NSString *prompt = [NSString stringWithFormat:@"Remove the tab “%@”?", tab[@"display_name"]];
        [actions addObject:[self danger:@"Remove" event:@"DeleteChatTab" value:tab[@"id"] prompt:prompt]];
        [self cardWithIcon:@"rectangle.stack" heading:tab[@"display_name"] subtitle:tab[@"app_name"] actions:actions];
    }
}

- (void)forward {
    NSString *qSender = _state[@"forward_msg_sender"];
    NSString *qSubject = OTStripMarkdownSummary(_state[@"forward_msg_subject"]);
    NSString *qExcerpt = OTStripMarkdownSummary(_state[@"forward_msg_excerpt"]);
    NSString *imgURL = _state[@"forward_msg_image_url"];
    NSUInteger imgCount = [_state[@"forward_msg_image_count"] unsignedIntegerValue];
    BOOL hasThumb = [imgURL isKindOfClass:NSString.class] && imgURL.length > 0;
    if (([qSender isKindOfClass:NSString.class] && qSender.length) || qSubject.length || qExcerpt.length || hasThumb) {
        OTInspectorQuoteCard *card = [OTInspectorQuoteCard new];
        CGFloat padX = 16;
        CGFloat padR = 12;
        CGFloat textW = MAX(1, _bodyWidth - padX - padR - (hasThumb ? 80 : 0));
        CGFloat cy = 9;
        NSImageView *icon = [[NSImageView alloc] initWithFrame:NSMakeRect(padX,cy+2,13,13)];
        icon.image = [[NSImage imageWithSystemSymbolName:@"quote.bubble.fill" accessibilityDescription:nil]
            imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:11 weight:NSFontWeightMedium]];
        icon.contentTintColor = OTAccent();
        [card addSubview:icon];
        NSString *senderText = [qSender length] ? qSender : @"Message";
        NSTextField *sender = [NSTextField labelWithString:senderText];
        sender.font = [NSFont systemFontOfSize:12.5 weight:NSFontWeightSemibold];
        sender.textColor = OTAccent();
        sender.lineBreakMode = NSLineBreakByTruncatingTail;
        sender.selectable = YES;
        sender.frame = NSMakeRect(padX+18,cy,MAX(1,textW-18),16);
        [card addSubview:sender];
        cy += 19;
        if (qSubject.length) {
            NSTextField *subject = [NSTextField wrappingLabelWithString:qSubject];
            subject.font = [NSFont systemFontOfSize:13 weight:NSFontWeightBold];
            subject.textColor = NSColor.labelColor;
            subject.selectable = YES;
            CGFloat sh = ceil([subject.cell cellSizeForBounds:NSMakeRect(0,0,textW,CGFLOAT_MAX)].height);
            subject.frame = NSMakeRect(padX,cy,textW,sh+1);
            [card addSubview:subject];
            cy += sh + 3;
        }
        if (qExcerpt.length) {
            NSTextField *excerpt = [NSTextField wrappingLabelWithString:qExcerpt];
            excerpt.font = [NSFont systemFontOfSize:12.5];
            excerpt.textColor = qSubject.length ? OTSecondary() : NSColor.labelColor;
            excerpt.selectable = YES;
            CGFloat eh = ceil([excerpt.cell cellSizeForBounds:NSMakeRect(0,0,textW,CGFLOAT_MAX)].height);
            excerpt.frame = NSMakeRect(padX,cy,textW,eh+1);
            [card addSubview:excerpt];
            cy += eh + 2;
        }
        CGFloat cardH = hasThumb ? MAX(64, cy + 8) : (cy + 8);
        if (hasThumb) {
            [OTMediaStore.shared loadURL:imgURL graphURL:OTSharePointGraphImageURL(qExcerpt, imgURL) forceRetry:NO];
            OTForwardThumbView *thumbView = [[OTForwardThumbView alloc] initWithFrame:NSMakeRect(_bodyWidth - 82, round((cardH - 42) / 2), 70, 42)];
            thumbView.thumbImage = [OTMediaStore.shared cachedImageForURL:imgURL];
            thumbView.extraCount = imgCount > 1 ? imgCount - 1 : 0;
            thumbView.accessibilityLabel = imgCount > 1
                ? [NSString stringWithFormat:@"%lu attached images", (unsigned long)imgCount]
                : @"Attached image";
            [card addSubview:thumbView];
        }
        card.frame = NSMakeRect(self.bodyInset, _y, _bodyWidth, cardH);
        [_body addSubview:card];
        _y += NSHeight(card.frame) + 12;
    }
    [self field:@"Optional note" key:@"forward_note" event:@"ForwardNoteChange" submit:nil title:nil];
    if (!_forwardFilterField) {
        OTCleanSearchField *sf = [[OTCleanSearchField alloc] initWithFrame:NSZeroRect];
        sf.cornerRadius = 8;
        sf.surfaceFill = OTColor(0xFFFFFF, 0x1A2030);
        OTStyleSearchPlaceholder(sf, @"Filter conversations");
        sf.accessibilityLabel = @"Filter conversations";
        sf.delegate = self;
        _forwardFilterField = sf;
        [_body addSubview:_forwardFilterField];
    }
    _forwardFilterField.frame = NSMakeRect(self.bodyInset, _y, _bodyWidth, 30);
    _y += 42;
    [self title:@"Send to"];
    NSString *filter = [_forwardFilter stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSMutableArray<NSDictionary *> *targets = [NSMutableArray array];
    for (NSDictionary *room in _state[@"rooms"]) {
        if ([room[@"index"] isEqual:_state[@"selected_room"]]) continue;
        if (filter.length && ![room[@"title"] localizedCaseInsensitiveContainsString:filter] &&
            ![room[@"topic"] localizedCaseInsensitiveContainsString:filter]) continue;
        [targets addObject:room];
    }
    if ([_state[@"rooms"] count] < 2) [self detail:@"No other conversations available."];
    else if (!targets.count) [self detail:@"No matching conversations."];
    NSDictionary<NSString *, NSString *> *presenceMap = [self presenceByName];
    for (NSDictionary *room in targets) {
        OTInspectorButton *send = [self button:@"Forward" event:@"ConfirmForward"];
        send.number = [room[@"id"] unsignedLongLongValue];
        send.image = [NSImage imageWithSystemSymbolName:@"paperplane.fill" accessibilityDescription:nil];
        [self identity:room[@"title"] details:@[[room[@"channel"] boolValue] ? @"Channel" : @"Chat"]
               channel:[room[@"channel"] boolValue] actions:@[send] presence:presenceMap[room[@"title"]]];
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
    NSArray *drafts = _state[@"scheduled_drafts"];
    if (hasRoom) [self separator];
    [self title:drafts.count ? [NSString stringWithFormat:@"Scheduled (%lu)",(unsigned long)drafts.count] : @"Scheduled"];
    if (!drafts.count && ![_state[@"loading"] boolValue]) [self detail:@"No scheduled messages."];
    for (NSDictionary *draft in drafts) {
        NSDate *date = [NSDate dateWithTimeIntervalSince1970:[draft[@"send_at_ms"] doubleValue] / 1000.0];
        NSString *when = [NSDateFormatter localizedStringFromDate:date dateStyle:NSDateFormatterMediumStyle
                                                        timeStyle:NSDateFormatterShortStyle];
        NSString *draftRoom = [draft[@"room_title"] length] ? draft[@"room_title"] : (draft[@"chat_id"] ?: @"");
        OTInspectorButton *del = [self danger:@"Delete" event:@"DeleteScheduledDraft" value:draft[@"id"]
                                       prompt:@"Delete this scheduled message?"];
        [self cardWithIcon:@"clock" heading:draft[@"content"] subtitle:OTJoined(@[draftRoom, when]) actions:@[del]];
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
        if (OTPublicMediaURL(url)) {
            CGFloat gw = [gif[@"width"] doubleValue], gh = [gif[@"height"] doubleValue];
            CGFloat h = (gw > 0 && gh > 0) ? MAX(90, MIN(180, round(_bodyWidth * gh / gw))) : 140;
            NSImageView *thumb = [[NSImageView alloc] initWithFrame:NSMakeRect(self.bodyInset, _y, _bodyWidth, h)];
            thumb.imageScaling = NSImageScaleProportionallyUpOrDown;
            thumb.animates = OTMotionEnabled();
            thumb.wantsLayer = YES;
            thumb.layer.cornerRadius = 8;
            thumb.layer.masksToBounds = YES;
            thumb.accessibilityLabel = [gif[@"title"] length] ? gif[@"title"] : @"GIF";
            OTLoadPublicImage(url, thumb);
            [_body addSubview:thumb];
            _y += h + 6;
        }
        if (OTFileLink(url)) [actions addObject:[self button:@"Preview" event:@"OpenMsgUrl" value:url]];
        OTInspectorButton *send = [self button:@"Send" event:@"SendGif"];
        send.number = index++;
        [actions addObject:send];
        [self buttons:actions];
    }
}

- (void)performLocalImageAction:(NSButton *)sender {
    if (sender.tag == 0) {
        if (!_previewImage) return;
        NSPasteboard *pb = NSPasteboard.generalPasteboard;
        [pb clearContents];
        [pb writeObjects:@[_previewImage]];
        return;
    }
    if (!_previewImageData.length) return;
    NSSavePanel *panel = [NSSavePanel savePanel];
    panel.nameFieldStringValue = [_state[@"preview_file_name"] length] ? _state[@"preview_file_name"] : @"image.png";
    NSData *data = _previewImageData;
    [panel beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse result) {
        if (result == NSModalResponseOK && panel.URL)
            [data writeToURL:panel.URL options:NSDataWritingAtomic error:nil];
    }];
}

- (void)file {
    _previewImage = nil;
    _previewImageData = nil;
    [self title:_state[@"preview_file_name"]];
    NSString *mime = _state[@"preview_file_mime"];
    NSString *url = _state[@"preview_file_url"];
    BOOL loading = [_state[@"loading"] boolValue];
    if (loading) {
        if (OTFileLink(url)) [self links:url title:@"Open"];
        return;
    }
    if ([_state[@"preview_file_error"] length]) {
        if (OTFileLink(url)) [self links:url title:@"Open"];
        [self detail:_state[@"preview_file_error"]];
        return;
    }
    long long byteCount = [_state[@"preview_file_bytes"] longLongValue];
    NSString *bytes = [NSByteCountFormatter stringFromByteCount:byteCount countStyle:NSByteCountFormatterCountStyleFile];
    if ([mime isEqual:@"text/plain"]) {
        NSString *text = _state[@"preview_file_text"] ?: @"";
        [self detail:OTJoined(@[mime, [bytes stringByAppendingString:@" · UTF-8"]])];
        NSMutableArray<OTInspectorButton *> *actions = [NSMutableArray array];
        if (OTFileLink(url)) {
            [actions addObject:[self button:@"Open" event:@"OpenMsgUrl" value:url]];
            [actions addObject:[self button:@"Copy link" event:@"CopyText" value:url]];
        }
        [actions addObject:[self button:@"Copy text" event:@"CopyText" value:text]];
        [self buttons:actions];
        NSRange range = [text rangeOfComposedCharacterSequencesForRange:NSMakeRange(0, MIN(1600, text.length))];
        NSString *snippet = [text substringWithRange:range];
        NSTextField *code = [NSTextField wrappingLabelWithString:snippet];
        code.font = [NSFont monospacedSystemFontOfSize:11.5 weight:NSFontWeightRegular];
        code.textColor = NSColor.labelColor;
        code.selectable = YES;
        CGFloat cw = MAX(1,_bodyWidth-20);
        CGFloat ch = ceil([code.cell cellSizeForBounds:NSMakeRect(0,0,cw,CGFLOAT_MAX)].height);
        OTInspectorCodeBox *box = [[OTInspectorCodeBox alloc] initWithFrame:NSMakeRect(self.bodyInset,_y,_bodyWidth,ch+20)];
        code.frame = NSMakeRect(10,10,cw,ch+2);
        [box addSubview:code];
        [_body addSubview:box];
        _y += NSHeight(box.frame)+10;
        if (NSMaxRange(range) < text.length) [self detail:@"Preview shortened. Copy text includes the entire file."];
    } else if ([mime hasPrefix:@"image/"]) {
        if (OTFileLink(url)) [self links:url title:@"Open"];
        NSString *b64 = _state[@"preview_file_image_b64"];
        NSData *data = b64.length ? [[NSData alloc] initWithBase64EncodedString:b64 options:0] : nil;
        NSImage *image = data.length ? [[NSImage alloc] initWithData:data] : nil;
        if (image && image.isValid && image.size.width > 0 && image.size.height > 0) {
            _previewImage = image;
            _previewImageData = data;
            [self detail:[NSString stringWithFormat:@"%ld × %ld  ·  %@  ·  %@",
                (long)llround(image.size.width), (long)llround(image.size.height), mime, bytes]];
            CGFloat scale = MIN(1.0, MIN(_bodyWidth / image.size.width, 340.0 / image.size.height));
            CGFloat w = MAX(1, round(image.size.width * scale));
            CGFloat h = MAX(1, round(image.size.height * scale));
            NSImageView *view = [[NSImageView alloc] initWithFrame:NSMakeRect(self.bodyInset, _y, w, h)];
            view.image = image;
            view.imageScaling = NSImageScaleProportionallyUpOrDown;
            view.wantsLayer = YES;
            view.layer.cornerRadius = 8;
            view.layer.masksToBounds = YES;
            view.accessibilityLabel = [_state[@"preview_file_name"] length] ? _state[@"preview_file_name"] : @"Image preview";
            [_body addSubview:view];
            _y += h + 10;
            OTInspectorButton *copyButton = [self button:@"Copy image" event:@""];
            copyButton.target = self;
            copyButton.action = @selector(performLocalImageAction:);
            copyButton.tag = 0;
            OTInspectorButton *saveButton = [self button:@"Save as…" event:@""];
            saveButton.target = self;
            saveButton.action = @selector(performLocalImageAction:);
            saveButton.tag = 1;
            [self buttons:@[copyButton, saveButton]];
        } else {
            [self detail:mime];
            [self detail:[bytes stringByAppendingString:@" · Signature verified"]];
        }
    } else {
        if (OTFileLink(url)) [self links:url title:@"Open"];
        [self detail:mime];
        [self detail:@"Preview supports text and image files."];
    }
}

- (void)reference:(NSString *)name url:(NSString *)url message:(NSNumber *)mid {
    BOOL file = name != nil;
    NSString *title = name.length ? name : url;
    OTInspectorButton *open = [self button:title event:file ? @"OpenFilePreview" : @"OpenMsgUrl" value:name ?: url];
    if (file) open.extra = url;
    open.accessibilityLabel = file ? @"Preview" : @"Open link";
    open.accessibilityValue = title;
    open.toolTip = OTJoined(@[open.accessibilityLabel,title]);
    open.cell.lineBreakMode = NSLineBreakByTruncatingMiddle;
    OTInspectorButton *jump = [self button:@"Go to message" event:@"RevealMessage"];
    jump.number = mid.unsignedLongLongValue;
    jump.image = [[NSImage imageWithSystemSymbolName:@"chevron.right" accessibilityDescription:nil]
        imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:11.5 weight:NSFontWeightSemibold]];
    NSMutableArray *actions = [NSMutableArray array];
    if (!file) {
        OTInspectorButton *copy = [self button:@"Copy link" event:@"CopyText" value:url];
        copy.image = [NSImage imageWithSystemSymbolName:@"doc.on.doc" accessibilityDescription:nil];
        [actions addObject:copy];
    }
    [actions addObject:jump];
    NSString *symbol = @"link";
    if (file) {
        NSString *ext = name.pathExtension.lowercaseString;
        NSString *kindLabel = @"Document";
        if ([@[@"png",@"jpg",@"jpeg",@"gif",@"webp",@"heic"] containsObject:ext]) {
            symbol = @"photo";
            kindLabel = @"Image";
        } else if ([ext isEqual:@"pdf"]) {
            symbol = @"doc.text.fill";
            kindLabel = @"PDF";
        } else if ([@[@"zip",@"tar",@"gz",@"tgz"] containsObject:ext]) {
            symbol = @"doc.zipper";
            kindLabel = @"Archive";
        } else {
            symbol = @"doc.text.fill";
        }
        NSData *cached = [OTMediaStore.shared cachedDataForURL:url];
        NSString *meta = cached.length
            ? [NSString stringWithFormat:@"%@ · %@", kindLabel, [NSByteCountFormatter stringFromByteCount:(long long)cached.length countStyle:NSByteCountFormatterCountStyleFile]]
            : kindLabel;
        [self actionRow:open symbol:symbol];
        NSMutableParagraphStyle *p1 = [NSMutableParagraphStyle new];
        p1.lineBreakMode = NSLineBreakByTruncatingMiddle;
        p1.paragraphSpacing = 1;
        NSMutableParagraphStyle *p2 = [NSMutableParagraphStyle new];
        p2.lineBreakMode = NSLineBreakByTruncatingTail;
        NSMutableAttributedString *attr = [[NSMutableAttributedString alloc] initWithString:title attributes:@{
            NSFontAttributeName:[NSFont systemFontOfSize:13 weight:NSFontWeightRegular],
            NSForegroundColorAttributeName:NSColor.labelColor,
            NSParagraphStyleAttributeName:p1
        }];
        [attr appendAttributedString:[[NSAttributedString alloc] initWithString:[@"\n" stringByAppendingString:meta] attributes:@{
            NSFontAttributeName:[NSFont systemFontOfSize:11.5 weight:NSFontWeightRegular],
            NSForegroundColorAttributeName:OTSecondary(),
            NSParagraphStyleAttributeName:p2
        }]];
        open.attributedTitle = attr;
        [open setFrameSize:NSMakeSize(MAX(1,_bodyWidth-32*actions.count),42)];
        [self placeActions:actions at:NSMinY(open.frame)+5 context:title];
        _y += 8;
        return;
    }
    [self actionRow:open symbol:symbol];
    [open setFrameSize:NSMakeSize(MAX(1,_bodyWidth-32*actions.count),34)];
    [self placeActions:actions at:NSMinY(open.frame)+1 context:title];
}

- (void)toggleShowAllMedia:(id)sender {
    _showAllMedia = !_showAllMedia;
    [self renderBody];
}

- (void)info {
    BOOL channel = [_state[@"room_channel"] boolValue];
    NSArray *members = _state[@"room_members"];
    BOOL isDirect = !channel && members.count <= 2;
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    NSString *topic = _state[@"room_topic"];
    if ([topic isKindOfClass:NSString.class] && topic.length) [parts addObject:topic];
    if ([_state[@"room_pinned"] boolValue]) [parts addObject:@"Pinned"];
    if ([_state[@"room_muted"] boolValue]) [parts addObject:@"Muted"];
    NSMutableArray<NSString *> *details = [NSMutableArray array];
    if (parts.count) [details addObject:[parts componentsJoinedByString:@"  ·  "]];
    [self identity:_state[@"room_title"] details:details channel:channel actions:nil
          presence:isDirect ? _state[@"room_presence"] : nil
          userID:isDirect ? _state[@"room_avatar_id"] : nil];
    NSString *note = _state[@"room_status_note"];
    if (isDirect && [note isKindOfClass:NSString.class] && note.length) [self statusPill:note];
    [self actionRow:[self button:@"Find in chat" event:@"Find"] symbol:@"magnifyingglass"];
    [self separator];
    [self actionRow:[self button:@"Manage" event:@"ToggleManagePanel"] symbol:@"slider.horizontal.3" disclosure:YES];
    if (!channel) {
        [self actionRow:[self button:@"Chat tabs" event:@"ToggleTabsPanel"] symbol:@"rectangle.split.3x1" disclosure:YES];
        [self actionRow:[self button:@"Scheduled" event:@"ToggleSchedulePanel"] symbol:@"clock" disclosure:YES];
    }
    if (members.count) {
        NSDictionary<NSString *, NSString *> *presenceMap = [self presenceByName];
        NSDictionary<NSString *, NSString *> *avatarMap = [self avatarByName];
        NSArray *memberAvatars = _state[@"room_member_avatars"];
        [self separator];
        [self title:[NSString stringWithFormat:@"Members (%lu)", (unsigned long)members.count]];
        NSUInteger shown = MIN(members.count, 20u);
        for (NSUInteger i = 0; i < shown; i++) {
            NSString *member = members[i];
            if (![member isKindOfClass:NSString.class] || !member.length) continue;
            OTAvatar *face = [[OTAvatar alloc] initWithFrame:NSMakeRect(self.bodyInset, _y + 2, 24, 24)];
            NSString *uid = (i < memberAvatars.count && [memberAvatars[i] isKindOfClass:NSString.class] && [memberAvatars[i] length])
                ? memberAvatars[i] : avatarMap[member];
            [face configure:member initials:nil channel:NO userID:uid];
            [_body addSubview:face];
            NSString *avail = presenceMap[member];
            if (OTPresenceKnown(avail)) {
                OTPresenceBadge *badge = [[OTPresenceBadge alloc] initWithFrame:NSMakeRect(self.bodyInset+18,_y+18,10,10)];
                badge.availability = avail;
                badge.ringColor = OTSidebarColor();
                badge.accessibilityLabel = OTPresenceDisplayName(avail);
                [_body addSubview:badge];
            }
            NSTextField *name = [NSTextField labelWithString:member];
            name.font = [NSFont systemFontOfSize:13];
            name.textColor = NSColor.labelColor;
            name.lineBreakMode = NSLineBreakByTruncatingTail;
            name.frame = NSMakeRect(self.bodyInset + 32, _y + 5, MAX(1, _bodyWidth - 32), 18);
            [_body addSubview:name];
            _y += 28;
        }
        if (members.count > shown)
            [self detail:[NSString stringWithFormat:@"+%lu more", (unsigned long)(members.count - shown)]];
    }
    NSMutableArray<NSDictionary *> *mediaItems = [NSMutableArray array];
    for (NSDictionary *message in [_state[@"messages"] reverseObjectEnumerator]) {
        if ([message[@"deleted"] boolValue]) continue;
        for (NSString *imgURL in OTMessageInlineImages(message)) {
            [mediaItems addObject:@{@"url": imgURL, @"id": message[@"id"]}];
        }
    }
    if (mediaItems.count) {
        [self separator];
        [self title:[NSString stringWithFormat:@"Media (%lu)", (unsigned long)mediaItems.count]];
        NSUInteger shownMedia = _showAllMedia ? mediaItems.count : MIN(mediaItems.count, 9u);
        CGFloat gutter = 6;
        CGFloat cell = MAX(48, floor((_bodyWidth - gutter * 2) / 3));
        CGFloat startY = _y;
        for (NSUInteger i = 0; i < shownMedia; i++) {
            NSDictionary *item = mediaItems[i];
            NSString *url = item[@"url"];
            [OTMediaStore.shared loadURL:url graphURL:nil forceRetry:NO];
            NSImage *thumb = [OTMediaStore.shared cachedImageForURL:url];
            NSUInteger col = i % 3;
            NSUInteger row = i / 3;
            NSRect frame = NSMakeRect(self.bodyInset + col * (cell + gutter), startY + row * (cell + gutter), cell, cell);
            OTMediaGridTile *tile = [[OTMediaGridTile alloc] initWithFrame:frame];
            tile.event = @"RevealMessage";
            tile.value = @"";
            tile.extra = @"";
            tile.number = [item[@"id"] unsignedLongLongValue];
            tile.title = @"";
            tile.bordered = NO;
            tile.hoverPill = NO;
            tile.target = self;
            tile.action = @selector(performButton:);
            tile.thumbImage = thumb;
            tile.failed = !thumb && [OTMediaStore.shared didFailURL:url];
            tile.accessibilityLabel = @"Go to media message";
            tile.toolTip = @"Go to message";
            [_body addSubview:tile];
        }
        NSUInteger rowCount = (shownMedia + 2) / 3;
        _y = startY + rowCount * cell + (rowCount > 1 ? (rowCount - 1) * gutter : 0) + 10;
        if (mediaItems.count > 9u) {
            NSString *toggleTitle = _showAllMedia
                ? @"Show less"
                : [NSString stringWithFormat:@"Show all (%lu)", (unsigned long)mediaItems.count];
            OTInspectorButton *toggle = [self button:toggleTitle event:@""];
            toggle.target = self;
            toggle.action = @selector(toggleShowAllMedia:);
            [self buttons:@[toggle]];
        }
    }
    for (NSString *section in @[@"Files",@"Links"]) {
        NSMutableArray<NSDictionary *> *items = [NSMutableArray array];
        for (NSDictionary *message in [_state[@"messages"] reverseObjectEnumerator]) {
            if ([message[@"deleted"] boolValue]) continue;
            if ([section isEqual:@"Files"]) {
                for (NSDictionary *file in message[@"file_attachments"]) {
                    if (![file[@"url"] length]) continue;
                    [items addObject:@{@"name":file[@"name"] ?: @"", @"url":file[@"url"], @"id":message[@"id"]}];
                }
            } else if ([message[@"url"] length] && !OTInlineMediaURL(message[@"url"])) {
                [items addObject:@{@"url":message[@"url"], @"id":message[@"id"]}];
            }
        }
        [self separator];
        [self title:items.count ? [NSString stringWithFormat:@"%@ (%lu)", section, (unsigned long)items.count] : section];
        for (NSDictionary *item in items)
            [self reference:item[@"name"] url:item[@"url"] message:item[@"id"]];
        if (!items.count) [self detail:[section isEqual:@"Files"] ? @"No files shared yet" : @"No links shared yet"];
    }
}

- (void)renderBody {
    NSString *panel = _state[@"panel"];
    NSDictionary *state = _state;
    BOOL hasRoom = [state[@"hasRoom"] boolValue];
    BOOL roomPanel = state[@"hasRoom"] != nil;
    // Keep the controls mounted between loading and results, including the live field editor.
    for (NSView *view in _body.subviews.copy)
        if (view != _field && view != _fieldButton && view != _searchHint && view != _forwardFilterField) [view removeFromSuperview];
    _y = 16;
    if (roomPanel && !(hasRoom && [panel isEqual:@"info"])) {
        NSString *roomHeading = !hasRoom ? @"Select a conversation first."
            : ([panel isEqual:@"forward"] ? [@"From " stringByAppendingString:state[@"room_title"] ?: @""] : state[@"room_title"]);
        [self title:roomHeading];
    }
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
    if ([state[@"loading"] boolValue] && ![panel isEqual:@"search"]) [self detail:@"Loading…"];
    [_body setFrameSize:NSMakeSize(_bodyWidth + 2 * self.bodyInset, _y + 16)];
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
        _fieldButton = nil;
        _searchHint = nil;
        _matches = nil;
        _previewImage = nil;
        _previewImageData = nil;
        _field.delegate = nil;
        [_field removeFromSuperview];
        _field = nil;
        _fieldKey = nil;
        _lastText = nil;
        _forwardFilterField.delegate = nil;
        [_forwardFilterField removeFromSuperview];
        _forwardFilterField = nil;
        _forwardFilter = nil;
        _showAllMedia = NO;
    }
    if (!titles[panel]) {
        if (!_state) return;
        _state = nil;
        _body.subviews = @[];
        return;
    }
    NSDictionary *keys = @{
        @"info": @[@"messages",@"room_topic",@"room_members",@"room_member_avatars",@"room_avatar_id",@"room_pinned",@"room_muted",@"room_presence",@"room_status_note",@"rooms",@"account_label",@"own_availability",@"own_avatar_id"],
        @"search": @[@"rooms", @"server_search", @"search_tab", @"search_complete", @"search_hits", @"people_hits", @"contacts_list", @"room_members", @"room_member_avatars", @"own_avatar_id", @"account_label"],
        @"status": @[@"recovering", @"reconnect", @"account_label", @"status_detail", @"signed_out", @"dark_mode", @"own_availability", @"own_status_note", @"work_location", @"own_avatar_id"],
        @"people": @[@"last_invitation", @"contacts_list", @"selected_profile", @"rooms", @"own_avatar_id", @"account_label"],
        @"meetings": @[@"last_meeting", @"calendar_events"],
        @"tabs": @[@"chat_tabs"],
        @"forward": @[@"rooms", @"selected_room", @"forward_msg_sender", @"forward_msg_subject", @"forward_msg_excerpt", @"forward_msg_image_url", @"forward_msg_image_count"],
        @"schedule": @[@"scheduled_drafts"],
        @"gif": @[@"gif_policy_label", @"gif_results"],
        @"file": @[@"preview_file_name", @"preview_file_url", @"preview_file_mime", @"preview_file_error",
                   @"preview_file_bytes", @"preview_file_text", @"preview_file_image_b64"],
        @"saved": @[@"saved_entries", @"rooms", @"contacts_list", @"room_members", @"room_member_avatars", @"own_avatar_id", @"account_label"]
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
        [self updateFieldButtonEnabled];
    }
    if (switched && (!_inSidebar || [panel isEqual:@"search"])) {
        __weak NSTextField *field = _field;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (field && !field.isHiddenOrHasHiddenAncestor) [field.window makeFirstResponder:field];
        });
    }
}

@end
