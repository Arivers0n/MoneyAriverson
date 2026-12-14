import SwiftUI
import CoreLocation

// MARK: - Логика новых разделов

extension Store {
    // MARK: Статус

    func statusNow(_ w: Who) -> StatusItem? {
        let now = Date()
        return data.statuses.filter { $0.who == w && $0.expires > now }.max { $0.started < $1.started }
    }

    /// Ставит статус. Своя картинка и эмодзи — по желанию; статус держится, пока его не сменят.
    func setStatus(_ kind: StatusKind, title: String? = nil, emoji: String? = nil, note: String, place: String,
                   photo: (media: String, file: String)? = nil) {
        var d = data
        let now = Date()
        for i in d.statuses.indices where d.statuses[i].who == .me && d.statuses[i].expires > now {
            d.statuses[i].expires = now
        }
        var item = StatusItem(who: .me, kind: kind.id, title: (title ?? kind.title).trimmingCharacters(in: .whitespaces),
                              note: note.trimmingCharacters(in: .whitespaces),
                              place: place.trimmingCharacters(in: .whitespaces))
        let e = (emoji ?? "").trimmingCharacters(in: .whitespaces)
        item.emoji = e.isEmpty ? nil : e
        if let photo { item.media = photo.media; item.file = photo.file }
        d.statuses.append(item)
        let old = now.addingTimeInterval(-60 * 24 * 3600)
        d.statuses.removeAll { $0.who == .me && $0.expires < old }
        data = d
        success()
    }

    /// Свои статусы, которые уже ставили: чтобы не печатать заново.
    var recentCustomStatuses: [StatusItem] {
        var seen = Set<String>()
        return data.statuses.filter { $0.who == .me && $0.kind == "custom" }
            .sorted { $0.started > $1.started }
            .filter { seen.insert($0.title + ($0.emoji ?? "")).inserted }
            .prefix(6).map { $0 }
    }

    /// Загрузка фото для статуса (то же хранилище, что у ленты, но в ленту оно не попадает).
    func uploadStatusPhoto(_ raw: Data) async throws -> (media: String, file: String) {
        guard let pairID = sync.pair?.id, Demo.screen == nil else { throw SyncError.server("Сначала подключите пару") }
        let scope = sync.checkpoint?.scope
        let photo = await PhotoPrep.prepare(from: raw)
        try Task.checkCancellation()
        guard sync.pair?.id == pairID, sync.checkpoint?.scope == scope else { throw CancellationError() }
        guard let (jpeg, _) = photo else { throw SyncError.server("Не удалось прочитать фото") }
        let r = try await sync.upload(jpeg: jpeg)
        return (r.id, r.file)
    }

    func clearStatus() {
        var d = data
        let now = Date()
        for i in d.statuses.indices where d.statuses[i].who == .me && d.statuses[i].expires > now {
            d.statuses[i].expires = now
        }
        data = d
        tap()
    }

    // MARK: Сон

    func sleep(of w: Who, day: String) -> SleepEntry? {
        data.sleeps.first { $0.who == w && $0.day == day }
    }

    func lastSleep(of w: Who) -> SleepEntry? {
        data.sleeps.filter { $0.who == w }.max { $0.day < $1.day }
    }

    func saveSleep(bed: Date, wake: Date, quality: Int) {
        let day = wake.dayKey
        let id = day + Who.me.rawValue
        var d = data
        guard wake > bed, (1...5).contains(quality) else { return }
        let e = SleepEntry(id: id, day: day, who: .me, bedtime: bed, wake: wake, quality: quality)
        if let i = d.sleeps.firstIndex(where: { $0.id == id }) { d.sleeps[i] = e } else { d.sleeps.append(e) }
        data = d
        success()
    }

    // MARK: Трекер

    static let defaultCounters: [TrackerCounter] = [
        TrackerCounter(id: UUID(uuidString: "00000000-0000-4000-8000-000000000001")!, title: "Вода", emoji: "💧", hex: "38BDF8"),
        TrackerCounter(id: UUID(uuidString: "00000000-0000-4000-8000-000000000002")!, title: "Я люблю тебя", emoji: "❤️", hex: "F43F5E"),
        TrackerCounter(id: UUID(uuidString: "00000000-0000-4000-8000-000000000003")!, title: "Объятия", emoji: "🤗", hex: "F59E0B"),
        TrackerCounter(id: UUID(uuidString: "00000000-0000-4000-8000-000000000004")!, title: "Кофе", emoji: "☕", hex: "A0674B")
    ]

    func seedCountersIfNeeded() {
        guard data.counters.isEmpty, !data.countersInitialized else { return }
        data.countersInitialized = true
        data.counters = Store.defaultCounters
    }

    func count(_ counter: UUID, who: Who?, on day: Date = Date()) -> Int {
        VDTrackIndex.count(data.tracks, counter: counter, who: who, on: day)
    }

    func addTrack(_ counter: UUID) {
        data.tracks.append(TrackerEvent(counter: counter, who: .me))
        tap()
    }

    func undoTrack(_ counter: UUID) {
        let mine = data.tracks.filter { $0.counter == counter && $0.who == .me && Calendar.current.isDateInToday($0.date) }
        guard let last = mine.max(by: { $0.date < $1.date }) else { return }
        data.tracks.removeAll { $0.id == last.id }
        tap()
    }

    /// Дней подряд, когда по счётчику была хотя бы одна запись (любого из вас).
    func streak(_ counter: UUID) -> Int {
        VDTrackIndex.streak(data.tracks, counter: counter)
    }

    // MARK: Банка настроения

    func addBall(mood: Int, note: String) {
        data.jar.append(JarBall(who: .me, mood: mood, note: note.trimmingCharacters(in: .whitespaces)))
        Toasts.shared.show("Настроение отмечено", symbol: "sparkles")
    }

    // MARK: Расстояние

    func place(of w: Who) -> PlacePoint? { data.places.first { $0.who == w } }

    func distanceKm() -> Double? {
        guard (p.shareLocation || Demo.screen != nil),
              let a = place(of: .me), let b = place(of: .partner),
              CLLocationCoordinate2DIsValid(.init(latitude: a.lat, longitude: a.lon)),
              CLLocationCoordinate2DIsValid(.init(latitude: b.lat, longitude: b.lon)) else { return nil }
        let x = CLLocation(latitude: a.lat, longitude: a.lon)
        let y = CLLocation(latitude: b.lat, longitude: b.lon)
        let kilometers = x.distance(from: y) / 1000
        return kilometers.isFinite && kilometers >= 0 ? kilometers : nil
    }

    // MARK: Игры

    func wins(_ w: Who) -> Int {
        data.matches.filter { $0.state == .won && $0.winner == w && GameLogic.isValid($0) }.count
    }
}

extension Double {
    var kmText: String {
        if self < 1 { return "\(Int(self * 1000)) м" }
        if self < 100 { return String(format: "%.1f км", self).replacingOccurrences(of: ".", with: ",") }
        return "\(Int(self.rounded())) км"
    }
}

extension Date {
    var agoText: String {
        let f = RelativeDateTimeFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.unitsStyle = .short
        return f.localizedString(for: self, relativeTo: Date())
    }
}

// MARK: - Определение местоположения (по желанию)

@MainActor
final class LocationService: NSObject, ObservableObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private weak var store: Store?
    private var lastSent: CLLocation?
    private var lastSentAt = Date.distantPast
    @Published var denied = false

    func attach(_ s: Store) {
        store = s
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        manager.pausesLocationUpdatesAutomatically = true
        apply()
    }

    private var running = false

    func apply(force: Bool = false) {
        guard let s = store, Demo.screen == nil, !s.recoveryRequired else { return }
        let allowed = s.p.shareLocation && !s.sync.historySuspended
        let wasRunning = running
        if allowed == running && !force { return }
        running = allowed
        if allowed {
            if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() }
            denied = manager.authorizationStatus == .denied || manager.authorizationStatus == .restricted
            guard !denied, manager.authorizationStatus != .notDetermined else {
                manager.stopMonitoringSignificantLocationChanges()
                return
            }
            manager.startMonitoringSignificantLocationChanges()
            manager.requestLocation()
        } else {
            manager.stopMonitoringSignificantLocationChanges()
            lastSent = nil
            lastSentAt = .distantPast
            if wasRunning, !s.p.shareLocation, s.data.places.contains(where: { $0.who == .me }) {
                // Убираем последнюю известную позицию после отключения доступа.
                Task { @MainActor [weak s] in
                    guard let s, !s.p.shareLocation else { return }
                    s.data.places.removeAll { $0.who == .me }
                }
            }
        }
    }

    func refresh() { if running && !denied { manager.requestLocation() } }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in self.apply(force: true) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        Task { @MainActor in self.publish(loc) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}

    private func publish(_ loc: CLLocation) {
        guard let s = store, running, !s.sync.historySuspended, s.p.shareLocation, !denied, loc.horizontalAccuracy >= 0,
              CLLocationCoordinate2DIsValid(loc.coordinate) else { return }
        let moved = lastSent.map { loc.distance(from: $0) } ?? .infinity
        guard moved > 200 || Date().timeIntervalSince(lastSentAt) > 600 else { return }
        lastSent = loc
        lastSentAt = Date()
        var d = s.data
        let point = PlacePoint(id: Who.me.rawValue, who: .me, lat: loc.coordinate.latitude,
                               lon: loc.coordinate.longitude, updated: Date())
        if let i = d.places.firstIndex(where: { $0.who == .me }) { d.places[i] = point } else { d.places.append(point) }
        s.data = d
    }
}
