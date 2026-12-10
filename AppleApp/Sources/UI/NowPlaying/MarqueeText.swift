import SwiftUI

/// One line that crawls in place, only when it is too long for its width.
///
/// Upstream's `MarqueeText`: idle text never moves. A line that would need an
/// ellipsis slides to its end and back, without showing a second copy. A pass
/// waits `startDelay`, crawls at 26 points a second, then rests five seconds.
/// The line fades out at its end while it overflows, and at its start while it
/// is away from its resting place.
///
/// A timeline marks only where each pass starts and ends; the crawl between is
/// one linear animation per direction, avoiding per-frame CPU redraws. Links in
/// the content remain tappable at their visible position.
struct Marquee<Content: View>: View {
    var enabled = true
    var startDelay: Double = 0.5
    var onOverflowChange: (Bool) -> Void = { _ in }
    @ViewBuilder var content: Content

    @State private var contentWidth: CGFloat = 0
    @State private var boxWidth: CGFloat = 0
    @State private var anchor = Date()

    private static var speed: CGFloat { 26 }
    private static var rest: Double { 5 }
    private static var fade: CGFloat { 20 }

    private var overflowing: Bool { boxWidth > 0 && contentWidth > boxWidth + 0.5 }
    private var crawls: Bool { enabled && overflowing }
    private var travel: CGFloat { max(0, contentWidth - boxWidth) }
    private var passDuration: Double { max(0.4, Double(travel / Self.speed)) }

    var body: some View {
        content
            .fixedSize()
            .hidden()
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { contentWidth = $0 }
            // minWidth 0: without it the frame never goes below its child, so
            // the full-length line widened the whole player column.
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { boxWidth = $0 }
            .overlay(alignment: .leading) {
                TimelineView(MarqueeSchedule(
                    anchor: anchor, startDelay: max(0.5, startDelay), pass: passDuration,
                    rest: Self.rest, paused: !crawls
                )) { context in
                    let phase = crawls ? phase(at: context.date) : (0, 0.0)
                    content.fixedSize()
                    .offset(x: phase.0 == 1 ? -travel : 0)
                    .animation(phase.0 == 0 ? nil : .linear(duration: phase.1), value: phase.0)
                    .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                    .mask(fadeMask(away: phase.0 == 1))
                }
            }
            .clipped()
            .onChange(of: crawls, initial: true) { _, now in
                anchor = Date()
                onOverflowChange(now)
            }
            .onChange(of: contentWidth) { anchor = Date() }
    }

    /// Motion phase and seconds left in that phase.
    private func phase(at date: Date) -> (Int, Double) {
        let elapsed = date.timeIntervalSince(anchor) - max(0.5, startDelay)
        guard elapsed >= 0 else { return (0, 0) }
        let cycle = passDuration * 2 + Self.rest
        let within = elapsed.truncatingRemainder(dividingBy: cycle)
        if within < passDuration { return (1, passDuration - within) }
        if within < passDuration * 2 { return (2, passDuration * 2 - within) }
        return (0, 0)
    }

    @ViewBuilder
    private func fadeMask(away: Bool) -> some View {
        if overflowing {
            HStack(spacing: 0) {
                LinearGradient(colors: [.black.opacity(away ? 0 : 1), .black], startPoint: .leading, endPoint: .trailing)
                    .frame(width: Self.fade)
                    .animation(.easeInOut(duration: 0.3), value: away)
                Rectangle()
                LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: Self.fade)
            }
        } else {
            Rectangle()
        }
    }
}

/// A marquee's timeline: one entry where each pass starts and one where it
/// ends. The crawl between them is an animation, not frames of this schedule.
private struct MarqueeSchedule: TimelineSchedule {
    var anchor: Date
    var startDelay: Double
    var pass: Double
    var rest: Double
    var paused: Bool

    func entries(from startDate: Date, mode: TimelineScheduleMode) -> AnyIterator<Date> {
        if paused {
            var sent = false
            return AnyIterator {
                defer { sent = true }
                return sent ? nil : startDate
            }
        }
        let origin = anchor.addingTimeInterval(startDelay)
        let cycle = pass * 2 + rest
        var next: Date? = startDate
        return AnyIterator {
            guard let current = next else { return nil }
            let elapsed = current.timeIntervalSince(origin)
            if elapsed < 0 {
                next = origin
            } else {
                let within = elapsed.truncatingRemainder(dividingBy: cycle)
                // Just past the boundary, so the entry reads as the new state.
                let boundary = within < pass ? pass : (within < pass * 2 ? pass * 2 : cycle)
                next = current.addingTimeInterval(boundary - within + 0.001)
            }
            return current
        }
    }
}

/// The explicit mark before a title, in the artist line's colour.
struct ExplicitMark: View {
    var color: Color

    var body: some View {
        Image(systemName: "e.square.fill")
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(color)
            .accessibilityLabel("Explicit")
    }
}
