#if os(iOS)
import SwiftUI

struct DirectListeningSection: View {
    let joinServer: (String) -> Bool
    @State private var publicly = false
    @State private var name = ""
    @State private var limit = 99
    @State private var browse = false
    private var title: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    @Bindable private var room = DirectListening.shared
    @State private var confirmJoin = false
    @State private var consent: Consent?
    private enum Consent: String, Identifiable {
        case host, offer
        var id: String { rawValue }
    }
    @FocusState private var editingInvite: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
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
                    Label(room.isPublic ? "Public" : "Private", systemImage: room.isPublic ? "globe" : "lock.fill")
                    if !room.publicName.isEmpty { Text(room.publicName).font(.headline) }
                    if room.ready && room.capacity > 0 {
                        LabeledContent("People", value: "\(room.listeners + 1) / \(room.capacity)")
                    }
                    if let link = room.inviteLink {
                        if room.isPublic {
                            Text(room.listed ? "Listed in public parties" : "Connecting to the directory…")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                        ShareLink(item: link) { Label("Share invite", systemImage: "square.and.arrow.up") }
                        Button("Copy invite") { UIPasteboard.general.string = link }
                    }
                    if room.ready {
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
                    }
                    Button(role: .destructive) { room.leave() } label: {
                        Text(!room.ready ? "Cancel connection" : (room.hosting ? "End party" : "Leave party"))
                    }
                } else {
                    if let issue = room.failure {
                        errorCard(issue)
                            .listRowInsets(EdgeInsets())
                            .listRowSeparator(.hidden)
                            .transition(.opacity)
                    }
                    Picker("Visibility", selection: $publicly) {
                        Text("Private").tag(false)
                        Text("Public").tag(true)
                    }.pickerStyle(.segmented)
                    if publicly {
                        TextField("Party name (up to 40 characters)", text: $name)
                        Text("Anyone can find and join. Only you control playback at first.")
                            .font(.footnote).foregroundStyle(.secondary)
                    } else {
                        Text("Only people with the invite can join.").font(.footnote).foregroundStyle(.secondary)
                    }
                    Picker("People including you", selection: $limit) {
                        ForEach(2...99, id: \.self) { number in Text(String(number)).tag(number) }
                    }
                    Button { editingInvite = false; consent = .host } label: {
                        Label("Start party", systemImage: "plus.circle.fill")
                    }.disabled(publicly && !PublicRoom.validName(title))
                }
            } header: {
                Text(room.active ? "Your party" : "Create a party")
            }
            if !room.active {
                Section {
                    Button { editingInvite = false; browse = true } label: {
                        Label("Browse public parties", systemImage: "globe")
                    }
                    TextField("Paste an invite or enter a party code", text: $room.input)
                        .focused($editingInvite)
                        .privacySensitive()
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button("Join party") {
                        editingInvite = false
                        if !joinServer(room.input.trimmingCharacters(in: .whitespacesAndNewlines)) {
                            confirmJoin = true
                        }
                    }
                        .disabled(room.input.isEmpty)
                        .confirmationDialog("Follow this host?", isPresented: $confirmJoin, titleVisibility: .visible) {
                            Button("Join and follow playback") { room.start(host: false) }
                        } message: {
                            Text("Your player will pause. You’ll hear the room’s live audio and can control it if the host allows. The host may see your IP address.")
                        }
                } header: {
                    Text("Join a party")
                } footer: {
                    Text("PeerJS and Google STUN help devices connect. Browsing and joining can expose your IP address to peers. Keep BitChord open. Hosting more people uses more upload bandwidth.")
                }
                .sheet(isPresented: $browse) { PublicRoomsView() }
            }
        }
        .alert(item: $consent) { choice in
            let visible = choice == .host ? publicly : room.isPublic
            let audience = visible ? "Anyone can discover this party and listen." : "Anyone with the invite can listen."
            return Alert(title: Text(choice == .host ? (visible ? "Start a public party?" : "Start a private party?") : "Share your player?"),
                  message: Text("\(audience) You share local and add-on audio and the next seven songs. Peers may see your IP address. Only share music you have permission to share. Your microphone stays off."),
                  primaryButton: .default(Text(choice == .host ? "Start party" : "Ask host")) {
                      if choice == .host {
                          guard !publicly || PublicRoom.validName(title) else { return }
                          room.start(host: true, publicly: publicly, name: title, limit: limit)
                          publicly = false
                          name = ""
                      } else { room.offerPlayer() }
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
                Label(issue == .invite ? "Edit invite" : (room.retryHost ? "Start new party" : "Try again"),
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
