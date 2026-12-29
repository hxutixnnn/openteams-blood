#import "OTUI.h"

NSNotificationName const OTMediaDidUpdateNotification = @"OTMediaDidUpdateNotification";

static BOOL OTValidImageData(NSData *data, NSUInteger maxBytes) {
    if (!data || data.length < 6 || data.length > maxBytes) return NO;
    const uint8_t *b = data.bytes;
    if (data.length >= 8 && b[0] == 0x89 && b[1] == 'P' && b[2] == 'N' && b[3] == 'G' && b[4] == '\r' && b[5] == '\n' && b[6] == 0x1A && b[7] == '\n') return YES;
    if (data.length >= 3 && b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) return YES;
    if (data.length >= 6 && b[0] == 'G' && b[1] == 'I' && b[2] == 'F' && b[3] == '8' && (b[4] == '7' || b[4] == '9') && b[5] == 'a') return YES;
    if (data.length >= 12 && b[0] == 'R' && b[1] == 'I' && b[2] == 'F' && b[3] == 'F' && b[8] == 'W' && b[9] == 'E' && b[10] == 'B' && b[11] == 'P') return YES;
    return NO;
}

static NSImage *OTDecodeValidatedImage(NSData *data, NSUInteger maxBytes) {
    if (!OTValidImageData(data, maxBytes)) return nil;
    NSImage *image = [[NSImage alloc] initWithData:data];
    if (!image || !image.isValid) return nil;
    NSSize sz = image.size;
    if (sz.width <= 0 || sz.height <= 0 || sz.width > 8192 || sz.height > 8192) return nil;
    return image;
}

static BOOL OTIsAsyncgwHost(NSString *raw) {
    NSURLComponents *comp = nil;
    if (!OTSafeHTTPSURLBase(raw, &comp)) return NO;
    NSString *host = comp.host.lowercaseString;
    return [host isEqualToString:@"asyncgw.teams.microsoft.com"]
        || ([host hasSuffix:@".asyncgw.teams.microsoft.com"] && host.length > @".asyncgw.teams.microsoft.com".length);
}

static BOOL OTSafeGraphRedirectURL(NSString *raw) {
    NSURLComponents *comp = nil;
    if (!OTSafeHTTPSURLBase(raw, &comp)) return NO;
    NSString *host = comp.host.lowercaseString;
    return [host hasSuffix:@".sharepoint.com"] || [host hasSuffix:@".1drv.com"]
        || [host hasSuffix:@".svc.ms"] || [host hasSuffix:@".microsoft.com"];
}

typedef NS_ENUM(NSInteger, OTMediaTaskKind) {
    OTMediaTaskAuthz = 1,
    OTMediaTaskPublic = 2,
    OTMediaTaskSkype = 3,
    OTMediaTaskGraph = 4
};

@interface OTMediaTaskContext : NSObject
@property OTMediaTaskKind kind;
@end
@implementation OTMediaTaskContext
@end

typedef void (^OTSkypeTokenWaiter)(NSString *token, NSUInteger generation);

@interface OTMediaStore () <NSURLSessionTaskDelegate>
@end

@implementation OTMediaStore {
    NSObject *_lock;
    NSURLSession *_session;
    NSCache<NSString *, NSImage *> *_publicCache;
    NSCache<NSString *, NSData *> *_publicDataCache;
    NSCache<NSString *, NSImage *> *_authCache;
    NSCache<NSString *, NSData *> *_authDataCache;
    NSCache<NSString *, NSImage *> *_avatarCache;
    NSMutableArray<NSString *> *_avatarQueue;
    NSUInteger _avatarInFlight;
    NSMutableSet<NSString *> *_inFlight;
    NSMutableSet<NSString *> *_failedURLs;
    NSMutableSet<NSURLSessionTask *> *_activeTasks;
    NSMutableDictionary<NSNumber *, OTMediaTaskContext *> *_taskContexts;
    NSMutableDictionary<NSString *, NSHashTable<NSImageView *> *> *_publicWaiters;
    NSMutableArray<OTSkypeTokenWaiter> *_pendingSkypeWaiters;
    BOOL _authzInFlight;
    NSString *_accountID;
    NSString *_directoryToken;
    NSString *_messagingToken;
    NSString *_graphToken;
    NSString *_skypeToken;
    NSTimeInterval _skypeExpiry;
    NSString *_testBase;
    NSUInteger _generation;
}

+ (instancetype)shared {
    static OTMediaStore *store;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        store = [OTMediaStore new];
    });
    return store;
}

- (instancetype)init {
    if ((self = [super init])) {
        _lock = [NSObject new];
        _publicCache = [NSCache new];
        _publicCache.countLimit = 64;
        _publicDataCache = [NSCache new];
        _publicDataCache.countLimit = 32;
        _authCache = [NSCache new];
        _authCache.countLimit = 48;
        _authDataCache = [NSCache new];
        _authDataCache.countLimit = 32;
        _avatarCache = [NSCache new];
        _avatarCache.countLimit = 256;
        _avatarQueue = [NSMutableArray array];
        _avatarInFlight = 0;
        _inFlight = [NSMutableSet set];
        _failedURLs = [NSMutableSet set];
        _activeTasks = [NSMutableSet set];
        _taskContexts = [NSMutableDictionary dictionary];
        _publicWaiters = [NSMutableDictionary dictionary];
        _pendingSkypeWaiters = [NSMutableArray array];
        _accountID = @"";
        _directoryToken = @"";
        _messagingToken = @"";
        _graphToken = @"";
        _skypeToken = @"";
        NSURLSessionConfiguration *cfg = NSURLSessionConfiguration.ephemeralSessionConfiguration;
        cfg.HTTPCookieAcceptPolicy = NSHTTPCookieAcceptPolicyNever;
        cfg.URLCredentialStorage = nil;
        cfg.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
        cfg.timeoutIntervalForRequest = 20;
        _session = [NSURLSession sessionWithConfiguration:cfg delegate:self delegateQueue:nil];
    }
    return self;
}

- (void)postUpdate:(NSDictionary *)info {
    dispatch_async(dispatch_get_main_queue(), ^{
        [NSNotificationCenter.defaultCenter postNotificationName:OTMediaDidUpdateNotification object:self userInfo:info];
    });
}

- (void)setAccount:(NSString *)account
    directoryToken:(NSString *)dirToken
    messagingToken:(NSString *)msgToken
        graphToken:(NSString *)graphToken {
    NSString *nextAcct = account ?: @"";
    NSString *nextDir = dirToken ?: @"";
    NSString *nextMsg = msgToken ?: @"";
    NSString *nextGraph = graphToken ?: @"";
    BOOL notify = NO;
    BOOL accountChanged = NO;
    NSArray<NSURLSessionTask *> *toCancel = nil;
    @synchronized (_lock) {
        if (!nextAcct.length || (_accountID.length && ![_accountID isEqualToString:nextAcct])) {
            accountChanged = _accountID.length > 0 || nextAcct.length > 0 || _skypeToken.length > 0 || _directoryToken.length > 0 || _messagingToken.length > 0 || _graphToken.length > 0;
            [_authCache removeAllObjects];
            [_authDataCache removeAllObjects];
            [_avatarCache removeAllObjects];
            [_avatarQueue removeAllObjects];
            _avatarInFlight = 0;
            [_failedURLs removeAllObjects];
            [_inFlight removeAllObjects];
            toCancel = _activeTasks.allObjects;
            [_activeTasks removeAllObjects];
            [_taskContexts removeAllObjects];
            [_pendingSkypeWaiters removeAllObjects];
            _authzInFlight = NO;
            _skypeToken = @"";
            _skypeExpiry = 0;
            _generation += 1;
        }
        BOOL tokenUpdated = (nextDir.length && ![nextDir isEqualToString:_directoryToken])
            || (nextMsg.length && ![nextMsg isEqualToString:_messagingToken])
            || (nextGraph.length && ![nextGraph isEqualToString:_graphToken]);
        if (tokenUpdated) {
            [_failedURLs removeAllObjects];
        }
        if (accountChanged || tokenUpdated || ![_accountID isEqualToString:nextAcct]) {
            _accountID = [nextAcct copy];
            _directoryToken = [nextDir copy];
            _messagingToken = [nextMsg copy];
            _graphToken = [nextGraph copy];
            notify = accountChanged || tokenUpdated;
        }
    }
    for (NSURLSessionTask *task in toCancel) [task cancel];
    if (notify) [self postUpdate:@{@"authChanged": @YES}];
}

- (void)setTestEndpointBase:(NSString *)base {
    NSString *validated = nil;
    if ([base isKindOfClass:NSString.class] && [base hasPrefix:@"http://127.0.0.1:"]) {
        NSString *port = [base substringFromIndex:@"http://127.0.0.1:".length];
        BOOL digits = port.length > 0;
        for (NSUInteger i = 0; i < port.length; i++) {
            unichar c = [port characterAtIndex:i];
            if (c < '0' || c > '9') { digits = NO; break; }
        }
        if (digits) validated = [base copy];
    }
    @synchronized (_lock) {
        _testBase = validated;
    }
}

- (void)resetForTesting {
    NSArray<NSURLSessionTask *> *toCancel = nil;
    @synchronized (_lock) {
        [_publicCache removeAllObjects];
        [_publicDataCache removeAllObjects];
        [_authCache removeAllObjects];
        [_authDataCache removeAllObjects];
        [_avatarCache removeAllObjects];
        [_avatarQueue removeAllObjects];
        _avatarInFlight = 0;
        [_inFlight removeAllObjects];
        [_failedURLs removeAllObjects];
        toCancel = _activeTasks.allObjects;
        [_activeTasks removeAllObjects];
        [_taskContexts removeAllObjects];
        [_publicWaiters removeAllObjects];
        [_pendingSkypeWaiters removeAllObjects];
        _authzInFlight = NO;
        _accountID = @"";
        _directoryToken = @"";
        _messagingToken = @"";
        _graphToken = @"";
        _skypeToken = @"";
        _skypeExpiry = 0;
        _testBase = nil;
        _generation += 1;
    }
    for (NSURLSessionTask *task in toCancel) [task cancel];
}

- (BOOL)hasAuthForURL:(NSString *)url graphImage:(BOOL)graphImage {
    if (OTPublicMediaURL(url)) return YES;
    @synchronized (_lock) {
        if (graphImage) return _graphToken.length > 0;
        if (!OTSkypeMediaURL(url)) return NO;
        if (_directoryToken.length > 0 || _skypeToken.length > 0) return YES;
        return _messagingToken.length > 0 && OTIsAsyncgwHost(url);
    }
}

- (NSImage *)cachedImageForURL:(NSString *)url {
    if (!url.length) return nil;
    if (OTIsGraphAvatarURL(url)) return [_avatarCache objectForKey:url];
    if (OTPublicMediaURL(url)) return [_publicCache objectForKey:url];
    return [_authCache objectForKey:url];
}

- (NSData *)cachedDataForURL:(NSString *)url {
    if (!url.length) return nil;
    if (OTPublicMediaURL(url)) return [_publicDataCache objectForKey:url];
    return [_authDataCache objectForKey:url];
}

- (BOOL)isLoadingURL:(NSString *)url {
    if (!url.length) return NO;
    @synchronized (_lock) {
        return [_inFlight containsObject:url];
    }
}

- (BOOL)didFailURL:(NSString *)url {
    if (!url.length) return NO;
    @synchronized (_lock) {
        return [_failedURLs containsObject:url];
    }
}

- (void)seedImage:(NSImage *)image data:(NSData *)data forURL:(NSString *)url {
    if (!url.length || !image) return;
    if (OTIsGraphAvatarURL(url)) {
        [_avatarCache setObject:image forKey:url];
        @synchronized (_lock) {
            [_failedURLs removeObject:url];
            [_inFlight removeObject:url];
        }
        [self postUpdate:@{@"url": url, @"avatar": @YES}];
        return;
    }
    BOOL isPublic = OTPublicMediaURL(url);
    if (isPublic) {
        [_publicCache setObject:image forKey:url];
        if (data.length) [_publicDataCache setObject:data forKey:url];
    } else {
        [_authCache setObject:image forKey:url];
        if (data.length) [_authDataCache setObject:data forKey:url];
    }
    @synchronized (_lock) {
        [_failedURLs removeObject:url];
        [_inFlight removeObject:url];
    }
    [self postUpdate:@{@"url": url}];
}

- (NSURL *)requestURLFor:(NSString *)raw testBase:(NSString *)testBase {
    if (!testBase.length) return [NSURL URLWithString:raw];
    NSURLComponents *comp = [NSURLComponents componentsWithString:raw];
    if (!comp) return nil;
    NSString *path = comp.percentEncodedPath ?: @"/";
    NSString *query = comp.percentEncodedQuery;
    NSString *rewritten = query.length ? [NSString stringWithFormat:@"%@%@?%@", testBase, path, query]
                                       : [NSString stringWithFormat:@"%@%@", testBase, path];
    return [NSURL URLWithString:rewritten];
}

- (BOOL)isAllowedTestURL:(NSString *)raw testBase:(NSString *)testBase {
    return testBase.length > 0 && ([raw isEqualToString:testBase] || [raw hasPrefix:[testBase stringByAppendingString:@"/"]]);
}

- (void)trackTask:(NSURLSessionTask *)task kind:(OTMediaTaskKind)kind {
    OTMediaTaskContext *ctx = [OTMediaTaskContext new];
    ctx.kind = kind;
    @synchronized (_lock) {
        [_activeTasks addObject:task];
        _taskContexts[@(task.taskIdentifier)] = ctx;
    }
}

- (void)untrackTask:(NSURLSessionTask *)task {
    @synchronized (_lock) {
        [_activeTasks removeObject:task];
        [_taskContexts removeObjectForKey:@(task.taskIdentifier)];
    }
}

- (void)URLSession:(NSURLSession *)session
              task:(NSURLSessionTask *)task
willPerformHTTPRedirection:(NSHTTPURLResponse *)response
        newRequest:(NSURLRequest *)request
 completionHandler:(void (^)(NSURLRequest *))completionHandler {
    (void)session;
    (void)response;
    OTMediaTaskContext *ctx = nil;
    NSString *testBase = nil;
    @synchronized (_lock) {
        ctx = _taskContexts[@(task.taskIdentifier)];
        testBase = _testBase;
    }
    if (!ctx || ctx.kind == OTMediaTaskAuthz) {
        completionHandler(nil);
        return;
    }
    NSString *dest = request.URL.absoluteString ?: @"";
    BOOL allowedTest = [self isAllowedTestURL:dest testBase:testBase];
    if (ctx.kind == OTMediaTaskPublic) {
        if (allowedTest || OTPublicMediaURL(dest)) {
            NSMutableURLRequest *clean = [request mutableCopy];
            [clean setValue:nil forHTTPHeaderField:@"Authorization"];
            completionHandler(clean);
        } else {
            completionHandler(nil);
        }
        return;
    }
    if (ctx.kind == OTMediaTaskSkype) {
        if (!allowedTest && !OTSkypeMediaURL(dest)) {
            completionHandler(nil);
            return;
        }
        NSString *oldHost = task.currentRequest.URL.host.lowercaseString ?: @"";
        NSString *newHost = request.URL.host.lowercaseString ?: @"";
        if (![oldHost isEqualToString:newHost]) {
            NSMutableURLRequest *clean = [request mutableCopy];
            [clean setValue:nil forHTTPHeaderField:@"Authorization"];
            completionHandler(clean);
            return;
        }
        completionHandler(request);
        return;
    }
    if (ctx.kind == OTMediaTaskGraph) {
        if (!allowedTest && !OTSafeGraphRedirectURL(dest)) {
            completionHandler(nil);
            return;
        }
        NSMutableURLRequest *clean = [request mutableCopy];
        [clean setValue:nil forHTTPHeaderField:@"Authorization"];
        completionHandler(clean);
        return;
    }
    completionHandler(nil);
}

- (void)finishURL:(NSString *)origURL
            image:(NSImage *)image
             data:(NSData *)data
         isPublic:(BOOL)isPublic
       generation:(NSUInteger)gen {
    NSArray<NSImageView *> *waiters = nil;
    @synchronized (_lock) {
        if (gen != _generation && !isPublic) return;
        [_inFlight removeObject:origURL];
        if (image) {
            [_failedURLs removeObject:origURL];
            if (isPublic) {
                [_publicCache setObject:image forKey:origURL];
                if (data.length) [_publicDataCache setObject:data forKey:origURL];
            } else {
                [_authCache setObject:image forKey:origURL];
                if (data.length) [_authDataCache setObject:data forKey:origURL];
            }
        } else {
            [_failedURLs addObject:origURL];
        }
        if (isPublic) {
            waiters = _publicWaiters[origURL].allObjects;
            [_publicWaiters removeObjectForKey:origURL];
        }
    }
    if (image && waiters.count) {
        dispatch_async(dispatch_get_main_queue(), ^{
            for (NSImageView *view in waiters) {
                if ([view.identifier isEqualToString:origURL]) view.image = image;
            }
        });
    }
    [self postUpdate:@{@"url": origURL}];
}

- (void)acquireSkypeTokenForGeneration:(NSUInteger)gen completion:(OTSkypeTokenWaiter)completion {
    NSString *cached = nil;
    NSString *dirToken = nil;
    NSString *testBase = nil;
    BOOL shouldStart = NO;
    @synchronized (_lock) {
        if (gen != _generation) {
            completion(nil, gen);
            return;
        }
        NSTimeInterval now = NSDate.date.timeIntervalSince1970;
        if (_skypeToken.length && now + 300.0 < _skypeExpiry) {
            cached = _skypeToken;
        } else if (!_directoryToken.length) {
            completion(nil, gen);
            return;
        } else {
            [_pendingSkypeWaiters addObject:[completion copy]];
            if (!_authzInFlight) {
                _authzInFlight = YES;
                shouldStart = YES;
                dirToken = _directoryToken;
                testBase = _testBase;
            }
        }
    }
    if (cached) {
        completion(cached, gen);
        return;
    }
    if (!shouldStart) return;
    NSString *endpoint = testBase.length
        ? [testBase stringByAppendingString:@"/api/authsvc/v1.0/authz"]
        : @"https://teams.microsoft.com/api/authsvc/v1.0/authz";
    NSURL *url = [NSURL URLWithString:endpoint];
    if (!url) {
        NSArray<OTSkypeTokenWaiter> *waiters = nil;
        @synchronized (_lock) {
            _authzInFlight = NO;
            waiters = [_pendingSkypeWaiters copy];
            [_pendingSkypeWaiters removeAllObjects];
        }
        for (OTSkypeTokenWaiter w in waiters) w(nil, gen);
        return;
    }
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    req.HTTPMethod = @"POST";
    [req setValue:[@"Bearer " stringByAppendingString:dirToken] forHTTPHeaderField:@"Authorization"];
    [req setValue:@"application/json" forHTTPHeaderField:@"Accept"];
    __block NSURLSessionDataTask *task = nil;
    task = [_session dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        [self untrackTask:task];
        NSString *token = nil;
        NSTimeInterval expiry = 0;
        NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
        if (!error && status >= 200 && status < 300 && data.length > 0 && data.length <= 1024 * 1024) {
            id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            if ([json isKindOfClass:NSDictionary.class]) {
                NSDictionary *dict = json;
                NSDictionary *tokens = [dict[@"tokens"] isKindOfClass:NSDictionary.class] ? dict[@"tokens"] : nil;
                id sk = tokens[@"skypeToken"] ?: dict[@"skypeToken"];
                if ([sk isKindOfClass:NSString.class] && [(NSString *)sk length] > 0) {
                    token = sk;
                    id exp = tokens[@"expiresIn"] ?: dict[@"expiresIn"];
                    double ttl = [exp isKindOfClass:NSNumber.class] ? [(NSNumber *)exp doubleValue]
                               : ([exp isKindOfClass:NSString.class] ? [(NSString *)exp doubleValue] : 3600.0);
                    if (ttl < 300.0) ttl = 300.0;
                    if (ttl > 86400.0) ttl = 86400.0;
                    expiry = NSDate.date.timeIntervalSince1970 + ttl;
                }
            }
        }
        NSArray<OTSkypeTokenWaiter> *waiters = nil;
        @synchronized (self->_lock) {
            if (gen == self->_generation) {
                self->_authzInFlight = NO;
                if (token.length) {
                    self->_skypeToken = [token copy];
                    self->_skypeExpiry = expiry;
                }
                waiters = [self->_pendingSkypeWaiters copy];
                [self->_pendingSkypeWaiters removeAllObjects];
            }
        }
        for (OTSkypeTokenWaiter w in waiters) w(token, gen);
    }];
    [self trackTask:task kind:OTMediaTaskAuthz];
    [task resume];
}

- (void)fetchSkypeURL:(NSString *)origURL
           skypeToken:(NSString *)skypeToken
         usedOriginal:(BOOL)usedOriginal
           didRefresh:(BOOL)didRefresh
     triedMsgFallback:(BOOL)triedMsgFallback
           generation:(NSUInteger)gen {
    NSString *testBase = nil;
    NSString *msgToken = nil;
    @synchronized (_lock) {
        if (gen != _generation) return;
        testBase = _testBase;
        msgToken = _messagingToken;
    }
    NSString *targetStr = usedOriginal ? origURL : OTFullsizeImageURL(origURL);
    NSURL *reqURL = [self requestURLFor:targetStr testBase:testBase];
    if (!reqURL) {
        [self finishURL:origURL image:nil data:nil isPublic:NO generation:gen];
        return;
    }
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:reqURL];
    req.HTTPMethod = @"GET";
    [req setValue:@"image/png, image/jpeg, image/gif, image/webp" forHTTPHeaderField:@"Accept"];
    if (triedMsgFallback) {
        if (!msgToken.length) {
            [self finishURL:origURL image:nil data:nil isPublic:NO generation:gen];
            return;
        }
        [req setValue:[@"Bearer " stringByAppendingString:msgToken] forHTTPHeaderField:@"Authorization"];
        [req setValue:@"True" forHTTPHeaderField:@"X-MS-Migration"];
        [req setValue:@"False" forHTTPHeaderField:@"X-Ms-Test-User"];
    } else if (skypeToken.length) {
        [req setValue:[@"skype_token " stringByAppendingString:skypeToken] forHTTPHeaderField:@"Authorization"];
    } else if (msgToken.length && OTIsAsyncgwHost(origURL)) {
        [self fetchSkypeURL:origURL skypeToken:nil usedOriginal:usedOriginal didRefresh:didRefresh triedMsgFallback:YES generation:gen];
        return;
    } else {
        [self finishURL:origURL image:nil data:nil isPublic:NO generation:gen];
        return;
    }
    __block NSURLSessionDataTask *task = nil;
    task = [_session dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        [self untrackTask:task];
        @synchronized (self->_lock) {
            if (gen != self->_generation) return;
        }
        NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
        if (!error && status >= 200 && status < 300) {
            NSImage *image = OTDecodeValidatedImage(data, 12 * 1024 * 1024);
            [self finishURL:origURL image:image data:image ? data : nil isPublic:NO generation:gen];
            return;
        }
        if (!triedMsgFallback && status == 401 && !didRefresh) {
            @synchronized (self->_lock) {
                if (gen == self->_generation) {
                    self->_skypeToken = @"";
                    self->_skypeExpiry = 0;
                }
            }
            [self acquireSkypeTokenForGeneration:gen completion:^(NSString *freshToken, NSUInteger g) {
                if (freshToken.length) {
                    [self fetchSkypeURL:origURL skypeToken:freshToken usedOriginal:usedOriginal didRefresh:YES triedMsgFallback:NO generation:g];
                } else if (msgToken.length && OTIsAsyncgwHost(origURL)) {
                    [self fetchSkypeURL:origURL skypeToken:nil usedOriginal:usedOriginal didRefresh:YES triedMsgFallback:YES generation:g];
                } else {
                    [self finishURL:origURL image:nil data:nil isPublic:NO generation:g];
                }
            }];
            return;
        }
        if ((status == 400 || status == 404) && !usedOriginal && ![targetStr isEqualToString:origURL]) {
            [self fetchSkypeURL:origURL skypeToken:skypeToken usedOriginal:YES didRefresh:didRefresh triedMsgFallback:triedMsgFallback generation:gen];
            return;
        }
        if (!triedMsgFallback && (status == 401 || status == 403) && msgToken.length && OTIsAsyncgwHost(origURL)) {
            [self fetchSkypeURL:origURL skypeToken:nil usedOriginal:usedOriginal didRefresh:didRefresh triedMsgFallback:YES generation:gen];
            return;
        }
        [self finishURL:origURL image:nil data:nil isPublic:NO generation:gen];
    }];
    [self trackTask:task kind:OTMediaTaskSkype];
    [task resume];
}

- (void)fetchPublicURL:(NSString *)origURL {
    NSString *testBase = nil;
    NSUInteger gen = 0;
    @synchronized (_lock) {
        testBase = _testBase;
        gen = _generation;
    }
    NSURL *reqURL = [self requestURLFor:origURL testBase:testBase];
    if (!reqURL) {
        [self finishURL:origURL image:nil data:nil isPublic:YES generation:gen];
        return;
    }
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:reqURL];
    req.HTTPMethod = @"GET";
    __block NSURLSessionDataTask *task = nil;
    task = [_session dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        [self untrackTask:task];
        NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
        NSImage *image = (!error && status >= 200 && status < 300) ? OTDecodeValidatedImage(data, 4 * 1024 * 1024) : nil;
        [self finishURL:origURL image:image data:image ? data : nil isPublic:YES generation:gen];
    }];
    [self trackTask:task kind:OTMediaTaskPublic];
    [task resume];
}

- (void)fetchGraphURL:(NSString *)origURL graphURL:(NSString *)graphURL generation:(NSUInteger)gen {
    NSString *graphToken = nil;
    NSString *testBase = nil;
    @synchronized (_lock) {
        if (gen != _generation) return;
        graphToken = _graphToken;
        testBase = _testBase;
    }
    NSURL *reqURL = [self requestURLFor:graphURL testBase:testBase];
    if (!reqURL || !graphToken.length) {
        [self finishURL:origURL image:nil data:nil isPublic:NO generation:gen];
        return;
    }
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:reqURL];
    req.HTTPMethod = @"GET";
    [req setValue:[@"Bearer " stringByAppendingString:graphToken] forHTTPHeaderField:@"Authorization"];
    [req setValue:@"image/png, image/jpeg, image/gif, image/webp" forHTTPHeaderField:@"Accept"];
    __block NSURLSessionDataTask *task = nil;
    task = [_session dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        [self untrackTask:task];
        @synchronized (self->_lock) {
            if (gen != self->_generation) return;
        }
        NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
        NSImage *image = (!error && status >= 200 && status < 300) ? OTDecodeValidatedImage(data, 5 * 1024 * 1024) : nil;
        [self finishURL:origURL image:image data:image ? data : nil isPublic:NO generation:gen];
    }];
    [self trackTask:task kind:OTMediaTaskGraph];
    [task resume];
}

- (void)drainAvatarQueueLocked {
    while (_avatarInFlight < 6 && _avatarQueue.count > 0) {
        NSString *next = _avatarQueue.firstObject;
        [_avatarQueue removeObjectAtIndex:0];
        if ([_avatarCache objectForKey:next]) {
            [_inFlight removeObject:next];
            continue;
        }
        _avatarInFlight += 1;
        NSUInteger gen = _generation;
        [self fetchAvatarURL:next generation:gen];
    }
}

- (void)fetchAvatarURL:(NSString *)origURL generation:(NSUInteger)gen {
    NSString *graphToken = _graphToken;
    NSString *testBase = _testBase;
    NSURL *reqURL = [self requestURLFor:origURL testBase:testBase];
    if (!reqURL || !graphToken.length) {
        if (_avatarInFlight > 0) _avatarInFlight -= 1;
        [_inFlight removeObject:origURL];
        if (testBase.length > 0) [self postUpdate:@{@"url": origURL, @"avatar": @YES}];
        [self drainAvatarQueueLocked];
        return;
    }
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:reqURL];
    req.HTTPMethod = @"GET";
    [req setValue:[@"Bearer " stringByAppendingString:graphToken] forHTTPHeaderField:@"Authorization"];
    [req setValue:@"image/jpeg, image/png, image/webp, image/gif" forHTTPHeaderField:@"Accept"];
    __block NSURLSessionDataTask *task = nil;
    task = [_session dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        [self untrackTask:task];
        NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
        NSImage *image = (!error && status >= 200 && status < 300) ? OTDecodeValidatedImage(data, 2 * 1024 * 1024) : nil;
        BOOL notify = NO;
        @synchronized (self->_lock) {
            if (gen != self->_generation) return;
            if (self->_avatarInFlight > 0) self->_avatarInFlight -= 1;
            [self->_inFlight removeObject:origURL];
            if (image) {
                [self->_failedURLs removeObject:origURL];
                [self->_avatarCache setObject:image forKey:origURL];
                notify = YES;
            } else {
                [self->_failedURLs addObject:origURL];
                notify = self->_testBase.length > 0;
            }
            [self drainAvatarQueueLocked];
        }
        if (notify) [self postUpdate:@{@"url": origURL, @"avatar": @YES}];
    }];
    [self trackTask:task kind:OTMediaTaskGraph];
    [task resume];
}

- (void)loadAvatarURL:(NSString *)url {
    if (!OTIsGraphAvatarURL(url)) return;
    if ([_avatarCache objectForKey:url]) return;
    @synchronized (_lock) {
        BOOL offlineBlocked = NSApp.activationPolicy == NSApplicationActivationPolicyProhibited && !_testBase.length;
        if (offlineBlocked || !_graphToken.length) return;
        if ([_inFlight containsObject:url] || [_failedURLs containsObject:url]) return;
        [_inFlight addObject:url];
        [_avatarQueue addObject:url];
        [self drainAvatarQueueLocked];
    }
}

- (void)loadURL:(NSString *)url graphURL:(NSString *)graphURL forceRetry:(BOOL)forceRetry {
    if (!url.length) return;
    if ([self cachedImageForURL:url]) return;
    BOOL isPublic = OTPublicMediaURL(url);
    BOOL isSkype = !isPublic && OTSkypeMediaURL(url);
    BOOL isGraph = !isPublic && !isSkype && graphURL.length > 0;
    if (!isPublic && !isSkype && !isGraph) return;
    NSUInteger gen = 0;
    @synchronized (_lock) {
        BOOL offlineBlocked = NSApp.activationPolicy == NSApplicationActivationPolicyProhibited && !_testBase.length;
        if (offlineBlocked) return;
        if ([_inFlight containsObject:url]) return;
        if (!forceRetry && [_failedURLs containsObject:url]) return;
        if (isGraph && !_graphToken.length) return;
        if (isSkype && !_directoryToken.length && !_skypeToken.length && !(_messagingToken.length && OTIsAsyncgwHost(url))) return;
        [_failedURLs removeObject:url];
        [_inFlight addObject:url];
        gen = _generation;
    }
    if (isPublic) {
        [self fetchPublicURL:url];
    } else if (isGraph) {
        [self fetchGraphURL:url graphURL:graphURL generation:gen];
    } else {
        BOOL tryDirectMsg = NO;
        @synchronized (_lock) {
            tryDirectMsg = !_directoryToken.length && !_skypeToken.length && _messagingToken.length > 0 && OTIsAsyncgwHost(url);
        }
        if (tryDirectMsg) {
            [self fetchSkypeURL:url skypeToken:nil usedOriginal:NO didRefresh:NO triedMsgFallback:YES generation:gen];
        } else {
            [self acquireSkypeTokenForGeneration:gen completion:^(NSString *token, NSUInteger g) {
                if (token.length) {
                    [self fetchSkypeURL:url skypeToken:token usedOriginal:NO didRefresh:NO triedMsgFallback:NO generation:g];
                } else {
                    [self fetchSkypeURL:url skypeToken:nil usedOriginal:NO didRefresh:YES triedMsgFallback:YES generation:g];
                }
            }];
        }
    }
}

- (void)loadPublicImage:(NSString *)raw into:(NSImageView *)target {
    if (!target || !OTPublicMediaURL(raw)) return;
    if ([target.identifier isEqualToString:raw] && target.image) return;
    target.identifier = raw;
    NSImage *cached = [_publicCache objectForKey:raw];
    if (cached) {
        target.image = cached;
        return;
    }
    target.image = nil;
    @synchronized (_lock) {
        if (NSApp.activationPolicy == NSApplicationActivationPolicyProhibited && !_testBase.length) return;
        NSHashTable<NSImageView *> *table = _publicWaiters[raw];
        if (!table) {
            table = [NSHashTable weakObjectsHashTable];
            _publicWaiters[raw] = table;
        }
        [table addObject:target];
    }
    [self loadURL:raw graphURL:nil forceRetry:NO];
}

@end

void ot_app_set_media_auth(const char *account, const char *dir_token, const char *msg_token, const char *graph_token) {
    @autoreleasepool {
        NSString *acct = account ? [NSString stringWithUTF8String:account] : @"";
        NSString *dir = dir_token ? [NSString stringWithUTF8String:dir_token] : @"";
        NSString *msg = msg_token ? [NSString stringWithUTF8String:msg_token] : @"";
        NSString *graph = graph_token ? [NSString stringWithUTF8String:graph_token] : @"";
        [OTMediaStore.shared setAccount:acct directoryToken:dir messagingToken:msg graphToken:graph];
    }
}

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
    NSString *_photoURL;
    BOOL _observing;
}
- (void)dealloc {
    if (_observing) [NSNotificationCenter.defaultCenter removeObserver:self];
}
- (NSView *)hitTest:(NSPoint)point { return nil; }
- (void)avatarMediaUpdated:(NSNotification *)note {
    if (!_photoURL.length) return;
    if ([note.userInfo[@"authChanged"] boolValue]) {
        [OTMediaStore.shared loadAvatarURL:_photoURL];
        self.needsDisplay = YES;
        return;
    }
    NSString *updated = note.userInfo[@"url"];
    if ([updated isEqualToString:_photoURL]) self.needsDisplay = YES;
}
- (void)configure:(NSString *)name initials:(NSString *)initials channel:(BOOL)channel {
    [self configure:name initials:initials channel:channel userID:nil];
}
- (void)configure:(NSString *)name initials:(NSString *)initials channel:(BOOL)channel userID:(NSString *)userID {
    _colors = identity(name);
    BOOL useInitials = initials.length && ![initials isEqual:@"?"] && [name canBeConvertedToEncoding:NSASCIIStringEncoding];
    _initials = channel ? @"#" : useInitials ? initials : nameInitials(name);
    _channel = channel;
    NSString *nextURL = channel ? nil : OTAvatarPhotoURL(userID);
    _photoURL = nextURL;
    if (nextURL.length) {
        if (!_observing) {
            [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(avatarMediaUpdated:)
                name:OTMediaDidUpdateNotification object:OTMediaStore.shared];
            _observing = YES;
        }
        [OTMediaStore.shared loadAvatarURL:nextURL];
    }
    self.needsDisplay = YES;
}
- (void)drawRect:(NSRect)dirty {
    CGFloat size = NSWidth(self.bounds);
    CGFloat radius = _channel ? size*.32 : size/2;
    NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:radius yRadius:radius];
    NSImage *photo = (!_channel && _photoURL.length) ? [OTMediaStore.shared cachedImageForURL:_photoURL] : nil;
    if (photo && photo.size.width > 0 && photo.size.height > 0) {
        [NSGraphicsContext saveGraphicsState];
        [path addClip];
        NSGraphicsContext.currentContext.imageInterpolation = NSImageInterpolationHigh;
        CGFloat bw = NSWidth(self.bounds), bh = NSHeight(self.bounds);
        CGFloat scale = MAX(bw/photo.size.width, bh/photo.size.height);
        CGFloat dw = photo.size.width*scale, dh = photo.size.height*scale;
        NSRect dst = NSMakeRect((bw-dw)/2.0, (bh-dh)/2.0, dw, dh);
        [photo drawInRect:dst fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1.0 respectFlipped:YES hints:nil];
        [NSGraphicsContext restoreGraphicsState];
        if (self.selectedRing) {
            NSBezierPath *ring = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds,0.75,0.75) xRadius:MAX(0,radius-0.75) yRadius:MAX(0,radius-0.75)];
            ring.lineWidth = 1.25;
            [[NSColor.whiteColor colorWithAlphaComponent:0.45] setStroke];
            [ring stroke];
        } else {
            NSBezierPath *ring = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds,0.25,0.25) xRadius:MAX(0,radius-0.25) yRadius:MAX(0,radius-0.25)];
            ring.lineWidth = 0.5;
            [[OTColor(0x000000,0xFFFFFF) colorWithAlphaComponent:OTIsDarkAppearance(self.effectiveAppearance) ? 0.14 : 0.08] setStroke];
            [ring stroke];
        }
        return;
    }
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

@interface OTCodeFadeView : NSView
@property(nonatomic, strong) NSColor *fadeColor;
@property(nonatomic) BOOL showLeft;
@property(nonatomic) BOOL showRight;
@end

@implementation OTCodeFadeView
- (NSView *)hitTest:(NSPoint)point { return nil; }
- (void)drawRect:(NSRect)dirty {
    if (!_fadeColor) return;
    CGFloat h = NSHeight(self.bounds), w = NSWidth(self.bounds);
    CGFloat edge = MIN(42, w / 3);
    NSColor *clear = [_fadeColor colorWithAlphaComponent:0];
    NSColor *mid = [_fadeColor colorWithAlphaComponent:0.42];
    if (_showLeft) {
        NSGradient *left = [[NSGradient alloc] initWithColorsAndLocations:_fadeColor, 0.0, mid, 0.45, clear, 1.0, nil];
        [left drawInRect:NSMakeRect(0, 0, edge, h) angle:0];
    }
    if (_showRight) {
        NSGradient *right = [[NSGradient alloc] initWithColorsAndLocations:clear, 0.0, mid, 0.55, _fadeColor, 1.0, nil];
        [right drawInRect:NSMakeRect(w - edge, 0, edge, h) angle:0];
    }
}
@end

@interface OTCodeScrollView : NSScrollView
@property(nonatomic, strong) NSColor *fadeColor;
@property(nonatomic, strong) OTCodeFadeView *fadeOverlay;
- (void)updateFades;
@end

@implementation OTCodeScrollView
- (instancetype)initWithFrame:(NSRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.drawsBackground = NO;
        self.hasHorizontalScroller = YES;
        self.hasVerticalScroller = NO;
        self.autohidesScrollers = YES;
        self.scrollerStyle = NSScrollerStyleOverlay;
        self.contentView.postsBoundsChangedNotifications = YES;
        _fadeOverlay = [[OTCodeFadeView alloc] initWithFrame:self.bounds];
        [self addSubview:_fadeOverlay];
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(boundsChanged:)
            name:NSViewBoundsDidChangeNotification object:self.contentView];
    }
    return self;
}
- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}
- (void)setFadeColor:(NSColor *)fadeColor {
    if (_fadeColor == fadeColor || (_fadeColor && fadeColor && [_fadeColor isEqual:fadeColor])) return;
    _fadeColor = fadeColor;
    _fadeOverlay.fadeColor = fadeColor;
    _fadeOverlay.needsDisplay = YES;
}
- (void)boundsChanged:(NSNotification *)note {
    [self updateFades];
}
- (void)updateFades {
    NSView *doc = self.documentView;
    NSRect vis = self.contentView.bounds;
    BOOL left = doc && NSMinX(vis) > 2;
    BOOL right = doc && NSMaxX(vis) < NSWidth(doc.frame) - 2;
    if (_fadeOverlay.showLeft != left || _fadeOverlay.showRight != right) {
        _fadeOverlay.showLeft = left;
        _fadeOverlay.showRight = right;
        _fadeOverlay.needsDisplay = YES;
    }
}
- (void)layout {
    [super layout];
    _fadeOverlay.frame = self.bounds;
    [self updateFades];
}
- (void)scrollWheel:(NSEvent *)event {
    BOOL overflowsX = self.documentView && NSWidth(self.documentView.frame) > NSWidth(self.contentView.bounds) + 1;
    if (!overflowsX || fabs(event.scrollingDeltaY) > fabs(event.scrollingDeltaX)) {
        [self.nextResponder scrollWheel:event];
        return;
    }
    [super scrollWheel:event];
}
@end

@implementation OTChatSurface {
    NSUInteger _used;
}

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
        if ([child isKindOfClass:OTCodeScrollView.class]) {
            NSView *doc = ((OTCodeScrollView *)child).documentView;
            if ([doc isKindOfClass:OTChatSurface.class]) [(OTChatSurface *)doc finish];
        } else if ([child isKindOfClass:OTChatSurface.class]) {
            [(OTChatSurface *)child finish];
        }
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
    NSRect rect = stroke ? NSInsetRect(self.bounds, lw/2, lw/2) : self.bounds;
    NSBezierPath *path = _outline ?: (_radius > 0 ? [NSBezierPath bezierPathWithRoundedRect:rect xRadius:_radius yRadius:_radius] : [NSBezierPath bezierPathWithRect:rect]);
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
                              : NSMakeRect(5.0,7,3,MAX(6,NSHeight(self.bounds)-14));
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
    if (view.wantsLayer) {
        view.layer.masksToBounds = NO;
        view.layer.cornerRadius = 0;
    }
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

static NSAttributedStringKey const OTInlineLinkURLAttribute = @"OTInlineLinkURL";
static NSAttributedStringKey const OTInlineCodeBgAttribute = @"OTInlineCodeBg";
static NSAttributedStringKey const OTInlineCodeBorderAttribute = @"OTInlineCodeBorder";

@interface OTUnreadDivider : NSObject
@property NSUInteger count;
@end
@implementation OTUnreadDivider
@end

@interface OTParagraph : NSTextField
@property(copy) void (^onOpenURL)(NSString *url);
@end

@implementation OTParagraph
- (void)drawRect:(NSRect)dirty {
    NSAttributedString *attr = self.attributedStringValue;
    if (attr.length && self.tag == 9001) {
        __block BOOL hasCodeBg = NO;
        [attr enumerateAttribute:OTInlineCodeBgAttribute inRange:NSMakeRange(0, attr.length) options:0 usingBlock:^(id value, NSRange range, BOOL *stop) {
            if ([value isKindOfClass:NSColor.class]) {
                hasCodeBg = YES;
                *stop = YES;
            }
        }];
        if (hasCodeBg) {
            NSRect textRect = [self.cell titleRectForBounds:self.bounds];
            NSTextStorage *storage = [[NSTextStorage alloc] initWithAttributedString:attr];
            NSLayoutManager *lm = [NSLayoutManager new];
            NSTextContainer *tc = [[NSTextContainer alloc] initWithContainerSize:NSMakeSize(MAX(1, NSWidth(textRect)), CGFLOAT_MAX)];
            tc.lineFragmentPadding = 2.0;
            [lm addTextContainer:tc];
            [storage addLayoutManager:lm];
            [lm ensureLayoutForTextContainer:tc];
            [attr enumerateAttribute:OTInlineCodeBgAttribute inRange:NSMakeRange(0, attr.length) options:0 usingBlock:^(id value, NSRange range, BOOL *stop) {
                if (![value isKindOfClass:NSColor.class]) return;
                NSRange glyphRange = [lm glyphRangeForCharacterRange:range actualCharacterRange:NULL];
                [lm enumerateEnclosingRectsForGlyphRange:glyphRange withinSelectedGlyphRange:NSMakeRange(NSNotFound, 0) inTextContainer:tc usingBlock:^(NSRect rect, BOOL *innerStop) {
                    NSRect pill = NSOffsetRect(rect, NSMinX(textRect), NSMinY(textRect));
                    pill = NSInsetRect(pill, -1.5, -0.5);
                    pill = NSIntersectionRect(pill, NSInsetRect(self.bounds, 0.5, 0.25));
                    if (NSWidth(pill) > 1 && NSHeight(pill) > 1) {
                        NSBezierPath *pillPath = [NSBezierPath bezierPathWithRoundedRect:pill xRadius:4 yRadius:4];
                        [(NSColor *)value setFill];
                        [pillPath fill];
                        id borderColor = [attr attribute:OTInlineCodeBorderAttribute atIndex:range.location effectiveRange:NULL];
                        if ([borderColor isKindOfClass:NSColor.class]) {
                            NSBezierPath *strokePath = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(pill, 0.25, 0.25) xRadius:3.75 yRadius:3.75];
                            strokePath.lineWidth = 0.5;
                            [(NSColor *)borderColor setStroke];
                            [strokePath stroke];
                        }
                    }
                }];
            }];
        }
    }
    [super drawRect:dirty];
}

- (NSString *)linkURLAtPoint:(NSPoint)point {
    NSAttributedString *attr = self.attributedStringValue;
    if (!attr.length) return nil;
    __block BOOL hasLink = NO;
    [attr enumerateAttribute:OTInlineLinkURLAttribute inRange:NSMakeRange(0, attr.length) options:0 usingBlock:^(id value, NSRange range, BOOL *stop) {
        if ([value isKindOfClass:NSString.class] && [(NSString *)value length]) {
            hasLink = YES;
            *stop = YES;
        }
    }];
    if (!hasLink) return nil;
    NSRect textRect = [self.cell titleRectForBounds:self.bounds];
    if (!NSPointInRect(point, textRect)) return nil;
    NSTextStorage *storage = [[NSTextStorage alloc] initWithAttributedString:attr];
    NSLayoutManager *lm = [NSLayoutManager new];
    NSTextContainer *tc = [[NSTextContainer alloc] initWithContainerSize:NSMakeSize(MAX(1, NSWidth(textRect)), CGFLOAT_MAX)];
    tc.lineFragmentPadding = 2.0;
    [lm addTextContainer:tc];
    [storage addLayoutManager:lm];
    [lm ensureLayoutForTextContainer:tc];
    NSPoint p = NSMakePoint(point.x - NSMinX(textRect), point.y - NSMinY(textRect));
    NSUInteger glyphIdx = [lm glyphIndexForPoint:p inTextContainer:tc];
    if (glyphIdx >= lm.numberOfGlyphs) return nil;
    NSRect glyphRect = [lm boundingRectForGlyphRange:NSMakeRange(glyphIdx, 1) inTextContainer:tc];
    if (!NSPointInRect(p, glyphRect)) return nil;
    NSUInteger charIdx = [lm characterIndexForGlyphAtIndex:glyphIdx];
    if (charIdx >= attr.length) return nil;
    id val = [attr attribute:OTInlineLinkURLAttribute atIndex:charIdx effectiveRange:NULL];
    return [val isKindOfClass:NSString.class] && [(NSString *)val length] ? val : nil;
}

- (void)resetCursorRects {
    [super resetCursorRects];
    NSAttributedString *attr = self.attributedStringValue;
    if (!attr.length) return;
    NSRect textRect = [self.cell titleRectForBounds:self.bounds];
    NSTextStorage *storage = [[NSTextStorage alloc] initWithAttributedString:attr];
    NSLayoutManager *lm = [NSLayoutManager new];
    NSTextContainer *tc = [[NSTextContainer alloc] initWithContainerSize:NSMakeSize(MAX(1, NSWidth(textRect)), CGFLOAT_MAX)];
    tc.lineFragmentPadding = 2.0;
    [lm addTextContainer:tc];
    [storage addLayoutManager:lm];
    [lm ensureLayoutForTextContainer:tc];
    [attr enumerateAttribute:OTInlineLinkURLAttribute inRange:NSMakeRange(0, attr.length) options:0 usingBlock:^(id value, NSRange range, BOOL *stop) {
        if (![value isKindOfClass:NSString.class] || ![(NSString *)value length]) return;
        NSRange glyphRange = [lm glyphRangeForCharacterRange:range actualCharacterRange:NULL];
        [lm enumerateEnclosingRectsForGlyphRange:glyphRange withinSelectedGlyphRange:NSMakeRange(NSNotFound, 0) inTextContainer:tc usingBlock:^(NSRect rect, BOOL *innerStop) {
            NSRect target = NSOffsetRect(rect, NSMinX(textRect), NSMinY(textRect));
            [self addCursorRect:NSIntersectionRect(target, self.bounds) cursor:NSCursor.pointingHandCursor];
        }];
    }];
}

- (void)mouseDown:(NSEvent *)event {
    NSPoint down = [self convertPoint:event.locationInWindow fromView:nil];
    NSString *url = _onOpenURL ? [self linkURLAtPoint:down] : nil;
    if (!url) {
        [super mouseDown:event];
        return;
    }
    if (NSApp.activationPolicy == NSApplicationActivationPolicyProhibited) {
        _onOpenURL(url);
        return;
    }
    BOOL dragged = NO;
    while (YES) {
        NSEvent *next = [self.window nextEventMatchingMask:(NSEventMaskLeftMouseUp | NSEventMaskLeftMouseDragged)];
        if (!next) break;
        NSPoint pt = [self convertPoint:next.locationInWindow fromView:nil];
        if (next.type == NSEventTypeLeftMouseDragged) {
            if (hypot(pt.x - down.x, pt.y - down.y) > 4.0) {
                dragged = YES;
                break;
            }
        } else {
            if (!dragged) {
                NSString *upURL = [self linkURLAtPoint:pt];
                if ([upURL isEqualToString:url]) _onOpenURL(url);
            }
            return;
        }
    }
    [super mouseDown:event];
}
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

static void OTApplyFindHighlight(NSMutableAttributedString *attr, NSString *query, CGFloat size,
                                 BOOL isCode, NSInteger activeFindOcc, NSInteger *occCursor) {
    NSString *value = attr.string;
    if (!query.length || !value.length) return;
    NSRange searchRange = NSMakeRange(0, value.length);
    NSColor *activeBg = OTColor(0xFFBF2E, 0xF5B82E);
    NSColor *activeFg = OTColor(0x141923, 0x141923);
    NSColor *secBg = [NSColor colorWithName:nil dynamicProvider:^NSColor *(NSAppearance *appearance) {
        BOOL dark = OTIsDarkAppearance(appearance);
        return [OTRGB(dark ? 0xD49B1A : 0xFFE58F) colorWithAlphaComponent:dark ? 0.48 : 0.52];
    }];
    NSColor *secFg = OTColor(0x161B26, 0xFFFFFF);
    NSFont *activeFont = isCode
        ? [NSFont monospacedSystemFontOfSize:12 weight:NSFontWeightMedium]
        : [NSFont systemFontOfSize:size weight:NSFontWeightSemibold];
    while (searchRange.location < value.length) {
        NSRange hit = [value rangeOfString:query options:NSCaseInsensitiveSearch range:searchRange];
        if (hit.location == NSNotFound || hit.length == 0) break;
        BOOL isActive = (occCursor != NULL && activeFindOcc >= 0 && (*occCursor) == activeFindOcc);
        if (occCursor) (*occCursor)++;
        NSMutableDictionary *attrs = [NSMutableDictionary dictionaryWithObjectsAndKeys:
            isActive ? activeBg : secBg, NSBackgroundColorAttributeName,
            isActive ? activeFg : secFg, NSForegroundColorAttributeName, nil];
        if (isActive) attrs[NSFontAttributeName] = activeFont;
        [attr addAttributes:attrs range:hit];
        searchRange = NSMakeRange(NSMaxRange(hit), value.length - NSMaxRange(hit));
    }
}

static NSAttributedString *OTStyledMessageBody(NSString *rawValue, CGFloat size, NSColor *color,
                                               NSArray<NSString *> *mentionNames, NSString *accountLabel,
                                               BOOL outgoingBubble, NSString *highlightQuery,
                                               NSInteger activeFindOcc, NSInteger *occCursor) {
    NSString *value = rawValue;
    NSArray<NSDictionary *> *spans = @[];
    if ([rawValue containsString:@"`"] || [rawValue containsString:@"*"] || [rawValue containsString:@"~~"]) {
        OTParseInlineMarkdown(rawValue, &value, &spans);
    }
    NSFont *base = [NSFont systemFontOfSize:size];
    NSMutableParagraphStyle *ps = [NSMutableParagraphStyle new];
    ps.lineSpacing = 2.0;
    NSMutableAttributedString *attr = [[NSMutableAttributedString alloc] initWithString:value attributes:@{
        NSFontAttributeName:base, NSForegroundColorAttributeName:color, NSParagraphStyleAttributeName:ps
    }];
    NSMutableIndexSet *codeRanges = [NSMutableIndexSet indexSet];
    NSFont *boldFont = [NSFont systemFontOfSize:size weight:NSFontWeightBold];
    NSFont *italicFont = [NSFontManager.sharedFontManager convertFont:base toHaveTrait:NSItalicFontMask];
    NSFont *boldItalicFont = [NSFontManager.sharedFontManager convertFont:boldFont toHaveTrait:NSItalicFontMask];
    NSFont *codeFont = [NSFont monospacedSystemFontOfSize:MAX(11.5, size - 1.0) weight:NSFontWeightRegular];
    NSColor *codeBg = outgoingBubble ? OTColor(0xC4D0F5, 0x22305C) : OTColor(0xE6EBF5, 0x171C2A);
    NSColor *codeBorder = outgoingBubble ? OTColor(0x9BB0EA, 0x556DA8) : OTColor(0xC5CEDE, 0x3D4863);
    NSColor *codeFg = outgoingBubble ? OTColor(0x16224F, 0xE8EEFF) : OTColor(0x1E2538, 0xDCE3F5);
    for (NSDictionary *span in spans) {
        NSRange r = NSMakeRange([span[@"loc"] unsignedIntegerValue], [span[@"len"] unsignedIntegerValue]);
        if (NSMaxRange(r) > value.length || r.length == 0) continue;
        NSString *kind = span[@"kind"];
        if ([kind isEqual:@"code"]) {
            [attr addAttributes:@{
                NSFontAttributeName:codeFont,
                OTInlineCodeBgAttribute:codeBg,
                OTInlineCodeBorderAttribute:codeBorder,
                NSForegroundColorAttributeName:codeFg
            } range:r];
            [codeRanges addIndexesInRange:r];
        } else if ([kind isEqual:@"bold"]) {
            [attr addAttribute:NSFontAttributeName value:boldFont range:r];
        } else if ([kind isEqual:@"italic"]) {
            [attr addAttribute:NSFontAttributeName value:italicFont range:r];
        } else if ([kind isEqual:@"bolditalic"]) {
            [attr addAttribute:NSFontAttributeName value:boldItalicFont range:r];
        } else if ([kind isEqual:@"strike"]) {
            [attr addAttributes:@{
                NSStrikethroughStyleAttributeName:@(NSUnderlineStyleSingle),
                NSForegroundColorAttributeName:[color colorWithAlphaComponent:0.78]
            } range:r];
        }
    }
    if ([value containsString:@":"]) {
        NSArray<NSTextCheckingResult *> *matches = [OTLinkDetector() matchesInString:value options:0 range:NSMakeRange(0,value.length)];
        NSColor *linkColor = outgoingBubble ? OTColor(0x233587,0xDCE5FF) : OTColor(0x2F44AD,0xA8BCFF);
        for (NSTextCheckingResult *match in matches) {
            if ([codeRanges intersectsIndexesInRange:match.range]) continue;
            NSString *scheme = match.URL.scheme.lowercaseString;
            if ([scheme isEqual:@"http"] || [scheme isEqual:@"https"]) {
                NSString *urlString = match.URL.absoluteString ?: [value substringWithRange:match.range];
                [attr addAttributes:@{
                    NSForegroundColorAttributeName:linkColor,
                    NSUnderlineStyleAttributeName:@(NSUnderlineStyleSingle),
                    OTInlineLinkURLAttribute:urlString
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
        NSMutableIndexSet *used = [codeRanges mutableCopy];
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
        OTApplyFindHighlight(attr, highlightQuery, size, NO, activeFindOcc, occCursor);
    }
    return attr;
}

static CGFloat paragraphRichEx(OTChatSurface *parent, NSString *text, CGFloat x, CGFloat y, CGFloat width,
                               CGFloat size, NSColor *color, BOOL italic, NSString *highlightQuery,
                               NSArray<NSString *> *mentionNames, NSString *accountLabel,
                               BOOL outgoingBubble, NSInteger activeFindOcc, NSInteger *occCursor,
                               void (^onOpenURL)(NSString *url)) {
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
    BOOL styled = !italic && value.length && (highlightQuery.length || [value containsString:@"@"] || [value containsString:@":"] || [value containsString:@"`"] || [value containsString:@"*"] || [value containsString:@"~~"]);
    if (styled) {
        NSAttributedString *attr = OTStyledMessageBody(value,size,color,mentionNames,accountLabel,outgoingBubble,highlightQuery,activeFindOcc,occCursor);
        if (field) {
            field.onOpenURL = onOpenURL;
            if (field.preferredMaxLayoutWidth != width) field.preferredMaxLayoutWidth = width;
            if (field.tag != 9001 || ![field.attributedStringValue isEqualToAttributedString:attr]) {
                field.attributedStringValue = attr;
                field.tag = 9001;
                [field.window invalidateCursorRectsForView:field];
            }
        } else {
            cell.attributedStringValue = attr;
        }
    } else if (field) {
        field.onOpenURL = nil;
        if (![field.font isEqual:font]) field.font = font;
        if (![field.textColor isEqual:color]) field.textColor = color;
        if (field.preferredMaxLayoutWidth != width) field.preferredMaxLayoutWidth = width;
        if (field.tag == 9001 || ![field.stringValue isEqual:value] || field.attributedStringValue.length != value.length) {
            field.stringValue = value;
            field.tag = 0;
            [field.window invalidateCursorRectsForView:field];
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
    return paragraphRichEx(parent, text, x, y, width, size, color, NO, nil, nil, nil, NO, -1, NULL, nil);
}

static void OTApplyCodeSyntax(NSMutableAttributedString *attr, NSString *lang, BOOL outgoingBubble) {
    NSString *src = attr.string;
    NSUInteger len = src.length;
    if (!len) return;
    static NSSet<NSString *> *keywords;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        keywords = [NSSet setWithArray:@[
            @"func", @"fn", @"let", @"var", @"const", @"pub", @"priv", @"struct", @"enum",
            @"class", @"return", @"if", @"else", @"for", @"while", @"loop", @"switch",
            @"match", @"import", @"async", @"await", @"try", @"catch", @"true", @"false",
            @"nil", @"null", @"None", @"def", @"from", @"export", @"default", @"type",
            @"interface", @"mut", @"move", @"self", @"Self", @"static", @"void", @"BOOL",
            @"YES", @"NO", @"break", @"continue", @"in", @"as", @"is"
        ]];
    });
    NSString *low = [lang isKindOfClass:NSString.class] ? lang.lowercaseString : @"";
    BOOL isHashLang = [low isEqual:@"py"] || [low isEqual:@"python"] || [low isEqual:@"sh"]
        || [low isEqual:@"bash"] || [low isEqual:@"zsh"] || [low isEqual:@"yaml"] || [low isEqual:@"yml"];
    BOOL isJson = [low isEqual:@"json"];
    NSColor *commentColor = OTColor(0x5E6B85, 0x8A96B2);
    NSColor *stringColor = OTColor(0x166A3E, 0x86D99F);
    NSColor *jsonKeyColor = OTColor(0x1D4F91, 0x8AB4FF);
    NSColor *numberColor = OTColor(0x9E4A00, 0xF5B971);
    NSColor *keywordColor = outgoingBubble ? OTColor(0x4E2EA8, 0xC8AEFF) : OTColor(0x5B35B8, 0xC4A7FF);
    NSColor *typeColor = OTColor(0x0E6378, 0x76D4E8);
    NSFont *keywordFont = [NSFont monospacedSystemFontOfSize:12 weight:NSFontWeightMedium];
    NSUInteger i = 0;
    while (i < len) {
        unichar c = [src characterAtIndex:i];
        unichar next = (i + 1 < len) ? [src characterAtIndex:i + 1] : 0;
        if ((c == '/' && next == '/') || (isHashLang && c == '#')) {
            NSUInteger start = i;
            while (i < len && [src characterAtIndex:i] != '\n') i++;
            [attr addAttribute:NSForegroundColorAttributeName value:commentColor range:NSMakeRange(start, i - start)];
            continue;
        }
        if (c == '/' && next == '*') {
            NSUInteger start = i;
            i += 2;
            while (i + 1 < len) {
                if ([src characterAtIndex:i] == '*' && [src characterAtIndex:i + 1] == '/') {
                    i += 2;
                    break;
                }
                i++;
            }
            if (i == len - 1) i = len;
            [attr addAttribute:NSForegroundColorAttributeName value:commentColor range:NSMakeRange(start, i - start)];
            continue;
        }
        if (c == '"' || c == '\'') {
            unichar quote = c;
            NSUInteger start = i;
            i++;
            while (i < len) {
                unichar sc = [src characterAtIndex:i];
                if (sc == '\\' && i + 1 < len) { i += 2; continue; }
                i++;
                if (sc == quote) break;
                if (sc == '\n') break;
            }
            NSColor *col = stringColor;
            if (isJson && quote == '"') {
                NSUInteger k = i;
                while (k < len && ([src characterAtIndex:k] == ' ' || [src characterAtIndex:k] == '\t')) k++;
                if (k < len && [src characterAtIndex:k] == ':') col = jsonKeyColor;
            }
            [attr addAttribute:NSForegroundColorAttributeName value:col range:NSMakeRange(start, i - start)];
            continue;
        }
        BOOL prevIdent = NO;
        if (i > 0) {
            unichar pc = [src characterAtIndex:i - 1];
            prevIdent = (pc == '_') || [NSCharacterSet.alphanumericCharacterSet characterIsMember:pc];
        }
        if (!prevIdent && c >= '0' && c <= '9') {
            NSUInteger start = i;
            if (c == '0' && (next == 'x' || next == 'X')) {
                i += 2;
                while (i < len) {
                    unichar hc = [src characterAtIndex:i];
                    BOOL isHex = (hc >= '0' && hc <= '9') || (hc >= 'a' && hc <= 'f') || (hc >= 'A' && hc <= 'F') || hc == '_';
                    if (!isHex) break;
                    i++;
                }
            } else {
                while (i < len) {
                    unichar nc = [src characterAtIndex:i];
                    if ((nc >= '0' && nc <= '9') || nc == '.' || nc == '_') i++;
                    else break;
                }
            }
            [attr addAttribute:NSForegroundColorAttributeName value:numberColor range:NSMakeRange(start, i - start)];
            continue;
        }
        if ((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '_') {
            NSUInteger start = i;
            BOOL hasLower = NO;
            while (i < len) {
                unichar ic = [src characterAtIndex:i];
                if ((ic >= 'a' && ic <= 'z') || (ic >= 'A' && ic <= 'Z') || (ic >= '0' && ic <= '9') || ic == '_') {
                    if (ic >= 'a' && ic <= 'z') hasLower = YES;
                    i++;
                } else {
                    break;
                }
            }
            NSRange wr = NSMakeRange(start, i - start);
            NSString *word = [src substringWithRange:wr];
            if ([keywords containsObject:word]) {
                [attr addAttributes:@{NSForegroundColorAttributeName: keywordColor, NSFontAttributeName: keywordFont} range:wr];
            } else if (c >= 'A' && c <= 'Z' && hasLower && wr.length > 1) {
                [attr addAttribute:NSForegroundColorAttributeName value:typeColor range:wr];
            }
            continue;
        }
        i++;
    }
}

static CGFloat codeParagraph(OTChatSurface *parent, NSString *code, CGFloat x, CGFloat y, CGFloat width,
                             NSColor *color, NSString *lang, BOOL outgoingBubble, NSString *highlightQuery,
                             BOOL noWrap, NSInteger activeFindOcc, NSInteger *occCursor) {
    static NSTextFieldCell *sizing;
    if (!sizing) sizing = [[OTParagraph wrappingLabelWithString:@""].cell copy];
    OTParagraph *field = [parent reuse:OTParagraph.class];
    if (parent && !field) {
        field = [OTParagraph wrappingLabelWithString:@""];
        field.selectable = YES;
        [parent addSubview:field];
    }
    NSTextFieldCell *cell = field ? field.cell : sizing;
    NSString *value = code ?: @"";
    NSFont *font = [NSFont monospacedSystemFontOfSize:12 weight:NSFontWeightRegular];
    NSMutableParagraphStyle *ps = [NSMutableParagraphStyle new];
    ps.lineSpacing = 2.0;
    ps.lineBreakMode = noWrap ? NSLineBreakByClipping : NSLineBreakByWordWrapping;
    NSMutableAttributedString *attr = [[NSMutableAttributedString alloc] initWithString:value attributes:@{
        NSFontAttributeName:font, NSForegroundColorAttributeName:color, NSParagraphStyleAttributeName:ps
    }];
    OTApplyCodeSyntax(attr, lang, outgoingBubble);
    if (highlightQuery.length && value.length) {
        OTApplyFindHighlight(attr, highlightQuery, 12, YES, activeFindOcc, occCursor);
    }
    if (field) {
        field.onOpenURL = nil;
        field.maximumNumberOfLines = 0;
        CGFloat layoutW = noWrap ? 0 : width;
        if (field.preferredMaxLayoutWidth != layoutW) field.preferredMaxLayoutWidth = layoutW;
        if (field.tag != 9002 || ![field.attributedStringValue isEqualToAttributedString:attr]) {
            field.attributedStringValue = attr;
            field.tag = 9002;
        }
    } else {
        cell.attributedStringValue = attr;
    }
    CGFloat height = ceil([cell cellSizeForBounds:NSMakeRect(0, 0, noWrap ? CGFLOAT_MAX : width, CGFLOAT_MAX)].height);
    if (!field) cell.stringValue = @"";
    field.frame = NSMakeRect(x, y, width, height);
    return y + height;
}

static CGFloat headlineParagraph(OTChatSurface *parent, NSString *subject, CGFloat x, CGFloat y, CGFloat width,
                                 NSColor *color, NSString *highlightQuery,
                                 NSInteger activeFindOcc, NSInteger *occCursor) {
    static NSTextFieldCell *sizing;
    if (!sizing) sizing = [[OTParagraph wrappingLabelWithString:@""].cell copy];
    OTParagraph *field = [parent reuse:OTParagraph.class];
    if (parent && !field) {
        field = [OTParagraph wrappingLabelWithString:@""];
        field.selectable = YES;
        [parent addSubview:field];
    }
    NSTextFieldCell *cell = field ? field.cell : sizing;
    NSString *value = subject ?: @"";
    NSFont *font = [NSFont systemFontOfSize:16 weight:NSFontWeightBold];
    NSMutableParagraphStyle *ps = [NSMutableParagraphStyle new];
    ps.lineSpacing = 1.0;
    NSMutableAttributedString *attr = [[NSMutableAttributedString alloc] initWithString:value attributes:@{
        NSFontAttributeName:font, NSForegroundColorAttributeName:color, NSParagraphStyleAttributeName:ps
    }];
    if (highlightQuery.length && value.length) {
        OTApplyFindHighlight(attr, highlightQuery, 16, NO, activeFindOcc, occCursor);
    }
    if (field) {
        field.onOpenURL = nil;
        if (field.preferredMaxLayoutWidth != width) field.preferredMaxLayoutWidth = width;
        if (field.tag != 9003 || ![field.attributedStringValue isEqualToAttributedString:attr]) {
            field.attributedStringValue = attr;
            field.tag = 9003;
        }
    } else {
        cell.attributedStringValue = attr;
    }
    CGFloat height = ceil([cell cellSizeForBounds:NSMakeRect(0, 0, width, CGFLOAT_MAX)].height);
    if (!field) cell.stringValue = @"";
    field.frame = NSMakeRect(x, y, width, height);
    return y + height;
}

static BOOL OTMessageHasRichBlocks(NSString *body) {
    if (![body isKindOfClass:NSString.class] || !body.length) return NO;
    return [body containsString:@"```"] || [body hasPrefix:@"> "] || [body containsString:@"\n> "]
        || [body isEqual:@">"] || [body containsString:@"\n>"];
}

static NSArray<NSDictionary *> *OTSplitMessageBlocks(NSString *body) {
    if (![body isKindOfClass:NSString.class] || !body.length) return @[];
    NSArray<NSString *> *lines = [body componentsSeparatedByString:@"\n"];
    NSMutableArray<NSDictionary *> *blocks = [NSMutableArray array];
    NSUInteger i = 0;
    while (i < lines.count) {
        NSString *line = lines[i];
        NSString *trimmed = [line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if ([trimmed hasPrefix:@"```"]) {
            NSString *lang = [[trimmed substringFromIndex:3] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
            i++;
            NSMutableArray<NSString *> *codeLines = [NSMutableArray array];
            while (i < lines.count) {
                NSString *cl = lines[i];
                NSString *ct = [cl stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
                if ([ct hasPrefix:@"```"]) {
                    i++;
                    break;
                }
                [codeLines addObject:cl];
                i++;
            }
            [blocks addObject:@{@"kind": @1, @"lang": lang ?: @"", @"text": [codeLines componentsJoinedByString:@"\n"]}];
            continue;
        }
        if ([line hasPrefix:@"> "] || [line isEqual:@">"]) {
            NSMutableArray<NSString *> *qLines = [NSMutableArray array];
            while (i < lines.count) {
                NSString *ql = lines[i];
                if ([ql hasPrefix:@"> "]) [qLines addObject:[ql substringFromIndex:2]];
                else if ([ql isEqual:@">"]) [qLines addObject:@""];
                else break;
                i++;
            }
            [blocks addObject:@{@"kind": @2, @"text": [qLines componentsJoinedByString:@"\n"]}];
            continue;
        }
        NSMutableArray<NSString *> *tLines = [NSMutableArray array];
        while (i < lines.count) {
            NSString *tl = lines[i];
            NSString *tt = [tl stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
            if ([tt hasPrefix:@"```"] || [tl hasPrefix:@"> "] || [tl isEqual:@">"]) break;
            [tLines addObject:tl];
            i++;
        }
        while (tLines.count && ![tLines.firstObject stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet].length) {
            [tLines removeObjectAtIndex:0];
        }
        while (tLines.count && ![tLines.lastObject stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet].length) {
            [tLines removeLastObject];
        }
        if (tLines.count) {
            [blocks addObject:@{@"kind": @0, @"text": [tLines componentsJoinedByString:@"\n"]}];
        }
    }
    return blocks;
}

static NSUInteger OTCountSubstringOccurrences(NSString *haystack, NSString *needle) {
    if (!haystack.length || !needle.length) return 0;
    NSUInteger count = 0;
    NSRange searchRange = NSMakeRange(0, haystack.length);
    while (searchRange.location < haystack.length) {
        NSRange hit = [haystack rangeOfString:needle options:NSCaseInsensitiveSearch range:searchRange];
        if (hit.location == NSNotFound || hit.length == 0) break;
        count++;
        searchRange = NSMakeRange(NSMaxRange(hit), haystack.length - NSMaxRange(hit));
    }
    return count;
}

static NSUInteger OTCountMessageFindOccurrences(NSDictionary *msg, NSString *query) {
    if (![msg isKindOfClass:NSDictionary.class] || [msg[@"deleted"] boolValue] || !query.length) return 0;
    NSUInteger total = 0;
    NSString *subject = msg[@"subject"];
    if ([subject isKindOfClass:NSString.class] && subject.length) {
        total += OTCountSubstringOccurrences(subject, query);
    }
    NSArray<NSString *> *inlineImages = OTMessageInlineImages(msg);
    NSString *body = msg[@"body"];
    BOOL hideBody = inlineImages.count > 0 && [body isEqual:@"[Attachment]"];
    if (!hideBody && [body isKindOfClass:NSString.class] && body.length) {
        if (!OTMessageHasRichBlocks(body)) {
            NSString *plain = body;
            NSArray<NSDictionary *> *spans = @[];
            if ([body containsString:@"`"] || [body containsString:@"*"] || [body containsString:@"~~"]) {
                OTParseInlineMarkdown(body, &plain, &spans);
            }
            total += OTCountSubstringOccurrences(plain, query);
        } else {
            for (NSDictionary *block in OTSplitMessageBlocks(body)) {
                NSInteger kind = [block[@"kind"] integerValue];
                NSString *text = block[@"text"] ?: @"";
                if (kind == 1) {
                    total += OTCountSubstringOccurrences(text, query);
                } else {
                    NSString *plain = text;
                    NSArray<NSDictionary *> *spans = @[];
                    if ([text containsString:@"`"] || [text containsString:@"*"] || [text containsString:@"~~"]) {
                        OTParseInlineMarkdown(text, &plain, &spans);
                    }
                    total += OTCountSubstringOccurrences(plain, query);
                }
            }
        }
    }
    return total;
}

static void avatar(OTChatSurface *parent, NSString *initials, NSString *name, NSRect frame, BOOL channel, NSString *userID) {
    if (!parent) return;
    OTAvatar *view = [parent reuse:OTAvatar.class];
    if (!view) {
        view = [OTAvatar new];
        [parent addSubview:view];
    }
    view.frame = frame;
    [view configure:name initials:initials channel:channel userID:userID];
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
    NSString *subject = [message[@"subject"] isKindOfClass:NSString.class]
        ? [message[@"subject"] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] : @"";
    if (subject.length) return [subject stringByReplacingOccurrencesOfString:@"\n" withString:@" "];
    NSString *text = OTStripMarkdownSummary(message[@"body"]);
    if (!text.length || [text isEqual:@"[Attachment]"]) text = [message[@"file_attachments"] firstObject][@"name"];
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
- (BOOL)toggleMarkdownWrapper:(NSString *)delim {
    if (!delim.length) return NO;
    NSRange sel = self.selectedRange;
    NSString *text = self.string ?: @"";
    NSUInteger dlen = delim.length;
    if (sel.length >= dlen * 2) {
        NSString *selected = [text substringWithRange:sel];
        if ([selected hasPrefix:delim] && [selected hasSuffix:delim]) {
            NSString *inner = [selected substringWithRange:NSMakeRange(dlen, selected.length - dlen * 2)];
            if ([self shouldChangeTextInRange:sel replacementString:inner]) {
                [self replaceCharactersInRange:sel withString:inner];
                [self didChangeText];
                self.selectedRange = NSMakeRange(sel.location, inner.length);
            }
            return YES;
        }
    }
    if (sel.location >= dlen && NSMaxRange(sel) + dlen <= text.length) {
        NSString *before = [text substringWithRange:NSMakeRange(sel.location - dlen, dlen)];
        NSString *after = [text substringWithRange:NSMakeRange(NSMaxRange(sel), dlen)];
        if ([before isEqual:delim] && [after isEqual:delim]) {
            NSRange full = NSMakeRange(sel.location - dlen, sel.length + dlen * 2);
            NSString *inner = [text substringWithRange:sel];
            if ([self shouldChangeTextInRange:full replacementString:inner]) {
                [self replaceCharactersInRange:full withString:inner];
                [self didChangeText];
                self.selectedRange = NSMakeRange(full.location, inner.length);
            }
            return YES;
        }
    }
    NSString *inner = [text substringWithRange:sel];
    NSString *wrapped = [NSString stringWithFormat:@"%@%@%@", delim, inner, delim];
    if ([self shouldChangeTextInRange:sel replacementString:wrapped]) {
        [self replaceCharactersInRange:sel withString:wrapped];
        [self didChangeText];
        self.selectedRange = NSMakeRange(sel.location + dlen, inner.length);
    }
    return YES;
}
- (BOOL)performKeyEquivalent:(NSEvent *)event {
    if (self.window.firstResponder == self && !self.hasMarkedText) {
        NSEventModifierFlags flags = event.modifierFlags & NSEventModifierFlagDeviceIndependentFlagsMask;
        NSString *key = event.charactersIgnoringModifiers.lowercaseString;
        if (flags == NSEventModifierFlagCommand && [key isEqual:@"b"]) return [self toggleMarkdownWrapper:@"**"];
        if (flags == (NSEventModifierFlagCommand | NSEventModifierFlagShift) && [key isEqual:@"i"]) return [self toggleMarkdownWrapper:@"*"];
        if (flags == NSEventModifierFlagCommand && [key isEqual:@"e"]) return [self toggleMarkdownWrapper:@"`"];
        if (flags == (NSEventModifierFlagCommand | NSEventModifierFlagShift) && [key isEqual:@"x"]) return [self toggleMarkdownWrapper:@"~~"];
    }
    return [super performKeyEquivalent:event];
}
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
@property CGFloat actionDividerX;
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
    _actionDividerX = 0;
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
            ? NSColor.labelColor : [OTColor(0x1E2942,0xDCE6FF) colorWithAlphaComponent:dark ? 0.24 : 0.14];
        [border setStroke];
        pill.lineWidth = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast ? 1 : 0.5;
        [pill stroke];
        if (_actionDividerX > 0) {
            [border setFill];
            NSRectFillUsingOperation(NSMakeRect(_actionDividerX, NSMinY(pillRect) + 7, 0.5, MAX(1, NSHeight(pillRect) - 14)), NSCompositingOperationSourceOver);
        }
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
@property BOOL activeChip;
@property BOOL quickReactActive;
@property BOOL emojiGlyph;
@property NSColor *pillTint;
@property NSUInteger copiedSerial;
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
    if (_activeChip) {
        NSRect pillRect = NSInsetRect(self.bounds, 0.5, 1.5);
        CGFloat r = NSHeight(pillRect) / 2;
        NSBezierPath *pill = [NSBezierPath bezierPathWithRoundedRect:pillRect xRadius:r yRadius:r];
        [OTSelection() setFill];
        [pill fill];
        NSDictionary *attrs = @{
            NSFontAttributeName: [NSFont systemFontOfSize:11.5 weight:NSFontWeightSemibold],
            NSForegroundColorAttributeName: NSColor.whiteColor
        };
        NSSize tsz = [self.title sizeWithAttributes:attrs];
        [self.title drawAtPoint:NSMakePoint(round(NSMidX(self.bounds) - tsz.width / 2), round(NSMidY(self.bounds) - tsz.height / 2)) withAttributes:attrs];
        return;
    }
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
        if (isRowAction && _quickReactActive) {
            BOOL dark = OTIsDarkAppearance(self.effectiveAppearance);
            NSBezierPath *activePill = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, 2.5, 3) xRadius:10 yRadius:10];
            [[OTAccent() colorWithAlphaComponent:dark ? 0.34 : 0.24] setFill];
            [activePill fill];
            [[OTAccent() colorWithAlphaComponent:dark ? 0.60 : 0.45] setStroke];
            activePill.lineWidth = 0.5;
            [activePill stroke];
        } else if (isRowAction && _hovered) {
            [OTHoverFill() setFill];
            [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds,2,2) xRadius:11 yRadius:11] fill];
        }
        if (isRowAction && _emojiGlyph) {
            NSDictionary *attrs = @{NSFontAttributeName: [NSFont systemFontOfSize:13.5]};
            NSSize tsz = [self.title sizeWithAttributes:attrs];
            [self.title drawAtPoint:NSMakePoint(round(NSMidX(self.bounds) - tsz.width / 2), round(NSMidY(self.bounds) - tsz.height / 2)) withAttributes:attrs];
            return;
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
@property NSInteger highlightOccurrence;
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
        self.highlightOccurrence = -1;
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

static NSSize OTInlineImageBoxSize(NSString *url, CGFloat maxWidth, BOOL multi) {
    NSImage *cached = [OTMediaStore.shared cachedImageForURL:url];
    BOOL hasSize = cached && cached.isValid && cached.size.width > 0 && cached.size.height > 0;
    if (multi) {
        CGFloat cellW = MAX(80, floor((maxWidth - 6) / 2));
        if (hasSize) {
            CGFloat h = MAX(88, MIN(152, round(cellW * cached.size.height / cached.size.width)));
            return NSMakeSize(cellW, h);
        }
        return NSMakeSize(cellW, 128);
    }
    CGFloat maxW = maxWidth <= 360 ? maxWidth : MIN(maxWidth, 300);
    if (hasSize) {
        CGFloat iw = cached.size.width, ih = cached.size.height;
        CGFloat scale = MIN(maxW / iw, 240.0 / ih);
        if (scale > 1.0 && iw >= 110 && ih >= 76) scale = 1.0;
        CGFloat w = MAX(MIN(maxW, 110), MIN(maxW, round(iw * scale)));
        CGFloat h = MAX(76, MIN(240, round(ih * scale)));
        return NSMakeSize(w, h);
    }
    return NSMakeSize(MIN(maxWidth, 280), 124);
}

static BOOL OTMessageHasAnyMedia(NSDictionary *msg) {
    if (OTMessageInlineImages(msg).count > 0) return YES;
    for (NSDictionary *file in msg[@"file_attachments"]) {
        if (OTIsImageFileName(file[@"name"])) return YES;
    }
    return NO;
}

static BOOL OTModelReferencesMediaURL(NSDictionary *model, NSString *url, BOOL authChanged) {
    for (NSDictionary *msg in model[@"messages"]) {
        if (authChanged) {
            if (OTMessageHasAnyMedia(msg)) return YES;
            for (NSDictionary *reply in msg[@"replies"]) {
                if (OTMessageHasAnyMedia(reply)) return YES;
            }
            continue;
        }
        if ([OTMessageInlineImages(msg) containsObject:url] || [msg[@"url"] isEqual:url]) return YES;
        for (NSDictionary *file in msg[@"file_attachments"]) {
            if ([file[@"url"] isEqual:url]) return YES;
        }
        for (NSDictionary *reply in msg[@"replies"]) {
            if ([OTMessageInlineImages(reply) containsObject:url] || [reply[@"url"] isEqual:url]) return YES;
            for (NSDictionary *file in reply[@"file_attachments"]) {
                if ([file[@"url"] isEqual:url]) return YES;
            }
        }
    }
    return NO;
}

static void OTSaveImageWithPanel(NSWindow *window, NSImage *image, NSData *data, NSString *suggestedName) {
    NSData *payload = data;
    if (!payload.length && image) {
        NSData *tiff = image.TIFFRepresentation;
        NSBitmapImageRep *rep = tiff ? [NSBitmapImageRep imageRepWithData:tiff] : nil;
        payload = [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    }
    if (!payload.length) return;
    NSSavePanel *panel = [NSSavePanel savePanel];
    panel.nameFieldStringValue = suggestedName.length ? suggestedName : @"image.png";
    [panel beginSheetModalForWindow:window completionHandler:^(NSModalResponse result) {
        if (result == NSModalResponseOK && panel.URL) {
            [payload writeToURL:panel.URL options:NSDataWritingAtomic error:nil];
        }
    }];
}

static void OTCopyImageToPasteboard(NSImage *image) {
    if (!image) return;
    NSPasteboard *pb = NSPasteboard.generalPasteboard;
    [pb clearContents];
    [pb writeObjects:@[image]];
}

static NSString *OTMediaCaptionForMessage(NSDictionary *msg, NSString *url) {
    for (NSDictionary *file in msg[@"file_attachments"]) {
        if ([file[@"url"] isEqual:url] && [file[@"name"] length]) return file[@"name"];
    }
    for (NSString *att in msg[@"attachments"]) {
        if (![att isKindOfClass:NSString.class]) continue;
        if ([att hasPrefix:@"Image: "] && att.length > 7) return [att substringFromIndex:7];
        if ([att hasPrefix:@"GIF: "] && att.length > 5) return [att substringFromIndex:5];
    }
    NSString *body = [msg[@"body"] isKindOfClass:NSString.class]
        ? [msg[@"body"] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] : @"";
    if (body.length && ![body isEqual:@"Attachment"] && ![body isEqual:@"[Attachment]"]) {
        return [body stringByReplacingOccurrencesOfString:@"\n" withString:@" "];
    }
    return @"Shared Image";
}

@interface OTScrollFadeOverlay : NSView
@end
@implementation OTScrollFadeOverlay
- (BOOL)isFlipped { return YES; }
- (NSView *)hitTest:(NSPoint)point { return nil; }
- (void)drawRect:(NSRect)dirty {
    NSColor *base = OTCanvas();
    NSGradient *grad = [[NSGradient alloc] initWithStartingColor:base endingColor:[base colorWithAlphaComponent:0.0]];
    [grad drawInRect:self.bounds angle:90];
}
@end

@interface OTInlineMediaButton : NSButton
@property BOOL hovered;
@property BOOL loaded;
@property BOOL suppressBorder;
@property(copy) NSArray<NSString *> *mediaURLs;
@property NSUInteger mediaIndex;
@property(copy) NSString *mediaCaption;
@end

@implementation OTInlineMediaButton
- (instancetype)initWithFrame:(NSRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.bordered = NO;
        self.title = @"";
        self.transparent = NO;
        NSTrackingAreaOptions options = NSTrackingMouseEnteredAndExited | NSTrackingInVisibleRect | NSTrackingActiveInKeyWindow;
        [self addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect options:options owner:self userInfo:nil]];
    }
    return self;
}
- (void)mouseEntered:(NSEvent *)event { _hovered = YES; self.needsDisplay = YES; }
- (void)mouseExited:(NSEvent *)event { _hovered = NO; self.needsDisplay = YES; }
- (BOOL)becomeFirstResponder { self.needsDisplay = YES; return [super becomeFirstResponder]; }
- (BOOL)resignFirstResponder { self.needsDisplay = YES; return [super resignFirstResponder]; }
- (void)drawRect:(NSRect)dirty {
    if (_loaded && !_suppressBorder) {
        NSBezierPath *border = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, 0.5, 0.5) xRadius:9.5 yRadius:9.5];
        border.lineWidth = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast ? 1.0 : 0.5;
        [OTControlStroke() setStroke];
        [border stroke];
    }
    BOOL focused = self.window.firstResponder == self;
    BOOL showBadge = _loaded && (_hovered || focused || NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast);
    if (showBadge) {
        NSRect pill = NSMakeRect(NSWidth(self.bounds) - 30, NSHeight(self.bounds) - 30, 24, 24);
        [[NSColor colorWithSRGBRed:0.08 green:0.10 blue:0.16 alpha:0.74] setFill];
        [[NSBezierPath bezierPathWithOvalInRect:pill] fill];
        [[NSColor.whiteColor colorWithAlphaComponent:0.22] setStroke];
        NSBezierPath *ring = [NSBezierPath bezierPathWithOvalInRect:NSInsetRect(pill, 0.5, 0.5)];
        ring.lineWidth = 0.5;
        [ring stroke];
        NSImage *raw = [NSImage imageWithSystemSymbolName:@"arrow.up.left.and.arrow.down.right" accessibilityDescription:nil];
        raw = [raw imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:10.5 weight:NSFontWeightSemibold]];
        NSSize isz = raw.size;
        NSImage *tinted = [[NSImage alloc] initWithSize:isz];
        [tinted lockFocusFlipped:NO];
        [raw drawInRect:NSMakeRect(0, 0, isz.width, isz.height) fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1.0 respectFlipped:NO hints:nil];
        [NSColor.whiteColor set];
        NSRectFillUsingOperation(NSMakeRect(0, 0, isz.width, isz.height), NSCompositingOperationSourceAtop);
        [tinted unlockFocus];
        [tinted drawInRect:NSMakeRect(round(NSMidX(pill) - isz.width / 2), round(NSMidY(pill) - isz.height / 2), isz.width, isz.height)
                  fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1.0 respectFlipped:YES hints:nil];
    }
    if (focused) {
        NSBezierPath *outline = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, 1, 1) xRadius:10 yRadius:10];
        outline.lineWidth = 2;
        [OTAccent() setStroke];
        [outline stroke];
    }
}
@end

@interface OTLightboxButton : NSButton
@property BOOL hovered;
@property BOOL iconOnly;
@property(copy) NSString *symbolName;
@end

@implementation OTLightboxButton
- (instancetype)initWithFrame:(NSRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.bordered = NO;
        self.font = [NSFont systemFontOfSize:12 weight:NSFontWeightMedium];
        NSTrackingAreaOptions options = NSTrackingMouseEnteredAndExited | NSTrackingInVisibleRect | NSTrackingActiveInKeyWindow;
        [self addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect options:options owner:self userInfo:nil]];
    }
    return self;
}
- (void)mouseEntered:(NSEvent *)event { _hovered = YES; self.needsDisplay = YES; }
- (void)mouseExited:(NSEvent *)event { _hovered = NO; self.needsDisplay = YES; }
- (CGFloat)preferredWidth {
    if (_iconOnly) return 28;
    CGFloat iconW = _symbolName.length ? 18 : 0;
    CGFloat textW = ceil([self.title sizeWithAttributes:@{NSFontAttributeName: self.font}].width);
    return MAX(54, iconW + textW + 20);
}
- (void)drawRect:(NSRect)dirty {
    NSRect rect = NSInsetRect(self.bounds, 0.5, 0.5);
    NSBezierPath *pill = [NSBezierPath bezierPathWithRoundedRect:rect xRadius:6 yRadius:6];
    BOOL active = self.enabled;
    NSColor *fill = self.highlighted && active ? OTColor(0xDFE4F0, 0x39435B)
        : _hovered && active ? OTColor(0xEEF1F8, 0x323B50)
        : OTColor(0xFFFFFF, 0x2B3347);
    [fill setFill];
    [pill fill];
    [OTControlStroke() setStroke];
    pill.lineWidth = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast ? 1.0 : 0.5;
    [pill stroke];
    NSColor *ink = active ? NSColor.labelColor : [OTSecondary() colorWithAlphaComponent:0.55];
    NSImage *icon = _symbolName.length
        ? [[NSImage imageWithSystemSymbolName:_symbolName accessibilityDescription:nil]
            imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:11.5 weight:NSFontWeightMedium]]
        : nil;
    NSImage *tinted = nil;
    if (icon) {
        NSSize isz = icon.size;
        tinted = [[NSImage alloc] initWithSize:isz];
        [tinted lockFocusFlipped:NO];
        [icon drawInRect:NSMakeRect(0, 0, isz.width, isz.height) fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1.0 respectFlipped:NO hints:nil];
        [ink set];
        NSRectFillUsingOperation(NSMakeRect(0, 0, isz.width, isz.height), NSCompositingOperationSourceAtop);
        [tinted unlockFocus];
    }
    if (_iconOnly && tinted) {
        NSSize isz = tinted.size;
        [tinted drawInRect:NSMakeRect(round((NSWidth(self.bounds) - isz.width) / 2), round((NSHeight(self.bounds) - isz.height) / 2), isz.width, isz.height)
                  fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1.0 respectFlipped:YES hints:nil];
        return;
    }
    NSDictionary *attrs = @{NSFontAttributeName: self.font, NSForegroundColorAttributeName: ink};
    NSSize tsz = [self.title sizeWithAttributes:attrs];
    CGFloat iconGap = tinted ? tinted.size.width + 5 : 0;
    CGFloat totalW = iconGap + tsz.width;
    CGFloat startX = round((NSWidth(self.bounds) - totalW) / 2);
    if (tinted) {
        NSSize isz = tinted.size;
        [tinted drawInRect:NSMakeRect(startX, round((NSHeight(self.bounds) - isz.height) / 2), isz.width, isz.height)
                  fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1.0 respectFlipped:YES hints:nil];
        startX += iconGap;
    }
    [self.title drawAtPoint:NSMakePoint(startX, round((NSHeight(self.bounds) - tsz.height) / 2)) withAttributes:attrs];
}
@end

@interface OTLightboxFrameBorder : NSView
@end
@implementation OTLightboxFrameBorder
- (NSView *)hitTest:(NSPoint)point { return nil; }
- (void)drawRect:(NSRect)dirty {
    NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, 0.25, 0.25) xRadius:6 yRadius:6];
    path.lineWidth = 0.5;
    BOOL dark = OTIsDarkAppearance(self.effectiveAppearance);
    [[(dark ? NSColor.whiteColor : NSColor.blackColor) colorWithAlphaComponent:0.12] setStroke];
    [path stroke];
}
@end

@interface OTLightboxRootView : NSView
@property(copy) void (^onLayout)(void);
@end
@implementation OTLightboxRootView
- (BOOL)isFlipped { return YES; }
- (void)layout {
    [super layout];
    if (_onLayout) _onLayout();
}
- (void)drawRect:(NSRect)dirty {
    [OTColor(0xECEFF5, 0x10131C) setFill];
    NSRectFillUsingOperation(self.bounds, NSCompositingOperationSourceOver);
}
@end

@interface OTLightboxHeader : NSView
@end
@implementation OTLightboxHeader
- (BOOL)isFlipped { return YES; }
- (void)drawRect:(NSRect)dirty {
    [OTColor(0xF7F8FC, 0x1A1F2C) setFill];
    NSRectFillUsingOperation(self.bounds, NSCompositingOperationSourceOver);
    [OTControlStroke() setFill];
    NSRectFillUsingOperation(NSMakeRect(0, NSHeight(self.bounds) - 0.5, NSWidth(self.bounds), 0.5), NSCompositingOperationSourceOver);
}
@end

@interface OTLightboxDocView : NSView
@property NSRect imageFrame;
@property BOOL hasImage;
@end
@implementation OTLightboxDocView
- (BOOL)isFlipped { return YES; }
- (void)drawRect:(NSRect)dirty {
    if (!_hasImage || NSIsEmptyRect(_imageFrame)) return;
    [NSGraphicsContext saveGraphicsState];
    NSShadow *shadow = [NSShadow new];
    shadow.shadowOffset = NSMakeSize(0, -4);
    shadow.shadowBlurRadius = 16;
    shadow.shadowColor = [NSColor.blackColor colorWithAlphaComponent:OTIsDarkAppearance(self.effectiveAppearance) ? 0.38 : 0.15];
    [shadow set];
    [OTColor(0xFFFFFF, 0x1A1F2C) setFill];
    [[NSBezierPath bezierPathWithRoundedRect:_imageFrame xRadius:6 yRadius:6] fill];
    [NSGraphicsContext restoreGraphicsState];
}
@end

@interface OTImageLightbox : NSPanel <NSWindowDelegate>
@property(nonatomic, copy) NSArray<NSString *> *urls;
@property(nonatomic) NSUInteger currentIndex;
@property(nonatomic, copy) NSString *captionText;
@property(nonatomic, strong) NSImage *currentImage;
@property(nonatomic, strong) NSData *currentData;
@property(nonatomic) BOOL zoomedIn;
@property(nonatomic, copy) OTEmit emit;
@end

@implementation OTImageLightbox {
    OTLightboxRootView *_root;
    OTLightboxHeader *_header;
    NSTextField *_titleLabel;
    NSTextField *_metaLabel;
    OTLightboxButton *_prevBtn;
    OTLightboxButton *_nextBtn;
    OTLightboxButton *_zoomBtn;
    OTLightboxButton *_copyBtn;
    OTLightboxButton *_saveBtn;
    OTLightboxButton *_openBtn;
    NSScrollView *_scroll;
    OTLightboxDocView *_doc;
    NSImageView *_imageView;
    OTLightboxFrameBorder *_imageBorder;
    NSTextField *_placeholder;
}

- (instancetype)init {
    NSRect frame = NSMakeRect(0, 0, 920, 680);
    NSWindowStyleMask style = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable | NSWindowStyleMaskFullSizeContentView;
    if ((self = [super initWithContentRect:frame styleMask:style backing:NSBackingStoreBuffered defer:NO])) {
        self.title = @"Image Viewer";
        self.titleVisibility = NSWindowTitleHidden;
        self.titlebarAppearsTransparent = YES;
        NSToolbar *tb = [[NSToolbar alloc] initWithIdentifier:@"OTImageLightboxToolbar"];
        self.toolbar = tb;
        self.toolbarStyle = NSWindowToolbarStyleUnified;
        self.titlebarSeparatorStyle = NSTitlebarSeparatorStyleNone;
        self.releasedWhenClosed = NO;
        self.minSize = NSMakeSize(520, 380);
        self.delegate = self;
        _root = [[OTLightboxRootView alloc] initWithFrame:frame];
        __weak OTImageLightbox *weakSelf = self;
        _root.onLayout = ^{ [weakSelf layoutContents]; };
        self.contentView = _root;
        _header = [[OTLightboxHeader alloc] initWithFrame:NSMakeRect(0, 0, NSWidth(frame), 52)];
        [_root addSubview:_header];
        _titleLabel = [NSTextField labelWithString:@""];
        _titleLabel.font = [NSFont systemFontOfSize:13.5 weight:NSFontWeightSemibold];
        _titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        _metaLabel = [NSTextField labelWithString:@""];
        _metaLabel.font = OTTabularFont(11.5, NSFontWeightRegular);
        _metaLabel.textColor = OTSecondary();
        _metaLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [_header addSubview:_titleLabel];
        [_header addSubview:_metaLabel];
        _prevBtn = [self barButton:@"Previous image" icon:@"chevron.left" iconOnly:YES action:@selector(goPrev:)];
        _nextBtn = [self barButton:@"Next image" icon:@"chevron.right" iconOnly:YES action:@selector(goNext:)];
        _zoomBtn = [self barButton:@"200%" icon:@"plus.magnifyingglass" iconOnly:NO action:@selector(toggleZoom:)];
        _copyBtn = [self barButton:@"Copy Image" icon:nil iconOnly:NO action:@selector(copyCurrent:)];
        _saveBtn = [self barButton:@"Save As…" icon:nil iconOnly:NO action:@selector(saveCurrent:)];
        _openBtn = [self barButton:@"Open in Browser" icon:nil iconOnly:NO action:@selector(openCurrent:)];
        for (NSButton *b in @[_prevBtn, _nextBtn, _zoomBtn, _copyBtn, _saveBtn, _openBtn]) [_header addSubview:b];
        _scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 52, NSWidth(frame), NSHeight(frame) - 52)];
        _scroll.automaticallyAdjustsContentInsets = NO;
        _scroll.hasVerticalScroller = YES;
        _scroll.hasHorizontalScroller = YES;
        _scroll.autohidesScrollers = YES;
        _scroll.drawsBackground = NO;
        _scroll.allowsMagnification = YES;
        _scroll.minMagnification = 0.5;
        _scroll.maxMagnification = 4.0;
        _doc = [[OTLightboxDocView alloc] initWithFrame:_scroll.bounds];
        _imageView = [NSImageView new];
        _imageView.imageScaling = NSImageScaleProportionallyUpOrDown;
        _imageView.animates = OTMotionEnabled();
        _imageView.wantsLayer = YES;
        _imageView.layer.cornerRadius = 6;
        _imageView.layer.masksToBounds = YES;
        [_doc addSubview:_imageView];
        _imageBorder = [OTLightboxFrameBorder new];
        [_doc addSubview:_imageBorder];
        _placeholder = [NSTextField labelWithString:@""];
        _placeholder.font = [NSFont systemFontOfSize:13 weight:NSFontWeightMedium];
        _placeholder.textColor = OTSecondary();
        _placeholder.alignment = NSTextAlignmentCenter;
        [_doc addSubview:_placeholder];
        _scroll.documentView = _doc;
        [_root addSubview:_scroll];
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(mediaUpdated:)
            name:OTMediaDidUpdateNotification object:OTMediaStore.shared];
    }
    return self;
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (OTLightboxButton *)barButton:(NSString *)title icon:(NSString *)symbol iconOnly:(BOOL)iconOnly action:(SEL)action {
    OTLightboxButton *b = [[OTLightboxButton alloc] initWithFrame:NSMakeRect(0, 0, iconOnly ? 28 : 64, 26)];
    b.title = iconOnly ? @"" : title;
    b.iconOnly = iconOnly;
    b.symbolName = symbol;
    b.target = self;
    b.action = action;
    b.accessibilityLabel = title;
    b.toolTip = title;
    return b;
}

- (void)updateZoomButtonTitle:(NSString *)title symbol:(NSString *)symbol {
    if (![_zoomBtn.title isEqualToString:title] || ![_zoomBtn.symbolName isEqualToString:symbol]) {
        _zoomBtn.title = title;
        _zoomBtn.symbolName = symbol;
        _zoomBtn.accessibilityLabel = title;
        _zoomBtn.toolTip = title;
        _zoomBtn.needsDisplay = YES;
    }
}

- (void)mediaUpdated:(NSNotification *)note {
    if (!self.visible || _currentIndex >= _urls.count) return;
    if ([note.userInfo[@"avatar"] boolValue]) return;
    NSString *updated = note.userInfo[@"url"];
    if (!updated.length || [updated isEqualToString:_urls[_currentIndex]]) {
        [self refreshCurrent];
    }
}

- (void)openWithURLs:(NSArray<NSString *> *)urls index:(NSUInteger)index caption:(NSString *)caption emit:(OTEmit)emit appearance:(NSAppearance *)appearance {
    if (!urls.count) return;
    self.urls = urls;
    self.currentIndex = MIN(index, urls.count - 1);
    self.captionText = caption ?: @"Shared Image";
    self.emit = emit;
    self.zoomedIn = NO;
    self.appearance = appearance;
    BOOL first = !self.visible;
    [self refreshCurrent];
    [self layoutContents];
    if (first) [self center];
    if (NSApp.activationPolicy == NSApplicationActivationPolicyProhibited) {
        [self orderFront:nil];
    } else {
        [self makeKeyAndOrderFront:nil];
    }
}

- (NSString *)currentURL {
    return _currentIndex < _urls.count ? _urls[_currentIndex] : nil;
}

- (void)refreshCurrent {
    NSString *url = self.currentURL;
    if (!url.length) return;
    _titleLabel.stringValue = _captionText.length ? _captionText : @"Shared Image";
    NSImage *img = [OTMediaStore.shared cachedImageForURL:url];
    NSData *data = [OTMediaStore.shared cachedDataForURL:url];
    self.currentImage = img;
    self.currentData = data;
    _imageView.image = img;
    _imageView.hidden = (img == nil);
    _imageBorder.hidden = (img == nil);
    BOOL multi = _urls.count > 1;
    _prevBtn.hidden = !multi;
    _nextBtn.hidden = !multi;
    _prevBtn.enabled = multi && _currentIndex > 0;
    _nextBtn.enabled = multi && _currentIndex + 1 < _urls.count;
    _zoomBtn.enabled = (img != nil);
    _copyBtn.enabled = (img != nil);
    _saveBtn.enabled = (img != nil || data.length > 0);
    _openBtn.hidden = !OTPublicMediaURL(url);
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    if (multi) [parts addObject:[NSString stringWithFormat:@"%lu of %lu", (unsigned long)(_currentIndex + 1), (unsigned long)_urls.count]];
    if (img && img.isValid && img.size.width > 0 && img.size.height > 0) {
        [parts addObject:[NSString stringWithFormat:@"%ld × %ld", (long)llround(img.size.width), (long)llround(img.size.height)]];
    }
    if (data.length) {
        [parts addObject:[NSByteCountFormatter stringFromByteCount:(long long)data.length countStyle:NSByteCountFormatterCountStyleFile]];
    }
    _metaLabel.stringValue = [parts componentsJoinedByString:@"  ·  "];
    if (!img) {
        NSString *graphURL = OTSharePointGraphImageURL(_captionText, url);
        [OTMediaStore.shared loadURL:url graphURL:graphURL forceRetry:NO];
        _placeholder.hidden = NO;
        _placeholder.stringValue = [OTMediaStore.shared isLoadingURL:url] ? @"Loading image…" : @"Image unavailable";
    } else {
        _placeholder.hidden = YES;
    }
    [self layoutContents];
}

- (void)layoutContents {
    CGFloat w = NSWidth(_root.bounds), h = NSHeight(_root.bounds);
    CGFloat headerH = 52;
    _header.frame = NSMakeRect(0, 0, w, headerH);
    CGFloat controlsInset = 76;
    CGFloat centerY = headerH / 2.0;
    if (!(self.styleMask & NSWindowStyleMaskFullScreen)) {
        NSButton *zoom = [self standardWindowButton:NSWindowZoomButton];
        if (zoom && zoom.window == self && !zoom.hiddenOrHasHiddenAncestor) {
            NSRect zr = [_header convertRect:zoom.bounds fromView:zoom];
            if (NSIntersectsRect(zr, _header.bounds)) {
                controlsInset = NSMaxX(zr) + 12;
                centerY = NSMidY(zr);
            }
        }
    } else {
        controlsInset = 14;
    }
    CGFloat bodyH = MAX(1, h - headerH);
    _scroll.frame = NSMakeRect(0, headerH, w, bodyH);
    CGSize area = _scroll.contentSize;
    BOOL validImg = _currentImage && _currentImage.isValid && _currentImage.size.width > 0 && _currentImage.size.height > 0;
    if (validImg) {
        CGFloat iw = _currentImage.size.width, ih = _currentImage.size.height;
        CGFloat availW = MAX(1, area.width - 48), availH = MAX(1, area.height - 48);
        BOOL fitsNatively = (iw <= availW && ih <= availH);
        CGFloat drawW = iw, drawH = ih;
        if (fitsNatively) {
            CGFloat factor = _zoomedIn ? 2.0 : 1.0;
            drawW = MAX(1, round(iw * factor));
            drawH = MAX(1, round(ih * factor));
            [self updateZoomButtonTitle:_zoomedIn ? @"100%" : @"200%" symbol:_zoomedIn ? @"minus.magnifyingglass" : @"plus.magnifyingglass"];
        } else {
            if (!_zoomedIn) {
                CGFloat scale = MIN(availW / iw, availH / ih);
                drawW = MAX(1, round(iw * scale));
                drawH = MAX(1, round(ih * scale));
            }
            [self updateZoomButtonTitle:_zoomedIn ? @"Fit" : @"Actual Size" symbol:_zoomedIn ? @"minus.magnifyingglass" : @"plus.magnifyingglass"];
        }
        CGFloat docW = MAX(area.width, drawW + 48);
        CGFloat docH = MAX(area.height, drawH + 48);
        _doc.frame = NSMakeRect(0, 0, docW, docH);
        NSRect imgRect = NSMakeRect(round((docW - drawW) / 2), round((docH - drawH) / 2), drawW, drawH);
        _imageView.frame = imgRect;
        _imageBorder.frame = imgRect;
        _doc.imageFrame = imgRect;
        _doc.hasImage = YES;
    } else {
        _doc.frame = NSMakeRect(0, 0, area.width, area.height);
        _doc.hasImage = NO;
        _placeholder.frame = NSMakeRect(20, round((area.height - 22) / 2), MAX(1, area.width - 40), 22);
    }
    _doc.needsDisplay = YES;
    CGFloat right = w - 12;
    NSArray<OTLightboxButton *> *buttons = @[_openBtn, _saveBtn, _copyBtn, _zoomBtn, _nextBtn, _prevBtn];
    for (OTLightboxButton *b in buttons) {
        if (b.hidden) continue;
        CGFloat bw = [b preferredWidth];
        right -= bw;
        b.frame = NSMakeRect(right, round(centerY - 13), bw, 26);
        right -= 6;
    }
    CGFloat textW = MAX(40, right - controlsInset - 8);
    _titleLabel.frame = NSMakeRect(controlsInset, round(centerY - 16), textW, 18);
    _metaLabel.frame = NSMakeRect(controlsInset, round(centerY + 1), textW, 15);
}

- (void)goPrev:(id)sender {
    if (_currentIndex == 0) return;
    _currentIndex -= 1;
    _zoomedIn = NO;
    [self refreshCurrent];
}

- (void)goNext:(id)sender {
    if (_currentIndex + 1 >= _urls.count) return;
    _currentIndex += 1;
    _zoomedIn = NO;
    [self refreshCurrent];
}

- (void)toggleZoom:(id)sender {
    _zoomedIn = !_zoomedIn;
    [self layoutContents];
}

- (void)copyCurrent:(id)sender {
    OTCopyImageToPasteboard(_currentImage);
}

- (void)saveCurrent:(id)sender {
    NSString *name = _captionText.length ? _captionText : @"image.png";
    if (!name.pathExtension.length) name = [name stringByAppendingPathExtension:@"png"];
    OTSaveImageWithPanel(self, _currentImage, _currentData, name);
}

- (void)openCurrent:(id)sender {
    NSString *url = self.currentURL;
    if (url.length && OTPublicMediaURL(url) && _emit) {
        _emit(@"OpenMsgUrl", 0, url, @"");
    }
}

- (BOOL)performKeyEquivalent:(NSEvent *)event {
    if ((event.modifierFlags & NSEventModifierFlagCommand) && [event.charactersIgnoringModifiers.lowercaseString isEqual:@"c"]) {
        [self copyCurrent:nil];
        return YES;
    }
    if ((event.modifierFlags & NSEventModifierFlagCommand) && [event.charactersIgnoringModifiers.lowercaseString isEqual:@"s"]) {
        [self saveCurrent:nil];
        return YES;
    }
    return [super performKeyEquivalent:event];
}

- (void)keyDown:(NSEvent *)event {
    if (event.keyCode == 53 || [event.characters isEqual:@" "]) {
        [self orderOut:nil];
        return;
    }
    if (event.keyCode == 123) {
        [self goPrev:nil];
        return;
    }
    if (event.keyCode == 124) {
        [self goNext:nil];
        return;
    }
    [super keyDown:event];
}
@end

@interface OTEmojiGridButton : NSButton
@property BOOL hovered;
@property BOOL pillMode;
@property BOOL activeReaction;
@property(copy) NSString *displayText;
@property(copy) NSString *emitAction;
@property(copy) NSString *emitValue;
@property unsigned long long emitMsgID;
@end

@implementation OTEmojiGridButton
- (instancetype)initWithFrame:(NSRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.bordered = NO;
        self.title = @"";
        NSTrackingAreaOptions options = NSTrackingMouseEnteredAndExited | NSTrackingInVisibleRect | NSTrackingActiveInKeyWindow;
        [self addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect options:options owner:self userInfo:nil]];
    }
    return self;
}
- (void)mouseEntered:(NSEvent *)event { _hovered = YES; self.needsDisplay = YES; }
- (void)mouseExited:(NSEvent *)event { _hovered = NO; self.needsDisplay = YES; }
- (void)drawRect:(NSRect)dirty {
    BOOL dark = OTIsDarkAppearance(self.effectiveAppearance);
    if (_pillMode) {
        NSBezierPath *pill = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, 0.5, 0.5) xRadius:8 yRadius:8];
        NSColor *fill = _activeReaction
            ? [OTAccent() colorWithAlphaComponent:dark ? 0.34 : 0.18]
            : (_hovered ? OTColor(0xDFE5F2, 0x3A445E) : OTColor(0xEEF1F8, 0x2F374C));
        [fill setFill];
        [pill fill];
        [(_activeReaction ? [OTAccent() colorWithAlphaComponent:dark ? 0.55 : 0.35] : OTControlStroke()) setStroke];
        pill.lineWidth = 0.5;
        [pill stroke];
        NSDictionary *attrs = @{
            NSFontAttributeName: [NSFont systemFontOfSize:11.5 weight:NSFontWeightMedium],
            NSForegroundColorAttributeName: NSColor.labelColor
        };
        NSSize tsz = [_displayText sizeWithAttributes:attrs];
        [_displayText drawAtPoint:NSMakePoint(round(NSMidX(self.bounds) - tsz.width / 2), round(NSMidY(self.bounds) - tsz.height / 2)) withAttributes:attrs];
        return;
    }
    if (_activeReaction) {
        NSBezierPath *pill = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, 1, 1) xRadius:8 yRadius:8];
        [[OTAccent() colorWithAlphaComponent:dark ? 0.34 : 0.18] setFill];
        [pill fill];
        [[OTAccent() colorWithAlphaComponent:dark ? 0.55 : 0.35] setStroke];
        pill.lineWidth = 0.5;
        [pill stroke];
    } else if (_hovered || self.highlighted) {
        NSColor *fill = self.highlighted ? [OTAccent() colorWithAlphaComponent:dark ? 0.28 : 0.18] : OTHoverFill();
        [fill setFill];
        [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, 1, 1) xRadius:8 yRadius:8] fill];
    }
    NSDictionary *attrs = @{NSFontAttributeName: [NSFont systemFontOfSize:20]};
    NSSize tsz = [_displayText sizeWithAttributes:attrs];
    [_displayText drawAtPoint:NSMakePoint(round(NSMidX(self.bounds) - tsz.width / 2), round(NSMidY(self.bounds) - tsz.height / 2)) withAttributes:attrs];
}
@end

@interface OTFlippedDocumentView : NSView
@end
@implementation OTFlippedDocumentView
- (BOOL)isFlipped { return YES; }
@end

@implementation OTCleanSearchFieldCell
- (NSRect)ot_textRect:(NSRect)bounds {
    CGFloat rightPad = self.stringValue.length ? 26 : 10;
    NSRect r = NSMakeRect(NSMinX(bounds) + 30, NSMinY(bounds), MAX(1, NSWidth(bounds) - 30 - rightPad), NSHeight(bounds));
    CGFloat h = ceil([super cellSizeForBounds:NSMakeRect(0, 0, MAX(1, NSWidth(r)), CGFLOAT_MAX)].height);
    if (h < NSHeight(r)) {
        r.origin.y = round(NSMinY(bounds) + (NSHeight(bounds) - h) / 2);
        r.size.height = h;
    }
    return r;
}
- (NSRect)searchButtonRectForBounds:(NSRect)bounds {
    return NSMakeRect(9, round((NSHeight(bounds) - 16) / 2), 16, 16);
}
- (NSRect)cancelButtonRectForBounds:(NSRect)bounds {
    return NSMakeRect(NSWidth(bounds) - 24, round((NSHeight(bounds) - 16) / 2), 16, 16);
}
- (NSRect)searchTextRectForBounds:(NSRect)bounds { return [self ot_textRect:bounds]; }
- (NSRect)drawingRectForBounds:(NSRect)bounds { return [self ot_textRect:bounds]; }
- (NSRect)titleRectForBounds:(NSRect)bounds { return [self ot_textRect:bounds]; }
- (NSRect)editingRectForBounds:(NSRect)bounds { return [self ot_textRect:bounds]; }
- (void)selectWithFrame:(NSRect)rect inView:(NSView *)controlView editor:(NSText *)textObj delegate:(id)delegate start:(NSInteger)selStart length:(NSInteger)selLength {
    [super selectWithFrame:[self ot_textRect:rect] inView:controlView editor:textObj delegate:delegate start:selStart length:selLength];
}
- (void)editWithFrame:(NSRect)rect inView:(NSView *)controlView editor:(NSText *)textObj delegate:(id)delegate event:(NSEvent *)event {
    [super editWithFrame:[self ot_textRect:rect] inView:controlView editor:textObj delegate:delegate event:event];
}
@end

@implementation OTCleanSearchField
+ (Class)cellClass { return OTCleanSearchFieldCell.class; }
- (instancetype)initWithFrame:(NSRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _cornerRadius = 8;
        self.bordered = NO;
        self.bezeled = NO;
        self.drawsBackground = NO;
        self.focusRingType = NSFocusRingTypeNone;
        self.usesSingleLineMode = YES;
        self.font = [NSFont systemFontOfSize:13];
        NSSearchFieldCell *cell = (NSSearchFieldCell *)self.cell;
        NSImage *mag = [[NSImage imageWithSystemSymbolName:@"magnifyingglass" accessibilityDescription:nil]
            imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:12.5 weight:NSFontWeightMedium]];
        if (mag) {
            mag.template = YES;
            cell.searchButtonCell.image = mag;
            cell.searchButtonCell.imageScaling = NSImageScaleProportionallyDown;
        }
    }
    return self;
}
- (BOOL)becomeFirstResponder {
    BOOL ok = [super becomeFirstResponder];
    self.needsDisplay = YES;
    return ok;
}
- (void)textDidBeginEditing:(NSNotification *)note {
    [super textDidBeginEditing:note];
    self.needsDisplay = YES;
}
- (void)textDidEndEditing:(NSNotification *)note {
    [super textDidEndEditing:note];
    self.needsDisplay = YES;
}
- (void)drawRect:(NSRect)dirty {
    BOOL focused = self.window && (self.window.firstResponder == self || (self.currentEditor && self.window.firstResponder == self.currentEditor));
    BOOL increaseContrast = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast;
    CGFloat lw = focused ? 1.5 : (increaseContrast ? 1.0 : 0.5);
    NSRect r = NSInsetRect(self.bounds, lw / 2.0, lw / 2.0);
    NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:r xRadius:_cornerRadius yRadius:_cornerRadius];
    [(_surfaceFill ?: OTColor(0xFFFFFF, 0x1A2030)) setFill];
    [path fill];
    BOOL dark = OTIsDarkAppearance(self.effectiveAppearance);
    NSColor *stroke = focused
        ? [OTRGB(dark ? 0x7B8DFF : 0x404FC0) colorWithAlphaComponent:dark ? 0.90 : 0.82]
        : (increaseContrast ? NSColor.labelColor : OTColor(0xCBD3E4, 0x46526E));
    [stroke setStroke];
    path.lineWidth = lw;
    [path stroke];
    [super drawRect:dirty];
}
@end

@implementation OTCleanTextFieldCell
- (NSRect)ot_paddedRect:(NSRect)bounds {
    NSRect r = NSInsetRect(bounds, 10, 0);
    CGFloat h = ceil([super cellSizeForBounds:NSMakeRect(0, 0, MAX(1, NSWidth(r)), CGFLOAT_MAX)].height);
    if (h < NSHeight(r)) {
        r.origin.y = round(NSMinY(bounds) + (NSHeight(bounds) - h) / 2);
        r.size.height = h;
    }
    return r;
}
- (NSRect)drawingRectForBounds:(NSRect)bounds { return [self ot_paddedRect:bounds]; }
- (NSRect)titleRectForBounds:(NSRect)bounds { return [self ot_paddedRect:bounds]; }
- (NSRect)editingRectForBounds:(NSRect)bounds { return [self ot_paddedRect:bounds]; }
- (void)selectWithFrame:(NSRect)rect inView:(NSView *)controlView editor:(NSText *)textObj delegate:(id)delegate start:(NSInteger)selStart length:(NSInteger)selLength {
    [super selectWithFrame:[self ot_paddedRect:rect] inView:controlView editor:textObj delegate:delegate start:selStart length:selLength];
}
- (void)editWithFrame:(NSRect)rect inView:(NSView *)controlView editor:(NSText *)textObj delegate:(id)delegate event:(NSEvent *)event {
    [super editWithFrame:[self ot_paddedRect:rect] inView:controlView editor:textObj delegate:delegate event:event];
}
@end

@implementation OTCleanTextField
+ (Class)cellClass { return OTCleanTextFieldCell.class; }
- (instancetype)initWithFrame:(NSRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _cornerRadius = 8;
        self.cell.editable = YES;
        self.cell.selectable = YES;
        self.cell.scrollable = YES;
        self.bordered = NO;
        self.bezeled = NO;
        self.drawsBackground = NO;
        self.focusRingType = NSFocusRingTypeNone;
        self.usesSingleLineMode = YES;
        self.font = [NSFont systemFontOfSize:13];
    }
    return self;
}
- (BOOL)becomeFirstResponder {
    BOOL ok = [super becomeFirstResponder];
    self.needsDisplay = YES;
    return ok;
}
- (void)textDidBeginEditing:(NSNotification *)note {
    [super textDidBeginEditing:note];
    self.needsDisplay = YES;
}
- (void)textDidEndEditing:(NSNotification *)note {
    [super textDidEndEditing:note];
    self.needsDisplay = YES;
}
- (void)drawRect:(NSRect)dirty {
    BOOL focused = self.window && (self.window.firstResponder == self || (self.currentEditor && self.window.firstResponder == self.currentEditor));
    BOOL increaseContrast = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast;
    CGFloat lw = focused ? 1.5 : (increaseContrast ? 1.0 : 0.5);
    NSRect r = NSInsetRect(self.bounds, lw / 2.0, lw / 2.0);
    NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:r xRadius:_cornerRadius yRadius:_cornerRadius];
    [(_surfaceFill ?: OTColor(0xFFFFFF, 0x1A2030)) setFill];
    [path fill];
    BOOL dark = OTIsDarkAppearance(self.effectiveAppearance);
    NSColor *stroke = focused
        ? [OTRGB(dark ? 0x7B8DFF : 0x404FC0) colorWithAlphaComponent:dark ? 0.90 : 0.82]
        : (increaseContrast ? NSColor.labelColor : OTColor(0xCBD3E4, 0x46526E));
    [stroke setStroke];
    path.lineWidth = lw;
    [path stroke];
    [super drawRect:dirty];
}
@end

@interface OTLatestButton : NSButton
@property(nonatomic) NSUInteger unreadCount;
@property BOOL hovered;
@end
@implementation OTLatestButton
- (instancetype)initWithFrame:(NSRect)frame {
    if ((self = [super initWithFrame:frame])) {
        NSTrackingAreaOptions options = NSTrackingMouseEnteredAndExited | NSTrackingInVisibleRect | NSTrackingActiveInKeyWindow;
        [self addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect options:options owner:self userInfo:nil]];
    }
    return self;
}
- (void)mouseEntered:(NSEvent *)event { _hovered = YES; self.needsDisplay = YES; }
- (void)mouseExited:(NSEvent *)event { _hovered = NO; self.needsDisplay = YES; }
- (void)setUnreadCount:(NSUInteger)unreadCount {
    if (_unreadCount == unreadCount) return;
    _unreadCount = unreadCount;
    self.needsDisplay = YES;
}
- (void)drawRect:(NSRect)dirty {
    if (_unreadCount == 0) {
        [super drawRect:dirty];
        return;
    }
    BOOL dark = OTIsDarkAppearance(self.effectiveAppearance);
    NSRect pillRect = NSInsetRect(self.bounds, 0.5, 0.5);
    NSBezierPath *pill = [NSBezierPath bezierPathWithRoundedRect:pillRect xRadius:NSHeight(pillRect) / 2.0 yRadius:NSHeight(pillRect) / 2.0];
    NSColor *fill = OTSelection();
    if (self.highlighted) fill = [fill blendedColorWithFraction:0.18 ofColor:NSColor.blackColor];
    else if (_hovered) fill = [fill blendedColorWithFraction:0.10 ofColor:NSColor.whiteColor];
    [fill setFill];
    [pill fill];
    if (dark) {
        [[NSColor.whiteColor colorWithAlphaComponent:0.22] setStroke];
        pill.lineWidth = 0.5;
        [pill stroke];
    }
    NSString *labelText = _unreadCount > 99 ? @"99+ new" : [NSString stringWithFormat:@"%lu new", (unsigned long)_unreadCount];
    NSDictionary *attrs = @{
        NSFontAttributeName: [NSFont monospacedDigitSystemFontOfSize:12 weight:NSFontWeightSemibold],
        NSForegroundColorAttributeName: NSColor.whiteColor
    };
    NSSize tsz = [labelText sizeWithAttributes:attrs];
    NSImage *chev = [[NSImage imageWithSystemSymbolName:@"chevron.down" accessibilityDescription:nil]
        imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:11 weight:NSFontWeightBold]];
    CGFloat iconW = chev ? 12 : 0;
    CGFloat gap = chev ? 4 : 0;
    CGFloat contentW = iconW + gap + tsz.width;
    CGFloat sx = round((NSWidth(self.bounds) - contentW) / 2.0);
    if (chev) {
        NSImage *tinted = [[NSImage alloc] initWithSize:chev.size];
        [tinted lockFocusFlipped:NO];
        [chev drawInRect:NSMakeRect(0, 0, chev.size.width, chev.size.height) fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1.0 respectFlipped:NO hints:nil];
        [NSColor.whiteColor set];
        NSRectFillUsingOperation(NSMakeRect(0, 0, chev.size.width, chev.size.height), NSCompositingOperationSourceAtop);
        [tinted unlockFocus];
        [tinted drawInRect:NSMakeRect(sx, round((NSHeight(self.bounds) - chev.size.height) / 2.0), chev.size.width, chev.size.height)
                  fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1.0 respectFlipped:YES hints:nil];
    }
    [labelText drawAtPoint:NSMakePoint(sx + iconW + gap, round((NSHeight(self.bounds) - tsz.height) / 2.0)) withAttributes:attrs];
}
@end

@interface OTEmojiPopoverController : NSViewController <NSSearchFieldDelegate>
@property(copy) NSDictionary *model;
@property(strong) NSNumber *targetMsgID;
@property(copy) NSSet<NSString *> *activeReactionKeys;
@property(copy) void (^onPick)(NSString *action, unsigned long long mid, NSString *value);
@property(strong) NSSearchField *searchField;
@property(strong) NSScrollView *scrollView;
@property(strong) OTFlippedDocumentView *contentDoc;
@end

@implementation OTEmojiPopoverController
- (void)loadView {
    OTFlippedDocumentView *root = [[OTFlippedDocumentView alloc] initWithFrame:NSMakeRect(0, 0, 286, 356)];
    self.view = root;
    self.preferredContentSize = NSMakeSize(286, 356);
    OTCleanSearchField *sf = [[OTCleanSearchField alloc] initWithFrame:NSMakeRect(12, 12, 262, 30)];
    sf.cornerRadius = 8;
    sf.surfaceFill = OTColor(0xF5F7FC, 0x181D2B);
    OTStyleSearchPlaceholder(sf, @"Search emoji");
    sf.accessibilityLabel = @"Search emoji";
    sf.delegate = self;
    _searchField = sf;
    [root addSubview:_searchField];
    _scrollView = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 50, 286, 294)];
    _scrollView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    _scrollView.drawsBackground = NO;
    _scrollView.hasVerticalScroller = YES;
    _scrollView.autohidesScrollers = YES;
    _contentDoc = [[OTFlippedDocumentView alloc] initWithFrame:NSMakeRect(0, 0, 286, 294)];
    _scrollView.documentView = _contentDoc;
    [root addSubview:_scrollView];
    [self rebuild];
}
- (void)controlTextDidChange:(NSNotification *)note {
    [self rebuild];
}
- (void)picked:(OTEmojiGridButton *)sender {
    if (_onPick) _onPick(sender.emitAction, sender.emitMsgID, sender.emitValue);
}
- (void)addHeader:(NSString *)title atY:(CGFloat *)y {
    NSTextField *hdr = [NSTextField labelWithString:title];
    hdr.font = [NSFont systemFontOfSize:11 weight:NSFontWeightSemibold];
    hdr.textColor = OTSecondary();
    hdr.frame = NSMakeRect(14, *y, 258, 15);
    [_contentDoc addSubview:hdr];
    *y += 20;
}
- (void)rebuild {
    if (!_contentDoc) return;
    _contentDoc.subviews = @[];
    NSString *query = [_searchField.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    BOOL searching = query.length > 0;
    CGFloat y = 4;
    NSArray *catalog = _model[@"emoji_catalog"];
    NSArray *reactions = _model[@"reaction_keys"];
    NSArray *custom = _model[@"custom_emojis"];
    BOOL forMsg = _targetMsgID != nil;

    if (!searching && !forMsg) {
        NSMutableArray<NSDictionary *> *recents = [NSMutableArray array];
        for (NSString *recent in _model[@"recent_emojis"]) {
            if (recents.count >= 6) break;
            NSDictionary *rk = findBy(reactions, @"key", recent);
            NSDictionary *ce = findBy(custom, @"display_name", recent);
            NSDictionary *ec = findBy(catalog, @"glyph", recent);
            if (!rk && !ce && !ec) continue;
            if (ce) {
                [recents addObject:@{@"custom": @YES, @"name": recent, @"glyph": [NSString stringWithFormat:@":%@:", recent]}];
            } else {
                NSString *glyph = rk ? rk[@"glyph"] : recent;
                NSString *label = rk ? rk[@"label"] : (ec[@"label"] ?: recent);
                [recents addObject:@{@"custom": @NO, @"name": label, @"glyph": glyph}];
            }
        }
        if (recents.count) {
            NSMutableArray<NSDictionary *> *glyphRecents = [NSMutableArray array];
            NSMutableArray<NSDictionary *> *customRecents = [NSMutableArray array];
            for (NSDictionary *item in recents) {
                if ([item[@"custom"] boolValue]) [customRecents addObject:item];
                else [glyphRecents addObject:item];
            }
            [self addHeader:@"Recent" atY:&y];
            if (glyphRecents.count) {
                NSUInteger cols = 6;
                CGFloat cellW = 38, cellH = 34, gapX = 6, gapY = 4;
                for (NSUInteger i = 0; i < glyphRecents.count; i++) {
                    NSDictionary *item = glyphRecents[i];
                    NSUInteger col = i % cols, row = i / cols;
                    CGFloat bx = 14 + col * (cellW + gapX);
                    CGFloat by = y + row * (cellH + gapY);
                    OTEmojiGridButton *btn = [[OTEmojiGridButton alloc] initWithFrame:NSMakeRect(bx, by, cellW, cellH)];
                    btn.pillMode = NO;
                    btn.displayText = item[@"glyph"];
                    btn.emitAction = @"InsertShortcode";
                    btn.emitValue = item[@"glyph"];
                    btn.emitMsgID = 0;
                    btn.accessibilityLabel = btn.toolTip = item[@"name"];
                    btn.target = self;
                    btn.action = @selector(picked:);
                    [_contentDoc addSubview:btn];
                }
                NSUInteger rows = (glyphRecents.count + cols - 1) / cols;
                y += rows * (cellH + gapY) + (customRecents.count ? 4 : 8);
            }
            if (customRecents.count) {
                CGFloat rx = 14;
                for (NSDictionary *item in customRecents) {
                    CGFloat rw = MIN(120, ceil([item[@"glyph"] sizeWithAttributes:@{NSFontAttributeName: [NSFont systemFontOfSize:11.5 weight:NSFontWeightMedium]}].width) + 18);
                    if (rx + rw > 272 && rx > 14) { rx = 14; y += 32; }
                    OTEmojiGridButton *btn = [[OTEmojiGridButton alloc] initWithFrame:NSMakeRect(rx, y, rw, 26)];
                    btn.pillMode = YES;
                    btn.displayText = item[@"glyph"];
                    btn.emitAction = @"InsertCustomEmoji";
                    btn.emitValue = item[@"name"];
                    btn.emitMsgID = 0;
                    btn.accessibilityLabel = btn.toolTip = item[@"name"];
                    btn.target = self;
                    btn.action = @selector(picked:);
                    [_contentDoc addSubview:btn];
                    rx += rw + 6;
                }
                y += 36;
            }
        }
    }

    NSArray *source = forMsg ? reactions : catalog;
    NSMutableArray<NSDictionary *> *filtered = [NSMutableArray array];
    for (NSDictionary *entry in source) {
        NSString *code = entry[forMsg ? @"key" : @"code"] ?: @"";
        NSString *label = entry[@"label"] ?: @"";
        NSString *glyph = entry[@"glyph"] ?: @"";
        if (searching && ![code localizedCaseInsensitiveContainsString:query]
            && ![label localizedCaseInsensitiveContainsString:query]
            && ![glyph containsString:query]) continue;
        [filtered addObject:entry];
    }
    if (filtered.count) {
        [self addHeader:forMsg ? @"Reactions" : @"Emoji" atY:&y];
        NSUInteger cols = 6;
        CGFloat cellW = 38, cellH = 34, gapX = 6, gapY = 4;
        for (NSUInteger i = 0; i < filtered.count; i++) {
            NSDictionary *entry = filtered[i];
            NSUInteger col = i % cols, row = i / cols;
            CGFloat bx = 14 + col * (cellW + gapX);
            CGFloat by = y + row * (cellH + gapY);
            OTEmojiGridButton *btn = [[OTEmojiGridButton alloc] initWithFrame:NSMakeRect(bx, by, cellW, cellH)];
            btn.displayText = entry[@"glyph"] ?: @"";
            btn.emitAction = forMsg ? @"React" : @"InsertShortcode";
            btn.emitValue = entry[forMsg ? @"key" : @"glyph"] ?: @"";
            btn.emitMsgID = forMsg ? _targetMsgID.unsignedLongLongValue : 0;
            BOOL active = forMsg && [_activeReactionKeys containsObject:entry[@"key"] ?: @""];
            btn.activeReaction = active;
            btn.accessibilitySelected = active;
            NSString *tip = forMsg
                ? [NSString stringWithFormat:@"React with %@", entry[@"label"] ?: entry[@"key"]]
                : [NSString stringWithFormat:@"%@  :%@:", entry[@"label"] ?: @"", entry[@"code"] ?: @""];
            btn.accessibilityLabel = btn.toolTip = tip;
            btn.target = self;
            btn.action = @selector(picked:);
            [_contentDoc addSubview:btn];
        }
        NSUInteger rows = (filtered.count + cols - 1) / cols;
        y += rows * (cellH + gapY) + 10;
    }

    NSMutableArray<NSDictionary *> *filteredCustom = [NSMutableArray array];
    for (NSUInteger i = 0; i < custom.count; i++) {
        NSString *name = custom[i][@"display_name"] ?: @"";
        if (searching && ![name localizedCaseInsensitiveContainsString:query]) continue;
        [filteredCustom addObject:@{@"index": @(i), @"name": name}];
    }
    NSString *notice = _model[@"custom_emoji_notice"];
    if (filteredCustom.count) {
        [self addHeader:@"Custom" atY:&y];
        CGFloat cx = 14;
        for (NSDictionary *item in filteredCustom) {
            NSString *pillTitle = [NSString stringWithFormat:@":%@:", item[@"name"]];
            CGFloat pw = MIN(258, ceil([pillTitle sizeWithAttributes:@{NSFontAttributeName: [NSFont systemFontOfSize:11.5 weight:NSFontWeightMedium]}].width) + 18);
            if (cx + pw > 272 && cx > 14) { cx = 14; y += 32; }
            OTEmojiGridButton *btn = [[OTEmojiGridButton alloc] initWithFrame:NSMakeRect(cx, y, pw, 26)];
            btn.pillMode = YES;
            btn.displayText = pillTitle;
            btn.emitAction = forMsg ? @"ReactCustom" : @"InsertCustomEmoji";
            btn.emitValue = forMsg ? [item[@"index"] stringValue] : item[@"name"];
            btn.emitMsgID = forMsg ? _targetMsgID.unsignedLongLongValue : 0;
            btn.accessibilityLabel = btn.toolTip = pillTitle;
            btn.target = self;
            btn.action = @selector(picked:);
            [_contentDoc addSubview:btn];
            cx += pw + 6;
        }
        y += 36;
    } else if (!custom.count && notice.length && !searching) {
        [self addHeader:@"Custom" atY:&y];
        NSTextField *note = [NSTextField wrappingLabelWithString:notice];
        note.font = [NSFont systemFontOfSize:11.5];
        note.textColor = OTSecondary();
        CGFloat nh = ceil([note.cell cellSizeForBounds:NSMakeRect(0, 0, 258, CGFLOAT_MAX)].height);
        note.frame = NSMakeRect(14, y, 258, nh + 2);
        [_contentDoc addSubview:note];
        y += nh + 12;
    }

    if (!filtered.count && !filteredCustom.count) {
        NSTextField *empty = [NSTextField labelWithString:@"No matching emoji"];
        empty.font = [NSFont systemFontOfSize:12.5 weight:NSFontWeightMedium];
        empty.textColor = OTSecondary();
        empty.alignment = NSTextAlignmentCenter;
        empty.frame = NSMakeRect(14, y + 20, 258, 18);
        [_contentDoc addSubview:empty];
        y += 60;
    }
    if (forMsg) {
        CGFloat popH = MIN(356, MAX(156, 50 + y + 2));
        self.preferredContentSize = NSMakeSize(286, popH);
        [self.view setFrameSize:NSMakeSize(286, popH)];
        _scrollView.frame = NSMakeRect(0, 50, 286, MAX(1, popH - 58));
        [_contentDoc setFrameSize:NSMakeSize(286, MAX(NSHeight(_scrollView.bounds), y + 2))];
    } else {
        CGFloat finalH = MAX(294, y + 4);
        [_contentDoc setFrameSize:NSMakeSize(286, finalH)];
    }
}
@end

@interface OTConversation () <NSTextViewDelegate, NSTableViewDelegate, NSTableViewDataSource, NSMenuDelegate, NSSearchFieldDelegate, NSDraggingDestination>
@end

@implementation OTConversation {
    OTEmit _emit;
    NSDictionary *_model, *_parent, *_room;
    OTChatSurface *_chrome;
    NSScrollView *_mainScroll, *_threadScroll;
    OTScrollFadeOverlay *_topFade;
    OTChatInput *_composer, *_reply, *_edit;
    NSDateFormatter *_dayFormat;
    OTChatInput *_focusOnLayout;
    BOOL _refresh;
    NSMutableDictionary *_offsets;
    NSSearchField *_find;
    NSTextField *_count;
    OTLatestButton *_latest;
    NSButton *_back, *_findPrev, *_findNext;
    NSView *_findBar;
    NSNumber *_pendingJump;
    NSScrollView *_jumpScroll;
    NSInteger _match;
    BOOL _draggingFile;
    NSUInteger _mediaEpoch;
    OTImageLightbox *_lightbox;
    NSPopover *_emojiPopover;
    OTEmojiPopoverController *_emojiController;
    __weak NSButton *_emojiAnchor;
    __weak OTChatInput *_suggestionInput;
    NSInteger _suggestionIndex;
    NSString *_lastSuggestionText;
    NSString *_dismissedSuggestionText;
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
        _topFade = [OTScrollFadeOverlay new];
        _topFade.hidden = YES;
        [self addSubview:_topFade];
        _threadScroll = scrollView(self,[self newTimeline],@"Thread replies");
        _offsets = [NSMutableDictionary dictionary];
        _latest = [[OTLatestButton alloc] initWithFrame:NSZeroRect];
        _latest.bordered = NO;
        _latest.title = @"";
        _latest.target = self;
        _latest.action = @selector(scrollToLatest);
        _latest.image = [NSImage imageWithSystemSymbolName:@"chevron.down" accessibilityDescription:@"Latest message"];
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
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(mediaUpdated:)
            name:OTMediaDidUpdateNotification object:OTMediaStore.shared];
        [NSWorkspace.sharedWorkspace.notificationCenter addObserver:self selector:@selector(displayOptionsChanged:)
            name:NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification object:nil];
    }
    return self;
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [NSWorkspace.sharedWorkspace.notificationCenter removeObserver:self];
    [_emojiPopover close];
    _emojiPopover = nil;
    _emojiController = nil;
    [_lightbox orderOut:nil];
    _lightbox = nil;
}

- (void)mediaUpdated:(NSNotification *)note {
    if ([note.userInfo[@"avatar"] boolValue]) return;
    BOOL authChanged = [note.userInfo[@"authChanged"] boolValue];
    NSString *url = note.userInfo[@"url"];
    if (!authChanged && !url.length) return;
    if (!OTModelReferencesMediaURL(_model, url, authChanged)) return;
    _mediaEpoch += 1;
    _refresh = YES;
    self.needsLayout = YES;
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
    if ([model[@"signed_out"] boolValue]) {
        [_offsets removeAllObjects];
        [_emojiPopover close];
        [_lightbox orderOut:nil];
    }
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

- (void)insertInReply:(NSString *)text replaceTrigger:(unichar)trigger {
    if (!text.length || !_reply) return;
    NSString *current = _reply.string ?: @"";
    NSRange replaceRange = _reply.selectedRange;
    if (trigger != 0) {
        NSUInteger n = current.length;
        NSUInteger i = n;
        while (i > 0) {
            unichar c = [current characterAtIndex:i - 1];
            if ([NSCharacterSet.whitespaceAndNewlineCharacterSet characterIsMember:c] || c == trigger) break;
            i--;
        }
        if (i > 0 && [current characterAtIndex:i - 1] == trigger) {
            replaceRange = NSMakeRange(i - 1, n - (i - 1));
        } else {
            replaceRange = NSMakeRange(n, 0);
        }
    }
    if ([_reply shouldChangeTextInRange:replaceRange replacementString:text]) {
        [_reply replaceCharactersInRange:replaceRange withString:text];
        [_reply didChangeText];
        _reply.selectedRange = NSMakeRange(replaceRange.location + text.length, 0);
    }
    _suggestionIndex = 0;
    _dismissedSuggestionText = nil;
    [self.window makeFirstResponder:_reply];
}

- (BOOL)textView:(NSTextView *)view doCommandBySelector:(SEL)command {
    if (view.hasMarkedText) return NO;
    OTChatInput *input = (OTChatInput *)view;
    if (input == _composer || input == _reply) {
        NSArray *items = [self suggestionsForInput:input];
        if (items.count) {
            if (_suggestionIndex < 0 || _suggestionIndex >= (NSInteger)items.count) _suggestionIndex = 0;
            if (command == @selector(moveRight:) || command == @selector(moveDown:)) {
                _suggestionIndex = (_suggestionIndex + 1) % (NSInteger)items.count;
                _refresh = YES;
                self.needsLayout = YES;
                return YES;
            }
            if (command == @selector(moveLeft:) || command == @selector(moveUp:)) {
                _suggestionIndex = (_suggestionIndex - 1 + (NSInteger)items.count) % (NSInteger)items.count;
                _refresh = YES;
                self.needsLayout = YES;
                return YES;
            }
            if (command == @selector(insertTab:) || (command == @selector(insertNewline:) && !(NSApp.currentEvent.modifierFlags & NSEventModifierFlagShift))) {
                NSArray *ev = items[_suggestionIndex][1];
                NSString *evName = ev[0];
                _suggestionIndex = 0;
                _dismissedSuggestionText = nil;
                if ([evName isEqual:@"ThreadInsertShortcode"]) {
                    [self insertInReply:ev[2] replaceTrigger:':'];
                } else if ([evName isEqual:@"ThreadInsertMention"]) {
                    [self insertInReply:[NSString stringWithFormat:@"@%@ ", ev[2]] replaceTrigger:'@'];
                } else {
                    _emit(evName, [ev[1] unsignedLongLongValue], ev[2], ev.count > 3 ? ev[3] : @"");
                    [self.window makeFirstResponder:_composer];
                }
                return YES;
            }
            if (command == @selector(cancelOperation:)) {
                _dismissedSuggestionText = [input.string copy];
                _refresh = YES;
                self.needsLayout = YES;
                return YES;
            }
        } else if (input == _composer && command == @selector(moveUp:) && !_composer.string.length
                   && ![_model[@"room_channel"] boolValue] && ![_model[@"recovering"] boolValue]
                   && ![_model[@"editing_msg_id"] unsignedLongLongValue]) {
            for (NSDictionary *m in [_model[@"messages"] reverseObjectEnumerator]) {
                if ([m[@"from_me"] boolValue] && ![m[@"deleted"] boolValue] && [m[@"delivery_state"] integerValue] == 0) {
                    _emit(@"StartEdit", [m[@"id"] unsignedLongLongValue], @"", @"");
                    return YES;
                }
            }
        }
    }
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
    if ([name isEqual:@"ThreadInsertShortcode"]) {
        [self insertInReply:args[2] replaceTrigger:':'];
        return;
    }
    if ([name isEqual:@"ThreadInsertMention"]) {
        [self insertInReply:[NSString stringWithFormat:@"@%@ ", args[2]] replaceTrigger:'@'];
        return;
    }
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
    button.activeChip = NO;
    button.quickReactActive = NO;
    button.emojiGlyph = NO;
    button.pillTint = nil;
    button.copiedSerial += 1;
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

- (void)copyCode:(OTChatButton *)sender {
    NSArray *event = sender.cell.representedObject;
    if ([event isKindOfClass:NSArray.class] && event.count >= 3 && [event[2] isKindOfClass:NSString.class]) {
        _emit(@"CopyText", 0, event[2], @"");
    }
    sender.title = @"Copied";
    sender.pillTint = OTColor(0x16794B, 0x5CE09C);
    sender.needsDisplay = YES;
    sender.copiedSerial += 1;
    NSUInteger serial = sender.copiedSerial;
    __weak OTChatButton *weakBtn = sender;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        __strong OTChatButton *btn = weakBtn;
        if (!btn || btn.copiedSerial != serial) return;
        btn.title = @"Copy";
        btn.pillTint = OTAccent();
        btn.needsDisplay = YES;
    });
}

- (NSViewController *)emojiPopoverControllerForMessage:(NSNumber *)mid {
    return [self emojiPopoverControllerForMessage:mid threadComposer:NO];
}

- (NSViewController *)emojiPopoverControllerForMessage:(NSNumber *)mid threadComposer:(BOOL)threadComposer {
    OTEmojiPopoverController *controller = [OTEmojiPopoverController new];
    controller.model = _model;
    controller.targetMsgID = mid;
    if (mid) {
        NSDictionary *found = findBy(_model[@"messages"], @"id", mid);
        if (!found) {
            for (NSDictionary *m in _model[@"messages"]) {
                found = findBy(m[@"replies"], @"id", mid);
                if (found) break;
            }
        }
        NSMutableSet<NSString *> *active = [NSMutableSet set];
        if (found) {
            if ([found[@"liked_by_me"] boolValue]) [active addObject:@"like"];
            for (NSDictionary *r in found[@"reactions"]) {
                if ([r[@"by_me"] boolValue] && [r[@"key"] isKindOfClass:NSString.class]) {
                    [active addObject:r[@"key"]];
                }
            }
        }
        controller.activeReactionKeys = active;
    }
    __weak OTConversation *weakSelf = self;
    controller.onPick = ^(NSString *name, unsigned long long targetID, NSString *value) {
        __strong OTConversation *strongSelf = weakSelf;
        if (!strongSelf) return;
        [strongSelf->_emojiPopover close];
        strongSelf->_emojiAnchor = nil;
        if (threadComposer && !mid) {
            NSString *ins = [name isEqual:@"InsertCustomEmoji"] ? [NSString stringWithFormat:@":%@:", value] : value;
            [strongSelf insertInReply:ins replaceTrigger:0];
            return;
        }
        strongSelf->_emit(name, targetID, value, @"");
        if (!mid) [strongSelf.window makeFirstResponder:strongSelf->_composer];
    };
    return controller;
}

- (void)chooseEmoji:(NSButton *)button {
    if (_emojiPopover.shown) {
        BOOL same = _emojiAnchor == button;
        [_emojiPopover close];
        _emojiAnchor = nil;
        if (same) return;
    }
    if (!_emojiPopover) {
        _emojiPopover = [NSPopover new];
        _emojiPopover.behavior = NSPopoverBehaviorTransient;
        _emojiPopover.animates = OTMotionEnabled();
    }
    id rep = button.cell.representedObject;
    BOOL threadComposer = [rep isKindOfClass:NSString.class] && [rep isEqual:@"thread"];
    NSNumber *mid = [rep isKindOfClass:NSNumber.class] ? rep : nil;
    _emojiController = (OTEmojiPopoverController *)[self emojiPopoverControllerForMessage:mid threadComposer:threadComposer];
    (void)_emojiController.view;
    _emojiPopover.contentViewController = _emojiController;
    _emojiPopover.contentSize = _emojiController.preferredContentSize;
    _emojiAnchor = button;
    [_emojiPopover showRelativeToRect:button.bounds ofView:button preferredEdge:NSRectEdgeMaxY];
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

- (void)openInlineMedia:(OTInlineMediaButton *)sender {
    NSArray<NSString *> *urls = sender.mediaURLs;
    if (!urls.count) return;
    NSUInteger index = MIN(sender.mediaIndex, urls.count - 1);
    NSString *url = urls[index];
    if (sender.loaded && [OTMediaStore.shared cachedImageForURL:url]) {
        if (!_lightbox) _lightbox = [OTImageLightbox new];
        [_lightbox openWithURLs:urls index:index caption:sender.mediaCaption emit:_emit appearance:self.effectiveAppearance];
        return;
    }
    if (OTSkypeMediaURL(url)) {
        [OTMediaStore.shared loadURL:url graphURL:nil forceRetry:YES];
        _mediaEpoch += 1;
        _refresh = YES;
        self.needsLayout = YES;
        return;
    }
    _emit(@"OpenMsgUrl", 0, url, @"");
}

- (void)retryMedia:(NSButton *)sender {
    NSString *url = sender.cell.representedObject;
    if (![url isKindOfClass:NSString.class] || !url.length) return;
    [OTMediaStore.shared loadURL:url graphURL:nil forceRetry:YES];
    _mediaEpoch += 1;
    _refresh = YES;
    self.needsLayout = YES;
}

- (void)mediaMenuAction:(NSMenuItem *)item {
    NSDictionary *info = item.representedObject;
    NSString *kind = info[@"kind"];
    NSArray<NSString *> *urls = info[@"urls"];
    NSUInteger idx = [info[@"index"] unsignedIntegerValue];
    NSString *url = idx < urls.count ? urls[idx] : nil;
    NSString *caption = info[@"caption"] ?: @"Image";
    if (!url.length) return;
    if ([kind isEqual:@"view"]) {
        if (!_lightbox) _lightbox = [OTImageLightbox new];
        [_lightbox openWithURLs:urls index:idx caption:caption emit:_emit appearance:self.effectiveAppearance];
    } else if ([kind isEqual:@"copy"]) {
        OTCopyImageToPasteboard([OTMediaStore.shared cachedImageForURL:url]);
    } else if ([kind isEqual:@"save"]) {
        NSString *name = caption.length ? caption : @"image.png";
        if (!name.pathExtension.length) name = [name stringByAppendingPathExtension:@"png"];
        OTSaveImageWithPanel(self.window, [OTMediaStore.shared cachedImageForURL:url], [OTMediaStore.shared cachedDataForURL:url], name);
    } else if ([kind isEqual:@"open"] && OTPublicMediaURL(url)) {
        _emit(@"OpenMsgUrl", 0, url, @"");
    }
}

- (NSMenu *)contextMenuForMediaURLs:(NSArray<NSString *> *)urls index:(NSUInteger)index caption:(NSString *)caption {
    NSString *url = index < urls.count ? urls[index] : nil;
    if (!url.length) return nil;
    NSMenu *menu = [NSMenu new];
    NSDictionary *base = @{@"urls": urls, @"index": @(index), @"caption": caption ?: @"Image"};
    NSArray *entries = OTPublicMediaURL(url)
        ? @[@[@"View Full Size", @"arrow.up.left.and.arrow.down.right", @"view"],
            @[@"Copy Image", @"doc.on.doc", @"copy"],
            @[@"Save Image As…", @"square.and.arrow.down", @"save"],
            @[@"Open in Browser", @"safari", @"open"]]
        : @[@[@"View Full Size", @"arrow.up.left.and.arrow.down.right", @"view"],
            @[@"Copy Image", @"doc.on.doc", @"copy"],
            @[@"Save Image As…", @"square.and.arrow.down", @"save"]];
    for (NSArray *entry in entries) {
        NSMutableDictionary *payload = [base mutableCopy];
        payload[@"kind"] = entry[2];
        NSMenuItem *item = [menu addItemWithTitle:entry[0] action:@selector(mediaMenuAction:) keyEquivalent:@""];
        item.target = self;
        item.representedObject = payload;
        item.image = [NSImage imageWithSystemSymbolName:entry[1] accessibilityDescription:nil];
    }
    return menu;
}

- (CGFloat)renderMediaCardIn:(OTChatSurface *)parent frame:(NSRect)frame url:(NSString *)url graphURL:(NSString *)graphURL
                        urls:(NSArray<NSString *> *)urls index:(NSUInteger)index caption:(NSString *)caption {
    if (!parent) return NSMaxY(frame);
    BOOL isGraph = graphURL.length > 0;
    BOOL hasAuth = [OTMediaStore.shared hasAuthForURL:url graphImage:isGraph];
    [OTMediaStore.shared loadURL:url graphURL:graphURL forceRetry:NO];
    NSImage *cached = [OTMediaStore.shared cachedImageForURL:url];
    BOOL loading = !cached && [OTMediaStore.shared isLoadingURL:url];
    BOOL failed = !cached && !loading && [OTMediaStore.shared didFailURL:url];
    BOOL dark = OTIsDarkAppearance(self.effectiveAppearance);
    BOOL highContrast = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast;
    OTChatSurface *mediaCard = surface(parent, frame, cached ? OTColor(0xE8ECF5, 0x1D2333) : OTColor(0xE8ECF5, 0x1C2130), 10);
    if (!cached && (!dark || highContrast)) {
        mediaCard.stroke = OTControlStroke();
        mediaCard.strokeWidth = highContrast ? 1.0 : 0.5;
    }
    if (cached) {
        NSImageView *img = [mediaCard reuse:NSImageView.class];
        if (!img) {
            img = [NSImageView new];
            img.imageScaling = NSImageScaleProportionallyUpOrDown;
            img.wantsLayer = YES;
            img.layer.masksToBounds = YES;
            [mediaCard addSubview:img];
        }
        img.frame = NSInsetRect(mediaCard.bounds, 0.5, 0.5);
        img.layer.cornerRadius = 9.5;
        img.animates = OTMotionEnabled();
        img.accessibilityLabel = caption.length ? caption : @"Media";
        img.image = cached;
        OTInlineMediaButton *open = [mediaCard reuse:OTInlineMediaButton.class];
        if (!open) {
            open = [[OTInlineMediaButton alloc] initWithFrame:mediaCard.bounds];
            [mediaCard addSubview:open];
        }
        open.frame = mediaCard.bounds;
        open.loaded = YES;
        open.suppressBorder = NO;
        open.mediaURLs = urls;
        open.mediaIndex = index;
        open.mediaCaption = caption;
        open.target = self;
        open.action = @selector(openInlineMedia:);
        open.accessibilityLabel = @"Open media";
        open.toolTip = @"View full size";
        open.menu = [self contextMenuForMediaURLs:urls index:index caption:caption];
    } else {
        NSString *sym = failed ? @"photo.badge.exclamationmark" : @"photo";
        NSString *status = loading ? @"Loading image…"
            : (OTSkypeMediaURL(url) && !hasAuth) ? @"Sign in to load image"
            : failed ? @"Image unavailable"
            : OTSkypeMediaURL(url) ? @"Image unavailable" : @"Loading image…";
        BOOL showRetry = !loading && (failed || OTSkypeMediaURL(url));
        CGFloat stackH = showRetry ? 80 : 44;
        CGFloat iconY = MAX(8, floor((NSHeight(mediaCard.bounds) - stackH) / 2));
        NSImageView *icon = [mediaCard reuse:NSImageView.class];
        if (!icon) {
            icon = [NSImageView new];
            icon.imageScaling = NSImageScaleProportionallyDown;
            [mediaCard addSubview:icon];
        }
        icon.image = OTMonoSymbol(sym, 22, NSFontWeightRegular, status);
        icon.contentTintColor = OTSecondary();
        icon.frame = NSMakeRect(round((NSWidth(mediaCard.bounds) - 28) / 2), iconY, 28, 22);
        NSTextField *cap = label(mediaCard, status, NSMakeRect(8, iconY + 28, MAX(1, NSWidth(mediaCard.bounds) - 16), 16),
                                 11.5, NSFontWeightMedium, OTSecondary());
        cap.alignment = NSTextAlignmentCenter;
        OTInlineMediaButton *open = [mediaCard reuse:OTInlineMediaButton.class];
        if (!open) {
            open = [[OTInlineMediaButton alloc] initWithFrame:mediaCard.bounds];
            [mediaCard addSubview:open];
        }
        open.frame = mediaCard.bounds;
        open.loaded = NO;
        open.suppressBorder = NO;
        open.mediaURLs = urls;
        open.mediaIndex = index;
        open.mediaCaption = caption;
        open.target = self;
        open.action = @selector(openInlineMedia:);
        open.accessibilityLabel = @"Open media";
        open.toolTip = status;
        open.menu = nil;
        if (showRetry) {
            CGFloat rw = 68, rh = 26;
            NSRect rf = NSMakeRect(round((NSWidth(mediaCard.bounds) - rw) / 2), MIN(NSHeight(mediaCard.bounds) - rh - 8, iconY + 54), rw, rh);
            OTChatButton *retryBtn = (OTChatButton *)[self button:mediaCard frame:rf title:@"Retry" icon:nil event:nil];
            retryBtn.pillTint = OTAccent();
            retryBtn.contentTintColor = OTAccent();
            retryBtn.target = self;
            retryBtn.action = @selector(retryMedia:);
            retryBtn.cell.representedObject = url;
            retryBtn.accessibilityLabel = @"Retry loading image";
        }
    }
    return NSMaxY(frame);
}

- (CGFloat)attachments:(NSDictionary *)msg in:(OTChatSurface *)card x:(CGFloat)x y:(CGFloat)y width:(CGFloat)width {
    NSDictionary *preview = msg[@"link_preview"];
    BOOL loaded = [preview[@"url"] length] > 0;
    NSString *url = loaded ? preview[@"url"] : msg[@"url"];
    NSArray<NSString *> *inlineImages = OTMessageInlineImages(msg);
    if (inlineImages.count) {
        BOOL grid = inlineImages.count > 1 && width >= 220;
        if (!grid) {
            for (NSUInteger i = 0; i < inlineImages.count; i++) {
                NSString *imgUrl = inlineImages[i];
                NSString *caption = OTMediaCaptionForMessage(msg, imgUrl);
                NSSize sz = OTInlineImageBoxSize(imgUrl, width, NO);
                NSRect rf = NSMakeRect(x, y + 8, sz.width, sz.height);
                [self renderMediaCardIn:card frame:rf url:imgUrl graphURL:nil urls:inlineImages index:i caption:caption];
                y += sz.height + 8;
            }
        } else {
            CGFloat gutter = 6;
            CGFloat cellW = MAX(80, floor((width - gutter) / 2));
            for (NSUInteger i = 0; i < inlineImages.count; i += 2) {
                BOOL hasPair = i + 1 < inlineImages.count;
                NSSize s1 = OTInlineImageBoxSize(inlineImages[i], width, YES);
                CGFloat rowH = s1.height;
                if (hasPair) {
                    NSSize s2 = OTInlineImageBoxSize(inlineImages[i + 1], width, YES);
                    rowH = MAX(rowH, s2.height);
                }
                CGFloat w1 = hasPair ? cellW : MIN(width, 300);
                NSRect r1 = NSMakeRect(x, y + 8, w1, hasPair ? rowH : OTInlineImageBoxSize(inlineImages[i], width, NO).height);
                [self renderMediaCardIn:card frame:r1 url:inlineImages[i] graphURL:nil urls:inlineImages index:i caption:OTMediaCaptionForMessage(msg, inlineImages[i])];
                if (hasPair) {
                    NSRect r2 = NSMakeRect(x + cellW + gutter, y + 8, cellW, rowH);
                    [self renderMediaCardIn:card frame:r2 url:inlineImages[i + 1] graphURL:nil urls:inlineImages index:i + 1 caption:OTMediaCaptionForMessage(msg, inlineImages[i + 1])];
                }
                y += NSHeight(r1) + 8;
            }
        }
    }
    BOOL showLinkCard = url.length && ![inlineImages containsObject:url] && !OTSkypeMediaURL(url);
    if (showLinkCard) {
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
            OTChatButton *prevBtn = (OTChatButton *)[self button:link frame:NSMakeRect(width-74,top+1,66,24) title:@"Preview" icon:nil event:action(@"FetchMsgPreview",msg[@"id"],url)];
            prevBtn.pillTint = OTAccent();
        }
        CGFloat linkHeight = top + 30;
        [link setFrameSize:NSMakeSize(width,linkHeight)];
        y += linkHeight+6;
    }
    for (NSDictionary *file in msg[@"file_attachments"]) {
        NSString *name = file[@"name"];
        NSString *fileURL = file[@"url"];
        NSString *graphURL = OTSharePointGraphImageURL(name, fileURL);
        if (graphURL.length && card) {
            [OTMediaStore.shared loadURL:fileURL graphURL:graphURL forceRetry:NO];
        }
        NSImage *cached = graphURL.length ? [OTMediaStore.shared cachedImageForURL:fileURL] : nil;
        BOOL hasCachedThumb = cached && cached.isValid && cached.size.width > 0 && cached.size.height > 0;
        NSString *lower = name.lowercaseString;
        NSString *sym = ([lower hasSuffix:@".png"] || [lower hasSuffix:@".jpg"] || [lower hasSuffix:@".jpeg"] || [lower hasSuffix:@".webp"] || [lower hasSuffix:@".gif"]) ? @"photo" :
                        ([lower hasSuffix:@".zip"] || [lower hasSuffix:@".tar"] || [lower hasSuffix:@".gz"]) ? @"doc.zipper" : @"doc.text.fill";
        if (hasCachedThumb) {
            CGFloat cardW = showLinkCard ? width : MIN(width, MAX(260, fileWidth(name)));
            CGFloat thumbH = MAX(100, MIN(240, round(cardW * cached.size.height / cached.size.width)));
            CGFloat totalH = thumbH + 44.5;
            OTChatSurface *tile = surface(card, NSMakeRect(x, y + 6, cardW, totalH), OTColor(0xF4F6FB, 0x202636), 10);
            if (tile) {
                tile.stroke = OTControlStroke();
                tile.strokeWidth = 0.5;
                tile.wantsLayer = YES;
                tile.layer.cornerRadius = 10;
                tile.layer.masksToBounds = YES;
                NSImageView *img = [tile reuse:NSImageView.class];
                if (!img) {
                    img = [NSImageView new];
                    img.imageScaling = NSImageScaleProportionallyUpOrDown;
                    [tile addSubview:img];
                }
                img.frame = NSMakeRect(0.5, 0.5, MAX(1, cardW - 1), MAX(1, thumbH - 0.5));
                img.animates = OTMotionEnabled();
                img.accessibilityLabel = name.length ? name : @"Image";
                img.image = cached;
                OTInlineMediaButton *open = [tile reuse:OTInlineMediaButton.class];
                if (!open) {
                    open = [[OTInlineMediaButton alloc] initWithFrame:NSMakeRect(0, 0, cardW, thumbH)];
                    [tile addSubview:open];
                }
                open.frame = NSMakeRect(0, 0, cardW, thumbH);
                open.loaded = YES;
                open.suppressBorder = YES;
                open.mediaURLs = @[fileURL];
                open.mediaIndex = 0;
                open.mediaCaption = name;
                open.target = self;
                open.action = @selector(openInlineMedia:);
                open.accessibilityLabel = @"Open media";
                open.toolTip = @"View full size";
                open.menu = [self contextMenuForMediaURLs:@[fileURL] index:0 caption:name];
                surface(tile, NSMakeRect(0, thumbH, cardW, 0.5), OTControlStroke(), 0);
                OTFileButton *button = [tile reuse:OTFileButton.class];
                if (!button) {
                    button = [[OTFileButton alloc] initWithFrame:NSMakeRect(0, thumbH + 0.5, cardW, 44)];
                    button.bordered = NO;
                    button.target = self;
                    button.action = @selector(performAction:);
                    [tile addSubview:button];
                }
                button.frame = NSMakeRect(0, thumbH + 0.5, cardW, 44);
                button.title = name;
                button.symbol = sym;
                button.cell.representedObject = @[@"OpenFilePreview", @0, name, fileURL ?: @""];
                button.iconTileColor = [OTAccent() colorWithAlphaComponent:OTIsDarkAppearance(self.effectiveAppearance) ? 0.18 : 0.11];
                button.image = OTMonoSymbol(sym, 14, NSFontWeightMedium, nil);
                button.accessibilityLabel = [@"Preview " stringByAppendingString:name];
                button.toolTip = button.accessibilityLabel;
                button.needsDisplay = YES;
            }
            y += thumbH + 50.5;
            continue;
        }
        CGFloat span = showLinkCard ? width : MIN(width, fileWidth(name));
        OTChatSurface *tile = surface(card,NSMakeRect(x,y+6,span,44),OTColor(0xF4F6FB,0x202636),10);
        if (tile) {
            tile.stroke = OTControlStroke();
            tile.strokeWidth = 0.5;
        }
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
            button.cell.representedObject = @[@"OpenFilePreview",@0,name,fileURL ?: @""];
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
        if (inlineImages.count && ([text isEqual:@"GIF"] || [text isEqual:@"Image"] || [text hasPrefix:@"GIF: "] || [text hasPrefix:@"Image: "])) continue;
        y = paragraph(card,text,x,y+4,width,12,NSColor.secondaryLabelColor);
    }
    return y;
}

- (CGFloat)footer:(NSDictionary *)msg
               in:(OTChatSurface *)card
                x:(CGFloat)originX
                y:(CGFloat)y
            width:(CGFloat)width
   includeReplies:(BOOL)includeReplies
         lastRowY:(CGFloat *)outLastRowY
      lastRowEndX:(CGFloat *)outLastRowEndX
          drewAny:(BOOL *)outDrewAny {
    NSMutableArray *reactions = [NSMutableArray arrayWithArray:msg[@"reactions"]];
    if ([msg[@"likes"] integerValue] && !findBy(reactions,@"key",@"like"))
        [reactions addObject:@{@"key":@"like",@"count":msg[@"likes"],@"by_me":msg[@"liked_by_me"] ?: @NO}];
    CGFloat x = 0;
    CGFloat rowY = y + 7;
    BOOL drewReaction = NO;
    BOOL drewAny = NO;
    for (NSDictionary *entry in reactions) {
        if (![entry[@"count"] integerValue]) continue;
        drewReaction = YES;
        drewAny = YES;
        NSString *key = entry[@"key"];
        NSString *glyph = findBy(_model[@"reaction_keys"],@"key",key)[@"glyph"] ?: [NSString stringWithFormat:@":%@:",key];
        NSString *text = [NSString stringWithFormat:@"%@  %@",glyph,entry[@"count"]];
        CGFloat w = MIN(width,textSpan(text,13,NSFontWeightRegular)+20);
        if (x > 0 && x + w > width) { x = 0; rowY += 28; }
        BOOL mine = [entry[@"by_me"] boolValue];
        BOOL dark = OTIsDarkAppearance(self.effectiveAppearance);
        NSColor *fill = mine ? OTSelection() : (dark ? [NSColor.whiteColor colorWithAlphaComponent:0.09] : [NSColor.blackColor colorWithAlphaComponent:0.06]);
        OTChatSurface *chip = surface(card,NSMakeRect(originX+x,rowY,w,24),fill,12);
        if (chip) {
            chip.stroke = mine ? (dark ? [OTRGB(0x9FB0FF) colorWithAlphaComponent:0.35] : nil) : (dark ? OTControlStroke() : [OTRGB(0x1E2942) colorWithAlphaComponent:0.13]);
            chip.strokeWidth = chip.stroke ? 0.5 : 0;
        }
        NSButton *button = [self button:chip frame:chip.bounds title:text icon:nil event:action(@"React",msg[@"id"],key)];
        button.font = OTTabularFont(12, mine ? NSFontWeightSemibold : NSFontWeightMedium);
        button.contentTintColor = mine ? NSColor.whiteColor : OTColor(0x3D4761,0xD7DDF0);
        button.accessibilitySelected = mine;
        button.toolTip = [NSString stringWithFormat:@"%@ %@ reaction",mine ? @"Remove" : @"Add",key];
        [button setAccessibilityLabel:[NSString stringWithFormat:@"%@, %@ total",button.toolTip,entry[@"count"]]];
        x += w + 5;
    }
    if (drewReaction) {
        if (x > 0 && x + 26 > width) { x = 0; rowY += 28; }
        BOOL dark = OTIsDarkAppearance(self.effectiveAppearance);
        NSColor *addFill = dark ? [NSColor.whiteColor colorWithAlphaComponent:0.07] : [NSColor.blackColor colorWithAlphaComponent:0.04];
        OTChatSurface *addChip = surface(card,NSMakeRect(originX+x,rowY,26,24),addFill,12);
        if (addChip) {
            addChip.stroke = OTControlStroke();
            addChip.strokeWidth = 0.5;
        }
        OTChatButton *addBtn = (OTChatButton *)[self button:addChip frame:addChip.bounds title:@"Add reaction" icon:@"plus" event:nil];
        addBtn.hoverCircle = YES;
        addBtn.image = OTMonoSymbol(@"plus",11,NSFontWeightSemibold,@"Add reaction");
        addBtn.contentTintColor = OTSecondary();
        addBtn.cell.representedObject = msg[@"id"];
        addBtn.action = @selector(chooseEmoji:);
        x += 31;
    }
    if (includeReplies && [msg[@"replies"] count]) {
        NSString *title = replyCount(msg[@"replies"]);
        CGFloat replyW = MIN(width, MAX(68, textSpan(title, 12, NSFontWeightMedium) + 22));
        if (drewReaction || (x > 0 && x + replyW > width)) { rowY += 28; x = 0; }
        NSButton *button = [self button:card frame:NSMakeRect(originX+x,rowY,replyW,24) title:title icon:nil event:action(@"OpenThread",msg[@"id"],nil)];
        button.image = OTMonoSymbol(@"bubble.left.and.bubble.right",11.5,NSFontWeightMedium,nil);
        button.imagePosition = NSImageLeading;
        button.alignment = NSTextAlignmentLeft;
        x += replyW;
        drewAny = YES;
    }
    if (outDrewAny) *outDrewAny = drewAny;
    if (outLastRowY) *outLastRowY = drewAny ? rowY : y;
    if (outLastRowEndX) *outLastRowEndX = drewAny ? x : 0;
    return drewAny ? (rowY + 24) : y;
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

static NSString *OTFormatCodeLanguage(NSString *lang) {
    if (![lang isKindOfClass:NSString.class] || !lang.length) return @"Code";
    NSString *low = lang.lowercaseString;
    NSDictionary *names = @{
        @"swift": @"Swift", @"json": @"JSON", @"js": @"JavaScript", @"javascript": @"JavaScript",
        @"ts": @"TypeScript", @"typescript": @"TypeScript", @"py": @"Python", @"python": @"Python",
        @"sh": @"Shell", @"bash": @"Shell", @"zsh": @"Shell", @"html": @"HTML", @"css": @"CSS",
        @"sql": @"SQL", @"xml": @"XML", @"yaml": @"YAML", @"yml": @"YAML", @"md": @"Markdown",
        @"objc": @"Objective-C", @"c": @"C", @"cpp": @"C++", @"rs": @"Rust", @"rust": @"Rust",
        @"go": @"Go", @"blood": @"Blood"
    };
    return names[low] ?: lang;
}

- (CGFloat)renderMessageBody:(NSString *)body
                          in:(OTChatSurface *)card
                           x:(CGFloat)x
                           y:(CGFloat)y
                       width:(CGFloat)width
                     deleted:(BOOL)deleted
              outgoingBubble:(BOOL)outgoingBubble
                   findQuery:(NSString *)findQuery
                    mentions:(NSArray<NSString *> *)mentions
               activeFindOcc:(NSInteger)activeFindOcc
                   occCursor:(NSInteger *)occCursor {
    __weak OTConversation *weakSelf = self;
    void (^openURL)(NSString *) = ^(NSString *url) {
        __strong OTConversation *strongSelf = weakSelf;
        if (strongSelf && strongSelf->_emit && url.length) {
            strongSelf->_emit(@"OpenMsgUrl", 0, url, @"");
        }
    };
    if (deleted || !OTMessageHasRichBlocks(body)) {
        return paragraphRichEx(card, body, x, y, width, deleted ? 13 : 14,
                               deleted ? OTSecondary() : NSColor.labelColor,
                               deleted, findQuery, mentions, _model[@"account_label"], outgoingBubble,
                               activeFindOcc, occCursor, deleted ? nil : openURL);
    }
    NSArray<NSDictionary *> *blocks = OTSplitMessageBlocks(body);
    BOOL dark = OTIsDarkAppearance(self.effectiveAppearance);
    NSColor *codeFill = outgoingBubble ? OTColor(0xF0F3FC, 0x1A2238) : OTColor(0xF4F6FB, 0x161B26);
    NSColor *codeHeaderFill = outgoingBubble ? OTColor(0xE2E8F7, 0x222D4A) : OTColor(0xE8ECF5, 0x1F2636);
    NSColor *codeDivider = outgoingBubble ? OTColor(0xBFCBE8, 0x3C4B73) : OTColor(0xCBD3E4, 0x343E57);
    NSColor *codeBorder = outgoingBubble ? OTColor(0xB4C1E2, 0x3B4A70) : OTControlStroke();
    NSColor *codeInk = outgoingBubble ? OTColor(0x16224F, 0xE8EEFF) : OTColor(0x1D2436, 0xDCE3F5);
    NSColor *headerInk = outgoingBubble ? OTColor(0x36497A, 0xB8C5E8) : OTSecondary();
    NSColor *quoteFill = outgoingBubble
        ? [OTColor(0x1D2D5C, 0x162040) colorWithAlphaComponent:dark ? 0.42 : 0.08]
        : [OTColor(0x1D2742, 0xE6ECFF) colorWithAlphaComponent:dark ? 0.08 : 0.05];
    NSColor *quoteInk = outgoingBubble ? OTColor(0x283A73, 0xCBD6F5) : OTSecondary();
    NSColor *quoteStripe = outgoingBubble ? OTColor(0x3D52A6, 0x9BB2FF) : OTAccent();
    NSDictionary *codeMeasureAttrs = @{NSFontAttributeName: [NSFont monospacedSystemFontOfSize:12 weight:NSFontWeightRegular]};
    for (NSUInteger i = 0; i < blocks.count; i++) {
        NSDictionary *block = blocks[i];
        NSInteger kind = [block[@"kind"] integerValue];
        NSString *text = block[@"text"] ?: @"";
        if (i > 0) {
            NSInteger prevKind = [blocks[i - 1][@"kind"] integerValue];
            y += (kind == 1 || prevKind == 1 || kind == 2 || prevKind == 2) ? 8 : 6;
        }
        if (kind == 1) {
            NSString *lang = block[@"lang"];
            NSString *header = OTFormatCodeLanguage(lang);
            CGFloat textW = MAX(1, width - 20);
            CGFloat maxLineW = 0;
            for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
                CGFloat lw = ceil([line sizeWithAttributes:codeMeasureAttrs].width);
                if (lw > maxLineW) maxLineW = lw;
            }
            BOOL overflowX = maxLineW > textW + 2;
            CGFloat contentW = overflowX ? (ceil(maxLineW) + 8) : textW;
            CGFloat codeH = codeParagraph(nil, text, 0, 0, contentW, codeInk, lang, outgoingBubble, findQuery, overflowX, -1, NULL);
            CGFloat scrollH = codeH + 20;
            CGFloat cardH = overflowX ? (27 + scrollH) : (27 + 8 + codeH + 9);
            OTChatSurface *codeCard = surface(card, NSMakeRect(x, y, width, cardH), codeFill, 8);
            if (codeCard) {
                codeCard.wantsLayer = YES;
                codeCard.layer.cornerRadius = 8;
                codeCard.layer.masksToBounds = YES;
                codeCard.stroke = codeBorder;
                codeCard.strokeWidth = 0.5;
                OTChatSurface *band = surface(codeCard, NSMakeRect(0.5, 0.5, MAX(1, width - 1), 26), codeHeaderFill, 0);
                label(band, header, NSMakeRect(10, 5.5, MAX(1, width - 78), 15), 11, NSFontWeightSemibold, headerInk);
                OTChatButton *copyBtn = (OTChatButton *)[self button:band frame:NSMakeRect(width - 64, 2.5, 54, 21)
                                                               title:@"Copy" icon:nil event:action(@"CopyText", nil, text)];
                copyBtn.pillTint = OTAccent();
                copyBtn.action = @selector(copyCode:);
                copyBtn.accessibilityLabel = @"Copy code";
                copyBtn.toolTip = @"Copy code";
                surface(codeCard, NSMakeRect(0.5, 26.5, MAX(1, width - 1), 1), codeDivider, 0);
                if (overflowX) {
                    OTCodeScrollView *codeScroll = [codeCard reuse:OTCodeScrollView.class];
                    if (!codeScroll) {
                        codeScroll = [[OTCodeScrollView alloc] initWithFrame:NSMakeRect(0.5, 27.5, MAX(1, width - 1), MAX(1, scrollH - 0.5))];
                        [codeCard addSubview:codeScroll];
                    }
                    codeScroll.frame = NSMakeRect(0.5, 27.5, MAX(1, width - 1), MAX(1, scrollH - 0.5));
                    codeScroll.fadeColor = codeFill;
                    OTChatSurface *codeDoc = [codeScroll.documentView isKindOfClass:OTChatSurface.class] ? (OTChatSurface *)codeScroll.documentView : nil;
                    if (!codeDoc) {
                        codeDoc = [[OTChatSurface alloc] initWithFrame:NSMakeRect(0, 0, contentW + 20, MAX(1, scrollH - 0.5))];
                        codeScroll.documentView = codeDoc;
                    }
                    [codeDoc setFrameSize:NSMakeSize(contentW + 20, MAX(1, scrollH - 0.5))];
                    codeParagraph(codeDoc, text, 10, 8, contentW, codeInk, lang, outgoingBubble, findQuery, YES, activeFindOcc, occCursor);
                    [codeScroll updateFades];
                } else {
                    codeParagraph(codeCard, text, 10, 35, textW, codeInk, lang, outgoingBubble, findQuery, NO, activeFindOcc, occCursor);
                }
            }
            y += cardH;
        } else if (kind == 2) {
            CGFloat textW = MAX(1, width - 22);
            CGFloat qH = paragraphRichEx(nil, text, 0, 0, textW, 13, quoteInk, NO, findQuery, mentions, _model[@"account_label"], outgoingBubble, -1, NULL, nil);
            CGFloat cardH = 6 + qH + 6;
            OTChatSurface *qCard = surface(card, NSMakeRect(x, y, width, cardH), quoteFill, 8);
            if (qCard) {
                qCard.accentStripeColor = quoteStripe;
                paragraphRichEx(qCard, text, 13, 6, textW, 13, quoteInk, NO, findQuery, mentions, _model[@"account_label"], outgoingBubble, activeFindOcc, occCursor, openURL);
            }
            y += cardH;
        } else {
            y = paragraphRichEx(card, text, x, y, width, 14, NSColor.labelColor, NO, findQuery, mentions, _model[@"account_label"], outgoingBubble, activeFindOcc, occCursor, openURL);
        }
    }
    return y;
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
    NSArray<NSString *> *inlineImages = deleted ? @[] : OTMessageInlineImages(msg);
    BOOL files = [msg[@"file_attachments"] count] > 0;
    BOOL hasLinkCard = [msg[@"link_preview"][@"url"] length] > 0
        || ([msg[@"url"] length] > 0 && ![inlineImages containsObject:msg[@"url"]] && !OTSkypeMediaURL(msg[@"url"]));
    BOOL hasTranslation = !deleted && !thread && [msg[@"translated_body"] length] > 0;
    BOOL preview = hasLinkCard || hasTranslation || inlineImages.count > 0
                   || (!files && [msg[@"attachments"] count]);
    BOOL hasFooter = [msg[@"replies"] count] || [msg[@"likes"] integerValue] || [msg[@"reactions"] count];
    BOOL quickReply = channel && !thread && !deleted;
    BOOL channelQuickLike = quickReply && roomWidth >= 500;
    CGFloat menuWidth = channel && !thread && !deleted ? (channelQuickLike ? 82 : quickReply ? 54 : 24) : 0;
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
    BOOL hasRichBlocks = !deleted && OTMessageHasRichBlocks(msg[@"body"]);
    NSString *subject = deleted ? nil : msg[@"subject"];
    BOOL hasSubject = [subject isKindOfClass:NSString.class] && subject.length > 0;
    BOOL inlineTime = NO;
    if (bubble) {
        NSString *rawBody = msg[@"body"] ?: @"";
        BOOL hasMarkdown = [rawBody containsString:@"`"] || [rawBody containsString:@"*"] || [rawBody containsString:@"~~"];
        CGFloat natural = hasMarkdown
            ? ceil([OTStyledMessageBody(rawBody, 14, NSColor.labelColor, nil, nil, mine, nil, -1, NULL)
                boundingRectWithSize:NSMakeSize(CGFLOAT_MAX, CGFLOAT_MAX) options:NSStringDrawingUsesLineFragmentOrigin].size.width)
            : textSpan(rawBody, 14, NSFontWeightRegular);
        width = (hasRichBlocks && roomWidth < 430)
            ? MAX(120, width - 4)
            : MIN(width-30,MIN(570,floor(roomWidth*.82)));
        CGFloat padded = natural + (hasMarkdown ? 34 : 30);
        inlineTime = !files && !preview && !hasFooter && !hasRichBlocks && !hasSubject && padded+timeWidth+8 <= width && ![msg[@"body"] containsString:@"\n"];
        if (inlineTime) padded += timeWidth+8;
        CGFloat senderWidth = mine || continued ? 0 : textSpan(msg[@"sender"],13,NSFontWeightSemibold);
        CGFloat minimum = (hasLinkCard || hasTranslation) ? 390 : MAX(78,MIN(360,senderWidth+30));
        if (hasRichBlocks) minimum = MAX(minimum, MIN(width, 380));
        if (hasSubject) minimum = MAX(minimum, MIN(width, 320));
        if (inlineImages.count == 1) {
            NSSize box = OTInlineImageBoxSize(inlineImages.firstObject, MIN(width-28,300), NO);
            minimum = MAX(minimum, MIN(width, box.width + 28));
        } else if (inlineImages.count > 1) {
            minimum = MAX(minimum, MIN(width, 320));
        }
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
    NSInteger activeFindOcc = (found && findQuery.length) ? timeline.highlightOccurrence : -1;
    NSInteger occCursor = 0;
    if (hasSubject) {
        if (status.length) top += 4;
        top = headlineParagraph(card, subject, bodyX, top, inner, NSColor.labelColor, findQuery, activeFindOcc, &occCursor) + 7;
    }
    BOOL hideBody = !deleted && inlineImages.count > 0 && [msg[@"body"] isEqual:@"[Attachment]"];
    if (!hideBody && ([msg[@"body"] length] || deleted || !(files || preview || inlineImages.count))) {
        if (!deleted && !hasSubject && !replyTo.length && !status.length && [msg[@"body"] hasPrefix:@"```"]) top += 3;
        NSMutableArray<NSString *> *mentions = [NSMutableArray array];
        if ([_model[@"mention_names"] isKindOfClass:NSArray.class]) [mentions addObjectsFromArray:_model[@"mention_names"]];
        if ([_model[@"room_members"] isKindOfClass:NSArray.class]) [mentions addObjectsFromArray:_model[@"room_members"]];
        top = [self renderMessageBody:msg[@"body"] in:card x:bodyX y:top width:bodyWidth
                              deleted:deleted outgoingBubble:bubble && mine && !deleted && !failed
                            findQuery:findQuery mentions:mentions
                        activeFindOcc:activeFindOcc occCursor:&occCursor];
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
    CGFloat footerLastY = top;
    CGFloat footerLastEndX = 0;
    BOOL drewFooter = NO;
    if (!deleted && (!thread || parent)) {
        top = [self footer:msg in:card x:bodyX y:top width:inner includeReplies:!parent
                  lastRowY:&footerLastY lastRowEndX:&footerLastEndX drewAny:&drewFooter];
    }
    BOOL footerTime = bubble && !inlineTime;
    BOOL shareLastRow = footerTime && drewFooter && (footerLastEndX + 8 + timeWidth <= inner);
    CGFloat metaY = shareLastRow ? (footerLastY + 4) : footerTime ? (top + 4) : inlineTime ? (bodyBottom - 15) : 9;
    if (footerTime && !shareLastRow) top += 18;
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
        if (channelQuickLike) {
            NSRect likeRect = NSMakeRect(width-86,NSMinY(postMenu),26,NSHeight(postMenu));
            OTChatButton *likeBtn = (OTChatButton *)[self button:card frame:likeRect title:@"Quick like" icon:@"hand.thumbsup" event:action(@"React",mid,@"like")];
            likeBtn.hoverCircle = YES;
        }
        NSRect reply = NSMakeRect(width-58,NSMinY(postMenu),26,NSHeight(postMenu));
        OTChatButton *replyBtn = (OTChatButton *)[self button:card frame:reply title:@"Reply" icon:@"arrowshape.turn.up.left" event:action(@"OpenThread",mid,nil)];
        replyBtn.hoverCircle = YES;
    }
    if (shareLastRow) top = MAX(top, metaY + 16);
    CGFloat cardH = top + 8;
    [card setFrameSize:NSMakeSize(width,cardH)];
    doc.actions = nil;
    doc.actionBarFrame = NSZeroRect;
    doc.actionDividerX = 0;
    doc.hoverButtons = nil;
    if (!thread && !deleted && card) {
        CGFloat sideSpace = bubble ? (mine ? x : (roomWidth - (x + width))) : 0;
        BOOL wideSide = bubble && sideSpace >= 98;
        BOOL fullReactions = bubble && sideSpace >= 224;
        CGFloat pillY = cardH <= 48 ? y + floor((cardH - 28)/2) : y + 6;
        if (bubble) {
            NSMutableArray<NSButton *> *group = [NSMutableArray array];
            NSColor *barInk = OTColor(0x454F69,0xCFD7EC);
            if (fullReactions) {
                NSMutableArray<NSDictionary *> *picked = [NSMutableArray array];
                NSArray *rk = _model[@"reaction_keys"];
                for (NSString *pref in @[@"like", @"heart", @"laugh", @"surprised"]) {
                    NSDictionary *found = findBy(rk, @"key", pref);
                    if (found) [picked addObject:found];
                }
                if (!picked.count && [rk isKindOfClass:NSArray.class]) {
                    for (NSDictionary *entry in rk) {
                        [picked addObject:entry];
                        if (picked.count >= 4) break;
                    }
                }
                if (!picked.count) [picked addObject:@{@"key": @"like", @"glyph": @"👍", @"label": @"Like"}];
                NSArray *existingReactions = msg[@"reactions"];
                CGFloat barW = picked.count * 26 + 26 + 12 + 26 + 26 + 12;
                CGFloat barX = mine ? x - barW - 6 : x + width + 6;
                doc.actionBarFrame = NSMakeRect(barX, pillY, barW, 28);
                CGFloat cx = barX + 6;
                for (NSDictionary *entry in picked) {
                    NSString *key = entry[@"key"] ?: @"like";
                    NSString *glyph = entry[@"glyph"] ?: @"👍";
                    NSString *rLabel = entry[@"label"] ?: key;
                    BOOL byMe = [key isEqual:@"like"] ? [msg[@"liked_by_me"] boolValue] : NO;
                    NSDictionary *ex = findBy(existingReactions, @"key", key);
                    if (ex) byMe = [ex[@"by_me"] boolValue];
                    OTChatButton *rb = (OTChatButton *)[self button:doc frame:NSMakeRect(cx, pillY + 1, 26, 26)
                                                              title:glyph icon:nil event:action(@"React", mid, key)];
                    rb.emojiGlyph = YES;
                    rb.quickReactActive = byMe;
                    rb.accessibilitySelected = byMe;
                    NSString *rTitle = [NSString stringWithFormat:@"React with %@", rLabel];
                    rb.accessibilityLabel = rb.toolTip = rTitle;
                    [group addObject:rb];
                    cx += 26;
                }
                NSButton *moreReact = [self button:doc frame:NSMakeRect(cx, pillY + 1, 26, 26)
                                             title:@"More reactions" icon:@"plus.circle" event:nil];
                moreReact.image = OTMonoSymbol(@"plus.circle", 13.5, NSFontWeightMedium, @"More reactions");
                moreReact.contentTintColor = barInk;
                moreReact.cell.representedObject = mid;
                moreReact.action = @selector(chooseEmoji:);
                moreReact.needsDisplay = YES;
                [group addObject:moreReact];
                cx += 26;
                doc.actionDividerX = cx + 6;
                cx += 12;
                NSButton *replyBtn = [self button:doc frame:NSMakeRect(cx, pillY + 1, 26, 26)
                                            title:@"Reply" icon:@"arrowshape.turn.up.left" event:action(@"OpenThread", mid, nil)];
                replyBtn.image = OTMonoSymbol(@"arrowshape.turn.up.left", 13.5, NSFontWeightMedium, @"Reply");
                replyBtn.contentTintColor = barInk;
                replyBtn.needsDisplay = YES;
                cx += 26;
                NSButton *more = [self button:doc frame:NSMakeRect(cx, pillY + 1, 26, 26)
                                        title:@"Message actions" icon:@"ellipsis" event:nil];
                more.image = OTMonoSymbol(@"ellipsis", 13.5, NSFontWeightMedium, @"Message actions");
                more.contentTintColor = barInk;
                more.needsDisplay = YES;
                [group addObjectsFromArray:@[replyBtn, more]];
                doc.actions = more;
                doc.hoverButtons = group;
                more.action = @selector(showMenu:);
                OTMessageMenu *menu = [OTMessageMenu new];
                menu.message = msg;
                menu.delegate = self;
                more.menu = menu;
                card.menu = menu;
            } else if (wideSide) {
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
        if (parent) {
            NSMenuItem *reactions = [replyMenu addItemWithTitle:@"Add reaction" action:nil keyEquivalent:@""];
            reactions.image = [NSImage imageWithSystemSymbolName:@"face.smiling" accessibilityDescription:nil];
            reactions.submenu = [self emojiMenuForMessage:mid];
        } else if (!channel) {
            [self item:replyMenu title:@"Quote reply" icon:@"arrowshape.turn.up.left"
                 event:action(@"SetThreadReplyTarget",target ? @0 : mid,nil)];
        }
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
        NSString *senderAvatarID = mine ? _model[@"own_avatar_id"] : msg[@"sender_avatar_id"];
        if (![senderAvatarID length] && !mine && !channel && [_model[@"room_members"] count] <= 2 && [msg[@"sender"] isEqual:_room[@"title"]]) senderAvatarID = _room[@"avatar_id"];
        avatar(doc,mine ? nil : msg[@"initials"],senderIdentity,NSMakeRect(margin,faceY,32,32),NO,senderAvatarID);
    } else if (threadFace) {
        NSString *senderAvatarID = mine ? _model[@"own_avatar_id"] : msg[@"sender_avatar_id"];
        if (![senderAvatarID length] && !mine && !channel && [_model[@"room_members"] count] <= 2 && [msg[@"sender"] isEqual:_room[@"title"]]) senderAvatarID = _room[@"avatar_id"];
        avatar(doc,mine ? nil : msg[@"initials"],senderIdentity,NSMakeRect(margin,y+6,24,24),NO,senderAvatarID);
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
    if ([item isKindOfClass:OTUnreadDivider.class]) {
        if (view) {
            NSUInteger cnt = ((OTUnreadDivider *)item).count;
            NSString *badgeText = cnt > 1
                ? [NSString stringWithFormat:@"%lu new messages", (unsigned long)cnt]
                : (cnt == 1 ? @"1 new message" : @"New");
            NSFont *font = [NSFont systemFontOfSize:11.5 weight:NSFontWeightSemibold];
            CGFloat span = MIN(width - 40, ceil([badgeText sizeWithAttributes:@{NSFontAttributeName: font}].width) + 22);
            CGFloat lineY = y + 15;
            CGFloat pillX = floor((width - span) / 2);
            CGFloat leftW = MAX(0, pillX - 28);
            NSColor *lineColor = [OTAccent() colorWithAlphaComponent:OTIsDarkAppearance(self.effectiveAppearance) ? 0.50 : 0.36];
            if (leftW > 0) {
                surface(view, NSMakeRect(16, lineY - 0.5, leftW, 1.0), lineColor, 0);
                surface(view, NSMakeRect(pillX + span + 12, lineY - 0.5, MAX(0, width - 16 - (pillX + span + 12)), 1.0), lineColor, 0);
            }
            BOOL dark = OTIsDarkAppearance(self.effectiveAppearance);
            OTChatSurface *pill = surface(view, NSMakeRect(floor((width - span) / 2), y + 4, span, 22),
                                          [OTAccent() colorWithAlphaComponent:dark ? 0.16 : 0.10], 11);
            if (pill) {
                pill.stroke = [OTAccent() colorWithAlphaComponent:dark ? 0.42 : 0.30];
                pill.strokeWidth = 0.5;
            }
            NSTextField *lbl = label(pill, badgeText, NSMakeRect(0, 3, span, 16), 11.5, NSFontWeightSemibold, OTAccent());
            lbl.alignment = NSTextAlignmentCenter;
            lbl.accessibilityLabel = @"New messages";
        }
        return y + 32;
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
                     _model[@"mention_names"] ?: @[], _model[@"room_members"] ?: @[], @(_mediaEpoch),
                     _model[@"room_unread_divider"] ?: @0, _model[@"room_unread_count"] ?: @0];
    BOOL changed = ![old.firstObject isEqual:key[0]] || ![old[1] isEqual:key[1]];
    BOOL sameMedia = old.count > 17 && [old[17] isEqual:key[17]];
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
            NSNumber *unreadDivID = _model[@"room_unread_divider"];
            NSUInteger unreadDivCount = [_model[@"room_unread_count"] unsignedIntegerValue];
            BOOL insertedUnread = NO;
            for (NSDictionary *message in _model[@"messages"]) {
                long long ms = [message[@"arrival_ms"] longLongValue];
                if (ms > 0) {
                    NSString *day = [_dayFormat stringFromDate:[NSDate dateWithTimeIntervalSince1970:ms/1000.]];
                    if (![previous isEqual:day]) [rows addObject:day];
                    previous = day;
                }
                if (!insertedUnread && unreadDivID.unsignedLongLongValue > 0 && [message[@"id"] isEqual:unreadDivID]) {
                    OTUnreadDivider *div = [OTUnreadDivider new];
                    div.count = unreadDivCount;
                    [rows addObject:div];
                    insertedUnread = YES;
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
            BOOL unchanged = sameGeometry && sameReactions && sameMedia && [previousRows[i] isEqual:rows[i]];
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
    _topFade.hidden = !_room || _mainScroll.hidden || NSMinY(_mainScroll.documentVisibleRect) <= 1;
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
    if (!mid) table.highlightOccurrence = -1;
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
    NSMutableArray<NSDictionary *> *matches = [NSMutableArray array];
    OTTimeline *table = self.activeScroll.documentView;
    NSString *query = _find.stringValue;
    if (query.length) for (id item in table.rows) {
        if ([item isKindOfClass:NSDictionary.class]) {
            NSUInteger occs = OTCountMessageFindOccurrences(item, query);
            for (NSUInteger k = 0; k < occs; k++) {
                [matches addObject:@{@"id": item[@"id"], @"occ": @(k)}];
            }
        }
    }
    NSInteger count = matches.count;
    _match = count ? (step ? (_match+step+count)%count : count-1) : 0;
    _count.stringValue = count ? [NSString stringWithFormat:@"%ld of %ld",(long)_match+1,(long)count] : query.length ? @"No results" : @"";
    _findPrev.enabled = _findNext.enabled = count > 1;
    _findPrev.contentTintColor = count > 1 ? OTSecondary() : [OTSecondary() colorWithAlphaComponent:0.35];
    _findNext.contentTintColor = count > 1 ? OTSecondary() : [OTSecondary() colorWithAlphaComponent:0.35];
    table.highlightOccurrence = count ? [matches[_match][@"occ"] integerValue] : -1;
    [self highlight:count ? matches[_match][@"id"] : nil];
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
        bar.fill = OTColor(0xFFFFFF, 0x252C3E);
        bar.stroke = OTColor(0xCBD3E4, 0x3F4B66);
        bar.strokeWidth = 0.75;
        bar.radius = 13;
        bar.elevated = YES;
        _findBar = bar;
        OTCleanSearchField *findField = [[OTCleanSearchField alloc] initWithFrame:NSMakeRect(8,7,174,28)];
        findField.cornerRadius = 7;
        findField.surfaceFill = OTColor(0xF4F6FB, 0x1A2030);
        OTStyleSearchPlaceholder(findField, _parent ? @"Find in thread" : @"Find in chat");
        findField.accessibilityLabel = _parent ? @"Find in thread" : @"Find in chat";
        findField.delegate = self;
        findField.autoresizingMask = NSViewWidthSizable;
        _find = findField;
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
            if (i == 0) { _findPrev = b; b.enabled = NO; b.contentTintColor = [OTSecondary() colorWithAlphaComponent:0.50]; }
            if (i == 1) { _findNext = b; b.enabled = NO; b.contentTintColor = [OTSecondary() colorWithAlphaComponent:0.50]; }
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
        avatar(title,_room[@"initials"],_model[@"room_title"],avFrame,channel,isDirect ? _room[@"avatar_id"] : nil);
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
    CGFloat y = 52;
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
    return [self suggestionsForInput:_composer];
}

- (NSArray *)suggestionsForInput:(OTChatInput *)input {
    if (input != _suggestionInput) {
        _suggestionInput = input;
        _lastSuggestionText = nil;
        _dismissedSuggestionText = nil;
        _suggestionIndex = 0;
    }
    BOOL isReply = (input == _reply);
    NSString *text = isReply ? _model[@"thread_composer"] : _model[@"composer"];
    if (![text isEqual:_lastSuggestionText]) {
        _lastSuggestionText = [text copy];
        _suggestionIndex = 0;
        if (_dismissedSuggestionText && ![_dismissedSuggestionText isEqualToString:text]) {
            _dismissedSuggestionText = nil;
        }
    }
    if (!text.length || [_dismissedSuggestionText isEqualToString:text]) return @[];
    NSRange range = [text rangeOfString:@"(?:^|[\\s(])(:[a-zA-Z0-9_+\\-]{2,}|@[^\\s@]*)$" options:NSRegularExpressionSearch];
    if (range.location == NSNotFound) return @[];
    NSString *token = [text substringFromIndex:range.location];
    if (![token hasPrefix:@"@"] && ![token hasPrefix:@":"]) token = [token substringFromIndex:1];
    NSString *query = [token substringFromIndex:1];
    NSMutableArray *matches = [NSMutableArray array];
    if ([token hasPrefix:@":"]) {
        NSString *evName = isReply ? @"ThreadInsertShortcode" : @"InsertShortcode";
        for (NSDictionary *entry in _model[@"emoji_catalog"]) {
            if ([entry[@"code"] localizedCaseInsensitiveContainsString:query])
                [matches addObject:@[[NSString stringWithFormat:@"%@  %@",entry[@"glyph"],entry[@"code"]],action(evName,nil,entry[@"glyph"])]];
            if (matches.count==6) break;
        }
    } else {
        NSString *evName = isReply ? @"ThreadInsertMention" : @"InsertMention";
        NSString *acct = [_model[@"account_label"] isKindOfClass:NSString.class] ? _model[@"account_label"] : @"";
        NSMutableSet<NSString *> *seen = [NSMutableSet set];
        NSMutableArray<NSString *> *candidates = [NSMutableArray array];
        for (NSString *key in @[@"room_members", @"mention_names"]) {
            NSArray *list = _model[key];
            if (![list isKindOfClass:NSArray.class]) continue;
            for (NSString *name in list) {
                if (![name isKindOfClass:NSString.class] || !name.length) continue;
                if (acct.length && [name caseInsensitiveCompare:acct] == NSOrderedSame) continue;
                NSString *low = name.lowercaseString;
                if ([seen containsObject:low]) continue;
                [seen addObject:low];
                [candidates addObject:name];
            }
        }
        for (NSString *name in candidates) {
            if (!query.length || [name localizedCaseInsensitiveContainsString:query])
                [matches addObject:@[[@"@" stringByAppendingString:name],action(evName,nil,name)]];
            if (matches.count==4) break;
        }
    }
    return matches;
}

- (CGFloat)renderSuggestionStrip:(NSArray *)suggestions x:(CGFloat)x y:(CGFloat)y width:(CGFloat)w {
    OTChatSurface *strip = surface(_chrome,NSMakeRect(x,y-36,w,32),OTControlFill(),12);
    if (strip) {
        strip.stroke = OTControlStroke();
        strip.strokeWidth = 0.5;
        strip.elevated = YES;
        CGFloat cx = 6;
        NSInteger idx = 0;
        for (NSArray *match in suggestions) {
            CGFloat cw = MIN(MAX(48,w-12),textSpan(match[0],11.5,NSFontWeightSemibold)+22);
            if (cx + cw > w - 6 && cx > 6) break;
            OTChatButton *chip = (OTChatButton *)[self button:strip frame:NSMakeRect(cx,4,cw,24) title:match[0] icon:nil event:match[1]];
            BOOL isActive = (idx == _suggestionIndex);
            chip.activeChip = isActive;
            chip.pillTint = isActive ? nil : OTAccent();
            chip.accessibilitySelected = isActive;
            cx += cw + 5;
            idx++;
        }
        [strip setFrameSize:NSMakeSize(MIN(w,MAX(60,cx+1)),32)];
    }
    return y - 40;
}

- (CGFloat)contextFor:(OTChatInput *)input x:(CGFloat)x y:(CGFloat)y width:(CGFloat)w {
    if (input == _reply) {
        if (![_model[@"room_channel"] boolValue]) {
            BOOL picked = [_model[@"thread_reply_target_id"] unsignedLongLongValue] != 0;
            NSDictionary *quote = findBy(_parent[@"replies"],@"id",_model[@"quoted_reply_id"]);
            if (quote || picked || [_parent[@"replies"] count]) {
                if (!quote && !picked) quote = _parent;
                NSString *name = [quote[@"from_me"] boolValue] ? @"yourself" : quote[@"sender"];
                NSString *title = quote ? [NSString stringWithFormat:@"Replying to %@",name] : @"Reply unavailable";
                NSString *excerpt = quote ? messageExcerpt(quote) : @"Clear the selection or choose another reply.";
                OTChatSurface *strip = surface(_chrome,NSMakeRect(x,y-50,w,46),OTColor(0xE8EDF7,0x22283A),11);
                if (strip) { strip.stroke = OTControlStroke(); strip.strokeWidth = 0.5; strip.accentStripeColor = OTAccent(); }
                CGFloat textWidth = MAX(1,w-(picked ? 48 : 20));
                label(strip,title,NSMakeRect(12,6,textWidth,16),11.5,NSFontWeightSemibold,OTAccent());
                label(strip,excerpt,NSMakeRect(12,23,textWidth,16),12,NSFontWeightRegular,OTSecondary()).toolTip = excerpt;
                if (picked) {
                    OTChatButton *clear = (OTChatButton *)[self button:strip frame:NSMakeRect(w-32,11,24,24) title:@"Clear reply target" icon:@"xmark.circle.fill" event:action(@"SetThreadReplyTarget",@0,nil)];
                    clear.hoverCircle = YES;
                }
                y -= 56;
            }
        }
        NSArray *replySug = [self suggestionsForInput:_reply];
        if (replySug.count) y = [self renderSuggestionStrip:replySug x:x y:y width:w];
        return y;
    }
    if (input == _edit) {
        OTChatSurface *strip = surface(_chrome,NSMakeRect(x,y-36,w,32),OTColor(0xE8EDF7,0x22283A),10);
        if (strip) { strip.stroke = OTControlStroke(); strip.strokeWidth = 0.5; strip.accentStripeColor = OTAccent(); }
        label(strip,@"Editing message",NSMakeRect(12,7,MAX(1,w-92),18),12,NSFontWeightSemibold,OTAccent());
        NSButton *cancel = [self button:strip frame:NSMakeRect(w-74,4,68,24) title:@"Cancel" icon:nil event:action(@"CancelEdit",nil,nil)];
        cancel.contentTintColor = OTSecondary();
        return y-42;
    }
    NSArray *suggestions = [self suggestionsForInput:_composer];
    NSDictionary *preview = _model[@"composer_preview"];
    NSString *url = _model[@"composer_url"];
    if (suggestions.count) {
        y = [self renderSuggestionStrip:suggestions x:x y:y width:w];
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
    BOOL showEmoji = !editing;
    CGFloat sendWidth = editing ? 72 : 44;
    CGFloat left = x+pad+(main ? 52 : 0);
    CGFloat sendX = x+width-pad-sendWidth;
    CGFloat w = sendX-8-left;
    CGFloat textWidth = w-(showEmoji ? 54 : 24);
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
    if (showEmoji) {
        NSString *emojiLabel = main ? @"Emoji" : @"Reply emoji";
        OTChatButton *emoji = (OTChatButton *)[self button:tray frame:NSMakeRect(w-40,trayHeight-40,36,36)
                                  title:emojiLabel icon:@"face.smiling" event:nil];
        emoji.hoverCircle = YES;
        emoji.image = OTMonoSymbol(@"face.smiling",16.5,NSFontWeightMedium,emojiLabel);
        emoji.contentTintColor = OTSecondary();
        emoji.cell.representedObject = main ? nil : @"thread";
        emoji.action = @selector(chooseEmoji:);
    }
    if (main) {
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
        _topFade.hidden = YES;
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
        _topFade.frame = NSMakeRect(0,NSMinY(_mainScroll.frame),NSWidth(_mainScroll.frame),16);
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
    NSUInteger unread = _parent ? 0 : [_model[@"room_unread_count"] unsignedIntegerValue];
    _latest.unreadCount = unread;
    BOOL liveGlass = [self useGlass] && NSApp.activationPolicy != NSApplicationActivationPolicyProhibited;
    if (unread > 0) {
        NSString *badgeText = unread > 99 ? @"99+ new" : [NSString stringWithFormat:@"%lu new", (unsigned long)unread];
        CGFloat pillW = MAX(84, textSpan(badgeText, 12, NSFontWeightSemibold) + 34);
        _latest.frame = NSMakeRect(NSMaxX(visible) - pillW - 12, NSMaxY(visible) - 52, pillW, 32);
        _latest.image = nil;
        _latest.accessibilityLabel = [NSString stringWithFormat:@"%lu new %@, jump to latest",
                                      (unsigned long)unread, unread == 1 ? @"message" : @"messages"];
        _latest.toolTip = @"Jump to latest (⌘J)";
        _latest.wantsLayer = YES;
        _latest.layer.cornerRadius = 16;
        _latest.layer.backgroundColor = NSColor.clearColor.CGColor;
        _latest.layer.borderWidth = 0;
        _latest.layer.shadowColor = NSColor.blackColor.CGColor;
        _latest.layer.shadowOpacity = OTIsDarkAppearance(self.effectiveAppearance) ? 0.50 : 0.24;
        _latest.layer.shadowRadius = 8;
        _latest.layer.shadowOffset = NSMakeSize(0, -2);
        _latest.layer.masksToBounds = NO;
    } else {
        _latest.frame = NSMakeRect(NSMaxX(visible)-44,NSMaxY(visible)-52,32,32);
        _latest.image = OTMonoSymbol(@"chevron.down",13.5,NSFontWeightSemibold,@"Latest message");
        _latest.contentTintColor = NSColor.labelColor;
        _latest.accessibilityLabel = @"Latest message";
        _latest.toolTip = @"Latest message (⌘J)";
        OTStyleCircle(_latest,[self useGlass]);
        if (!liveGlass) {
            _latest.layer.shadowColor = NSColor.blackColor.CGColor;
            _latest.layer.shadowOpacity = OTIsDarkAppearance(self.effectiveAppearance) ? 0.52 : 0.24;
            _latest.layer.shadowRadius = 8;
            _latest.layer.shadowOffset = NSMakeSize(0,-2);
            _latest.layer.masksToBounds = NO;
        }
    }
    _latest.needsDisplay = YES;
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
