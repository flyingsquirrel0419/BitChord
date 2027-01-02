import SwiftUI
import BitChordShared
import UniformTypeIdentifiers
import AVKit
import CoreImage
import CoreImage.CIFilterBuiltins
#if os(iOS)
import UIKit
import AVFAudio
#else
import AppKit
#endif

/// Queue column. The current song stays in the compact player header when
/// there is no neighbouring player column (portrait); wide layouts already have
/// that information beside the queue, so they omit the duplicate header.
struct UpNextPane: View {
    @Environment(PlaybackController.self) private var controller
    @Environment(AuthController.self) private var auth

    var showsCurrentTrackHeader = true
    var onOpenLyrics: () -> Void = {}
    @State private var reorder: QueueRowDrag?
    @State private var hasScrolledOnce = false
    @AppStorage("show_queue_history") private var showQueueHistory = false

    /// The queue list, one layout on every platform: "Queue" with Clear, a
    /// "Now playing" section for the current track, "Up next" with drag
    /// handles left and remove buttons right, the AutoPlay section, and a
    /// Lyrics link at the foot. iPad and mac used to render a separate
    /// "Continue Playing" list (no sections, swipe-only delete); the two
    /// layouts disagreed about what a queue is, so there is one now.
    @ViewBuilder
    var body: some View {
        #if os(iOS)
        if controller.followsRoom {
            RoomQueue(room: .shared)
        } else {
            queueList
        }
        #else
        queueList
        #endif
    }

    private var queueList: some View {
        VStack(alignment: .leading, spacing: 12) {
            // The big current-track header (artwork, like, menu) only where
            // the artwork column is absent. iPad landscape and mac show all
            // of that on the left already; repeating it here doubles the
            // song, the like and the menu.
            if showsCurrentTrackHeader {
                queueHeader
            }
            HStack(alignment: .firstTextBaseline) {
                Text("Queue")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(.white)
                Spacer()
                #if os(iOS)
                if DirectListening.shared.ready { AddRoomMusic(room: .shared) }
                #endif
                if !manualUpcoming.isEmpty || !autoplayUpcoming.isEmpty {
                    Button("Clear") { controller.clearUpcoming() }
                        .buttonStyle(.plain)
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                }
            }
            .padding(.horizontal, 24)
            .id("queueTop")

            if controller.current == nil && manualUpcoming.isEmpty && autoplayUpcoming.isEmpty {
                Text("Nothing playing.")
                    .font(.callout)
                    .foregroundStyle(.white.opacity(0.55))
                    .padding(.top, 8)
                    .padding(.horizontal, 24)
                Spacer()
            } else {
                ScrollViewReader { proxy in
                    List {
                        if !historyRows.isEmpty {
                            Text("Previously Played")
                                .font(.headline.weight(.medium))
                                .foregroundStyle(.white.opacity(0.75))
                                .padding(.top, 12)
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                                .listRowInsets(EdgeInsets(top: 12, leading: 24, bottom: 6, trailing: 24))
                            ForEach(historyRows) { item in
                                historyQueueRow(item)
                            }
                        }
                        if controller.current != nil {
                            Text("Now playing")
                                .font(.headline.weight(.medium))
                                .foregroundStyle(.white.opacity(0.75))
                                .padding(.top, 12)
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                                .listRowInsets(EdgeInsets(top: 12, leading: 24, bottom: 6, trailing: 24))
                            currentQueueRow
                        }
                        if !manualUpcoming.isEmpty {
                            Text("Up next")
                                .font(.headline.weight(.medium))
                                .foregroundStyle(.white.opacity(0.75))
                                .padding(.top, 16)
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                                .listRowInsets(EdgeInsets(top: 16, leading: 24, bottom: 6, trailing: 24))
                            ForEach(manualUpcoming) { item in
                                queueListRow(item)
                            }
                            .onDelete { offsets in remove(offsets, rows: manualUpcoming) }
                        }
                        if controller.autoplayEnabled || !autoplayUpcoming.isEmpty {
                            HStack(spacing: 8) {
                                Image(.bchInfinity)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: 18, height: 18)
                                    .foregroundStyle(.white.opacity(0.75))
                                VStack(alignment: .leading, spacing: 1) {
                                    Text("AutoPlay")
                                        .font(.headline.weight(.medium))
                                        .foregroundStyle(.white)
                                    Text(autoplayUpcoming.isEmpty
                                         ? "Similar music will keep playing"
                                         : "Similar music, selected to play next")
                                        .font(.callout)
                                        .foregroundStyle(.white.opacity(0.55))
                                }
                            }
                            .padding(.vertical, 14)
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: 14, leading: 24, bottom: 14, trailing: 24))
                            if !autoplayUpcoming.isEmpty {
                                ForEach(autoplayUpcoming) { item in
                                    queueListRow(item)
                                }
                                .onDelete { offsets in remove(offsets, rows: autoplayUpcoming) }
                            }
                        }
                        Button {
                            Haptics.play(.expand)
                            onOpenLyrics()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "music.note")
                                    .font(.body.weight(.medium))
                                Text("Lyrics")
                                    .font(.headline.weight(.medium))
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                            }
                            .foregroundStyle(.white)
                            .padding(.vertical, 10)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 10, leading: 24, bottom: 10, trailing: 24))
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .mask(
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0),
                                .init(color: .black, location: 0.04),
                                .init(color: .black, location: 0.96),
                                .init(color: .clear, location: 1),
                            ],
                            startPoint: .top, endPoint: .bottom
                        )
                    )
                    .animation(.easeOut(duration: 0.2), value: queueSignature)
                    .onChange(of: controller.playingIndex) { _, _ in
                        if hasScrolledOnce {
                            withAnimation {
                                proxy.scrollTo("nowPlaying", anchor: .top)
                            }
                        } else {
                            proxy.scrollTo("nowPlaying", anchor: .top)
                            hasScrolledOnce = true
                        }
                    }
                    .onAppear {
                        guard showQueueHistory else { return }
                        Task { @MainActor in
                            await Task.yield()
                            proxy.scrollTo("nowPlaying", anchor: .top)
                            hasScrolledOnce = true
                        }
                    }
                    .onChange(of: showQueueHistory) { _, enabled in
                        guard enabled else { return }
                        withAnimation { proxy.scrollTo("nowPlaying", anchor: .top) }
                    }
                }
            }
        }
        .padding(.top, 8)
    }

    private var currentQueueRow: some View {
        Button {
            let at = controller.playingIndex
            if controller.queue.indices.contains(at) {
                controller.playQueueItem(at: at)
            }
        } label: {
            HStack(spacing: 12) {
                ArtworkView(entry: controller.current, side: 40)
                    .clipShape(.rect(cornerRadius: 6, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(controller.current?.title ?? "")
                        .font(.body.weight(.medium))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    ArtistCreditText(
                        credit: controller.current?.artist ?? "",
                        artistId: controller.current?.artistId,
                        font: .caption,
                        color: .white.opacity(0.65)
                    )
                }
                Spacer(minLength: 0)
                Image(systemName: "waveform")
                    .font(.body.weight(.medium))
                    .foregroundStyle(.white)
                    .accessibilityLabel("Now playing")
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .id("nowPlaying")
    }

    private var historyRows: [QueueRow] {
        guard showQueueHistory, controller.playingIndex > 0 else { return [] }
        return (0..<min(controller.playingIndex, controller.queue.count)).map { index in
            QueueRow(index: index, entry: controller.queue[index])
        }
    }

    private func historyQueueRow(_ item: QueueRow) -> some View {
        Button {
            controller.playQueueItem(at: item.index)
        } label: {
            HStack(spacing: 12) {
                ArtworkView(entry: item.entry, side: 44)
                    .clipShape(.rect(cornerRadius: 6, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.entry.title)
                        .font(.body.weight(.medium))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(item.entry.artist)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.65))
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: "arrow.counterclockwise")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white.opacity(0.55))
                    .accessibilityHidden(true)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Play \(item.entry.title), previously played")
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .listRowInsets(EdgeInsets(top: 6, leading: 24, bottom: 6, trailing: 20))
    }

    // Native row reordering also starts a drag on the title, competing with the transition hold.
    private func queueListRow(_ item: QueueRow) -> some View {
        HStack(spacing: 0) {
            QueueSongButton(item: item) { destination in
                moveRow(from: item.index, to: destination)
            }
            .onDrag {
                reorder = QueueRowDrag(index: item.index, revision: controller.roomQueueRevision)
                let provider = NSItemProvider()
                provider.registerDataRepresentation(forTypeIdentifier: QueueReorderDelegate.type.identifier,
                                                    visibility: .ownProcess) { completion in
                    completion(Data([1]), nil)
                    return nil
                }
                return provider
            }
            Button {
                controller.removeFromQueue(at: item.index)
            } label: {
                Image(systemName: "xmark")
                    .font(.body.weight(.medium))
                    .foregroundStyle(.white.opacity(0.55))
                    .frame(width: 32, height: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove \(item.entry.title) from queue")
        }
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 20))
        .onDrop(of: [QueueReorderDelegate.type], delegate: QueueReorderDelegate(entered: {
            guard let drag = reorder, drag.revision == controller.roomQueueRevision,
                  moveRow(from: drag.index, to: item.index) else { return }
            // Each live move changes both the source slot and the queue revision.
            reorder = QueueRowDrag(index: item.index, revision: controller.roomQueueRevision)
        }, ended: { reorder = nil }))
    }

    @discardableResult
    private func moveRow(from: Int, to: Int) -> Bool {
        guard QueueRowDrag.canMove(from: from, to: to, playing: controller.playingIndex,
                                      autoplay: autoplayStart, count: controller.queue.count) else { return false }
        controller.moveQueueItem(from: from, to: to)
        return true
    }

    private var autoplayStart: Int { controller.autoplaySectionStart }

    /// Upcoming manual rows — never includes AutoPlay, never the playing track.
    private var manualUpcoming: [QueueRow] {
        rows(in: controller.firstMovableQueueIndex..<autoplayStart)
    }

    private var autoplayUpcoming: [QueueRow] {
        rows(in: autoplayStart..<controller.queue.count)
    }

    private func rows(in range: Range<Int>) -> [QueueRow] {
        guard range.lowerBound < range.upperBound else { return [] }
        return range.compactMap { index in
            guard controller.queue.indices.contains(index) else { return nil }
            return QueueRow(index: index, entry: controller.queue[index])
        }
    }

    private var queueHeader: some View {
        HStack(spacing: 12) {
            ArtworkView(entry: controller.current, side: 56)
                .clipShape(.rect(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(controller.current?.title ?? "Nothing playing")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(controller.current?.artist ?? "")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.68))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if auth.signedIn, controller.current?.videoId != nil {
                GlassCircleButton(
                    icon: controller.isLiked ? .bchHeartFilled : .bchHeart,
                    label: controller.isLiked ? "Remove Like" : "Like"
                ) { controller.toggleLike() }
            }
            Menu {
                if let current = controller.current {
                    SongActionButtons(entry: current, showSleepTimer: true, showDebugLog: true)
                }
            } label: {
                Image(systemName: "ellipsis")
                    .scaledFont(size: 13, weight: .semibold)
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(.white.opacity(0.14), in: Circle())
            }
            .buttonStyle(.plain)
            .help("More")
            .accessibilityLabel("More")
        }
        .padding(.horizontal, 24)
    }

    /// What the row-motion animation tracks: every move changes it, nothing
    /// else does.
    private var queueSignature: String {
        (manualUpcoming.map(\.id) + autoplayUpcoming.map(\.id)).joined(separator: "|")
    }

    private func remove(_ offsets: IndexSet, rows: [QueueRow]) {
        let indices = IndexSet(offsets.compactMap { rows.indices.contains($0) ? rows[$0].index : nil })
        controller.removeFromQueue(at: indices)
    }
}

/// The row registers a process-local marker. Never accept arbitrary text drops.
private struct QueueReorderDelegate: DropDelegate {
    static let type = UTType(exportedAs: "app.bitchord.queue-row", conformingTo: .data)
    let entered: () -> Void
    let ended: () -> Void

    func dropEntered(info: DropInfo) { entered() }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }
    func performDrop(info: DropInfo) -> Bool {
        ended()
        return true
    }
}

private struct QueueRow: Identifiable {
    let index: Int
    let entry: QueueEntry
    var id: String { "\(index)-\(entry.id)" }
}

private struct QueueSongButton: View {
    @Environment(PlaybackController.self) private var controller
    let item: QueueRow
    let move: (Int) -> Void
    @State private var target: Target?

    private struct Target: Identifiable {
        let id: UUID
        let index: Int
        let from: String
        let to: String
        let mode: QueueBoundary.Mode
    }

    private var song: some View {
        HStack(spacing: 0) {
            Image(systemName: "line.3.horizontal")
                .font(.body.weight(.medium))
                .foregroundStyle(.white.opacity(0.4))
                .frame(width: 44, height: 44)
                .contentShape(.rect)
                .accessibilityLabel("Reorder")
                .accessibilityValue(Text(verbatim: item.entry.title))
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: move(item.index + 1)
                    case .decrement: move(item.index - 1)
                    @unknown default: break
                    }
                }
            Button {
                controller.playQueueItem(at: item.index)
            } label: {
                HStack(spacing: 12) {
                    ArtworkView(entry: item.entry, side: 44)
                        .clipShape(.rect(cornerRadius: 6, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.entry.title)
                            .font(.body.weight(.medium))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(item.entry.artist)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.65))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
        .contentShape(.rect)
    }

    var body: some View {
        if item.index > controller.playingIndex && !controller.bitPerfectOutput {
            // Keep the system menu and drag interaction on the same surface.
            // A separate long-press recognizer would present a popover during lift.
            let selection = currentTarget
            song
                .contextMenu {
                    if let selection {
                        Section {
                            transitionOption(.automatic, "Use playback settings", selection)
                            transitionOption(.finish, "Let song finish", selection)
                            durations("Crossfade", QueueBoundary.Mode.crossfades, selection)
                            durations("Silent gap", QueueBoundary.Mode.silentGaps, selection)
                        } header: {
                            Text(verbatim: "\(selection.from) → \(selection.to)")
                        }
                    }
                }
                .accessibilityAction(named: Text("Song transition")) { target = currentTarget }
                .popover(item: $target) { selection in
                    QueueTransitionMenu(from: selection.from, to: selection.to, mode: selection.mode) { mode in
                        target = nil
                        controller.chooseTransition(mode, before: selection.index, revision: selection.id)
                    }
                    #if os(iOS)
                    .presentationCompactAdaptation(.popover)
                    #endif
                }
                .onChange(of: controller.roomQueueRevision) { _, revision in
                    if let target, target.id != revision { self.target = nil }
                }
        } else {
            song
        }
    }

    private func transitionOption(_ mode: QueueBoundary.Mode, _ label: LocalizedStringKey, _ selection: Target) -> some View {
        Button {
            controller.chooseTransition(mode, before: selection.index, revision: selection.id)
        } label: {
            if selection.mode == mode { Label(label, systemImage: "checkmark") }
            else { Text(label) }
        }
    }

    private func durations(_ label: LocalizedStringKey, _ modes: [QueueBoundary.Mode], _ selection: Target) -> some View {
        Menu {
            ForEach(modes, id: \.self) { mode in
                Button {
                    controller.chooseTransition(mode, before: selection.index, revision: selection.id)
                } label: {
                    duration(mode)
                    if mode == selection.mode { Image(systemName: "checkmark") }
                }
            }
        } label: {
            Text(label)
            if modes.contains(selection.mode) { Image(systemName: "checkmark") }
        }
    }

    private func duration(_ mode: QueueBoundary.Mode) -> Text {
        Text(Duration.seconds(Int(mode.fade ?? mode.gap ?? 0)),
             format: .units(allowed: [.seconds], width: .abbreviated))
    }

    private var currentTarget: Target? {
        let index = item.index
        guard index > controller.playingIndex, index > 0, controller.queue.indices.contains(index),
              controller.queue[index].id == item.entry.id else { return nil }
        return Target(id: controller.roomQueueRevision, index: index,
                        from: controller.queue[index - 1].title, to: item.entry.title,
                        mode: controller.queue.transition(before: index))
    }
}

private struct QueueTransitionMenu: View {
    typealias Mode = QueueBoundary.Mode
    let from: String
    let to: String
    let mode: Mode
    let choose: (Mode) -> Void
    @State private var expanded: GroupKind?
    @Environment(\.dynamicTypeSize) private var typeSize

    private enum GroupKind {
        case fade, gap
    }

    var body: some View {
        ViewThatFits(in: .vertical) {
            choices
            ScrollView { choices }
        }
        .frame(width: 288)
        .padding(12)
    }

    private var choices: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Song transition").font(.headline).accessibilityAddTraits(.isHeader)
                HStack(spacing: 6) {
                    Text(from)
                    Image(systemName: "arrow.forward")
                    Text(to)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
            .padding(8)
            Divider()
            option(.automatic, "Use playback settings", "slider.horizontal.3")
            option(.finish, "Let song finish", "play.end")
            Divider()
            times(.fade, "Crossfade", "waveform")
            times(.gap, "Silent gap", "pause")
        }
        .font(.subheadline)
        .buttonStyle(.plain)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func option(_ value: Mode, _ title: LocalizedStringKey, _ symbol: String) -> some View {
        Button { choose(value) } label: {
            HStack {
                Image(systemName: symbol).frame(width: 24)
                Text(title)
                Spacer(minLength: 4)
                if mode == value { Image(systemName: "checkmark").foregroundStyle(.tint) }
            }
            .padding(.horizontal, 6)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .accessibilityAddTraits(mode == value ? .isSelected : [])
    }

    @ViewBuilder
    private func times(_ group: GroupKind, _ title: LocalizedStringKey, _ symbol: String) -> some View {
        let options = group == .fade ? Mode.crossfades : Mode.silentGaps
        let isOpen = expanded == group
        Button {
            expanded = isOpen ? nil : group
        } label: {
            HStack {
                Image(systemName: symbol).frame(width: 24)
                Text(title)
                Spacer(minLength: 4)
                if options.contains(mode) { duration(mode).foregroundStyle(.tint) }
                Image(systemName: isOpen ? "chevron.up" : "chevron.down")
                    .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 6)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .accessibilityAddTraits(options.contains(mode) ? .isSelected : [])
        if isOpen {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout())
            layout {
                ForEach(options, id: \.self) { choice in
                    Button { choose(choice) } label: {
                        duration(choice)
                            .font(.subheadline.weight(.medium))
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(mode == choice ? Color.accentColor.opacity(0.2) : Color.secondary.opacity(0.1), in: Capsule())
                    }
                    .accessibilityAddTraits(mode == choice ? .isSelected : [])
                }
            }
            .padding(.bottom, 6)
        }
    }

    private func duration(_ choice: Mode) -> Text {
        Text(Duration.seconds(Int(choice.fade ?? choice.gap ?? 0)),
             format: .units(allowed: [.seconds], width: .abbreviated))
    }
}
