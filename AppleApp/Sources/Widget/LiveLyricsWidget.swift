import ActivityKit
import SwiftUI
import UIKit
import WidgetKit

struct LiveLyricsWidget: Widget {
    private let link = URL(string: "bitchord://open-player?screen=lyrics")

    // Match the album palette without repeating the Now Playing artwork.
    private func backgroundTint(_ state: LiveLyricsState) -> Color {
        let base = Color(red: 0.07, green: 0.08, blue: 0.12)
        guard state.tint, let data = state.cover, let image = UIImage(data: data)?.cgImage,
              let ctx = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8,
                  bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let pixel = ctx.data?.assumingMemoryBound(to: UInt8.self) else { return base }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return Color(red: Double(pixel[0]) / 850, green: Double(pixel[1]) / 850,
                     blue: Double(pixel[2]) / 850)
    }

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LiveLyricsAttributes.self) { context in
            let state = context.state
            VStack(alignment: .leading, spacing: 8) {
                LiveLines(state: state, stale: context.isStale)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let interval = state.progress, !context.isStale {
                    ProgressView(timerInterval: interval, countsDown: false)
                        .labelsHidden().tint(.white).frame(height: 4).clipped()
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(.white)
            .background {
                if state.tint && state.cover != nil {
                    LinearGradient(colors: [.clear, .black.opacity(0.46)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                }
            }
            .activityBackgroundTint(backgroundTint(state))
            .activitySystemActionForegroundColor(.white)
            .widgetURL(link)
        } dynamicIsland: { context in
            let state = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    LyricsCover(state: state, side: 32)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    LyricsSignal(playing: state.playing && !context.isStale)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(state.title).font(.subheadline.bold()).lineLimit(1)
                        .offset(y: -4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    LiveLines(state: state, stale: context.isStale)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 6)
                }
            } compactLeading: {
                LyricsCover(state: state, side: 20)
            } compactTrailing: {
                LyricsSignal(playing: state.playing && !context.isStale)
            } minimal: {
                LyricsSignal(playing: state.playing && !context.isStale)
            }
            .widgetURL(link)
        }
    }
}

private struct LyricsSignal: View {
    let playing: Bool
    var body: some View {
        Image(systemName: playing ? "waveform" : "pause.fill")
            .foregroundStyle(.mint)
            .accessibilityLabel(playing ? "Playing" : "Paused")
    }
}

private struct LyricsCover: View {
    let state: LiveLyricsState
    let side: CGFloat
    var body: some View {
        Group {
            if let data = state.cover, let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "music.note").foregroundStyle(.mint)
            }
        }
        .frame(width: side, height: side)
        .clipShape(.rect(cornerRadius: side / 4))
        .accessibilityHidden(true)
    }
}

private struct LiveLines: View {
    let state: LiveLyricsState
    let stale: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var placement: HorizontalAlignment {
        switch state.style?.alignment {
        case 1: .center
        case 2: .trailing
        default: .leading
        }
    }
    private var emphasis: Color {
        switch state.style?.color {
        case 1: Color(red: 0.64, green: 1, blue: 0.87)
        case 2: Color(red: 1, green: 0.88, blue: 0.59)
        default: .white
        }
    }
    private var lineFont: Font {
        switch state.style?.size {
        case -1: .subheadline.bold()
        case 1: .title3.bold()
        default: .headline
        }
    }
    var body: some View {
        VStack(alignment: placement, spacing: 3) {
            if stale {
                Text("Open BitChord to refresh lyrics").widgetLanguage().font(.subheadline)
            } else {
                VStack(alignment: placement, spacing: 3) {
                    (state.line.map { Text(verbatim: $0) } ?? (state.playing ? Text(verbatim: "♪") : Text("Paused"))).widgetLanguage()
                        .font(lineFont).foregroundStyle(emphasis).lineLimit(2).minimumScaleFactor(0.8)
                    if let translation = state.translation {
                        Text(translation).font(.subheadline).lineLimit(1).foregroundStyle(.mint)
                    }
                    if let next = state.next {
                        Text(next).font(.subheadline).lineLimit(1).foregroundStyle(.white.opacity(0.72))
                    }
                }
                .multilineTextAlignment(placement == .center ? .center : placement == .trailing ? .trailing : .leading)
                .frame(maxWidth: .infinity, alignment: Alignment(horizontal: placement, vertical: .center))
                .id(state.row)
                .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.38), value: state.row)
        .clipped()
        .privacySensitive()
    }
}
