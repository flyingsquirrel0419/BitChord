import SwiftUI

struct DiscordSection: View {
    private let presence = DiscordPresence.shared
    @State private var confirm = false

    var body: some View {
        Section {
            LabeledContent("Discord", value: presence.message)
            if presence.linked {
                if presence.canRetry {
                    Button("Retry Connection") { presence.connect() }
                }
                Button("Disconnect Discord", role: .destructive) { presence.disconnect() }
            } else if presence.busy {
                if !presence.revoking {
                    Button("Cancel") { presence.cancel() }
                }
            } else {
                Button("Connect Discord") { confirm = true }
                    .confirmationDialog("Share listening activity on Discord?", isPresented: $confirm,
                                        titleVisibility: .visible) {
                        Button("Connect and Share") { presence.connect() }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text("Discord can display the song, artist, cover and playback times on your profile. Continue only if you are at least 13 and meet Discord’s minimum age in your country.")
                    }
            }
        } header: {
            Text("Discord Rich Presence")
        } footer: {
            Text("Sharing stops when playback pauses. Local files and personal network libraries are excluded. Disconnect to revoke access.")
        }
    }
}

@MainActor
enum DiscordArtistLookup {
    static func channel(_ artist: String) async -> String? {
        let name = ArtistCreditName.cleaned(artist)
        guard !name.isEmpty,
              let hits = try? await InnertubeSearch.shared.search(name, scope: "artists")
        else { return nil }
        return AppModel.artistMatch(name, in: hits)?.browseId
    }
}
