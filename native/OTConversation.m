#import "OTUI.h"

@interface OTChatSurface : NSView
@property NSColor *fill;
@property NSColor *stroke;
@property CGFloat radius;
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
    NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, .5, .5)
                                                         xRadius:_radius yRadius:_radius];
    if (_fill) { [_fill setFill]; [path fill]; }
    if (_stroke) { [_stroke setStroke]; [path stroke]; }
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
    view.menu = nil;
    if (!NSEqualRects(view.frame,frame)) view.frame = frame;
    view.needsDisplay = YES;
    view.fill = fill;
    view.radius = radius;
    return view;
}

static void line(OTChatSurface *parent, CGFloat x, CGFloat y, CGFloat width, CGFloat height) {
    NSBox *rule = [parent reuse:NSBox.class];
    if (!rule) {
        rule = [NSBox new];
        rule.boxType = NSBoxSeparator;
        [parent addSubview:rule];
    }
    rule.frame = NSMakeRect(x,y,width,height);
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

static void avatar(OTChatSurface *parent, NSString *initials, NSString *name, CGFloat x, CGFloat y, CGFloat size) {
    if (!parent) return;
    NSArray *colors = @[NSColor.systemIndigoColor, NSColor.systemTealColor, NSColor.systemPurpleColor,
                        NSColor.systemPinkColor, NSColor.systemBlueColor, NSColor.systemOrangeColor];
    NSColor *color = colors[name.hash % colors.count];
    OTChatSurface *circle = surface(parent, NSMakeRect(x,y,size,size), [color colorWithAlphaComponent:.15], size/2);
    label(circle, initials, NSMakeRect(0, floor(size/2)-8, size,17), 12, NSFontWeightSemibold, color).alignment = NSTextAlignmentCenter;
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

@interface OTChatInput : NSTextView
@property NSString *placeholder;
@property NSString *change;
@property NSString *submit;
@end

@implementation OTChatInput
- (void)drawRect:(NSRect)rect {
    [super drawRect:rect];
    if (!self.string.length) {
        [_placeholder drawAtPoint:NSMakePoint(5, 3)
                   withAttributes:@{NSFontAttributeName:self.font, NSForegroundColorAttributeName:NSColor.placeholderTextColor}];
    }
}
@end

@interface OTChatButton : NSButton
@property NSString *symbol;
@end
@implementation OTChatButton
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
    CGFloat width = NSWidth(bounds) - OTPaneInset;
    CGFloat minimumChat = 390, minimumThread = 280;
    if (width < minimumChat + minimumThread) return (OTConversationFrames){NSZeroRect, bounds};
    CGFloat thread = MIN(395,MAX(minimumThread,floor(width*.37)));
    return (OTConversationFrames){
        NSMakeRect(0,0,width-thread,NSHeight(bounds)),
        NSMakeRect(NSWidth(bounds)-thread,0,thread,NSHeight(bounds))
    };
}

@interface OTConversation () <NSTextViewDelegate, NSTableViewDelegate, NSTableViewDataSource, NSMenuDelegate>
@end

@implementation OTConversation {
    OTEmit _emit;
    NSDictionary *_model, *_parent, *_room;
    OTChatSurface *_chrome;
    NSScrollView *_mainScroll, *_threadScroll;
    OTChatInput *_composer, *_reply, *_edit;
    NSDateFormatter *_dayFormat;
    BOOL _focusOnLayout, _refresh;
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
        _dayFormat = [NSDateFormatter new];
        _dayFormat.dateStyle = NSDateFormatterMediumStyle;
        _dayFormat.doesRelativeDateFormatting = YES;
        _mainScroll = scrollView(self,[self newTimeline],@"Messages");
        _threadScroll = scrollView(self,[self newTimeline],@"Thread replies");
        _composer = [self input:@"Write a message" change:@"ComposerChange" submit:@"SendMessage"];
        _reply = [self input:@"Write a reply" change:@"ThreadComposerChange" submit:@"SendThreadReply"];
        _edit = [self input:@"Edit message" change:@"EditFieldChange" submit:@"CommitEdit"];
        [NSWorkspace.sharedWorkspace.notificationCenter addObserver:self selector:@selector(displayOptionsChanged:)
            name:NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification object:nil];
    }
    return self;
}

- (void)displayOptionsChanged:(NSNotification *)note {
    _refresh = YES;
    self.needsDisplay = YES;
    self.needsLayout = YES;
}

- (void)drawRect:(NSRect)dirty {
    OTConversationFrames frames = conversationFrames(self.bounds, _parent != nil);
    OTDrawPane(frames.chat);
    OTDrawPane(frames.thread);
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
    BOOL editChanged = roomChanged || ![_model[@"editing_msg_id"] isEqual:model[@"editing_msg_id"]];
    BOOL threadChanged = roomChanged || ![_model[@"open_thread_msg_id"] isEqual:model[@"open_thread_msg_id"]];
    BOOL hadThread = _parent != nil;
    _model = model;
    _room = findBy(model[@"rooms"], @"index", model[@"selected_room"]);
    _parent = [model[@"open_thread_msg_id"] unsignedLongLongValue] ?
        findBy(model[@"messages"], @"id", model[@"open_thread_msg_id"]) : nil;
    if (hadThread != (_parent != nil)) self.needsDisplay = YES;
    if (!_room && ((OTTimeline *)_mainScroll.documentView).contentKey)
        _mainScroll.documentView = [self newTimeline];
    if (!_parent && ((OTTimeline *)_threadScroll.documentView).contentKey)
        _threadScroll.documentView = [self newTimeline];
    [self sync:_composer text:model[@"composer"] reset:roomChanged];
    [self sync:_reply text:model[@"thread_composer"] reset:threadChanged];
    [self sync:_edit text:model[@"edit_field"] reset:editChanged];
    _focusOnLayout |= !roomChanged && (editChanged || threadChanged);
    _refresh = YES;
    self.needsLayout = YES;
}

- (void)focusComposer {
    [self layoutSubtreeIfNeeded];
    if (!_room) return;
    OTChatInput *input = !_edit.enclosingScrollView.hidden ? _edit : _parent ? _reply : _composer;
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
        else if ([input.string stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length)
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
        button.cell.lineBreakMode = NSLineBreakByTruncatingTail;
        [parent addSubview:button];
    }
    button.action = @selector(performAction:);
    button.cell.representedObject = event;
    if (button.menu) button.menu = nil;
    button.frame = rect;
    if (!button.enabled) button.enabled = YES;
    if (![button.title isEqual:title] || ![button.symbol isEqual:symbol]) {
        button.title = title;
        button.symbol = symbol;
        button.alignment = NSTextAlignmentCenter;
        button.image = symbol ? [NSImage imageWithSystemSymbolName:symbol accessibilityDescription:title] : nil;
        button.imagePosition = symbol ? NSImageOnly : NSNoImage;
    }
    if (![button.toolTip isEqual:title]) button.toolTip = title;
    if (![button.accessibilityLabel isEqual:title]) button.accessibilityLabel = title;
    NSColor *tint = symbol ? NSColor.secondaryLabelColor : NSColor.controlAccentColor;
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

- (CGFloat)attachments:(NSDictionary *)msg in:(OTChatSurface *)card y:(CGFloat)y width:(CGFloat)width {
    NSDictionary *preview = msg[@"link_preview"];
    BOOL loaded = [preview[@"url"] length] > 0;
    NSString *url = loaded ? preview[@"url"] : msg[@"url"];
    if (url.length) {
        OTChatSurface *link = surface(card,NSMakeRect(12,y+6,width,30),[NSColor.controlAccentColor colorWithAlphaComponent:.07],7);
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
        NSButton *button = [self button:card frame:NSMakeRect(12,y+4,width,24) title:name
                                   icon:nil event:@[@"OpenFilePreview",@0,name,file[@"url"]]];
        button.image = [NSImage imageWithSystemSymbolName:@"paperclip" accessibilityDescription:@"Attachment"];
        button.imagePosition = NSImageLeading;
        button.alignment = NSTextAlignmentLeft;
        y += 28;
    }
    for (NSString *text in msg[@"attachments"]) {
        if ([msg[@"file_attachments"] count] && [text hasPrefix:@"File: "]) continue;
        y = paragraph(card,text,12,y+4,width,12,NSColor.secondaryLabelColor);
    }
    return y;
}

- (CGFloat)footer:(NSDictionary *)msg in:(OTChatSurface *)card y:(CGFloat)y width:(CGFloat)width {
    NSMutableArray *reactions = [NSMutableArray arrayWithArray:msg[@"reactions"]];
    if ([msg[@"likes"] integerValue] && !findBy(reactions,@"key",@"like"))
        [reactions addObject:@{@"key":@"like",@"count":msg[@"likes"],@"by_me":msg[@"liked_by_me"] ?: @NO}];
    CGFloat x = 0;
    for (NSDictionary *entry in reactions) {
        if (![entry[@"count"] integerValue]) continue;
        NSString *key = entry[@"key"];
        NSString *glyph = findBy(_model[@"reaction_keys"],@"key",key)[@"glyph"] ?: [NSString stringWithFormat:@":%@:",key];
        NSString *text = [NSString stringWithFormat:@"%@  %@",glyph,entry[@"count"]];
        CGFloat w = MIN(width,ceil([text sizeWithAttributes:@{NSFontAttributeName:[NSFont systemFontOfSize:13]}].width)+20);
        if (x+w > width) { x=0; y+=28; }
        BOOL mine = [entry[@"by_me"] boolValue];
        NSColor *tint = mine ? NSColor.controlAccentColor : NSColor.labelColor;
        OTChatSurface *chip = surface(card,NSMakeRect(12+x,y+5,w,24),[tint colorWithAlphaComponent:mine ? .14 : .06],12);
        NSButton *button = [self button:chip frame:chip.bounds title:text icon:nil event:action(@"React",msg[@"id"],key)];
        button.contentTintColor = mine ? tint : NSColor.secondaryLabelColor;
        button.toolTip = [NSString stringWithFormat:@"%@ %@ reaction",mine ? @"Remove" : @"Add",key];
        [button setAccessibilityLabel:[NSString stringWithFormat:@"%@, %@ total",button.toolTip,entry[@"count"]]];
        x+=w+5;
    }
    BOOL channel = [_model[@"room_channel"] boolValue];
    if (channel || [msg[@"replies"] count]) {
        if (x+105 > width && x>0) { y+=28; x=0; }
        NSString *title = [msg[@"replies"] count] ? replyCount(msg[@"replies"]) : @"Reply";
        NSButton *button = [self button:card frame:NSMakeRect(12+x,y+5,MIN(width-x,105),24) title:title icon:nil event:action(@"OpenThread",msg[@"id"],nil)];
        button.image = [NSImage imageWithSystemSymbolName:@"arrowshape.turn.up.left" accessibilityDescription:nil];
        button.imagePosition = NSImageLeading;
        button.alignment = NSTextAlignmentLeft;
        x++;
    }
    return y+(x>0?29:0);
}

- (CGFloat)message:(NSDictionary *)msg in:(OTChatSurface *)doc width:(CGFloat)roomWidth at:(CGFloat)y thread:(BOOL)thread parent:(BOOL)parent {
    NSNumber *mid = msg[@"id"];
    BOOL mine = [msg[@"from_me"] boolValue];
    BOOL channel = [_model[@"room_channel"] boolValue];
    BOOL deleted = [msg[@"deleted"] boolValue];
    BOOL target = thread && !parent && [mid isEqual:_model[@"thread_reply_target_id"]];
    BOOL selected = target || (!thread && ([mid isEqual:_parent[@"id"]] || [mid isEqual:_model[@"editing_msg_id"]]));
    BOOL bubble = !thread && !channel;
    CGFloat margin = roomWidth < 430 ? OTPaneInset : 16;
    BOOL face = !thread && (!mine || channel) && roomWidth >= 400;
    CGFloat width = roomWidth-margin*2-(face?42:0);
    if (bubble) {
        CGFloat natural = [msg[@"body"] sizeWithAttributes:@{NSFontAttributeName:[NSFont systemFontOfSize:14]}].width;
        BOOL rich = [msg[@"url"] length] || [msg[@"file_attachments"] count] || [msg[@"translated_body"] length];
        width = MIN(width, MIN(590, MAX(rich ? 390 : 275, natural+34)));
    }
    CGFloat x = bubble && mine ? roomWidth-margin-width : margin+(face?42:0);
    NSColor *accent = NSColor.controlAccentColor;
    NSColor *fill = thread ? nil : [NSColor.labelColor colorWithAlphaComponent:channel ? .026 : .052];
    if (selected || (bubble && mine)) fill = [accent colorWithAlphaComponent:.115];
    OTChatSurface *card = surface(doc,NSMakeRect(x,y,width,50),fill,12);
    if (selected || (channel && !thread)) card.stroke = selected ? accent : NSColor.separatorColor;
    if (face) avatar(doc,msg[@"initials"],msg[@"sender"],margin,y+3,32);
    CGFloat right = width-8;
    if (!thread && !deleted) {
        NSButton *more = [self button:card frame:NSMakeRect(right-24,5,24,24) title:@"Message actions" icon:@"ellipsis" event:nil];
        more.action = @selector(showMenu:);
        if (card) {
            OTMessageMenu *menu = [OTMessageMenu new];
            menu.message = msg;
            menu.delegate = self;
            more.menu = menu;
            card.menu = menu;
        }
        right -= 25;
        NSButton *react = [self button:card frame:NSMakeRect(right-24,5,24,24) title:@"Add reaction" icon:@"face.smiling" event:nil];
        react.cell.representedObject = mid;
        react.action = @selector(chooseEmoji:);
        right -= 25;
    }
    if (!deleted && ((bubble && !thread) || (thread && !parent && !channel))) {
        NSArray *event = thread ? action(@"SetThreadReplyTarget",target ? @0 : mid,nil) : action(@"OpenThread",mid,nil);
        NSButton *reply = [self button:card frame:NSMakeRect(right-24,5,24,24) title:thread ? @"Quote reply" : @"Reply in thread" icon:@"arrowshape.turn.up.left" event:event];
        if (selected) reply.contentTintColor = accent;
        right -= 25;
    }
    CGFloat inner = width-24;
    CGFloat timeWidth = MIN(86,MIN((right-14)*.48,ceil([msg[@"time"] sizeWithAttributes:@{NSFontAttributeName:[NSFont systemFontOfSize:11]}].width)+6));
    label(card,msg[@"time"],NSMakeRect(right-timeWidth,10,timeWidth,16),11,NSFontWeightRegular,NSColor.secondaryLabelColor);
    NSString *sender = mine && bubble ? @"You" : msg[@"sender"];
    label(card,sender,NSMakeRect(12,9,right-timeWidth-16,18),13,NSFontWeightSemibold,NSColor.labelColor);
    CGFloat top = 29;
    if (!deleted) {
        NSMutableArray *tags = [NSMutableArray array];
        NSInteger importance = [msg[@"importance"] integerValue];
        if (importance) [tags addObject:importance==2 ? @"Urgent" : @"Important"];
        if ([msg[@"urgent_acked"] boolValue]) [tags addObject:@"Acknowledged"];
        if ([msg[@"pinned"] boolValue]) [tags addObject:@"Pinned"];
        if ([msg[@"saved"] boolValue]) [tags addObject:@"Saved"];
        if ([msg[@"reminder_due_ms"] longLongValue]>0) [tags addObject:@"Reminder set"];
        if ([msg[@"edited"] boolValue]) [tags addObject:@"Edited"];
        if ([msg[@"reply_to_sender"] length]) [tags addObject:[@"↳ " stringByAppendingString:msg[@"reply_to_sender"]]];
        NSInteger delivery = [msg[@"delivery_state"] integerValue];
        if (delivery == 1) [tags addObject:@"Sending…"];
        if (delivery == 2) [tags addObject:@"Failed"];
        if (!delivery && mine && !thread) [tags addObject:[msg[@"read"] boolValue] ? @"Seen" : @"Sent"];
        NSColor *tone = (delivery==2 || importance==2) ? NSColor.systemRedColor : importance ? NSColor.systemOrangeColor : NSColor.secondaryLabelColor;
        if (tags.count) top = paragraph(card,[tags componentsJoinedByString:@"  ·  "],12,top,inner,11,tone)+3;
        if (!thread && delivery == 2) {
            [self button:card frame:NSMakeRect(12,top,65,21) title:@"Retry" icon:nil event:action(@"RetryFailed",mid,nil)];
            top+=23;
        }
        if (!thread && importance==2 && !mine && ![msg[@"urgent_acked"] boolValue]) {
            [self button:card frame:NSMakeRect(12,top,105,22) title:@"Acknowledge" icon:nil event:action(@"AckUrgent",mid,nil)];
            top+=24;
        }
    }
    top = paragraph(card,msg[@"body"],12,top,inner,14,deleted ? NSColor.secondaryLabelColor : NSColor.labelColor);
    if (!deleted && !thread) {
        if ([msg[@"translated_body"] length]) {
            NSString *translation = [NSString stringWithFormat:@"Translated (%@)  %@",msg[@"translated_lang"],msg[@"translated_body"]];
            top = paragraph(card,translation,12,top+6,inner,13,NSColor.secondaryLabelColor);
        }
        top = [self attachments:msg in:card y:top width:inner];
        top = [self footer:msg in:card y:top width:inner];
    }
    [card setFrameSize:NSMakeSize(width,top+10)];
    return y + top + 10 + (thread?3:12);
}

- (CGFloat)divider:(OTChatSurface *)doc text:(NSString *)text y:(CGFloat)y {
    CGFloat w = NSWidth(doc.bounds);
    CGFloat space = MAX(0,(w-160)/2-15);
    line(doc,15,y+12,space,1);
    label(doc,text,NSMakeRect((w-160)/2,y+4,160,17),11,NSFontWeightSemibold,NSColor.secondaryLabelColor).alignment = NSTextAlignmentCenter;
    line(doc,(w+160)/2,y+12,space,1);
    return y+35;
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
        label(view,empty,NSMakeRect(0,40,width,24),14,NSFontWeightMedium,NSColor.secondaryLabelColor).alignment = NSTextAlignmentCenter;
        return 84;
    }
    if ([item isKindOfClass:NSString.class]) {
        if (view) [self divider:view text:item y:y];
        y += 35;
    } else {
        y = [self message:item in:view width:width at:y thread:thread parent:thread && row==0];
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
        view = [OTChatSurface new];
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
                     _model[@"open_thread_msg_id"] ?: @0];
    BOOL changed = ![old.firstObject isEqual:key[0]] || ![old[1] isEqual:key[1]];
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
        table.rows = rows;
        NSMutableArray *heights = [NSMutableArray arrayWithCapacity:rows.count];
        for (NSUInteger i=0; i<rows.count; i++) {
            BOOL unchanged = sameGeometry && [previousRows[i] isEqual:rows[i]];
            [heights addObject:unchanged ? table.heights[i] : @([self layoutRow:i table:table view:nil])];
        }
        if (sameGeometry && [table.heights isEqual:heights]) {
            [table enumerateAvailableRowViewsUsingBlock:^(NSTableRowView *rowView, NSInteger row) {
                OTChatSurface *view = [rowView viewAtColumn:0];
                if (!view || row<0 || row>=(NSInteger)rows.count) return;
                [self layoutRow:row table:table view:view];
                [view finish];
            }];
        } else {
            table.heights = heights;
            [table reloadData];
        }
    }
    CGFloat bottom = MAX(0,NSHeight(table.frame)-scroll.contentSize.height);
    [table scrollPoint:NSMakePoint(0,(changed || atBottom) ? bottom : MIN(oldY,bottom))];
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
            content.radius = radius;
            content.stroke = nil;
            content.needsDisplay = YES;
            return content;
        }
    }
#endif
    OTChatSurface *content = surface(_chrome,frame,NSColor.controlBackgroundColor,radius);
    content.stroke = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast ? NSColor.labelColor : NSColor.separatorColor;
    return content;
}

- (CGFloat)header:(CGFloat)width {
    BOOL channel = [_model[@"room_channel"] boolValue];
    BOOL pinned = [_model[@"room_pinned"] boolValue];
    BOOL muted = [_model[@"room_muted"] boolValue];
    NSArray *actions = @[
        @[@"Chat tabs",@"rectangle.split.3x1",@"ToggleTabsPanel"],
        @[@"Meetings",@"video",@"ToggleMeetingsPanel"],
        @[@"People",@"person.2",@"TogglePeoplePanel"]
    ];
    BOOL expanded = width >= 480;
    CGFloat groupWidth = 38 + (expanded ? 34 * actions.count : 0);
    CGFloat x = width-OTPaneInset-groupWidth;
    OTChatSurface *group = [self controlGroup:NSMakeRect(x,10,groupWidth,38) radius:19 interactive:YES];
    NSMenu *menu = [NSMenu new];
    [self item:menu title:channel ? @"Show posts" : @"Show chat" icon:@"bubble.left" event:action(@"ShowConversation",nil,nil)];
    CGFloat offset = 2;
    for (NSArray *item in actions) {
        NSArray *event = action(item[2],nil,nil);
        [self item:menu title:item[0] icon:item[1] event:event];
        if (expanded) {
            [self button:group frame:NSMakeRect(offset,2,34,34) title:item[0] icon:item[1] event:event];
            offset += 34;
        }
    }
    [menu addItem:NSMenuItem.separatorItem];
    [self item:menu title:pinned ? @"Unpin conversation" : @"Pin conversation" icon:@"pin" event:action(@"TogglePinRoom",nil,nil)];
    [self item:menu title:muted ? @"Unmute" : @"Mute" icon:@"bell.slash" event:action(@"ToggleMuteRoom",nil,nil)];
    [self item:menu title:@"Mark unread" icon:@"envelope.badge" event:action(@"MarkUnread",nil,nil)];
    [self item:menu title:@"Manage…" icon:@"gearshape" event:action(@"ToggleManagePanel",nil,nil)];
    NSButton *more = [self button:group frame:NSMakeRect(offset,2,34,34) title:@"Conversation options" icon:@"ellipsis" event:nil];
    more.action = @selector(showMenu:);
    more.menu = menu;
    avatar(_chrome,channel ? @"#" : _room[@"initials"],_model[@"room_title"],16,12,34);
    label(_chrome,_model[@"room_title"],NSMakeRect(60,8,x-66,22),16,NSFontWeightSemibold,NSColor.labelColor);
    NSMutableArray *details = [NSMutableArray array];
    if (pinned) [details addObject:@"Pinned"];
    if (muted) [details addObject:@"Muted"];
    if (!channel && [_model[@"room_presence"] length]) [details addObject:_model[@"room_presence"]];
    if ([_model[@"room_topic"] length]) [details addObject:_model[@"room_topic"]];
    if (!details.count) [details addObject:channel ? @"Posts" : @"Chat"];
    label(_chrome,[details componentsJoinedByString:@"  ·  "],NSMakeRect(60,31,x-66,18),12,NSFontWeightRegular,NSColor.secondaryLabelColor);
    CGFloat y = 57;
    line(_chrome,16,y,width-32,1);
    for (NSDictionary *msg in _model[@"messages"]) {
        if ([msg[@"pinned"] boolValue] && ![msg[@"deleted"] boolValue]) {
            OTChatSurface *pinnedGroup = [self controlGroup:NSMakeRect(14,y+6,width-28,32) radius:16 interactive:YES];
            NSButton *pin = [self button:pinnedGroup frame:NSMakeRect(12,0,width-52,32) title:msg[@"body"] icon:nil event:action(@"OpenThread",msg[@"id"],nil)];
            pin.image = [NSImage imageWithSystemSymbolName:@"pin.fill" accessibilityDescription:@"Pinned"];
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
        NSDictionary *target = findBy(_parent[@"replies"],@"id",_model[@"thread_reply_target_id"]);
        NSDictionary *quote = target ?: [_parent[@"replies"] lastObject] ?: _parent;
        label(_chrome,[NSString stringWithFormat:@"Quoting %@",quote[@"sender"]],NSMakeRect(x,y-23,w-32,18),12,NSFontWeightMedium,NSColor.secondaryLabelColor);
        if (target)
            [self button:_chrome frame:NSMakeRect(x+w-26,y-27,25,24) title:@"Clear reply target" icon:@"xmark.circle" event:action(@"SetThreadReplyTarget",@0,nil)];
        return y-30;
    }
    if (input == _edit) {
        label(_chrome,@"Editing message",NSMakeRect(x,y-23,w-88,18),12,NSFontWeightSemibold,NSColor.controlAccentColor);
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
    CGFloat pad = OTPaneInset;
    CGFloat w = width-2*pad;
    BOOL main = input == _composer;
    BOOL editing = input == _edit;
    CGFloat sendWidth = editing ? 68 : 32;
    CGFloat textWidth = w-22-(main ? 0 : sendWidth);
    NSScrollView *scroll = input.enclosingScrollView;
    scroll.hidden = NO;
    [scroll setFrameSize:NSMakeSize(textWidth,NSHeight(scroll.frame))];
    NSLayoutManager *manager = input.layoutManager;
    [manager ensureLayoutForTextContainer:input.textContainer];
    CGFloat h = MIN(92,MAX(26,ceil(NSHeight([manager usedRectForTextContainer:input.textContainer]))+8));
    CGFloat trayHeight = h+(main ? 52 : 20);
    CGFloat y = NSHeight(self.bounds)-trayHeight-pad;
    OTChatSurface *tray = [self controlGroup:NSMakeRect(x+pad,y,w,trayHeight) radius:OTPaneRadius-pad interactive:NO];
    if (self.window.firstResponder == input) tray.stroke = NSColor.controlAccentColor;
    scroll.frame = NSMakeRect(x+pad+11,y+10,textWidth,h);
    CGFloat bottom = trayHeight-38;
    if (main) {
        NSInteger priority = [_model[@"composer_importance"] integerValue];
        NSString *title = priority==2 ? @"Urgent" : priority==1 ? @"Important" : @"Normal";
        NSArray *tools = @[
            @[@"Emoji",@"face.smiling",@""],
            @[@"Attach file",@"paperclip",@"PickFile"],
            @[@"Attach image",@"photo",@"PickImage"],
            @[@"GIF",@"film",@"ToggleGifPanel"],
            @[@"Schedule a message",@"clock",@"ToggleSchedulePanel"],
            @[title,priority ? @"exclamationmark.circle.fill" : @"exclamationmark.circle",@"CycleImportance"]
        ];
        CGFloat step = MIN(34,floor((w-52)/tools.count));
        for (NSUInteger i=0;i<tools.count;i++) {
            NSArray *tool = tools[i];
            NSButton *button = [self button:tray frame:NSMakeRect(8+step*i,bottom,step,30) title:tool[0] icon:tool[1] event:action(tool[2],nil,nil)];
            if (!i) { button.action = @selector(chooseEmoji:); button.cell.representedObject = nil; }
            if (i == tools.count-1) {
                button.toolTip = [@"Change importance • " stringByAppendingString:title];
                [button setAccessibilityLabel:button.toolTip];
                if (priority) button.contentTintColor = priority==2 ? NSColor.systemRedColor : NSColor.systemOrangeColor;
                if (priority && w>=365)
                    label(tray,title,NSMakeRect(8+step*tools.count,bottom+7,100,18),12,NSFontWeightMedium,button.contentTintColor);
            }
        }
    }
    NSButton *send = [self button:tray frame:NSMakeRect(w-sendWidth-8,bottom,sendWidth,30)
                           title:editing ? @"Save" : main ? @"Send message" : @"Send reply"
                            icon:editing ? nil : @"arrow.up.circle.fill" event:action(input.submit,nil,nil)];
    send.enabled = [input.string stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length>0 && !input.hasMarkedText;
    send.contentTintColor = send.enabled ? NSColor.controlAccentColor : NSColor.disabledControlTextColor;
    if (!editing) send.image = [send.image imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:22 weight:NSFontWeightMedium]];
    return [self contextFor:input x:x+pad y:y width:w]-5;
}

- (void)textDidBeginEditing:(NSNotification *)note { _refresh = YES; self.needsLayout = YES; }
- (void)textDidEndEditing:(NSNotification *)note { _refresh = YES; self.needsLayout = YES; }

- (void)layout {
    [super layout];
    CGFloat width = NSWidth(self.bounds), height = NSHeight(self.bounds);
    if (!_model || width < 200 || height < 280) return;
    if (!_refresh && NSEqualRects(_chrome.frame,self.bounds)) return;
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
    if (!_room) {
        NSImageView *icon = [_chrome reuse:NSImageView.class];
        if (!icon) {
            icon = [NSImageView imageViewWithImage:[NSImage imageWithSystemSymbolName:@"bubble.left.and.bubble.right.fill" accessibilityDescription:@"Conversations"]];
            [_chrome addSubview:icon];
        }
        icon.contentTintColor = NSColor.controlAccentColor;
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
        CGFloat top = [self header:mainWidth];
        CGFloat bottom = [self compose:editing ? _edit : _composer x:0 width:mainWidth];
        [self timeline:_mainScroll frame:NSMakeRect(0,top,mainWidth,MAX(1,bottom-top)) thread:NO];
    }
    if (_parent) {
        CGFloat x = NSMinX(frames.thread), threadWidth = NSWidth(frames.thread);
        label(_chrome,@"Thread",NSMakeRect(x+16,9,threadWidth-76,21),16,NSFontWeightSemibold,NSColor.labelColor);
        label(_chrome,_model[@"room_title"],NSMakeRect(x+16,31,threadWidth-76,18),12,NSFontWeightRegular,NSColor.secondaryLabelColor);
        OTChatSurface *close = [self controlGroup:NSMakeRect(width-OTPaneInset-38,10,38,38) radius:19 interactive:YES];
        [self button:close frame:NSMakeRect(2,2,34,34) title:@"Close thread" icon:@"xmark" event:action(@"CloseThread",nil,nil)];
        line(_chrome,x+16,57,threadWidth-32,1);
        CGFloat bottom = [self compose:_reply x:x width:threadWidth];
        [self timeline:_threadScroll frame:NSMakeRect(x,58,threadWidth,MAX(1,bottom-58)) thread:YES];
    }
    [_chrome finish];
    if (_focusOnLayout) {
        _focusOnLayout = NO;
        [self.window makeFirstResponder:editing && !threadOnly ? _edit : _parent ? _reply : _composer];
    }
}
@end
