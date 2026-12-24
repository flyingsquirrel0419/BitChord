#if os(iOS)
import SwiftUI

struct MusicHapticsView: View {
    @Bindable var haptics: PlaybackMusicHaptics
    @Environment(PlaybackController.self) private var controller
    @ScaledMetric(relativeTo: .title) private var size = 62

    private var appleStatus: LocalizedStringKey {
        if !haptics.supported { return "Unavailable" }
        if !haptics.appleEnabled || !haptics.active { return "Off" }
        if haptics.trackID == nil { return "Idle" }
        if haptics.applePlaying { return "Playing" }
        if haptics.checking { return "Checking…" }
        if haptics.code == nil { return "No known ISRC" }
        return haptics.available == true ? "Ready to play" : "Unavailable"
    }

    private var beatStatus: LocalizedStringKey {
        if !haptics.supported || haptics.failed { return "Unavailable" }
        if !haptics.beatsEnabled { return "Off" }
        if haptics.running { return "Playing" }
        if haptics.checking || haptics.applePlaying || haptics.available == true ||
            !controller.isPlaying || haptics.trackID == nil { return "Idle" }
        return haptics.grid == nil ? "Unavailable" : "Ready to play"
    }

    var body: some View {
        Form {
            Section {
                VStack(spacing: 10) {
                    Image(systemName: "waveform.path")
                        .font(.title.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: size, height: size)
                        .background(Color.accentColor.gradient, in: RoundedRectangle(cornerRadius: size * 0.29))
                        .accessibilityHidden(true)
                    if let track = controller.current, track.id == haptics.trackID {
                        Text(verbatim: track.title).font(.headline)
                        Text(verbatim: track.artist).font(.subheadline).foregroundStyle(.secondary)
                    } else {
                        Text(LocalizedStringKey(haptics.supported ? "Idle" : "Unavailable")).font(.headline)
                    }
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .accessibilityElement(children: .combine)
                .listRowBackground(Color.accentColor.opacity(0.08))
            }
            Section {
                Toggle("Music Haptics", isOn: $haptics.appleEnabled)
                LabeledContent("System") {
                    Text(LocalizedStringKey(haptics.supported ? (haptics.active ? "On" : "Off") : "Unavailable"))
                }
                LabeledContent("Now Playing") { status(appleStatus, active: haptics.applePlaying) }
            } footer: {
                Text("On a supported iPhone, turn on Music Haptics in Settings → Accessibility. Apple checks known ISRCs online.")
            }
            Section {
                Toggle("Beat pulses", isOn: $haptics.beatsEnabled)
                LabeledContent("Now Playing") { status(beatStatus, active: haptics.running) }
                if let grid = haptics.grid, haptics.running {
                    LabeledContent { Text(grid.bpm, format: .number).monospacedDigit() } label: { Text(verbatim: "BPM") }
                }
            } footer: {
                Text("When Music Haptics is off or unavailable, feel beats measured by AutoMix while BitChord is open.")
            }
        }
        .disabled(!haptics.supported)
        .navigationTitle("Music Haptics")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func status(_ text: LocalizedStringKey, active: Bool) -> some View {
        Label {
            Text(text)
        } icon: {
            Image(systemName: active ? "waveform" : "circle.dotted")
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(active ? Color.accentColor : .secondary)
    }
}
#endif
