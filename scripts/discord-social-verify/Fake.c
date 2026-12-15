#include "Presence.h"
#include <assert.h>
#include <string.h>

static int status, state, pending, published, rejected;
void BCAuthorize(void) { state = BCSigningIn; }
void BCRestore(const char *saved) {
    assert(strcmp(saved, "fixture") == 0);
    state = BCConnecting;
}
void BCUnlink(const char *saved) {
    assert(strcmp(saved, "fixture") == 0);
    state = BCRevoking;
}
void BCStop(void) { status = state = pending = 0; }
void declineExchange(void) { state = BCFailed; status = 401; }
int BCExchangeStatus(void) { return status; }
int BCPump(void) { return state; }
const char *BCPendingRefresh(void) { return pending ? "fixture" : 0; }
void BCAcknowledgeRefresh(void) { pending = 0; }
void BCShare(const char *title, const char *artist, const char *art,
             const char *songURL, const char *artistURL, uint64_t start, uint64_t end) {
    assert(state == BCReady && !strcmp(title, "song"));
    assert(!strcmp(songURL, "https://music.youtube.com/watch?v=7CTJcHjkq0E"));
    assert(!strcmp(artistURL, "https://music.youtube.com/channel/UCCF_6PwrZf1u70yghKms3Mw"));
    assert(!strcmp(art, rejected ? "https://i.ytimg.com/vi/7CTJcHjkq0E/hqdefault.jpg"
                                 : "https://lh3.ggpht.com/cover=w600-h600"));
    rejected = 0;
    ++published;
}
void BCClear(void) { published = 0; }
void rejectCover(void) { rejected = 1; }
int BCShareFailed(void) { return rejected; }
void simulate(int value) { state = value; pending = value == BCReady; }
int publications(void) { return published; }
