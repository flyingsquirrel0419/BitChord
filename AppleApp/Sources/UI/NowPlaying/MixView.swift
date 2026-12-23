import SwiftUI

struct MixView: View {
    @Environment(PlaybackController.self) private var controller
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if let plan = controller.pendingAutomixPlan, controller.automixEnabled {
                    Section("Now playing") {
                        Text(verbatim: controller.current?.title ?? "—").font(.headline)
                        if !plan.outgoingInfo.isEmpty { Text(verbatim: plan.outgoingInfo).monospacedDigit() }
                        if let window = controller.smartTransitionWindow {
                            // TransitionWindow is normalized to the outgoing duration.
                            let duration = max(controller.duration, 0.001)
                            let start = window.start * duration
                            let end = window.end * duration
                            VStack {
                                GeometryReader { geo in
                                    let scale = geo.size.width / CGFloat(duration)
                                    ZStack(alignment: .leading) {
                                        Capsule().fill(.secondary.opacity(0.15))
                                        Capsule().fill(.secondary.opacity(0.5))
                                            .frame(width: scale * CGFloat(min(duration, max(0, controller.position))))
                                        Capsule().fill(Color.accentColor)
                                            .frame(width: scale * CGFloat(max(0, end - start)))
                                            .offset(x: scale * CGFloat(start))
                                    }
                                }
                                .frame(height: 10)
                                .environment(\.layoutDirection, .leftToRight)
                                Text(verbatim: QueueEntry.formatDuration(start) + " → " + QueueEntry.formatDuration(end))
                                    .monospacedDigit()
                            }
                        }
                    }
                    Section("Next") {
                        Text(verbatim: controller.nextEntry?.title ?? "—").font(.headline)
                        if !plan.incomingInfo.isEmpty { Text(verbatim: plan.incomingInfo).monospacedDigit() }
                        if plan.keyClash { Label("Key clash", systemImage: "music.note") }
                    }
                    Section {
                        LabeledContent("AutoMix") { Text(verbatim: PlaybackController.tierName(plan)) }
                        LabeledContent("Blend duration") { Text(verbatim: String(format: "%.2f s", plan.fadeSeconds)) }
                        LabeledContent("Cue point") { Text(verbatim: QueueEntry.formatDuration(plan.cueSeconds)) }
                        LabeledContent("Playback") { Text(verbatim: String(format: "%.3f×", plan.playbackRate)) }
                    }
                } else {
                    if controller.smartMixInProgress {
                        Label("Playing", systemImage: "waveform")
                    } else {
                        Label("Idle", systemImage: "waveform")
                    }
                }
            }
            .navigationTitle("Mix View")
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}
