import SwiftUI
import Security
import AuthenticationServices

// MARK: - Настройки сервера

enum VDConfig {
    static let base: String = {
        guard let value = Bundle.main.object(forInfoDictionaryKey: "VDServerURL") as? String,
              let url = URLComponents(string: value), url.scheme == "https",
              let host = url.host, !host.isEmpty,
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
              url.path.isEmpty || url.path == "/" else { return "https://localhost.invalid" }
        return value.hasSuffix("/") ? String(value.dropLast()) : value
    }()
}

// MARK: - Связка ключей (логин и пароль устройства)

enum Keychain {
    private static func query(_ key: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "ru.vdvoem.app.amsterdam",
         kSecAttrAccount as String: key]
    }

    static func get(_ key: String) -> String? { try? read(key) }

    static func read(_ key: String) throws -> String? {
        var q = query(key)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &out)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let d = out as? Data,
              let text = String(data: d, encoding: .utf8) else {
            throw SyncError.server("Связка ключей недоступна. Разблокируйте устройство и повторите.")
        }
        return text
    }

    @discardableResult
    static func set(_ key: String, _ value: String) -> Bool {
        let q = query(key)
        let fields: [String: Any] = [
            kSecValueData as String: Data(value.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock
        ]
        let status = SecItemUpdate(q as CFDictionary, fields as CFDictionary)
        if status == errSecSuccess { return true }
        guard status == errSecItemNotFound else { return false }
        let item = q.merging(fields) { _, rhs in rhs }
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    @discardableResult
    static func remove(_ key: String) -> Bool {
        let status = SecItemDelete(query(key) as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
}

private struct PullResponse: Decodable { var docs: [SyncDoc]; var cursor: Double; var more: Bool }
private struct PairResponse: Decodable { var pair: VDPair? }

enum SyncStatus: Equatable {
    case notPaired, waitingPartner, connecting, live, offline
}


// MARK: - Перспектива
// На сервере всё хранится «глазами создателя пары»: у создателя «я» = .me, у второго телефона роли меняются местами.

extension Who {
    var flipped: Who { self == .me ? .partner : .me }
}

struct Adapter {
    let kind: String
    let snapshot: (AppData, Bool) throws -> [String: Data]
    let apply: (inout AppData, [(String, Data?)], Bool) throws -> Void
}

private func adapter<T: Codable & Identifiable>(_ kind: String,
                                                _ kp: WritableKeyPath<AppData, [T]>,
                                                flip: @escaping (T) -> T) -> Adapter
where T.ID: Hashable & CustomStringConvertible {
    Adapter(
        kind: kind,
        snapshot: { d, flipOn in
            let enc = JSONEncoder()
            enc.outputFormatting = [.sortedKeys]
            var out: [String: Data] = [:]
            for item in d[keyPath: kp] {
                let c = flipOn ? flip(item) : item
                out[c.id.description] = try enc.encode(c)
            }
            return out
        },
        apply: { d, changes, flipOn in
            let dec = JSONDecoder()
            for (cid, payload) in changes {
                if let payload = payload {
                    let c = try dec.decode(T.self, from: payload)
                    guard c.id.description == cid else { throw SyncError.server("Идентификаторы не совпадают") }
                    let local = flipOn ? flip(c) : c
                    if let i = d[keyPath: kp].firstIndex(where: { $0.id == local.id }) {
                        d[keyPath: kp][i] = local
                    } else {
                        d[keyPath: kp].append(local)
                    }
                } else {
                    d[keyPath: kp].removeAll { (flipOn ? flip($0) : $0).id.description == cid }
                }
            }
        }
    )
}

private func makeAdapters() -> [Adapter] {
    [
        adapter("tasks", \AppData.tasks) { t in
            var x = t; x.owner = t.owner?.flipped; x.createdBy = t.createdBy.flipped; return x
        },
        adapter("events", \AppData.events) { $0 },
        adapter("wishes", \AppData.wishes) { w in var x = w; x.owner = w.owner.flipped; return x },
        adapter("lists", \AppData.lists) { $0 },
        adapter("messages", \AppData.messages) { m in var x = m; x.from = m.from.flipped; return x },
        adapter("plans", \AppData.plans) { $0 },
        adapter("notes", \AppData.notes) { $0 },
        adapter("polls", \AppData.polls) { p in
            var x = p
            x.options = p.options.map { o in var y = o; y.voters = o.voters.map { $0.flipped }; return y }
            return x
        },
        adapter("capsules", \AppData.capsules) { c in var x = c; x.from = c.from.flipped; return x },
        adapter("gifts", \AppData.gifts) { $0 },
        adapter("answers", \AppData.answers) { a in
            var x = a; x.me = a.partner; x.partner = a.me; return x
        },
        adapter("moods", \AppData.moods) { m in
            var x = m; x.who = m.who.flipped; x.id = m.day + x.who.rawValue; return x
        },
        adapter("statuses", \AppData.statuses) { s in var x = s; x.who = s.who.flipped; return x },
        adapter("sleeps", \AppData.sleeps) { s in
            var x = s; x.who = s.who.flipped; x.id = s.day + x.who.rawValue; return x
        },
        adapter("counters", \AppData.counters) { $0 },
        adapter("tracks", \AppData.tracks) { t in var x = t; x.who = t.who.flipped; return x },
        adapter("jar", \AppData.jar) { j in var x = j; x.who = j.who.flipped; return x },
        adapter("photos", \AppData.photos) { p in var x = p; x.who = p.who.flipped; return x },
        adapter("reactions", \AppData.reactions) { r in
            var x = r; x.who = r.who.flipped; x.id = r.photo.uuidString + x.who.rawValue; return x
        },
        adapter("pins", \AppData.pins) { p in var x = p; x.who = p.who.flipped; return x },
        adapter("places", \AppData.places) { p in
            var x = p; x.who = p.who.flipped; x.id = x.who.rawValue; return x
        },
        adapter("signals", \AppData.signals) { s in var x = s; x.who = s.who.flipped; return x },
        adapter("pets", \AppData.pets) { p in var x = p; x.fedBy = p.fedBy.flipped; return x },
        adapter("batteries", \AppData.batteries) { b in
            var x = b; x.who = b.who.flipped; x.id = x.who.rawValue; return x
        },
        adapter("matches", \AppData.matches) { GameFlip.flip($0) },
        adapter("compatAnswers", \AppData.compatAnswers) { a in var x = a; x.who = a.who.flipped; return x },
        adapter("movies", \AppData.movies) { m in var x = m; x.owner = m.owner?.flipped; return x },
        adapter("avatars", \AppData.avatars) { a in var x = a; x.who = a.who.flipped; return x },
    ]
}

// MARK: - Движок синхронизации

@MainActor
final class SyncEngine: ObservableObject {
    @Published private(set) var pair: VDPair?
    @Published private(set) var status: SyncStatus = .notPaired
    @Published private(set) var busy = false
    @Published var message: String?
    /// Как устройство вошло: "anon" (безымянный аккаунт), "email" или "yandex".
    @Published private(set) var accountKind: String = "anon"
    @Published private(set) var accountEmail: String = ""

    weak var store: Store?
    private let adapters = makeAdapters()
    private var cache: [String: [String: Data]] = [:]
    @Published private(set) var checkpoint: VDSyncCheckpoint?
    @Published private(set) var syncNotice: String?
    private var token = ""
    private var myId = ""
    private var epoch = UUID()
    private var operation: UUID?
    private var needsCapture = false
    func markLocalChange() { needsCapture = true }
    private var loop: Task<Void, Never>?
    private var tick: Task<Void, Never>?
    private var kickTask: Task<Void, Never>?
    private let outboxURL: URL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("vdvoem-outbox.json")

    private func check(_ expected: UUID) throws {
        guard expected == epoch, !Task.isCancelled, Demo.screen == nil else { throw CancellationError() }
    }

    private func scope(_ p: VDPair, id: String) throws -> VDSyncScope {
        let members = Set(p.members.map(\.id))
        guard !id.isEmpty, !p.id.isEmpty, !p.creator.isEmpty,
              members.count == p.members.count, (1...2).contains(members.count),
              !members.contains(""), members.contains(id), members.contains(p.creator) else {
            throw SyncError.server("Не удалось проверить состав пары. Данные не отправлены.")
        }
        return VDSyncScope(pairID: p.id, accountID: id, creator: p.creator == id)
    }

    func attach(_ s: Store) throws {
        guard Demo.screen == nil else { return }
        let ud = UserDefaults.standard
        myId = ud.string(forKey: "vd.uid") ?? ""
        accountKind = ud.string(forKey: "vd.acc.kind") ?? "anon"
        accountEmail = ud.string(forKey: "vd.acc.email") ?? ""
        let cached = try ud.data(forKey: "vd.pair").map { try JSONDecoder().decode(VDPair.self, from: $0) }
        var state = s.data.syncCheckpoint
        let legacy = state == nil && !ud.bool(forKey: "vd.queueIntegrated")
            ? try VDHistoryIO.read([SyncDoc].self, at: outboxURL) ?? [] : []
        if let p = cached {
            let expected = try scope(p, id: myId)
            if let state, state.scope != expected {
                throw SyncError.server("У сохранённой истории другая пара")
            }
            if state == nil {
                var migrated = VDSyncCheckpoint(scope: expected, partnerID: p.members.first { $0.id != myId }?.id)
                // Старая версия сохраняла курсор раньше истории. Перечитываем
                // страницы с начала; локальная очередь защищает несданные правки.
                for doc in legacy { migrated.enqueue(doc) }
                state = migrated
            }
        } else if !legacy.isEmpty {
            throw SyncError.server("Не удалось проверить получателя старой очереди")
        }
        if let state {
            guard state.cursor >= 0, !state.scope.accountID.isEmpty, !state.scope.pairID.isEmpty,
                  state.conflicts.keys.allSatisfy({ state.pending[$0] != nil }),
                  state.pending.allSatisfy({ $0.key == VDSyncCheckpoint.key($0.value.kind, $0.value.cid)
                      && $0.value.cts > 0 && ($0.value.deleted || $0.value.data != nil) }) else {
                throw SyncError.server("Некорректная очередь отправки")
            }
        }
        let original = cached == nil ? [:] : try snapshotAll(s.data, flipped: cached?.creator != myId)
        needsCapture = false
        store = s
        pair = cached
        checkpoint = state
        cache = original
        refreshStatus()
        start()
    }

    var hasPendingChanges: Bool { !(checkpoint?.pending.isEmpty ?? true) }
    var historySuspended: Bool {
        pair == nil && (checkpoint != nil || UserDefaults.standard.bool(forKey: "vd.loggedOut"))
    }
    func clearDetachedCheckpoint() {
        guard pair == nil else { return }
        checkpoint = nil
        cache = [:]
        syncNotice = nil
        UserDefaults.standard.removeObject(forKey: "vd.loggedOut")
    }

    private func snapshotAll(_ d: AppData, flipped: Bool) throws -> [String: [String: Data]] {
        var result: [String: [String: Data]] = [:]
        for a in adapters { result[a.kind] = try a.snapshot(d, flipped) }
        return result
    }

    private func saveState() {
        let ud = UserDefaults.standard
        ud.set(myId, forKey: "vd.uid")
        if let p = pair, let d = try? JSONEncoder().encode(p) { ud.set(d, forKey: "vd.pair") }
        else { ud.removeObject(forKey: "vd.pair") }
    }

    // MARK: Изменения данных → очередь отправки

    private func captureLocal(_ d: AppData) throws {
        guard needsCapture, let pair, var state = checkpoint, !cache.isEmpty else { return }
        guard state.scope == (try scope(pair, id: myId)) else { throw CancellationError() }
        let latest = try snapshotAll(d, flipped: flipOn)
        var changed = false
        for a in adapters {
            let old = cache[a.kind] ?? [:], new = latest[a.kind] ?? [:]
            for (id, bytes) in new where old[id] != bytes {
                let payload = try JSONDecoder().decode(JSONValue.self, from: bytes)
                let stamp = state.nextCts()
                state.enqueue(SyncDoc(cid: id, kind: a.kind, data: payload, deleted: false, cts: stamp))
                changed = true
            }
            for id in old.keys where new[id] == nil {
                let stamp = state.nextCts()
                state.enqueue(SyncDoc(cid: id, kind: a.kind, data: nil, deleted: true, cts: stamp))
                changed = true
            }
        }
        needsCapture = false
        if changed {
            checkpoint = state
            cache = latest
            kick()
        }
    }

    func dataChanged(_ d: AppData) {
        do { try captureLocal(d) }
        catch { syncNotice = "Не удалось подготовить запись. Отправка приостановлена." }
    }

    // MARK: Состояние

    var isPaired: Bool { pair != nil }
    private var flipOn: Bool { guard let p = pair else { return false }; return p.creator != myId }

    var statusText: String {
        if let syncNotice { return syncNotice }
        if let state = checkpoint {
            if !state.conflicts.isEmpty { return "Разные версии: \(state.conflicts.count). Выберите, какую оставить." }
            if state.protocolVersion < 2 && state.pending.values.contains(where: { VDSyncCheckpoint.ambiguousKinds.contains($0.kind) }) {
                return "Сон, настроение, геопозиция и заряд ждут обновления сервера. Изменения сохранены здесь."
            }
            if !state.pending.isEmpty { return "К отправке: \(state.pending.count)" }
        }
        switch status {
        case .notPaired: return "Пара не подключена"
        case .waitingPartner: return "Ждём партнёра по коду"
        case .connecting: return "Подключаемся…"
        case .live: return "На связи"
        case .offline: return "Нет связи — изменения сохранятся и отправятся позже"
        }
    }

    var partnerOnServer: VDMember? { pair?.members.first { $0.id != myId } }

    private func refreshStatus() {
        guard let p = pair else { status = .notPaired; return }
        if status == .notPaired { status = .connecting }
        if status == .live && p.members.count < 2 { status = .waitingPartner }
    }

    /// Отправка с небольшой задержкой, чтобы не слать каждую набранную букву.
    private func kick() {
        kickTask?.cancel()
        kickTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 600_000_000)
            if Task.isCancelled { return }
            self?.kickTask = nil
            await self?.flushSafe()
        }
    }

    // MARK: Сеть

    private static func errText(_ data: Data, _ code: Int) -> String {
        if let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let m = o["message"] as? String, !m.isEmpty { return m }
        return "Ошибка сервера (\(code))"
    }

    static func human(_ error: Error) -> String {
        if case SyncError.server(let t) = error { return t }
        if error is URLError { return "Нет связи с сервером. Проверьте интернет и повторите." }
        return "Что-то пошло не так. Повторите позже."
    }

    private func raw(_ path: String, _ body: Data, bearer: String?, method: String = "POST") async throws -> (Data, Int) {
        let current = epoch
        try check(current)
        guard let url = URL(string: VDConfig.base + path) else { throw SyncError.server("Неверный адрес сервера") }
        var r = URLRequest(url: url)
        r.httpMethod = method
        if method != "GET" { r.httpBody = body }
        r.timeoutInterval = 25
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let b = bearer { r.setValue(b, forHTTPHeaderField: "Authorization") }
        let (d, resp) = try await URLSession.shared.data(for: r)
        try check(current)
        return (d, (resp as? HTTPURLResponse)?.statusCode ?? 0)
    }

    func obj(_ dict: [String: Any]) -> Data {
        (try? JSONSerialization.data(withJSONObject: dict)) ?? Data("{}".utf8)
    }

    // Аккаунт в одном элементе: нельзя сохранить почту одного входа с паролем другого.
    private struct Credentials: Codable {
        let email: String
        let password: String
        let refresh: String
    }

    private func credentials() throws -> Credentials? {
        if let blob = try Keychain.read("vd.credentials") {
            return try JSONDecoder().decode(Credentials.self, from: Data(blob.utf8))
        }
        let email = try Keychain.read("email"), pass = try Keychain.read("pass")
        let oldToken = try Keychain.read("vdtoken")
        if email == nil, pass == nil, oldToken == nil { return nil }
        guard let email, let pass else { throw SyncError.server("Повторите вход в аккаунт") }
        return Credentials(email: email, password: pass, refresh: oldToken ?? "")
    }

    private func keep(_ c: Credentials) throws {
        let text = String(decoding: try JSONEncoder().encode(c), as: UTF8.self)
        guard Keychain.set("vd.credentials", text) else {
            throw SyncError.server("Связка ключей недоступна. Разблокируйте устройство и повторите вход.")
        }
        for old in ["email", "pass", "vdtoken"] { Keychain.remove(old) }
    }

    private func login() async throws {
        guard Demo.screen == nil, let store, !store.recoveryRequired else { throw CancellationError() }
        var auth = try credentials()
        if auth == nil {
            guard myId.isEmpty, accountKind == "anon", pair == nil, checkpoint == nil, busy else {
                throw SyncError.server("Войдите снова в «Настройки → Аккаунт». История сохранена на устройстве.")
            }
            let email = UUID().uuidString.lowercased() + "@vdvoem.app"
            let pass = UUID().uuidString + UUID().uuidString
            let name = String(store.p.myName.prefix(40))
            let (d, code) = try await raw("/api/collections/vd_users/records",
                obj(["email": email, "password": pass, "passwordConfirm": pass, "name": name]), bearer: nil)
            guard (200..<300).contains(code) else { throw SyncError.server(Self.errText(d, code)) }
            let created = Credentials(email: email, password: pass, refresh: "")
            try keep(created)
            auth = created
        }
        guard let auth else { throw SyncError.server("Повторите вход") }
        let result: (Data, Int)
        if auth.password.isEmpty {
            guard !auth.refresh.isEmpty else { throw SyncError.server("Повторите вход через Яндекс") }
            result = try await raw("/api/collections/vd_users/auth-refresh", obj([:]), bearer: auth.refresh)
        } else {
            result = try await raw("/api/collections/vd_users/auth-with-password",
                                   obj(["identity": auth.email, "password": auth.password]), bearer: nil)
        }
        let (data, code) = result
        guard (200..<300).contains(code),
              let o = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let t = o["token"] as? String, !t.isEmpty,
              let id = (o["record"] as? [String: Any])?["id"] as? String, !id.isEmpty,
              myId.isEmpty || myId == id else {
            throw SyncError.server("Повторите вход в «Настройки → Аккаунт». Данные не отправлены.")
        }
        if auth.password.isEmpty {
            try keep(Credentials(email: auth.email, password: "", refresh: t))
        }
        token = t
        myId = id
        saveState()
    }

    func send(_ path: String, _ body: Data, retry: Bool = true) async throws -> Data {
        if token.isEmpty { try await login() }
        let (d, code) = try await raw(path, body, bearer: token)
        if code == 401 && retry {
            token = ""
            return try await send(path, body, retry: false)
        }
        guard (200..<300).contains(code) else { throw SyncError.server(Self.errText(d, code)) }
        return d
    }

    /// Загрузка фото на сервер (multipart). Возвращает id записи и имя файла.
    func upload(jpeg: Data, retry: Bool = true) async throws -> (id: String, file: String) {
        try await upload(data: jpeg, name: "photo.jpg", mime: "image/jpeg", retry: retry)
    }

    /// Загрузка любого файла в пару (фото, голосовое, кружок).
    func upload(data: Data, name: String, mime: String, retry: Bool = true) async throws -> (id: String, file: String) {
        let current = epoch
        guard let p = pair, !busy, Demo.screen == nil else { throw SyncError.server("Сначала подключите пару") }
        _ = try await verifyPair()
        try check(current)
        guard let url = URL(string: VDConfig.base + "/api/vd/media") else { throw SyncError.server("Неверный адрес сервера") }
        let boundary = "vd-" + UUID().uuidString
        var body = Data()
        body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"\(name)\"\r\nContent-Type: \(mime)\r\n\r\n".utf8))
        body.append(data)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        var r = URLRequest(url: url)
        r.httpMethod = "POST"
        r.timeoutInterval = 120
        r.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        r.setValue(token, forHTTPHeaderField: "Authorization")
        r.setValue(p.id, forHTTPHeaderField: "X-VD-Pair")
        let (d, resp) = try await URLSession.shared.upload(for: r, from: body)
        try check(current)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 401 && retry { token = ""; return try await upload(data: data, name: name, mime: mime, retry: false) }
        guard (200..<300).contains(code) else { throw SyncError.server(Self.errText(d, code)) }
        let o = try JSONSerialization.jsonObject(with: d) as? [String: Any]
        guard let id = o?["id"] as? String, !id.isEmpty, let file = o?["file"] as? String, !file.isEmpty else { throw SyncError.server("Сервер не принял файл") }
        return (id, file)
    }


    // MARK: Аккаунт: почта и Яндекс

    var isSignedIn: Bool { accountKind != "anon" }
    var accountTitle: String { accountKind == "yandex" ? "Яндекс" : "Почта" }

    private func setAccount(kind: String, email: String) {
        accountKind = kind
        accountEmail = email
        UserDefaults.standard.set(kind, forKey: "vd.acc.kind")
        UserDefaults.standard.set(email, forKey: "vd.acc.email")
    }

    private func checkEmail(_ email: String, _ pass: String) -> String? {
        if email.contains(where: { $0.isWhitespace }) || email.split(separator: "@", omittingEmptySubsequences: false).count != 2 || email.hasPrefix("@") || !(email.split(separator: "@", omittingEmptySubsequences: false).last?.contains(".") ?? false) || email.hasSuffix("@vdvoem.app") { return "Проверьте адрес почты" }
        if pass.count < 8 { return "Пароль — не короче 8 символов" }
        return nil
    }

    /// Создать аккаунт: безымянный аккаунт телефона получает почту и пароль, пара и данные остаются на месте.
    func registerEmail(_ rawEmail: String, _ pass: String) async -> String? {
        let email = rawEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let e = checkEmail(email, pass) { return e }
        if isSignedIn { return "Вы уже вошли. Сначала выйдите из аккаунта." }
        guard !busy, Demo.screen == nil, store?.recoveryRequired == false else { return "Дождитесь окончания операции" }
        stop()
        busy = true
        defer { busy = false; start() }
        do {
            if token.isEmpty { try await login() }
            guard let oldPass = try credentials()?.password, !oldPass.isEmpty else { return "Повторите вход" }
            let (d, code) = try await raw("/api/collections/vd_users/records/" + myId,
                                          obj(["email": email, "password": pass, "passwordConfirm": pass, "oldPassword": oldPass]),
                                          bearer: token, method: "PATCH")
            if code == 400 { return "Эта почта уже занята или указана неверно. Если аккаунт ваш — откройте вкладку «Вход»." }
            guard (200..<300).contains(code) else { return Self.errText(d, code) }
            try keep(Credentials(email: email, password: pass, refresh: ""))
            token = ""
            setAccount(kind: "email", email: email)
            try await login()
            return nil
        } catch { return Self.human(error) }
    }

    /// Войти в существующий аккаунт по почте и паролю.
    func loginEmail(_ rawEmail: String, _ pass: String, adoptAnonymous: Bool = false) async -> String? {
        let email = rawEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if email.isEmpty || pass.isEmpty { return "Введите почту и пароль" }
        guard !busy, Demo.screen == nil, store?.recoveryRequired == false else { return "Дождитесь окончания операции" }
        stop()
        busy = true
        defer { busy = false; start() }
        do {
            let (d, code) = try await raw("/api/collections/vd_users/auth-with-password",
                                          obj(["identity": email, "password": pass]), bearer: nil)
            if code == 400 { return "Неверная почта или пароль" }
            guard (200..<300).contains(code) else { return Self.errText(d, code) }
            let o = try JSONSerialization.jsonObject(with: d) as? [String: Any]
            let t = o?["token"] as? String ?? ""
            let id = (o?["record"] as? [String: Any])?["id"] as? String ?? ""
            guard !t.isEmpty, !id.isEmpty else { return "Не удалось войти" }
            try await switchAccount(token: t, id: id, email: email, pass: pass, kind: "email", adoptAnonymous: adoptAnonymous)
            return nil
        } catch { return Self.human(error) }
    }

    /// Войти через Яндекс (окно входа), при первом входе создаётся аккаунт.
    func loginYandex(adoptAnonymous: Bool = false) async -> String? {
        guard !busy, Demo.screen == nil, store?.recoveryRequired == false else { return "Дождитесь окончания операции" }
        stop()
        busy = true
        defer { busy = false; start() }
        do {
            guard let mURL = URL(string: VDConfig.base + "/api/collections/vd_users/auth-methods") else { return "Неверный адрес сервера" }
            let (md, mresp) = try await URLSession.shared.data(from: mURL)
            guard (mresp as? HTTPURLResponse)?.statusCode == 200,
                  let mo = try JSONSerialization.jsonObject(with: md) as? [String: Any] else { return "Сервер не ответил" }
            let providers = ((mo["oauth2"] as? [String: Any])?["providers"] as? [[String: Any]])
                ?? (mo["authProviders"] as? [[String: Any]]) ?? []
            guard let p = providers.first(where: { ($0["name"] as? String) == "yandex" }),
                  let authURL = p["authURL"] as? String, let state = p["state"] as? String,
                  let verifier = p["codeVerifier"] as? String else {
                return "Вход через Яндекс на сервере пока не включён. Войдите по почте."
            }
            let redirect = VDConfig.base + "/api/vd/oauth-callback"
            let enc = redirect.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? redirect
            guard let url = URL(string: authURL + enc) else { return "Неверный адрес входа" }
            let cb = try await OAuthWeb.run(url: url)
            let items = URLComponents(url: cb, resolvingAgainstBaseURL: false)?.queryItems ?? []
            func q(_ n: String) -> String { items.first { $0.name == n }?.value ?? "" }
            if !q("error").isEmpty { return q("error") == "access_denied" ? "Вход отменён" : "Ошибка входа: \(q("error"))" }
            guard q("state") == state, !q("code").isEmpty else { return "Вход отменён или устарел — попробуйте ещё раз" }
            let (d, code) = try await raw("/api/collections/vd_users/auth-with-oauth2",
                                          obj(["provider": "yandex", "code": q("code"), "codeVerifier": verifier, "redirectURL": redirect]),
                                          bearer: nil)
            guard (200..<300).contains(code) else { return "Яндекс (вход): " + Self.errText(d, code) }
            let o = try JSONSerialization.jsonObject(with: d) as? [String: Any]
            let t = o?["token"] as? String ?? ""
            let rec = o?["record"] as? [String: Any]
            let meta = o?["meta"] as? [String: Any]
            let id = rec?["id"] as? String ?? ""
            guard !t.isEmpty, !id.isEmpty else { return "Не удалось войти" }
            var email = (rec?["email"] as? String) ?? (meta?["email"] as? String) ?? ""
            let name = (rec?["name"] as? String) ?? (meta?["name"] as? String) ?? ""
            if email.isEmpty { email = id + "@oauth.vdvoem.app" }
            // Не меняем пароль аккаунта на каждом входе с другого устройства.
            try await switchAccount(token: t, id: id, email: email, pass: "", kind: "yandex", adoptAnonymous: adoptAnonymous)
            if let s = store, !name.isEmpty, s.p.myName.trimmingCharacters(in: .whitespaces).isEmpty {
                s.data.profile.myName = String(name.prefix(40))
            }
            return nil
        } catch { return Self.human(error) }
    }

    var hasAnonymousPair: Bool { accountKind == "anon" && pair != nil }

    private func fetchedPair(token: String) async throws -> VDPair? {
        let (body, code) = try await raw("/api/vd/pair/me", obj([:]), bearer: token)
        guard (200..<300).contains(code) else { throw SyncError.server(Self.errText(body, code)) }
        return try JSONDecoder().decode(PairResponse.self, from: body).pair
    }

    /// Проверяем аккаунт и пару ДО замены локальных ключей. Переезд старой
    /// пары требует отдельного согласия; при повторе проверяем результат.
    private func switchAccount(token t: String, id: String, email: String, pass: String,
                               kind: String, adoptAnonymous: Bool) async throws {
        guard let store else { throw CancellationError() }
        var remote = try await fetchedPair(token: t)
        let old = try credentials()
        let currentID = checkpoint?.scope.accountID
        let moving = currentID != nil && currentID != id
        if moving {
            guard adoptAnonymous, hasAnonymousPair, let current = pair,
                  let old, old.email.hasSuffix("@vdvoem.app"), !old.password.isEmpty else {
                throw SyncError.server("Локальная история относится к другому аккаунту. Войдите в прежний аккаунт.")
            }
            if remote == nil {
                try captureLocal(store.data)
                try store.persist(store.data, checkpoint: checkpoint)
                let (body, code) = try await raw("/api/vd/account/adopt",
                    obj(["email": old.email, "password": old.password]), bearer: t)
                guard (200..<300).contains(code),
                      let o = try JSONSerialization.jsonObject(with: body) as? [String: Any],
                      o["adopted"] as? Bool == true else {
                    throw SyncError.server("Пара не перенесена. Прежняя история сохранена.")
                }
                remote = try await fetchedPair(token: t)
            }
            guard remote?.id == current.id,
                  remote?.members.contains(where: { $0.id == myId }) == false else {
                throw SyncError.server("У выбранного аккаунта другая пара. Истории не объединены.")
            }
        }
        try captureLocal(store.data)
        let state = try checkedState(remote, id: id, transferred: moving)
        let snapshot = try snapshotAll(store.data, flipped: remote.map { $0.creator != id } ?? false)
        try keep(Credentials(email: email, password: pass, refresh: pass.isEmpty ? t : ""))
        do { try store.persist(store.data, checkpoint: state) }
        catch {
            if let old { try keep(old) } else { Keychain.remove("vd.credentials") }
            throw error
        }
        stop()
        token = t
        myId = id
        setAccount(kind: kind, email: email)
        UserDefaults.standard.removeObject(forKey: "vd.loggedOut")
        install(remote, state: state, snapshot: snapshot)
    }

    @discardableResult
    func signOut() -> Bool {
        guard !busy, let store, Demo.screen == nil else { return false }
        do {
            try captureLocal(store.data)
            try store.persist(store.data, checkpoint: checkpoint)
        } catch { message = Self.human(error); return false }
        // Сначала проверяем удаление старых ключей. При недоступной связке
        // не показываем успешный выход и не теряем активное состояние.
        for key in ["email", "pass", "vdtoken", "vd.credentials"] {
            guard Keychain.remove(key) else {
                message = "Связка ключей недоступна. Разблокируйте устройство и повторите выход."
                return false
            }
        }
        stop()
        Push.detachCurrentDevice(bearer: token)
        token = ""
        myId = ""
        pair = nil
        cache = [:]
        syncNotice = nil
        message = nil
        saveState()
        status = .notPaired
        setAccount(kind: "anon", email: "")
        UserDefaults.standard.set(true, forKey: "vd.loggedOut")
        UserDefaults.standard.set(false, forKey: "vd.pushOK")
        store.location.apply(force: true)
        WidgetBridge.shared.update(store)
        return true
    }

    // MARK: Пара

    private func checkedState(_ p: VDPair?, id: String, transferred: Bool = false) throws -> VDSyncCheckpoint? {
        guard let p else {
            if let previous = checkpoint, previous.scope.accountID != id {
                throw SyncError.server("Локальная история относится к другому аккаунту")
            }
            return checkpoint
        }
        let expected = try scope(p, id: id)
        guard var next = checkpoint else { return VDSyncCheckpoint(scope: expected, partnerID: p.members.first { $0.id != id }?.id) }
        guard next.scope.pairID == expected.pairID,
              next.scope.creator == expected.creator,
              next.scope.accountID == expected.accountID || transferred else {
            throw SyncError.server("Пара или роль изменилась. История осталась на устройстве.")
        }
        if let prior = next.partnerID, !p.members.contains(where: { $0.id == prior }) {
            throw SyncError.server("Партнёр изменился. Обмен с прежней историей приостановлен.")
        }
        next.scope = expected
        next.partnerID = p.members.first { $0.id != id }?.id
        return next
    }

    private func install(_ p: VDPair?, state: VDSyncCheckpoint?, snapshot: [String: [String: Data]]) {
        checkpoint = state
        cache = snapshot
        needsCapture = false
        pair = p
        status = p == nil ? .notPaired : .connecting
        syncNotice = nil
        message = nil
        saveState()
        if let store { store.location.apply(force: true); WidgetBridge.shared.update(store) }
        start()
    }

    private func setPair(_ bytes: Data) throws {
        guard let store, let p = try JSONDecoder().decode(PairResponse.self, from: bytes).pair else {
            throw SyncError.server("Сервер не подтвердил подключение пары")
        }
        let state = try checkedState(p, id: myId)
        let initial = try snapshotAll(store.data, flipped: p.creator != myId)
        try store.persist(store.data, checkpoint: state)
        stop()
        install(p, state: state, snapshot: initial)
    }

    private func verifyPair() async throws -> Int {
        guard let active = pair, let store else { throw CancellationError() }
        let response = try await send("/api/vd/pair/me", obj([:]))
        let remote = try JSONDecoder().decode(PairResponse.self, from: response).pair
        guard let p = remote, active.id == p.id else {
            throw SyncError.server("На сервере другая пара. Обмен приостановлен.")
        }
        try captureLocal(store.data)
        guard var state = try checkedState(p, id: myId) else { throw CancellationError() }
        let version = p.syncVersion ?? 1
        if version != state.protocolVersion || state.partnerID != checkpoint?.partnerID {
            if state.protocolVersion < 2 && version >= 2 { state.cursor = 0 }
            state.protocolVersion = version
            try store.persist(store.data, checkpoint: state)
            checkpoint = state
        }
        if pair != p { pair = p; saveState() }
        return version
    }

    private func perform(_ work: () async throws -> Void) async -> Bool {
        guard !busy, Demo.screen == nil, store?.recoveryRequired == false else { return false }
        stop()
        busy = true
        message = nil
        defer { busy = false; start() }
        do { try await work(); return true }
        catch { message = Self.human(error); return false }
    }

    private func ensureUnpaired() throws {
        guard pair == nil, checkpoint == nil else {
            throw SyncError.server("Это история прежней пары. Для возврата войдите в прежний аккаунт.")
        }
    }

    @discardableResult
    func createPair() async -> Bool {
        await perform {
            try self.ensureUnpaired()
            try self.setPair(try await self.send("/api/vd/pair/create", self.obj([:])))
        }
    }

    @discardableResult
    func joinPair(_ code: String) async -> Bool {
        let c = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard c.count >= 4 else { message = "Введите код партнёра"; return false }
        return await perform {
            try self.ensureUnpaired()
            try self.setPair(try await self.send("/api/vd/pair/join", self.obj(["code": c])))
        }
    }

    @discardableResult
    func leavePair() async -> Bool {
        await perform {
            guard let store = self.store, let active = self.pair else { throw CancellationError() }
            try self.captureLocal(store.data)
            try store.persist(store.data, checkpoint: self.checkpoint)
            let current = try await self.send("/api/vd/pair/me", self.obj([:]))
            if let p = try JSONDecoder().decode(PairResponse.self, from: current).pair {
                guard p.id == active.id else { throw SyncError.server("На сервере уже другая пара") }
                _ = try await self.send("/api/vd/pair/leave", self.obj(["pair": active.id]))
            }
            try self.captureLocal(store.data)
            self.stop()
            Push.detachCurrentDevice(bearer: self.token)
            self.pair = nil
            self.cache = [:]
            self.status = .notPaired
            self.syncNotice = nil
            self.saveState()
            UserDefaults.standard.set(false, forKey: "vd.pushOK")
            store.location.apply(force: true)
            store.flushSave()
            WidgetBridge.shared.update(store)
        }
    }

    // MARK: Обмен данными

    /// SSE, фоновый запуск, таймер и повтор не отправляют одну очередь параллельно.
    /// При выходе/смене аккаунта epoch инвалидирует даже уже полученный ответ.
    func pull() async throws {
        guard pair != nil, let store, !store.recoveryRequired, Demo.screen == nil,
              !busy, operation == nil else { return }
        let ticket = UUID()
        let current = epoch
        operation = ticket
        defer { if operation == ticket { operation = nil } }
        do {
            let version = try await verifyPair()
            try check(current)
            // Сначала принимаем известные правки партнёра. Конфликт не теряет
            // ни один из двух вариантов даже при принудительном закрытии.
            try await pullPages(current: current, fromStart: false)
            try check(current)
            try captureLocal(store.data)
            var needsRecheck = false
            while let state = checkpoint {
                let batch = state.batch(serverVersion: version)
                if batch.isEmpty { break }
                try store.persist(store.data, checkpoint: state)
                let payload = try JSONEncoder().encode(VDPushBody(pair: state.scope.pairID, docs: batch))
                let rawReceipt = try await send("/api/vd/push", payload)
                try check(current)
                try captureLocal(store.data)
                guard var revised = checkpoint, revised.scope == state.scope else { throw CancellationError() }
                let receipt = try JSONDecoder().decode(VDPushReceipt.self, from: rawReceipt)
                guard try revised.acknowledge(receipt, batch: batch) else {
                    needsRecheck = true
                    break
                }
                try store.persist(store.data, checkpoint: revised)
                checkpoint = revised
            }
            if needsRecheck {
                try await pullPages(current: current, fromStart: true)
                try check(current)
            }
            syncNotice = nil
            status = (pair?.members.count ?? 0) >= 2 ? .live : .waitingPartner
        } catch {
            if current == epoch, !(error is CancellationError), !Task.isCancelled {
                status = .offline
                syncNotice = Self.human(error)
            }
            throw error
        }
    }

    private func pullPages(current: UUID, fromStart: Bool) async throws {
        guard let store, let initial = checkpoint else { throw CancellationError() }
        var cursor: Int64 = fromStart ? 0 : initial.cursor
        while true {
            try check(current)
            let raw = try await send("/api/vd/pull",
                obj(["pair": initial.scope.pairID, "since": NSNumber(value: cursor)]))
            try check(current)
            let page = try JSONDecoder().decode(PullResponse.self, from: raw)
            let next = try VDSyncCheckpoint.checkedCursor(page.cursor, after: cursor,
                                                         count: page.docs.count, more: page.more)
            if page.docs.isEmpty { return }
            // Включаем сюда правку, которая ещё не успела попасть в очередь
            // во время ожидания HTTP-ответа (пауза ввода 250 мс).
            try captureLocal(store.data)
            guard var state = checkpoint, state.scope == initial.scope else { throw CancellationError() }
            var apply: [SyncDoc] = []
            for doc in page.docs where adapters.contains(where: { $0.kind == doc.kind }) {
                if try state.shouldApply(doc) { apply.append(doc) }
            }
            state.cursor = next
            try commit(state, applying: apply, store: store)
            guard page.more else { return }
            cursor = next
        }
    }

    private func commit(_ state: VDSyncCheckpoint, applying docs: [SyncDoc], store: Store) throws {
        var changed = store.data
        var nextCache = cache
        var updates: [String: [(String, Data?)]] = [:]
        for doc in docs {
            let bytes: Data?
            if doc.deleted { bytes = nil }
            else if let value = doc.data { bytes = try JSONEncoder().encode(value) }
            else { throw SyncError.server("Пустая запись. Изменения не применены.") }
            updates[doc.kind, default: []].append((doc.cid, bytes))
        }
        let flipped = flipOn
        for adapter in adapters {
            guard let list = updates[adapter.kind] else { continue }
            do {
                try adapter.apply(&changed, list, flipped)
                nextCache[adapter.kind] = try adapter.snapshot(changed, flipped)
            } catch {
                throw SyncError.server("Не удалось прочитать запись «\(adapter.kind)». Курсор не сдвинут.")
            }
        }
        try store.persist(changed, checkpoint: state, replacing: !docs.isEmpty)
        checkpoint = state
        cache = nextCache
    }

    var firstConflict: String? { checkpoint?.conflicts.keys.sorted().first }
    var resolvingAllowed: Bool { !busy && pair != nil }
    func conflictTitle(_ key: String) -> String {
        guard let doc = checkpoint?.conflicts[key] else { return "" }
        let labels = ["tasks":"Задача", "events":"Событие", "messages":"Сообщение",
                      "wishes":"Желание", "notes":"Заметка", "photos":"Фото", "plans":"План",
                      "moods":"Настроение", "sleeps":"Сон", "polls":"Опрос", "matches":"Игра",
                      "lists":"Список", "batteries":"Заряд", "places":"Местоположение"]
        return "\(labels[doc.kind] ?? "Запись") · \(doc.cid.prefix(8))"
    }
    func conflictSummary(_ key: String, local: Bool) -> String {
        let doc = local ? checkpoint?.pending[key] : checkpoint?.conflicts[key]
        guard let doc else { return "Нет версии" }
        if doc.deleted { return "Удалено" }
        if case .object(let values)? = doc.data {
            for field in ["title", "text", "name", "note", "day"] {
                if case .string(let value)? = values[field], !value.isEmpty {
                    return String(value.prefix(100))
                }
            }
        }
        return Date(timeIntervalSince1970: doc.cts / 1000).formatted(date: .abbreviated, time: .shortened)
    }

    func resolve(_ key: String, keepLocal: Bool) {
        guard let store, resolvingAllowed else { return }
        guard operation == nil else { message = "Дождитесь окончания синхронизации и повторите."; return }
        do {
            try captureLocal(store.data)
            guard var state = checkpoint, let remote = state.conflicts[key] else { return }
            if keepLocal {
                state.keepLocal(key)
                try commit(state, applying: [], store: store)
            } else {
                state.pending.removeValue(forKey: key)
                state.conflicts.removeValue(forKey: key)
                try commit(state, applying: [remote], store: store)
            }
            message = nil
            kick()
        } catch { message = Self.human(error) }
    }

    func flushSafe() async { try? await pull() }
    func flush() async throws { try await pull() }

    // MARK: Жизненный цикл и real-time

    func start() {
        guard Demo.screen == nil, pair != nil, loop == nil else { return }
        loop = Task { [weak self] in await self?.runLoop() }
        tick = Task { [weak self] in await self?.runTicker() }
    }

    func stop() {
        epoch = UUID()
        operation = nil
        loop?.cancel(); loop = nil
        tick?.cancel(); tick = nil
        kickTask?.cancel()
    }

    /// Вызывается, когда приложение снова на экране.
    func resume() {
        guard pair != nil else { return }
        if loop == nil { start() }
        Task { await self.flushSafe() }
    }

    private func runLoop() async {
        var backoff = 2.0
        while !Task.isCancelled {
            do {
                if status != .live { status = .connecting }
                try await pull()
                backoff = 2
                try await listen()
            } catch {
                if Task.isCancelled { return }
                status = .offline
            }
            try? await Task.sleep(nanoseconds: UInt64(backoff * 1_000_000_000))
            backoff = min(backoff * 2, 30)
        }
    }

    /// Резервный опрос раз в 10 секунд: догоняет изменения, если соединение молчит.
    private func runTicker() async {
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 10_000_000_000)
            if Task.isCancelled { return }
            await flushSafe()
        }
    }

    /// Живое соединение PocketBase (SSE): сервер сам сообщает о новых записях пары.
    private func listen() async throws {
        guard let url = URL(string: VDConfig.base + "/api/realtime") else { return }
        var r = URLRequest(url: url)
        r.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        r.timeoutInterval = 3600
        let (bytes, resp) = try await URLSession.shared.bytes(for: r)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw SyncError.server("realtime") }
        let current = epoch
        var event = ""
        for try await line in bytes.lines {
            try check(current)
            if line.hasPrefix("event:") {
                event = String(line.dropFirst(6)).trimmingCharacters(in: .whitespaces)
            } else if line.hasPrefix("data:") {
                let payload = String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces)
                if event == "PB_CONNECT" {
                    guard let o = try? JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [String: Any],
                          let cid = o["clientId"] as? String else { continue }
                    _ = try await send("/api/realtime", obj(["clientId": cid, "subscriptions": ["vd_docs"]]))
                    try await pull()
                } else if event == "vd_docs" {
                    try await pull()
                }
            }
        }
    }
}

// MARK: - Экран «Пара» (онбординг и настройки)

struct PairPanel: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var sync: SyncEngine
    @State private var code = ""
    @State private var confirmLeave = false
    @State private var pendingConflict: String?

    var body: some View {
        VStack(spacing: 14) {
            if let p = sync.pair {
                paired(p)
            } else {
                if sync.historySuspended {
                    Text("История прежней пары осталась на устройстве. Войдите в прежний аккаунт, чтобы возобновить обмен.").font(.footnote)
                }
                Text("После подключения будут отправляться новые записи и правки. История не загружается целиком автоматически.")
                    .font(.footnote).foregroundStyle(.secondary)
                unpaired.disabled(sync.checkpoint != nil)
            }
            if let m = sync.message {
                Text(m).font(.footnote).foregroundStyle(.red).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .animation(Motion.curve(0.25), value: sync.pair)
    }

    private var unpaired: some View {
        VStack(spacing: 14) {
            VStack(spacing: 10) {
                Text("Один из вас создаёт пару").font(.subheadline.weight(.semibold))
                Button {
                    Task { await sync.createPair() }
                } label: {
                    HStack {
                        if sync.busy { ProgressView() }
                        Text("Создать код").font(.body.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
                .disabled(sync.busy)
            }
            .padding(16).frame(maxWidth: .infinity).card()

            VStack(alignment: .leading, spacing: 10) {
                Text("Второй вводит код партнёра").font(.subheadline.weight(.semibold))
                TextField("ABC123", text: $code)
                    .textInputAutocapitalization(.characters).autocorrectionDisabled()
                    .font(.title3.monospaced())
                Button {
                    Task { await sync.joinPair(code) }
                } label: {
                    Text("Подключиться").font(.body.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 12)
                }
                .buttonStyle(.bordered)
                .disabled(sync.busy || code.trimmingCharacters(in: .whitespaces).count < 4)
            }
            .padding(16).card()
        }
    }

    private func paired(_ p: VDPair) -> some View {
        VStack(spacing: 14) {
            VStack(spacing: 8) {
                Text("Код пары").font(.footnote.weight(.medium)).foregroundStyle(.secondary)
                Text(p.code).font(.largeTitle.monospaced().weight(.semibold)).tracking(4).lineLimit(1).minimumScaleFactor(0.65).textSelection(.enabled)
                if p.members.count < 2 {
                    ShareLink(item: "Присоединяйся ко мне в «Вдвоём». Мой код: \(p.code)") {
                        Label("Отправить код", systemImage: "square.and.arrow.up")
                    }
                    .padding(.top, 4)
                }
            }
            .frame(maxWidth: .infinity).padding(20).card()

            HStack(spacing: 10) {
                Circle().fill(color).frame(width: 10, height: 10)
                Text(sync.statusText).font(.subheadline)
                Spacer()
            }
            .padding(16).card()

            if let key = sync.firstConflict {
                VStack(alignment: .leading, spacing: 10) {
                    Label("Две версии одной записи", systemImage: "arrow.triangle.branch")
                        .font(.subheadline.weight(.semibold))
                    Text(sync.conflictTitle(key)).font(.footnote)
                    Text("У меня: " + sync.conflictSummary(key, local: true)).font(.footnote)
                    Text("В паре: " + sync.conflictSummary(key, local: false)).font(.footnote)
                    Text("Обе версии сохранены. Выберите, какую оставить в паре.")
                        .font(.footnote).foregroundStyle(.secondary)
                    Button("Оставить мою версию") { sync.resolve(key, keepLocal: true) }
                    Button("Принять версию из пары") { pendingConflict = key }
                }
                .buttonStyle(.bordered)
                .disabled(!sync.resolvingAllowed)
                .padding(16).frame(maxWidth: .infinity, alignment: .leading).card()
                .confirmationDialog("Заменить вашу версию?", isPresented: Binding(
                    get: { pendingConflict != nil }, set: { if !$0 { pendingConflict = nil } }
                ), titleVisibility: .visible, presenting: pendingConflict) { selected in
                    Button("Принять версию из пары", role: .destructive) {
                        sync.resolve(selected, keepLocal: false)
                    }
                    Button("Отмена", role: .cancel) {}
                }
            }

            Button("Синхронизировать сейчас") { Task { await sync.flushSafe() } }
                .buttonStyle(.bordered).disabled(sync.busy)

            Button(role: .destructive) { confirmLeave = true } label: {
                Text("Выйти из пары").frame(maxWidth: .infinity)
            }
            .confirmationDialog("Выйти из пары? История и неотправленные изменения останутся на этом устройстве. В новую пару они не переносятся.",
                                isPresented: $confirmLeave, titleVisibility: .visible) {
                Button("Выйти", role: .destructive) { Task { await sync.leavePair() } }
                Button("Отмена", role: .cancel) {}
            }
        }
    }

    private var color: Color {
        switch sync.status {
        case .live: return .green
        case .waitingPartner, .connecting: return .orange
        case .offline: return .red
        case .notPaired: return .gray
        }
    }
}


// MARK: - Окно входа через Яндекс

@MainActor
final class OAuthWeb: NSObject, ASWebAuthenticationPresentationContextProviding {
    private static var current: OAuthWeb?
    private var session: ASWebAuthenticationSession?

    static func run(url: URL) async throws -> URL {
        let w = OAuthWeb()
        current = w
        defer { current = nil }
        return try await withCheckedThrowingContinuation { cont in
            let s = ASWebAuthenticationSession(url: url, callbackURLScheme: "vdvoem-amsterdam") { cb, err in
                if let cb { cont.resume(returning: cb) }
                else if let e = err as? ASWebAuthenticationSessionError, e.code == .canceledLogin {
                    cont.resume(throwing: SyncError.server("Вход отменён"))
                } else {
                    cont.resume(throwing: SyncError.server(err?.localizedDescription ?? "Не удалось войти"))
                }
            }
            s.presentationContextProvider = w
            s.prefersEphemeralWebBrowserSession = false
            w.session = s
            if !s.start() { cont.resume(throwing: SyncError.server("Не удалось открыть окно входа")) }
        }
    }

    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first ?? ASPresentationAnchor()
        }
    }
}
