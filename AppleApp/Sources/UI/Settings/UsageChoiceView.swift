#if os(iOS)
import SwiftUI

struct UsageChoiceView: View {
    var prompt = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    private let sharing = UsageSharing.shared

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                Image(.bchLogo)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 64, height: 44)
                    .foregroundStyle(.white)
                    .padding(19)
                    .background(
                        LinearGradient(colors: [Color(red: 0.98, green: 0.36, blue: 0.45),
                                                Color(red: 0.98, green: 0.14, blue: 0.23)],
                                       startPoint: .top, endPoint: .bottom),
                        in: .rect(cornerRadius: 24, style: .continuous)
                    )
                    .shadow(color: .red.opacity(0.23), radius: 16, y: 7)
                    .accessibilityHidden(true)
                VStack(spacing: 10) {
                    Text("Usage statistics")
                        .font(.title.bold())
                        .accessibilityAddTraits(.isHeader)
                    Text("Help improve BitChord with one daily report. No songs, accounts or logs.")
                        .foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

                VStack(alignment: .leading, spacing: 20) {
                    detail("iphone", "App version, build number and channel, iOS, device type, first participation and weekly returns.")
                    detail("slider.horizontal.3", "AutoMix, Live Lyrics, add-ons, quality settings and yesterday’s playback time range.")
                    detail("lock.shield", "Random IDs expire after 2, 8 and 32 days. We keep totals, not IP addresses. Turn sharing off in Settings.")
                    detail("arrow.triangle.2.circlepath", "ID rotation never counts as a new participant. Reinstalling or opting in again can.")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if !prompt || typeSize.isAccessibilitySize { controls }
            }
            .frame(maxWidth: 500)
            .padding(.horizontal, 24)
            .padding(.vertical, 32)
            .frame(maxWidth: .infinity)
        }
        .background {
            RadialGradient(colors: [.red.opacity(0.15), .clear], center: .top,
                           startRadius: 0, endRadius: 420).ignoresSafeArea()
        }
        .safeAreaInset(edge: .bottom) {
            if prompt && !typeSize.isAccessibilitySize {
                controls
                    .frame(maxWidth: 500)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity)
                    .background(.regularMaterial)
            }
        }
        .interactiveDismissDisabled(prompt)
    }

    private func detail(_ symbol: String, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Image(systemName: symbol)
                .foregroundStyle(.tint)
                .font(.title3.weight(.semibold))
                .frame(width: 28)
                .accessibilityHidden(true)
            Text(text).font(.subheadline).fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var controls: some View {
        if prompt {
            VStack(spacing: 10) {
                Button {
                    sharing.setEnabled(true)
                    dismiss()
                } label: {
                    Text("Share usage statistics").frame(maxWidth: .infinity, minHeight: 30)
                }
                .buttonStyle(.borderedProminent)
                Button {
                    sharing.setEnabled(false)
                    dismiss()
                } label: {
                    Text("Don’t share").frame(maxWidth: .infinity, minHeight: 30)
                }
                .buttonStyle(.bordered)
            }
            .font(.headline)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
        } else {
            Divider()
            Toggle("Share usage statistics", isOn: Binding(
                get: { sharing.choice?.enabled == true },
                set: { sharing.setEnabled($0) }
            ))
            .font(.headline)
        }
    }
}

struct UsagePrompt: ViewModifier {
    @Environment(\.scenePhase) private var phase
    @AppStorage(OnboardingView.doneKey) private var onboarded = false
    @State private var presented = false
    func body(content: Content) -> some View {
        content
            .task(id: phase == .active && (onboarded || UsageSharing.shared.choice != nil)) {
                guard phase == .active else { return }
                guard UsageSharing.shared.choice == nil else {
                    UsageSharing.shared.active()
                    return
                }
                guard onboarded else { return }
                do { try await Task.sleep(for: .seconds(3)) } catch { return }
                if UsageSharing.shared.choice == nil { presented = true }
            }
            .sheet(isPresented: $presented) { UsageChoiceView(prompt: true) }
    }
}
#endif
