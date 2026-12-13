import Foundation

// MARK: - JSON без типа (данные записи едут на сервер как обычный JSON)

enum JSONValue: Codable, Equatable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let b = try? c.decode(Bool.self) { self = .bool(b) }
        else if let n = try? c.decode(Double.self) { self = .number(n) }
        else if let s = try? c.decode(String.self) { self = .string(s) }
        else if let a = try? c.decode([JSONValue].self) { self = .array(a) }
        else { self = .object(try c.decode([String: JSONValue].self)) }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let b): try c.encode(b)
        case .number(let n): try c.encode(n)
        case .string(let s): try c.encode(s)
        case .array(let a): try c.encode(a)
        case .object(let o): try c.encode(o)
        }
    }
}

// MARK: - Модели обмена

struct VDMember: Codable, Hashable { var id: String; var name: String }
struct VDPair: Codable, Hashable {
    var id: String
    var code: String
    var creator: String
    var members: [VDMember]
    var syncVersion: Int? = nil
}

struct SyncDoc: Codable {
    var cid: String
    var kind: String
    var data: JSONValue?
    var deleted: Bool
    var cts: Double
    var srv: Double? = nil
    var author: String? = nil
}


enum SyncError: Error { case server(String) }

/// Данные не отправляются между разными пользователями, парами или ролями.
/// Состояние очереди и курсор записываются вместе с AppData, а не в отдельные
/// файлы: после аварийного выхода нельзя «перескочить» неприменённую страницу.
struct VDSyncScope: Codable, Equatable {
    let pairID: String
    let accountID: String
    let creator: Bool
}

struct VDSyncCheckpoint: Codable {
    var scope: VDSyncScope
    var partnerID: String? = nil
    var cursor: Int64 = 0
    var lastCts: Double = 0
    var pending: [String: SyncDoc] = [:]
    var conflicts: [String: SyncDoc] = [:]
    var protocolVersion: Int = 1

    static func key(_ kind: String, _ id: String) -> String { kind + "|" + id }

    mutating func enqueue(_ doc: SyncDoc) {
        let k = Self.key(doc.kind, doc.cid)
        if let old = pending[k], old.cts >= doc.cts { return }
        pending[k] = doc
        lastCts = max(lastCts, doc.cts)
    }

    mutating func nextCts(now: Date = Date()) -> Double {
        lastCts = max(now.timeIntervalSince1970 * 1000, lastCts + 1)
        return lastCts
    }

    /// Старый сервер объединяет сущности с одинаковым cid независимо от kind.
    /// Локальные данные остаются на устройстве до подтверждения версии сервера.
    static let ambiguousKinds: Set<String> = ["moods", "sleeps", "places", "batteries"]
    func isBlocked(_ d: SyncDoc, serverVersion: Int) -> Bool {
        conflicts[Self.key(d.kind, d.cid)] != nil ||
        (serverVersion < 2 && Self.ambiguousKinds.contains(d.kind))
    }
    func batch(serverVersion: Int, limit: Int = 100) -> [SyncDoc] {
        Array(pending.values.filter { !isBlocked($0, serverVersion: serverVersion) }
            .sorted { $0.cts < $1.cts }.prefix(max(0, limit)))
    }

    /// Если часть пакета пропущена, агрегатные счётчики не указывают, какие
    /// именно строки приняты: до сверки не снимаем с очереди ни одно изменение.
    mutating func acknowledge(_ receipt: VDPushReceipt, batch: [SyncDoc]) throws -> Bool {
        guard receipt.saved >= 0, receipt.skipped >= 0, receipt.saved <= batch.count,
              receipt.skipped == batch.count - receipt.saved else {
            throw SyncError.server("Сервер не подтвердил все записи. Очередь сохранена.")
        }
        guard receipt.skipped == 0 else { return false }
        for item in batch {
            let k = Self.key(item.kind, item.cid)
            if pending[k]?.cts == item.cts { pending.removeValue(forKey: k) }
        }
        return true
    }

    /// Вызывается на временной копии. Если декодирование не удастся, вся
    /// страница, включая курсор и подтверждения, останется без изменений.
    mutating func shouldApply(_ remote: SyncDoc) throws -> Bool {
        guard !remote.cid.isEmpty, !remote.kind.isEmpty, remote.cts.isFinite,
              remote.cts > 0, remote.cts < 9_000_000_000_000_000,
              remote.deleted || remote.data != nil else {
            throw SyncError.server("Сервер вернул неполную запись. Повторите синхронизацию.")
        }
        lastCts = max(lastCts, remote.cts)
        let k = Self.key(remote.kind, remote.cid)
        guard let local = pending[k] else { return true }
        if local.cts > remote.cts { return false }
        if local.deleted == remote.deleted && (local.deleted || local.data == remote.data) {
            pending.removeValue(forKey: k)
            conflicts.removeValue(forKey: k)
            return true
        }
        // Обе правки остаются в файле. До выбора человека не отправляем
        // дубликат и не меняем локальную версию за его спиной.
        conflicts[k] = remote
        return false
    }

    mutating func keepLocal(_ k: String) {
        guard var local = pending[k], let remote = conflicts[k] else { return }
        lastCts = max(lastCts, remote.cts)
        local.cts = nextCts()
        pending[k] = local
        conflicts.removeValue(forKey: k)
    }

    static func checkedCursor(_ value: Double, after previous: Int64,
                              count: Int, more: Bool) throws -> Int64 {
        guard value.isFinite, value >= 0, value < 9_007_199_254_740_992,
              let next = Int64(exactly: value), next >= previous,
              count == 0 ? (!more && next == previous) : next > previous else {
            throw SyncError.server("Сервер вернул неверную страницу. Данные не изменены.")
        }
        return next
    }
}

struct VDPushReceipt: Decodable {
    let saved: Int
    let skipped: Int
}

struct VDPushBody: Encodable {
    let pair: String
    let docs: [SyncDoc]
}

enum VDHistoryIO {
    /// Нераспознаваемые байты не заменяются пустой историей. Копия
    /// предназначена для ручного восстановления, а не отката без спроса.
    static func read<T: Decodable>(_ type: T.Type, at file: URL) throws -> T? {
        do { return try JSONDecoder().decode(type, from: Data(contentsOf: file)) }
        catch let e as CocoaError where e.code == .fileReadNoSuchFile { return nil }
    }

    static func save(_ bytes: Data, to file: URL, backup: Bool = true) throws {
        if backup {
            do {
                let previous = try Data(contentsOf: file)
                if previous == bytes { return }
                // Создаём резервную копию только для истории без старых
                // открытых номеров карт. Новые данные проходят очистку в Store.
                if let doc = try? JSONSerialization.jsonObject(with: previous) as? [String: Any],
                   let cards = doc["cards"] as? [[String: Any]],
                   !cards.contains(where: { !(($0["number"] as? String) ?? "").isEmpty }) {
                    try previous.write(to: file.appendingPathExtension("previous"), options: .atomic)
                }
            } catch let e as CocoaError where e.code == .fileReadNoSuchFile {}
        }
        try bytes.write(to: file, options: .atomic)
    }
}
