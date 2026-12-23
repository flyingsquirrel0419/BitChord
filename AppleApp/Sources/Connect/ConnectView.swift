#if os(iOS)
import SwiftUI

struct ConnectView: View {
    @Environment(PlaybackController.self) private var player
    @Environment(\.dismiss) private var dismiss
    @State private var session = ConnectSession()
    @State private var scrub: Double?

    var body: some View {
        Form {
            if session.failed {
                Button("Retry") { session.start() }
            } else if !session.code.isEmpty {
                Section {
                    Text(verbatim: session.peer)
                    Text(verbatim: session.code).font(.largeTitle.monospacedDigit())
                        .environment(\.layoutDirection, .leftToRight)
                    Button("Pair if codes match") { session.accept() }
                    Button("Cancel", role: .cancel) { session.start() }
                }
            } else if session.connected {
                Section {
                    if let current = player.current {
                        Text(verbatim: current.title)
                    }
                    if session.pending {
                        ProgressView()
                    } else {
                        Button("Play on PC") { session.transfer(player) }
                            .disabled(player.current.flatMap(ConnectLoad.portableID) == nil || DirectListening.shared.following)
                    }
                }
                Section {
                    if !session.title.isEmpty { Text(verbatim: session.title) }
                    if session.duration > 0 {
                        Slider(value: Binding(get: { scrub ?? session.position }, set: { scrub = $0 }),
                               in: 0...session.duration, onEditingChanged: { editing in
                            if !editing, let value = scrub {
                                session.control("seek", seek: value)
                                scrub = nil
                            }
                        })
                        .accessibilityLabel(Text(verbatim: session.title))
                    }
                    HStack {
                        Button("Previous", systemImage: "backward.fill") { session.control("previous") }
                        Spacer()
                        if session.playing {
                            Button("Pause", systemImage: "pause.fill") { session.control("pause") }
                        } else {
                            Button("Play", systemImage: "play.fill") { session.control("play") }
                        }
                        Spacer()
                        Button("Next", systemImage: "forward.fill") { session.control("next") }
                    }
                    .buttonStyle(.borderless)
                    .labelStyle(.iconOnly)
                    .font(.title2)
                    .padding()
                } header: { Text(verbatim: session.peer) }
                .disabled(session.pending)
                Button("Disconnect") { session.stop(); dismiss() }
            } else {
                Text("Open BitChord Connect on a PC on the same Wi-Fi network.")
            }
            if session.trusted {
                Button("Forget paired PC", role: .destructive) { session.forget() }
            }
        }
        .navigationTitle(Text(verbatim: "BitChord Connect"))
        .onAppear { session.start() }
        .onDisappear { session.stop() }
    }
}
#endif
