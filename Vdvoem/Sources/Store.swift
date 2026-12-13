import SwiftUI
import UserNotifications

@MainActor
final class Store: ObservableObject {
    @Published var data = AppData() {
        didSet {
            guard !applyingSnapshot, !recoveryRequired else { return }
            applyTheme()
            guard Demo.screen == nil else { return }
            sync.markLocalChange()
            save()
            location.apply()
            WidgetBridge.shared.update(self)
        }
    }
    @Published private(set) var persistenceIssue: String?
    @Published private(set) var recoveryRequired = false
    @Published var scope: Scope = .we
    @Published var liveRadius: Double? = nil { didSet { Theme.radius = CGFloat(liveRadius ?? data.profile.radius) } }
    let sync = SyncEngine()
    let location = LocationService()
    private let url: URL
    private var applyingSnapshot = false
    private var saveTask: Task<Void, Never>?
    private var revision: UInt64 = 0
    // Отложенное сохранение не может перезаписать более новый снимок при сворачивании.
    private let disk = DispatchQueue(label: "ru.vdvoem.history", qos: .utility)

    init() {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        url = dir.appendingPathComponent("vdvoem.json")
        guard Demo.screen == nil else { return }
        restore()
    }

    private func restore() {
        applyingSnapshot = true
        do {
            let decoded = try VDHistoryIO.read(AppData.self, at: url)
            guard decoded != nil || !FileManager.default.fileExists(atPath: url.appendingPathExtension("previous").path)
            else { throw SyncError.server("Основной файл не найден") }
            var restored = decoded ?? AppData()
            for i in restored.cards.indices where restored.cards[i].number.isEmpty {
                restored.cards[i].number = try Keychain.read("card." + restored.cards[i].id.uuidString) ?? ""
            }
            if !UserDefaults.standard.bool(forKey: "vd.mig.today2") {
                restored.profile.disabled.removeAll { $0 == .today }
                restored.profile.order.removeAll { $0 == .today }
                restored.profile.order.insert(.today, at: 0)
            }
            if !restored.countersInitialized {
                if restored.counters.isEmpty { restored.counters = Store.defaultCounters }
                restored.countersInitialized = true
            }
            data = restored
            try sync.attach(self)
        } catch {
            recoveryRequired = true
            persistenceIssue = "Не удалось открыть историю или очередь отправки. Файлы не заменены. Разблокируйте устройство и повторите."
            applyingSnapshot = false
            WidgetBridge.shared.update(self)
            return
        }
        recoveryRequired = false
        persistenceIssue = nil
        applyingSnapshot = false
        applyTheme()
        location.attach(self)
        WidgetBridge.shared.update(self)
        UIDevice.current.isBatteryMonitoringEnabled = true
        for event in [UIDevice.batteryLevelDidChangeNotification, UIDevice.batteryStateDidChangeNotification] {
            NotificationCenter.default.addObserver(forName: event, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.updateBattery() }
            }
        }
        updateBattery()
        save()
    }

    func retryPersistence() {
        guard Demo.screen == nil else { return }
        if recoveryRequired { restore() }
        else { flushSave(); if persistenceIssue == nil { sync.resume() } }
    }

    func applyTheme() {
        Theme.current = ThemeDef.find(data.profile.themeID)
        Theme.bgStyle = data.profile.bgStyle
        Theme.cardStyle = data.profile.cardStyle
        Theme.bgPattern = data.profile.bgPattern
        Theme.radius = CGFloat(liveRadius ?? data.profile.radius)
        Theme.accent = Color(hex: data.profile.myHex)
        Theme.accent2 = Color(hex: data.profile.partnerHex)
    }

    private func didWrite(_ ok: Bool, version: UInt64) {
        guard version == revision else { return }
        if ok {
            UserDefaults.standard.set(true, forKey: "vd.mig.today2")
            UserDefaults.standard.set(true, forKey: "vd.queueIntegrated")
            if persistenceIssue != nil { persistenceIssue = nil }
        } else {
            persistenceIssue = "Не удалось сохранить изменения. Не закрывайте приложение. Проверьте свободное место и повторите."
        }
    }

    private func save() {
        saveTask?.cancel()
        revision &+= 1
        let version = revision
        saveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled, let self, version == self.revision else { return }
            self.sync.dataChanged(self.data)
            var snapshot = self.data
            snapshot.syncCheckpoint = self.sync.checkpoint
            let frozen = snapshot, target = self.url
            self.disk.async { [weak self] in
                let ok = (try? Store.write(frozen, to: target)) != nil
                Task { @MainActor in self?.didWrite(ok, version: version) }
            }
        }
    }

    /// Курсор, очередь и записи сохраняются одним атомарным файлом.
    /// При ошибке входящая страница не подменит локальные данные.
    func persist(_ snapshot: AppData, checkpoint: VDSyncCheckpoint?, replacing: Bool = false,
                 backup: Bool = true) throws {
        guard !recoveryRequired, Demo.screen == nil else { throw SyncError.server("Хранилище недоступно") }
        saveTask?.cancel()
        revision &+= 1
        var frozen = snapshot
        frozen.syncCheckpoint = checkpoint
        do {
            try disk.sync { try Store.write(frozen, to: url, backup: backup) }
            didWrite(true, version: revision)
        } catch {
            didWrite(false, version: revision)
            throw SyncError.server("Не удаётся записать историю. Повторите сохранение.")
        }
        if replacing {
            applyingSnapshot = true
            data = frozen
            applyingSnapshot = false
            applyTheme()
            location.apply()
            WidgetBridge.shared.update(self)
        }
    }

    func flushSave() {
        guard Demo.screen == nil, !recoveryRequired else { return }
        sync.dataChanged(data)
        try? persist(data, checkpoint: sync.checkpoint)
    }

    nonisolated static func write(_ d: AppData, to url: URL, backup: Bool = true) throws {
        var copy = d
        for c in copy.cards where !c.number.isEmpty {
            guard Keychain.set("card." + c.id.uuidString, c.number) else {
                throw SyncError.server("Не удалось сохранить карту в связке ключей")
            }
        }
        copy.cards = copy.cards.map { var x = $0; x.number = ""; return x }
        try VDHistoryIO.save(JSONEncoder().encode(copy), to: url, backup: backup)
    }

    func resetAll() {
        guard Demo.screen == nil, !recoveryRequired else { return }
        guard !sync.isPaired, !sync.hasPendingChanges, !sync.busy else {
            Toasts.shared.show("Сначала завершите обмен и выйдите из пары", symbol: "person.2")
            return
        }
        let fresh = AppData()
        do {
            try persist(fresh, checkpoint: nil, replacing: true, backup: false)
            sync.clearDetachedCheckpoint()
            scope = .we
            Notifier.setDaily(false)
        } catch { return }
    }


    // MARK: Профиль и тема
    var p: Profile { data.profile }
    var radius: CGFloat { CGFloat(liveRadius ?? p.radius) }
    var meColor: Color { Color(hex: p.myHex) }
    var partnerColor: Color { Color(hex: p.partnerHex) }
    var scheme: ColorScheme? {
        switch p.theme {
        case .system: return nil
        case .dark: return .dark
        case .light: return .light
        }
    }

    func color(_ w: Who?) -> Color {
        switch w {
        case .me: return meColor
        case .partner: return partnerColor
        case nil: return .secondary
        }
    }

    func name(_ w: Who) -> String {
        let n = (w == .me ? p.myName : p.partnerName).trimmingCharacters(in: .whitespaces)
        if n.isEmpty { return w == .me ? "Я" : "Партнёр" }
        return n
    }

    var scopeTitle: String {
        switch scope {
        case .we: return "Мы"
        case .me: return name(.me)
        case .partner: return name(.partner)
        }
    }

    func cycleScope() {
        switch scope {
        case .we: scope = .me
        case .me: scope = .partner
        case .partner: scope = .we
        }
        tap()
    }

    func visible(_ owner: Who?) -> Bool {
        switch scope {
        case .we: return true
        case .me: return owner == .me
        case .partner: return owner == .partner
        }
    }

    // MARK: Модули
    var active: [Module] { p.order.filter { !p.disabled.contains($0) } }
    /// Нижняя панель: первые четыре включённых раздела. Чат в панель не попадает — в нём панель скрыта.
    var bar: [Module] { Array(active.filter { $0 != .chat }.prefix(4)) }
    var more: [Module] { active.filter { !bar.contains($0) } }

    /// Новый порядок нижней панели после перетаскивания: остальные разделы сохраняют своё место после неё.
    func setBar(_ mods: [Module]) {
        let rest = data.profile.order.filter { !mods.contains($0) }
        guard mods + rest != data.profile.order else { return }
        data.profile.order = mods + rest
        selectionTick()
    }

    /// Цвет стекла: 0 — прозрачное, 1 — матовое, 2 — окрашенное в цвет пары.
    var glassTint: Color {
        switch p.glassMode {
        case 1: return Pal.card.opacity(0.72)
        case 2: return meColor.opacity(0.22)
        default: return Pal.card.opacity(0.32)
        }
    }

    func selectionTick() {
        guard p.haptics else { return }
        UISelectionFeedbackGenerator().selectionChanged()
    }

    // MARK: Утилиты
    func tap() {
        guard p.haptics else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    func success() {
        sfx(.done)
        guard p.haptics else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    /// Только вибро-отклик «успех», без звука.
    func hapticOK() {
        guard p.haptics else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    /// Короткий звук интерфейса (уважает выключатель в «Оформлении» и беззвучный режим).
    func sfx(_ k: Sfx.Kind) {
        guard p.sound else { return }
        Sfx.shared.play(k)
    }

    func bind<T: Identifiable>(_ kp: WritableKeyPath<AppData, [T]>, _ item: T) -> Binding<T> {
        Binding(
            get: { self.data[keyPath: kp].first(where: { $0.id == item.id }) ?? item },
            set: { v in
                if let i = self.data[keyPath: kp].firstIndex(where: { $0.id == item.id }) {
                    self.data[keyPath: kp][i] = v
                }
            }
        )
    }

    var daysTogether: Int {
        let c = Calendar.current
        return max(0, c.dateComponents([.day], from: c.startOfDay(for: p.start), to: c.startOfDay(for: Date())).day ?? 0)
    }

    private static let anniversaryID = UUID()

    func events(on date: Date) -> [EventItem] {
        let c = Calendar.current
        var out = data.events.filter { e in
            if e.yearly {
                guard c.startOfDay(for: date) >= c.startOfDay(for: e.date) else { return false }
                return c.component(.day, from: e.date) == c.component(.day, from: date)
                    && c.component(.month, from: e.date) == c.component(.month, from: date)
            }
            return c.isDate(e.date, inSameDayAs: date)
        }
        let s = p.start
        if c.component(.day, from: s) == c.component(.day, from: date),
           c.component(.month, from: s) == c.component(.month, from: date),
           c.component(.year, from: date) > c.component(.year, from: s) {
            out.insert(EventItem(id: Store.anniversaryID, title: "Годовщина", date: date, emoji: "💞", yearly: true), at: 0)
        }
        return out.sorted { $0.date < $1.date }
    }

    func addPoints(_ w: Who, _ n: Int = 1) {
        if w == .me { data.pointsMe += n } else { data.pointsPartner += n }
    }

    func level(_ w: Who) -> Int { (w == .me ? data.pointsMe : data.pointsPartner) / 5 + 1 }
}

// MARK: - Уведомления

enum Notifier {
    static func request() async -> Bool {
        guard Demo.screen == nil else { return false }
        return (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    static func cancel(_ id: String) {
        guard Demo.screen == nil else { return }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [id])
    }

    static func schedule(id: String, title: String, body: String, at date: Date) {
        guard Demo.screen == nil, date > Date() else { return }
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = body
        c.sound = .default
        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: c, trigger: trigger))
    }

    static func setDaily(_ on: Bool, hour: Int = 20) {
        guard Demo.screen == nil else { return }
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ["daily-question"])
        guard on else { return }
        let c = UNMutableNotificationContent()
        c.title = "Вопрос дня"
        c.body = "Ответьте друг другу — это займёт минуту"
        c.sound = .default
        var d = DateComponents()
        d.hour = hour
        center.add(UNNotificationRequest(identifier: "daily-question", content: c,
                                         trigger: UNCalendarNotificationTrigger(dateMatching: d, repeats: true)))
    }
}
