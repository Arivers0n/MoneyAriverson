import SwiftUI
import UIKit

// Набор «живых» элементов. Идеи — с сайтов transitions.dev, Devigner UI, Ovio, Notchset, Mewo:
// двигаем только положение и прозрачность (дёшево для GPU), нажатия «пружинят», опасное подтверждается удержанием.

// MARK: - Тряска при ошибке

struct ShakeEffect: GeometryEffect {
    var travel: CGFloat = 9
    var shakes: CGFloat = 3
    var progress: CGFloat
    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }
    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: travel * sin(progress * .pi * shakes * 2) * (1 - progress), y: 0))
    }
}

extension View {
    /// Тряска при ошибке: увеличьте `trigger`, чтобы встряхнуть.
    func shake(_ trigger: Int) -> some View {
        modifier(ShakeModifier(trigger: trigger))
    }
}

private struct ShakeModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduced
    let trigger: Int
    @State private var p: CGFloat = 0
    func body(content: Content) -> some View {
        content.modifier(ShakeEffect(progress: p))
            .onChange(of: trigger) { _, _ in
                p = 0
                if !reduced { withAnimation(.linear(duration: 0.42)) { p = 1 } }
                UINotificationFeedbackGenerator().notificationOccurred(.error)
            }
    }
}

// MARK: - Удержать для подтверждения

/// Кнопка опасного действия: палец нужно подержать, кольцо заполняется, потом действие выполняется.
struct HoldToConfirm: View {
    @EnvironmentObject var store: Store
    let title: String
    var hold: Double = 0.9
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var progress: CGFloat = 0
    @State private var pressing = false
    @State private var confirm = false

    var body: some View {
        VStack(spacing: 4) {
            Text(pressing ? "Держите…" : title).font(.headline)
            Text("Нажмите и удерживайте").font(.footnote)
        }
        .multilineTextAlignment(.center)
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 56)
        .foregroundStyle(Pal.ink)
        .background {
            let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
            shape.fill(Color.red.opacity(0.10))
            GeometryReader { proxy in
                Rectangle().fill(Color.red.opacity(0.20))
                    .frame(width: max(0, proxy.size.width * progress))
            }
            .clipShape(shape)
        }
        .contentShape(Rectangle())
        .onLongPressGesture(minimumDuration: hold, maximumDistance: 28, pressing: { pressed in
            pressing = pressed
            if pressed && store.p.haptics { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
            withAnimation(reduced ? nil : .linear(duration: pressed ? hold : 0.16)) {
                progress = pressed ? 1 : 0
            }
        }, perform: { confirm = true })
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Потребуется подтверждение")
        .accessibilityAction { confirm = true }
        .confirmationDialog(title + "?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Сбросить", role: .destructive) { action() }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("Локальные записи и настройки могут быть потеряны. Это действие нельзя отменить.")
        }
    }
}

/// Маленькая корзинка с кольцом: удалить можно только удержанием.
struct HoldTrash: View {
    @State private var confirm = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    let action: () -> Void
    var hold: Double = 0.7
    @State private var progress: CGFloat = 0
    @State private var pressing = false

    var body: some View {
        ZStack {
            Circle().stroke(Color.secondary.opacity(0.25), lineWidth: 2.5)
            Circle().trim(from: 0, to: progress).stroke(Color.red, style: StrokeStyle(lineWidth: 2.5, lineCap: .round)).rotationEffect(.degrees(-90))
            Image(systemName: "trash").font(.system(size: 13, weight: .medium)).foregroundStyle(pressing ? Color.red : Color.secondary)
        }
        .frame(width: 32, height: 32)
        .frame(width: 44, height: 44)
        .contentShape(Circle())
        .scaleEffect(pressing && !reduced ? 1.08 : 1)
        .animation(reduced ? nil : Motion.bouncy, value: pressing)
        .onLongPressGesture(minimumDuration: hold, maximumDistance: 30, pressing: { p in
            pressing = p
            withAnimation(reduced ? nil : .linear(duration: p ? hold : 0.16)) {
                progress = p ? 1 : 0
            }
        }, perform: {
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
            action()
        })
        .accessibilityLabel("Удалить")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { confirm = true }
        .confirmationDialog("Удалить запись?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Удалить", role: .destructive) { action() }
            Button("Отмена", role: .cancel) {}
        }
    }
}

// MARK: - Галочка, которая рисуется

struct CheckShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX + r.width * 0.24, y: r.midY + r.height * 0.02))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.43, y: r.minY + r.height * 0.68))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.78, y: r.minY + r.height * 0.30))
        return p
    }
}

struct DrawnCheck: View {
    @VDMotionActive private var motionActive
    let done: Bool
    let color: Color
    var size: CGFloat = 26
    var body: some View {
        ZStack {
            Circle().stroke(Pal.muted, lineWidth: 2).opacity(done ? 0 : 1)
            Circle().fill(color).scaleEffect(done || !motionActive ? 1 : 0.2).opacity(done ? 1 : 0)
            CheckShape().trim(from: 0, to: done ? 1 : 0)
                .stroke(Pal.card, style: StrokeStyle(lineWidth: size * 0.09, lineCap: .round, lineJoin: .round))
                .animation(motionActive ? .easeOut(duration: 0.22).delay(done ? 0.08 : 0) : nil, value: done)
        }
        .frame(width: size, height: size)
        .animation(motionActive ? Motion.bouncy : nil, value: done)
    }
}

// MARK: - Блик по тексту (ожидание)

/// Только блик, без повторного создания содержимого. Когда вкладка скрыта,
/// слой целиком удаляется, так что повтор не переживает уход с экрана.
struct VDShine: View {
    @VDMotionActive private var motionActive
    let strength: Double
    let width: CGFloat
    let duration: Double

    var body: some View {
        if motionActive {
            Stripe(strength: strength, width: width, duration: duration)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private struct Stripe: View {
        let strength: Double
        let width: CGFloat
        let duration: Double
        @State private var end = false

        var body: some View {
            GeometryReader { g in
                LinearGradient(colors: [.clear, Color.white.opacity(strength), .clear],
                               startPoint: .leading, endPoint: .trailing)
                    .frame(width: g.size.width * width)
                    .offset(x: g.size.width * (end ? 1 : -width))
            }
            .clipped()
            .onAppear {
                withAnimation(.linear(duration: duration).repeatForever(autoreverses: false)) { end = true }
            }
            .onDisappear { end = false }
        }
    }
}

struct ShimmerText: ViewModifier {
    var active = true
    func body(content: Content) -> some View {
        content.overlay {
            if active {
                VDShine(strength: 0.85, width: 0.5, duration: 1.7).mask(content)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
        }
    }
}

extension View {
    func shimmer(_ active: Bool = true) -> some View { modifier(ShimmerText(active: active)) }
}

// MARK: - Двойной тап: сердечко

struct DoubleTapHeart: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduced
    let action: () -> Void
    @State private var burst = 0
    @State private var pop = false
    func body(content: Content) -> some View {
        content
            .overlay {
                ZStack {
                    if !reduced { HeartBurst(trigger: burst).allowsHitTesting(false).accessibilityHidden(true) }
                    Image(systemName: "heart.fill").font(.system(size: 64)).foregroundStyle(Color(hex: "F43F5E"))
                        .shadow(color: .black.opacity(0.25), radius: 8)
                        .scaleEffect(pop && !reduced ? 1 : 0.2).opacity(pop && !reduced ? 1 : 0)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .onTapGesture(count: 2) {
                guard !reduced else { action(); return }
                burst += 1
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                withAnimation(.spring(response: 0.28, dampingFraction: 0.5)) { pop = true }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) { withAnimation(.easeOut(duration: 0.2)) { pop = false } }
                action()
            }
    }
}

extension View {
    func doubleTapHeart(_ action: @escaping () -> Void) -> some View { modifier(DoubleTapHeart(action: action)) }
}

// MARK: - Стереть, чтобы открыть

/// Закрывает содержимое «защитным слоем», который стирают пальцем. Открытое состояние запоминается по `key`.
struct ScratchCard<Content: View>: View {
    @EnvironmentObject var store: Store
    let key: String
    var hint = "Сотрите, чтобы открыть"
    var tint: Color = .pink
    @ViewBuilder let content: Content

    @State private var points: [CGPoint] = []
    @State private var cells = Set<Int>()
    @State private var open: Bool
    @State private var lastTick = 0

    init(key: String, hint: String = "Сотрите, чтобы открыть", tint: Color = .pink, @ViewBuilder content: () -> Content) {
        self.key = key; self.hint = hint; self.tint = tint; self.content = content()
        _open = State(initialValue: Demo.screen == nil && UserDefaults.standard.bool(forKey: "vd.scratch." + key))
    }

    private let cols = 12, rows = 8

    var body: some View {
        content
            .accessibilityHidden(!open)
            .overlay {
                if !open {
                    GeometryReader { g in
                        cover(g.size)
                            .gesture(
                                DragGesture(minimumDistance: 0)
                                    .onChanged { v in scratch(v.location, g.size) }
                            )
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("Открыть карточку")
                            .accessibilityAddTraits(.isButton)
                            .accessibilityAction { reveal() }
                            .transition(Motion.reduced ? .opacity : .opacity.combined(with: .scale(scale: 1.04)))
                    }
                }
            }
            .animation(Motion.curve(0.35), value: open)
    }

    private func cover(_ size: CGSize) -> some View {
        ZStack {
            Canvas { ctx, sz in
                ctx.drawLayer { l in
                    let surface = Path(CGRect(origin: .zero, size: sz))
                    l.fill(surface, with: .color(Pal.card))
                    l.fill(Path(CGRect(origin: .zero, size: sz)),
                           with: .linearGradient(Gradient(colors: [tint.opacity(0.95), tint.opacity(0.65), Color(hex: "B7A6FF")]),
                                                 startPoint: .zero, endPoint: CGPoint(x: sz.width, y: sz.height)))
                    // Блёстки: фиксированный узор, не зависит от кадра
                    for i in 0..<28 {
                        let x = CGFloat((i * 53) % 100) / 100 * sz.width
                        let y = CGFloat((i * 37 + 11) % 100) / 100 * sz.height
                        l.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 3, height: 3)), with: .color(.white.opacity(0.5)))
                    }
                    l.blendMode = .clear
                    var path = Path()
                    for (i, p) in points.enumerated() {
                        if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
                    }
                    l.stroke(path, with: .color(.black), style: StrokeStyle(lineWidth: 46, lineCap: .round, lineJoin: .round))
                    for p in points { l.fill(Path(ellipseIn: CGRect(x: p.x - 23, y: p.y - 23, width: 46, height: 46)), with: .color(.black)) }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: Theme.r(18), style: .continuous))
            if points.count < 6 {
                VStack(spacing: 6) {
                    Image(systemName: "hand.draw.fill").font(.system(size: 26))
                    Text(hint).font(.subheadline.weight(.semibold))
                }
                .multilineTextAlignment(.center)
                .foregroundStyle(.white)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(.black.opacity(0.76), in: RoundedRectangle(cornerRadius: 12))
                .padding(8)
                .allowsHitTesting(false)
            }
        }
    }

    private func scratch(_ p: CGPoint, _ size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        if let last = points.last, hypot(last.x - p.x, last.y - p.y) < 5 { return }
        points.append(p)
        if points.count > 600 { points.removeFirst(points.count - 600) }
        let cx = min(cols - 1, max(0, Int(p.x / size.width * CGFloat(cols))))
        let cy = min(rows - 1, max(0, Int(p.y / size.height * CGFloat(rows))))
        // кисть закрашивает и соседние клетки
        for dx in -1...1 { for dy in -1...1 {
            let x = cx + dx, y = cy + dy
            if x >= 0, x < cols, y >= 0, y < rows { cells.insert(y * cols + x) }
        } }
        if points.count - lastTick > 14 {
            lastTick = points.count
            UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.5)
        }
        if cells.count >= Int(Double(cols * rows) * 0.62) { reveal() }
    }

    private func reveal() {
        guard !open else { return }
        if Demo.screen == nil { UserDefaults.standard.set(true, forKey: "vd.scratch." + key) }
        if store.p.haptics { UINotificationFeedbackGenerator().notificationOccurred(.success) }
        open = true
    }
}

// MARK: - Радиальное меню (зажать — вокруг пальца раскрывается круг)

struct DialItem: Identifiable {
    let id: String
    let emoji: String
    let title: String
}

@MainActor
final class DialState: ObservableObject {
    @Published var active = false
    @Published var center: CGPoint = .zero
    @Published var items: [DialItem] = []
    @Published var hover: Int? = nil
    private var feedback = UISelectionFeedbackGenerator()

    func begin(_ items: [DialItem], at p: CGPoint) {
        self.items = items
        center = p
        hover = nil
        feedback.prepare()
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        withAnimation(Motion.reduced ? nil : Motion.enter) { active = true }
    }

    func move(to p: CGPoint) {
        guard active, !items.isEmpty else { return }
        let dx = p.x - center.x, dy = p.y - center.y
        let dist = hypot(dx, dy)
        var new: Int? = nil
        if dist > 38 {
            var a = atan2(dy, dx) + .pi / 2          // 0 — вверх, по часовой
            if a < 0 { a += 2 * .pi }
            let step = 2 * Double.pi / Double(items.count)
            new = Int((a + step / 2).truncatingRemainder(dividingBy: 2 * .pi) / step) % items.count
        }
        if new != hover {
            hover = new
            if new != nil { feedback.selectionChanged() }
        }
    }

    /// Палец отпущен: возвращает выбранный пункт.
    func end() -> DialItem? {
        let pick = hover.flatMap { items.indices.contains($0) ? items[$0] : nil }
        withAnimation(Motion.reduced ? nil : Motion.curve(0.18)) { active = false; hover = nil }
        return pick
    }
}

struct DialBubble: View {
    @VDMotionActive private var motionActive
    @EnvironmentObject var store: Store
    let emoji: String
    let angle: Double
    let radius: CGFloat
    let on: Bool

    var body: some View {
        let fill: Color = on ? store.meColor.opacity(0.35) : Color.white.opacity(0.14)
        let dx: CGFloat = CGFloat(cos(angle)) * radius
        let dy: CGFloat = CGFloat(sin(angle)) * radius
        Text(emoji).font(.system(size: 30))
            .frame(width: 54, height: 54)
            .background(Circle().fill(fill))
            .scaleEffect(on && motionActive ? 1.18 : 1)
            .offset(x: dx, y: dy)
            .animation(motionActive ? Motion.bouncy : nil, value: on)
    }
}

struct DialOverlay: View {
    @EnvironmentObject var dial: DialState
    @EnvironmentObject var store: Store
    private let radius: CGFloat = 92

    private func clamped(_ size: CGSize) -> CGPoint {
        let x = min(max(dial.center.x, radius + 34), size.width - radius - 34)
        let y = min(max(dial.center.y, radius + 90), size.height - radius - 90)
        return CGPoint(x: x, y: y)
    }

    private func angle(_ i: Int) -> Double {
        Double(i) / Double(max(1, dial.items.count)) * 2 * Double.pi - Double.pi / 2
    }

    private var ring: some View {
        let d: CGFloat = radius * 2 + 56
        return ZStack {
            Circle().fill(.ultraThinMaterial).frame(width: d, height: d)
                .overlay(Circle().stroke(.white.opacity(0.25), lineWidth: 1))
            Circle().fill(store.meColor.opacity(0.25)).frame(width: 30, height: 30)
            ForEach(0..<dial.items.count, id: \.self) { i in
                DialBubble(emoji: dial.items[i].emoji, angle: angle(i), radius: radius, on: dial.hover == i)
            }
            if let h = dial.hover, h < dial.items.count {
                Text(dial.items[h].title).font(.footnote.weight(.semibold)).foregroundStyle(.white)
                    .padding(.horizontal, 10).padding(.vertical, 5).background(.black.opacity(0.55), in: Capsule())
                    .offset(y: -radius - 60)
            }
        }
    }

    var body: some View {
        // An idle dial must not create an empty, full-window overlay.
        if dial.active {
            GeometryReader { g in
                ZStack {
                    Color.black.opacity(0.28).ignoresSafeArea()
                    ring.position(clamped(g.size))
                }
            }
            .allowsHitTesting(false)
            .ignoresSafeArea()
            .transition(.opacity)
        }
    }
}

extension View {
    /// Зажмите — вокруг пальца раскроется круг; ведите к нужному пункту и отпустите.
    func dialMenu(_ items: [DialItem], onPick: @escaping (DialItem) -> Void) -> some View {
        modifier(DialMenuModifier(items: items, onPick: onPick))
    }
}

private struct DialMenuModifier: ViewModifier {
    @EnvironmentObject var dial: DialState
    let items: [DialItem]
    let onPick: (DialItem) -> Void
    @GestureState private var held = false

    func body(content: Content) -> some View {
        content.gesture(
            LongPressGesture(minimumDuration: 0.35)
                .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .global))
                .onChanged { v in
                    if case .second(true, let drag?) = v {
                        if !dial.active { dial.begin(items, at: drag.startLocation) }
                        dial.move(to: drag.location)
                    }
                }
                .onEnded { _ in
                    if let pick = dial.end() { onPick(pick) }
                }
        )
    }
}
