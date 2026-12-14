import SwiftUI

// MARK: - Действия в хранилище

extension Store {
    @discardableResult
    func newMatch(_ k: GameKind, starter: Who = .me) -> GameMatch {
        let m = GameLogic.make(k, starter: starter)
        data.matches.append(m)
        tap()
        return m
    }

    func match(_ id: UUID) -> GameMatch? { data.matches.first { $0.id == id } }

    func move(_ id: UUID, _ index: Int, by who: Who, expectedMoves: Int? = nil) {
        guard let i = data.matches.firstIndex(where: { $0.id == id }),
              expectedMoves == nil || expectedMoves == data.matches[i].moves,
              !data.matches[i].kind.needsPair || who == .me,
              let n = GameLogic.play(data.matches[i], move: index, by: who) else { return }
        data.matches[i] = n
        if n.state == .won { success() } else { tap() }
    }

    func setHangmanWord(_ id: UUID, _ word: String) {
        guard let i = data.matches.firstIndex(where: { $0.id == id }),
              let n = Hangman.setWord(data.matches[i], word: word, by: .me) else { return }
        data.matches[i] = n
        success()
    }

    func readyFleet(_ id: UUID, layout: [Int]) {
        guard let i = data.matches.firstIndex(where: { $0.id == id }),
              let n = Battleship.ready(data.matches[i], layout: layout, by: .me) else { return }
        data.matches[i] = n
        success()
    }

    func deleteMatch(_ id: UUID) { data.matches.removeAll { $0.id == id } }

    func myTurnCount() -> Int {
        data.matches.filter { GameLogic.canAct($0, as: .me) }.count
    }
}

// MARK: - Каталог и продолжение партии

/// Единая подпись для списка и доски. Для одновременного выбора нет одного «чей ход».
private struct VDGameStatus {
    let title: String
    let spotlight: Who?

    init(_ m: GameMatch, local: Bool, me: String, partner: String) {
        func name(_ w: Who) -> String { w == .me ? me : partner }
        switch m.state {
        case .won:
            title = m.winner.map { "Победа: \(name($0))" } ?? "Партия завершена"
            spotlight = m.winner
        case .draw:
            title = "Ничья"
            spotlight = nil
        case .playing:
            switch m.kind {
            case .rps:
                let round = max(1, m.extra?.last ?? 1)
                let complete = m.board.count == 2 && !m.board.contains(0)
                title = complete ? "Раунд \(max(1, round - 1)) завершён" : "Раунд \(round)"
                spotlight = nil
            case .battleship where !Battleship.bothReady(m):
                let ready = ((m.aux ?? 0) & 1) != 0
                title = ready ? "Ждём второй флот" : "Расставьте корабли"
                spotlight = ready ? .partner : .me
            case .hangman where m.word == nil:
                title = m.starter == .me ? "Загадайте слово" : "\(partner) загадывает слово"
                spotlight = m.starter
            case .hangman:
                title = m.starter == .me ? "\(partner) угадывает" : "Угадывайте слово"
                spotlight = m.turn
            case .durak where m.turn == .me:
                title = m.starter == .me ? "Ваша атака" : "Ваша защита"
                spotlight = .me
            default:
                title = local || m.turn == .partner ? "Ход: \(name(m.turn))" : "Ваш ход"
                spotlight = m.turn
            }
        }
    }
}

struct GamesView: View {
    @VDMotionActive private var motionActive
    @EnvironmentObject var store: Store
    @EnvironmentObject var sync: SyncEngine
    @Environment(\.dynamicTypeSize) private var type
    @ScaledMetric(relativeTo: .subheadline) private var titleSpace: CGFloat = 38
    @State private var openID: UUID?
    @State private var appeared = false
    @State private var allPlaying = false
    @State private var allFinished = false

    private var local: Bool { !sync.isPaired && sync.status == .notPaired }
    private var columns: [GridItem] {
        if type.isAccessibilitySize { return [GridItem(.flexible())] }
        let minimum: CGFloat = type >= .xxLarge ? 212 : 140
        return [GridItem(.adaptive(minimum: minimum), spacing: 12, alignment: .top)]
    }

    var body: some View {
        let ordered = store.data.matches.sorted { $0.updated > $1.updated }
        let playing = ordered.filter { $0.state == .playing }
        let finished = ordered.filter { $0.state != .playing }
        Screen {
            scoreboard
            if !playing.isEmpty {
                SectionTitle("Продолжить")
                matches(playing, active: true, expanded: $allPlaying)
            }
            SectionTitle("Новая партия")
            if sync.partnerOnServer == nil {
                Label(local ? "Играйте по очереди на одном устройстве. Для игр с замком подключите пару."
                            : "Когда партнёр присоединится, откроются игры с замком.",
                      systemImage: local ? "person.2" : "clock")
                    .font(.footnote).foregroundStyle(Pal.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
                ForEach(Array(GameKind.allCases.enumerated()), id: \.element) { index, kind in
                    gameTile(kind, index: index)
                }
            }
            if !finished.isEmpty {
                SectionTitle("Сыграны")
                matches(finished, active: false, expanded: $allFinished)
            }
        }
        .onAppear { appeared = true }
        .navigationTitle("Игры")
        .navigationDestination(item: $openID) { id in MatchView(matchID: id) }
    }

    private func gameTile(_ kind: GameKind, index: Int) -> some View {
        let locked = kind.needsPair && sync.partnerOnServer == nil
        let shown = appeared || !motionActive
        return Button {
            guard openID == nil, !kind.needsPair || sync.partnerOnServer != nil else { return }
            openID = store.newMatch(kind).id
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                VDGameArt(kind: kind)
                    .frame(maxWidth: .infinity).frame(height: 76)
                    .background(Pal.field, in: RoundedRectangle(cornerRadius: Theme.r(13), style: .continuous))
                Text(kind.title)
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Pal.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(minHeight: type.isAccessibilitySize ? 0 : titleSpace, alignment: .topLeading)
                Group {
                    if locked { Label("Нужна пара", systemImage: "lock.fill") }
                    else { Text(kind.blurb) }
                }
                .font(.caption).foregroundStyle(Pal.muted)
                .fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.leading)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .card()
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .disabled(locked)
        .accessibilityLabel(Text(kind.title))
        .accessibilityHint(Text(locked ? "Нужно подключить пару" : "Начать новую партию"))
        .accessibilityIdentifier("games.new.\(kind.rawValue)")
        .opacity(shown ? 1 : 0).offset(y: shown ? 0 : 10)
        .animation(motionActive ? Motion.curve(0.26).delay(Double(min(index, 6)) * 0.025) : nil, value: appeared)
    }

    private var scoreboard: some View {
        let a = store.wins(.me), b = store.wins(.partner)
        return VStack(spacing: 10) {
            HStack {
                Text("Победы").font(.headline).foregroundStyle(Pal.ink)
                Spacer(minLength: 4)
                Image(systemName: "trophy").foregroundStyle(Pal.muted).accessibilityHidden(true)
            }
            VDGameScores(a: a, b: b, avatars: true)
            if a + b > 0 {
                GeometryReader { proxy in
                    let part = proxy.size.width * CGFloat(a) / CGFloat(max(1, a + b))
                    HStack(spacing: 0) {
                        store.meColor.frame(width: part)
                        store.partnerColor
                    }
                    .clipShape(Capsule())
                }
                .frame(height: 4)
                .accessibilityHidden(true)
                .animation(motionActive ? Motion.curve(0.25) : nil, value: a + b)
            }
        }
        .padding(16).card()
    }

    private func matches(_ rows: [GameMatch], active: Bool, expanded: Binding<Bool>) -> some View {
        let limit = active ? 2 : 5
        let visible = Array(rows.prefix(expanded.wrappedValue ? rows.count : limit))
        let newest = Dictionary(grouping: rows, by: \.kind).compactMapValues { $0.first?.id }
        return LazyVStack(spacing: 0) {
            ForEach(visible) { m in
                matchRow(m, active: active, latest: newest[m.kind] == m.id)
                if m.id != visible.last?.id { Divider().padding(.horizontal, 12) }
            }
            if rows.count > limit {
                Button(expanded.wrappedValue ? "Свернуть" : "Ещё \(rows.count - limit)") {
                    expanded.wrappedValue.toggle()
                }
                .frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(Pal.meText)
            }
        }
        .card()
    }

    private func matchRow(_ m: GameMatch, active: Bool, latest: Bool) -> some View {
        let available = !m.kind.needsPair || sync.partnerOnServer != nil
        let valid = GameLogic.isValid(m)
        let badge = valid && available && !local && GameLogic.canAct(m, as: .me)
        let label = VDGameStatus(m, local: local, me: store.name(.me), partner: store.name(.partner))
        let subtitle = !valid ? "Нужна другая версия игры" : (available ? label.title : "Нужна пара")
        let prefix = active ? "games.playing." : "games.finished."
        let suffix = latest ? "" : "." + m.id.uuidString
        return Button { openID = m.id } label: {
            HStack(spacing: 12) {
                if !type.isAccessibilitySize {
                    VDGameArt(kind: m.kind).frame(width: 56, height: 40)
                        .background(Pal.field, in: RoundedRectangle(cornerRadius: Theme.r(10)))
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(m.kind.title).font(.body.weight(.medium)).foregroundStyle(Pal.ink)
                    Text(subtitle).font(.footnote.weight(badge ? .semibold : .regular))
                        .foregroundStyle(badge ? Pal.meText : Pal.muted)
                    Text(m.updated.agoText).font(.caption).foregroundStyle(Pal.muted)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Pal.muted)
            }
            .multilineTextAlignment(.leading)
            .padding(14).contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(Text("\(m.kind.title). \(subtitle). \(m.updated.agoText)"))
        .accessibilityIdentifier(prefix + m.kind.rawValue + suffix)
    }
}

// MARK: - Партия

struct MatchView: View {
    @VDMotionActive private var motionActive
    @EnvironmentObject var store: Store
    @EnvironmentObject var sync: SyncEngine
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var type
    @State private var confirmDelete = false
    @State private var startedRematch = false
    @State private var celebration: UUID?
    let matchID: UUID

    private var m: GameMatch? { store.match(matchID) }
    private var hotSeat: Bool { !sync.isPaired && sync.status == .notPaired }
    private func available(_ m: GameMatch) -> Bool { !m.kind.needsPair || sync.partnerOnServer != nil }

    var body: some View {
        Group {
            if let m {
                if !GameLogic.isValid(m) {
                    unavailable("Эта версия не может открыть партию", "Сохранение осталось на месте. Проверьте обновления приложения.")
                } else if !available(m) {
                    unavailable("Нужна пара", "Подключите второго участника, чтобы вернуться к партии.")
                } else {
                    table(m)
                }
            } else {
                unavailable("Партия удалена", "Вернитесь к списку игр.")
            }
        }
        .background(ThemeBackground())
        .overlay {
            if let m, m.state == .won, celebration == m.id, let winner = m.winner {
                ConfettiBurst(colors: [store.color(winner), store.partnerColor, Pal.meText, Pal.partnerText])
                    .id(m.id)
            }
        }
        .navigationTitle(m?.kind.title ?? "Игра")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if m != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Удалить партию", role: .destructive) { confirmDelete = true }
                    } label: {
                        Image(systemName: "ellipsis.circle").frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityLabel("Действия с партией")
                    .confirmationDialog("Удалить партию?", isPresented: $confirmDelete, titleVisibility: .visible) {
                        Button("Удалить", role: .destructive) { store.deleteMatch(matchID); dismiss() }
                        Button("Отмена", role: .cancel) {}
                    }
                }
            }
        }
        .onChange(of: m) { previous, current in
            guard let previous, let current, previous.id == current.id, previous.state == .playing else { return }
            if current.state == .won, motionActive { celebration = matchID }
            // Свой ход уже дал отклик в Store. Готовность флота и загаданное
            // слово, наоборот, могут передать ход без изменения счётчика.
            guard !hotSeat, available(current), !GameLogic.canAct(previous, as: .me) else { return }
            if current.state != .playing || GameLogic.canAct(current, as: .me) { store.tap() }
        }
    }

    private func unavailable(_ title: String, _ detail: String) -> some View {
        ScrollView {
            EmptyState(icon: "gamecontroller", title: title, text: detail).padding(20)
        }
    }

    private func table(_ m: GameMatch) -> some View {
        GeometryReader { proxy in
            let wide = proxy.size.width >= 780 && !type.isAccessibilitySize
            let layout = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 24)) : AnyLayout(VStackLayout(spacing: 16))
            ScrollView {
                layout {
                    VStack(spacing: 14) {
                        header(m)
                        if wide { footer(m) }
                    }
                    .frame(maxWidth: wide ? 238 : 540)
                    VStack(spacing: 16) {
                        board(m)
                        if !wide { footer(m) }
                    }
                    .frame(maxWidth: 540)
                }
                .padding(.horizontal, proxy.size.width < 350 ? 6 : 14)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
        }
    }

    private func header(_ m: GameMatch) -> some View {
        let status = VDGameStatus(m, local: hotSeat, me: store.name(.me), partner: store.name(.partner))
        return TurnBanner(turn: status.spotlight, text: status.title, kind: m.kind, starter: m.starter)
    }

    @ViewBuilder private func footer(_ m: GameMatch) -> some View {
        if m.state != .playing {
            Button {
                guard !startedRematch, available(m), store.match(m.id) == m else { return }
                startedRematch = true
                store.newMatch(m.kind, starter: GameLogic.other(m.starter))
                dismiss()
            } label: { Text("Реванш").bigButton() }
            .disabled(startedRematch)
            .accessibilityIdentifier("games.rematch")
        } else if !hotSeat && sync.status == .offline {
            Label("Нет связи. Ходы сохраняются на устройстве.", systemImage: "wifi.slash")
                .font(.footnote).foregroundStyle(Pal.muted)
        } else if !hotSeat && sync.partnerOnServer == nil {
            Text("Ждём подключения партнёра").font(.footnote).foregroundStyle(Pal.muted)
        } else if !hotSeat && !canTap(m) && ![GameKind.battleship, .rps, .hangman, .durak].contains(m.kind) {
            HStack(spacing: 8) {
                Text("Ждём ход партнёра").font(.footnote).foregroundStyle(Pal.muted)
                TypingDots()
            }
        }
    }

    private func canTap(_ m: GameMatch) -> Bool {
        available(m) && GameLogic.canAct(m, as: hotSeat ? m.turn : .me)
    }

    private func tryMove(_ m: GameMatch, _ index: Int) {
        guard canTap(m) else { return }
        withAnimation(motionActive ? Motion.spring : nil) {
            store.move(m.id, index, by: hotSeat ? m.turn : .me, expectedMoves: m.moves)
        }
    }

    @ViewBuilder
    private func board(_ m: GameMatch) -> some View {
        let win = Set(GameLogic.winCells(m.kind, m.board) ?? [])
        switch m.kind {
        case .ttt: tttBoard(m, win)
        case .four: fourBoard(m, win)
        case .reversi: reversiBoard(m)
        case .dots: DotsBoard(m: m, send: { tryMove(m, $0) }, enabled: canTap(m))
        case .checkers: CheckersBoard(m: m, send: { tryMove(m, $0) }, enabled: canTap(m))
        case .battleship: BattleshipBoard(m: m)
        case .durak: DurakBoard(m: m, send: { tryMove(m, $0) })
        case .memory: MemoryBoard(m: m, send: { tryMove(m, $0) }, enabled: canTap(m))
        case .rps: RPSBoard(m: m)
        case .hangman: HangmanBoard(m: m, send: { tryMove(m, $0) })
        }
    }

    private func tttBoard(_ m: GameMatch, _ win: Set<Int>) -> some View {
        let enabled = canTap(m)
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)
        return LazyVGrid(columns: columns, spacing: 8) {
            ForEach(0..<9, id: \.self) { i in
                let piece = m.board[i]
                let isX = piece == GameLogic.piece(m.starter)
                let ink = piece == 1 ? Pal.meText : Pal.partnerText
                let fill = piece == 1 ? Pal.meWash : Pal.partnerWash
                let shape = RoundedRectangle(cornerRadius: Theme.r(16), style: .continuous)
                Button { tryMove(m, i) } label: {
                    ZStack {
                        shape.fill(piece == 0 ? Pal.field : fill)
                        if piece != 0 {
                            DrawnMark(isX: isX, color: ink)
                            if win.contains(i) {
                                shape.strokeBorder(ink, lineWidth: 3)
                            } else if m.last == i, win.isEmpty {
                                shape.strokeBorder(ink.opacity(0.55), lineWidth: 1.5)
                            }
                        }
                    }
                    .aspectRatio(1, contentMode: .fit)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .disabled(!enabled || piece != 0)
                .accessibilityLabel(Text("Строка \(i / 3 + 1), столбец \(i % 3 + 1)"))
                .accessibilityValue(Text(piece == 0 ? "Пусто" : (isX ? "Крестик" : "Нолик")))
                .accessibilityIdentifier("games.ttt.\(i)")
            }
        }
        .boardPanel()
        .frame(maxWidth: 420)
    }

    private func fourBoard(_ m: GameMatch, _ win: Set<Int>) -> some View {
        let valid = canTap(m) ? Set(GameLogic.validMoves(.four, m.board, m.turn)) : Set<Int>()
        return VStack(spacing: 10) {
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { column in
                    let allowed = valid.contains(column)
                    Button { tryMove(m, column) } label: {
                        VStack(spacing: 3) {
                            Image(systemName: allowed ? "arrow.down" : "minus")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(allowed ? Pal.meText : Pal.muted)
                                .frame(height: 26)
                            ForEach(0..<6, id: \.self) { row in
                                let i = row * 7 + column
                                DropDisc(owner: m.board[i], row: row, win: win.contains(i))
                            }
                        }
                        .padding(.horizontal, 2).padding(.bottom, 8)
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle())
                    .disabled(!allowed)
                    .accessibilityLabel(Text("Столбец \(column + 1)"))
                    .accessibilityValue(Text(columnValue(m, column)))
                    .accessibilityIdentifier("games.four.\(column)")
                }
            }
            .clipped().card()
            if !valid.isEmpty {
                Text("Нажмите на столбец, чтобы опустить фишку.")
                    .font(.footnote).foregroundStyle(Pal.muted)
            }
        }
        .frame(maxWidth: 480)
    }

    private func columnValue(_ m: GameMatch, _ column: Int) -> String {
        let names = (0..<6).reversed().compactMap { row -> String? in
            guard let who = GameLogic.owner(m.board[row * 7 + column]) else { return nil }
            return store.name(who)
        }
        return names.isEmpty ? "Пусто" : "Снизу вверх: " + names.joined(separator: ", ")
    }

    private func reversiBoard(_ m: GameMatch) -> some View {
        let moves = canTap(m) ? GameLogic.validMoves(.reversi, m.board, m.turn) : []
        let valid = Set(moves)
        return VStack(spacing: 12) {
            VDGameScores(a: m.board.filter { $0 == 1 }.count, b: m.board.filter { $0 == 2 }.count)
            VDGridBoard(count: 8) { i in
                let owner = m.board[i]
                let allowed = valid.contains(i)
                let value = GameLogic.owner(owner).map { store.name($0) } ?? (allowed ? "Можно поставить" : "Пусто")
                Button { tryMove(m, i) } label: {
                    ZStack {
                        Rectangle().fill(Color(hex: (i / 8 + i % 8).isMultiple(of: 2) ? "195D51" : "216C5D"))
                        Rectangle().strokeBorder(.black.opacity(0.2), lineWidth: 0.5)
                        FlipDisc(owner: owner, isLast: m.last == i)
                        if allowed {
                            Circle().strokeBorder(.white.opacity(0.96), lineWidth: 2)
                                .frame(width: 14, height: 14)
                            Circle().fill(.white).frame(width: 4, height: 4)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .disabled(!allowed)
                .accessibilityLabel(Text(VDGameCoordinate.text(i, count: 8)))
                .accessibilityValue(Text(value))
                .accessibilityIdentifier("games.reversi.\(i)")
            }
            if !moves.isEmpty {
                VDMovePicker(title: "Выбрать клетку", moves: moves, count: 8) { tryMove(m, $0) }
            }
        }
        .frame(maxWidth: 480)
    }
}
