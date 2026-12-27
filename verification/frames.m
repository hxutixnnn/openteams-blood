#import "OTConversation.m"
#include <assert.h>
void checkFrames(void) {
    for (int w = 390; w <= 4096; w++) {
        NSRect rect = NSMakeRect(0,0,w,720);
        assert(NSEqualRects(conversationFrames(rect,NO).chat,rect));
        OTConversationFrames f = conversationFrames(rect,YES);
        if (w < 671) assert(NSIsEmptyRect(f.chat) && NSEqualRects(f.thread,rect));
        else {
            assert(NSWidth(f.chat) >= 390 && NSWidth(f.thread) >= 280 && NSWidth(f.thread) <= 395);
            assert(NSMaxX(f.chat)+1 == NSMinX(f.thread) && NSMaxX(f.thread) == w);
        }
    }
}
