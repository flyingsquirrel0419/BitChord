#if os(iOS)
import SwiftUI

struct DirectListeningSection: View {
    @Bindable private var room = DirectListening.shared
    @State private var confirmJoin = false

    var body: some View {
        Section {
            if room.active {
                LabeledContent(room.hosting ? "Hosting" : "Listening", value: room.message)
                if let link = room.inviteLink {
                    LabeledContent("Listeners", value: "\(room.listeners) / 9")
                    ShareLink(item: link) { Label("Share invite", systemImage: "square.and.arrow.up") }
                    Button("Copy invite") { UIPasteboard.general.string = link }
                }
                if !room.songs.isEmpty {
                    ForEach(room.songs.indices, id: \.self) { index in
                        let song = room.songs[index]
                        Label {
                            VStack(alignment: .leading) {
                                Text(song.title).lineLimit(1)
                                Text(song.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                        } icon: {
                            Image(systemName: index == 0 ? "music.note" : "text.line.first.and.arrowtriangle.forward")
                        }
                    }
                }
                Button(role: .destructive) { room.leave() } label: {
                    Text(room.hosting ? "End direct room" : "Leave direct room")
                }
            } else {
                Button { room.start(host: true) } label: {
                    Label("Host a direct room", systemImage: "antenna.radiowaves.left.and.right")
                }
                TextField("Paste a direct invite", text: $room.input)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("Join direct room") { confirmJoin = true }
                    .disabled(room.input.isEmpty)
                    .confirmationDialog("Follow this host?", isPresented: $confirmJoin, titleVisibility: .visible) {
                        Button("Join and follow playback") { room.start(host: false) }
                    } message: {
                        Text("The host controls playback and replaces your queue. Using your own playback controls leaves the room. Join only someone you trust.")
                    }
                if !room.message.isEmpty {
                    Text(room.message).foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("Direct listening · Beta")
        } footer: {
            Text("PeerJS and Google STUN help devices connect. Peers may see your IP address. Anyone with the invite can follow the host’s YouTube track and see up to five upcoming songs. Each device streams its own audio. Keep BitChord open. Some networks block direct connections.")
        }
    }
}
#endif
