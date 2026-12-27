#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>

static int64_t now = 10000000;
int64_t ot_now_unix_ms(void) { return now; }
int64_t ot_now_unix_secs(void) { return now/1000; }
void ot_sleep_ms(uint32_t ms) { now += ms; }
void ot_dock_badge_set(const char *s) {}
void ot_renew_cancel(void) {}
void ot_visible_signin_stop(void) {}
void ot_silent_web_stop(void) {}
int ot_keychain_delete(const char *svc, const char *account) { return -1; }

static int64_t put(uint8_t *out, uint64_t cap, const char *text) {
    size_t n = strlen(text);
    if (n > cap) abort();
    memcpy(out, text, n);
    return n;
}
int64_t ot_uuid_v4(uint8_t *out, uint64_t cap) {
    return put(out, cap, "12345678-1234-1234-1234-123456789abc");
}
int64_t ot_pick_file(uint8_t *out, uint64_t cap) {
    static int pick;
    return put(out, cap, getenv("AUDIT_DELIVERY") && *getenv("AUDIT_DELIVERY") && pick++ == 1 ? "sample.txt" : "sample.png");
}
int ot_ws_send(const char *s) { return 0; }
int64_t ot_ws_poll(uint8_t *out, uint64_t cap) {
    static int i;
    static const char *frames[] = {FRAMES};
    return i < sizeof(frames)/sizeof(*frames) ? put(out,cap,frames[i++]) : 0;
}

static int code[24];
static const char *payload[24];
int ot_http_async_start(int slot, const char *method, const char *url, const char *token,
        const char *key, const char *value, const uint8_t *body, uint64_t len) {
    if (slot < 0 || slot >= 24) abort();
    if (strstr(url,"/no-start/")) return -1;
    if (getenv("AUDIT_DELIVERY") && *getenv("AUDIT_DELIVERY") && (slot == 3 || slot == 13 || slot == 14) && !strcmp(method,"POST") && len) {
        FILE *f = fopen("mock-posts.jsonl","a");
        if (!f) abort();
        fprintf(f,"%d %.*s\n",slot,(int)len,body);
        fclose(f);
    }
    code[slot] = 200;
    payload[slot] = "{}";
    switch (slot) {
        case 0: payload[slot] = "{\"items\":[{\"id\":\"B\"},{\"id\":\"A\"}]}"; break;
        case 1: if (strstr(url,"invalid.test")) break; payload[slot] = "{\"messages\":[{\"id\":\"103\",\"content\":\"newer\",\"messageType\":\"Text\",\"from\":\"8:orgid:demo\"}]}"; break;
        case 13: payload[slot] = "{\"messages\":[]}"; break;
        case 2: case 16: code[slot] = 500; break;
        case 3: {
            static int attempt;
            if (strstr(url,"/fail")) code[slot] = 403;
            if (strstr(url,"/delay/") && !attempt++) code[slot] = 503;
            break;
        }
        case 6: payload[slot] = "{\"value\":[]}"; break;
        case 7:
            if (strstr(url, "lookup-failure.invalid")) { code[slot] = 503; break; }
            code[slot] = 201; payload[slot] = "{\"id\":\"19:ada\"}"; break;
        case 9: case 12: case 17: code[slot] = 204; payload[slot] = ""; break;
        case 14:
            if (strstr(url,"authz")) payload[slot] = "{\"regionGtms\":{\"ams\":\"https://eu.asm.skype.com\",\"amsV2\":\"https://eu.asm.skype.com\"}}";
            else if (!strcmp(method,"POST")) payload[slot] = "{\"id\":\"img1\"}";
            break;
        case 15: payload[slot] = "[{\"id\":\"101\",\"resultCode\":\"Success\",\"translatedContent\":\"translation of A\"}]"; break;
        case 18: payload[slot] = "{\"urlInfo\":{\"title\":\"First\",\"description\":\"from A\"}}"; break;
        case 21:
            if (!strcmp(method,"PUT")) {
                if (strcmp(key,"x-ms-graph-file-upload") || !strstr(url,"/me/drive/root:/sample.txt:/content?@microsoft.graph.conflictBehavior=rename") ||
                    len != 9 || memcmp(body,"synthetic",9)) abort();
                code[slot] = 201;
                payload[slot] = "{\"id\":\"item1\",\"name\":\"sample.txt\",\"webUrl\":\"https://demo.sharepoint.com/personal/account/Documents/sample.txt\",\"sharepointIds\":{\"listItemUniqueId\":\"cccccccc-cccc-cccc-cccc-cccccccccccc\"}}";
            } else if (!strcmp(method,"POST")) {
                const char *expected = "{\"recipients\":[{\"objectId\":\"bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb\"}],\"requireSignIn\":true,\"sendInvitation\":false,\"roles\":[\"read\"]}";
                if (*key || strcmp(url,"https://graph.microsoft.com/v1.0/me/drive/items/item1/invite") ||
                    strlen(expected)!=len || memcmp(body,expected,len)) abort();
                payload[slot] = "{\"value\":[{\"id\":\"grant\",\"roles\":[\"read\"],\"grantedToV2\":{\"user\":{\"id\":\"bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb\"}}}]}";
            } else payload[slot] = "contents of A";
            break;
    }
    return 0;
}
int ot_http_async_state(int slot) { return 1; }
int ot_http_async_http_status(int slot) { return code[slot] ? code[slot] : 200; }
uint64_t ot_http_async_len(int slot) { return strlen(payload[slot] ?: "{}"); }
int64_t ot_http_async_take(int slot,uint8_t *out,uint64_t cap) {
    const char *s = payload[slot] ?: "{}";
    size_t n = strlen(s) < cap ? strlen(s) : cap;
    memcpy(out,s,n);
    return n;
}
int64_t ot_http_async_location(int slot,uint8_t *out,uint64_t cap) {
    return put(out,cap,"/messages/777");
}
