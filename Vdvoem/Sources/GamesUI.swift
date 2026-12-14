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

/// Статус остаётся текстом, даже когда цвета обоих участников совпадают.
struct TurnBanner: View {
    @VDMotionActive private var motionActive
    @EnvironmentObject var store: Store
    @Environment(\.dynamicTypeSize) private var type
    let turn: Who?
    let text: String
    let kind: GameKind
    let starter: Who

    var body: some View {
        VStack(spacing: 10) {
            if type.isAccessibilitySize {
                HStack(spacing: 28) { side(.me); side(.partner) }
                title
            } else {
                HStack(spacing: 12) { side(.me); title; side(.partner) }
            }
        }
        .padding(14)
        .card()
        .animation(motionActive ? Motion.curve(0.20) : nil, value: text)
        .animation(motionActive ? Motion.spring : nil, value: turn)
    }

    private var title: some View {
        Text(text)
            .font(.headline).foregroundStyle(Pal.ink)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
            .contentTransition(motionActive ? .opacity : .identity)
            .accessibilityIdentifier("games.turn")
    }

    private func side(_ who: Who) -> some View {
        let on = turn == who
        let color = store.color(who)
        return PlayerAvatar(who: who, size: 38)
            .overlay {
                if on {
                    Circle().strokeBorder(who == .me ? Pal.meText : Pal.partnerText, lineWidth: 2)
                        .padding(-4)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if kind == .ttt || kind == .four || kind == .checkers {
                    let symbol = kind == .ttt ? (who == starter ? "xmark" : "circle")
                                              : (who == .me ? "circle.fill" : "circle")
                    Image(systemName: symbol).font(.system(size: 10, weight: .heavy))
                        .foregroundStyle(color.onAccent).frame(width: 19, height: 19)
                        .background(color, in: Circle()).overlay(Circle().strokeBorder(Pal.card, lineWidth: 1.5))
                        .offset(x: 4, y: 3)
                }
            }
            .scaleEffect(on && motionActive ? 1.04 : 1)
            .accessibilityHidden(true)
    }
}

/// Точка и кольцо различают фишки независимо от выбранных участниками цветов.
struct VDGameToken: View {
    let owner: Int
    let color: Color
    var body: some View {
        Circle().fill(color)
            .overlay(Circle().strokeBorder(.white.opacity(0.45), lineWidth: 1.5))
            .overlay {
                if owner.isMultiple(of: 2) {
                    Circle().strokeBorder(color.onAccent, lineWidth: 2.2).scaleEffect(0.52)
                } else {
                    Circle().fill(color.onAccent).scaleEffect(0.34)
                }
            }
            .accessibilityHidden(true)
    }
}

struct VDGameScores: View {
    @VDMotionActive private var motionActive
    @EnvironmentObject var store: Store
    @Environment(\.dynamicTypeSize) private var type
    let a: Int, b: Int
    var avatars = false

    var body: some View {
        let layout = type.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 8))
            : AnyLayout(HStackLayout(spacing: 12))
        layout {
            side(.me, points: a)
            side(.partner, points: b)
        }
    }

    private func side(_ who: Who, points: Int) -> some View {
        let name = store.name(who)
        return HStack(spacing: 8) {
            if avatars { PlayerAvatar(who: who, size: 34) }
            else { VDGameToken(owner: GameLogic.piece(who), color: store.color(who)).frame(width: 24, height: 24) }
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(.subheadline).foregroundStyle(Pal.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                Text("\(points)").font(.title2.bold().monospacedDigit()).foregroundStyle(Pal.ink)
                    .contentTransition(motionActive ? .numericText() : .identity)
                    .animation(motionActive ? Motion.curve(0.18) : nil, value: points)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(name)).accessibilityValue(Text("\(points)"))
    }
}

extension View {
    func boardPanel() -> some View { padding(8).card() }
}

/// Обычная нумерация поля: А1 сверху слева в «Морском бое», A1 снизу слева в настольных играх.
enum VDGameCoordinate {
    private static let fleet = Array("АБВГДЕЖЗИК")
    private static let board = Array("ABCDEFGH")
    static func column(_ i: Int, count: Int) -> String {
        String(count == 10 ? fleet[i] : board[i])
    }
    static func row(_ r: Int, count: Int) -> Int { count == 10 ? r + 1 : count - r }
    static func text(_ i: Int, count: Int) -> String {
        column(i % count, count: count) + String(row(i / count, count: count))
    }
}

/// Видимые координаты совпадают с кнопками точного выбора и подписями VoiceOver.
struct VDGridBoard<Cell: View>: View {
    let count: Int
    @ViewBuilder let cell: (Int) -> Cell
    var body: some View {
        GeometryReader { proxy in
            let axis: CGFloat = 20
            let step = max(0, min(proxy.size.width, proxy.size.height) - axis) / CGFloat(count)
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    Color.clear.frame(width: axis, height: axis)
                    ForEach(0..<count, id: \.self) { col in
                        Text(VDGameCoordinate.column(col, count: count))
                            .frame(width: step, height: axis)
                    }
                }
                .font(.system(size: 12, weight: .medium)).foregroundStyle(Pal.muted)
                .accessibilityHidden(true)
                HStack(spacing: 0) {
                    VStack(spacing: 0) {
                        ForEach(0..<count, id: \.self) { row in
                            Text("\(VDGameCoordinate.row(row, count: count))")
                                .frame(width: axis, height: step)
                        }
                    }
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(Pal.muted)
                    .accessibilityHidden(true)
                    VStack(spacing: 0) {
                        ForEach(0..<count, id: \.self) { row in
                            HStack(spacing: 0) {
                                ForEach(0..<count, id: \.self) { col in
                                    cell(row * count + col).frame(width: step, height: step)
                                }
                            }
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: Theme.r(8), style: .continuous))
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

/// 8–10 клеток в ряд на iPhone физически не вмещают 44 пт каждая.
/// Дублируем только разрешённые клетки крупными кнопками, без увеличения самой доски.
struct VDMovePicker: View {
    @State private var expanded = false
    @ScaledMetric(relativeTo: .body) private var width: CGFloat = 60
    let title: String
    let moves: [Int]
    let count: Int
    let send: (Int) -> Void

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: max(52, width)), spacing: 6)], spacing: 6) {
                ForEach(moves, id: \.self) { i in
                    Button { send(i) } label: {
                        Text(VDGameCoordinate.text(i, count: count))
                            .font(.body.weight(.medium).monospacedDigit()).foregroundStyle(Pal.meText)
                            .padding(.vertical, 4)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(Pal.meWash, in: RoundedRectangle(cornerRadius: Theme.r(12)))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle())
                }
            }
            .padding(.bottom, 10)
        } label: {
            Text(title).font(.subheadline.weight(.medium)).foregroundStyle(Pal.ink)
                .frame(minHeight: 44)
        }
        .tint(Pal.meText)
        .padding(.horizontal, 12).card()
    }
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
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            let style = StrokeStyle(lineWidth: max(3, side * 0.075), lineCap: .round)
            let amount: CGFloat = motionActive ? t : 1
            Group {
                if isX { XShape().trim(from: 0, to: amount).stroke(color, style: style) }
                else { Circle().trim(from: 0, to: amount).rotation(.degrees(-90)).stroke(color, style: style) }
            }
            .padding(side * (isX ? 0.29 : 0.24))
        }
        .onAppear { withAnimation(motionActive ? .easeOut(duration: 0.28) : nil) { t = 1 } }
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
                VDGameToken(owner: owner, color: c)
                    .overlay(Circle().strokeBorder(.white.opacity(isLast ? 1 : 0.25), lineWidth: isLast ? 3 : 1))
                    .shadow(color: .black.opacity(0.25), radius: 2, y: 1.5)
                    .padding(3)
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

    var body: some View {
        GeometryReader { proxy in
            let travel = -CGFloat(row) * (proxy.size.height + 3) - proxy.size.height
            ZStack {
                Circle().fill(Pal.field).overlay(Circle().strokeBorder(Pal.faint.opacity(0.45), lineWidth: 1))
                if owner != 0 {
                    let color = store.color(owner == 1 ? .me : .partner)
                    VDGameToken(owner: owner, color: color)
                        .overlay {
                            if win {
                                Circle().strokeBorder(color.onAccent, lineWidth: 2.5)
                                Circle().strokeBorder(Pal.ink, lineWidth: 2).padding(-2)
                            }
                        }
                        .padding(2)
                        .transition(motionActive ? .offset(x: 0, y: travel) : .identity)
                }
            }
            .animation(motionActive ? .interpolatingSpring(stiffness: 220, damping: 21) : nil, value: owner)
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

// MARK: - Миниатюры игр

/// Одинаковый холст для каталога и истории. Доски собраны из примитивов,
/// без растров, сетевого запроса или постоянно работающего таймера.
struct VDGameArt: View {
    @EnvironmentObject private var store: Store
    let kind: GameKind

    var body: some View {
        let poster = VDGamePoster(own: Pal.meText, other: Pal.partnerText, ink: Pal.ink,
                                  paper: Pal.card, wash: Pal.meWash, rose: Pal.partnerWash)
        Canvas { context, size in
            poster.paint(kind, context: context, size: size)
        }
        .id(store.p.themeID)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct VDGamePoster {
    let own, other, ink, paper, wash, rose: Color

    func paint(_ kind: GameKind, context: GraphicsContext, size: CGSize) {
        let scale = min(size.width / 120, size.height / 64)
        guard scale > 0 else { return }
        var c = context
        c.translateBy(x: (size.width - 120 * scale) / 2, y: (size.height - 64 * scale) / 2)
        c.scaleBy(x: scale, y: scale)
        let guide = ink.opacity(0.28)
        func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat, _ color: Color) {
            c.fill(Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: r), with: .color(color))
        }
        func dot(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat, _ color: Color, ring: CGFloat = 0) {
            let path = Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: 2 * radius, height: 2 * radius))
            if ring > 0 { c.stroke(path, with: .color(color), lineWidth: ring) }
            else { c.fill(path, with: .color(color)) }
        }
        func line(_ points: [(CGFloat, CGFloat)], _ color: Color, _ width: CGFloat = 2) {
            guard let first = points.first else { return }
            var path = Path()
            path.move(to: CGPoint(x: first.0, y: first.1))
            for point in points.dropFirst() { path.addLine(to: CGPoint(x: point.0, y: point.1)) }
            c.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
        }
        func glyph(_ value: String, _ x: CGFloat, _ y: CGFloat, _ pointSize: CGFloat, _ color: Color) {
            let text = Text(verbatim: value).font(.system(size: pointSize, weight: .bold, design: .rounded)).foregroundStyle(color)
            c.draw(text, at: CGPoint(x: x, y: y))
        }
        switch kind {
        case .ttt:
            for d in [CGFloat(-9), 9] {
                line([(60 + d, 7), (60 + d, 57)], guide)
                line([(35, 32 + d), (85, 32 + d)], guide)
            }
            for d in [CGFloat(-18), 0, 18] {
                line([(55 + d, 27 + d), (65 + d, 37 + d)], own, 3.2)
                line([(65 + d, 27 + d), (55 + d, 37 + d)], own, 3.2)
            }
            dot(60, 14, 5.3, other, ring: 3)
            dot(42, 50, 5.3, other, ring: 3)
        case .four:
            rect(15, 5, 90, 54, 7, paper)
            let rows = ["0000100", "0001200", "0012120", "2121212"]
            for (row, cells) in rows.enumerated() {
                for (col, value) in cells.enumerated() {
                    let x = 24 + 12 * CGFloat(col), y = 14 + 12 * CGFloat(row)
                    dot(x, y, 4.7, value == "0" ? guide : (value == "1" ? own : other))
                }
            }
        case .reversi:
            rect(26, 5, 68, 54, 4, own.opacity(0.8))
            for i in 0..<20 {
                let x = 34 + CGFloat(i % 5) * 13, y = 12.5 + CGFloat(i / 5) * 13
                if [1, 5, 7, 11, 12, 14, 18].contains(i) { dot(x, y, 5.2, paper) }
                if [6, 8, 9, 13, 16].contains(i) { dot(x, y, 5.2, ink) }
                if [0, 2, 10, 17].contains(i) { dot(x, y, 1.8, paper) }
            }
        case .checkers:
            rect(20, 6, 80, 52, 4, paper)
            for i in 0..<24 where ((i / 6) + (i % 6)) % 2 == 1 {
                let x = 21 + CGFloat(i % 6) * 13, y = 6 + CGFloat(i / 6) * 13
                rect(x, y, 13, 13, 1, guide)
                if [1, 5, 8, 15, 18, 22].contains(i) {
                    let col = i < 12 ? other : own
                    dot(x + 6.5, y + 6.5, 5.6, col)
                    dot(x + 6.5, y + 6.5, 3.6, paper, ring: 1.2)
                }
            }
        case .dots:
            rect(23, 8, 24, 24, 3, wash)
            rect(47, 32, 24, 24, 3, rose)
            line([(23, 8), (47, 8), (47, 32), (23, 32), (23, 8)], own, 3)
            line([(47, 32), (71, 32), (71, 56), (47, 56), (47, 32)], other, 3)
            line([(71, 8), (95, 8), (95, 32)], own, 3)
            line([(23, 56), (47, 56)], other, 3)
            for i in 0..<12 { dot(23 + CGFloat(i % 4) * 24, 8 + CGFloat(i / 4) * 24, 3.3, ink) }
        case .battleship:
            for n in 0...6 {
                let x = 18 + CGFloat(n) * 14
                line([(x, 11), (x, 53)], guide, 0.6)
            }
            for n in 0...3 {
                let y = 11 + CGFloat(n) * 14
                line([(18, y), (102, y)], guide, 0.6)
            }
            rect(25, 16, 42, 6, 3, own)
            rect(78, 16, 6, 29, 3, other)
            rect(38, 42, 16, 6, 3, own)
            line([(46, 28), (54, 36)], ink, 2.8)
            line([(46, 36), (54, 28)], ink, 2.8)
            dot(95, 32, 2.3, other)
            dot(67, 45, 2.3, other)
        case .durak:
            for n in -1...1 {
                let saved = c
                c.translateBy(x: 60 + CGFloat(n) * 21, y: n == 0 ? 27 : 34)
                c.rotate(by: .degrees(Double(n) * 16))
                rect(-16, -21, 32, 44, 5, ink.opacity(0.13))
                rect(-15, -21, 30, 42, 4, paper)
                glyph(n < 0 ? "♠" : (n == 0 ? "♥" : "♦"), 0, 0, 23, n < 0 ? ink : other)
                c = saved
            }
        case .memory:
            for i in 0..<3 {
                let x = CGFloat(i) * 33 + 12, y: CGFloat = i == 1 ? 17 : 9
                rect(x, y, 30, 38, 6, i == 1 ? own : paper)
                if i == 1 { dot(x + 15, y + 19, 6, paper, ring: 2.5) }
                else { glyph("♥", x + 15, y + 19, 20, other) }
            }
        case .rps:
            rect(76, 15, 27, 35, 4, paper)
            for n in 0..<3 {
                let y = 23 + CGFloat(n) * 7
                line([(82, y), (97, y)], own, 1.8)
            }
            line([(12, 40), (15, 29), (21, 22), (32, 22), (39, 31), (39, 39), (34, 43), (18, 43), (12, 40)], own, 3)
            dot(52, 44, 5.8, other, ring: 3)
            dot(67, 44, 5.8, other, ring: 3)
            line([(55, 39), (69, 13)], ink, 3.3)
            line([(64, 39), (50, 13)], ink, 3.3)
            dot(59.5, 30, 2.2, paper)
        case .hangman:
            for (index, letter) in ["Л", "Ю", "", "", "В", "Ь"].enumerated() {
                let x = 17.5 + CGFloat(index) * 17
                rect(x - 7.5, 20, 15, 24, 3, letter.isEmpty ? rose : paper)
                if letter.isEmpty { line([(x - 3.5, 38), (x + 3.5, 38)], other, 2) }
                else { glyph(letter, x, 32, 13, own) }
            }
        }
    }
}
