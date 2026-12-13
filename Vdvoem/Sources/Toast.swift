import SwiftUI

// MARK: - Тосты и скелетоны (по мотивам transitions.dev)

struct ToastItem: Identifiable, Equatable {
    let id = UUID()
    let text: String
    let symbol: String
}

@MainActor
final class Toasts: ObservableObject {
    static let shared = Toasts()
    @Published var item: ToastItem?

    func show(_ text: String, symbol: String = "checkmark.circle.fill") {
        let it = ToastItem(text: text, symbol: symbol)
        withAnimation(Motion.spring) { item = it }
        if UIAccessibility.isVoiceOverRunning {
            UIAccessibility.post(notification: .announcement, argument: text)
        }
        Task {
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            if item?.id == it.id { withAnimation(Motion.spring) { item = nil } }
        }
    }
}

struct ToastHost: View {
    @Environment(\.accessibilityReduceMotion) private var reduced
    @ObservedObject private var toasts = Toasts.shared

    var body: some View {
        VStack {
            if let i = toasts.item {
                HStack(spacing: 8) {
                    Image(systemName: i.symbol).foregroundStyle(Pal.meText).accessibilityHidden(true)
                    Text(i.text).font(.subheadline.weight(.semibold))
                }
                .padding(.horizontal, 16).padding(.vertical, 11)
                .background(Pal.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
                .padding(.horizontal, 16)
                .frame(maxWidth: 540)
                .id(i.id)
                .transition(reduced ? .opacity : .move(edge: .top).combined(with: .opacity))
            }
            Spacer()
        }
        .padding(.top, 8)
        .allowsHitTesting(false)
    }
}

/// Серая заглушка с бегущим бликом — пока грузится картинка.
struct SkeletonBox: View {
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.screenActive) private var active
    @State private var on = false

    var body: some View {
        Rectangle()
            .fill(Color.gray.opacity(0.14))
            .overlay(
                GeometryReader { g in
                    LinearGradient(colors: [.clear, Color.white.opacity(0.35), .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: g.size.width * 0.6)
                        .offset(x: on ? g.size.width : -g.size.width * 0.6)
                }
                .clipped()
            )
            .onChange(of: active && !reduced, initial: true) { _, enabled in
                on = false
                if enabled {
                    withAnimation(.linear(duration: 1.2).repeatForever(autoreverses: false)) { on = true }
                }
            }
    }
}
