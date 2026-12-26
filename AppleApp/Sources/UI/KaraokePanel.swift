import SwiftUI
import BitChordShared

struct KaraokePanel: View {
    @Environment(PlaybackController.self) private var player
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var typeSize

    private var bypass: Bool { player.karaokeBypassed }
    private var phase: KaraokePolicy.State {
        KaraokePolicy.state(enabled: enabled, available: available && !bypass && player.current != nil,
                            hot: player.karaokeCooling)
    }
    private var enabled: Bool { player.karaokeEnabled }
    private var reduction: Double { player.vocalReduction }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    mix
                    tuning
                    Text("AutoMix pauses while you sing. On-device separation may warm your device.")
                        .font(.footnote).foregroundStyle(.secondary)
                    if stems.installed {
                        Button(role: .destructive) {
                            if player.fourParts { player.selectStemMode(false) }
                            stems.remove()
                        } label: {
                            Label { Text("Remove") + Text(verbatim: " SCNet") } icon: { Image(systemName: "trash") }
                        }.font(.footnote)
                    }
                }
                .frame(maxWidth: 560)
                .padding(20)
                .frame(maxWidth: .infinity)
            }
            .navigationTitle("Karaoke")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        #if os(iOS)
        .presentationDetents([.fraction(0.83), .large])
        .presentationDragIndicator(.visible)
        #else
        .frame(minWidth: 380, minHeight: 620)
        #endif
    }

    private var stems: StemDownload { StemDownload.shared }
    private var models: AutomixModelStore { AutomixModelStore.shared }
    private var hasVocals: Bool { models.status(of: .vocals).isInstalled }
    private var available: Bool { player.fourParts ? stems.installed : hasVocals }
    private var mint: Color { Color(red: 0.42, green: 0.98, blue: 0.81) }

    private var mix: some View {
        VStack(alignment: .leading, spacing: 18) {
            Toggle(isOn: Binding(get: { enabled }, set: { player.setKaraokeEnabled($0) })) {
                HStack(spacing: 12) {
                    if !typeSize.isAccessibilitySize {
                        ArtworkView(entry: player.current, side: 56)
                            .frame(width: 56, height: 56)
                            .clipShape(.rect(cornerRadius: 13))
                            .overlay(RoundedRectangle(cornerRadius: 13).stroke(.white.opacity(0.2)))
                            .accessibilityHidden(true)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        if let track = player.current {
                            Text(verbatim: track.title).font(.headline).lineLimit(2)
                            Text(verbatim: track.artist).font(.subheadline).opacity(0.75).lineLimit(1)
                        } else { Text("Karaoke").font(.headline) }
                    }
                }
            }
            .toggleStyle(.switch)
            .accessibilityLabel(Text("Karaoke"))
            .disabled(!enabled && phase == .unavailable)

            Picker("Karaoke", selection: Binding(get: { player.fourParts }, set: { player.selectStemMode($0) })) {
                Text("Vocals").tag(false)
                Text("Four parts").tag(true)
            }.pickerStyle(.segmented)
            if !available { download }
            else {
                status.font(.subheadline.weight(.medium)).foregroundStyle(mint)
                level("Vocals", icon: "mic.fill", value: 1 - reduction, color: mint) {
                    player.updateVocalReduction(1 - $0)
                }
                if player.fourParts {
                    part(0, "Drums", "drum.fill", .orange)
                    part(1, "Bass", "waveform", .cyan)
                    part(2, "Instruments", "pianokeys", Color(red: 0.85, green: 0.72, blue: 1))
                }
                if enabled {
                    Button {
                        player.updateVocalReduction(0)
                        for i in 0..<3 { player.updateBacking(i, level: 1) }
                    } label: { Label("Original mix", systemImage: "arrow.counterclockwise") }
                    .font(.subheadline.weight(.medium))
                }
            }
            if player.karaokeLimited {
                Label("Four-part mixing paused to protect playback.", systemImage: "gauge.with.dots.needle.33percent")
                    .font(.footnote)
            }
        }
        .padding(20)
        .foregroundStyle(.white)
        .tint(mint)
        .environment(\.colorScheme, .dark)
        .background {
            ZStack {
                Color(red: 0.08, green: 0.09, blue: 0.14)
                if let track = player.current {
                    ArtworkView(entry: track, side: 140)
                        .scaleEffect(4).blur(radius: 42).opacity(0.46)
                }
                LinearGradient(colors: [.black.opacity(0.23), .black.opacity(0.76)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            }
            .clipShape(.rect(cornerRadius: 28))
        }
        .overlay(RoundedRectangle(cornerRadius: 28).stroke(.white.opacity(0.13)))
    }

    @ViewBuilder private var download: some View {
        if player.fourParts {
            if stems.busy { ProgressView() }
            else {
                Button {
                    Task { await stems.download() }
                } label: {
                    Label {
                        Text(LocalizedStringKey(stems.failed ? "Retry" : "Download")) + Text(verbatim: " SCNet · 26.8 MB")
                    } icon: { Image(systemName: "arrow.down.circle") }
                }.disabled(!AutomixModelsPolicy.allowMetered)
                if !AutomixModelsPolicy.allowMetered { Text(verbatim: "Wi-Fi").font(.caption) }
            }
        } else if models.status(of: .vocals).isBusy {
            ProgressView()
        } else {
            Button { models.start(.vocals, allowMetered: AutomixModelsPolicy.allowMetered) } label: {
                Label("Get the Open-Unmix vocal model", systemImage: "arrow.down.circle")
            }
            NavigationLink { AutomixModelsPage() } label: { Text(verbatim: "Open-Unmix · 23.2 MB") }
                .font(.caption)
        }
    }

    @ViewBuilder private var status: some View {
        if phase == .unavailable { Text("Unavailable") }
        else if phase == .cooling {
            Label("Karaoke will start when your device cools down.", systemImage: "thermometer.sun")
                .fixedSize(horizontal: false, vertical: true)
        }
        else if !enabled { Label("Off", systemImage: "mic.slash") }
        else if player.karaokeFailed {
            Button("Retry") {
                player.clearKaraoke()
                player.refreshKaraoke()
            }
        } else if player.karaokeReady {
            Label { Text(verbatim: player.fourParts ? "SCNet" : "Open-Unmix") } icon: { Image(systemName: "waveform") }
        } else {
            HStack { ProgressView().controlSize(.small); Text("Preparing mix…") }
        }
    }

    private func part(_ index: Int, _ title: LocalizedStringKey, _ icon: String, _ color: Color) -> some View {
        level(title, icon: icon, value: player.backingLevels[index], color: color) {
            player.updateBacking(index, level: $0)
        }
    }

    private func level(_ title: LocalizedStringKey, icon: String, value: Double, color: Color,
                       change: @escaping (Double) -> Void) -> some View {
        control(title, icon: icon,
                value: value.formatted(.percent.precision(.fractionLength(0)).locale(locale)),
                binding: Binding(get: { value }, set: change), range: 0...1, step: 0.01)
            .tint(color).disabled(!enabled || bypass)
    }

    private var tuning: some View {
        VStack(spacing: 12) {
            control("Pitch", icon: "music.note",
                    value: Int(player.pitchSemitones).formatted(.number.sign(strategy: .always(includingZero: false)).locale(locale)),
                    binding: Binding(get: { Double(player.pitchSemitones) }, set: { setPitch($0) }),
                    range: -12...12, step: 1)
            Divider()
            control("Speed", icon: "speedometer",
                    value: player.playbackRate.formatted(.number.precision(.fractionLength(2)).locale(locale)) + "×",
                    binding: Binding(get: { player.playbackRate }, set: { setSpeed($0) }),
                    range: 0.5...2, step: 0.05)
            if player.pitchSemitones != 0 || player.playbackRate != 1 {
                Button("Reset") { setPitch(0); setSpeed(1) }
                    .buttonStyle(.bordered)
            }
        }
        .padding(18)
        .background(.regularMaterial, in: .rect(cornerRadius: 24))
        .disabled(bypass)
    }

    private func control(_ title: LocalizedStringKey, icon: String, value: String,
                         binding: Binding<Double>, range: ClosedRange<Double>, step: Double) -> some View {
        VStack(spacing: 6) {
            HStack {
                Label(title, systemImage: icon)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text(verbatim: value)
                    .font(.system(.title3, design: .rounded, weight: .semibold))
                    .monospacedDigit().fixedSize()
                    .contentTransition(.numericText())
            }
            .accessibilityHidden(true)
            Slider(value: binding, in: range, step: step)
                .accessibilityLabel(Text(title))
                .accessibilityValue(Text(verbatim: value))
        }
    }

    private func setSpeed(_ value: Double) {
        let speed = Float((value * 20).rounded() / 20)
        AppSettings.shared.setPlaybackSpeed(value: speed)
        player.updateSpeed(speed)
    }

    private func setPitch(_ value: Double) {
        let pitch = Float(value.rounded())
        PlatformSettings.shared.putFloat(key: "pitch_semitones", value: pitch)
        player.updatePitch(pitch)
    }
}
