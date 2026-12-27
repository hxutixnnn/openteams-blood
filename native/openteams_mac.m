#import <AppKit/AppKit.h>
#import <Foundation/Foundation.h>
#import <Security/Security.h>
#import <UserNotifications/UserNotifications.h>
#import <WebKit/WebKit.h>
#include <stdint.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

static NSString *const OT_TEAMS_URL = @"https://teams.cloud.microsoft/";
static NSString *const OT_SAFARI_UA = @"Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.2 Safari/605.1.15";
static NSString *const OT_SESSION_SCRIPT =
    @"(() => {"
    "if (location.origin !== 'https://teams.cloud.microsoft') return '';"
    "const decode = token => {"
    "  const part = token.split('.')[1].replace(/-/g, '+').replace(/_/g, '/');"
    "  return JSON.parse(decodeURIComponent(Array.from(atob(part), c => '%' + c.charCodeAt(0).toString(16).padStart(2, '0')).join('')));"
    "};"
    "for (const key of Object.keys(localStorage)) {"
    "  if (!key.startsWith('msal.2|') || !key.includes('|accesstoken|') || !key.includes('https://chatsvcagg.teams.microsoft.com/')) continue;"
    "  try {"
    "    const token = JSON.parse(localStorage.getItem(key));"
    "    if (token.clientId !== '5e3ce6c0-2b1f-4285-8d4b-75ee78787346' || Number(token.expiresOn) * 1000 <= Date.now() + 30000) continue;"
    "    const claims = decode(token.secret);"
    "    const routes = Object.keys(localStorage).filter(k => k.endsWith('.Discover.DISCOVER-REGION-GTM'));"
    "    const matchingRoutes = routes.filter(k => k.includes(claims.oid));"
    "    const matching = matchingRoutes.length === 1 ? matchingRoutes[0] : null;"
    "    if (!matching) continue;"
    "    const route = JSON.parse(localStorage.getItem(matching)).item;"
    "    let messaging;"
    "    for (const messagingKey of Object.keys(localStorage)) {"
    "      if (!messagingKey.startsWith('msal.2|') || !messagingKey.includes('|accesstoken|') || !/https:\\/\\/ic3(?:-non-cae)?\\.teams\\.office\\.com/.test(messagingKey)) continue;"
    "      try {"
    "        const candidate = JSON.parse(localStorage.getItem(messagingKey));"
    "        const identity = decode(candidate.secret);"
    "        if (candidate.clientId !== token.clientId || candidate.homeAccountId !== token.homeAccountId || identity.oid !== claims.oid || identity.tid !== claims.tid || Number(candidate.expiresOn) * 1000 <= Date.now() + 30000) continue;"
    "        if (!['https://ic3.teams.office.com', 'https://ic3-non-cae.teams.office.com'].includes(identity.aud.replace(/\\/$/, ''))) continue;"
    "        messaging = {baseURL: route.chatServiceAfd, accessToken: candidate.secret, expiresAt: Number(candidate.expiresOn)};"
    "        break;"
    "      } catch (_) {}"
    "    }"
    "    let searchDir = {};"
    "    for (const extraKey of Object.keys(localStorage)) {"
    "      if (!extraKey.startsWith('msal.2|') || !extraKey.includes('|accesstoken|')) continue;"
    "      try {"
    "        const candidate = JSON.parse(localStorage.getItem(extraKey));"
    "        if (candidate.clientId !== token.clientId || candidate.homeAccountId !== token.homeAccountId || Number(candidate.expiresOn) * 1000 <= Date.now() + 30000) continue;"
    "        const identity = decode(candidate.secret);"
    "        if (identity.oid !== claims.oid || identity.tid !== claims.tid) continue;"
    "        const aud = identity.aud.replace(/\\/$/, '');"
    "        if (aud === 'https://outlook.office.com' && !searchDir.search) searchDir.search = {accessToken: candidate.secret, expiresAt: Number(candidate.expiresOn)};"
    "        if (aud === 'https://api.spaces.skype.com' && !searchDir.directory) searchDir.directory = {accessToken: candidate.secret, expiresAt: Number(candidate.expiresOn)};"
    "        if (aud.includes('presence.teams.microsoft.com') && !searchDir.presence) searchDir.presence = {accessToken: candidate.secret, expiresAt: Number(candidate.expiresOn)};"
    "      } catch (_) {}"
    "    }"
    "    let refreshToken;"
    "    for (const refreshKey of Object.keys(localStorage)) {"
    "      if (!refreshKey.startsWith('msal.2|') || !refreshKey.includes('|refreshtoken|')) continue;"
    "      try {"
    "        const candidate = JSON.parse(localStorage.getItem(refreshKey));"
    "        if (candidate.clientId === token.clientId && candidate.homeAccountId === token.homeAccountId && candidate.secret) {"
    "          refreshToken = candidate.secret; break;"
    "        }"
    "      } catch (_) {}"
    "    }"
    "    return JSON.stringify({csaBaseURL: route.chatSvcAggAfd, accessToken: token.secret, expiresAt: Number(token.expiresOn), messaging, search: searchDir.search, directory: searchDir.directory, presence: searchDir.presence, presenceBaseURL: route.presenceUPS || route.unifiedPresence || '', directoryBaseURL: route.middleTier, refreshToken, oid: claims.oid, tid: claims.tid, name: claims.name || ''});"
    "  } catch (_) {}"
    "}"
    "return '';"
    "})()";

static NSObject *ot_renew_lock(void) {
    static NSObject *lockObj = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        lockObj = [[NSObject alloc] init];
    });
    return lockObj;
}

static int32_t g_renew_state = 0;
static uint64_t g_renew_generation;
static NSData *g_renew_payload = nil;
static NSString *g_renew_error = @"";

static NSString *ot_form_encode(NSString *value) {
    if (!value) return @"";
    NSMutableCharacterSet *allowed = [NSMutableCharacterSet characterSetWithCharactersInString:@"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"];
    NSString *encoded = [value stringByAddingPercentEncodingWithAllowedCharacters:allowed];
    return encoded ? encoded : @"";
}

static int64_t ot_copy_data(NSData *data, uint8_t *out_buf, uint64_t out_cap) {
    if (!data || !out_buf || out_cap == 0) return -1;
    uint64_t n = (uint64_t)data.length;
    if (n > out_cap) n = out_cap;
    if (n > 0) memcpy(out_buf, data.bytes, (size_t)n);
    return (int64_t)n;
}

static NSDictionary *ot_exchange_scope_sync(
    NSString *tokenURL,
    NSString *clientID,
    NSString *refreshToken,
    NSString *scope,
    int32_t *outStatus,
    NSString **outError
) {
    if (outStatus) *outStatus = 0;
    if (outError) *outError = @"";
    NSURL *url = [NSURL URLWithString:tokenURL];
    if (!url) {
        if (outError) *outError = @"invalid token URL";
        return nil;
    }
    NSString *bodyStr = [NSString stringWithFormat:@"client_id=%@&grant_type=refresh_token&refresh_token=%@&scope=%@",
        ot_form_encode(clientID),
        ot_form_encode(refreshToken),
        ot_form_encode(scope)];
    NSData *bodyData = [bodyStr dataUsingEncoding:NSUTF8StringEncoding];
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    req.HTTPMethod = @"POST";
    req.timeoutInterval = 15.0;
    req.HTTPBody = bodyData;
    [req setValue:@"application/x-www-form-urlencoded" forHTTPHeaderField:@"Content-Type"];
    [req setValue:@"https://teams.cloud.microsoft" forHTTPHeaderField:@"Origin"];
    [req setValue:@"application/json" forHTTPHeaderField:@"Accept"];

    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    __block NSData *respData = nil;
    __block NSInteger statusCode = 0;
    __block NSError *respErr = nil;
    NSURLSessionDataTask *task = [[NSURLSession sharedSession]
        dataTaskWithRequest:req
        completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
            respData = data;
            respErr = error;
            if ([response isKindOfClass:[NSHTTPURLResponse class]]) {
                statusCode = ((NSHTTPURLResponse *)response).statusCode;
            }
            dispatch_semaphore_signal(sem);
        }];
    [task resume];
    dispatch_semaphore_wait(sem, DISPATCH_TIME_FOREVER);

    if (outStatus) *outStatus = (int32_t)statusCode;
    if (respErr) {
        if (outError) *outError = respErr.localizedDescription ? respErr.localizedDescription : @"network error";
        return nil;
    }
    if (statusCode != 200) {
        if (outError) *outError = [NSString stringWithFormat:@"refresh HTTP %ld", (long)statusCode];
        return nil;
    }
    if (!respData) {
        if (outError) *outError = @"empty refresh response";
        return nil;
    }
    NSError *jsonErr = nil;
    id obj = [NSJSONSerialization JSONObjectWithData:respData options:0 error:&jsonErr];
    if (jsonErr || ![obj isKindOfClass:[NSDictionary class]]) {
        if (outError) *outError = @"invalid JSON refresh response";
        return nil;
    }
    NSDictionary *dict = (NSDictionary *)obj;
    id tok = dict[@"access_token"];
    if (![tok isKindOfClass:[NSString class]] || [(NSString *)tok length] == 0) {
        if (outError) *outError = @"refresh response missing access_token";
        return nil;
    }
    return dict;
}

static int64_t ot_expiry_from_dict(NSDictionary *dict) {
    id val = dict[@"expires_in"];
    if ([val isKindOfClass:[NSNumber class]]) {
        return (int64_t)time(NULL) + (int64_t)[(NSNumber *)val doubleValue];
    }
    if ([val isKindOfClass:[NSString class]]) {
        return (int64_t)time(NULL) + (int64_t)[(NSString *)val doubleValue];
    }
    return 0;
}

int64_t ot_now_unix_secs(void) {
    return (int64_t)time(NULL);
}

int64_t ot_now_unix_ms(void) {
    struct timespec ts;
    clock_gettime(CLOCK_REALTIME, &ts);
    return (int64_t)ts.tv_sec * 1000 + (int64_t)(ts.tv_nsec / 1000000);
}

#define OT_HTTP_SLOTS 24

static NSObject *ot_http_lock(void) {
    static NSObject *lockObj = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        lockObj = [[NSObject alloc] init];
    });
    return lockObj;
}

static int32_t g_http_state[OT_HTTP_SLOTS] = {-2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2};
static int32_t g_http_status[OT_HTTP_SLOTS] = {0};
static NSData *g_http_data[OT_HTTP_SLOTS] = {nil};
static NSString *g_http_location[OT_HTTP_SLOTS] = {nil};
static uint64_t g_http_gen[OT_HTTP_SLOTS] = {0};

int32_t ot_http_async_start(
    int32_t slot,
    const char *method,
    const char *url_str,
    const char *bearer_token,
    const char *extra_hdr_name,
    const char *extra_hdr_val,
    const uint8_t *body,
    uint64_t body_len
) {
    @autoreleasepool {
        if (slot < 0 || slot >= OT_HTTP_SLOTS || !method || !url_str) return -1;
        NSURL *url = [NSURL URLWithString:[NSString stringWithUTF8String:url_str]];
        if (!url) return -1;
        NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
        req.HTTPMethod = [NSString stringWithUTF8String:method];
        req.timeoutInterval = 20.0;
        [req setValue:@"application/json" forHTTPHeaderField:@"Accept"];
        if (bearer_token && bearer_token[0] != '\0') {
            NSString *hdr = [NSString stringWithFormat:@"Bearer %s", bearer_token];
            [req setValue:hdr forHTTPHeaderField:@"Authorization"];
        }
        if (extra_hdr_name && strcmp(extra_hdr_name, "x-ms-teams-write") == 0) {
            [req setValue:@"10" forHTTPHeaderField:@"x-ms-request-priority"];
            [req setValue:[[NSUUID UUID] UUIDString] forHTTPHeaderField:@"x-ms-client-request-id"];
        } else if (extra_hdr_name && strcmp(extra_hdr_name, "x-ms-teams-migration") == 0) {
            [req setValue:@"True" forHTTPHeaderField:@"X-MS-Migration"];
            [req setValue:@"False" forHTTPHeaderField:@"X-Ms-Test-User"];
            if (extra_hdr_val && extra_hdr_val[0] != '\0') {
                [req setValue:[NSString stringWithUTF8String:extra_hdr_val] forHTTPHeaderField:@"ms-cv"];
            }
        } else if (extra_hdr_name && strcmp(extra_hdr_name, "x-ms-teams-ams-create") == 0) {
            [req setValue:@"True" forHTTPHeaderField:@"X-MS-Migration"];
            [req setValue:@"False" forHTTPHeaderField:@"X-Ms-Test-User"];
            [req setValue:@"Inline" forHTTPHeaderField:@"x-ams-post-sharing-mode"];
        } else if (extra_hdr_name && strcmp(extra_hdr_name, "x-ms-teams-ams-upload") == 0) {
            [req setValue:@"True" forHTTPHeaderField:@"X-MS-Migration"];
            [req setValue:@"False" forHTTPHeaderField:@"X-Ms-Test-User"];
        } else if (extra_hdr_name && strcmp(extra_hdr_name, "x-ms-teams-translate") == 0) {
            [req setValue:@"true" forHTTPHeaderField:@"x-ms-use-acs-translation"];
            [req setValue:@"xx" forHTTPHeaderField:@"x-ms-knownLanguages"];
            if (extra_hdr_val && extra_hdr_val[0] != '\0') {
                [req setValue:[NSString stringWithUTF8String:extra_hdr_val] forHTTPHeaderField:@"x-ms-request-id"];
            }
        } else if (extra_hdr_name && strcmp(extra_hdr_name, "x-ms-teams-urlp") == 0) {
            NSString *rid = (extra_hdr_val && extra_hdr_val[0] != '\0')
                ? [NSString stringWithUTF8String:extra_hdr_val]
                : [[[NSUUID UUID] UUIDString] lowercaseString];
            [req setValue:@"True" forHTTPHeaderField:@"X-MS-Migration"];
            [req setValue:@"False" forHTTPHeaderField:@"X-Ms-Test-User"];
            [req setValue:@"desktop" forHTTPHeaderField:@"x-ms-client-type"];
            [req setValue:rid forHTTPHeaderField:@"RequestId"];
            [req setValue:rid forHTTPHeaderField:@"CorrelationId"];
            [req setValue:rid forHTTPHeaderField:@"TransactionId"];
        } else if (extra_hdr_name && strcmp(extra_hdr_name, "x-ms-teams-giphy") == 0) {
            NSString *sid = (extra_hdr_val && extra_hdr_val[0] != '\0')
                ? [NSString stringWithUTF8String:extra_hdr_val]
                : [[[NSUUID UUID] UUIDString] lowercaseString];
            [req setValue:@"web" forHTTPHeaderField:@"x-ms-client-type"];
            [req setValue:@"1415/26040501319" forHTTPHeaderField:@"x-ms-client-version"];
            [req setValue:sid forHTTPHeaderField:@"x-ms-session-id"];
            [req setValue:@"True" forHTTPHeaderField:@"X-MS-Migration"];
            [req setValue:@"False" forHTTPHeaderField:@"X-Ms-Test-User"];
        } else if (extra_hdr_name && strcmp(extra_hdr_name, "x-ms-teams-file-upload") == 0) {
            [req setValue:@"ShareUploadFile" forHTTPHeaderField:@"Scenario"];
            [req setValue:@"AUO" forHTTPHeaderField:@"ScenarioType"];
            [req setValue:@"manualRedirect,pacToken=N" forHTTPHeaderField:@"Prefer"];
        } else if (extra_hdr_name && strcmp(extra_hdr_name, "x-ms-teams-file-invite") == 0) {
            [req setValue:@"TeamsFiles" forHTTPHeaderField:@"Scenario"];
            [req setValue:@"ReturnSpecificErrorCode,getDefaultLink" forHTTPHeaderField:@"Prefer"];
        } else if (extra_hdr_name && strcmp(extra_hdr_name, "x-ms-graph-file-upload") != 0 && extra_hdr_name[0] != '\0' && extra_hdr_val && extra_hdr_val[0] != '\0') {
            NSString *k = [NSString stringWithUTF8String:extra_hdr_name];
            NSString *v = [NSString stringWithUTF8String:extra_hdr_val];
            [req setValue:v forHTTPHeaderField:k];
        }
        if (body && body_len > 0) {
            req.HTTPBody = [NSData dataWithBytes:body length:(NSUInteger)body_len];
            NSString *ct = (extra_hdr_name && (strcmp(extra_hdr_name, "x-ms-teams-ams-upload") == 0 || strcmp(extra_hdr_name, "x-ms-teams-file-upload") == 0 || strcmp(extra_hdr_name, "x-ms-graph-file-upload") == 0))
                ? @"application/octet-stream"
                : @"application/json";
            [req setValue:ct forHTTPHeaderField:@"Content-Type"];
        }
        uint64_t myGen = 0;
        @synchronized (ot_http_lock()) {
            g_http_gen[slot] += 1;
            myGen = g_http_gen[slot];
            g_http_state[slot] = 0;
            g_http_status[slot] = 0;
            g_http_data[slot] = nil;
            g_http_location[slot] = nil;
        }
        NSURLSessionDataTask *task = [[NSURLSession sharedSession]
            dataTaskWithRequest:req
            completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
                int32_t statusCode = 0;
                NSString *loc = nil;
                if ([response isKindOfClass:[NSHTTPURLResponse class]]) {
                    NSHTTPURLResponse *httpResp = (NSHTTPURLResponse *)response;
                    statusCode = (int32_t)httpResp.statusCode;
                    loc = [httpResp valueForHTTPHeaderField:@"Location"];
                }
                @synchronized (ot_http_lock()) {
                    if (g_http_gen[slot] != myGen) return;
                    g_http_status[slot] = statusCode;
                    g_http_data[slot] = data ? data : [NSData data];
                    g_http_location[slot] = loc ? loc : @"";
                    g_http_state[slot] = error ? -1 : 1;
                }
            }];
        [task resume];
        return 0;
    }
}

int32_t ot_http_async_state(int32_t slot) {
    if (slot < 0 || slot >= OT_HTTP_SLOTS) return -2;
    @synchronized (ot_http_lock()) {
        return g_http_state[slot];
    }
}

int32_t ot_http_async_http_status(int32_t slot) {
    if (slot < 0 || slot >= OT_HTTP_SLOTS) return 0;
    @synchronized (ot_http_lock()) {
        return g_http_status[slot];
    }
}

uint64_t ot_http_async_len(int32_t slot) {
    if (slot < 0 || slot >= OT_HTTP_SLOTS) return 0;
    @synchronized (ot_http_lock()) {
        if (!g_http_data[slot]) return 0;
        return (uint64_t)g_http_data[slot].length;
    }
}

int64_t ot_http_async_location(int32_t slot, uint8_t *out_buf, uint64_t out_cap) {
    @autoreleasepool {
        if (slot < 0 || slot >= OT_HTTP_SLOTS) return -1;
        NSString *loc = nil;
        @synchronized (ot_http_lock()) {
            loc = g_http_location[slot];
        }
        if (!loc || loc.length == 0) return 0;
        NSData *data = [loc dataUsingEncoding:NSUTF8StringEncoding];
        if (!data || data.length == 0 || !out_buf || out_cap == 0) return 0;
        uint64_t n = (uint64_t)data.length;
        if (n > out_cap) n = out_cap;
        if (n > 0) memcpy(out_buf, data.bytes, (size_t)n);
        return (int64_t)n;
    }
}

int64_t ot_http_async_take(int32_t slot, uint8_t *out_buf, uint64_t out_cap) {
    @autoreleasepool {
        if (slot < 0 || slot >= OT_HTTP_SLOTS) return -1;
        NSData *data = nil;
        int32_t st = -2;
        @synchronized (ot_http_lock()) {
            st = g_http_state[slot];
            data = g_http_data[slot];
            g_http_data[slot] = nil;
            g_http_location[slot] = nil;
            g_http_state[slot] = -2;
        }
        if (st != 1) return -1;
        if (!data || data.length == 0 || !out_buf || out_cap == 0) return 0;
        uint64_t n = (uint64_t)data.length;
        if (n > out_cap) n = out_cap;
        if (n > 0) memcpy(out_buf, data.bytes, (size_t)n);
        return (int64_t)n;
    }
}

void ot_sleep_ms(uint32_t ms) {
    usleep(ms * 1000);
}

int32_t ot_keychain_set(const char *service, const char *account, const uint8_t *val, uint64_t val_len) {
    @autoreleasepool {
        if (!service || !account || (!val && val_len > 0)) return -1;
        NSString *svc = [NSString stringWithUTF8String:service];
        NSString *acct = [NSString stringWithUTF8String:account];
        NSData *data = [NSData dataWithBytes:val length:(NSUInteger)val_len];
        NSDictionary *query = @{
            (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
            (__bridge id)kSecAttrService: svc,
            (__bridge id)kSecAttrAccount: acct,
        };
        NSDictionary *attrs = @{
            (__bridge id)kSecValueData: data,
        };
        OSStatus st = SecItemUpdate((__bridge CFDictionaryRef)query, (__bridge CFDictionaryRef)attrs);
        if (st == errSecItemNotFound) {
            NSMutableDictionary *add = [query mutableCopy];
            add[(__bridge id)kSecValueData] = data;
            add[(__bridge id)kSecAttrAccessible] = (__bridge id)kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly;
            st = SecItemAdd((__bridge CFDictionaryRef)add, NULL);
        }
        return (st == errSecSuccess) ? 0 : (int32_t)st;
    }
}

int64_t ot_keychain_get(const char *service, const char *account, uint8_t *out_buf, uint64_t out_cap) {
    @autoreleasepool {
        if (!service || !account || !out_buf || out_cap == 0) return -1;
        NSString *svc = [NSString stringWithUTF8String:service];
        NSString *acct = [NSString stringWithUTF8String:account];
        NSDictionary *query = @{
            (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
            (__bridge id)kSecAttrService: svc,
            (__bridge id)kSecAttrAccount: acct,
            (__bridge id)kSecReturnData: @YES,
            (__bridge id)kSecMatchLimit: (__bridge id)kSecMatchLimitOne,
        };
        CFTypeRef result = NULL;
        OSStatus st = SecItemCopyMatching((__bridge CFDictionaryRef)query, &result);
        if (st != errSecSuccess || !result) return -1;
        NSData *data = (__bridge_transfer NSData *)result;
        return ot_copy_data(data, out_buf, out_cap);
    }
}

int32_t ot_keychain_delete(const char *service, const char *account) {
    @autoreleasepool {
        if (!service || !account) return -1;
        NSString *svc = [NSString stringWithUTF8String:service];
        NSString *acct = [NSString stringWithUTF8String:account];
        NSDictionary *query = @{
            (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
            (__bridge id)kSecAttrService: svc,
            (__bridge id)kSecAttrAccount: acct,
        };
        OSStatus st = SecItemDelete((__bridge CFDictionaryRef)query);
        return (st == errSecSuccess || st == errSecItemNotFound) ? 0 : (int32_t)st;
    }
}

int64_t ot_https_request(
    const char *method,
    const char *url_str,
    const char *bearer_token,
    const uint8_t *body,
    uint64_t body_len,
    uint8_t *out_buf,
    uint64_t out_cap,
    int32_t *out_status
) {
    @autoreleasepool {
        if (!method || !url_str || !out_buf || !out_status) return -1;
        *out_status = 0;
        NSURL *url = [NSURL URLWithString:[NSString stringWithUTF8String:url_str]];
        if (!url) return -2;
        NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
        req.HTTPMethod = [NSString stringWithUTF8String:method];
        req.timeoutInterval = 15.0;
        [req setValue:@"application/json" forHTTPHeaderField:@"Accept"];
        if (bearer_token && bearer_token[0] != '\0') {
            NSString *hdr = [NSString stringWithFormat:@"Bearer %s", bearer_token];
            [req setValue:hdr forHTTPHeaderField:@"Authorization"];
        }
        if (body && body_len > 0) {
            req.HTTPBody = [NSData dataWithBytes:body length:(NSUInteger)body_len];
            [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
        }
        dispatch_semaphore_t sem = dispatch_semaphore_create(0);
        __block NSData *respData = nil;
        __block NSInteger statusCode = 0;
        __block NSError *respErr = nil;
        NSURLSessionDataTask *task = [[NSURLSession sharedSession]
            dataTaskWithRequest:req
            completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
                respData = data;
                respErr = error;
                if ([response isKindOfClass:[NSHTTPURLResponse class]]) {
                    statusCode = ((NSHTTPURLResponse *)response).statusCode;
                }
                dispatch_semaphore_signal(sem);
            }];
        [task resume];
        dispatch_semaphore_wait(sem, DISPATCH_TIME_FOREVER);
        *out_status = (int32_t)statusCode;
        if (respErr || !respData) return -3;
        return ot_copy_data(respData, out_buf, out_cap);
    }
}

void ot_renew_cancel(void) {
    @synchronized (ot_renew_lock()) {
        ++g_renew_generation;
        g_renew_state = 0;
        g_renew_payload = nil;
        g_renew_error = @"";
    }
}

int32_t ot_renew_start(
    const char *token_base_url,
    const char *tenant_id,
    const char *client_id,
    const char *refresh_token,
    int32_t include_messaging
) {
    @autoreleasepool {
        if (!token_base_url || !tenant_id || !client_id || !refresh_token) return -1;
        NSString *baseStr = [NSString stringWithUTF8String:token_base_url];
        NSString *tenantStr = [NSString stringWithUTF8String:tenant_id];
        NSString *clientStr = [NSString stringWithUTF8String:client_id];
        NSString *refreshStr = [NSString stringWithUTF8String:refresh_token];
        if (baseStr.length == 0 || tenantStr.length == 0 || clientStr.length == 0 || refreshStr.length == 0) {
            return -1;
        }
        while ([baseStr hasSuffix:@"/"]) {
            baseStr = [baseStr substringToIndex:baseStr.length - 1];
        }
        NSString *tokenURL = [NSString stringWithFormat:@"%@/%@/oauth2/v2.0/token", baseStr, tenantStr];

        uint64_t generation;
        @synchronized (ot_renew_lock()) {
            if (g_renew_state == 1) return 1;
            generation = ++g_renew_generation;
            g_renew_state = 1;
            g_renew_payload = nil;
            g_renew_error = @"";
        }

        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            @autoreleasepool {
                NSString *currentRefresh = refreshStr;
                int32_t status = 0;
                NSString *err = @"";

                NSDictionary *csa = ot_exchange_scope_sync(
                    tokenURL, clientStr, currentRefresh,
                    @"https://chatsvcagg.teams.microsoft.com/.default",
                    &status, &err
                );
                if (!csa) {
                    @synchronized (ot_renew_lock()) {
                        if (generation != g_renew_generation) return;
                        g_renew_error = err ? err : @"CSA refresh failed";
                        g_renew_payload = nil;
                        g_renew_state = -1;
                    }
                    return;
                }
                NSString *csaToken = csa[@"access_token"];
                int64_t csaExpiry = ot_expiry_from_dict(csa);
                if ([csa[@"refresh_token"] isKindOfClass:[NSString class]] && [(NSString *)csa[@"refresh_token"] length] > 0) {
                    currentRefresh = csa[@"refresh_token"];
                }

                NSString *messagingToken = @"";
                if (include_messaging != 0) {
                    NSDictionary *msg = ot_exchange_scope_sync(
                        tokenURL, clientStr, currentRefresh,
                        @"https://ic3.teams.office.com/.default",
                        NULL, NULL
                    );
                    if (msg) {
                        messagingToken = msg[@"access_token"];
                        if ([msg[@"refresh_token"] isKindOfClass:[NSString class]] && [(NSString *)msg[@"refresh_token"] length] > 0) {
                            currentRefresh = msg[@"refresh_token"];
                        }
                    }
                }

                NSString *searchToken = @"";
                int64_t searchExpiry = 0;
                NSDictionary *search = ot_exchange_scope_sync(
                    tokenURL, clientStr, currentRefresh,
                    @"https://outlook.office.com/.default",
                    NULL, NULL
                );
                if (search) {
                    searchToken = search[@"access_token"];
                    searchExpiry = ot_expiry_from_dict(search);
                    if ([search[@"refresh_token"] isKindOfClass:[NSString class]] && [(NSString *)search[@"refresh_token"] length] > 0) {
                        currentRefresh = search[@"refresh_token"];
                    }
                }

                NSString *directoryToken = @"";
                int64_t directoryExpiry = 0;
                NSDictionary *directory = ot_exchange_scope_sync(
                    tokenURL, clientStr, currentRefresh,
                    @"https://api.spaces.skype.com/.default",
                    NULL, NULL
                );
                if (directory) {
                    directoryToken = directory[@"access_token"];
                    directoryExpiry = ot_expiry_from_dict(directory);
                    if ([directory[@"refresh_token"] isKindOfClass:[NSString class]] && [(NSString *)directory[@"refresh_token"] length] > 0) {
                        currentRefresh = directory[@"refresh_token"];
                    }
                }

                NSString *graphToken = @"";
                int64_t graphExpiry = 0;
                NSDictionary *graph = ot_exchange_scope_sync(
                    tokenURL, clientStr, currentRefresh,
                    @"https://graph.microsoft.com/.default",
                    NULL, NULL
                );
                if (graph) {
                    graphToken = graph[@"access_token"];
                    graphExpiry = ot_expiry_from_dict(graph);
                    if ([graph[@"refresh_token"] isKindOfClass:[NSString class]] && [(NSString *)graph[@"refresh_token"] length] > 0) {
                        currentRefresh = graph[@"refresh_token"];
                    }
                }

                NSString *presenceToken = @"";
                int64_t presenceExpiry = 0;
                NSDictionary *presence = ot_exchange_scope_sync(
                    tokenURL, clientStr, currentRefresh,
                    @"https://presence.teams.microsoft.com/.default",
                    NULL, NULL
                );
                if (presence) {
                    presenceToken = presence[@"access_token"];
                    presenceExpiry = ot_expiry_from_dict(presence);
                    if ([presence[@"refresh_token"] isKindOfClass:[NSString class]] && [(NSString *)presence[@"refresh_token"] length] > 0) {
                        currentRefresh = presence[@"refresh_token"];
                    }
                }

                NSDictionary *outDict = @{
                    @"csaToken": csaToken ? csaToken : @"",
                    @"csaExpiry": @(csaExpiry),
                    @"messagingToken": messagingToken ? messagingToken : @"",
                    @"searchToken": searchToken ? searchToken : @"",
                    @"searchExpiry": @(searchExpiry),
                    @"directoryToken": directoryToken ? directoryToken : @"",
                    @"directoryExpiry": @(directoryExpiry),
                    @"graphToken": graphToken ? graphToken : @"",
                    @"graphExpiry": @(graphExpiry),
                    @"graphScope": [graph[@"scope"] isKindOfClass:NSString.class] ? graph[@"scope"] : @"",
                    @"presenceToken": presenceToken ? presenceToken : @"",
                    @"presenceExpiry": @(presenceExpiry),
                    @"refreshToken": currentRefresh ? currentRefresh : @"",
                };
                NSError *serErr = nil;
                NSData *jsonData = [NSJSONSerialization dataWithJSONObject:outDict options:0 error:&serErr];
                @synchronized (ot_renew_lock()) {
                    if (generation != g_renew_generation) return;
                    if (serErr || !jsonData) {
                        g_renew_error = @"failed to serialize renew payload";
                        g_renew_payload = nil;
                        g_renew_state = -1;
                    } else {
                        g_renew_payload = jsonData;
                        g_renew_error = @"";
                        g_renew_state = 2;
                    }
                }
            }
        });
        return 0;
    }
}

int64_t ot_renew_poll(uint8_t *out_buf, uint64_t out_cap) {
    @autoreleasepool {
        @synchronized (ot_renew_lock()) {
            if (g_renew_state == 1) return 0;
            if (g_renew_state == 2) {
                int64_t copied = ot_copy_data(g_renew_payload, out_buf, out_cap);
                g_renew_payload = nil;
                g_renew_state = 0;
                return copied;
            }
            if (g_renew_state == -1) {
                g_renew_state = 0;
                return -1;
            }
            return -2;
        }
    }
}

int64_t ot_renew_last_error(uint8_t *out_buf, uint64_t out_cap) {
    @autoreleasepool {
        NSString *err = nil;
        @synchronized (ot_renew_lock()) {
            err = g_renew_error ? g_renew_error : @"";
        }
        NSData *data = [err dataUsingEncoding:NSUTF8StringEncoding];
        return ot_copy_data(data, out_buf, out_cap);
    }
}

static BOOL ot_is_login_url(WKWebView *web) {
    NSString *urlStr = web.URL.absoluteString;
    if (!urlStr) return NO;
    return [urlStr containsString:@"login.microsoftonline.com"] ||
           [urlStr containsString:@"login.microsoft.com"] ||
           [urlStr containsString:@"login.live.com"];
}

static NSString *g_e2e_teams_url = nil;
static NSString *g_e2e_allowed_origin = nil;
static BOOL g_e2e_non_persistent = NO;

static NSString *ot_effective_teams_url(void) {
    if (g_e2e_teams_url && g_e2e_teams_url.length > 0) {
        return g_e2e_teams_url;
    }
    return OT_TEAMS_URL;
}

static NSString *ot_effective_session_script(void) {
    if (g_e2e_allowed_origin && g_e2e_allowed_origin.length > 0) {
        NSString *replacement = [NSString stringWithFormat:@"'%@'", g_e2e_allowed_origin];
        return [OT_SESSION_SCRIPT stringByReplacingOccurrencesOfString:@"'https://teams.cloud.microsoft'" withString:replacement];
    }
    return OT_SESSION_SCRIPT;
}

void ot_webview_set_e2e_config(const char *teams_url, const char *allowed_origin, int32_t non_persistent) {
    @autoreleasepool {
        if (teams_url && teams_url[0] != '\0') {
            g_e2e_teams_url = [NSString stringWithUTF8String:teams_url];
        } else {
            g_e2e_teams_url = nil;
        }
        if (allowed_origin && allowed_origin[0] != '\0') {
            g_e2e_allowed_origin = [NSString stringWithUTF8String:allowed_origin];
        } else {
            g_e2e_allowed_origin = nil;
        }
        g_e2e_non_persistent = (non_persistent != 0) ? YES : NO;
    }
}

void ot_pump_runloop_ms(uint32_t ms) {
    @autoreleasepool {
        if (!NSApp) {
            [NSApplication sharedApplication];
            [NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited];
        }
        NSDate *until = [NSDate dateWithTimeIntervalSinceNow:(double)ms / 1000.0];
        [[NSRunLoop currentRunLoop] runUntilDate:until];
    }
}

static WKWebView *ot_make_teams_webview(NSRect frame) {
    if (!NSApp) {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited];
    }
    WKWebViewConfiguration *config = [[WKWebViewConfiguration alloc] init];
    config.websiteDataStore = g_e2e_non_persistent ? [WKWebsiteDataStore nonPersistentDataStore] : [WKWebsiteDataStore defaultDataStore];
    WKWebView *web = [[WKWebView alloc] initWithFrame:frame configuration:config];
    web.customUserAgent = OT_SAFARI_UA;
    NSURL *url = [NSURL URLWithString:ot_effective_teams_url()];
    if (url) {
        [web loadRequest:[NSURLRequest requestWithURL:url]];
    }
    return web;
}

static WKWebView *g_silent_web = nil;
static int64_t g_silent_started = 0;
static int64_t g_silent_last_poll_ms = 0;
static BOOL g_silent_awaiting = NO;
static NSString *g_silent_pending = nil;

static int64_t ot_now_ms(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (int64_t)ts.tv_sec * 1000 + (int64_t)(ts.tv_nsec / 1000000);
}

void ot_silent_web_stop(void) {
    dispatch_block_t block = ^{
        if (g_silent_web) {
            [g_silent_web stopLoading];
            g_silent_web = nil;
        }
        g_silent_started = 0;
        g_silent_last_poll_ms = 0;
        g_silent_awaiting = NO;
        g_silent_pending = nil;
    };
    if ([NSThread isMainThread]) {
        block();
    } else {
        dispatch_sync(dispatch_get_main_queue(), block);
    }
}

int32_t ot_silent_web_start(void) {
    __block int32_t rc = 0;
    dispatch_block_t block = ^{
        if (g_silent_web) {
            rc = 0;
            return;
        }
        g_silent_web = ot_make_teams_webview(NSMakeRect(-1600.0, -1600.0, 800.0, 600.0));
        g_silent_started = ot_now_ms();
        g_silent_last_poll_ms = 0;
        g_silent_awaiting = NO;
        g_silent_pending = nil;
    };
    if ([NSThread isMainThread]) {
        block();
    } else {
        dispatch_sync(dispatch_get_main_queue(), block);
    }
    return rc;
}

int64_t ot_silent_web_poll(uint8_t *out_buf, uint64_t out_cap) {
    __block int64_t rc = 0;
    dispatch_block_t block = ^{
        if (!g_silent_web) {
            rc = -1;
            return;
        }
        if (g_silent_pending && g_silent_pending.length > 0) {
            NSData *data = [g_silent_pending dataUsingEncoding:NSUTF8StringEncoding];
            g_silent_pending = nil;
            g_silent_awaiting = NO;
            rc = ot_copy_data(data, out_buf, out_cap);
            [g_silent_web stopLoading];
            g_silent_web = nil;
            g_silent_started = 0;
            return;
        }
        int64_t nowMs = ot_now_ms();
        if (nowMs - g_silent_started >= 15000 || ot_is_login_url(g_silent_web)) {
            [g_silent_web stopLoading];
            g_silent_web = nil;
            g_silent_started = 0;
            g_silent_awaiting = NO;
            g_silent_pending = nil;
            rc = -1;
            return;
        }
        if (g_silent_awaiting) {
            rc = 0;
            return;
        }
        if (g_silent_last_poll_ms != 0 && nowMs - g_silent_last_poll_ms < 2000) {
            rc = 0;
            return;
        }
        g_silent_last_poll_ms = nowMs;
        g_silent_awaiting = YES;
        WKWebView *source = g_silent_web;
        [source evaluateJavaScript:ot_effective_session_script() completionHandler:^(id result, NSError *error) {
            if (source != g_silent_web) return;
            (void)error;
            if ([result isKindOfClass:[NSString class]] && [(NSString *)result length] > 0) {
                g_silent_pending = (NSString *)result;
            }
            g_silent_awaiting = NO;
        }];
        rc = 0;
    };
    if ([NSThread isMainThread]) {
        block();
    } else {
        dispatch_sync(dispatch_get_main_queue(), block);
    }
    return rc;
}

@interface OTSignInWindowDelegate : NSObject <NSWindowDelegate>
@property (nonatomic, assign) BOOL userClosed;
@end

@implementation OTSignInWindowDelegate
- (void)windowWillClose:(NSNotification *)notification {
    (void)notification;
    self.userClosed = YES;
}
@end

static NSWindow *g_signin_win = nil;
static WKWebView *g_signin_web = nil;
static OTSignInWindowDelegate *g_signin_delegate = nil;
static int64_t g_signin_started = 0;
static int64_t g_signin_last_poll_ms = 0;
static BOOL g_signin_awaiting = NO;
static NSString *g_signin_pending = nil;

void ot_visible_signin_stop(void) {
    dispatch_block_t block = ^{
        if (g_signin_web) {
            [g_signin_web stopLoading];
            g_signin_web = nil;
        }
        if (g_signin_win) {
            g_signin_win.delegate = nil;
            [g_signin_win close];
            g_signin_win = nil;
        }
        g_signin_delegate = nil;
        g_signin_started = 0;
        g_signin_last_poll_ms = 0;
        g_signin_awaiting = NO;
        g_signin_pending = nil;
    };
    if ([NSThread isMainThread]) {
        block();
    } else {
        dispatch_sync(dispatch_get_main_queue(), block);
    }
}

int32_t ot_visible_signin_start(void) {
    __block int32_t rc = 0;
    dispatch_block_t block = ^{
        if (g_signin_win && g_signin_web) {
            [g_signin_win makeKeyAndOrderFront:nil];
            rc = 0;
            return;
        }
        NSRect frame = g_e2e_non_persistent ? NSMakeRect(-2000.0, -2000.0, 920.0, 700.0) : NSMakeRect(0.0, 0.0, 920.0, 700.0);
        NSWindowStyleMask style = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable;
        NSWindow *win = [[NSWindow alloc] initWithContentRect:frame styleMask:style backing:NSBackingStoreBuffered defer:NO];
        win.title = @"Sign in to Microsoft Teams";
        win.releasedWhenClosed = NO;
        OTSignInWindowDelegate *del = [[OTSignInWindowDelegate alloc] init];
        del.userClosed = NO;
        win.delegate = del;
        WKWebView *web = ot_make_teams_webview(win.contentView.bounds);
        web.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        [win.contentView addSubview:web];
        if (g_e2e_non_persistent) {
            [win orderBack:nil];
        } else {
            [win center];
            [win makeKeyAndOrderFront:nil];
            [NSApp activateIgnoringOtherApps:YES];
        }

        g_signin_win = win;
        g_signin_web = web;
        g_signin_delegate = del;
        g_signin_started = ot_now_ms();
        g_signin_last_poll_ms = 0;
        g_signin_awaiting = NO;
        g_signin_pending = nil;
    };
    if ([NSThread isMainThread]) {
        block();
    } else {
        dispatch_sync(dispatch_get_main_queue(), block);
    }
    return rc;
}

int64_t ot_visible_signin_poll(uint8_t *out_buf, uint64_t out_cap) {
    __block int64_t rc = 0;
    dispatch_block_t block = ^{
        if (!g_signin_win || !g_signin_web) {
            rc = -1;
            return;
        }
        if (g_signin_pending && g_signin_pending.length > 0) {
            NSData *data = [g_signin_pending dataUsingEncoding:NSUTF8StringEncoding];
            rc = ot_copy_data(data, out_buf, out_cap);
            [g_signin_web stopLoading];
            g_signin_web = nil;
            g_signin_win.delegate = nil;
            [g_signin_win close];
            g_signin_win = nil;
            g_signin_delegate = nil;
            g_signin_started = 0;
            g_signin_awaiting = NO;
            g_signin_pending = nil;
            return;
        }
        int64_t nowMs = ot_now_ms();
        if (g_signin_delegate.userClosed || nowMs - g_signin_started >= 300000) {
            [g_signin_web stopLoading];
            g_signin_web = nil;
            g_signin_win.delegate = nil;
            [g_signin_win close];
            g_signin_win = nil;
            g_signin_delegate = nil;
            g_signin_started = 0;
            g_signin_awaiting = NO;
            g_signin_pending = nil;
            rc = -1;
            return;
        }
        if (g_signin_awaiting) {
            rc = 0;
            return;
        }
        if (g_signin_last_poll_ms != 0 && nowMs - g_signin_last_poll_ms < 1500) {
            rc = 0;
            return;
        }
        g_signin_last_poll_ms = nowMs;
        g_signin_awaiting = YES;
        WKWebView *source = g_signin_web;
        [source evaluateJavaScript:ot_effective_session_script() completionHandler:^(id result, NSError *error) {
            if (source != g_signin_web) return;
            (void)error;
            if ([result isKindOfClass:[NSString class]] && [(NSString *)result length] > 0) {
                g_signin_pending = (NSString *)result;
            }
            g_signin_awaiting = NO;
        }];
        rc = 0;
    };
    if ([NSThread isMainThread]) {
        block();
    } else {
        dispatch_sync(dispatch_get_main_queue(), block);
    }
    return rc;
}

void ot_visible_signin_close_for_e2e(void) {
    dispatch_block_t block = ^{
        if (g_signin_win) {
            [g_signin_win close];
        }
    };
    if ([NSThread isMainThread]) {
        block();
    } else {
        dispatch_sync(dispatch_get_main_queue(), block);
    }
}

int64_t ot_uuid_v4(uint8_t *out_buf, uint64_t out_cap) {
    @autoreleasepool {
        NSString *u = [[[NSUUID UUID] UUIDString] lowercaseString];
        NSData *data = [u dataUsingEncoding:NSUTF8StringEncoding];
        return ot_copy_data(data, out_buf, out_cap);
    }
}

void ot_dock_badge_set(const char *label) {
    @autoreleasepool {
        NSString *lbl = (label && label[0] != '\0') ? [NSString stringWithUTF8String:label] : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (NSApp) {
                NSApp.dockTile.badgeLabel = lbl;
            }
        });
    }
}

static NSObject *ot_ws_lock(void) {
    static NSObject *lockObj = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        lockObj = [[NSObject alloc] init];
    });
    return lockObj;
}

static NSURLSession *g_ws_session = nil;
static NSURLSessionWebSocketTask *g_ws_task = nil;
static id g_ws_delegate = nil;
static int32_t g_ws_state = -2;
static uint64_t g_ws_gen = 0;
static NSMutableArray<NSString *> *g_ws_queue = nil;

@interface OTWebSocketDelegate : NSObject <NSURLSessionWebSocketDelegate>
@property (nonatomic, assign) uint64_t gen;
@end

@implementation OTWebSocketDelegate
- (void)URLSession:(NSURLSession *)session webSocketTask:(NSURLSessionWebSocketTask *)webSocketTask didOpenWithProtocol:(NSString *)protocol {
    (void)session;
    (void)webSocketTask;
    (void)protocol;
    @synchronized (ot_ws_lock()) {
        if (g_ws_gen == self.gen && g_ws_state == 0) {
            g_ws_state = 1;
        }
    }
}

- (void)URLSession:(NSURLSession *)session webSocketTask:(NSURLSessionWebSocketTask *)webSocketTask didCloseWithCode:(NSURLSessionWebSocketCloseCode)closeCode reason:(NSData *)reason {
    (void)session;
    (void)webSocketTask;
    (void)closeCode;
    (void)reason;
    @synchronized (ot_ws_lock()) {
        if (g_ws_gen == self.gen) {
            g_ws_state = -1;
        }
    }
}

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    (void)session;
    (void)task;
    (void)error;
    @synchronized (ot_ws_lock()) {
        if (g_ws_gen == self.gen) {
            g_ws_state = -1;
        }
    }
}
@end

static void ot_ws_receive_next(NSURLSessionWebSocketTask *task, uint64_t gen) {
    [task receiveMessageWithCompletionHandler:^(NSURLSessionWebSocketMessage *message, NSError *error) {
        if (error) {
            @synchronized (ot_ws_lock()) {
                if (g_ws_gen == gen) {
                    g_ws_state = -1;
                }
            }
            return;
        }
        BOOL keepGoing = NO;
        @synchronized (ot_ws_lock()) {
            if (g_ws_gen == gen) {
                keepGoing = YES;
                if (message && message.type == NSURLSessionWebSocketMessageTypeString && message.string) {
                    if (!g_ws_queue) {
                        g_ws_queue = [NSMutableArray array];
                    }
                    if (g_ws_queue.count < 512) {
                        [g_ws_queue addObject:message.string];
                    }
                }
            }
        }
        if (keepGoing) {
            ot_ws_receive_next(task, gen);
        }
    }];
}

void ot_ws_close(void) {
    NSURLSessionWebSocketTask *task = nil;
    NSURLSession *session = nil;
    @synchronized (ot_ws_lock()) {
        g_ws_gen += 1;
        task = g_ws_task;
        session = g_ws_session;
        g_ws_task = nil;
        g_ws_session = nil;
        g_ws_delegate = nil;
        g_ws_state = -2;
        if (g_ws_queue) {
            [g_ws_queue removeAllObjects];
        }
    }
    if (task) {
        [task cancelWithCloseCode:NSURLSessionWebSocketCloseCodeNormalClosure reason:nil];
    }
    if (session) {
        [session invalidateAndCancel];
    }
}

int32_t ot_ws_connect(const char *url_str) {
    @autoreleasepool {
        if (!url_str || url_str[0] == '\0') return -1;
        NSURL *url = [NSURL URLWithString:[NSString stringWithUTF8String:url_str]];
        if (!url) return -1;
        ot_ws_close();
        uint64_t myGen = 0;
        NSURLSessionWebSocketTask *task = nil;
        @synchronized (ot_ws_lock()) {
            g_ws_gen += 1;
            myGen = g_ws_gen;
            OTWebSocketDelegate *del = [[OTWebSocketDelegate alloc] init];
            del.gen = myGen;
            NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration ephemeralSessionConfiguration];
            NSURLSession *session = [NSURLSession sessionWithConfiguration:cfg delegate:del delegateQueue:nil];
            task = [session webSocketTaskWithURL:url];
            g_ws_delegate = del;
            g_ws_session = session;
            g_ws_task = task;
            g_ws_state = 0;
            g_ws_queue = [NSMutableArray array];
        }
        ot_ws_receive_next(task, myGen);
        [task resume];
        return 0;
    }
}

int32_t ot_ws_state(void) {
    @synchronized (ot_ws_lock()) {
        return g_ws_state;
    }
}

int32_t ot_ws_send(const char *text) {
    @autoreleasepool {
        if (!text) return -1;
        NSString *str = [NSString stringWithUTF8String:text];
        if (!str) return -1;
        NSURLSessionWebSocketTask *task = nil;
        @synchronized (ot_ws_lock()) {
            task = g_ws_task;
        }
        if (!task) return -1;
        NSURLSessionWebSocketMessage *msg = [[NSURLSessionWebSocketMessage alloc] initWithString:str];
        [task sendMessage:msg completionHandler:^(NSError *error) {
            (void)error;
        }];
        return 0;
    }
}

int64_t ot_ws_poll(uint8_t *out_buf, uint64_t out_cap) {
    @autoreleasepool {
        NSString *item = nil;
        int32_t st = -2;
        @synchronized (ot_ws_lock()) {
            if (g_ws_queue && g_ws_queue.count > 0) {
                item = g_ws_queue[0];
                [g_ws_queue removeObjectAtIndex:0];
            }
            st = g_ws_state;
        }
        if (item) {
            NSData *data = [item dataUsingEncoding:NSUTF8StringEncoding];
            return ot_copy_data(data, out_buf, out_cap);
        }
        if (st == -1) return -1;
        return 0;
    }
}

static BOOL ot_has_bundle_id(void) {
    NSString *bid = [[NSBundle mainBundle] bundleIdentifier];
    return bid != nil && bid.length > 0;
}

void ot_notify_request_auth(void) {
    @autoreleasepool {
        if (!ot_has_bundle_id()) return;
        @try {
            UNUserNotificationCenter *center = [UNUserNotificationCenter currentNotificationCenter];
            [center requestAuthorizationWithOptions:(UNAuthorizationOptionAlert | UNAuthorizationOptionSound)
                                  completionHandler:^(BOOL granted, NSError *error) {
                                      (void)granted;
                                      (void)error;
                                  }];
        } @catch (NSException *exception) {
            (void)exception;
        }
    }
}

void ot_notify_post(const char *title, const char *body, const char *thread_id, const char *identifier, int32_t sound) {
    @autoreleasepool {
        if (!ot_has_bundle_id() || !identifier || identifier[0] == '\0') return;
        @try {
            UNMutableNotificationContent *content = [[UNMutableNotificationContent alloc] init];
            content.title = title ? [NSString stringWithUTF8String:title] : @"OpenTeams";
            content.body = body ? [NSString stringWithUTF8String:body] : @"";
            if (thread_id && thread_id[0] != '\0') {
                content.threadIdentifier = [NSString stringWithUTF8String:thread_id];
            }
            content.sound = sound != 0 ? [UNNotificationSound defaultSound] : nil;
            NSString *ident = [NSString stringWithUTF8String:identifier];
            UNNotificationRequest *req = [UNNotificationRequest requestWithIdentifier:ident content:content trigger:nil];
            [[UNUserNotificationCenter currentNotificationCenter] addNotificationRequest:req withCompletionHandler:nil];
        } @catch (NSException *exception) {
            (void)exception;
        }
    }
}

int32_t ot_open_url(const char *url_str) {
    @autoreleasepool {
        if (!url_str || url_str[0] == '\0') return -1;
        NSString *raw = [NSString stringWithUTF8String:url_str];
        if (!raw) return -1;
        NSURL *url = [NSURL URLWithString:raw];
        if (!url || !url.scheme) return -1;
        NSString *scheme = url.scheme.lowercaseString;
        if (!([scheme isEqualToString:@"https"] || [scheme isEqualToString:@"http"] || [scheme isEqualToString:@"msteams"])) {
            return -1;
        }
        BOOL ok = [[NSWorkspace sharedWorkspace] openURL:url];
        return ok ? 0 : -1;
    }
}

int32_t ot_clipboard_copy(const char *text) {
    @autoreleasepool {
        if (!text) return -1;
        NSString *str = [NSString stringWithUTF8String:text];
        if (!str) return -1;
        NSPasteboard *pb = [NSPasteboard generalPasteboard];
        if (!pb) return -1;
        [pb clearContents];
        BOOL ok = [pb setString:str forType:NSPasteboardTypeString];
        return ok ? 0 : -1;
    }
}

int64_t ot_pick_file(uint8_t *out_buf, uint64_t out_cap) {
    if (!out_buf || out_cap == 0) return -1;
    __block int64_t result = 0;
    dispatch_block_t block = ^{
        @autoreleasepool {
            if (!NSApp) return;
            NSOpenPanel *panel = [NSOpenPanel openPanel];
            panel.canChooseFiles = YES;
            panel.canChooseDirectories = NO;
            panel.allowsMultipleSelection = NO;
            if ([panel runModal] == NSModalResponseOK && panel.URL && panel.URL.path) {
                NSData *data = [panel.URL.path dataUsingEncoding:NSUTF8StringEncoding];
                result = data ? ot_copy_data(data, out_buf, out_cap) : -1;
            }
        }
    };
    if ([NSThread isMainThread]) {
        block();
    } else {
        dispatch_sync(dispatch_get_main_queue(), block);
    }
    return result;
}
