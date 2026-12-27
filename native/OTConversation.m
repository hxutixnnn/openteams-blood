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
    NSColor *color = OTAvatarColor(name);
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

@interface OTConversation () <NSTextViewDelegate, NSTableViewDelegate, NSTableViewDataSource, NSMenuDelegate, NSSearchFieldDelegate>
@end

@implementation OTConversation {
    OTEmit _emit;
    NSDictionary *_model, *_parent, *_room;
    OTChatSurface *_chrome;
    NSScrollView *_mainScroll, *_threadScroll;
    OTChatInput *_composer, *_reply, *_edit;
    NSDateFormatter *_dayFormat;
    BOOL _focusOnLayout, _refresh, _back, _forward;
    NSMutableDictionary *_offsets;
    NSSearchField *_find;
    NSTextField *_count;
    NSButton *_latest;
    NSView *_findBar;
    NSNumber *_pendingJump;
    NSInteger _match;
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

- (void)setSidebarHidden:(BOOL)hidden {
    if (hidden == _sidebarHidden) return;
    _sidebarHidden = hidden;
    _refresh = YES;
    self.needsLayout = YES;
}

- (void)drawRect:(NSRect)dirty {
    [NSColor.underPageBackgroundColor setFill];
    NSRectFill(self.bounds);
    if (_parent) {
        NSRect thread = conversationFrames(self.bounds,YES).thread;
        [NSColor.separatorColor setFill];
        NSRectFillUsingOperation(NSMakeRect(NSMinX(thread)-1,0,1,NSHeight(thread)),NSCompositingOperationSourceOver);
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
    BOOL editChanged = roomChanged || ![_model[@"editing_msg_id"] isEqual:model[@"editing_msg_id"]];
    BOOL threadChanged = roomChanged || ![_model[@"open_thread_msg_id"] isEqual:model[@"open_thread_msg_id"]];
    if (threadChanged || [model[@"signed_out"] boolValue]) [self closeFind];
    if ([model[@"signed_out"] boolValue]) _latest.hidden = YES;
    if (roomChanged) _pendingJump = nil;

    if ([model[@"jump_id"] unsignedLongLongValue] && ![model[@"jump_serial"] isEqual:_model[@"jump_serial"]])
        _pendingJump = model[@"jump_id"];
    BOOL hadThread = _parent != nil;
    _model = model;
    _room = findBy(model[@"rooms"], @"index", model[@"selected_room"]);
    _parent = [model[@"open_thread_msg_id"] unsignedLongLongValue] ?
        findBy(model[@"messages"], @"id", model[@"open_thread_msg_id"]) : nil;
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
    CGFloat margin = roomWidth < 430 ? OTChatMargin : 16;
    BOOL face = !thread && (!mine || channel) && roomWidth >= 400;
    CGFloat width = roomWidth-margin*2-(face?38:0);
    NSString *stamp = msg[@"time"] ?: @"";
    BOOL sent = mine && bubble && !deleted && ![msg[@"delivery_state"] integerValue];
    if (sent) stamp = [stamp stringByAppendingString:[msg[@"read"] boolValue] ? @"  ✓✓" : @"  ✓"];
    CGFloat timeWidth = MIN(95,ceil([stamp sizeWithAttributes:@{NSFontAttributeName:[NSFont systemFontOfSize:11]}].width)+5);
    BOOL rich = [msg[@"url"] length] || [msg[@"file_attachments"] count] || [msg[@"translated_body"] length] || [msg[@"attachments"] count];
    CGFloat menuWidth = !thread && !deleted ? 24 : 0;
    BOOL inlineTime = NO;
    if (bubble) {
        CGFloat natural = ceil([msg[@"body"] sizeWithAttributes:@{NSFontAttributeName:[NSFont systemFontOfSize:14]}].width);
        width = MIN(width,MIN(570,floor(roomWidth*.79)));
        CGFloat padded = natural + 32;
        inlineTime = !rich && padded+timeWidth+menuWidth+6 <= width && ![msg[@"body"] containsString:@"\n"];
        if (inlineTime) padded += timeWidth+menuWidth+6;
        CGFloat senderWidth = mine ? 0 : [msg[@"sender"] sizeWithAttributes:@{NSFontAttributeName:[NSFont systemFontOfSize:13 weight:NSFontWeightSemibold]}].width;
        CGFloat minimum = rich ? 390 : MAX(134,MIN(230,ceil(senderWidth)+26));
        width = MIN(width,MAX(minimum,padded));
    }
    CGFloat x = bubble && mine ? roomWidth-margin-width : margin+(face?38:0);
    NSColor *accent = NSColor.systemBlueColor;
    NSColor *fill = thread ? nil : NSColor.textBackgroundColor;
    if (bubble && mine) {
        BOOL dark = [_model[@"dark_mode"] boolValue];
        fill = dark ? [NSColor colorWithSRGBRed:.15 green:.31 blue:.44 alpha:1]
                    : [NSColor colorWithSRGBRed:.855 green:.965 blue:.795 alpha:1];
    }
    if (thread && selected) fill = [accent colorWithAlphaComponent:.12];
    OTChatSurface *card = surface(doc,NSMakeRect(x,y,width,50),fill,14);
    if (selected || (!thread && NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast))
        card.stroke = selected ? accent : NSColor.labelColor;
    CGFloat inner = width-22;
    CGFloat top = 8;
    if (!bubble || !mine) {
        CGFloat reserved = bubble ? 0 : timeWidth+menuWidth+36;
        label(card,msg[@"sender"],NSMakeRect(10,top,inner-reserved,18),13,NSFontWeightSemibold,
              bubble ? NSColor.linkColor : NSColor.labelColor);
        top += 19;
    }
    if (thread && !deleted && !parent && !channel) {
        [self button:card frame:NSMakeRect(width-32,4,24,24) title:@"Quote reply" icon:@"arrowshape.turn.up.left"
               event:action(@"SetThreadReplyTarget",target ? @0 : mid,nil)];
    }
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
        if (!delivery && mine && channel && !thread) [tags addObject:[msg[@"read"] boolValue] ? @"Seen" : @"Sent"];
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
    CGFloat bodyWidth = inner - (inlineTime ? timeWidth+menuWidth+6 : 0);
    top = paragraph(card,msg[@"body"],10,top,bodyWidth,14,deleted ? NSColor.secondaryLabelColor : NSColor.labelColor);
    CGFloat metaY = bubble ? (inlineTime ? top-16 : top+2) : 9;
    if (bubble && !inlineTime) top += 18;
    CGFloat trailing = thread ? 34 : menuWidth;
    NSTextField *time = label(card,stamp,NSMakeRect(width-timeWidth-trailing-8,metaY,timeWidth,16),11,
                               NSFontWeightRegular,NSColor.secondaryLabelColor);
    time.accessibilityLabel = sent ? [NSString stringWithFormat:@"%@, %@",msg[@"time"],[msg[@"read"] boolValue] ? @"Seen" : @"Sent"] : stamp;
    if (menuWidth && card) {
        NSButton *more = [self button:card frame:NSMakeRect(width-29,metaY-4,24,24)
                               title:@"Message actions" icon:@"chevron.down" event:nil];
        more.action = @selector(showMenu:);
        OTMessageMenu *menu = [OTMessageMenu new];
        menu.message = msg;
        menu.delegate = self;
        more.menu = menu;
        card.menu = menu;
    }
    if (!deleted && !thread) {
        if ([msg[@"translated_body"] length]) {
            NSString *translation = [NSString stringWithFormat:@"Translated (%@)  %@",msg[@"translated_lang"],msg[@"translated_body"]];
            top = paragraph(card,translation,12,top+6,inner,13,NSColor.secondaryLabelColor);
        }
        top = [self attachments:msg in:card y:top width:inner];
        top = [self footer:msg in:card y:top width:inner];
    }
    [card setFrameSize:NSMakeSize(width,top+8)];
    if (face) avatar(doc,msg[@"initials"],msg[@"sender"],margin,y+top-24,32);
    return y + top + 8 + (thread ? 3 : 7);
}

- (CGFloat)divider:(OTChatSurface *)doc text:(NSString *)text y:(CGFloat)y {
    CGFloat w = NSWidth(doc.bounds);
    CGFloat pill = MIN(w-20,ceil([text sizeWithAttributes:@{NSFontAttributeName:[NSFont systemFontOfSize:12 weight:NSFontWeightSemibold]}].width)+24);
    OTChatSurface *date = surface(doc,NSMakeRect(floor((w-pill)/2),y,pill,24),[NSColor.labelColor colorWithAlphaComponent:.08],12);
    label(date,text,NSMakeRect(4,4,pill-8,17),12,NSFontWeightSemibold,NSColor.secondaryLabelColor).alignment = NSTextAlignmentCenter;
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
    if (view) {
        BOOL hit = [item isKindOfClass:NSDictionary.class] && [item[@"id"] isEqual:table.highlight];
        view.fill = hit ? [NSColor.systemYellowColor colorWithAlphaComponent:0.25] : nil;
        view.needsDisplay = YES;
    }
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
                     _model[@"open_thread_msg_id"] ?: @0, _model[@"dark_mode"] ?: @NO,
                     _model[@"reaction_keys"] ?: @[], _model[@"custom_emojis"] ?: @[],
                     _model[@"custom_emoji_notice"] ?: @""];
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
    if (!thread && table.rows.count && table.rows.firstObject != NSNull.null) {
        CGFloat used = NSMaxY([table rectOfRow:table.rows.count-1]);
        if (used > 0 && used < NSHeight(frame))
            scroll.frame = NSMakeRect(NSMinX(frame),NSMaxY(frame)-used,NSWidth(frame),used);
    }
    CGFloat bottom = MAX(0,NSHeight(table.frame)-scroll.contentSize.height);
    CGFloat position = changed ? (_offsets[place] ? [_offsets[place] doubleValue] : bottom) : (atBottom ? bottom : oldY);
    [table scrollPoint:NSMakePoint(0,MIN(position,bottom))];
}

- (NSScrollView *)activeScroll { return _parent ? _threadScroll : _mainScroll; }
- (void)scrolled:(NSNotification *)notification {
    NSScrollView *scroll = self.activeScroll;
    _latest.hidden = !_room || scroll.hidden || NSMaxY(scroll.documentVisibleRect) >= NSHeight([scroll.documentView frame])-42;
}
- (void)scrollToLatest {
    OTTimeline *table = self.activeScroll.documentView;
    if (table.numberOfRows) [table scrollRowToVisible:table.numberOfRows-1];
    [self highlight:nil];
}
- (void)updateHistoryBack:(BOOL)back forward:(BOOL)forward {
    if (_back == back && _forward == forward) return;
    _back = back;
    _forward = forward;
    self.needsLayout = _refresh = YES;
}
- (void)highlight:(NSNumber *)mid {
    OTTimeline *table = self.activeScroll.documentView;
    table.highlight = mid;
    if (mid) {
        NSInteger row = 0;
        for (id item in table.rows) {
            if ([item isKindOfClass:NSDictionary.class] && [item[@"id"] isEqual:mid]) {
                [table scrollRowToVisible:row];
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
    CGFloat left = _sidebarHidden ? 132 : OTChatMargin;
    if (!_sidebarHidden && (_back || _forward)) {
        OTChatSurface *nav = [self controlGroup:NSMakeRect(left,10,66,40) radius:20 interactive:YES];
        [self button:nav frame:NSMakeRect(1,2,32,36) title:@"Back" icon:@"chevron.left" event:action(@"Back",nil,nil)].enabled = _back;
        [self button:nav frame:NSMakeRect(33,2,32,36) title:@"Forward" icon:@"chevron.right" event:action(@"ForwardHistory",nil,nil)].enabled = _forward;
        left += 74;
    }
    CGFloat x = width-88;
    OTChatSurface *group = [self controlGroup:NSMakeRect(x,10,78,40) radius:20 interactive:YES];
    [self button:group frame:NSMakeRect(3,2,36,36) title:@"Find in chat" icon:@"magnifyingglass" event:action(@"Find",nil,nil)];
    NSMenu *menu = [NSMenu new];
    NSArray *actions = @[
        @[@"Conversation info",@"info.circle",@"ToggleInfoPanel"],
        @[@"Search Teams",@"magnifyingglass",@"OpenSearch"],
        @[@"New chat",@"square.and.pencil",@"OpenNewChat"],
        @[@"Chat tabs",@"rectangle.split.3x1",@"ToggleTabsPanel"],
        @[@"Meetings",@"video",@"ToggleMeetingsPanel"],
        @[@"People",@"person.2",@"TogglePeoplePanel"],
        @[@"Saved messages",@"bookmark",@"ToggleSavedPanel"],
        @[@"Account",@"person.crop.circle",@"ToggleStatusPanel"],
        @[@"Switch appearance",@"circle.lefthalf.filled",@"ToggleTheme"],
        @[@"Toggle sidebar",@"sidebar.left",@"ToggleSidebar"]
    ];
    for (NSArray *item in actions) if (!channel || ![item[2] isEqual:@"ToggleTabsPanel"])
        [self item:menu title:item[0] icon:item[1] event:action(item[2],nil,nil)];
    [menu addItem:NSMenuItem.separatorItem];
    [self item:menu title:pinned ? @"Unpin conversation" : @"Pin conversation" icon:@"pin" event:action(@"TogglePinRoom",nil,nil)];
    [self item:menu title:muted ? @"Unmute" : @"Mute" icon:@"bell.slash" event:action(@"ToggleMuteRoom",nil,nil)];
    [self item:menu title:@"Mark unread" icon:@"envelope.badge" event:action(@"MarkUnread",nil,nil)];
    [self item:menu title:@"Manage…" icon:@"gearshape" event:action(@"ToggleManagePanel",nil,nil)];
    NSButton *more = [self button:group frame:NSMakeRect(39,2,36,36) title:@"Conversation options" icon:@"ellipsis" event:nil];
    more.action = @selector(showMenu:);
    more.menu = menu;
    NSMutableArray *details = [NSMutableArray array];
    if (pinned) [details addObject:@"Pinned"];
    if (muted) [details addObject:@"Muted"];
    if (!channel && [_model[@"room_presence"] length]) [details addObject:_model[@"room_presence"]];
    if ([_model[@"room_topic"] length]) [details addObject:_model[@"room_topic"]];
    if (!details.count) [details addObject:channel ? @"Posts" : @"Chat"];
    NSString *subtitle = [details componentsJoinedByString:@"  ·  "];
    NSFont *font = [NSFont systemFontOfSize:14 weight:NSFontWeightSemibold];
    CGFloat text = MAX([_model[@"room_title"] sizeWithAttributes:@{NSFontAttributeName:font}].width,
                       [subtitle sizeWithAttributes:@{NSFontAttributeName:[NSFont systemFontOfSize:11]}].width);
    CGFloat titleWidth = MIN(x-left-8,MIN(350,MAX(170,ceil(text)+74)));
    OTChatSurface *title = [self controlGroup:NSMakeRect(left,8,titleWidth,44) radius:22 interactive:NO];
    avatar(title,channel ? @"#" : _room[@"initials"],_model[@"room_title"],5,5,34);
    label(title,_model[@"room_title"],NSMakeRect(45,4,titleWidth-56,18),14,NSFontWeightSemibold,NSColor.labelColor);
    label(title,subtitle,NSMakeRect(45,22,titleWidth-56,16),11,NSFontWeightRegular,NSColor.secondaryLabelColor);
    NSButton *info = [self button:title frame:NSMakeRect(0,0,titleWidth,44) title:@"" icon:nil event:action(@"ToggleInfoPanel",nil,nil)];
    info.accessibilityLabel = info.toolTip = @"Conversation info";
    CGFloat y = 59;
    for (NSDictionary *msg in _model[@"messages"]) {
        if ([msg[@"pinned"] boolValue] && ![msg[@"deleted"] boolValue]) {
            OTChatSurface *pinnedGroup = [self controlGroup:NSMakeRect(14,y+6,width-28,32) radius:16 interactive:YES];
            NSButton *pin = [self button:pinnedGroup frame:NSMakeRect(12,0,width-52,32) title:msg[@"body"] icon:nil event:action(@"RevealMessage",msg[@"id"],nil)];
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
    OTChatSurface *tray = [self controlGroup:NSMakeRect(left,y,w,trayHeight) radius:22 interactive:NO];
    if (self.window.firstResponder == input) tray.stroke = NSColor.controlAccentColor;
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
        OTChatSurface *group = [self controlGroup:NSMakeRect(x+pad,bottom,44,44) radius:22 interactive:YES];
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
    OTChatSurface *sendGroup = [self controlGroup:NSMakeRect(sendX,bottom,sendWidth,44) radius:22 interactive:YES];
    NSButton *send = [self button:sendGroup frame:NSMakeRect(0,0,sendWidth,44)
                           title:editing ? @"Save" : main ? @"Send message" : @"Send reply"
                            icon:editing ? nil : @"arrow.up.circle.fill" event:action(input.submit,nil,nil)];
    send.enabled = [input.string stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length>0 && !input.hasMarkedText;
    send.contentTintColor = send.enabled ? NSColor.controlAccentColor : NSColor.disabledControlTextColor;
    if (!editing) send.image = [send.image imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:31 weight:NSFontWeightMedium]];
    return [self contextFor:input x:x+pad y:y width:width-2*pad]-5;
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
    if (_sidebarHidden) {
        OTChatSurface *back = [self controlGroup:NSMakeRect(84,10,40,40) radius:20 interactive:YES];
        [self button:back frame:NSMakeRect(0,0,40,40) title:@"Show chats" icon:@"chevron.left" event:action(@"ToggleSidebar",nil,nil)];
    }
    if (!_room) {
        _latest.hidden = YES;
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
        if (_findBar && !_parent) {
            _findBar.frame = NSMakeRect(12,top,mainWidth-24,38);
            top += 42;
        }
        CGFloat bottom = [self compose:editing ? _edit : _composer x:0 width:mainWidth];
        [self timeline:_mainScroll frame:NSMakeRect(0,top,mainWidth,MAX(1,bottom-top)) thread:NO];
    }
    if (_parent) {
        CGFloat x = NSMinX(frames.thread), threadWidth = NSWidth(frames.thread);
        CGFloat left = threadOnly && _sidebarHidden ? 132 : x+10;
        CGFloat w = MIN(230,width-left-62);
        OTChatSurface *heading = [self controlGroup:NSMakeRect(left,8,w,44) radius:22 interactive:NO];
        label(heading,@"Thread",NSMakeRect(16,4,w-32,18),14,NSFontWeightSemibold,NSColor.labelColor);
        label(heading,_model[@"room_title"],NSMakeRect(16,22,w-32,16),11,NSFontWeightRegular,NSColor.secondaryLabelColor);
        OTChatSurface *close = [self controlGroup:NSMakeRect(width-50,10,40,40) radius:20 interactive:YES];
        [self button:close frame:NSMakeRect(2,2,36,36) title:@"Close thread" icon:@"xmark" event:action(@"CloseThread",nil,nil)];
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
    _latest.bezelStyle = NSBezelStyleCircular;
#if __MAC_OS_X_VERSION_MAX_ALLOWED >= 260000
    if (@available(macOS 26.0,*)) {
        if (OTUseGlass()) _latest.bezelStyle = NSBezelStyleGlass;
        _latest.borderShape = NSControlBorderShapeCircle;
    }
#endif
    if (_pendingJump) {
        [self highlight:_pendingJump];
        _pendingJump = nil;
    }
    [self scrolled:nil];
    if (_focusOnLayout && !_findBar && ![_model[@"panel"] length]) {
        _focusOnLayout = NO;
        [self.window makeFirstResponder:editing && !threadOnly ? _edit : _parent ? _reply : _composer];
    }
}
@end
