#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>

static const CGFloat OTFilterHeight = 28;
static const CGFloat OTRoomHeight = 60;
static const CGFloat OTTabHeight = 50;
static const CGFloat OTTabInset = 10;
static const CGFloat OTSidebarInset = 5;
static const CGFloat OTEdgeFade = 22;
static const CGFloat OTTitleSize = 16;
static const CGFloat OTTitlebarHeight = 52;
static const CGFloat OTActionRadius = 22;
static const CGFloat OTChatMargin = 10;

static inline CGFloat OTWindowControlsInset(NSView *view) {
    if (view.window.styleMask & NSWindowStyleMaskFullScreen) return 0;
    NSButton *zoom = [view.window standardWindowButton:NSWindowZoomButton];
    if (!zoom || zoom.window != view.window || zoom.hiddenOrHasHiddenAncestor) return 0;
    NSRect button = [view convertRect:zoom.bounds fromView:zoom];
    return NSIntersectsRect(button,view.bounds) ? NSMaxX(button)+14 : 0;
}

static inline NSRect OTBackButtonFrame(NSView *view) {
    CGFloat left = MAX(OTChatMargin,OTWindowControlsInset(view));
    return NSMakeRect(left,(OTTitlebarHeight-40)/2,40,40);
}

static inline NSColor *OTRGB(unsigned rgb) {
    return [NSColor colorWithSRGBRed:(rgb>>16)/255. green:((rgb>>8)&255)/255. blue:(rgb&255)/255. alpha:1];
}
static inline NSColor *OTColor(unsigned light, unsigned dark) {
    return [NSColor colorWithName:nil dynamicProvider:^NSColor *(NSAppearance *appearance) {
        BOOL night = [[appearance bestMatchFromAppearancesWithNames:@[NSAppearanceNameAqua,NSAppearanceNameDarkAqua]] isEqual:NSAppearanceNameDarkAqua];
        return OTRGB(night ? dark : light);
    }];
}
static inline NSFont *OTTabularFont(CGFloat size, NSFontWeight weight) {
    return [NSFont monospacedDigitSystemFontOfSize:size weight:weight];
}
static inline BOOL OTIsDarkAppearance(NSAppearance *appearance) {
    NSAppearance *effective = appearance ?: NSAppearance.currentDrawingAppearance;
    return [[effective bestMatchFromAppearancesWithNames:@[NSAppearanceNameAqua,NSAppearanceNameDarkAqua]] isEqual:NSAppearanceNameDarkAqua];
}
static inline NSColor *OTAccent(void) { return OTColor(0x404FC0,0xB5BFFF); }
static inline NSColor *OTSelection(void) { return OTColor(0x495BC3,0x4E62CC); }
static inline NSColor *OTCanvas(void) { return OTColor(0xF2F4F8,0x141722); }
static inline NSColor *OTSidebarColor(void) { return OTColor(0xFFFFFF,0x1F2432); }
static inline NSColor *OTControlFill(void) { return OTColor(0xFFFFFF,0x262D3F); }
static inline NSColor *OTControlStroke(void) {
    if (NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast) return NSColor.labelColor;
    return [NSColor colorWithName:nil dynamicProvider:^NSColor *(NSAppearance *appearance) {
        return [OTRGB(OTIsDarkAppearance(appearance) ? 0xDCE6FF : 0x1E2942)
            colorWithAlphaComponent:OTIsDarkAppearance(appearance) ? 0.11 : 0.10];
    }];
}
static inline NSColor *OTHoverFill(void) {
    return [NSColor colorWithName:nil dynamicProvider:^NSColor *(NSAppearance *appearance) {
        return [OTRGB(OTIsDarkAppearance(appearance) ? 0xE6ECFF : 0x1D2742)
            colorWithAlphaComponent:OTIsDarkAppearance(appearance) ? 0.075 : 0.05];
    }];
}
static inline NSColor *OTGlassFill(void) { return [OTColor(0xFFFFFF,0x394769) colorWithAlphaComponent:.34]; }
static inline NSColor *OTGlassEdge(void) { return [NSColor.whiteColor colorWithAlphaComponent:.12]; }
static inline NSColor *OTSecondary(void) {
    return NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast
        ? NSColor.labelColor : OTColor(0x5A637A,0xAEB6CA);
}

static inline BOOL OTMotionEnabled(void) {
    return !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
}

static inline void OTApplyMotion(NSView *view, CGFloat distance, BOOL selection, BOOL enabled) {
    if (!view.window || view.hidden || view.inLiveResize || !enabled) {
        [view.layer removeAnimationForKey:@"ot.navigation"];
        return;
    }
    view.wantsLayer = YES;
    CAMediaTimingFunction *curve = [CAMediaTimingFunction functionWithControlPoints:0.2 :0.8 :0.2 :1];
    CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
    fade.fromValue = @0.88;
    fade.toValue = @1;
    fade.duration = 0.13;
    if (!selection && distance == 0) {
        fade.timingFunction = curve;
        [view.layer addAnimation:fade forKey:@"ot.navigation"];
        return;
    }
    CABasicAnimation *slide = [CABasicAnimation animationWithKeyPath:@"transform.translation.x"];
    slide.additive = YES;
    slide.fromValue = @(selection ? distance : distance * .4);
    slide.toValue = @0;
    slide.duration = selection ? 0.16 : 0.17;
    CAAnimationGroup *group = [CAAnimationGroup animation];
    group.animations = selection ? @[slide] : @[slide,fade];
    group.duration = slide.duration;
    group.timingFunction = curve;
    [view.layer addAnimation:group forKey:@"ot.navigation"];
}

static inline void OTTransition(NSView *view, CGFloat distance, BOOL selection) {
    OTApplyMotion(view,distance,selection,OTMotionEnabled());
}

@interface OTGlassBackground : NSView
@end

static inline NSColor *OTChevronTint(void) {
    return [NSColor colorWithName:nil dynamicProvider:^NSColor *(NSAppearance *appearance) {
        return [OTRGB(OTIsDarkAppearance(appearance) ? 0xC2CBE2 : 0x5A637A)
            colorWithAlphaComponent:OTIsDarkAppearance(appearance) ? 0.78 : 0.72];
    }];
}

@interface OTAvatar : NSView
@property BOOL selectedRing;
- (void)configure:(NSString *)name initials:(NSString *)initials channel:(BOOL)channel;
- (void)configure:(NSString *)name initials:(NSString *)initials channel:(BOOL)channel userID:(NSString *)userID;
@end

static inline BOOL OTIsASCIIHexChar(unichar c) {
    return (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F');
}

static inline BOOL OTIsUUIDAt(NSString *s, NSUInteger start) {
    if (start + 36 > s.length) return NO;
    if (start + 36 < s.length) {
        unichar next = [s characterAtIndex:start + 36];
        if ((next >= '0' && next <= '9') || (next >= 'a' && next <= 'z') || (next >= 'A' && next <= 'Z') || next == '-') return NO;
    }
    for (NSUInteger i = 0; i < 36; i++) {
        unichar c = [s characterAtIndex:start + i];
        if (i == 8 || i == 13 || i == 18 || i == 23) {
            if (c != '-') return NO;
        } else if (!OTIsASCIIHexChar(c)) {
            return NO;
        }
    }
    return YES;
}

static inline NSString *OTNormalizedUUID(NSString *raw) {
    if (![raw isKindOfClass:NSString.class]) return nil;
    NSString *trimmed = [[raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] lowercaseString];
    if (!trimmed.length) return nil;
    NSString *marker = @"8:orgid:";
    NSRange hit = [trimmed rangeOfString:marker];
    while (hit.location != NSNotFound) {
        NSUInteger start = NSMaxRange(hit);
        if (OTIsUUIDAt(trimmed, start)) return [trimmed substringWithRange:NSMakeRange(start, 36)];
        NSUInteger next = start;
        if (next >= trimmed.length) break;
        hit = [trimmed rangeOfString:marker options:0 range:NSMakeRange(next, trimmed.length - next)];
    }
    if (trimmed.length == 36 && OTIsUUIDAt(trimmed, 0)) return trimmed;
    return nil;
}

static inline NSString *OTAvatarPhotoURL(NSString *userID) {
    NSString *uuid = OTNormalizedUUID(userID);
    if (!uuid.length) return nil;
    return [NSString stringWithFormat:@"https://graph.microsoft.com/v1.0/users/%@/photos/96x96/$value", uuid];
}

static inline BOOL OTIsGraphAvatarURL(NSString *raw) {
    if (![raw isKindOfClass:NSString.class]) return NO;
    NSString *prefix = @"https://graph.microsoft.com/v1.0/users/";
    NSString *suffix = @"/photos/96x96/$value";
    if (![raw hasPrefix:prefix] || ![raw hasSuffix:suffix]) return NO;
    if (raw.length != prefix.length + 36 + suffix.length) return NO;
    NSString *mid = [raw substringWithRange:NSMakeRange(prefix.length, 36)];
    return OTIsUUIDAt(mid, 0) && [mid isEqualToString:mid.lowercaseString];
}

@interface OTPresenceBadge : NSView
@property(nonatomic,copy) NSString *availability;
@property(nonatomic) BOOL selectedRow;
@property(nonatomic,strong) NSColor *ringColor;
@end

static inline BOOL OTPresenceKnown(NSString *availability) {
    return [@[@"Available",@"AvailableIdle",@"Busy",@"BusyIdle",@"DoNotDisturb",@"Away",@"BeRightBack"] containsObject:availability ?: @""];
}

static inline NSString *OTPresenceDisplayName(NSString *availability) {
    if (![availability isKindOfClass:NSString.class] || !availability.length) return @"";
    if ([availability isEqual:@"Available"] || [availability isEqual:@"AvailableIdle"]) return @"Available";
    if ([availability isEqual:@"Busy"] || [availability isEqual:@"BusyIdle"]) return @"Busy";
    if ([availability isEqual:@"DoNotDisturb"]) return @"Do not disturb";
    if ([availability isEqual:@"Away"]) return @"Away";
    if ([availability isEqual:@"BeRightBack"]) return @"Be right back";
    if ([availability isEqual:@"Offline"] || [availability isEqual:@"PresenceUnknown"]) return @"Offline";
    return availability;
}

static inline BOOL OTIsMarkdownWordChar(unichar c) {
    return [NSCharacterSet.alphanumericCharacterSet characterIsMember:c] || c == '_';
}

static inline void OTParseInlineMarkdown(NSString *input, NSString **outPlain, NSArray<NSDictionary *> **outSpans) {
    NSMutableString *plain = [NSMutableString stringWithCapacity:input.length];
    NSMutableArray<NSDictionary *> *spans = [NSMutableArray array];
    NSUInteger len = input.length;
    NSUInteger i = 0;
    while (i < len) {
        unichar c = [input characterAtIndex:i];
        if (c == '`') {
            NSRange search = NSMakeRange(i + 1, len - (i + 1));
            NSRange close = [input rangeOfString:@"`" options:0 range:search];
            NSRange nl = [input rangeOfString:@"\n" options:0 range:search];
            if (close.location != NSNotFound && (nl.location == NSNotFound || close.location < nl.location) && close.location > i + 1) {
                NSString *inner = [input substringWithRange:NSMakeRange(i + 1, close.location - (i + 1))];
                NSUInteger start = plain.length;
                [plain appendString:inner];
                [spans addObject:@{@"kind": @"code", @"loc": @(start), @"len": @(inner.length)}];
                i = close.location + 1;
                continue;
            }
        } else if (c == '*' && i + 2 < len && [input characterAtIndex:i + 1] == '*' && [input characterAtIndex:i + 2] == '*') {
            if (i + 3 < len && ![NSCharacterSet.whitespaceAndNewlineCharacterSet characterIsMember:[input characterAtIndex:i + 3]]) {
                NSRange search = NSMakeRange(i + 3, len - (i + 3));
                NSRange close = [input rangeOfString:@"***" options:0 range:search];
                NSRange nl = [input rangeOfString:@"\n" options:0 range:search];
                if (close.location != NSNotFound && (nl.location == NSNotFound || close.location < nl.location) && close.location > i + 3) {
                    unichar prevClose = [input characterAtIndex:close.location - 1];
                    if (![NSCharacterSet.whitespaceAndNewlineCharacterSet characterIsMember:prevClose]) {
                        NSString *inner = [input substringWithRange:NSMakeRange(i + 3, close.location - (i + 3))];
                        NSUInteger start = plain.length;
                        [plain appendString:inner];
                        [spans addObject:@{@"kind": @"bolditalic", @"loc": @(start), @"len": @(inner.length)}];
                        i = close.location + 3;
                        continue;
                    }
                }
            }
        } else if ((c == '*' || c == '~') && i + 1 < len && [input characterAtIndex:i + 1] == c) {
            NSString *delim = (c == '*') ? @"**" : @"~~";
            NSString *kind = (c == '*') ? @"bold" : @"strike";
            if (i + 2 < len && ![NSCharacterSet.whitespaceAndNewlineCharacterSet characterIsMember:[input characterAtIndex:i + 2]]) {
                NSRange search = NSMakeRange(i + 2, len - (i + 2));
                NSRange close = [input rangeOfString:delim options:0 range:search];
                NSRange nl = [input rangeOfString:@"\n" options:0 range:search];
                if (close.location != NSNotFound && (nl.location == NSNotFound || close.location < nl.location) && close.location > i + 2) {
                    unichar prevClose = [input characterAtIndex:close.location - 1];
                    if (![NSCharacterSet.whitespaceAndNewlineCharacterSet characterIsMember:prevClose]) {
                        NSString *inner = [input substringWithRange:NSMakeRange(i + 2, close.location - (i + 2))];
                        NSUInteger start = plain.length;
                        [plain appendString:inner];
                        [spans addObject:@{@"kind": kind, @"loc": @(start), @"len": @(inner.length)}];
                        i = close.location + 2;
                        continue;
                    }
                }
            }
        } else if (c == '*' && i + 1 < len) {
            unichar next = [input characterAtIndex:i + 1];
            BOOL okBefore = (i == 0) || !OTIsMarkdownWordChar([input characterAtIndex:i - 1]);
            BOOL okAfterOpen = next != '*' && ![NSCharacterSet.whitespaceAndNewlineCharacterSet characterIsMember:next];
            if (okBefore && okAfterOpen) {
                NSUInteger j = i + 1;
                NSUInteger closeIdx = NSNotFound;
                while (j < len) {
                    unichar ch = [input characterAtIndex:j];
                    if (ch == '\n') break;
                    if (ch == '*') {
                        BOOL doubleStar = (j + 1 < len && [input characterAtIndex:j + 1] == '*');
                        BOOL prevIsWS = [NSCharacterSet.whitespaceAndNewlineCharacterSet characterIsMember:[input characterAtIndex:j - 1]];
                        BOOL okAfterClose = (j + 1 == len) || !OTIsMarkdownWordChar([input characterAtIndex:j + 1]);
                        if (!doubleStar && !prevIsWS && okAfterClose && j > i + 1) {
                            closeIdx = j;
                            break;
                        }
                    }
                    j++;
                }
                if (closeIdx != NSNotFound) {
                    NSString *inner = [input substringWithRange:NSMakeRange(i + 1, closeIdx - (i + 1))];
                    NSUInteger start = plain.length;
                    [plain appendString:inner];
                    [spans addObject:@{@"kind": @"italic", @"loc": @(start), @"len": @(inner.length)}];
                    i = closeIdx + 1;
                    continue;
                }
            }
        }
        [plain appendString:[input substringWithRange:NSMakeRange(i, 1)]];
        i++;
    }
    *outPlain = plain;
    *outSpans = spans;
}

static inline NSString *OTStripMarkdownSummary(NSString *raw) {
    if (![raw isKindOfClass:NSString.class] || !raw.length) return @"";
    NSArray<NSString *> *lines = [raw componentsSeparatedByString:@"\n"];
    NSMutableArray<NSString *> *cleanLines = [NSMutableArray array];
    for (NSString *line in lines) {
        NSString *t = [line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if (!t.length || [t hasPrefix:@"```"]) continue;
        if ([t hasPrefix:@"> "]) t = [t substringFromIndex:2];
        [cleanLines addObject:t];
    }
    NSString *joined = [cleanLines componentsJoinedByString:@" "];
    NSString *plain = joined;
    NSArray<NSDictionary *> *spans = @[];
    if ([joined containsString:@"`"] || [joined containsString:@"*"] || [joined containsString:@"~~"]) {
        OTParseInlineMarkdown(joined, &plain, &spans);
    }
    return [plain stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}

extern NSNotificationName const OTMediaDidUpdateNotification;

static inline BOOL OTSafeHTTPSURLBase(NSString *raw, NSURLComponents **outComponents) {
    if (![raw isKindOfClass:NSString.class] || ![raw hasPrefix:@"https://"] || raw.length > 8192) return NO;
    if (raw.length > 8 && [raw characterAtIndex:8] == '@') return NO;
    NSMutableCharacterSet *invalid = [NSCharacterSet.whitespaceAndNewlineCharacterSet mutableCopy];
    [invalid formUnionWithCharacterSet:NSCharacterSet.controlCharacterSet];
    [invalid addCharactersInString:@"#\"'<>\\`"];
    if ([raw rangeOfCharacterFromSet:invalid].location != NSNotFound) return NO;
    NSURLComponents *components = [NSURLComponents componentsWithString:raw];
    if (!components.host.length || components.user || components.password || components.port || components.fragment) return NO;
    NSString *host = components.host.lowercaseString;
    if ([host hasPrefix:@"."] || [host containsString:@".."]) return NO;
    for (NSUInteger i = 0; i < host.length; i++) {
        unichar c = [host characterAtIndex:i];
        BOOL ok = (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '-' || c == '.';
        if (!ok) return NO;
    }
    if (outComponents) *outComponents = components;
    return YES;
}

static inline BOOL OTPublicMediaURL(NSString *raw) {
    NSURLComponents *components = nil;
    if (!OTSafeHTTPSURLBase(raw, &components)) return NO;
    NSString *host = components.host.lowercaseString;
    if ([host hasSuffix:@".teams.cdn.office.net"] && host.length > @".teams.cdn.office.net".length) return YES;
    if ([host hasPrefix:@"media"] && [host hasSuffix:@".giphy.com"]) {
        NSUInteger midLen = host.length - @"media".length - @".giphy.com".length;
        NSString *mid = [host substringWithRange:NSMakeRange(@"media".length, midLen)];
        BOOL digits = YES;
        for (NSUInteger i = 0; i < mid.length; i++) {
            unichar c = [mid characterAtIndex:i];
            if (c < '0' || c > '9') { digits = NO; break; }
        }
        if (digits) {
            NSString *path = components.path.lowercaseString;
            return [path hasSuffix:@".gif"] || [path hasSuffix:@".webp"];
        }
    }
    return NO;
}

static inline BOOL OTSkypeMediaURL(NSString *raw) {
    NSURLComponents *components = nil;
    if (!OTSafeHTTPSURLBase(raw, &components)) return NO;
    NSString *host = components.host.lowercaseString;
    BOOL validHost = [host isEqualToString:@"asyncgw.teams.microsoft.com"]
        || ([host hasSuffix:@".asyncgw.teams.microsoft.com"] && host.length > @".asyncgw.teams.microsoft.com".length)
        || ([host hasSuffix:@".asm.skype.com"] && host.length > @".asm.skype.com".length);
    if (!validHost) return NO;
    NSString *path = components.path ?: @"";
    return [path hasPrefix:@"/v1/objects/"] || [path containsString:@"/views/"];
}

static inline BOOL OTInlineMediaURL(NSString *raw) {
    return OTPublicMediaURL(raw) || OTSkypeMediaURL(raw);
}

static inline NSString *OTFullsizeImageURL(NSString *raw) {
    if (![raw isKindOfClass:NSString.class] || !raw.length) return @"";
    NSUInteger end = raw.length;
    NSUInteger start = 0;
    for (NSUInteger i = 0; i < raw.length; i++) {
        unichar ch = [raw characterAtIndex:i];
        if (ch == '?' || ch == '#') {
            end = i;
            break;
        }
        if (ch == '/' && i + 7 <= raw.length && [[raw substringWithRange:NSMakeRange(i, 7)] isEqualToString:@"/views/"]) {
            start = i + 7;
        }
    }
    if (start == 0) return raw;
    NSString *prefix = [raw substringToIndex:end];
    NSString *view = [prefix hasSuffix:@"_anim"] ? @"imgpsh_fullsize_anim" : @"imgpsh_fullsize";
    return [NSString stringWithFormat:@"%@%@%@", [raw substringToIndex:start], view, [raw substringFromIndex:end]];
}

static inline BOOL OTIsImageFileName(NSString *name) {
    if (![name isKindOfClass:NSString.class] || !name.length) return NO;
    NSString *ext = name.pathExtension.lowercaseString;
    return [@[@"png", @"jpg", @"jpeg", @"gif", @"webp"] containsObject:ext];
}

static inline NSString *OTSharePointGraphImageURL(NSString *name, NSString *raw) {
    if (!OTIsImageFileName(name)) return nil;
    NSURLComponents *components = nil;
    if (!OTSafeHTTPSURLBase(raw, &components)) return nil;
    if ([raw hasPrefix:@"https://graph.microsoft.com/"]) return raw;
    NSString *host = components.host.lowercaseString;
    NSString *suffix = @".sharepoint.com";
    if (![host hasSuffix:suffix] || host.length <= suffix.length || components.path.length <= 1) return nil;
    NSString *tenant = [host substringToIndex:host.length - suffix.length];
    for (NSUInteger i = 0; i < tenant.length; i++) {
        unichar c = [tenant characterAtIndex:i];
        BOOL ok = (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '-';
        if (!ok) return nil;
    }
    NSData *rawData = [raw dataUsingEncoding:NSUTF8StringEncoding];
    if (!rawData.length) return nil;
    NSString *encoded = [rawData base64EncodedStringWithOptions:0];
    encoded = [encoded stringByReplacingOccurrencesOfString:@"=" withString:@""];
    encoded = [encoded stringByReplacingOccurrencesOfString:@"/" withString:@"_"];
    encoded = [encoded stringByReplacingOccurrencesOfString:@"+" withString:@"-"];
    return [NSString stringWithFormat:@"https://graph.microsoft.com/v1.0/shares/u!%@/driveItem/content", encoded];
}

static inline NSArray<NSString *> *OTMessageInlineImages(NSDictionary *msg) {
    if (![msg isKindOfClass:NSDictionary.class]) return @[];
    NSMutableArray<NSString *> *urls = [NSMutableArray array];
    NSArray *explicitURLs = msg[@"image_urls"];
    if ([explicitURLs isKindOfClass:NSArray.class]) {
        for (NSString *candidate in explicitURLs) {
            if (OTInlineMediaURL(candidate) && ![urls containsObject:candidate] && urls.count < 8) {
                [urls addObject:candidate];
            }
        }
    }
    if (!urls.count) {
        NSDictionary *preview = msg[@"link_preview"];
        BOOL hasCard = [preview isKindOfClass:NSDictionary.class] && [preview[@"url"] length] > 0;
        NSString *fallback = msg[@"url"];
        if (!hasCard && OTInlineMediaURL(fallback)) {
            [urls addObject:fallback];
        }
    }
    return urls;
}

@interface OTMediaStore : NSObject
+ (instancetype)shared;
- (void)setAccount:(NSString *)account
    directoryToken:(NSString *)dirToken
    messagingToken:(NSString *)msgToken
        graphToken:(NSString *)graphToken;
- (BOOL)hasAuthForURL:(NSString *)url graphImage:(BOOL)graphImage;
- (NSImage *)cachedImageForURL:(NSString *)url;
- (NSData *)cachedDataForURL:(NSString *)url;
- (BOOL)isLoadingURL:(NSString *)url;
- (BOOL)didFailURL:(NSString *)url;
- (void)loadURL:(NSString *)url graphURL:(NSString *)graphURL forceRetry:(BOOL)forceRetry;
- (void)loadAvatarURL:(NSString *)url;
- (void)loadPublicImage:(NSString *)raw into:(NSImageView *)target;
- (void)seedImage:(NSImage *)image data:(NSData *)data forURL:(NSString *)url;
- (void)setTestEndpointBase:(NSString *)base;
- (void)resetForTesting;
@end

void ot_app_set_media_auth(const char *account, const char *dir_token, const char *msg_token, const char *graph_token);

static inline void OTLoadPublicImage(NSString *raw, NSImageView *target) {
    [OTMediaStore.shared loadPublicImage:raw into:target];
}

static inline BOOL OTUseGlass(void) {
#if __MAC_OS_X_VERSION_MAX_ALLOWED >= 260000
    if (@available(macOS 26.0, *)) {
        NSWorkspace *workspace = NSWorkspace.sharedWorkspace;
        return !workspace.accessibilityDisplayShouldIncreaseContrast && !workspace.accessibilityDisplayShouldReduceTransparency;
    }
#endif
    return NO;
}

static inline void OTStyleCircle(NSButton *button, BOOL glass) {
    BOOL liveGlass = NO;
#if __MAC_OS_X_VERSION_MAX_ALLOWED >= 260000
    if (@available(macOS 26.0,*)) {
        liveGlass = glass && NSApp.activationPolicy != NSApplicationActivationPolicyProhibited;
        if (button.borderShape != NSControlBorderShapeCircle) button.borderShape = NSControlBorderShapeCircle;
    }
#endif
    if (liveGlass) {
        button.bordered = YES;
        if (button.bezelStyle != NSBezelStyleGlass) button.bezelStyle = NSBezelStyleGlass;
        button.layer.backgroundColor = nil;
        button.layer.borderWidth = 0;
        button.layer.borderColor = nil;
        return;
    }
    button.bordered = NO;
    button.wantsLayer = YES;
    button.layer.masksToBounds = YES;
    [button.effectiveAppearance performAsCurrentDrawingAppearance:^{
        button.layer.cornerRadius = MIN(NSWidth(button.bounds),NSHeight(button.bounds))/2;
        button.layer.backgroundColor = OTColor(0xFFFFFF,0x2B3347).CGColor;
        button.layer.borderWidth = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast ? 1 : 0.5;
        button.layer.borderColor = OTControlStroke().CGColor;
    }];
}

static inline void OTStyleBackButton(NSButton *button, BOOL prominent) {
    NSImage *icon = [NSImage imageWithSystemSymbolName:@"chevron.left" accessibilityDescription:nil];
    if (prominent) icon = [icon imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:18 weight:NSFontWeightRegular]];
    button.image = icon;
    button.imagePosition = NSImageOnly;
    button.contentTintColor = prominent ? NSColor.labelColor : OTAccent();
    button.bordered = prominent;
}

static inline void OTDrawPane(NSView *view, NSColor *color, CGFloat alpha) {
    NSColor *fill = OTUseGlass() ? [color colorWithAlphaComponent:alpha] : color;
    [fill setFill];
    NSRectFillUsingOperation(view.bounds,NSCompositingOperationSourceOver);
}

static inline void OTScrollEdges(NSScrollView *scroll, CGFloat top, CGFloat bottom, CGFloat covered) {
    CALayer *existing = scroll.layer.mask;
    if (existing && ![existing isKindOfClass:CAGradientLayer.class]) return;
    CGFloat height = NSHeight(scroll.bounds);
    if (!OTUseGlass()) top = bottom = 0;
    if (height < 1 || (!top && !bottom && !covered)) {
        if (existing) scroll.layer.mask = nil;
        return;
    }
    if (!scroll.wantsLayer) scroll.wantsLayer = YES;
    CAGradientLayer *mask = (CAGradientLayer *)existing;
    CGFloat end = MAX(0,1-covered/height);
    CGFloat topFrac = MIN(end/2,top/height);
    CGFloat botFrac = MIN(end/2,bottom/height);
    CGFloat start = MAX(end/2,end-botFrac);
    NSArray *locations = @[@0,@(topFrac*0.35),@(topFrac),@(start),@(end-botFrac*0.35),@(end)];
    if (mask && CGRectEqualToRect(mask.frame,scroll.bounds) && [mask.locations isEqual:locations]) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (!mask) {
        mask = [CAGradientLayer layer];
        mask.startPoint = CGPointMake(.5,scroll.isFlipped ? 0 : 1);
        mask.endPoint = CGPointMake(.5,scroll.isFlipped ? 1 : 0);
        id clear = (id)NSColor.clearColor.CGColor;
        id mid = (id)[NSColor.blackColor colorWithAlphaComponent:0.40].CGColor;
        id solid = (id)NSColor.blackColor.CGColor;
        mask.colors = @[clear,mid,solid,solid,mid,clear];
        scroll.layer.mask = mask;
    }
    mask.frame = scroll.bounds;
    mask.locations = locations;
    [CATransaction commit];
}

typedef void (^OTEmit)(NSString *action, unsigned long long number, NSString *value, NSString *extra);

@interface OTSegmentBar : NSView
@property (readonly) NSSegmentedControl *control;
- (instancetype)initWithLabels:(NSArray<NSString *> *)labels target:(id)target action:(SEL)action;
@end

@interface OTConversation : NSView
@property(readonly) NSScrollView *activeScroll;
- (instancetype)initWithEmit:(OTEmit)emit;
- (void)apply:(NSDictionary *)model;
- (void)focusComposer;
@property(nonatomic) BOOL sidebarHidden;
- (void)showFind;
- (BOOL)closeFind;
- (void)revealMessage:(NSNumber *)mid;
- (void)scrollToLatest;
@end

static inline BOOL OTInSidebar(NSString *panel) {
    return [@[@"search", @"people", @"status", @"meetings", @"saved"] containsObject:panel];
}

@interface OTInspector : NSView
@property(readonly) NSView *transitionView;
@property(readonly) NSArray *matchingChats;
@property(nonatomic) BOOL compact;
@property(nonatomic) BOOL inSidebar, showsChild;
- (void)focusField;
- (instancetype)initWithEmit:(OTEmit)emit;
- (void)apply:(NSDictionary *)model;
@end

@interface OTRoomCell : NSTableCellView
@property CGFloat contentInset;
- (void)configure:(NSDictionary *)room;
@end

@interface OTSidebar : NSView
@property(nonatomic) BOOL listOnly;
@property(readonly) OTInspector *page;
@property(readonly) NSView *currentContent;
- (instancetype)initWithEmit:(OTEmit)emit;
- (void)apply:(NSDictionary *)model;
- (void)focusSearch;
- (NSNumber *)roomForCommand:(NSString *)command index:(NSInteger)index;
- (BOOL)clearSearch;
- (void)scrollToTop;
@end

@interface OTCleanSearchFieldCell : NSSearchFieldCell
@end
@interface OTCleanSearchField : NSSearchField
@property CGFloat cornerRadius;
@property(nonatomic, strong) NSColor *surfaceFill;
@end

static inline void OTStyleSearchPlaceholder(NSSearchField *sf, NSString *text) {
    sf.placeholderString = text;
    sf.placeholderAttributedString = [[NSAttributedString alloc]
        initWithString:text ?: @""
            attributes:@{NSFontAttributeName: [NSFont systemFontOfSize:13],
                         NSForegroundColorAttributeName: OTColor(0x6E778D, 0x9CA7BE)}];
}

@interface OTCleanTextFieldCell : NSTextFieldCell
@end
@interface OTCleanTextField : NSTextField
@property CGFloat cornerRadius;
@property(nonatomic, strong) NSColor *surfaceFill;
@end

static inline void OTStyleTextPlaceholder(NSTextField *tf, NSString *text) {
    tf.placeholderString = text;
    tf.placeholderAttributedString = [[NSAttributedString alloc]
        initWithString:text ?: @""
            attributes:@{NSFontAttributeName: [NSFont systemFontOfSize:13],
                         NSForegroundColorAttributeName: OTColor(0x6E778D, 0x9CA7BE)}];
}
