#if os(iOS)
import SwiftUI

struct DirectListeningSection: View {
    @Bindable private var room = DirectListening.shared
    @State private var confirmJoin = false
    @State private var consent: Consent?
    @State private var adding = false
    private enum Consent: String, Identifiable {
        case host, offer
        var id: String { rawValue }
    }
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
                if room.ready {
                    RoomDeck(room: room)
                        .listRowInsets(EdgeInsets())
                    if !room.notice.isEmpty {
                        Label(room.notice, systemImage: "info.circle")
                            .font(.subheadline).accessibilityAddTraits(.updatesFrequently)
                    }
                    Button { adding = true } label: {
                        Label("Add music", systemImage: "plus.circle.fill")
                    }
                    .disabled(!room.canControl)
                    .sheet(isPresented: $adding) { RoomPicker(room: room) }
                    if room.hosting {
                        Toggle("Let listeners control playback", isOn: Binding(
                            get: { !room.locked }, set: { room.setLock(!$0) }
                        ))
                        if room.offerID != nil {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("A listener wants to share their player").font(.headline)
                                Text("Allowing this pauses the current player and switches the room to their music.")
                                    .font(.subheadline).foregroundStyle(.secondary)
                                HStack {
                                    Button("Decline") { room.respond(accept: false) }.buttonStyle(.bordered)
                                    Button("Allow") { room.respond(accept: true) }.buttonStyle(.borderedProminent)
                                }
                            }.padding(.vertical, 6)
                        }
                        if !room.broadcasting {
                            Button("Switch back to my player") { room.returnPlayer() }
                        }
                    } else if room.broadcasting || room.requested {
                        Button(room.broadcasting ? "Hand back to host" : "Cancel sharing request") { room.returnPlayer() }
                    } else if !room.locked {
                        Button { consent = .offer } label: {
                            Label("Share my player", systemImage: "airplayaudio")
                        }
                    }
                    if room.songs.count > 1 {
                        Text("Up next").font(.headline)
                        ForEach(Array(room.songs.dropFirst().enumerated()), id: \.offset) { _, song in
                            RoomSongLine(song: song)
                        }
                    }
                }
                Button(role: .destructive) { room.leave() } label: {
                    Text(!room.ready ? "Cancel connection" : (room.hosting ? "End direct room" : "Leave direct room"))
                }
            } else {
                if let issue = room.failure {
                    errorCard(issue)
                        .listRowInsets(EdgeInsets())
                        .listRowSeparator(.hidden)
                        .transition(.opacity)
                }
                Button { editingInvite = false; consent = .host } label: {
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
                        Text("Your player will pause. You’ll hear the room’s live audio and can control it if the host allows. Only join people you trust.")
                    }
            }
        } header: {
            Text("Music room · Beta")
        } footer: {
            Text("PeerJS and Google STUN help devices connect. Peers may see your IP address. Share invites privately. Room audio uses mobile data. Keep BitChord open. Everyone needs build 65 or later.")
        }
        .alert(item: $consent) { choice in
            Alert(title: Text(choice == .host ? "Start a music room?" : "Share your player?"),
                  message: Text("Anyone with the invite can hear your BitChord audio, including local and add-on tracks, see the next seven songs and control playback when allowed. Only share music you have permission to share. Your microphone stays off."),
                  primaryButton: .default(Text(choice == .host ? "Start room" : "Ask host")) {
                      if choice == .host { room.start(host: true) } else { room.offerPlayer() }
                  }, secondaryButton: .cancel())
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
                    consent = .host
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
