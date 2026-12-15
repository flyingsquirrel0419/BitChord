#if os(iOS)
import SwiftUI

struct DirectListeningSection: View {
    @Environment(PartyStore.self) private var party
    let onBrowse: () -> Void
    let joinServer: (String) -> Bool
    @State private var publicly = false
    @State private var name = ""
    @State private var limit = 99
    @State private var attemptedStart = false
    @FocusState private var editingName: Bool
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
                    partyHeader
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
                    partyHeader
                    createControls
                }
            }
            if !room.active {
                Section {
                    Button { editingInvite = false; editingName = false; onBrowse() } label: {
                        HStack {
                            Label("Browse public parties", systemImage: "globe").font(.headline)
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
                        }.padding(.vertical, 5)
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
            }
        }
        .alert(item: $consent) { choice in
            let visible = choice == .host ? publicly : room.isPublic
            let audience = visible ? "Anyone can discover this party and listen." : "Anyone with the invite can listen."
            return Alert(title: Text(choice == .host ? (visible ? "Start a public party?" : "Start a private party?") : "Share your player?"),
                  message: Text("\(audience) You share local and add-on audio and the next seven songs. Peers may see your IP address. Only share music you have permission to share. Your microphone stays off."),
                  primaryButton: .default(Text(choice == .host ? "Start party" : "Ask host")) {
                      if choice == .host {
                          guard !publicly || PublicRoom.validName(title) else { prepareHost(); return }
                          room.start(host: true, publicly: publicly, name: title, limit: limit)
                          publicly = false
                          name = ""
                      } else { room.offerPlayer() }
                  }, secondaryButton: .cancel())
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: room.failure)
    }

    private var partyHeader: some View {
        VStack(spacing: 7) {
            GlowingPartyAvatar(url: party.avatarUrl, size: 76)
                .frame(height: 106)
                .overlay(alignment: .bottomTrailing) {
                    if room.active {
                        Image(systemName: room.isPublic ? "globe" : "lock.fill")
                            .font(.subheadline.bold()).padding(9)
                            .background(.regularMaterial, in: Circle()).offset(x: -28, y: -8)
                    }
                }
            Text(room.active ? (room.publicName.isEmpty ? (room.isPublic ? "Public party" : "Private party") : room.publicName) : PartyCopy.landingTitle)
                .font(.title.bold()).multilineTextAlignment(.center)
            if room.active {
                HStack {
                    if !room.ready { ProgressView().controlSize(.small) }
                    Text(room.message).accessibilityAddTraits(.updatesFrequently)
                    if room.ready && room.capacity > 0 {
                        PartyBadge(text: "\(room.listeners + 1) / \(room.capacity)")
                    }
                }.font(.subheadline).foregroundStyle(.secondary)
            } else {
                Text("Listen together and let friends add songs in real time.")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .listRowSeparator(.hidden)
    }

    private func prepareHost() {
        editingInvite = false
        attemptedStart = true
        if publicly, let error = PublicRoom.nameError(title) {
            editingName = true
            UIAccessibility.post(notification: .announcement, argument: error)
            return
        }
        editingName = false
        attemptedStart = false
        consent = .host
    }

    @ViewBuilder private var createControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Visibility", selection: $publicly) {
                Text("Private").tag(false)
                Text("Public").tag(true)
            }
            .pickerStyle(.segmented)
            .onChange(of: publicly) { _, _ in attemptedStart = false }
            if publicly {
                let error = attemptedStart ? PublicRoom.nameError(title) : nil
                HStack {
                    Image(systemName: "music.note").foregroundStyle(.secondary)
                    TextField("Party name (required)", text: $name)
                        .focused($editingName)
                        .submitLabel(.done)
                        .onSubmit { prepareHost() }
                    Text("\(title.count)/40").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                .padding(12)
                .background(Color.secondary.opacity(0.09), in: RoundedRectangle(cornerRadius: 12))
                .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(error == nil ? Color.clear : Color.red) }
                if let error {
                    Label(error, systemImage: "exclamationmark.circle.fill")
                        .font(.footnote.weight(.medium)).foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Label(publicly ? "Anyone can find and join. You control playback at first." : "Only people with the invite can join.",
                  systemImage: publicly ? "globe" : "lock.fill")
                .font(.footnote).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }.padding(.vertical, 6)
        Picker(selection: $limit) {
            ForEach(2...99, id: \.self) { number in Text(String(number)).tag(number) }
        } label: {
            Label {
                VStack(alignment: .leading) {
                    Text("Party size")
                    Text("Including you").font(.caption).foregroundStyle(.secondary)
                }
            } icon: { Image(systemName: "person.2.fill") }
        }
        Button(action: prepareHost) {
            Label("Start party", systemImage: "play.fill")
                .font(.headline).frame(maxWidth: .infinity, minHeight: 28)
        }
        .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.large)
        .padding(.vertical, 6).listRowSeparator(.hidden)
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
                    prepareHost()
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
