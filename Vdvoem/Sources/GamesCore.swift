import Foundation

// MARK: - Правила игр (без интерфейса)
// Доска хранится глазами «я»: 1 — мои, 2 — партнёра. На втором телефоне синхронизация переворачивает данные (см. GameFlip).

enum GameLogic {
    static func other(_ w: Who) -> Who { w == .me ? .partner : .me }
    static func piece(_ w: Who) -> Int { w == .me ? 1 : 2 }
    static func owner(_ v: Int) -> Who? { v == 0 ? nil : (v % 2 == 1 ? .me : .partner) }

    // MARK: Создание партии

    static func make(_ k: GameKind, starter: Who) -> GameMatch {
        var m = GameMatch(kind: k, board: [], turn: starter, starter: starter)
        switch k {
        case .ttt, .four, .reversi:
            m.board = classicBoard(k)
        case .checkers:
            var b = Array(repeating: 0, count: 64)
            for r in 0..<8 { for c in 0..<8 where (r + c) % 2 == 1 {
                if r < 3 { b[r * 8 + c] = 2 } else if r > 4 { b[r * 8 + c] = 1 }
            } }
            m.board = b
        case .dots:
            m.board = Array(repeating: 0, count: 56)
        case .battleship:
            m.board = Array(repeating: 0, count: 400)
            m.aux = 0
        case .durak:
            var deck = Array(0..<36).shuffled()
            var b = Array(repeating: 0, count: 36)
            for _ in 0..<6 { b[deck.removeFirst()] = 1; b[deck.removeFirst()] = 2 }
            let trump = deck.last! / 9
            let lowest: (Int) -> Int? = { p in (0..<36).filter { b[$0] == p && $0 / 9 == trump }.map { $0 % 9 }.min() }
            let mine = lowest(1) ?? 99, theirs = lowest(2) ?? 99
            let att: Who = mine < theirs ? .me : (theirs < mine ? .partner : starter)
            m.board = b
            m.extra = deck
            m.aux = trump
            m.table = []
            m.starter = att
            m.turn = att
        case .memory:
            m.board = Array(repeating: 0, count: 16)
            m.extra = (0..<8).flatMap { [$0, $0] }.shuffled()
        case .rps:
            m.board = [0, 0]
            m.extra = [0, 0, 1]
        case .hangman:
            m.board = []
            m.word = nil
            m.guesses = ""
        }
        return m
    }

    // MARK: Ходы

    static func play(_ m: GameMatch, move: Int, by who: Who) -> GameMatch? {
        switch m.kind {
        case .ttt, .four, .reversi: return playClassic(m, move: move, by: who)
        case .checkers: return Checkers.play(m, move: move, by: who)
        case .dots: return Dots.play(m, move: move, by: who)
        case .battleship: return Battleship.play(m, move: move, by: who)
        case .durak: return Durak.play(m, move: move, by: who)
        case .memory: return MemoryGame.play(m, move: move, by: who)
        case .rps: return RPS.play(m, move: move, by: who)
        case .hangman: return Hangman.play(m, move: move, by: who)
        }
    }

    // MARK: Классика (крестики-нолики, 4 в ряд, реверси)

    static func classicBoard(_ k: GameKind) -> [Int] {
        var b = Array(repeating: 0, count: k.size.rows * k.size.cols)
        if k == .reversi { b[3 * 8 + 3] = 2; b[4 * 8 + 4] = 2; b[3 * 8 + 4] = 1; b[4 * 8 + 3] = 1 }
        return b
    }

    private static let dirs8 = [(-1, -1), (-1, 0), (-1, 1), (0, -1), (0, 1), (1, -1), (1, 0), (1, 1)]

    static func dropRow(_ b: [Int], col: Int, rows: Int, cols: Int) -> Int? {
        guard rows > 0, cols > 0, col >= 0, col < cols, b.count / cols == rows, b.count % cols == 0 else { return nil }
        for r in stride(from: rows - 1, through: 0, by: -1) where b[r * cols + col] == 0 { return r }
        return nil
    }

    static func flips(_ b: [Int], idx: Int, p: Int) -> [Int] {
        guard b.count == 64, b.indices.contains(idx), (1...2).contains(p), b[idx] == 0 else { return [] }
        let r0 = idx / 8, c0 = idx % 8
        var out: [Int] = []
        for (dr, dc) in dirs8 {
            var line: [Int] = []
            var r = r0 + dr, c = c0 + dc
            while r >= 0, r < 8, c >= 0, c < 8, b[r * 8 + c] == 3 - p {
                line.append(r * 8 + c)
                r += dr; c += dc
            }
            if !line.isEmpty, r >= 0, r < 8, c >= 0, c < 8, b[r * 8 + c] == p { out += line }
        }
        return out
    }

    /// Допустимые ходы: клетки (крестики-нолики, реверси) или столбцы (4 в ряд).
    static func validMoves(_ k: GameKind, _ b: [Int], _ who: Who) -> [Int] {
        guard b.count == k.size.rows * k.size.cols else { return [] }
        switch k {
        case .ttt: return b.indices.filter { b[$0] == 0 }
        case .four: return (0..<7).filter { b[$0] == 0 }
        case .reversi: return b.indices.filter { !flips(b, idx: $0, p: piece(who)).isEmpty }
        default: return []
        }
    }

    /// Выигрышная линия (для крестиков-ноликов и 4 в ряд).
    static func winCells(_ k: GameKind, _ b: [Int]) -> [Int]? {
        guard k == .ttt || k == .four else { return nil }
        let (rows, cols) = k.size
        guard b.count == rows * cols else { return nil }
        let need = k == .ttt ? 3 : 4
        for r in 0..<rows {
            for c in 0..<cols {
                let p = b[r * cols + c]
                if p == 0 { continue }
                for (dr, dc) in [(0, 1), (1, 0), (1, 1), (1, -1)] {
                    var cells = [r * cols + c]
                    var rr = r + dr, cc = c + dc
                    while rr >= 0, rr < rows, cc >= 0, cc < cols, b[rr * cols + cc] == p, cells.count < need {
                        cells.append(rr * cols + cc)
                        rr += dr; cc += dc
                    }
                    if cells.count == need { return cells }
                }
            }
        }
        return nil
    }

    private static func playClassic(_ m: GameMatch, move: Int, by who: Who) -> GameMatch? {
        guard canAct(m, as: who), validMoves(m.kind, m.board, who).contains(move) else { return nil }
        var n = m
        let p = piece(who)
        let (rows, cols) = m.kind.size
        var cell = move
        switch m.kind {
        case .ttt:
            n.board[move] = p
        case .four:
            guard let r = dropRow(m.board, col: move, rows: rows, cols: cols) else { return nil }
            cell = r * cols + move
            n.board[cell] = p
        case .reversi:
            for f in flips(m.board, idx: move, p: p) { n.board[f] = p }
            n.board[move] = p
        default: return nil
        }
        n.moves += 1
        n.last = cell
        n.updated = Date()
        switch m.kind {
        case .ttt, .four:
            if winCells(m.kind, n.board) != nil { n.state = .won; n.winner = who }
            else if !n.board.contains(0) { n.state = .draw }
            else { n.turn = other(who) }
        case .reversi:
            let opp = other(who)
            if !validMoves(.reversi, n.board, opp).isEmpty { n.turn = opp }
            else if !validMoves(.reversi, n.board, who).isEmpty { n.turn = who }
            else {
                let a = n.board.filter { $0 == 1 }.count, b = n.board.filter { $0 == 2 }.count
                if a == b { n.state = .draw } else { n.state = .won; n.winner = a > b ? .me : .partner }
            }
        default: break
        }
        return n
    }

    static func finish(_ m: inout GameMatch, winner: Who?) {
        m.winner = winner
        m.state = winner == nil ? .draw : .won
    }
}

// MARK: - Переворот данных для второго телефона

enum GameFlip {
    private static func swap12(_ v: Int) -> Int { v == 1 ? 2 : (v == 2 ? 1 : v) }

    static func flip(_ m: GameMatch) -> GameMatch {
        var x = m
        x.turn = m.turn.flipped
        x.starter = m.starter.flipped
        x.winner = m.winner?.flipped
        switch m.kind {
        case .ttt, .four, .reversi, .dots, .durak, .memory:
            x.board = m.board.map(swap12)
        case .checkers:
            x.board = m.board.reversed().map { v in v == 1 ? 2 : (v == 2 ? 1 : (v == 3 ? 4 : (v == 4 ? 3 : v))) }
            func rotate(_ i: Int) -> Int { (0..<64).contains(i) ? 63 - i : i }
            x.last = rotate(m.last)
            x.aux = m.aux.map(rotate)
            if var history = m.draughts {
                history.captured = history.captured.map(rotate)
                x.draughts = history
            }
        case .battleship:
            if m.board.count == 400 {
                x.board = Array(m.board[100..<200]) + Array(m.board[0..<100]) + Array(m.board[300..<400]) + Array(m.board[200..<300])
            }
            if let a = m.aux, (0...3).contains(a) { x.aux = ((a & 1) << 1) | ((a >> 1) & 1) }
        case .rps:
            if m.board.count == 2 { x.board = [m.board[1], m.board[0]] }
            if var e = m.extra, e.count == 3 { e.swapAt(0, 1); x.extra = e }
        case .hangman:
            break
        }
        return x
    }
}

// MARK: - Точки и квадратики (поле 4×4 клетки)
// board: 0..19 горизонтальные рёбра [r*4+c], 20..39 вертикальные [20 + r*5+c], 40..55 клетки [40 + r*4+c].

enum Dots {
    static func boxes(forEdge e: Int) -> [Int] {
        guard (0..<40).contains(e) else { return [] }
        var out: [Int] = []
        if e < 20 {
            let r = e / 4, c = e % 4
            if r > 0 { out.append((r - 1) * 4 + c) }
            if r < 4 { out.append(r * 4 + c) }
        } else {
            let i = e - 20, r = i / 5, c = i % 5
            if c > 0 { out.append(r * 4 + c - 1) }
            if c < 4 { out.append(r * 4 + c) }
        }
        return out
    }

    static func edges(ofBox b: Int) -> [Int] {
        guard (0..<16).contains(b) else { return [] }
        let r = b / 4, c = b % 4
        return [r * 4 + c, (r + 1) * 4 + c, 20 + r * 5 + c, 20 + r * 5 + c + 1]
    }

    static func play(_ m: GameMatch, move: Int, by who: Who) -> GameMatch? {
        guard m.kind == .dots, GameLogic.canAct(m, as: who), (0..<40).contains(move), m.board[move] == 0 else { return nil }
        var n = m
        n.board[move] = GameLogic.piece(who)
        var got = false
        for b in boxes(forEdge: move) where n.board[40 + b] == 0 && edges(ofBox: b).allSatisfy({ n.board[$0] != 0 }) {
            n.board[40 + b] = GameLogic.piece(who)
            got = true
        }
        n.moves += 1; n.last = move; n.updated = Date()
        if !n.board[40...].contains(0) {
            let a = n.board[40...].filter { $0 == 1 }.count, c = n.board[40...].filter { $0 == 2 }.count
            GameLogic.finish(&n, winner: a == c ? nil : (a > c ? .me : .partner))
        } else if !got {
            n.turn = GameLogic.other(who)
        }
        return n
    }
}

// MARK: - Шашки (русские)

struct CMove: Hashable { let from: Int; let to: Int; let cap: Int? }

enum Checkers {
    private static let dirs = [(-1, -1), (-1, 1), (1, -1), (1, 1)]
    private static func inb(_ r: Int, _ c: Int) -> Bool { r >= 0 && r < 8 && c >= 0 && c < 8 }

    static func moves(_ m: GameMatch) -> [CMove] {
        guard m.kind == .checkers, m.state == .playing else { return [] }
        return moves(m.board, who: m.turn, chain: m.aux, blocked: Set(m.draughts?.captured ?? []))
    }

    /// Пропущенные при серии фигуры пока нельзя ни пересекать, ни занимать.
    static func moves(_ b: [Int], who: Who, chain: Int?, blocked: Set<Int> = []) -> [CMove] {
        guard b.count == 64, chain.map({ b.indices.contains($0) }) ?? true else { return [] }
        var caps: [CMove] = [], quiet: [CMove] = []
        let squares = chain.map { [$0] } ?? Array(0..<64)
        let enemy = GameLogic.other(who)
        func empty(_ i: Int) -> Bool { b[i] == 0 && !blocked.contains(i) }
        for s in squares {
            let v = b[s]
            guard GameLogic.owner(v) == who, !blocked.contains(s) else { continue }
            let r = s / 8, c = s % 8
            for (dr, dc) in dirs {
                let rr = r + dr, cc = c + dc
                guard inb(rr, cc) else { continue }
                if v >= 3 {
                    var i = rr, j = cc
                    while inb(i, j), empty(i * 8 + j) {
                        if chain == nil { quiet.append(CMove(from: s, to: i * 8 + j, cap: nil)) }
                        i += dr; j += dc
                    }
                    guard inb(i, j), !blocked.contains(i * 8 + j), GameLogic.owner(b[i * 8 + j]) == enemy else { continue }
                    let cap = i * 8 + j
                    i += dr; j += dc
                    while inb(i, j), empty(i * 8 + j) {
                        caps.append(CMove(from: s, to: i * 8 + j, cap: cap))
                        i += dr; j += dc
                    }
                } else {
                    if chain == nil, dr == (who == .me ? -1 : 1), empty(rr * 8 + cc) {
                        quiet.append(CMove(from: s, to: rr * 8 + cc, cap: nil))
                    }
                    let r2 = rr + dr, c2 = cc + dc
                    if inb(r2, c2), GameLogic.owner(b[rr * 8 + cc]) == enemy, empty(r2 * 8 + c2) {
                        caps.append(CMove(from: s, to: r2 * 8 + c2, cap: rr * 8 + cc))
                    }
                }
            }
        }
        if caps.isEmpty { return quiet }
        return caps
    }

    // Ключ всегда записан со стороны начинающего: у обоих устройств он одинаков.
    private static func position(_ m: GameMatch) -> String {
        let view = m.starter == .me ? m : GameFlip.flip(m)
        var key = view.turn == .me ? "1" : "2"
        for i in view.board.indices where (i / 8 + i % 8) % 2 == 1 { key += String(view.board[i]) }
        return key
    }

    private static func shortEnding(_ b: [Int]) -> Bool {
        for side in 1...2 {
            let king = side + 2
            guard let square = b.firstIndex(of: king), !b.contains(side), b.lastIndex(of: king) == square else { continue }
            let enemy = 3 - side
            let count = b.filter { $0 == enemy || $0 == enemy + 2 }.count
            guard b.contains(enemy + 2) else { continue }
            if count <= 2 || (count == 3 && square / 8 + square % 8 == 7) { return true }
        }
        return false
    }

    /// Считаем полные ходы пары, а не отдельные прыжки. Выигрыш проверяем раньше ничьей.
    private static func adjudicate(_ n: inout GameMatch, from m: GameMatch, captured: Bool, promoted: Bool) {
        var h = m.draughts ?? .init()
        h.captured = []
        let key = position(n)
        if captured || promoted || n.board[n.last] < 3 {
            h.positions = [key]
        } else {
            if h.positions.isEmpty { h.positions = [position(m)] }
            h.positions.append(key)
        }
        h.unchanged = captured || promoted ? 0 : min(120, h.unchanged + 1)
        h.smallEndgame = !captured && !promoted && shortEnding(m.board) && shortEnding(n.board) ? h.smallEndgame + 1 : 0
        n.draughts = h
        let count = n.board.filter { $0 != 0 }.count
        let limit = (4...5).contains(count) ? 60 : 120
        let held = (4...7).contains(count) && n.board.contains(3) && n.board.contains(4) && h.unchanged >= limit
        let loneKing = GameLogic.piece(n.turn) + 2
        let alone = n.board.filter { GameLogic.owner($0) == n.turn }.count == 1 && n.board.contains(loneKing)
        let threeKings = alone && n.board.filter({ $0 == 7 - loneKing }).count >= 3 && h.unchanged >= 29
        if h.positions.count >= 31 || h.positions.filter({ $0 == key }).count >= 3 || h.smallEndgame >= 10 || held || threeKings {
            GameLogic.finish(&n, winner: nil)
        }
    }

    static func play(_ m: GameMatch, move: Int, by who: Who) -> GameMatch? {
        guard m.kind == .checkers, GameLogic.canAct(m, as: who), (0..<4096).contains(move) else { return nil }
        let from = move / 64, to = move % 64
        guard let mv = moves(m).first(where: { $0.from == from && $0.to == to }) else { return nil }
        var n = m
        let v = n.board[from]
        let promoted = v < 3 && to / 8 == (who == .me ? 0 : 7)
        n.board[to] = promoted ? v + 2 : v
        n.board[from] = 0
        n.moves += 1; n.last = to; n.updated = Date()
        if let c = mv.cap {
            n.board[c] = 0
            var h = n.draughts ?? .init()
            h.captured.append(c)
            n.draughts = h
            n.aux = to
            if !moves(n).isEmpty { return n }
        }
        n.aux = nil
        n.draughts?.captured = []
        let opp = GameLogic.other(who)
        if moves(n.board, who: opp, chain: nil).isEmpty {
            GameLogic.finish(&n, winner: who)
        } else {
            n.turn = opp
            adjudicate(&n, from: m, captured: mv.cap != nil, promoted: promoted)
        }
        return n
    }
}

// MARK: - Морской бой
// board (в моём виде): 0..99 мой флот, 100..199 флот соперника, 200..299 выстрелы по мне, 300..399 мои выстрелы.
// aux: бит 0 — я расставил, бит 1 — соперник расставил. Выстрелы: 1 — мимо, 2 — попадание.

enum Battleship {
    static let fleet = [4, 3, 3, 2, 2, 2, 1, 1, 1, 1]

    static func randomLayout() -> [Int] {
        for _ in 0..<24 {
            if let layout = attemptLayout() { return layout }
        }
        // Даже при неудачной серии случайных расстановок не заходим в рекурсию.
        var fallback = Array(repeating: 0, count: 100)
        for i in [0, 1, 2, 3, 5, 6, 7, 20, 21, 22, 24, 25, 27, 28, 40, 41, 43, 45, 47, 49] { fallback[i] = 1 }
        return fallback
    }

    private static func attemptLayout() -> [Int]? {
        var grid = Array(repeating: 0, count: 100)
        func free(_ r: Int, _ c: Int) -> Bool {
            for dr in -1...1 { for dc in -1...1 {
                let rr = r + dr, cc = c + dc
                if rr >= 0, rr < 10, cc >= 0, cc < 10, grid[rr * 10 + cc] != 0 { return false }
            } }
            return true
        }
        for len in fleet {
            var placed = false
            var tries = 0
            while !placed && tries < 500 {
                tries += 1
                let horiz = Bool.random()
                let r = Int.random(in: 0..<(horiz ? 10 : 11 - len)), c = Int.random(in: 0..<(horiz ? 11 - len : 10))
                let cells = (0..<len).map { horiz ? (r, c + $0) : (r + $0, c) }
                if cells.allSatisfy({ free($0.0, $0.1) }) {
                    for (rr, cc) in cells { grid[rr * 10 + cc] = 1 }
                    placed = true
                }
            }
            if !placed { return nil }
        }
        return grid
    }

    static func validLayout(_ grid: [Int]) -> Bool {
        guard grid.count == 100, grid.allSatisfy({ (0...1).contains($0) }),
              grid.filter({ $0 == 1 }).count == 20 else { return false }
        var seen = Set<Int>(), lengths = [Int]()
        for i in grid.indices where grid[i] == 1 && !seen.contains(i) {
            let cells = shipCells(grid, base: 0, from: i)
            guard cells.allSatisfy({ $0 / 10 == i / 10 }) || cells.allSatisfy({ $0 % 10 == i % 10 }) else { return false }
            for s in cells where s < 90 {
                if s % 10 > 0 && grid[s + 9] == 1 { return false }
                if s % 10 < 9 && grid[s + 11] == 1 { return false }
            }
            seen.formUnion(cells)
            lengths.append(cells.count)
        }
        return lengths.sorted(by: >) == fleet
    }

    static func ready(_ m: GameMatch, layout: [Int], by who: Who) -> GameMatch? {
        guard m.kind == .battleship, GameLogic.canAct(m, as: who), validLayout(layout) else { return nil }
        var n = m
        let bit = who == .me ? 1 : 2
        guard (n.aux ?? 0) & bit == 0 else { return nil }
        if who == .me { for i in 0..<100 { n.board[i] = layout[i] } }
        else { for i in 0..<100 { n.board[100 + i] = layout[i] } }
        n.aux = (n.aux ?? 0) | bit
        n.updated = Date()
        return n
    }

    static func bothReady(_ m: GameMatch) -> Bool { (m.aux ?? 0) == 3 }

    static func shipCells(_ b: [Int], base: Int, from: Int) -> [Int] {
        guard base >= 0, base <= b.count - 100, (0..<100).contains(from) else { return [] }
        var seen = Set<Int>(), stack = [from]
        while let s = stack.popLast() {
            if seen.contains(s) || b[base + s] != 1 { continue }
            seen.insert(s)
            let r = s / 10, c = s % 10
            if r > 0 { stack.append(s - 10) }
            if r < 9 { stack.append(s + 10) }
            if c > 0 { stack.append(s - 1) }
            if c < 9 { stack.append(s + 1) }
        }
        return Array(seen)
    }

    static func play(_ m: GameMatch, move: Int, by who: Who) -> GameMatch? {
        guard m.kind == .battleship, bothReady(m), GameLogic.canAct(m, as: who),
              (0..<100).contains(move) else { return nil }
        if who == .partner { return play(GameFlip.flip(m), move: move, by: .me).map(GameFlip.flip) }
        guard m.board[300 + move] == 0 else { return nil }
        var n = m
        n.moves += 1; n.last = move; n.updated = Date()
        if n.board[100 + move] == 1 {
            n.board[300 + move] = 2
            let ship = shipCells(n.board, base: 100, from: move)
            if ship.allSatisfy({ n.board[300 + $0] == 2 }) {
                for s in ship {
                    let r = s / 10, c = s % 10
                    for dr in -1...1 { for dc in -1...1 {
                        let rr = r + dr, cc = c + dc
                        if rr >= 0, rr < 10, cc >= 0, cc < 10, n.board[300 + rr * 10 + cc] == 0 { n.board[300 + rr * 10 + cc] = 1 }
                    } }
                }
            }
            let total = n.board[100..<200].filter { $0 == 1 }.count
            let hits = (0..<100).filter { n.board[100 + $0] == 1 && n.board[300 + $0] == 2 }.count
            if hits == total { GameLogic.finish(&n, winner: .me) }
        } else {
            n.board[300 + move] = 1
            n.turn = .partner
        }
        return n
    }
}

// MARK: - Дурак (подкидной, 36 карт)
// card = suit*9 + rank; suit: 0 ♣, 1 ♦, 2 ♥, 3 ♠; rank 0..8 = 6..Т.
// board[card]: 0 колода, 1 у меня, 2 у соперника, 3 на столе, 5 бито. extra — колода (первая — верхняя, последняя — козырь).
// table — пары [атака, защита или -1]. aux — козырная масть. starter — атакующий. Ходы: 0..35 карта, 100 «бито», 101 «беру», 102 «отдать карты».

enum Durak {
    static let suits = ["♣", "♦", "♥", "♠"]
    static let ranks = ["6", "7", "8", "9", "10", "В", "Д", "К", "Т"]
    static func name(_ c: Int) -> String { (0..<36).contains(c) ? ranks[c % 9] + suits[c / 9] : "?" }
    static func isRed(_ c: Int) -> Bool { c / 9 == 1 || c / 9 == 2 }

    static func hand(_ b: [Int], _ w: Who) -> [Int] { b.count == 36 ? b.indices.filter { b[$0] == GameLogic.piece(w) } : [] }

    static func beats(_ def: Int, _ att: Int, trump: Int) -> Bool {
        guard (0..<36).contains(def), (0..<36).contains(att), (0..<4).contains(trump) else { return false }
        if def / 9 == att / 9 { return def % 9 > att % 9 }
        return def / 9 == trump && att / 9 != trump
    }

    static func firstOpen(_ m: GameMatch) -> Int? {
        guard let t = m.table else { return nil }
        var i = 0
        while i + 1 < t.count { if t[i + 1] == -1 { return i }; i += 2 }
        return nil
    }

    static func isTaking(_ m: GameMatch) -> Bool {
        m.kind == .durak && m.state == .playing && m.turn == m.starter && firstOpen(m) != nil
    }

    static func canAttackWith(_ m: GameMatch, card: Int) -> Bool {
        guard (0..<36).contains(card) else { return false }
        let t = m.table ?? []
        let first = m.moves == t.filter { $0 >= 0 }.count + (isTaking(m) ? 1 : 0)
        let capacity = hand(m.board, GameLogic.other(m.starter)).count
        guard t.count / 2 < (first ? 5 : 6), t.filter({ $0 == -1 }).count < capacity else { return false }
        return t.isEmpty || t.contains { $0 >= 0 && $0 % 9 == card % 9 }
    }

    /// После «Беру» атакующий может подкинуть до лимита, но не обязан.
    static func playable(_ m: GameMatch, who: Who) -> [Int] {
        guard m.kind == .durak, m.state == .playing, m.turn == who else { return [] }
        let h = hand(m.board, who)
        if let open = firstOpen(m), !isTaking(m) {
            guard who != m.starter, let t = m.table, let trump = m.aux else { return [] }
            return h.filter { beats($0, t[open], trump: trump) }
        }
        guard who == m.starter else { return [] }
        return h.filter { canAttackWith(m, card: $0) }
    }

    private static func draw(_ n: inout GameMatch, _ w: Who) {
        var deck = n.extra ?? []
        while hand(n.board, w).count < 6, !deck.isEmpty { n.board[deck.removeFirst()] = GameLogic.piece(w) }
        n.extra = deck
    }

    private static func checkEnd(_ n: inout GameMatch) {
        guard (n.extra ?? []).isEmpty, (n.table ?? []).isEmpty else { return }
        let a = hand(n.board, .me).count, b = hand(n.board, .partner).count
        if a == 0 && b == 0 { GameLogic.finish(&n, winner: nil) }
        else if a == 0 { GameLogic.finish(&n, winner: .me) }
        else if b == 0 { GameLogic.finish(&n, winner: .partner) }
    }

    private static func giveCards(_ n: inout GameMatch) {
        let defender = GameLogic.other(n.starter)
        for c in n.table ?? [] where c >= 0 { n.board[c] = GameLogic.piece(defender) }
        n.table = []
        n.offersPickupThrows = nil
        draw(&n, n.starter)
        draw(&n, defender)
        n.turn = n.starter
        checkEnd(&n)
    }

    static func play(_ m: GameMatch, move: Int, by who: Who) -> GameMatch? {
        guard m.kind == .durak, GameLogic.canAct(m, as: who) else { return nil }
        var n = m
        let attacker = m.starter, defender = GameLogic.other(m.starter)
        var t = m.table ?? []
        n.moves += 1; n.updated = Date()
        if (0..<36).contains(move) {
            guard playable(m, who: who).contains(move) else { return nil }
            n.last = move
            n.board[move] = 3
            if who == attacker {
                t += [move, -1]
                n.offersPickupThrows = true
                n.turn = isTaking(m) ? attacker : defender
            } else if let open = firstOpen(m) {
                t[open + 1] = move
                n.offersPickupThrows = nil
                n.turn = attacker
            }
            n.table = t
            if isTaking(n), playable(n, who: attacker).isEmpty { giveCards(&n) }
            return n
        }
        if move == 100 {
            guard who == attacker, !t.isEmpty, firstOpen(m) == nil else { return nil }
            for c in t where c >= 0 { n.board[c] = 5 }
            n.table = []
            draw(&n, attacker); draw(&n, defender)
            n.starter = defender
            n.turn = defender
            checkEnd(&n)
            return n
        }
        if move == 101 {
            guard who == defender, firstOpen(m) != nil else { return nil }
            n.turn = attacker
            // Атакующий со старой версией ждёт немедленной передачи, иначе партия зависнет.
            if m.offersPickupThrows != true || playable(n, who: attacker).isEmpty { giveCards(&n) }
            return n
        }
        if move == 102, who == attacker, isTaking(m) {
            giveCards(&n)
            return n
        }
        return nil
    }
}

// MARK: - Найди пару
// board: 0 закрыта, 1/2 — угадана мной/соперником, 3 — открыта сейчас. extra — раскладка (номер картинки). aux — пара, показанная и не совпавшая (a*16+b).

enum MemoryGame {
    static let faces = ["🍓", "🐱", "🚀", "🌈", "🍕", "🎈", "🦄", "🌻"]

    static func play(_ m: GameMatch, move: Int, by who: Who) -> GameMatch? {
        guard m.kind == .memory, GameLogic.canAct(m, as: who), (0..<16).contains(move),
              let layout = m.extra else { return nil }
        var n = m
        if let p = n.aux { n.board[p / 16] = 0; n.board[p % 16] = 0; n.aux = nil }
        guard n.board[move] == 0 else { return nil }
        n.moves += 1; n.last = move; n.updated = Date()
        let open = (0..<16).filter { n.board[$0] == 3 }
        if open.isEmpty {
            n.board[move] = 3
        } else {
            let j = open[0]
            if layout[j] == layout[move] {
                n.board[j] = GameLogic.piece(who); n.board[move] = GameLogic.piece(who)
                if !n.board.contains(0) {
                    let a = n.board.filter { $0 == 1 }.count, b = n.board.filter { $0 == 2 }.count
                    GameLogic.finish(&n, winner: a == b ? nil : (a > b ? .me : .partner))
                }
            } else {
                n.board[move] = 3
                n.aux = j * 16 + move
                n.turn = GameLogic.other(who)
            }
        }
        return n
    }
}

// MARK: - Камень-ножницы-бумага
// board [мой выбор, выбор соперника]: 0 нет, 1 камень, 2 ножницы, 3 бумага. extra [мои победы, победы соперника, раунд].

enum RPS {
    static func outcome(_ a: Int, _ b: Int) -> Who? {
        guard (1...3).contains(a), (1...3).contains(b), a != b else { return nil }
        return (a == 1 && b == 2) || (a == 2 && b == 3) || (a == 3 && b == 1) ? .me : .partner
    }

    static func play(_ m: GameMatch, move: Int, by who: Who) -> GameMatch? {
        guard m.kind == .rps, GameLogic.canAct(m, as: who), (1...3).contains(move), var e = m.extra else { return nil }
        var n = m
        if n.board[0] != 0 && n.board[1] != 0 { n.board = [0, 0] }          // новый раунд
        let idx = who == .me ? 0 : 1
        guard n.board[idx] == 0 else { return nil }
        n.board[idx] = move
        n.updated = Date(); n.moves += 1
        if n.board[0] != 0 && n.board[1] != 0 {
            let a = n.board[0], b = n.board[1]
            if let winner = outcome(a, b) { e[winner == .me ? 0 : 1] += 1 }
            e[2] += 1
            n.extra = e
            if e[0] >= 2 { GameLogic.finish(&n, winner: .me) }
            else if e[1] >= 2 { GameLogic.finish(&n, winner: .partner) }
        }
        return n
    }
}

// MARK: - Виселица
// word — слово (заглавные), guesses — названные буквы. starter — загадавший, turn — угадывающий. Ход: номер буквы в алфавите.

enum Hangman {
    static let alphabet = Array("АБВГДЕЖЗИЙКЛМНОПРСТУФХЦЧШЩЪЫЬЭЮЯ")
    static let maxWrong = 7

    static func normalize(_ s: String) -> String {
        // При вставке «й» может состоять из «и» и отдельного знака краткости.
        let word = s.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            .precomposedStringWithCanonicalMapping.replacingOccurrences(of: "Ё", with: "Е")
        return word.allSatisfy { alphabet.contains($0) } ? word : ""
    }

    static func wrongCount(_ m: GameMatch) -> Int {
        guard let w = m.word, let g = m.guesses else { return 0 }
        return g.filter { !w.contains($0) }.count
    }

    static func setWord(_ m: GameMatch, word: String, by who: Who) -> GameMatch? {
        let w = normalize(word)
        guard m.kind == .hangman, m.word == nil, m.starter == who, GameLogic.canAct(m, as: who),
              (3...14).contains(w.count) else { return nil }
        var n = m
        n.word = w
        n.guesses = ""
        n.turn = GameLogic.other(who)
        n.updated = Date()
        return n
    }

    static func play(_ m: GameMatch, move: Int, by who: Who) -> GameMatch? {
        guard m.kind == .hangman, GameLogic.canAct(m, as: who), let w = m.word, who != m.starter,
              move >= 0, move < alphabet.count else { return nil }
        let ch = alphabet[move]
        var n = m
        let g = m.guesses ?? ""
        guard !g.contains(ch) else { return nil }
        n.guesses = g + String(ch)
        n.moves += 1; n.updated = Date()
        if w.allSatisfy({ n.guesses!.contains($0) }) { GameLogic.finish(&n, winner: who) }
        else if wrongCount(n) >= maxWrong { GameLogic.finish(&n, winner: m.starter) }
        return n
    }
}

// MARK: - Данные с диска и второго устройства

extension GameLogic {
    /// Не удаляем повреждённую запись и не угадываем содержимое недостающих клеток.
    /// На доску и в обработчик хода попадает только проверенная позиция.
    static func isValid(_ m: GameMatch) -> Bool {
        guard (0..<1_000_000_000).contains(m.moves), m.updated.timeIntervalSinceReferenceDate.isFinite,
              (m.state == .won) == (m.winner != nil),
              m.kind == .checkers || m.draughts == nil,
              m.kind == .durak || m.offersPickupThrows == nil else { return false }
        let b = m.board
        switch m.kind {
        case .ttt, .four, .reversi:
            guard b.count == m.kind.size.rows * m.kind.size.cols, b.allSatisfy({ (0...2).contains($0) }),
                  b.filter({ $0 != 0 }).count == m.moves + (m.kind == .reversi ? 4 : 0),
                  m.moves == 0 ? m.last == -1 : (b.indices.contains(m.last) && b[m.last] != 0) else { return false }
            if m.kind == .reversi {
                if m.state == .playing { return !validMoves(.reversi, b, m.turn).isEmpty }
                return Who.allCases.allSatisfy { validMoves(.reversi, b, $0).isEmpty } && scored(m, b)
            }
            if m.kind == .four {
                for i in 0..<35 where b[i] != 0 && b[i + 7] == 0 { return false }
                if m.last >= 7 && b[m.last - 7] != 0 { return false }
            }
            let next = m.moves % 2 == 0 ? m.starter : other(m.starter)
            guard b.filter({ $0 == piece(m.starter) }).count == (m.moves + 1) / 2,
                  m.moves == 0 || b[m.last] == piece(other(next)) else { return false }
            if winCells(m.kind, b) != nil {
                guard m.last >= 0, m.state == .won, m.winner == other(next), m.turn == other(next) else { return false }
                var previous = b
                previous[m.last] = 0
                return winCells(m.kind, previous) == nil
            }
            return b.contains(0) ? (m.state == .playing && m.turn == next) : (m.state == .draw && m.turn == other(next))
        case .checkers:
            guard b.count == 64, b.allSatisfy({ (0...4).contains($0) }),
                  b.indices.allSatisfy({ b[$0] == 0 || ($0 / 8 + $0 % 8) % 2 == 1 }),
                  b.filter({ $0 == 1 || $0 == 3 }).count <= 12, b.filter({ $0 == 2 || $0 == 4 }).count <= 12,
                  m.last == -1 || b.indices.contains(m.last),
                  m.aux.map({ b.indices.contains($0) && owner(b[$0]) == m.turn && m.state == .playing }) ?? true else { return false }
            if let h = m.draughts {
                guard h.captured.count <= 12, Set(h.captured).count == h.captured.count,
                      h.captured.allSatisfy({ b.indices.contains($0) && b[$0] == 0 && ($0 / 8 + $0 % 8) % 2 == 1 }),
                      h.captured.isEmpty == (m.aux == nil), h.positions.count <= 31,
                      h.positions.allSatisfy({ $0.utf8.count == 33 && $0.utf8.allSatisfy { (48...52).contains($0) } }),
                      (0...120).contains(h.unchanged), (0...10).contains(h.smallEndgame) else { return false }
            }
            if let w = m.winner {
                return b.contains(where: { owner($0) == w }) && Checkers.moves(b, who: other(w), chain: nil).isEmpty
            }
            return m.state == .draw || !Checkers.moves(m).isEmpty
        case .dots:
            guard b.count == 56, b.allSatisfy({ (0...2).contains($0) }), b.prefix(40).filter({ $0 != 0 }).count == m.moves,
                  m.moves == 0 ? m.last == -1 : ((0..<40).contains(m.last) && b[m.last] != 0) else { return false }
            for i in 0..<16 {
                let full = Dots.edges(ofBox: i).allSatisfy { b[$0] != 0 }
                if full != (b[40 + i] != 0) { return false }
            }
            return m.moves == 40 ? scored(m, Array(b.suffix(16))) : m.state == .playing
        case .battleship: return Battleship.validPosition(m)
        case .durak: return Durak.validPosition(m)
        case .memory:
            guard b.count == 16, b.allSatisfy({ (0...3).contains($0) }),
                  let faces = m.extra, faces.count == 16,
                  m.moves == 0 ? m.last == -1 : (b.indices.contains(m.last) && b[m.last] != 0) else { return false }
            for face in MemoryGame.faces.indices {
                let pair = faces.indices.filter { faces[$0] == face }
                guard pair.count == 2 else { return false }
                let a = b[pair[0]], c = b[pair[1]]
                if (a == 1 || a == 2 || c == 1 || c == 2) && a != c { return false }
            }
            let open = b.indices.filter { b[$0] == 3 }
            guard b.filter({ $0 != 0 }).count <= m.moves, open.count % 2 == m.moves % 2 else { return false }
            if let code = m.aux {
                guard (0..<256).contains(code), open.count == 2, open.contains(code / 16),
                      open.contains(code % 16), faces[code / 16] != faces[code % 16] else { return false }
            } else if open.count > 1 { return false }
            return b.contains(0) || !open.isEmpty ? m.state == .playing : scored(m, b)
        case .rps:
            guard b.count == 2, b.allSatisfy({ (0...3).contains($0) }), let e = m.extra, e.count == 3,
                  (0...2).contains(e[0]), (0...2).contains(e[1]), e[0] + e[1] <= m.moves / 2,
                  e[2] == 1 + m.moves / 2, b.filter({ $0 != 0 }).count == (m.moves == 0 ? 0 : (m.moves % 2 == 0 ? 2 : 1)) else { return false }
            if e[0] == 2 || e[1] == 2 {
                guard m.moves % 2 == 0, e[0] != e[1], b[0] != b[1] else { return false }
                let leader: Who = e[0] == 2 ? .me : .partner
                return m.winner == leader && RPS.outcome(b[0], b[1]) == leader
            }
            return m.state == .playing
        case .hangman:
            let guesses = m.guesses ?? ""
            guard b.isEmpty, guesses.utf8.count <= 64, m.moves == guesses.count,
                  Set(guesses).count == guesses.count, guesses.allSatisfy({ Hangman.alphabet.contains($0) }) else { return false }
            guard let word = m.word else { return m.state == .playing && guesses.isEmpty && m.turn == m.starter }
            // Старые сохранения допускают разложенную «Й» (до четырёх байт на букву).
            guard word.utf8.count <= 56, (3...14).contains(word.count), word == Hangman.normalize(word),
                  m.turn == other(m.starter) else { return false }
            let wrong = Hangman.wrongCount(m)
            guard wrong <= Hangman.maxWrong else { return false }
            if word.allSatisfy({ guesses.contains($0) }) { return wrong < Hangman.maxWrong && m.winner == m.turn }
            return wrong == Hangman.maxWrong ? m.winner == m.starter : m.state == .playing
        }
    }

    private static func scored(_ m: GameMatch, _ b: [Int]) -> Bool {
        let a = b.filter { $0 == 1 }.count, c = b.filter { $0 == 2 }.count
        if a == c { return m.state == .draw }
        return m.winner == (a > c ? .me : .partner)
    }

    /// В одновременных фазах у партии не один «следующий» игрок.
    static func canAct(_ m: GameMatch, as who: Who) -> Bool {
        guard m.state == .playing, isValid(m) else { return false }
        switch m.kind {
        case .rps: return m.board[who == .me ? 0 : 1] == 0 || !m.board.contains(0)
        case .battleship where !Battleship.bothReady(m): return ((m.aux ?? 0) & piece(who)) == 0
        default: return m.turn == who
        }
    }
}

extension Battleship {
    fileprivate static func validPosition(_ m: GameMatch) -> Bool {
        guard m.board.count == 400, let bits = m.aux, (0...3).contains(bits),
              (0...200).contains(m.moves), m.moves == 0 ? m.last == -1 : (0..<100).contains(m.last) else { return false }
        var winner: Who?
        var hits = 0, shots = 0
        for side in 0...1 {
            let base = 100 * side
            let layout = Array(m.board[base..<(base + 100)])
            if bits & (1 << side) != 0 {
                guard validLayout(layout) else { return false }
            } else if !layout.allSatisfy({ $0 == 0 }) { return false }
            var damage = 0
            for i in layout.indices {
                let shot = m.board[base + 200 + i]
                if shot == 0 { continue }
                guard bits == 3, shot == (layout[i] == 1 ? 2 : 1) else { return false }
                if shot == 2 { damage += 1 }
                shots += 1
            }
            if damage == 20 {
                guard winner == nil else { return false }
                winner = side == 0 ? .partner : .me
            }
            hits += damage
        }
        guard m.moves >= hits, m.moves <= shots, (m.moves > 0) == (shots > 0) else { return false }
        let next = (m.moves - hits) % 2 == 0 ? m.starter : m.starter.flipped
        return m.turn == next && m.winner == winner && m.state == (winner == nil ? .playing : .won)
    }
}

extension Durak {
    fileprivate static func validPosition(_ m: GameMatch) -> Bool {
        let b = m.board
        guard b.count == 36, b.allSatisfy({ (0...3).contains($0) || $0 == 5 }),
              let deck = m.extra, deck.count <= 24, Set(deck).count == deck.count,
              Set(deck) == Set(b.indices.filter { b[$0] == 0 }),
              let tr = m.aux, (0..<4).contains(tr), deck.last.map({ $0 / 9 == tr }) ?? true,
              let table = m.table, table.count <= 12, table.count % 2 == 0 else { return false }
        let cards = table.filter { $0 != -1 }
        guard Set(cards).count == cards.count, Set(cards) == Set(b.indices.filter { b[$0] == 3 }) else { return false }
        var ranks = Set<Int>(), unanswered = 0
        for i in stride(from: 0, to: table.count, by: 2) {
            let a = table[i], d = table[i + 1]
            guard a >= 0, i == 0 || ranks.contains(a % 9) else { return false }
            ranks.insert(a % 9)
            if d == -1 { unanswered += 1 }
            else {
                guard unanswered == 0, beats(d, a, trump: tr) else { return false }
                ranks.insert(d % 9)
            }
        }
        guard unanswered <= hand(b, GameLogic.other(m.starter)).count,
              (m.offersPickupThrows == nil || unanswered > 0) else { return false }
        if !table.isEmpty {
            return m.state == .playing && (m.turn == m.starter ? (unanswered == 0 || isTaking(m)) : unanswered == 1)
        }
        let a = b.contains(1), c = b.contains(2)
        if !deck.isEmpty || (a && c) { return m.state == .playing && m.turn == m.starter && a && c }
        if !a && !c { return m.state == .draw }
        return m.winner == (a ? .partner : .me)
    }
}
