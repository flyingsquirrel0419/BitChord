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
        if !haptics.active || !haptics.beatsEnabled { return "Off" }
        if haptics.running { return "Playing" }
        if haptics.checking || haptics.applePlaying || haptics.available == true ||
            !controller.isPlaying || haptics.trackID == nil { return "Idle" }
        return haptics.grid == nil ? "Unavailable" : "Ready to play"
    }

    @Environment(\.dynamicTypeSize) private var typeSize

    private var appleColor: Color { .indigo }
    private var beatColor: Color { .teal }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                trackCard
                control(
                    "Music Haptics", icon: "waveform", color: appleColor,
                    enabled: $haptics.appleEnabled, status: appleStatus, playing: haptics.applePlaying,
                    help: "On a supported iPhone, turn on Music Haptics in Settings → Accessibility. Apple checks known ISRCs online."
                ) {
                    LabeledContent("System") {
                        Text(LocalizedStringKey(haptics.supported ? (haptics.active ? "On" : "Off") : "Unavailable"))
                    }
                }
                control(
                    "Beat pulses", icon: "metronome.fill", color: beatColor,
                    enabled: $haptics.beatsEnabled, status: beatStatus, playing: haptics.running,
                    help: "AutoMix beat pulses require Music Haptics in iPhone Settings and work while BitChord is open."
                ) {
                    if let grid = haptics.grid, haptics.running {
                        LabeledContent {
                            Text(grid.bpm, format: .number).monospacedDigit()
                        } label: { Text(verbatim: "BPM") }
                    }
                }
            }
            .padding(18)
            .frame(maxWidth: 600)
            .frame(maxWidth: .infinity)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("Music Haptics")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var trackCard: some View {
        let live = haptics.applePlaying || haptics.running
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
            : AnyLayout(HStackLayout(spacing: 16))
        return layout {
            if let track = controller.current, track.id == haptics.trackID {
                ArtworkView(entry: track, side: min(size * 1.3, 108))
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .shadow(color: .black.opacity(0.22), radius: 6, y: 3)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 5) {
                if let track = controller.current, track.id == haptics.trackID {
                    Text(verbatim: track.title).font(.title3.bold()).lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                    Text(verbatim: track.artist).font(.subheadline).foregroundStyle(.white.opacity(0.86))
                }
                Label {
                    if !haptics.supported { Text("Unavailable") }
                    else if haptics.applePlaying { Text("Music Haptics") }
                    else if haptics.running { Text("Beat pulses") }
                    else if haptics.checking { Text("Checking…") }
                    else if !haptics.active || (!haptics.appleEnabled && !haptics.beatsEnabled) { Text("Off") }
                    else { Text("Idle") }
                } icon: {
                    Image(systemName: live ? "waveform" : "circle.dotted")
                }
                .font(.caption.bold())
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(.white.opacity(0.15), in: Capsule())
                .padding(.top, 3)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, minHeight: 132, alignment: .leading)
        .foregroundStyle(.white)
        .background {
            ZStack(alignment: .trailing) {
                LinearGradient(colors: [Color(red: 0.09, green: 0.10, blue: 0.23),
                                        Color(red: 0.24, green: 0.18, blue: 0.49)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Image(systemName: "waveform")
                    .font(.system(size: 104, weight: .light))
                    .foregroundStyle(.white.opacity(0.09))
                    .padding(.trailing, 12)
                    .accessibilityHidden(true)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func control<Extra: View>(
        _ title: LocalizedStringKey, icon: String, color: Color,
        enabled: Binding<Bool>, status: LocalizedStringKey, playing: Bool,
        help: LocalizedStringKey, @ViewBuilder extra: () -> Extra
    ) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Toggle(isOn: Binding(get: { haptics.active && enabled.wrappedValue }, set: { enabled.wrappedValue = $0 })) {
                HStack(spacing: 12) {
                    Image(systemName: icon)
                        .font(.headline).foregroundStyle(color)
                        .frame(width: 40, height: 40)
                        .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title).font(.headline)
                        Label {
                            Text(status)
                        } icon: {
                            Image(systemName: playing ? "waveform" : "circle.dotted")
                        }
                        .font(.subheadline)
                        .foregroundStyle(playing ? Color.primary : Color.secondary)
                    }
                }
            }
            .disabled(!haptics.supported || !haptics.active)
            .tint(color)
            Divider()
            extra().font(.subheadline.weight(.medium))
            Text(help).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .background(Color(uiColor: .secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}
#endif
