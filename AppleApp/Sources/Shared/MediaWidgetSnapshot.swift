import Foundation

/// One atomic record keeps the cover and controls on the same track.
struct MediaWidgetSnapshot: Codable, Equatable {
    static let kind = "BitChordMediaWidget"
    static let coverKind = "BitChordCoverWidget"
    static let controlsKind = "BitChordControlsWidget"
    static let lockKind = "BitChordLockTrackWidget"
    let title: String
    let artist: String
    let playing: Bool
    let canNext: Bool
    let canPrevious: Bool
    var artwork: Data?
    var upcoming: [String]? = nil

    // SideInstaller signs the host as <original>.<team> and keeps the
    // extension suffix. Both processes must derive the group from the host.
    static func groups(bundleID: String?, extensionTarget: Bool) -> [String] {
        var groups: [String] = []
        if var host = bundleID {
            if extensionTarget, host.hasSuffix(".widget") { host.removeLast(".widget".count) }
            if !host.isEmpty { groups.append("group." + host) }
        }
        let original = "group.app.bitchord.BitChord"
        if !groups.contains(original) { groups.append(original) }
        return groups
    }

    #if os(iOS)
    static var languageStore: UserDefaults? {
        let bundle = Bundle.main
        for group in groups(bundleID: bundle.bundleIdentifier, extensionTarget: bundle.bundleURL.pathExtension == "appex") {
            if FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) != nil {
                return UserDefaults(suiteName: group)
            }
        }
        return nil
    }

    static func file() -> URL? {
        let bundle = Bundle.main
        for group in groups(bundleID: bundle.bundleIdentifier, extensionTarget: bundle.bundleURL.pathExtension == "appex") {
            if let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) {
                return container.appendingPathComponent("media-widget.plist")
            }
        }
        return nil
    }
    #endif

    static func read(_ url: URL) -> Self? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? PropertyListDecoder().decode(Self.self, from: data)
    }

    func write(_ url: URL) throws {
        try PropertyListEncoder().encode(self).write(to: url, options: .atomic)
    }
}

#if os(iOS)
import AppIntents

/// AudioPlaybackIntent executes in the host, including when it was suspended.
struct WidgetTransportIntent: AudioPlaybackIntent {
    static var title: LocalizedStringResource = "BitChord Transport"
    static var isDiscoverable = false
    @Parameter(title: "Command") var command: String

    init() { command = "toggle" }
    init(command: String) { self.command = command }

    @MainActor
    func perform() async throws -> some IntentResult {
        #if !BITCHORD_WIDGET
        let services = AppServices.shared
        let player = services.controller
        if player.current == nil { await services.waitUntilReady() }
        guard player.current != nil else {
            PlaybackDebugLog.shared.record("widget transport rejected: no session")
            throw BitChordIntentError.nothingPlaying
        }
        switch command {
        case "toggle": player.togglePlayPause()
        case "next" where player.canPlayNext: player.next()
        case "previous" where player.canPlayPrevious: player.previous()
        default:
            PlaybackDebugLog.shared.record("widget transport rejected: unavailable")
            throw BitChordIntentError.refused(String(localized: "This control is unavailable."))
        }
        PlaybackDebugLog.shared.record("widget transport dispatched")
        #endif
        return .result()
    }
}
#endif
