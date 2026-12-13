import SwiftUI
import UIKit
import WidgetKit

/// Обновляет данные для виджетов при каждом изменении (с паузой, чтобы не дёргать систему).
@MainActor
final class WidgetBridge {
    static let shared = WidgetBridge()
    private var task: Task<Void, Never>?
    private struct PhotoKey: Equatable {
        let id: UUID
        let media: String
        let file: String
        init(_ photo: PhotoItem) { id = photo.id; media = photo.media; file = photo.file }
    }
    private var lastPhoto: PhotoKey?
    private var hiddenPublished = false

    private func mayDisplay(_ store: Store) -> Bool {
        Demo.screen == nil && !store.recoveryRequired && !store.p.lockApp
            && store.p.onboarded && !store.sync.historySuspended
    }

    func update(_ store: Store) {
        task?.cancel()
        // В деморежиме не обращаемся даже к общей группе.
        guard Demo.screen == nil else { return }
        guard mayDisplay(store) else { hide(); return }
        hiddenPublished = false
        task = Task { [weak store] in
            try? await Task.sleep(nanoseconds: 800_000_000)
            guard !Task.isCancelled, let store, Demo.screen == nil else { return }
            guard self.mayDisplay(store) else { self.hide(); return }
            await self.write(store)
        }
    }

    // Не ждём debounce, если включена блокировка, выполнен выход или требуется восстановление.
    private func hide() {
        lastPhoto = nil
        guard !hiddenPublished, WidgetShared.hasAccess else { return }
        let hidden = WidgetShared.writeSnapshot(VDSnapshot())
        if !hidden { WidgetShared.removeData(WidgetShared.snapshotFile) }
        WidgetShared.removePhoto()
        hiddenPublished = hidden && WidgetShared.readPhoto() == nil
        WidgetCenter.shared.reloadAllTimelines()
    }

    @discardableResult
    private func publish(_ snapshot: VDSnapshot) -> Bool {
        let ok = WidgetShared.writeSnapshot(snapshot)
        if !ok {
            WidgetShared.removeData(WidgetShared.snapshotFile)
            WidgetShared.removePhoto()
            lastPhoto = nil
        }
        WidgetCenter.shared.reloadAllTimelines()
        return ok
    }

    private func write(_ store: Store) async {
        guard WidgetShared.hasAccess else { return }
        var s = VDSnapshot()
        s.allowsDisplay = true
        s.myName = store.name(.me)
        s.partnerName = store.name(.partner)
        s.myHex = store.p.myHex
        s.partnerHex = store.p.partnerHex
        if let st = store.statusNow(.partner) {
            let k = statusKind(st.kind)
            s.statusTitle = st.title
            s.statusSymbol = k.symbol
            s.statusHex = k.hex
            s.statusNote = [st.place, st.note].filter { !$0.isEmpty }.joined(separator: " · ")
            s.statusStarted = st.started
            s.statusExpires = st.expires
        }
        func mood(_ w: Who) -> JarMood? {
            let today = store.data.jar.filter { $0.who == w && Calendar.current.isDateInToday($0.date) }
            guard let b = today.max(by: { $0.date < $1.date }) else { return nil }
            return jarMoods.indices.contains(b.mood) ? jarMoods[b.mood] : nil
        }
        s.myMoodEmoji = mood(.me)?.emoji ?? ""
        s.partnerMoodEmoji = mood(.partner)?.emoji ?? ""
        s.partnerMoodTitle = mood(.partner)?.title ?? ""
        s.distanceText = store.distanceKm()?.kmText ?? ""
        s.daysTogether = store.daysTogether
        s.togetherStart = store.p.start

        fillExtras(&s, store)

        guard let photo = store.data.photos.max(by: { $0.date < $1.date }) else {
            WidgetShared.removePhoto()
            lastPhoto = nil
            publish(s)
            return
        }
        let key = PhotoKey(photo)
        if key == lastPhoto, WidgetShared.readPhoto() != nil {
            s.hasPhoto = true
            s.photoCaption = photo.caption
            publish(s)
            return
        }

        // Обновление текста не зависит от скорости сети. Старую картинку под новой подписью не показываем.
        lastPhoto = nil
        WidgetShared.removePhoto()
        guard publish(s),
              let url = ImageCache.url(media: photo.media, file: photo.file, thumb: "480x0"),
              let (d, r) = try? await ImageCache.session.data(from: url),
              !Task.isCancelled, mayDisplay(store),
              store.data.photos.max(by: { $0.date < $1.date }).map(PhotoKey.init) == key,
              (r as? HTTPURLResponse)?.statusCode == 200,
              !d.isEmpty, UIImage(data: d) != nil,
              WidgetShared.writePhoto(d)
        else { return }
        s.hasPhoto = true
        s.photoCaption = photo.caption
        if publish(s) { lastPhoto = key }
    }

    /// Данные для дополнительных виджетов: задачи, даты, планы, хотелки, фильмы, капсула, голосование, игры, питомец.
    private func fillExtras(_ s: inout VDSnapshot, _ store: Store) {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        func tag(_ w: Who?) -> String { w == .me ? "me" : (w == .partner ? "partner" : "") }

        let open = store.data.tasks.filter { !$0.done }
        s.taskTotals = [
            "all": open.count,
            "me": open.filter { $0.owner == .me }.count,
            "partner": open.filter { $0.owner == .partner }.count
        ]
        let ordered = open.sorted { a, b in
            switch (a.due, b.due) {
            case let (x?, y?): return x < y
            case (_?, nil): return true
            case (nil, _?): return false
            default: return a.priority > b.priority
            }
        }
        s.tasks = VDSnapshot.rows(ordered, limit: 9, owner: { tag($0.owner) })
            .map { WTask(title: $0.title, who: tag($0.owner), due: $0.due, priority: $0.priority) }
        s.tasksDone = store.data.tasks.filter { $0.done }.count

        var evs: [WEvent] = []
        for e in store.data.events {
            var d: Date?
            if !e.yearly { d = cal.startOfDay(for: e.date) >= today ? cal.startOfDay(for: e.date) : nil }
            else {
                var c = cal.dateComponents([.month, .day], from: e.date)
                for add in 0...1 {
                    c.year = cal.component(.year, from: today) + add
                    if let x = cal.date(from: c), x >= today { d = x; break }
                }
            }
            if let d { evs.append(WEvent(title: e.title, emoji: e.emoji, date: d)) }
        }
        s.events = Array(evs.sorted { $0.date < $1.date }.prefix(16))
        if let end = cal.date(byAdding: .day, value: 14, to: today) {
            let days = open.compactMap { $0.due } + evs.map { $0.date }
            s.markedDays = Set(days.filter { $0 >= today && $0 < end }.map { cal.startOfDay(for: $0) }).sorted()
        }

        s.plans = store.data.plans.prefix(4).map {
            WPlan(title: $0.title, emoji: $0.emoji, done: $0.steps.filter { $0.done }.count, total: $0.steps.count, target: $0.target)
        }

        let pw = store.data.wishes.filter { $0.owner == .partner && !$0.got }
        s.wishesTotal = pw.count
        s.wishes = pw.sorted { $0.priority > $1.priority }.prefix(8).map { $0.title }

        let ms = store.data.movies.filter { $0.state < 2 }
            .sorted { ($0.state == 1 ? 0 : 1, $0.date) < ($1.state == 1 ? 0 : 1, $1.date) }
        s.movies = VDSnapshot.rows(ms, limit: 4, owner: { tag($0.owner) }).map { WMovie(title: $0.title, owner: tag($0.owner), state: $0.state, progress: $0.progress, kind: $0.kind) }

        let caps = store.data.capsules.filter { $0.opens > Date() }.sorted { $0.opens < $1.opens }
        s.capsuleCount = caps.count
        s.capsuleTitle = caps.first?.title ?? ""
        s.capsuleOpens = caps.first?.opens

        if let p = store.data.polls.last {
            s.poll = WPoll(question: p.question, options: p.options.map { WOpt(text: $0.text, votes: $0.voters.count, mine: $0.voters.contains(.me)) })
        } else { s.poll = nil }

        s.winsMe = store.data.matches.filter { $0.winner == .me }.count
        s.winsPartner = store.data.matches.filter { $0.winner == .partner }.count
        s.myTurns = store.data.matches.filter { $0.state == .playing && $0.turn == .me }.count

        if let pet = store.data.pets.first {
            s.petName = pet.name
            s.petBorn = pet.born
            s.petLastFed = pet.lastFed
            s.petAgeDays = max(0, cal.dateComponents([.day], from: cal.startOfDay(for: pet.born), to: today).day ?? 0)
            s.petFedHours = max(0, cal.dateComponents([.hour], from: pet.lastFed, to: Date()).hour ?? 0)
        } else { s.petName = "" }

        let todayMsgs = store.data.messages.filter { cal.isDateInToday($0.date) }
        s.messagesToday = todayMsgs.count
        if let last = store.data.messages.max(by: { $0.date < $1.date }) {
            switch last.kind {
            case "voice": s.lastMessage = "🎤 Голосовое"
            case "circle": s.lastMessage = "🎥 Видеосообщение"
            default: s.lastMessage = last.text
            }
        } else { s.lastMessage = "" }
    }
}
