import SwiftUI
import UIKit
import UserNotifications
import BackgroundTasks

extension Notification.Name {
    static let vdPushToken = Notification.Name("vd.pushToken")
}

/// Системные уведомления Apple: чат, ход в игре, сигналы и т.д. приходят, даже когда приложение закрыто.
/// Если пуши недоступны (нет сертификата с Push или сервер ещё не настроен), работает запасной вариант:
/// iOS изредка будит приложение, оно проверяет новое и показывает местное уведомление.
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        guard Demo.screen == nil else { return }
        let s = deviceToken.map { String(format: "%02x", $0) }.joined()
        UserDefaults.standard.set(s, forKey: "vd.apns")
        NotificationCenter.default.post(name: .vdPushToken, object: s)
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        guard Demo.screen == nil else { return }
        UserDefaults.standard.set(false, forKey: "vd.pushOK")
    }

    // Приложение открыто — данные и так приходят вживую, баннер не нужен.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        []
    }

    // Нажали на уведомление — открываем нужный раздел.
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        guard let open = info["open"] as? String, let url = URL(string: "vdvoem://\(open)") else { return }
        await MainActor.run { UIApplication.shared.open(url) }
    }
}

enum Push {
    static let refreshID = "ru.vdvoem.app.refresh"
    static var token: String? { UserDefaults.standard.string(forKey: "vd.apns") }
    /// Токен доставлен на сервер — запасной вариант не нужен.
    static var working: Bool { UserDefaults.standard.bool(forKey: "vd.pushOK") }

    /// Просит разрешение (один раз) и регистрируется в Apple.
    @MainActor static func enable() async {
        guard Demo.screen == nil else { return }
        let c = UNUserNotificationCenter.current()
        var st = await c.notificationSettings().authorizationStatus
        if st == .notDetermined { _ = await Notifier.request(); st = await c.notificationSettings().authorizationStatus }
        guard !Task.isCancelled, st == .authorized || st == .provisional else { return }
        UIApplication.shared.registerForRemoteNotifications()
    }

    // Сериализуем смену привязки: запоздалый remove старой сессии не
    // должен отменить регистрацию нового входа с тем же токеном APNs.
    @MainActor private static var registration: Task<Void, Never>?

    @MainActor static func upload(_ sync: SyncEngine) async {
        guard Demo.screen == nil, !Task.isCancelled, let t = token, let pairID = sync.pair?.id,
              let scope = sync.checkpoint?.scope else { return }
        let previous = registration
        let current = Task { @MainActor in
            await previous?.value
            guard sync.pair?.id == pairID, sync.checkpoint?.scope == scope, token == t else { return }
            let ok = await sync.registerDevice(t)
            guard sync.pair?.id == pairID, sync.checkpoint?.scope == scope, token == t else { return }
            UserDefaults.standard.set(ok, forKey: "vd.pushOK")
        }
        registration = current
        await current.value
    }

    /// Отписка устройства не зависит от доступности сети. Серверный токен
    /// снимаем дополнительно по старой авторизации, без повторного входа.
    @MainActor static func detachCurrentDevice(bearer: String) {
        guard Demo.screen == nil else { return }
        let oldToken = token
        UIApplication.shared.unregisterForRemoteNotifications()
        UserDefaults.standard.removeObject(forKey: "vd.apns")
        UserDefaults.standard.set(false, forKey: "vd.pushOK")
        guard let oldToken, !oldToken.isEmpty, !bearer.isEmpty,
              let url = URL(string: VDConfig.base + "/api/vd/device/remove") else { return }
        let previous = registration
        registration = Task { @MainActor in
            await previous?.value
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.timeoutInterval = 8
            request.setValue(bearer, forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try? JSONEncoder().encode(["token": oldToken])
            _ = try? await URLSession.shared.data(for: request)
        }
    }

    // MARK: Запасной вариант

    static func scheduleRefresh() {
        guard Demo.screen == nil else { return }
        let r = BGAppRefreshTaskRequest(identifier: refreshID)
        r.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(r)
    }

    @MainActor static func fallbackCheck(_ sync: SyncEngine) async {
        guard Demo.screen == nil, sync.isPaired else { return }
        scheduleRefresh()
        guard !working else { return }
        for n in await sync.backgroundCheck() {
            let c = UNMutableNotificationContent()
            c.title = n.0; c.body = n.1; c.sound = .default
            c.userInfo = ["open": n.2]
            try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
        }
    }
}

extension SyncEngine {
    func registerDevice(_ token: String) async -> Bool {
        (try? await send("/api/vd/device", obj(["token": token]))) != nil
    }

    /// Для фонового запуска: догнать изменения и вернуть, что показать (заголовок, текст, раздел).
    func backgroundCheck() async -> [(String, String, String)] {
        guard pair != nil, let store else { return [] }
        let seen = Set(store.data.messages.map(\.id))
        let turns = Dictionary(store.data.matches.compactMap { m -> (UUID, Int)? in
            GameLogic.canAct(m, as: .me) ? (m.id, m.moves) : nil
        }, uniquingKeysWith: max)
        let context = pair?.id
        do { try await pull() } catch { return [] }
        guard pair?.id == context, !Task.isCancelled, !store.p.lockApp else { return [] }
        var out: [(String, String, String)] = []
        let fresh = store.data.messages.filter { !seen.contains($0.id) && $0.from == .partner }.sorted { $0.date < $1.date }
        if let last = fresh.last {
            let t = last.kind == "voice" ? "🎤 Голосовое сообщение" : last.text
            out.append((store.name(.partner), fresh.count > 1 ? "\(fresh.count) новых · \(t)" : t, "chat"))
        }
        if let g = store.data.matches.first(where: { GameLogic.canAct($0, as: .me) && (turns[$0.id] ?? -1) < $0.moves }) {
            out.append((g.kind.title, "Ваш ход", "games"))
        }
        return out
    }
}
