#import "OTUI.h"

typedef struct {
    unsigned light, dark, tint;
} OTIdentity;

static OTIdentity identity(NSString *name) {
    static const OTIdentity palette[] = {
        {0x5843AD,0xC2B3FF,0x8975E8}, {0x0C707A,0x79DBDF,0x22A6AB},
        {0x883D9B,0xE5AFF3,0xBE70C9}, {0xA1345E,0xFFAACA,0xE36E8E},
        {0x2A59AA,0x9BC8FF,0x609EEC}, {0x994C1D,0xFFC18E,0xED945C},
        {0x156F58,0x80E1C0,0x39B79F}
    };
    return palette[name.hash % (sizeof(palette)/sizeof(palette[0]))];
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
@property (weak) NSView *focusOwner;
@property CGFloat radius;
@property NSBezierPath *outline;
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
    NSColor *stroke = _focusOwner && self.window.firstResponder == _focusOwner ? OTAccent() : _stroke;
    if (!_fill && !stroke) return;
    NSRect rect = NSInsetRect(self.bounds,.5,.5);
    NSBezierPath *path = _outline ?: [NSBezierPath bezierPathWithRoundedRect:rect xRadius:_radius yRadius:_radius];
    if (_fill) { [_fill setFill]; [path fill]; }
    if (stroke) { [stroke setStroke]; [path stroke]; }
}
@end

static OTChatSurface *surface(OTChatSurface *parent, NSRect frame, NSColor *fill, CGFloat radius) {
    if (!parent) return nil;
    OTChatSurface *view = [parent reuse:OTChatSurface.class];
    if (!view) {
        view = [[OTChatSurface alloc] initWithFrame:frame];
        [parent addSubview:view];
    }
    view.stroke = nil;
    view.focusOwner = nil;
    view.menu = nil;
    view.outline = nil;
    if (!NSEqualRects(view.frame,frame)) view.frame = frame;
    view.needsDisplay = YES;
    view.fill = fill;
    view.radius = radius;
    return view;
}

static NSBezierPath *bubbleOutline(NSSize size, BOOL outgoing, BOOL joinsAbove, BOOL joinsBelow) {
    CGFloat right = size.width - .5, base = size.height - .5;
    NSBezierPath *path = [NSBezierPath bezierPath];
    [path moveToPoint:NSMakePoint(4,base-15)];
    [path appendBezierPathWithArcFromPoint:NSMakePoint(4,.5) toPoint:NSMakePoint(right,.5) radius:joinsAbove ? 5 : 15];
    [path appendBezierPathWithArcFromPoint:NSMakePoint(right,.5) toPoint:NSMakePoint(right,base) radius:15];
    [path appendBezierPathWithArcFromPoint:NSMakePoint(right,base) toPoint:NSMakePoint(4,base) radius:15];
    if (joinsBelow) {
        [path appendBezierPathWithArcFromPoint:NSMakePoint(4,base) toPoint:NSMakePoint(4,.5) radius:5];
    } else {
        [path lineToPoint:NSMakePoint(17,base)];
        [path curveToPoint:NSMakePoint(8,base-2.5) controlPoint1:NSMakePoint(13,base) controlPoint2:NSMakePoint(10,base-1)];
        [path curveToPoint:NSMakePoint(.5,base) controlPoint1:NSMakePoint(6,base-.5) controlPoint2:NSMakePoint(3,base)];
        [path curveToPoint:NSMakePoint(4,base-15) controlPoint1:NSMakePoint(4,base-4) controlPoint2:NSMakePoint(4,base-8)];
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

static CGFloat paragraph(OTChatSurface *parent, NSString *text, CGFloat x, CGFloat y, CGFloat width,
                         CGFloat size, NSColor *color) {
    // The height pass uses a single unattached cell with the same wrapping as the visible labels.
    static NSTextFieldCell *sizing;
    if (!sizing) sizing = [[OTParagraph wrappingLabelWithString:@""].cell copy];
    OTParagraph *field = [parent reuse:OTParagraph.class];
    if (parent && !field) {
        field = [OTParagraph wrappingLabelWithString:@""];
        field.selectable = YES;
        [parent addSubview:field];
    }
    NSTextFieldCell *cell = field ? field.cell : sizing;
    NSFont *font = [NSFont systemFontOfSize:size];
    if (field) {
        if (![field.font isEqual:font]) field.font = font;
        if (![field.stringValue isEqual:text]) field.stringValue = text ?: @"";
        if (![field.textColor isEqual:color]) field.textColor = color;
        if (field.preferredMaxLayoutWidth!=width) field.preferredMaxLayoutWidth = width;
    } else {
        cell.font = font;
        cell.stringValue = text ?: @"";
    }
    CGFloat height = ceil([cell cellSizeForBounds:NSMakeRect(0,0,width,CGFLOAT_MAX)].height);
    if (!field) cell.stringValue = @"";
    field.frame = NSMakeRect(x,y,width,height);
    return y + height;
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
- (void)mouseEntered:(NSEvent *)event { _hovered = YES; _actions.needsDisplay = YES; }
- (void)mouseExited:(NSEvent *)event { _hovered = NO; _actions.needsDisplay = YES; }
- (void)prepareForReuse {
    [super prepareForReuse];
    _hovered = NO;
}
@end

@interface OTChatButton : NSButton
@property NSString *symbol;
@end
@implementation OTChatButton
- (void)drawRect:(NSRect)dirty {
    if ([self.superview isKindOfClass:OTMessageRow.class]) {
        OTMessageRow *row = (OTMessageRow *)self.superview;
        NSWorkspace *workspace = NSWorkspace.sharedWorkspace;
        if (row.actions == self && !row.hovered && self.window.firstResponder != self &&
            !workspace.accessibilityDisplayShouldIncreaseContrast && !workspace.isVoiceOverEnabled) return;
    }
    [super drawRect:dirty];
}
- (BOOL)becomeFirstResponder { self.needsDisplay = YES; return [super becomeFirstResponder]; }
- (BOOL)resignFirstResponder { self.needsDisplay = YES; return [super resignFirstResponder]; }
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
    NSButton *_latest, *_back;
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

static CGFloat textSpan(NSString *text, CGFloat size, NSFontWeight weight) {
    return ceil([text sizeWithAttributes:@{NSFontAttributeName:[NSFont systemFontOfSize:size weight:weight]}].width);
}

static CGFloat fileWidth(NSString *name) {
    return textSpan(name,12,NSFontWeightMedium)+44;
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
        OTChatSurface *link = surface(card,NSMakeRect(x,y+6,width,30),[OTAccent() colorWithAlphaComponent:.07],7);
        CGFloat top = 4;
        if ([preview[@"title"] length]) {
            label(link,preview[@"title"],NSMakeRect(8,top+2,width-16,17),13,NSFontWeightSemibold,NSColor.labelColor);
            top += 20;
        }
        if ([preview[@"description"] length])
            top = paragraph(link,preview[@"description"],8,top+2,width-16,12,NSColor.secondaryLabelColor);
        BOOL canPreview = !loaded && ([url.lowercaseString hasPrefix:@"https://"] || [url.lowercaseString hasPrefix:@"http://"]);
        NSButton *open = [self button:link frame:NSMakeRect(8,top,width-(canPreview?80:16),23) title:url icon:nil event:action(@"OpenMsgUrl",nil,url)];
        open.alignment = NSTextAlignmentLeft;
        if (canPreview)
            [self button:link frame:NSMakeRect(width-70,top,65,23) title:@"Preview" icon:nil event:action(@"FetchMsgPreview",msg[@"id"],url)];
        [link setFrameSize:NSMakeSize(width,top+27)];
        y += top+33;
    }
    for (NSDictionary *file in msg[@"file_attachments"]) {
        NSString *name = file[@"name"];
        CGFloat span = MIN(width,fileWidth(name));
        OTChatSurface *tile = surface(card,NSMakeRect(x,y+6,span,36),[OTAccent() colorWithAlphaComponent:.09],10);
        NSButton *button = [self button:tile frame:NSMakeRect(6,0,span-12,36) title:name
                                   icon:nil event:@[@"OpenFilePreview",@0,name,file[@"url"]]];
        NSImage *icon = [NSImage imageWithSystemSymbolName:@"doc.text.fill" accessibilityDescription:nil];
        button.image = [icon imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:18 weight:NSFontWeightMedium]];
        button.imagePosition = NSImageLeading;
        button.alignment = NSTextAlignmentCenter;
        button.cell.lineBreakMode = NSLineBreakByTruncatingMiddle;
        button.accessibilityLabel = [@"Preview " stringByAppendingString:name];
        y += 42;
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
        NSColor *fill = mine ? OTAccent() : [NSColor.labelColor colorWithAlphaComponent:.06];
        OTChatSurface *chip = surface(card,NSMakeRect(originX+x,y+5,w,24),fill,12);
        NSButton *button = [self button:chip frame:chip.bounds title:text icon:nil event:action(@"React",msg[@"id"],key)];
        button.contentTintColor = mine ? OTColor(0xFFFFFF,0x232C51) : OTColor(0x48536D,0xCFD6EC);
        button.accessibilitySelected = mine;
        button.toolTip = [NSString stringWithFormat:@"%@ %@ reaction",mine ? @"Remove" : @"Add",key];
        [button setAccessibilityLabel:[NSString stringWithFormat:@"%@, %@ total",button.toolTip,entry[@"count"]]];
        x+=w+5;
    }
    if ([msg[@"replies"] count]) {
        if (x+105 > width && x>0) { y+=28; x=0; }
        NSString *title = replyCount(msg[@"replies"]);
        NSButton *button = [self button:card frame:NSMakeRect(originX+x,y+5,MIN(width-x,105),24) title:title icon:nil event:action(@"OpenThread",msg[@"id"],nil)];
        button.image = [NSImage imageWithSystemSymbolName:@"arrowshape.turn.up.left" accessibilityDescription:nil];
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
    if ([msg[@"edited"] boolValue]) [tags addObject:@"Edited"];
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
    if (bubble && !continued) y += 5;
    BOOL face = !thread && (!mine || channel) && roomWidth >= 400;
    CGFloat width = roomWidth-margin*2-(face?38:0);
    NSString *baseTime = messageTime(msg);
    NSString *stamp = baseTime;
    BOOL sent = mine && bubble && !deleted && ![msg[@"delivery_state"] integerValue];
    BOOL read = sent && [msg[@"read"] boolValue];
    if (sent) stamp = [stamp stringByAppendingString:read ? @"  ✓✓" : @"  ✓"];
    CGFloat timeWidth = MIN(112,textSpan(stamp,11,NSFontWeightRegular)+(read ? 1 : 5));
    BOOL files = [msg[@"file_attachments"] count] > 0;
    BOOL preview = [msg[@"url"] length] || [msg[@"link_preview"][@"url"] length] || [msg[@"translated_body"] length]
                   || (!files && [msg[@"attachments"] count]);
    BOOL hasFooter = [msg[@"replies"] count] || [msg[@"likes"] integerValue] || [msg[@"reactions"] count];
    BOOL quickReply = channel && !thread && !deleted && ![msg[@"replies"] count];
    CGFloat menuWidth = channel && !thread && !deleted ? (quickReply ? 54 : 24) : 0;
    NSInteger importance = [msg[@"importance"] integerValue];
    BOOL failed = [msg[@"delivery_state"] integerValue] == 2;
    BOOL retry = !thread && failed;
    BOOL acknowledge = !thread && !mine && importance == 2 && ![msg[@"urgent_acked"] boolValue];
    NSString *status = deleted ? nil : messageStatus(msg);
    NSString *replyTo = deleted ? nil : msg[@"reply_to_sender"];
    CGFloat actionWidth = retry ? 48 : acknowledge ? 92 : 0;
    BOOL inlineTime = NO;
    if (bubble) {
        CGFloat natural = textSpan(msg[@"body"],14,NSFontWeightRegular);
        width = MIN(width-30,MIN(570,floor(roomWidth*.82)));
        CGFloat padded = natural + 30;
        inlineTime = !files && !preview && padded+timeWidth+6 <= width && ![msg[@"body"] containsString:@"\n"];
        if (inlineTime) padded += timeWidth+6;
        CGFloat senderWidth = mine || continued ? 0 : textSpan(msg[@"sender"],13,NSFontWeightSemibold);
        CGFloat headerSpace = mine || continued || inlineTime ? 0 : timeWidth;
        CGFloat minimum = preview ? 390 : MAX(76,MIN(360,senderWidth+30)+headerSpace);
        if (!inlineTime) minimum = MAX(minimum,timeWidth+25);
        if (status.length) {
            CGFloat tagWidth = textSpan(status,11,NSFontWeightRegular);
            minimum = MAX(minimum,MIN(390,tagWidth+actionWidth+40));
        }
        if (replyTo.length) {
            CGFloat replyWidth = textSpan(replyTo,12,NSFontWeightMedium);
            minimum = MAX(minimum,MIN(320,replyWidth+47));
        }
        for (NSDictionary *file in msg[@"file_attachments"])
            minimum = MAX(minimum,MIN(390,fileWidth(file[@"name"])+25));
        if (hasFooter) minimum = MAX(minimum,130);
        width = MIN(width,MAX(minimum,padded));
    }
    CGFloat x = bubble && mine ? roomWidth-margin-width : margin+(face?38:0);
    NSColor *accent = OTAccent();
    NSColor *fill = thread && !parent ? nil : OTColor(0xFFFFFF,0x272D3D);
    if (bubble && mine) fill = OTColor(0xDBE4FF,0x344474);
    if (threadRoot) fill = mine && bubble ? OTColor(0xCEDAFF,0x41538C) : OTColor(0xE7EDFF,0x303B5C);
    if (thread && selected) fill = [accent colorWithAlphaComponent:.12];
    OTTimeline *timeline = thread ? _threadScroll.documentView : _mainScroll.documentView;
    BOOL found = [mid isEqual:timeline.highlight];
    if (found) fill = OTColor(0xFFF4D7,0x443825);
    OTChatSurface *card = surface(doc,NSMakeRect(x,y,width,50),fill,bubble ? 15 : 12);
    card.accessibilityLabel = continued && !mine ? msg[@"sender"] : nil;
    if (threadRoot) card.stroke = [accent colorWithAlphaComponent:.28];
    if (found) card.stroke = OTColor(0xC38724,0xE7B459);
    if (selected || (!thread && NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast))
        card.stroke = selected || threadRoot ? accent : NSColor.labelColor;
    CGFloat bodyX = bubble && !mine ? 13 : 10;
    CGFloat inner = width - (bubble ? 25 : 22);
    CGFloat top = 8;
    if (!bubble || (!mine && !continued)) {
        CGFloat reserved = bubble && inlineTime ? 0 : timeWidth+menuWidth+(thread && !parent && !channel ? 36 : 0);
        label(card,msg[@"sender"],NSMakeRect(bodyX,top,MAX(1,inner-reserved),18),13,NSFontWeightSemibold,
              bubble || thread ? senderColor(msg[@"sender"]) : NSColor.labelColor);
        top += 19;
    }
    NSRect postMenu = NSMakeRect(width-29,5,24,24);
    if (thread && !deleted && !parent && !channel) {
        NSRect quote = NSMakeRect(width-32,4,24,24);
        [self button:card frame:quote title:@"Quote reply" icon:@"arrowshape.turn.up.left"
               event:action(@"SetThreadReplyTarget",target ? @0 : mid,nil)];
        top = MAX(top,NSMaxY(quote));
    }
    if (menuWidth) top = MAX(top,NSMaxY(postMenu));
    if (replyTo.length) {
        NSString *relation = [@"↳  " stringByAppendingString:replyTo];
        NSTextField *reply = label(card,relation,NSMakeRect(bodyX,top,inner,17),12,NSFontWeightMedium,OTAccent());
        reply.toolTip = reply.accessibilityLabel = [@"Reply to " stringByAppendingString:replyTo];
        top += 19;
    }
    if (status.length) {
        NSColor *tone = failed || importance==2 ? OTColor(0xB3273E,0xFFAFBC) :
                        importance ? OTColor(0x914700,0xFFC175) : OTSecondary();
        CGFloat line = top;
        top = paragraph(card,status,bodyX,line+(actionWidth ? 4 : 0),inner-actionWidth,11,tone)+3;
        if (actionWidth) {
            NSRect actionFrame = NSMakeRect(bodyX+inner-actionWidth,line,actionWidth,22);
            NSButton *button = [self button:card frame:actionFrame
                                      title:retry ? @"Retry" : @"Acknowledge" icon:nil
                                      event:action(retry ? @"RetryFailed" : @"AckUrgent",mid,nil)];
            button.alignment = NSTextAlignmentRight;
            top = MAX(top,NSMaxY(actionFrame));
        }
    }
    CGFloat bodyWidth = inner - (inlineTime ? timeWidth+6 : 0);
    if ([msg[@"body"] length] || deleted || !(files || preview))
        top = paragraph(card,msg[@"body"],bodyX,top,bodyWidth,14,deleted ? NSColor.secondaryLabelColor : NSColor.labelColor);
    else top -= 4;
    CGFloat bodyBottom = top;
    if (!deleted && !thread && [msg[@"translated_body"] length]) {
        NSString *translation = [NSString stringWithFormat:@"Translated (%@)  %@",msg[@"translated_lang"],msg[@"translated_body"]];
        top = paragraph(card,translation,bodyX,top+6,inner,13,NSColor.secondaryLabelColor);
    }
    if (!deleted) top = [self attachments:msg in:card x:bodyX y:top width:inner];
    BOOL footerTime = bubble && !inlineTime && (mine || continued);
    BOOL shareLine = footerTime && hasFooter && !deleted && inner-timeWidth >= 120;
    CGFloat metaY = footerTime ? top+(shareLine ? 9 : 2) : inlineTime ? bodyBottom-15 : 9;
    if (footerTime && !shareLine) top += 18;
    CGFloat trailing = thread && !parent && !channel ? 34 : bubble && mine ? 3 : menuWidth;
    NSColor *metadata = sent ? OTColor(0x3C5292,0xD0DBFF) : OTSecondary();
    NSTextField *time = label(card,stamp,NSMakeRect(width-timeWidth-trailing-8,metaY,timeWidth,16),11,
                               NSFontWeightRegular,metadata);
    time.alignment = NSTextAlignmentRight;
    if (time && read) {
        NSMutableAttributedString *value = [time.attributedStringValue mutableCopy];
        [value addAttribute:NSKernAttributeName value:@(-4) range:NSMakeRange(stamp.length-2,1)];
        time.attributedStringValue = value;
    }
    time.accessibilityLabel = sent ? [NSString stringWithFormat:@"%@, %@",baseTime,[msg[@"read"] boolValue] ? @"Seen" : @"Sent"] : stamp;
    if (quickReply) {
        NSRect reply = NSMakeRect(width-58,NSMinY(postMenu),26,NSHeight(postMenu));
        [self button:card frame:reply title:@"Reply" icon:@"arrowshape.turn.up.left" event:action(@"OpenThread",mid,nil)];
    }
    doc.actions = nil;
    if (!thread && !deleted && card) {
        NSRect buttonFrame = bubble ? NSMakeRect(mine ? x-30 : x+width+2,y+4,28,26) : postMenu;
        NSButton *more = [self button:bubble ? doc : card frame:buttonFrame
                               title:@"Message actions" icon:@"ellipsis" event:nil];
        if (bubble) {
            doc.actions = more;
            more.needsDisplay = YES;
        }
        more.action = @selector(showMenu:);
        OTMessageMenu *menu = [OTMessageMenu new];
        menu.message = msg;
        menu.delegate = self;
        more.menu = menu;
        card.menu = menu;
    } else if (thread && !deleted && card) {
        NSMenu *replyMenu = [NSMenu new];
        if (!parent && !channel)
            [self item:replyMenu title:@"Quote reply" icon:@"arrowshape.turn.up.left"
                 event:action(@"SetThreadReplyTarget",target ? @0 : mid,nil)];
        [self item:replyMenu title:@"Copy text" icon:@"doc.on.doc" event:action(@"CopyText",nil,msg[@"body"])];
        card.menu = replyMenu;
    }
    if (!deleted && !thread) top = [self footer:msg in:card x:bodyX y:top width:shareLine ? inner-timeWidth-6 : inner];
    if (shareLine) top = MAX(top,metaY+16);
    [card setFrameSize:NSMakeSize(width,top+8)];
    if (card && bubble) {
        card.outline = bubbleOutline(card.bounds.size,mine,continued,continues);
        if (!card.stroke) card.stroke = [OTColor(0x374760,0xA2B1C8) colorWithAlphaComponent:.07];
    }
    if (face && !continues) {
        CGFloat faceY = bubble ? y+top+8-32 : y+1;
        NSString *sender = mine && [_model[@"account_label"] length] ? _model[@"account_label"] : msg[@"sender"];
        avatar(doc,mine ? nil : msg[@"initials"],sender,NSMakeRect(margin,faceY,32,32),NO);
    }
    return y + top + 8 + (bubble ? 2 : thread ? 3 : 7);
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
        NSString *empty = [_model[@"room_loaded"] boolValue] ? @"No messages yet" : @"Loading messages…";
        if ([_model[@"recovering"] boolValue] && ![_model[@"room_loaded"] boolValue]) empty = @"Reconnect to load messages";
        label(view,empty,NSMakeRect(0,40,width,24),14,NSFontWeightMedium,NSColor.secondaryLabelColor).alignment = NSTextAlignmentCenter;
        return 84;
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
                     @(NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast), _model[@"account_label"] ?: @""];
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
    if (!thread && table.rows.count && table.rows.firstObject != NSNull.null) {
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
    CGFloat top = MIN(OTEdgeFade,MAX(0,NSMinY(visible)));
    CGFloat bottom = MIN(OTEdgeFade,MAX(0,NSHeight([scroll.documentView frame])-NSMaxY(visible)));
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
    [self highlight:nil];
    self.needsLayout = _refresh = YES;
    return YES;
}
- (void)showFind {
    if (!_room) return;
    if (!_findBar) {
        _findBar = [[NSView alloc] initWithFrame:NSMakeRect(0,0,350,38)];
        _find = [[NSSearchField alloc] initWithFrame:NSMakeRect(0,5,180,28)];
        _find.delegate = self;
        _find.placeholderString = _find.accessibilityLabel = _parent ? @"Find in thread" : @"Find in chat";
        _find.autoresizingMask = NSViewWidthSizable;
        [_findBar addSubview:_find];
        _count = [NSTextField labelWithString:@""];
        _count.frame = NSMakeRect(182,10,74,18);
        _count.font = [NSFont systemFontOfSize:12];
        _count.alignment = NSTextAlignmentCenter;
        _count.autoresizingMask = NSViewMinXMargin;
        [_findBar addSubview:_count];
        NSInteger i = 0;
        for (NSString *icon in @[@"chevron.up",@"chevron.down",@"xmark"]) {
            NSString *name = @[@"Previous match",@"Next match",@"Close find"][i];
            NSButton *b = [NSButton buttonWithImage:[NSImage imageWithSystemSymbolName:icon accessibilityDescription:name]
                                             target:self action:@selector(matchButton:)];
            b.accessibilityLabel = b.toolTip = name;
            b.bordered = NO;
            b.frame = NSMakeRect(257+i*31,4,30,30);
            b.tag = (NSInteger[]){-1,1,0}[i++];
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
            content.focusOwner = nil;
            content.radius = radius;
            content.fill = OTGlassFill();
            content.stroke = OTGlassEdge();
            content.needsDisplay = YES;
            return content;
        }
    }
#endif
    OTChatSurface *content = surface(_chrome,frame,OTControlFill(),radius);
    content.stroke = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast ? NSColor.labelColor : NSColor.separatorColor;
    return content;
}

- (CGFloat)header:(CGFloat)width leading:(CGFloat)left {
    BOOL channel = [_model[@"room_channel"] boolValue];
    BOOL pinned = [_model[@"room_pinned"] boolValue];
    BOOL muted = [_model[@"room_muted"] boolValue];
    CGFloat top = OTTitlebarHeight/2-OTActionRadius;
    CGFloat x = width-94;
    OTChatSurface *group = [self controlGroup:NSMakeRect(x,top,84,44) radius:OTActionRadius interactive:YES];
    [self button:group frame:NSMakeRect(2,2,40,40) title:@"Find in chat" icon:@"magnifyingglass" event:action(@"Find",nil,nil)];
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
    NSButton *more = [self button:group frame:NSMakeRect(42,2,40,40) title:@"Conversation options" icon:@"ellipsis" event:nil];
    more.action = @selector(showMenu:);
    more.menu = menu;
    NSMutableArray *details = [NSMutableArray array];
    if (!channel && [_model[@"room_presence"] length]) [details addObject:_model[@"room_presence"]];
    if ([_model[@"room_topic"] length] && ![_model[@"room_topic"] isEqual:_model[@"room_title"]]) [details addObject:_model[@"room_topic"]];
    if (pinned) [details addObject:@"Pinned"];
    if (muted) [details addObject:@"Muted"];
    if (!details.count) [details addObject:channel ? @"Posts" : @"Chat"];
    CGFloat titleWidth = x-left-8;
    BOOL compact = titleWidth < 185;
    CGFloat titleSize = compact ? 14 : 15;
    CGFloat titleLength = textSpan(_model[@"room_title"],titleSize,NSFontWeightSemibold);
    BOOL showAvatar = !compact || titleLength <= titleWidth-55;
    CGFloat start = showAvatar ? (compact ? 40 : 46) : 12;
    NSString *subtitle = [details componentsJoinedByString:@"  ·  "];
    CGFloat subtitleLength = textSpan(subtitle,12,NSFontWeightRegular);
    if (subtitleLength > titleWidth-start-15) {
        subtitle = details.firstObject;
        subtitleLength = textSpan(subtitle,12,NSFontWeightRegular);
    }
    if (!compact) titleWidth = MIN(titleWidth,start+MAX(titleLength,subtitleLength)+18);
    CGFloat textWidth = titleWidth-start-11;
    OTChatSurface *title = [self controlGroup:NSMakeRect(left,top,titleWidth,44) radius:OTActionRadius interactive:NO];
    if (showAvatar)
        avatar(title,_room[@"initials"],_model[@"room_title"],compact ? NSMakeRect(6,7,30,30) : NSMakeRect(5,5,34,34),channel);
    label(title,_model[@"room_title"],NSMakeRect(start,4,textWidth,19),titleSize,NSFontWeightSemibold,NSColor.labelColor);
    label(title,subtitle,NSMakeRect(start,22,textWidth,17),12,NSFontWeightRegular,OTSecondary());
    NSButton *info = [self button:title frame:NSMakeRect(0,0,titleWidth,44) title:@"" icon:nil event:action(@"ToggleInfoPanel",nil,nil)];
    info.accessibilityLabel = @"Conversation info";
    info.toolTip = [NSString stringWithFormat:@"%@\n%@",_model[@"room_title"],[details componentsJoinedByString:@"  ·  "]];
    CGFloat y = 59;
    for (NSDictionary *msg in _model[@"messages"]) {
        if ([msg[@"pinned"] boolValue] && ![msg[@"deleted"] boolValue]) {
            OTChatSurface *pinnedGroup = [self controlGroup:NSMakeRect(14,y+6,width-28,32) radius:16 interactive:YES];
            NSString *excerpt = messageExcerpt(msg);
            NSButton *pin = [self button:pinnedGroup frame:NSMakeRect(12,0,width-52,32) title:excerpt icon:nil event:action(@"RevealMessage",msg[@"id"],nil)];
            pin.image = [NSImage imageWithSystemSymbolName:@"pin.fill" accessibilityDescription:nil];
            pin.accessibilityLabel = [@"Pinned message, " stringByAppendingString:excerpt];
            pin.imagePosition = NSImageLeading;
            pin.alignment = NSTextAlignmentLeft;
            y+=44;
            break;
        }
    }
    if ([_model[@"show_undo"] boolValue]) {
        label(_chrome,@"Message deleted",NSMakeRect(16,y+13,width-100,18),13,NSFontWeightRegular,NSColor.labelColor);
        OTChatSurface *undo = [self controlGroup:NSMakeRect(width-78,y+6,64,32) radius:16 interactive:YES];
        [self button:undo frame:NSMakeRect(0,0,64,32) title:@"Undo" icon:nil event:action(@"UndoDeleteMsg",nil,nil)];
        y+=44;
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
        surface(_chrome,NSMakeRect(x+4,y-44,4,36),OTAccent(),2);
        CGFloat textWidth = w-(picked ? 45 : 16);
        label(_chrome,title,NSMakeRect(x+12,y-45,textWidth,17),12,NSFontWeightSemibold,OTAccent());
        label(_chrome,excerpt,NSMakeRect(x+12,y-27,textWidth,17),12,NSFontWeightRegular,NSColor.secondaryLabelColor).toolTip = excerpt;
        if (picked)
            [self button:_chrome frame:NSMakeRect(x+w-28,y-39,28,28) title:@"Clear reply target" icon:@"xmark.circle" event:action(@"SetThreadReplyTarget",@0,nil)];
        return y-51;
    }
    if (input == _edit) {
        label(_chrome,@"Editing message",NSMakeRect(x,y-23,w-88,18),12,NSFontWeightSemibold,OTAccent());
        [self button:_chrome frame:NSMakeRect(x+w-76,y-28,76,26) title:@"Cancel" icon:nil event:action(@"CancelEdit",nil,nil)];
        return y-30;
    }
    NSArray *suggestions = [self suggestions];
    NSDictionary *preview = _model[@"composer_preview"];
    NSString *url = _model[@"composer_url"];
    if (suggestions.count) {
        CGFloat part = floor(w/suggestions.count);
        CGFloat left = x;
        for (NSArray *match in suggestions) {
            [self button:_chrome frame:NSMakeRect(left,y-28,part-3,24) title:match[0] icon:nil event:match[1]];
            left+=part;
        }
        y-=32;
    } else if ([preview[@"url"] length]) {
        NSString *title = [preview[@"title"] length] ? preview[@"title"] : preview[@"url"];
        label(_chrome,title,NSMakeRect(x,y-23,w-32,18),12,NSFontWeightMedium,NSColor.secondaryLabelColor).toolTip = preview[@"url"];
        [self button:_chrome frame:NSMakeRect(x+w-26,y-27,25,24) title:@"Remove preview" icon:@"xmark.circle" event:action(@"ClearComposerPreview",nil,nil)];
        y-=30;
    } else if ([url.lowercaseString hasPrefix:@"http://"] || [url.lowercaseString hasPrefix:@"https://"]) {
        label(_chrome,url,NSMakeRect(x,y-23,w-82,18),12,NSFontWeightRegular,NSColor.secondaryLabelColor);
        [self button:_chrome frame:NSMakeRect(x+w-74,y-27,74,24) title:@"Preview" icon:nil event:action(@"FetchComposerPreview",nil,url)];
        y-=30;
    }
    if ([_model[@"room_typing"] length]) {
        NSString *typing = [NSString stringWithFormat:@"%@ is typing…",_model[@"room_typing"]];
        label(_chrome,typing,NSMakeRect(x,y-22,w,18),12,NSFontWeightRegular,NSColor.secondaryLabelColor);
        y-=24;
    }
    return y;
}

- (CGFloat)compose:(OTChatInput *)input x:(CGFloat)x width:(CGFloat)width {
    CGFloat pad = OTChatMargin;
    BOOL main = input == _composer;
    BOOL editing = input == _edit;
    CGFloat sendWidth = editing ? 64 : 44;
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
    scroll.frame = NSMakeRect(left+11,y+9,textWidth,h);
    if (main) {
        NSButton *emoji = [self button:tray frame:NSMakeRect(w-40,trayHeight-40,36,36)
                                  title:@"Emoji" icon:@"face.smiling" event:nil];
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
        NSButton *attach = [self button:group frame:NSMakeRect(0,0,44,44) title:@"Attachments and options" icon:@"paperclip" event:nil];
        attach.action = @selector(showMenu:);
        attach.menu = menu;
        if (priority) {
            attach.contentTintColor = priority==2 ? NSColor.systemRedColor : NSColor.systemOrangeColor;
            attach.toolTip = attach.accessibilityLabel = [@"Attachments and options · " stringByAppendingString:title];
            label(_chrome,title,NSMakeRect(x+pad,y-21,width-2*pad,18),12,NSFontWeightSemibold,attach.contentTintColor);
            y -= 24;
        }
    }
    OTChatSurface *sendGroup = [self controlGroup:NSMakeRect(sendX,bottom,sendWidth,44) radius:OTActionRadius interactive:YES];
    NSButton *send = [self button:sendGroup frame:NSMakeRect(0,0,sendWidth,44)
                           title:editing ? @"Save" : main ? @"Send message" : @"Send reply"
                            icon:editing ? nil : @"arrow.up.circle.fill" event:action(input.submit,nil,nil)];
    send.enabled = ![_model[@"recovering"] boolValue] && [input.string stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length>0 && !input.hasMarkedText;
    send.contentTintColor = send.enabled ? OTAccent() : OTSecondary();
    if (!editing) send.image = [send.image imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:31 weight:NSFontWeightMedium]];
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
        OTStyleCircle(_back,[self useGlass]);
        _back.frame = back;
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
            _findBar.frame = NSMakeRect(12,top,mainWidth-24,38);
            top += 42;
        }
        CGFloat bottom = [self compose:editing ? _edit : _composer x:0 width:mainWidth];
        [self timeline:_mainScroll frame:NSMakeRect(0,top,mainWidth,MAX(1,bottom-top)) thread:NO];
    }
    if (_parent) {
        CGFloat x = NSMinX(frames.thread), threadWidth = NSWidth(frames.thread);
        BOOL hasBack = threadOnly && _sidebarHidden;
        CGFloat left = hasBack ? leading : x+10;
        CGFloat titleY = (OTTitlebarHeight-38)/2;
        CGFloat w = width-left-(hasBack ? 24 : 72);
        label(_chrome,@"Thread",NSMakeRect(left+8,titleY,w,21),16,NSFontWeightSemibold,NSColor.labelColor);
        label(_chrome,_model[@"room_title"],NSMakeRect(left+8,titleY+21,w,17),12,NSFontWeightRegular,NSColor.secondaryLabelColor);
        if (!hasBack) {
            OTChatSurface *close = [self controlGroup:NSMakeRect(width-50,(OTTitlebarHeight-40)/2,40,40) radius:20 interactive:YES];
            [self button:close frame:NSMakeRect(2,2,36,36) title:@"Close thread" icon:@"xmark" event:action(@"CloseThread",nil,nil)];
        }
        CGFloat bottom = [self compose:_reply x:x width:threadWidth];
        CGFloat top = 58;
        if (_findBar) {
            _findBar.frame = NSMakeRect(x+8,top,threadWidth-16,38);
            top += 42;
        }
        [self timeline:_threadScroll frame:NSMakeRect(x,top,threadWidth,MAX(1,bottom-top)) thread:YES];
    }
    [_chrome finish];
    NSRect visible = self.activeScroll.frame;
    _latest.frame = NSMakeRect(NSMaxX(visible)-55,NSMaxY(visible)-44,36,36);
    OTStyleCircle(_latest,[self useGlass]);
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
