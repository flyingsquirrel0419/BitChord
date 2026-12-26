import SwiftUI
import BitChordShared

extension PlaybackController {
    var karaokeIndicator: KaraokePolicy.Indicator {
        KaraokePolicy.indicator(enabled: karaokeEnabled, bypass: karaokeBypassed, cooling: karaokeCooling,
                                failed: karaokeFailed, ready: karaokeReady, limited: karaokeLimited)
    }
}

extension KaraokePolicy.Indicator {
    var symbol: String {
        switch self {
        case .off: "mic"
        case .unavailable: "mic.slash"
        case .cooling: "thermometer.sun"
        case .preparing: "hourglass"
        case .failed: "exclamationmark.circle"
        case .limited: "gauge.with.dots.needle.33percent"
        case .ready: "mic.fill"
        }
    }

    var title: LocalizedStringKey {
        switch self {
        case .off: "Off"
        case .unavailable, .failed: "Unavailable"
        case .cooling: "Karaoke will start when your device cools down."
        case .preparing: "Preparing mix…"
        case .limited: "Four-part mixing paused to protect playback."
        case .ready: "On"
        }
    }

    var warning: Bool { self == .limited || self == .cooling || self == .failed }
}

struct KaraokePanel: View {
    @Environment(PlaybackController.self) private var player
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var confirmingRemoval = false

    private var stems: StemDownload { StemDownload.shared }
    private var models: AutomixModelStore { AutomixModelStore.shared }
    private var available: Bool { player.fourParts ? stems.installed : models.status(of: .vocals).isInstalled }
    private var enabled: Bool { player.karaokeEnabled }
    private var bypass: Bool { player.karaokeBypassed || player.current == nil }
    private var indicator: KaraokePolicy.Indicator { player.karaokeIndicator }
    private var original: Bool {
        player.vocalReduction == 0 && (!player.fourParts || player.backingLevels.allSatisfy { $0 == 1 })
    }

    var body: some View {
        NavigationStack {
            List {
                trackHeader
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                    .listRowSeparator(.hidden)
                Section {
                    mode
                    if available {
                        mix
                    } else {
                        download
                    }
                } footer: {
                    Text("AutoMix pauses while you sing. On-device separation may warm your device.")
                }
                tuning
                if stems.installed {
                    Button(role: .destructive) { confirmingRemoval = true } label: {
                        Label { removeTitle } icon: { Image(systemName: "trash") }
                    }
                    .confirmationDialog(Text("Remove") + Text(verbatim: " SCNet"),
                                        isPresented: $confirmingRemoval, titleVisibility: .visible) {
                        Button(role: .destructive) {
                            if player.fourParts { player.selectStemMode(false) }
                            stems.remove()
                        } label: { Text("Remove") }
                    }
                }
            }
            #if os(iOS)
            .listStyle(.insetGrouped)
            .contentMargins(.top, 12, for: .scrollContent)
            .listSectionSpacing(16)
            .navigationBarTitleDisplayMode(.inline)
            #else
            .listStyle(.inset)
            #endif
            .navigationTitle("Karaoke")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button { dismiss() } label: {
                        Label("Done", systemImage: "checkmark").labelStyle(.iconOnly)
                    }
                }
            }
        }
        #if os(iOS)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        #else
        .frame(minWidth: 400, minHeight: 640)
        #endif
    }

    private var removeTitle: Text { Text("Remove") + Text(verbatim: " SCNet") }

    private var trackHeader: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(spacing: 14))
        return layout {
            if let track = player.current {
                if !typeSize.isAccessibilitySize {
                    ArtworkView(entry: track, side: 68)
                        .frame(width: 68, height: 68)
                        .clipShape(.rect(cornerRadius: 12))
                        .shadow(color: .black.opacity(0.15), radius: 5, y: 3)
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: track.title).font(.headline)
                    Text(verbatim: track.artist).font(.subheadline).foregroundStyle(.secondary)
                }
                .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            } else {
                Label("Unavailable", systemImage: "music.note").foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Toggle("Karaoke", isOn: Binding(get: { enabled }, set: { player.setKaraokeEnabled($0) }))
                .labelsHidden().toggleStyle(.switch)
                .disabled(!enabled && (bypass || !available))
                .accessibilityLabel(Text("Karaoke"))
        }
        .padding(.horizontal, 4)
    }

    private var mode: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Karaoke", selection: Binding(get: { player.fourParts }, set: { player.selectStemMode($0) })) {
                Text("Vocals").tag(false)
                Text("Four parts").tag(true)
            }
            .labelsHidden()
            .accessibilityLabel(Text("Karaoke"))
            .modifier(MixPickerStyle(expanded: typeSize.isAccessibilitySize))
            if available || bypass { status }
        }
        .padding(.vertical, 6)
    }

    private struct MixPickerStyle: ViewModifier {
        let expanded: Bool
        @ViewBuilder func body(content: Content) -> some View {
            if expanded { content.pickerStyle(.menu) }
            else { content.pickerStyle(.segmented) }
        }
    }

    private var status: some View {
        HStack(spacing: 8) {
            if indicator == .preparing && !bypass {
                ProgressView().controlSize(.small)
            } else {
                Image(systemName: bypass ? "mic.slash" : indicator.symbol)
                    .foregroundStyle(indicator.warning ? Color.orange : Color.secondary)
                    .accessibilityHidden(true)
            }
            if bypass { Text("Unavailable") }
            else if indicator == .ready {
                Text(verbatim: player.fourParts ? "SCNet" : "Open-Unmix")
                if original { Text("Original mix") }
            } else {
                Text(indicator.title)
                if indicator == .failed {
                    Button("Retry") {
                        player.clearKaraoke()
                        player.refreshKaraoke()
                    }.buttonStyle(.bordered)
                }
            }
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var mix: some View {
        VStack(spacing: 8) {
            level("Vocals", icon: "mic.fill", value: 1 - player.vocalReduction) {
                player.updateVocalReduction(1 - $0)
            }
            if player.fourParts {
                part(0, "Drums", "drum.fill")
                part(1, "Bass", "waveform")
                part(2, "Instruments", "pianokeys")
            }
        }
        .padding(.vertical, 6)
        .disabled(!enabled || bypass)
        if enabled {
            Button {
                player.updateVocalReduction(0)
                for i in 0..<3 { player.updateBacking(i, level: 1) }
            } label: { Label("Original mix", systemImage: "arrow.counterclockwise") }
            .disabled(original || bypass)
        }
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

    private func part(_ index: Int, _ title: LocalizedStringKey, _ icon: String) -> some View {
        level(title, icon: icon, value: player.backingLevels[index]) {
            player.updateBacking(index, level: $0)
        }
    }

    private func level(_ title: LocalizedStringKey, icon: String, value: Double,
                       change: @escaping (Double) -> Void) -> some View {
        control(title, icon: icon,
                value: value.formatted(.percent.precision(.fractionLength(0)).locale(locale)),
                binding: Binding(get: { value }, set: change), range: 0...1, step: 0.01)
    }

    private var tuning: some View {
        Section {
            control("Pitch", icon: "music.note",
                    value: Int(player.pitchSemitones).formatted(.number.sign(strategy: .always(includingZero: false)).locale(locale)),
                    binding: Binding(get: { Double(player.pitchSemitones) }, set: { setPitch($0) }),
                    range: -12...12, step: 1)
            control("Speed", icon: "speedometer",
                    value: player.playbackRate.formatted(.number.precision(.fractionLength(2)).locale(locale)) + "×",
                    binding: Binding(get: { player.playbackRate }, set: { setSpeed($0) }),
                    range: 0.5...2, step: 0.05)
            if player.pitchSemitones != 0 || player.playbackRate != 1 {
                Button("Reset") { setPitch(0); setSpeed(1) }
            }
        }
        .disabled(player.karaokeBypassed)
    }

    private func control(_ title: LocalizedStringKey, icon: String, value: String,
                         binding: Binding<Double>, range: ClosedRange<Double>, step: Double) -> some View {
        VStack(spacing: 0) {
            ViewThatFits(in: .horizontal) {
                HStack {
                    Label(title, systemImage: icon).fixedSize()
                    Spacer()
                    readout(value)
                }
                VStack(alignment: .leading) {
                    Label(title, systemImage: icon)
                    readout(value)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(.subheadline.weight(.medium))
            .accessibilityHidden(true)
            Slider(value: binding, in: range, step: step)
                .tint(Theme.accent)
                .frame(minHeight: 44)
                .accessibilityLabel(Text(title))
                .accessibilityValue(Text(verbatim: value))
        }
    }

    private func readout(_ value: String) -> some View {
        Text(verbatim: value)
            .font(.system(.body, design: .rounded, weight: .semibold))
            .monospacedDigit().fixedSize()
            .contentTransition(reduceMotion ? .identity : .numericText())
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
