import SwiftUI

struct QueueModeMenu: View {
    let controller: PlaybackController

    private var selected: PlaybackQueuePolicy.ModeAction {
        switch controller.repeatMode {
        case .one: return .one
        case .all: return .all
        case .off: return controller.autoplayEnabled ? .infinity : .off
        }
    }

    var body: some View {
        Menu {
            Picker("Playback Mode", selection: Binding(get: { selected }, set: { controller.applyMode($0) })) {
                Label("Repeat One", systemImage: "repeat.1").tag(PlaybackQueuePolicy.ModeAction.one)
                Label("Repeat Queue", systemImage: "repeat").tag(PlaybackQueuePolicy.ModeAction.all)
                Label("Infinite Play", systemImage: "infinity").tag(PlaybackQueuePolicy.ModeAction.infinity)
                Label("Off", systemImage: "stop.circle").tag(PlaybackQueuePolicy.ModeAction.off)
            }
            .pickerStyle(.inline)
        } label: {
            Image(systemName: selected == .infinity ? "infinity" : selected == .one ? "repeat.1" : "repeat")
                .font(.system(size: 19, weight: .semibold))
                .opacity(selected == .off ? 0.55 : 1)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .accessibilityLabel("Playback Mode")
        .accessibilityValue(selected == .infinity ? "Infinite Play" : selected == .one ? "Repeat One" : selected == .all ? "Repeat Queue" : "Off")
    }
}
