import Foundation

/// The idle timer belongs to the entire application. Dismissing one player
/// must not re-enable auto-lock while another window still needs it.
struct PlayerWakeRequests {
    private var players: Set<UUID> = []
    private var previous = false

    mutating func update(_ id: UUID, awake: Bool, current: Bool) -> Bool? {
        if awake {
            guard players.insert(id).inserted, players.count == 1 else { return nil }
            previous = current
            return true
        }
        guard players.remove(id) != nil, players.isEmpty else { return nil }
        return previous
    }
}

#if os(iOS)
import SwiftUI
import UIKit

@MainActor
struct PlayerIdleTimer: ViewModifier {
    let playing: Bool
    @Environment(\.scenePhase) private var phase
    @AppStorage("keep_player_awake") private var enabled = false
    @State private var id = UUID()
    @State private var visible = false
    private static var requests = PlayerWakeRequests()

    private var awake: Bool { visible && enabled && playing && phase == .active }

    func body(content: Content) -> some View {
        content
            .onAppear {
                visible = true
                update(awake)
            }
            .onChange(of: awake) { _, value in update(value) }
            .onDisappear {
                visible = false
                update(false)
            }
    }

    private func update(_ value: Bool) {
        let app = UIApplication.shared
        if let disabled = Self.requests.update(id, awake: value, current: app.isIdleTimerDisabled) {
            app.isIdleTimerDisabled = disabled
        }
    }
}
#endif
