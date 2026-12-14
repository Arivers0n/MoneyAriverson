import SwiftUI

// MARK: - Точки и квадратики

struct DotsBoard: View {
    @VDMotionActive private var motionActive
    @EnvironmentObject var store: Store
    let m: GameMatch
    let send: (Int) -> Void
    let enabled: Bool

    var body: some View {
        let captured = m.board[40...]
        VStack(spacing: 12) {
            VDGameScores(a: captured.filter { $0 == 1 }.count, b: captured.filter { $0 == 2 }.count)
            GeometryReader { proxy in
                let pad: CGFloat = 22
                let step = max(0, min(proxy.size.width, proxy.size.height) - 2 * pad) / 4
                ZStack(alignment: .topLeading) {
                    ForEach(0..<16, id: \.self) { i in
                        let value = m.board[40 + i]
                        if let who = GameLogic.owner(value) {
                            RoundedRectangle(cornerRadius: Theme.r(8))
                                .fill(who == .me ? Pal.meWash : Pal.partnerWash)
                                .frame(width: max(0, step - 12), height: max(0, step - 12))
                                .overlay {
                                    VDGameToken(owner: value, color: store.color(who))
                                        .frame(width: 24, height: 24)
                                }
                                .position(x: pad + (CGFloat(i % 4) + 0.5) * step,
                                          y: pad + (CGFloat(i / 4) + 0.5) * step)
                                .transition(motionActive ? .scale.combined(with: .opacity) : .identity)
                                .accessibilityLabel(Text("Квадрат \(i + 1): \(store.name(who))"))
                        }
                    }
                    ForEach(0..<40, id: \.self) { edge in
                        segment(edge, pad: pad, step: step)
                    }
                    ForEach(0..<25, id: \.self) { i in
                        Circle().fill(Pal.ink).frame(width: 9, height: 9)
                            .position(x: pad + CGFloat(i % 5) * step, y: pad + CGFloat(i / 5) * step)
                            .allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .frame(maxWidth: 420)
            if m.state == .playing {
                Text("Замкните квадрат, чтобы получить ещё один ход.")
                    .font(.footnote).foregroundStyle(Pal.muted).multilineTextAlignment(.center)
            }
        }
    }

    private func segment(_ edge: Int, pad: CGFloat, step: CGFloat) -> some View {
        let horizontal = edge < 20
        let i = edge % 20
        let row = horizontal ? i / 4 : i / 5, column = horizontal ? i % 4 : i % 5
        let value = m.board[edge]
        let color = value == 0 ? Pal.faint.opacity(0.65) : (value == 1 ? Pal.meText : Pal.partnerText)
        let x = pad + (CGFloat(column) + (horizontal ? 0.5 : 0)) * step
        let y = pad + (CGFloat(row) + (horizontal ? 0 : 0.5)) * step
        let axis = horizontal ? "Горизонталь" : "Вертикаль"
        let owner = GameLogic.owner(value).map { store.name($0) } ?? "Свободно"
        let length = max(0, step - 12)
        let weight: CGFloat = value == 0 ? 3 : 7
        return Button { send(edge) } label: {
            Capsule()
                .fill(color)
                .frame(width: horizontal ? length : weight, height: horizontal ? weight : length)
                .overlay {
                    if m.last == edge { Circle().fill(Pal.card).frame(width: 4, height: 4) }
                }
                // Круглая область на середине отрезка не перехватывает соседнее ребро.
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(PressStyle())
        .disabled(value != 0 || !enabled)
        .position(x: x, y: y)
        .accessibilityLabel(Text("\(axis), строка \(row + 1), столбец \(column + 1)"))
        .accessibilityValue(Text(owner))
        .accessibilityIdentifier("games.dots.\(edge)")
    }
}

// MARK: - Шашки

struct CheckersBoard: View {
    @VDMotionActive private var motionActive
    @EnvironmentObject var store: Store
    let m: GameMatch
    let send: (Int) -> Void
    let enabled: Bool
    @State private var sel: Int?

    var body: some View {
        let moves = enabled ? Checkers.moves(m) : []
        let pieces = Set(moves.map(\.from))
        let selected = m.aux ?? sel
        let targets = Set(moves.filter { $0.from == selected }.map(\.to))
        let blocked = Set(m.draughts?.captured ?? [])
        VStack(spacing: 12) {
            VDGridBoard(count: 8) { i in
                square(i, selected: selected == i, movable: pieces.contains(i),
                       target: targets.contains(i), blocked: blocked.contains(i)) {
                    tap(i, moves: moves)
                }
            }
            if enabled {
                Text(instruction(moves))
                    .font(.footnote).foregroundStyle(Pal.ink2).multilineTextAlignment(.center)
                VDMovePicker(title: selected == nil ? "Выбрать шашку" : "Куда пойти",
                             moves: (selected == nil ? pieces : targets).sorted(), count: 8) {
                    tap($0, moves: moves)
                }
                if sel != nil, m.aux == nil {
                    Button { sel = nil } label: {
                        Text("Снять выбор").frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .foregroundStyle(Pal.meText)
                }
            }
        }
        .frame(maxWidth: 480)
        .onChange(of: m.moves) { _, _ in sel = nil }
        .onChange(of: enabled) { _, _ in sel = nil }
    }

    private func instruction(_ moves: [CMove]) -> String {
        if m.aux != nil { return "Продолжайте бить той же шашкой." }
        if sel != nil { return "Куда пойти? Выберите отмеченную клетку." }
        return moves.contains { $0.cap != nil } ? "Нужно побить шашку соперника." : "Выберите шашку с белой обводкой."
    }

    private func square(_ i: Int, selected: Bool, movable: Bool, target: Bool,
                        blocked: Bool, action: @escaping () -> Void) -> some View {
        let dark = (i / 8 + i % 8) % 2 == 1
        let value = m.board[i]
        let piece = value >= 3 ? "Дамка" : "Шашка"
        let owner = GameLogic.owner(value).map { piece + ": " + store.name($0) }
        let empty = blocked ? "Взята, проход закрыт" : (target ? "Можно пойти" : "Пусто")
        let detail = selected ? ", выбрана" : (movable ? ", можно выбрать" : "")
        return Button(action: action) {
            ZStack {
                Rectangle().fill(Color(hex: dark ? "805741" : "F4DFBC"))
                if blocked {
                    Image(systemName: "xmark").font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
                } else if target {
                    Circle().strokeBorder(.white, lineWidth: 2).frame(width: 18, height: 18)
                    Circle().fill(.white).frame(width: 8, height: 8)
                } else if let who = GameLogic.owner(value) {
                    let color = store.color(who)
                    VDGameToken(owner: value, color: color)
                        .shadow(color: .black.opacity(0.35), radius: 2, y: 1.5)
                        .padding(4)
                        .overlay {
                            if selected || movable {
                                Circle().strokeBorder(selected ? Color(hex: "FFE182") : .white, lineWidth: selected ? 3.5 : 1.5)
                                    .padding(1)
                            }
                        }
                        .scaleEffect(motionActive && selected ? 1.06 : 1)
                        .animation(motionActive ? Motion.spring : nil, value: selected)
                        // Не закрываем точку и кольцо. На внешнем краю
                        // сдвигаем корону внутрь, за скругление доски.
                        .overlay(alignment: i % 8 == 7 ? .topLeading : .topTrailing) {
                            if value >= 3 {
                                Image(systemName: "crown.fill")
                                    .resizable().scaledToFit().padding(1.8)
                                    .foregroundStyle(Color(hex: "482D10"))
                                    .frame(width: 14, height: 14)
                                    .background(Color(hex: "FFE182"), in: Circle())
                                    .overlay(Circle().strokeBorder(Color(hex: "482D10"), lineWidth: 0.75))
                                    .allowsHitTesting(false).accessibilityHidden(true)
                            }
                        }
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .disabled(!movable && !target)
        .accessibilityLabel(Text(VDGameCoordinate.text(i, count: 8)))
        .accessibilityValue(Text((owner ?? empty) + detail))
        .accessibilityIdentifier("games.checkers.\(i)")
    }

    private func tap(_ i: Int, moves: [CMove]) {
        guard enabled else { return }
        if let source = m.aux ?? sel, let move = moves.first(where: { $0.from == source && $0.to == i }) {
            send(move.from * 64 + move.to)
            sel = nil
        } else if m.aux == nil, moves.contains(where: { $0.from == i }) {
            sel = sel == i ? nil : i
            store.tap()
        }
    }
}

// MARK: - Морской бой

struct BattleshipBoard: View {
    @VDMotionActive private var motionActive
    @EnvironmentObject var store: Store
    @Environment(\.dynamicTypeSize) private var type
    let m: GameMatch
    @State private var layout: [Int]?

    private var myReady: Bool { ((m.aux ?? 0) & 1) != 0 }

    var body: some View {
        VStack(spacing: 14) {
            if !myReady {
                if let layout { setup(layout) }
                else { ProgressView().onAppear { layout = Battleship.randomLayout() } }
            } else if !Battleship.bothReady(m) {
                Text("Ваш флот").font(.headline)
                grid(ships: Array(m.board[0..<100]), shots: nil, enemy: false)
                Text("\(store.name(.partner)) расставляет корабли.")
                    .font(.footnote).foregroundStyle(Pal.muted)
            } else {
                let allowed = GameLogic.canAct(m, as: .me)
                let shots = Array(m.board[300..<400])
                let own = Array(m.board[0..<100])
                let damage = Array(m.board[200..<300])
                let left = own.indices.filter { own[$0] == 1 && damage[$0] != 2 }.count
                Text("Поле соперника").font(.headline)
                grid(ships: nil, shots: shots, enemy: true, active: allowed)
                if allowed {
                    VDMovePicker(title: "Выбрать координаты", moves: shots.indices.filter { shots[$0] == 0 },
                                 count: 10, send: shoot)
                }
                Text("Ваш флот").font(.headline)
                grid(ships: own, shots: damage, enemy: false).frame(maxWidth: 284)
                Text("Целых палуб: \(left) из 20").font(.footnote).foregroundStyle(Pal.muted)
            }
        }
        .foregroundStyle(Pal.ink)
        .frame(maxWidth: 460)
    }

    private func setup(_ fleet: [Int]) -> some View {
        let buttons = type >= .xLarge ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        return VStack(spacing: 12) {
            grid(ships: fleet, shots: nil, enemy: false)
            buttons {
                Button {
                    withAnimation(motionActive ? Motion.curve(0.22) : nil) { layout = Battleship.randomLayout() }
                    store.tap()
                } label: {
                    Label("Перемешать", systemImage: "shuffle").font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 52).foregroundStyle(Pal.meText)
                        .background(Pal.meWash, in: RoundedRectangle(cornerRadius: Theme.r(16)))
                }
                .buttonStyle(PressStyle())
                Button { store.readyFleet(m.id, layout: fleet) } label: { Text("Готов").bigButton() }
            }
            Text("10 кораблей: один четырёхпалубный, два трёхпалубных, три двухпалубных и четыре однопалубных.")
                .font(.footnote).foregroundStyle(Pal.muted).multilineTextAlignment(.center)
        }
    }

    /// В поле соперника попадают только собственные выстрелы, в том числе для VoiceOver.
    private func grid(ships: [Int]?, shots: [Int]?, enemy: Bool, active: Bool = false) -> some View {
        VDGridBoard(count: 10) { index in
            let ship = ships?[index] == 1
            let shot = shots?[index] ?? 0
            let tile = VDFleetTile(ship: ship, shot: shot)
            let coord = VDGameCoordinate.text(index, count: 10)
            let result = shot == 2 ? "Попадание" : (shot == 1 ? "Мимо" : (ship ? "Корабль" : "Свободно"))
            if enemy {
                Button { shoot(index) } label: { tile.contentShape(Rectangle()) }
                    .buttonStyle(PressStyle()).disabled(!active || shot != 0)
                    .accessibilityLabel(Text(coord))
                    .accessibilityValue(Text(shot == 0 ? "Не проверено" : result))
                    .accessibilityIdentifier("games.battleship.\(index)")
            } else {
                tile.accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text("Ваш флот, \(coord)"))
                    .accessibilityValue(Text(result))
            }
        }
    }

    private func shoot(_ i: Int) {
        guard Battleship.bothReady(m), GameLogic.canAct(m, as: .me) else { return }
        withAnimation(motionActive ? Motion.spring : nil) {
            store.move(m.id, i, by: .me, expectedMoves: m.moves)
        }
    }
}

private struct VDFleetTile: View {
    let ship: Bool
    let shot: Int
    var body: some View {
        ZStack {
            Rectangle().fill(Color(hex: "165778"))
            Rectangle().strokeBorder(.white.opacity(0.33), lineWidth: 0.6)
            if ship {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(Color(hex: "DEEEF5")).padding(1.5)
            }
            if shot == 1 { Circle().fill(.white).scaleEffect(0.23) }
            if shot == 2 {
                Image(systemName: "xmark").resizable().scaledToFit()
                    .foregroundStyle(ship ? Color(hex: "952D23") : Color(hex: "FFD497")).padding(6)
            }
        }
    }
}

// MARK: - Дурак

private struct PlayingCard: View {
    @EnvironmentObject var store: Store
    let id: Int
    var faceDown = false
    var highlight = false
    var width: CGFloat = 52

    static func spoken(_ card: Int) -> String {
        let ranks = ["Шестёрка", "Семёрка", "Восьмёрка", "Девятка", "Десятка", "Валет", "Дама", "Король", "Туз"]
        let suits = ["треф", "бубен", "червей", "пик"]
        return ranks[card % 9] + " " + suits[card / 9]
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: width * 0.14, style: .continuous)
        ZStack {
            if faceDown {
                shape.fill(store.meColor)
                shape.strokeBorder(store.meColor.onAccent.opacity(0.65), lineWidth: 1.2).padding(3)
                Image(systemName: "diamond.fill").font(.system(size: width * 0.4))
                    .foregroundStyle(store.meColor.onAccent)
            } else {
                shape.fill(Color(hex: "FFFEF9"))
                VStack(spacing: 0) {
                    Text(Durak.ranks[id % 9]).font(.system(size: width * 0.37, weight: .semibold, design: .rounded))
                    Text(Durak.suits[id / 9]).font(.system(size: width * 0.46))
                }
                .foregroundStyle(Durak.isRed(id) ? Color(hex: "B22731") : Color(hex: "152037"))
            }
            shape.strokeBorder(highlight ? Pal.meText : Color.black.opacity(0.23), lineWidth: highlight ? 2.5 : 1)
        }
        .frame(width: width, height: width * 1.4)
        .shadow(color: .black.opacity(0.15), radius: 2, y: 1.5)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(faceDown ? "Закрытая карта" : Self.spoken(id)))
    }
}

struct DurakBoard: View {
    @VDMotionActive private var motionActive
    @EnvironmentObject var store: Store
    @Environment(\.dynamicTypeSize) private var type
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 48
    let m: GameMatch
    let send: (Int) -> Void

    private var myHand: [Int] {
        let trump = m.aux ?? 0
        func order(_ c: Int) -> Int { (c / 9 == trump ? 100 : 0) + (c % 9) * 4 + c / 9 }
        return Durak.hand(m.board, .me).sorted { order($0) < order($1) }
    }
    private var table: [Int] { m.table ?? [] }
    private var mine: Bool { m.state == .playing && m.turn == .me }
    private var attacking: Bool { m.starter == .me }
    private var taking: Bool { Durak.isTaking(m) }
    private var width: CGFloat { min(82, max(46, scale)) }

    var body: some View {
        let playable = Set(Durak.playable(m, who: .me))
        VStack(spacing: 16) {
            deck
            if !table.isEmpty { tricks }
            if m.state == .playing {
                Text(instruction).font(.subheadline).foregroundStyle(Pal.ink2).multilineTextAlignment(.center)
                if mine {
                    if taking {
                        Button { send(102) } label: { Text("Отдать карты").bigButton() }
                            .accessibilityIdentifier("games.durak.give")
                    } else if attacking, !table.isEmpty, Durak.firstOpen(m) == nil {
                        Button { send(100) } label: { Text("Бито").bigButton() }
                            .accessibilityIdentifier("games.durak.beaten")
                    } else if !attacking, Durak.firstOpen(m) != nil {
                        Button { send(101) } label: { Text("Беру").bigButton() }
                            .accessibilityIdentifier("games.durak.take")
                    }
                }
            }
            hand(playable)
        }
        .animation(motionActive ? Motion.curve(0.22) : nil, value: m.moves)
    }

    private var deck: some View {
        let deck = m.extra ?? []
        let opponent = Durak.hand(m.board, .partner).count
        let trump = m.aux ?? 0
        let layout = type >= .xLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                                     : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            HStack(spacing: 10) {
                if let card = deck.last {
                    ZStack {
                        PlayingCard(id: card, width: 40).rotationEffect(.degrees(90)).offset(x: 12)
                        if deck.count > 1 { PlayingCard(id: 0, faceDown: true, width: 40).offset(x: -10) }
                    }
                    .frame(width: 78, height: 64)
                    .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Козырь \(Durak.suits[trump])").font(.headline).foregroundStyle(Pal.ink)
                        .accessibilityLabel(Text("Козырь: " + ["трефы", "бубны", "червы", "пики"][trump]))
                    Text("В колоде: \(deck.count)").font(.footnote).foregroundStyle(Pal.muted)
                }
            }
            Text("У соперника: \(opponent)").font(.subheadline.weight(.medium))
                .foregroundStyle(Pal.ink2).frame(maxWidth: .infinity, alignment: .leading)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12).card()
    }

    private var tricks: some View {
        let w = width, step = w * 0.52
        let columns = [GridItem(.adaptive(minimum: w + step), spacing: 8)]
        return LazyVGrid(columns: columns, spacing: 10) {
            ForEach(Array(stride(from: 0, to: table.count, by: 2)), id: \.self) { i in
                let beat = table[i + 1]
                ZStack(alignment: .topLeading) {
                    PlayingCard(id: table[i], width: w)
                    if beat >= 0 {
                        PlayingCard(id: beat, width: w).offset(x: step, y: step)
                    }
                }
                .frame(width: w + step, height: w * 1.4 + step, alignment: .topLeading)
                .accessibilityElement(children: .combine)
                .transition(motionActive ? .opacity : .identity)
            }
        }
        .padding(12).card()
    }

    private func hand(_ playable: Set<Int>) -> some View {
        let cards = myHand
        return VStack(alignment: .leading, spacing: 10) {
            Text("Ваши карты: \(cards.count)").font(.subheadline.weight(.medium))
                .foregroundStyle(Pal.ink).accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: width), spacing: 4)], spacing: 10) {
                ForEach(cards, id: \.self) { card in
                    let allowed = playable.contains(card)
                    Button { send(card) } label: {
                        PlayingCard(id: card, highlight: allowed, width: width)
                            .offset(y: allowed ? -4 : 0)
                            .overlay(alignment: .bottom) {
                                if allowed { Capsule().fill(Pal.meText).frame(width: 16, height: 3).offset(y: 2) }
                            }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle()).disabled(!allowed)
                    .accessibilityLabel(Text(PlayingCard.spoken(card)))
                    .accessibilityIdentifier("games.durak.card.\(card)")
                }
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var instruction: String {
        if taking {
            return mine ? "Можно подкинуть ещё или отдать карты." : "Ждём, пока партнёр закончит подкидывать."
        }
        if !mine { return attacking ? "Соперник отбивается." : "Ждём атаку." }
        if !attacking { return "Побейте карту старшей той же масти или козырем. Либо нажмите «Беру»." }
        return table.isEmpty ? "Начните с любой карты." : "Подкиньте карту того же достоинства или нажмите «Бито»."
    }
}

// MARK: - Найди пару

struct MemoryBoard: View {
    @VDMotionActive private var motionActive
    @EnvironmentObject var store: Store
    let m: GameMatch
    let send: (Int) -> Void
    let enabled: Bool

    var body: some View {
        let a = m.board.filter { $0 == 1 }.count / 2
        let b = m.board.filter { $0 == 2 }.count / 2
        VStack(spacing: 14) {
            VDGameScores(a: a, b: b)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                ForEach(0..<16, id: \.self) { i in card(i) }
            }
            if m.state == .playing {
                Text(instruction).font(.footnote).foregroundStyle(Pal.ink2).multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: 420)
    }

    private var instruction: String {
        if m.aux != nil { return "Не совпало. Следующий игрок может выбрать любую непарную карту." }
        return m.board.contains(3) ? "Теперь откройте вторую карту." : "Найдите две одинаковые картинки."
    }

    private func card(_ i: Int) -> some View {
        let v = m.board[i]
        let shape = RoundedRectangle(cornerRadius: Theme.r(14), style: .continuous)
        let face = v == 0 ? "" : (m.extra.map { MemoryGame.faces[$0[i]] } ?? "")
        let who: Who? = (v == 1 || v == 2) ? GameLogic.owner(v) : nil
        let claimed = who.map { ", пара: \(store.name($0))" } ?? ""
        return Button { send(i) } label: {
            ZStack {
                if v == 0 {
                    shape.fill(Pal.meWash)
                    shape.strokeBorder(Pal.meText.opacity(0.4), lineWidth: 1)
                    Image(systemName: "questionmark").font(.system(size: 24, weight: .medium))
                        .foregroundStyle(Pal.meText)
                } else {
                    shape.fill(Pal.card)
                    Text(face).font(.system(size: 34))
                    if let who {
                        shape.strokeBorder(who == .me ? Pal.meText : Pal.partnerText, lineWidth: 2)
                            .overlay(alignment: .topTrailing) {
                                VDGameToken(owner: v, color: store.color(who)).frame(width: 16, height: 16).padding(4)
                            }
                    }
                }
            }
            .aspectRatio(0.86, contentMode: .fit)
            .contentShape(Rectangle())
            .id(v)
            .transition(motionActive ? .scale(scale: 0.90).combined(with: .opacity) : .identity)
            .animation(motionActive ? Motion.curve(0.18) : nil, value: v)
        }
        .buttonStyle(PressStyle())
        .disabled(!enabled || (v != 0 && !(v == 3 && m.aux != nil)))
        .accessibilityLabel(Text("Карточка \(i + 1)"))
        .accessibilityValue(Text(v == 0 ? "Закрыта" : face + claimed))
        .accessibilityIdentifier("games.memory.\(i)")
    }
}

// MARK: - Камень-ножницы-бумага

struct RPSBoard: View {
    @VDMotionActive private var motionActive
    @EnvironmentObject var store: Store
    @Environment(\.dynamicTypeSize) private var type
    let m: GameMatch
    private let items = [(1, "✊", "Камень"), (2, "✌️", "Ножницы"), (3, "✋", "Бумага")]

    private var mine: Int { m.board[0] }
    private var theirs: Int { m.board[1] }
    private var done: Bool { mine != 0 && theirs != 0 }

    var body: some View {
        let e = m.extra ?? [0, 0, 1]
        VStack(spacing: 16) {
            VDGameScores(a: e[0], b: e[1])
            HStack(spacing: 16) {
                hand(mine, who: .me)
                hand(done ? theirs : 0, who: .partner)
            }
            .frame(maxWidth: 340)
            Text(resultText).font(.headline).foregroundStyle(Pal.ink)
                .fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.center)
            if m.state == .playing {
                if GameLogic.canAct(m, as: .me) {
                    if done { Text("Ваш ход в раунде \(e[2])").font(.subheadline).foregroundStyle(Pal.ink2) }
                    controls
                }
                Text("Первый, кто выиграет два раунда, побеждает в партии.")
                    .font(.footnote).foregroundStyle(Pal.muted).multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: 440)
        .animation(motionActive ? Motion.curve(0.22) : nil, value: m.moves)
    }

    private var controls: some View {
        let layout = type >= .xLarge ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            ForEach(items, id: \.0) { item in
                Button {
                    store.move(m.id, item.0, by: .me, expectedMoves: m.moves)
                } label: {
                    let content = type >= .xLarge ? AnyLayout(HStackLayout(spacing: 12)) : AnyLayout(VStackLayout(spacing: 5))
                    content {
                        Text(item.1).font(.system(size: 32))
                        Text(item.2).font(.subheadline.weight(.medium)).foregroundStyle(Pal.ink)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44).padding(.vertical, 10)
                    .card().contentShape(Rectangle())
                }
                .buttonStyle(PressStyle()).accessibilityLabel(Text(item.2))
                .accessibilityIdentifier("games.rps.\(item.0)")
            }
        }
    }

    private func hand(_ choice: Int, who: Who) -> some View {
        let item = items.first { $0.0 == choice }
        let hidden = who == .partner && !done && theirs != 0
        let value = item?.2 ?? (hidden ? "Выбор скрыт" : "Нет хода")
        return ZStack {
            Circle().fill(who == .me ? Pal.meWash : Pal.partnerWash)
            if let item {
                Text(item.1).font(.system(size: 60))
                    .transition(motionActive ? .scale(scale: 0.82).combined(with: .opacity) : .identity)
            } else {
                Image(systemName: hidden ? "lock.fill" : "questionmark")
                    .font(.system(size: 30, weight: .semibold)).foregroundStyle(Pal.ink2)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(store.name(who))).accessibilityValue(Text(value))
    }

    private var resultText: String {
        guard done else { return mine == 0 ? "Выберите ход" : "Ждём ход соперника" }
        guard let winner = RPS.outcome(mine, theirs) else { return "Ничья. Играем ещё!" }
        return winner == .me ? "Вы выиграли раунд!" : "Раунд за \(store.name(.partner))"
    }
}

// MARK: - Виселица

struct HangmanBoard: View {
    @VDMotionActive private var motionActive
    @EnvironmentObject var store: Store
    @ScaledMetric(relativeTo: .title3) private var letterWidth: CGFloat = 27
    @ScaledMetric(relativeTo: .headline) private var keyWidth: CGFloat = 44
    let m: GameMatch
    let send: (Int) -> Void
    @State private var input = ""
    @FocusState private var editing: Bool

    private var iSet: Bool { m.starter == .me }

    var body: some View {
        VStack(spacing: 16) {
            if let word = m.word {
                let guesses = m.guesses ?? ""
                let wrong = Hangman.wrongCount(m)
                Gallows(stage: wrong)
                    .stroke(Pal.ink, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                    .frame(width: 156, height: 142)
                    .transition(motionActive ? .opacity : .identity)
                    .accessibilityHidden(true)
                Text("Ошибок: \(wrong) из \(Hangman.maxWrong)")
                    .font(.subheadline.monospacedDigit()).foregroundStyle(Pal.ink2)
                slots(word: word, guesses: guesses)
                if !iSet, m.state == .playing {
                    keyboard(word: word, guesses: guesses)
                } else if iSet, m.state == .playing {
                    Text("Открытые буквы отмечены цветом.").font(.footnote).foregroundStyle(Pal.muted)
                }
            } else if iSet {
                editor
            } else {
                Image(systemName: "character.textbox").font(.largeTitle).foregroundStyle(Pal.meText)
                    .accessibilityHidden(true)
                Text("Здесь появятся клетки для букв.").font(.body).foregroundStyle(Pal.ink2)
            }
        }
        .frame(maxWidth: 480).multilineTextAlignment(.center)
    }

    private var editor: some View {
        let entered = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = Hangman.normalize(entered)
        let lettersOnly = normalized == entered.uppercased().replacingOccurrences(of: "Ё", with: "Е")
        let canSave = lettersOnly && (3...14).contains(normalized.count)
        return VStack(spacing: 12) {
            Text("От 3 до 14 русских букв. «Ё» считается за «Е».")
                .font(.subheadline).foregroundStyle(Pal.ink2)
            TextField("Слово", text: $input)
                .textInputAutocapitalization(.characters).autocorrectionDisabled().focused($editing)
                .foregroundStyle(Pal.ink).font(.title3)
                .padding(14).background(Pal.field, in: RoundedRectangle(cornerRadius: Theme.r(14)))
                .accessibilityLabel("Слово для партнёра")
            if !lettersOnly {
                Text("Введите одно слово без цифр, пробелов и знаков.")
                    .font(.footnote).foregroundStyle(Pal.ink)
            } else {
                Text("Букв: \(normalized.count) из 14").font(.footnote).foregroundStyle(Pal.muted)
            }
            Button {
                editing = false
                store.setHangmanWord(m.id, normalized)
            } label: {
                Text("Загадать").bigButton()
            }
            .disabled(!canSave)
            .accessibilityIdentifier("games.hangman.set")
        }
        .padding(16).card()
    }

    private func slots(word: String, guesses: String) -> some View {
        let minimum = max(24, letterWidth)
        let columns = [GridItem(.adaptive(minimum: minimum), spacing: 4)]
        let ideal = (minimum + 4) * CGFloat(word.count) - 4
        return LazyVGrid(columns: columns, spacing: 8) {
            ForEach(Array(word.enumerated()), id: \.offset) { index, ch in
                let correct = guesses.contains(ch)
                let shown = correct || m.state != .playing || iSet
                let value = shown ? String(ch) : ""
                Text(value.isEmpty ? " " : value)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(correct ? Pal.meText : Pal.ink)
                    .frame(maxWidth: .infinity, minHeight: 36).padding(.bottom, 4)
                    .background(correct ? Pal.meWash : Pal.field, in: RoundedRectangle(cornerRadius: Theme.r(6)))
                    .overlay(alignment: .bottom) {
                        if !correct { Capsule().fill(Pal.muted).frame(height: 2).padding(.horizontal, 3) }
                    }
                    .accessibilityLabel(Text("Буква \(index + 1)"))
                    .accessibilityValue(Text(shown ? value : "Скрыта"))
            }
        }
        .frame(maxWidth: max(minimum, ideal))
    }

    private func keyboard(word: String, guesses: String) -> some View {
        let columns = [GridItem(.adaptive(minimum: max(44, keyWidth)), spacing: 6)]
        return LazyVGrid(columns: columns, spacing: 6) {
            ForEach(Array(Hangman.alphabet.enumerated()), id: \.offset) { index, ch in
                let used = guesses.contains(ch)
                let matched = used && word.contains(ch)
                let value = used ? (matched ? "Угадана" : "Нет в слове") : "Не выбрана"
                Button { send(index) } label: {
                    Text(String(ch)).font(.headline)
                        .foregroundStyle(matched ? Pal.meText : (used ? Pal.muted : Pal.ink))
                        .strikethrough(used && !matched)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(matched ? Pal.meWash : (used ? Pal.field : Pal.card),
                                    in: RoundedRectangle(cornerRadius: Theme.r(10)))
                        .overlay(alignment: .topTrailing) {
                            if matched {
                                Image(systemName: "checkmark").font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(Pal.meText).padding(4)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .disabled(used || m.turn != .me)
                .accessibilityLabel(Text(String(ch))).accessibilityValue(Text(value))
                .accessibilityIdentifier("games.hangman.\(index)")
            }
        }
    }
}

struct Gallows: Shape {
    let stage: Int
    func path(in r: CGRect) -> Path {
        var p = Path()
        let w = r.width, h = r.height
        if stage >= 0 { p.move(to: CGPoint(x: 0, y: h)); p.addLine(to: CGPoint(x: w * 0.55, y: h)) }
        p.move(to: CGPoint(x: w * 0.15, y: h)); p.addLine(to: CGPoint(x: w * 0.15, y: 0))
        p.move(to: CGPoint(x: w * 0.15, y: 0)); p.addLine(to: CGPoint(x: w * 0.6, y: 0))
        p.move(to: CGPoint(x: w * 0.6, y: 0)); p.addLine(to: CGPoint(x: w * 0.6, y: h * 0.15))
        if stage >= 1 { p.addEllipse(in: CGRect(x: w * 0.6 - 14, y: h * 0.15, width: 28, height: 28)) }
        if stage >= 2 { p.move(to: CGPoint(x: w * 0.6, y: h * 0.15 + 28)); p.addLine(to: CGPoint(x: w * 0.6, y: h * 0.58)) }
        if stage >= 3 { p.move(to: CGPoint(x: w * 0.6, y: h * 0.3)); p.addLine(to: CGPoint(x: w * 0.6 - 22, y: h * 0.46)) }
        if stage >= 4 { p.move(to: CGPoint(x: w * 0.6, y: h * 0.3)); p.addLine(to: CGPoint(x: w * 0.6 + 22, y: h * 0.46)) }
        if stage >= 5 { p.move(to: CGPoint(x: w * 0.6, y: h * 0.58)); p.addLine(to: CGPoint(x: w * 0.6 - 20, y: h * 0.8)) }
        if stage >= 6 { p.move(to: CGPoint(x: w * 0.6, y: h * 0.58)); p.addLine(to: CGPoint(x: w * 0.6 + 20, y: h * 0.8)) }
        if stage >= 7 {
            let x = w * 0.6, y = h * 0.15 + 19
            p.move(to: CGPoint(x: x - 5, y: y))
            p.addQuadCurve(to: CGPoint(x: x + 5, y: y), control: CGPoint(x: x, y: y - 5))
        }
        return p
    }
}
