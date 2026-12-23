import SwiftUI
import BitChordShared

struct KaraokePanel: View {
    @Environment(PlaybackController.self) private var player
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var typeSize

    private var bypass: Bool { player.karaokeBypassed }
    private var enabled: Bool { player.karaokeEnabled }
    private var reduction: Double { player.vocalReduction }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    mix
                    tuning
                    if AutomixModelStore.shared.installedPath(.vocals) == nil {
                        NavigationLink {
                            AutomixModelsPage()
                        } label: {
                            Label("Get the Open-Unmix vocal model", systemImage: "arrow.down.circle")
                                .multilineTextAlignment(.leading)
                        }
                    }
                    Text("AI runs on this device for complete files up to 10 minutes. Stereo reduction may also soften centered instruments.")
                        .font(.footnote).foregroundStyle(.secondary)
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
        .presentationDetents([.height(590), .large])
        .presentationDragIndicator(.visible)
        #else
        .frame(minWidth: 380, minHeight: 520)
        #endif
    }

    private var mix: some View {
        VStack(alignment: .leading, spacing: 16) {
            Toggle(isOn: Binding(get: { enabled }, set: { player.setKaraokeEnabled($0) })) {
                HStack(spacing: 12) {
                    if let entry = player.current, !typeSize.isAccessibilitySize {
                        ArtworkView(entry: entry, side: 48)
                            .frame(width: 48, height: 48)
                            .clipShape(.rect(cornerRadius: 10))
                            .accessibilityHidden(true)
                    }
                    if let track = player.current {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: track.title).font(.headline).lineLimit(2)
                            Text(verbatim: track.artist).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                        }
                    } else {
                        Text("Karaoke").font(.headline)
                    }
                }
            }
            .toggleStyle(.switch)
            .accessibilityLabel(Text("Karaoke"))
            .disabled(bypass && !enabled)
            status
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Divider()
            control("Vocal reduction", icon: "mic.fill",
                    value: reduction.formatted(.percent.precision(.fractionLength(0)).locale(locale)),
                    binding: Binding(get: { reduction }, set: { player.updateVocalReduction($0) }),
                    range: 0...1, step: 0.01)
                .disabled(!enabled || bypass)
            if player.karaokeFailed && enabled && !bypass {
                Button("Retry") {
                    player.clearKaraoke()
                    player.refreshKaraoke()
                }
            }
        }
        .padding(18)
        .background(
            LinearGradient(colors: [.accentColor.opacity(0.18), .purple.opacity(0.08)],
                           startPoint: .topLeading, endPoint: .bottomTrailing),
            in: .rect(cornerRadius: 24)
        )
    }

    @ViewBuilder private var status: some View {
        if player.usesTransparentUSB { Text("Transparent USB playback") }
        else if bypass { Text("Unavailable") }
        else if !enabled { Text("Off") }
        else if reduction == 0 { Text("Original vocals") }
        else if player.loadedSourcePath == nil { Text("On") }
        else if player.karaokeStem != nil {
            Label("AI vocal reduction", systemImage: "sparkles")
        } else if player.karaokeJob != nil {
            HStack(spacing: 6) {
                ProgressView().controlSize(.small).accessibilityHidden(true)
                Text("Stereo · Preparing AI")
            }
        } else {
            Label("Stereo reduction", systemImage: "waveform")
        }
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
