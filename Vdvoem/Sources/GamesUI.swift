import SwiftUI

// MARK: - Общие «живые» элементы для игр

/// Салют из бумажек: рисуется на Canvas, сам затухает за 2,6 с. Родитель убирает его из иерархии.
struct ConfettiBurst: View {
    @VDMotionActive private var motionActive
    let colors: [Color]
    @State private var start = Date()
    @State private var finished = false
    private struct P {
        let x: Double, vx: Double, vy: Double, rot: Double, size: Double, color: Int, spin: Double
    }
    private static let parts: [P] = (0..<80).map { _ in
        P(x: Double.random(in: 0.25...0.75), vx: Double.random(in: -0.4...0.4), vy: Double.random(in: -1.2 ... -0.45),
          rot: Double.random(in: 0...6.28), size: Double.random(in: 6...11), color: Int.random(in: 0..<100), spin: Double.random(in: -9...9))
    }

    var body: some View {
        let running = motionActive && !finished
        let particles = running ? Self.parts : []
        TimelineView(.animation(minimumInterval: 1.0 / 40, paused: !running)) { tl in
            Canvas { ctx, size in
                let t = tl.date.timeIntervalSince(start)
                guard running, (0..<2.6).contains(t), !colors.isEmpty else { return }
                for p in particles {
                    let x = size.width * (p.x + p.vx * t)
                    let y = size.height * (0.42 + p.vy * t * 0.85 + 0.85 * t * t)
                    var c = ctx
                    c.translateBy(x: x, y: y)
                    c.rotate(by: .radians(p.rot + p.spin * t))
                    c.opacity = max(0, 1 - t / 2.6)
                    c.fill(Path(CGRect(x: -p.size / 2, y: -p.size / 4, width: p.size, height: p.size / 2)), with: .color(colors[p.color % colors.count]))
                }
            }
        }
        .allowsHitTesting(false)
        .ignoresSafeArea()
        .accessibilityHidden(true)
        .task {
            do { try await Task.sleep(nanoseconds: 2_800_000_000) } catch { return }
            finished = true
        }
        .opacity(running ? 1 : 0)
    }
}

/// Кольцо, которое расходится от активного игрока.
struct PulseRing: View {
    @VDMotionActive private var motionActive
    let color: Color
    var body: some View {
        let ring = Circle().stroke(color.opacity(0.55), lineWidth: 2)
        if motionActive {
            ring.phaseAnimator([0.0, 1.0]) { v, p in
                v.scaleEffect(1 + 0.32 * p).opacity(1 - p)
            } animation: { _ in .easeOut(duration: 1.3) }
        } else {
            ring
        }
    }
}

/// «Партнёр думает…» — три прыгающие точки.
struct TypingDots: View {
    @VDMotionActive private var motionActive
    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<3, id: \.self) { i in
                let dot = Circle().fill(Color.secondary).frame(width: 6, height: 6)
                if motionActive {
                    dot.phaseAnimator([0.0, 1.0]) { v, p in v.offset(y: -4 * p).opacity(0.5 + 0.5 * p) }
                    animation: { _ in .easeInOut(duration: 0.4).delay(Double(i) * 0.14) }
                } else {
                    dot
                }
            }
        }
        .accessibilityHidden(true)
    }
}

struct PlayerAvatar: View {
    let who: Who
    var size: CGFloat = 40
    var body: some View { AvatarFace(who: who, size: size) }
}

/// Верхняя плашка партии: кто ходит, подсвечивается и «дышит».
struct TurnBanner: View {
    @VDMotionActive private var motionActive
    @EnvironmentObject var store: Store
    let turn: Who?
    let text: String

    var body: some View {
        HStack(spacing: 12) {
            side(.me)
            Text(text).font(.headline).multilineTextAlignment(.center).frame(maxWidth: .infinity)
                .id(text).transition(motionActive ? .asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .opacity) : .identity)
            side(.partner)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .glass(Capsule(), tint: store.glassTint)
        .animation(motionActive ? Motion.spring : nil, value: text)
        .animation(motionActive ? Motion.spring : nil, value: turn)
    }

    private func side(_ w: Who) -> some View {
        let on = turn == w
        return PlayerAvatar(who: w, size: 38)
            .scaleEffect(motionActive ? (on ? 1.1 : 0.88) : 1)
            .opacity(on ? 1 : 0.45)
            .background { if on { PulseRing(color: store.color(w)).padding(-2) } }
    }
}

struct BoardPanel: ViewModifier {
    @EnvironmentObject var store: Store
    func body(content: Content) -> some View {
        content
            .padding(14)
            .glass(RoundedRectangle(cornerRadius: Theme.r(30), style: .continuous), tint: store.glassTint)
            .overlay(RoundedRectangle(cornerRadius: Theme.r(30), style: .continuous)
                .strokeBorder(LinearGradient(colors: [Color.white.opacity(0.45), Color.white.opacity(0.03)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
            .shadow(color: store.meColor.opacity(0.12), radius: 24, y: 12)
    }
}

extension View {
    func boardPanel() -> some View { modifier(BoardPanel()) }
}

// MARK: - Крестик и нолик, которые рисуются на глазах

struct XShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.move(to: CGPoint(x: r.maxX, y: r.minY)); p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        return p
    }
}

struct DrawnMark: View {
    @VDMotionActive private var motionActive
    let isX: Bool
    let color: Color
    @State private var t: CGFloat = 0
    var body: some View {
        let style = StrokeStyle(lineWidth: 9, lineCap: .round)
        return Group {
            if isX { XShape().trim(from: 0, to: t).stroke(color, style: style) }
            else { Circle().trim(from: 0, to: t).rotation(.degrees(-90)).stroke(color, style: style) }
        }
        .shadow(color: color.opacity(0.55), radius: 8)
        .padding(28)
        .onAppear { withAnimation(motionActive ? .easeOut(duration: 0.38) : nil) { t = 1 } }
    }
}

// MARK: - Фишка реверси: переворачивается

/// Отображаем всегда актуального владельца. Отложенная подмена цвета могла
/// вернуть старую фишку при нескольких ходах подряд или сбросе доски.
struct FlipDisc: View {
    @VDMotionActive private var motionActive
    @EnvironmentObject var store: Store
    let owner: Int
    let isLast: Bool

    private struct Turn: ViewModifier {
        let angle: Double
        func body(content: Content) -> some View {
            content.rotation3DEffect(.degrees(angle), axis: (x: 0, y: 1, z: 0), perspective: 0.6)
        }
    }

    private var flip: AnyTransition {
        guard motionActive else { return .identity }
        let enter = AnyTransition.modifier(active: Turn(angle: -85), identity: Turn(angle: 0))
        let exit = AnyTransition.modifier(active: Turn(angle: 85), identity: Turn(angle: 0))
        return .asymmetric(insertion: enter.combined(with: .opacity), removal: exit.combined(with: .opacity))
    }

    var body: some View {
        ZStack {
            if owner != 0 {
                let c = store.color(owner == 1 ? .me : .partner)
                Circle().fill(RadialGradient(colors: [c.opacity(0.7), c], center: .init(x: 0.35, y: 0.3), startRadius: 1, endRadius: 22))
                    .overlay(Circle().stroke(.white.opacity(isLast ? 0.95 : 0.25), lineWidth: isLast ? 2.5 : 1))
                    .overlay(Ellipse().fill(Color.white.opacity(0.4)).frame(width: 14, height: 7).rotationEffect(.degrees(-30)).offset(x: -7, y: -9).blur(radius: 0.5))
                    .shadow(color: c.opacity(0.45), radius: 4, y: 3)
                    .padding(4)
                    .id(owner)
                    .transition(flip)
            }
        }
        .animation(motionActive ? .easeInOut(duration: 0.28) : nil, value: owner)
    }
}

// MARK: - Фишка «4 в ряд»: падает и подпрыгивает

struct DropDisc: View {
    @VDMotionActive private var motionActive
    @EnvironmentObject var store: Store
    let owner: Int
    let row: Int
    let win: Bool
    @State private var dy: CGFloat = 0

    @ViewBuilder private var winRing: some View {
        if win {
            let ring = Circle().stroke(Color.white, lineWidth: 3)
            if motionActive {
                ring.phaseAnimator([false, true]) { v, bright in
                    v.opacity(bright ? 1 : 0.45)
                } animation: { _ in .easeInOut(duration: 0.65) }
            } else {
                ring
            }
        }
    }

    var body: some View {
        ZStack {
            Circle().fill(Pal.bg.opacity(0.9)).overlay(Circle().stroke(Color.primary.opacity(0.06), lineWidth: 1))
            if owner != 0 {
                let c = store.color(owner == 1 ? .me : .partner)
                Circle().fill(RadialGradient(colors: [c.opacity(0.7), c], center: .init(x: 0.35, y: 0.3), startRadius: 1, endRadius: 24))
                    .overlay(Circle().stroke(.white.opacity(0.5), lineWidth: 1))
                    .overlay { winRing }
                    .shadow(color: c.opacity(win ? 0.8 : 0.3), radius: win ? 8 : 3, y: 2)
                    .padding(2)
                    .offset(y: motionActive ? dy : 0)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .onChange(of: owner) { old, new in
            guard motionActive, old == 0, new != 0 else { return }
            dy = -CGFloat(row + 1) * 52 - 24
            withAnimation(.interpolatingSpring(stiffness: 150, damping: 11)) { dy = 0 }
        }
    }
}
