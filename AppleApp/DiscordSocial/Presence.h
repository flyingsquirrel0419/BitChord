#pragma once
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
// All calls, including the callback pump, run on the main thread.
enum {
    BCIdle, BCSigningIn, BCConnecting, BCReady, BCFailed, BCRevoking, BCRevoked, BCRevokeFailed
};
void BCAuthorize(void);
void BCRestore(const char *refresh);
void BCUnlink(const char *refresh);
void BCStop(void);
int BCPump(void);
int BCExchangeStatus(void);
const char *BCPendingRefresh(void);
void BCAcknowledgeRefresh(void);
void BCShare(const char *title, const char *artist, const char *art,
             const char *songURL, const char *artistURL, uint64_t start, uint64_t end);
void BCClear(void);
int BCShareFailed(void);
#ifdef __cplusplus
}
#endif
