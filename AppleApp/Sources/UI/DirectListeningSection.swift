#if os(iOS)
import SwiftUI

struct DirectListeningSection: View {
    @Bindable private var room = DirectListening.shared
    @State private var confirmJoin = false
    @FocusState private var editingInvite: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Section {
            if room.active {
                HStack(spacing: 12) {
                    if room.ready {
                        Image(systemName: "waveform.circle.fill")
                            .font(.title).foregroundStyle(.teal)
                    } else {
                        ProgressView().tint(.indigo)
                    }
                    Text(room.message).font(.headline)
                        .accessibilityAddTraits(.updatesFrequently)
                }
                .padding(.vertical, 5)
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
                if let issue = room.failure {
                    errorCard(issue)
                        .listRowInsets(EdgeInsets())
                        .listRowSeparator(.hidden)
                        .transition(.opacity)
                }
                Button { editingInvite = false; room.start(host: true) } label: {
                    Label("Host a direct room", systemImage: "antenna.radiowaves.left.and.right")
                }
                TextField("Paste a direct invite", text: $room.input)
                    .focused($editingInvite)
                    .privacySensitive()
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("Join direct room") { editingInvite = false; confirmJoin = true }
                    .disabled(room.input.isEmpty)
                    .confirmationDialog("Follow this host?", isPresented: $confirmJoin, titleVisibility: .visible) {
                        Button("Join and follow playback") { room.start(host: false) }
                    } message: {
                        Text("The host controls playback and replaces your queue. Using your own playback controls leaves the room. Join only someone you trust.")
                    }
            }
        } header: {
            Text("Direct listening · Beta")
        } footer: {
            Text("PeerJS and Google STUN help devices connect. Peers may see your IP address. Anyone with the invite can follow the host’s YouTube track and see up to five upcoming songs. Each device streams its own audio. Keep BitChord open. Some networks block direct connections.")
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: room.failure)
    }

    private func errorCard(_ issue: DirectFailure) -> some View {
        let tint: Color = .orange
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: issue == .invite || issue == .missing ? "link.badge.plus" : "wifi.exclamationmark")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(tint)
                    .frame(width: 42, height: 42)
                    .background(tint.opacity(0.14), in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 5) {
                    Text(issue.title).font(.headline)
                    Text(issue.hint).font(.subheadline).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 0)
                Button { room.dismissFailure() } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title3).foregroundStyle(.secondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss error")
                .padding(.trailing, -10)
                .padding(.top, -10)
            }
            Button {
                if issue == .invite {
                    editingInvite = true
                } else if room.retryHost {
                    room.start(host: true)
                } else {
                    confirmJoin = true
                }
            } label: {
                Label(issue == .invite ? "Edit invite" : (room.retryHost ? "Start new room" : "Try again"),
                      systemImage: issue == .invite ? "pencil" : "arrow.clockwise")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 32)
            }
            .buttonStyle(.bordered)
            .tint(.primary)
        }
        .padding(16)
        .background(LinearGradient(colors: [tint.opacity(0.14), tint.opacity(0.035)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing))
    }
}
#endif
