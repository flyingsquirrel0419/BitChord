#include "Presence.h"
#define DISCORDPP_IMPLEMENTATION
#include <discord_partner_sdk/discordpp.h>

namespace {
using namespace discordpp;
constexpr uint64_t appID = 1582260861999906929ULL;
std::unique_ptr<Client> client;
std::string refresh;
bool pending = false, refreshing = false, shareFailed = false;
int phase = BCIdle;
int exchangeStatus = 0;
uint64_t generation = 0, publication = 0;

// Never reuse a callback from an earlier login, including one cancelled during exchange.
Client::TokenExchangeCallback exchange(uint64_t id) {
    return [id](ClientResult result, std::string access, std::string next,
                AuthorizationTokenType type, int32_t, std::string) {
        if (generation != id) return;
        if (!result.Successful() || type != AuthorizationTokenType::Bearer ||
            access.empty() || (next.empty() && refresh.empty())) {
            exchangeStatus = static_cast<int>(result.Status());
            phase = BCFailed;
            return;
        }
        if (!next.empty()) {
            refresh = std::move(next);
            pending = true;
        }
        client->UpdateToken(type, std::move(access), [id](ClientResult updated) {
            if (generation != id) return;
            refreshing = false;
            if (!updated.Successful()) { phase = BCFailed; return; }
            if (client->GetStatus() == Client::Status::Disconnected) {
                phase = BCConnecting;
                client->Connect();
            }
        });
    };
}

void renew() {
    if (refreshing || refresh.empty()) return;
    refreshing = true;
    client->RefreshToken(appID, refresh, exchange(generation));
}

void begin() {
    BCStop();
    client = std::make_unique<Client>();
    client->SetApplicationId(appID);
    client->SetEngineManagedAudioSession(true);
    client->SetTokenExpirationCallback([id = generation] {
        if (id == generation && phase != BCRevoking) renew();
    });
    client->SetStatusChangedCallback([id = generation](Client::Status status, Client::Error, int32_t) {
        if (id != generation || (phase != BCReady && phase != BCConnecting)) return;
        if (status == Client::Status::Ready) phase = BCReady;
        else if (status == Client::Status::Disconnected && !refreshing) phase = BCFailed;
        else phase = BCConnecting;
    });
}
}

void BCAuthorize() {
    begin();
    phase = BCSigningIn;
    auto verifier = client->CreateAuthorizationCodeVerifier();
    AuthorizationArgs args;
    args.SetClientId(appID);
    args.SetScopes("openid sdk.social_layer_presence");
    args.SetCodeChallenge(verifier.Challenge());
    client->Authorize(args, [id = generation, verifier](ClientResult result, std::string code,
                                                       std::string redirect) {
        if (generation != id) return;
        if (!result.Successful() || code.empty()) { phase = BCFailed; return; }
        phase = BCConnecting;
        client->GetToken(appID, code, verifier.Verifier(), redirect, exchange(id));
    });
}

void BCRestore(const char *saved) {
    begin();
    phase = BCConnecting;
    refresh = saved;
    renew();
}

void BCUnlink(const char *saved) {
    std::string credential = refresh.empty() ? saved : refresh;
    begin();
    phase = BCRevoking;
    client->RevokeToken(appID, credential, [id = generation](ClientResult result) {
        if (id == generation) phase = result.Successful() ? BCRevoked : BCRevokeFailed;
    });
}

void BCStop() {
    ++generation;
    ++publication;
    if (client) {
        if (phase == BCSigningIn) client->AbortAuthorize();
        if (client->GetStatus() == Client::Status::Ready) client->ClearRichPresence();
        client->Disconnect();
        client.reset();
    }
    phase = BCIdle;
    exchangeStatus = 0;
    refresh.clear();
    pending = refreshing = shareFailed = false;
}

int BCExchangeStatus() { return exchangeStatus; }
int BCPump() {
    discordpp::RunCallbacks();
    return phase;
}
const char *BCPendingRefresh() { return pending ? refresh.c_str() : nullptr; }
void BCAcknowledgeRefresh() { pending = false; }
int BCShareFailed() { return shareFailed; }

void BCClear() {
    ++publication;
    shareFailed = false;
    if (phase == BCReady) client->ClearRichPresence();
}

void BCShare(const char *title, const char *artist, const char *art,
             const char *songURL, const char *artistURL, uint64_t start, uint64_t end) {
    if (phase != BCReady) return;
    Activity activity;
    activity.SetType(ActivityTypes::Listening);
    activity.SetName("YT Music");
    activity.SetStatusDisplayType(StatusDisplayTypes::Name);
    auto addLink = [&](const char *label, const char *url) {
        if (!*url) return;
        ActivityButton button;
        button.SetLabel(label);
        button.SetUrl(url);
        activity.AddButton(button);
    };
    addLink("Play Song", songURL);
    addLink("View Artist", artistURL);
    activity.SetDetails(std::string(title));
    if (*artist) activity.SetState(std::string(artist));
    if (*art) {
        ActivityAssets assets;
        assets.SetLargeImage(std::string(art));
        activity.SetAssets(assets);
    }
    if (start && end > start) {
        ActivityTimestamps times;
        times.SetStart(start);
        times.SetEnd(end);
        activity.SetTimestamps(times);
    }
    shareFailed = false;
    client->UpdateRichPresence(activity, [id = ++publication](ClientResult result) {
        if (publication == id) shareFailed = !result.Successful();
    });
}
