#include "Presence.h"
#include <assert.h>
#include <string.h>

static int state, pending, published;
void BCAuthorize(void) { state = BCSigningIn; }
void BCRestore(const char *saved) {
    assert(strcmp(saved, "fixture") == 0);
    state = BCConnecting;
}
void BCUnlink(const char *saved) {
    assert(strcmp(saved, "fixture") == 0);
    state = BCRevoking;
}
void BCStop(void) { state = pending = 0; }
int BCPump(void) { return state; }
const char *BCPendingRefresh(void) { return pending ? "fixture" : 0; }
void BCAcknowledgeRefresh(void) { pending = 0; }
void BCShare(const char *title, const char *artist, const char *art, uint64_t start, uint64_t end) {
    assert(state == BCReady && !strcmp(title, "song"));
    ++published;
}
void BCClear(void) { published = 0; }
int BCShareFailed(void) { return 0; }
void simulate(int value) { state = value; pending = value == BCReady; }
int publications(void) { return published; }
