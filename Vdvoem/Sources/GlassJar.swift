import SwiftUI

// MARK: - Банка настроений

/// Стекло выдуто одним контуром: короткое горлышко, мягкие плечи и толстое дно.
private struct JarShape: Shape {
    func path(in r: CGRect) -> Path {
        let w = r.width, h = r.height
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: r.minX + w * x, y: r.minY + h * y)
        }
        var p = Path()
        p.move(to: pt(0.18, 0.02))
        p.addLine(to: pt(0.82, 0.02))
        p.addCurve(to: pt(1, 0.27), control1: pt(0.77, 0.20), control2: pt(1, 0.10))
        p.addLine(to: pt(1, 0.80))
        p.addCurve(to: pt(0.79, 1), control1: pt(1, 0.94), control2: pt(0.97, 1))
        p.addLine(to: pt(0.21, 1))
        p.addCurve(to: pt(0, 0.80), control1: pt(0.03, 1), control2: pt(0, 0.94))
        p.addLine(to: pt(0, 0.27))
        p.addCurve(to: pt(0.18, 0.02), control1: pt(0, 0.10), control2: pt(0.23, 0.20))
        p.closeSubpath()
        return p
    }
}

/// Матовый свет внутри цветного стекла и тонкое кольцо в цвет автора.
struct MoodMarble: View {
    let color: Color
    let ring: Color
    let d: CGFloat

    var body: some View {
        ZStack {
            Circle().fill(color)
            Circle().fill(RadialGradient(colors: [.white.opacity(0.48), .clear, .black.opacity(0.18)],
                                         center: UnitPoint(x: 0.34, y: 0.26), startRadius: 0, endRadius: d * 0.75))
            Ellipse().fill(.white.opacity(0.78)).frame(width: d * 0.32, height: d * 0.15)
                .rotationEffect(.degrees(-31)).offset(x: -d * 0.16, y: -d * 0.24)
            Ellipse().fill(.white.opacity(0.38)).frame(width: d * 0.24, height: d * 0.09)
                .rotationEffect(.degrees(-28)).offset(x: d * 0.19, y: d * 0.31)
            Circle().strokeBorder(ring, lineWidth: max(1, d * 0.055))
            Circle().strokeBorder(.white.opacity(0.45), lineWidth: 0.6)
        }
        .frame(width: d, height: d)
        .accessibilityHidden(true)
    }
}

/// Неполные ряды центрируем. Соседние ряды одинаковой чётности
/// располагаются прямо друг над другом, им нужна полная высота шарика.
private struct JarPacking {
    static let capacity = 36
    let diameter: CGFloat
    let points: [CGPoint]

    init(count: Int, width: CGFloat, height: CGFloat) {
        let n = min(Self.capacity, max(0, count))
        let columns = n <= 8 ? 3 : (n <= 14 ? 4 : (n <= 23 ? 5 : 6))
        var rows: [Int] = []
        var remaining = n
        while remaining > 0 {
            let row = min(remaining, columns - rows.count % 2)
            rows.append(row)
            remaining -= row
        }
        var rise: CGFloat = 0
        var levels: [CGFloat] = []
        for i in rows.indices {
            if i > 0 { rise += (rows[i] + rows[i - 1]).isMultiple(of: 2) ? 1 : 0.88 }
            levels.append(rise)
        }
        let pitch = max(0, min(width * 0.84 / CGFloat(columns), height * 0.635 / (1 + rise)))
        diameter = pitch * 0.96
        var centers: [CGPoint] = []
        for (i, row) in rows.enumerated() {
            let y = height * 0.92 - (levels[i] + 0.5) * pitch
            for col in 0..<row {
                let x = width / 2 + (CGFloat(col) - CGFloat(row - 1) / 2) * pitch
                centers.append(CGPoint(x: x, y: y))
            }
        }
        points = centers
    }
}

private struct JarLid: View {
    let width: CGFloat
    let left: Color
    let right: Color

    var body: some View {
        let band = RoundedRectangle(cornerRadius: width * 0.054, style: .continuous)
        ZStack {
            band.fill(LinearGradient(colors: [left, right], startPoint: .leading, endPoint: .trailing))
            band.fill(LinearGradient(colors: [.black.opacity(0.12), .white.opacity(0.42), .clear,
                                               .black.opacity(0.10), .white.opacity(0.32), .clear],
                                     startPoint: .leading, endPoint: .trailing))
            VStack(spacing: 0) {
                Capsule().fill(.white.opacity(0.52)).frame(height: 1.4)
                Spacer(minLength: 0)
                Capsule().fill(.black.opacity(0.17)).frame(height: 1.1)
            }
            .padding(.horizontal, width * 0.055).padding(.vertical, width * 0.025)
            band.strokeBorder(.white.opacity(0.65), lineWidth: 0.9)
        }
        .frame(width: width, height: width * 0.16)
        .shadow(color: .black.opacity(0.12), radius: 2, y: 2)
    }
}

struct GlassJar: View {
    static let capacity = JarPacking.capacity
    @VDMotionActive private var motionActive
    @EnvironmentObject private var store: Store
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var solid
    @GestureState private var tilt: CGFloat = 0
    let balls: [JarBall] // за сегодня, от ранних к поздним

    var body: some View {
        GeometryReader { geo in
            let w = max(0, min(geo.size.width * 0.90, geo.size.height * 0.76))
            let h = w * 1.14
            ZStack {
                Ellipse().fill(Pal.ink.opacity(scheme == .dark ? 0.07 : 0.11))
                    .frame(width: w * 0.94, height: h * 0.065)
                    .blur(radius: 3).offset(y: h * 0.5)
                bottle(width: w, height: h)
                    .rotationEffect(.degrees(motionActive ? Double(tilt) * 5 : 0))
                    .animation(motionActive ? Motion.spring : nil, value: tilt)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .contentShape(Rectangle())
            // Не забираем вертикальную прокрутку. GestureState сбрасывается и при отмене.
            .simultaneousGesture(
                DragGesture(minimumDistance: 12).updating($tilt) { drag, value, _ in
                    let delta = drag.translation
                    guard abs(delta.width) > abs(delta.height) else { return }
                    value = min(1, max(-1, delta.width / 60))
                },
                including: motionActive ? .all : .none
            )
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Банка настроений. Шариков сегодня")
        .accessibilityValue(Text(String(balls.count)))
        .accessibilityIdentifier("mood.jar")
    }

    private func bottle(width w: CGFloat, height h: CGFloat) -> some View {
        let dark = scheme == .dark
        let rim = LinearGradient(colors: [.white.opacity(0.94), Pal.ink.opacity(0.27),
                                          .white.opacity(0.55), Pal.ink.opacity(0.28)],
                                 startPoint: .topLeading, endPoint: .bottomTrailing)
        return ZStack {
            if solid { JarShape().fill(Pal.field) }
            glass(width: w, height: h, dark: dark)
            if balls.count < 4 { hallmark(width: w).offset(y: -h * 0.105) }
            marbles(width: w, height: h)
            reflections(width: w, height: h)
        }
        .frame(width: w, height: h)
        .clipShape(JarShape())
        .overlay(JarShape().stroke(rim, lineWidth: 1.5))
        .overlay(JarShape().stroke(.white.opacity(dark ? 0.22 : 0.70), lineWidth: 0.8).scaleEffect(0.954))
        .overlay(alignment: .top) {
            JarLid(width: w * 0.75, left: store.meColor, right: store.partnerColor)
                .offset(y: -h * 0.035)
        }
        .shadow(color: Pal.meWash.opacity(0.18), radius: 9, y: 5)
    }

    private func glass(width: CGFloat, height: CGFloat, dark: Bool) -> some View {
        ZStack {
            LinearGradient(colors: [.white.opacity(dark ? 0.18 : 0.54), .clear, .white.opacity(0.20)],
                           startPoint: .top, endPoint: .bottom)
            LinearGradient(colors: [Pal.meWash.opacity(0.32), .clear, .clear, Pal.partnerWash.opacity(0.33)],
                           startPoint: .leading, endPoint: .trailing)
            RadialGradient(colors: [Pal.meWash.opacity(0.28), .clear], center: .bottomLeading,
                           startRadius: 0, endRadius: width * 0.90)
            Capsule().fill(.white.opacity(0.42)).frame(width: width * 0.74, height: 2)
                .offset(y: -height * 0.395)
            Capsule().fill(Pal.ink.opacity(0.12)).frame(width: width * 0.70, height: 1)
                .offset(y: -height * 0.38)
        }
    }

    /// Оттиск двух колец в стекле, а не ещё один «ненастоящий» шарик в пустой банке.
    private func hallmark(width: CGFloat) -> some View {
        let d = width * 0.21
        return HStack(spacing: -d * 0.32) {
            Circle().strokeBorder(Pal.meText.opacity(0.54), lineWidth: 1.6).frame(width: d, height: d)
            Circle().strokeBorder(Pal.partnerText.opacity(0.54), lineWidth: 1.6).frame(width: d, height: d)
        }
        .shadow(color: .white.opacity(0.48), radius: 0, y: 1)
    }

    private func reflections(width w: CGFloat, height h: CGFloat) -> some View {
        ZStack {
            Capsule().fill(LinearGradient(colors: [.white.opacity(0.86), .white.opacity(0.05)],
                                          startPoint: .top, endPoint: .bottom))
                .frame(width: w * 0.044, height: h * 0.42).offset(x: -w * 0.435, y: -h * 0.005)
            Capsule().fill(.white.opacity(0.63)).frame(width: w * 0.018, height: h * 0.16)
                .offset(x: w * 0.44, y: -h * 0.12)
            Ellipse().fill(.white.opacity(0.46)).frame(width: w * 0.70, height: h * 0.028)
                .offset(y: h * 0.452)
        }
    }

    private func marbles(width w: CGFloat, height h: CGFloat) -> some View {
        let shown = Array(balls.suffix(JarPacking.capacity))
        let pack = JarPacking(count: shown.count, width: w, height: h)
        let displacement = motionActive ? tilt * pack.diameter * 0.16 : 0
        return ZStack(alignment: .topLeading) {
            ForEach(Array(shown.enumerated()), id: \.element.id) { index, ball in
                let point = pack.points[index]
                let color = jarMoods.indices.contains(ball.mood) ? Color(hex: moodOf(ball.mood).hex) : Pal.muted
                MoodMarble(color: color, ring: store.color(ball.who), d: pack.diameter)
                    .position(x: point.x, y: point.y)
                    .transition(drop(to: point, width: w))
            }
        }
        .frame(width: w, height: h)
        .offset(x: displacement)
        // Падение нового шарика и перестройка при заполнении. В покое нет таймера кадров.
        .animation(motionActive ? .spring(response: 0.50, dampingFraction: 0.82) : nil, value: shown.last?.id)
    }

    private func drop(to point: CGPoint, width: CGFloat) -> AnyTransition {
        guard motionActive else { return .identity }
        let fall = AnyTransition.offset(x: width / 2 - point.x, y: -point.y).combined(with: .opacity)
        return .asymmetric(insertion: fall, removal: .opacity)
    }
}
