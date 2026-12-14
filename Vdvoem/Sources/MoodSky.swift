import SwiftUI

// MARK: - Настроение: стеклянная банка и общая лента

func moodOf(_ i: Int) -> JarMood {
    // Только представление: неизвестный код нельзя выдавать за «Отлично» или «Устал(а)».
    guard jarMoods.indices.contains(i) else {
        return JarMood(id: i, title: "Без оценки", emoji: "", hex: "89939D")
    }
    return jarMoods[i]
}

struct JarView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.screenActive) private var screenActive
    @Environment(\.dynamicTypeSize) private var textSize
    @VDMotionActive private var motionActive
    @ScaledMetric(relativeTo: .subheadline) private var dateWidth: CGFloat = 30
    @State private var journal = Journal([])
    @State private var openDay: Date?
    @State private var limit = 10

    /// Один снимок на изменение данных или суток, а не новый проход для каждой ячейки.
    /// Архив сохраняет все записи, включая те, где часы другого устройства спешат.
    private struct Journal {
        struct Day: Identifiable {
            let id: Date
            let records: [JarBall]  // новые сверху
            func moods(_ who: Who) -> [Int] {
                // На полоске шириной в несколько десятков точек сохраняем первый и
                // последний цвета дня. Все исходные записи остаются в истории.
                let samples = records.reversed().compactMap { $0.who == who ? $0.mood : nil }
                guard samples.count > 12 else { return samples }
                return (0...11).map { samples[$0 * (samples.count - 1) / 11] }
            }
        }

        let history: [JarBall]
        let days: [Day]
        let todayBalls: [JarBall]
        let updatedAt: Date
        let nextRefresh: Date

        init(_ entries: [JarBall], now: Date = Date(), calendar: Calendar = .current) {
            updatedAt = now
            let today = calendar.startOfDay(for: now)
            let tomorrow = calendar.dateInterval(of: .day, for: now)?.end ?? now.addingTimeInterval(3600)
            let dates = (0..<14).reversed().compactMap { offset in
                calendar.date(byAdding: .day, value: -offset, to: today).map { calendar.startOfDay(for: $0) }
            }
            history = entries.sorted {
                if $0.date == $1.date { return $0.id.uuidString > $1.id.uuidString }
                return $0.date > $1.date
            }
            var next = tomorrow
            var grouped: [Date: [JarBall]] = [:]
            let start = dates.first ?? today
            for ball in history {
                if ball.date < start { break }
                if ball.date > now {
                    next = min(next, ball.date)
                    continue
                }
                grouped[calendar.startOfDay(for: ball.date), default: []].append(ball)
            }
            nextRefresh = next
            days = dates.map { Day(id: $0, records: grouped[$0] ?? []) }
            todayBalls = Array((grouped[today] ?? []).reversed())
        }

        func last(_ who: Who) -> JarBall? {
            // В сводке, как и в «Сегодня», показываем последнюю известную оценку.
            // Для дня только с неизвестными кодами оставляем подпись «Без оценки».
            todayBalls.last { $0.who == who && jarMoods.indices.contains($0.mood) }
                ?? todayBalls.last { $0.who == who }
        }

        var sameWave: Bool {
            // Не делаем вывод о совпадении, если свежая запись не распознана.
            guard let a = todayBalls.last(where: { $0.who == .me }),
                  let b = todayBalls.last(where: { $0.who == .partner }),
                  jarMoods.indices.contains(a.mood) else { return false }
            return a.mood == b.mood
        }

        var countTitle: String {
            let n = todayBalls.count
            if n == 0 { return "Пока пусто" }
            if (11...14).contains(n % 100) { return "\(n) шариков" }
            switch n % 10 {
            case 1: return "\(n) шарик"
            case 2...4: return "\(n) шарика"
            default: return "\(n) шариков"
            }
        }
    }

    private var active: Bool { screenActive && scenePhase == .active }

    var body: some View {
        GeometryReader { geo in
            let width = min(920, max(0, geo.size.width - 28))
            let split = width >= 640 && textSize < .xxLarge
            let lane = split ? (width - 20) / 2 : width
            let layout = split
                ? AnyLayout(HStackLayout(alignment: .center, spacing: 20))
                : AnyLayout(VStackLayout(spacing: 14))
            ScrollView {
                VStack(spacing: 16) {
                    layout {
                        summary(width: lane).frame(width: lane)
                        Composer(width: lane) {
                            openDay = nil
                            limit = 10
                        }
                        .frame(width: lane)
                    }
                    ribbon(width: width)
                    history(width: width)
                }
                .frame(width: width)
                .padding(.top, 8).padding(.bottom, 24)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .background(ThemeBackground())
        .navigationTitle("Настроение")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: store.data.jar, initial: true) { _, _ in refresh() }
        .onChange(of: active) { _, visible in if visible { refresh() } }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            refresh()
        }
        .task(id: active ? journal.updatedAt : nil) {
            guard active else { return }
            // Следующая локальная полночь (в том числе сутки с переходом на зимнее время)
            // или ближайшая отметка с опережающих часов. В фоне таймер снят.
            let delay = max(0.1, journal.nextRefresh.timeIntervalSinceNow + 0.1)
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            guard !Task.isCancelled, active else { return }
            refresh()
        }
    }

    private func refresh() {
        let next = Journal(store.data.jar)
        if let day = openDay, !next.days.contains(where: { $0.id == day }) {
            openDay = nil
            limit = 10
        }
        journal = next
    }

    // MARK: Сегодня

    private func summary(width: CGFloat) -> some View {
        let stack = textSize >= .xxLarge || width < 280
        let layout = stack ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
        let jarWidth = stack ? min(170, width) : min(200, width * 0.47)
        return layout {
            VStack(spacing: 1) {
                GlassJar(balls: journal.todayBalls)
                    .frame(width: jarWidth, height: jarWidth * 1.26)
                if motionActive && !stack {
                    Label("Качните банку", systemImage: "hand.draw")
                        .font(.caption).foregroundStyle(Pal.ink2).accessibilityHidden(true)
                }
            }
            .frame(width: jarWidth)
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Сегодня").font(.subheadline).foregroundStyle(Pal.ink2)
                    Text(journal.countTitle).font(.title2.bold()).foregroundStyle(Pal.ink)
                        .contentTransition(motionActive ? .numericText() : .identity)
                }
                .accessibilityHidden(true)
                if journal.todayBalls.count > GlassJar.capacity {
                    Text("Видны последние \(GlassJar.capacity)").font(.caption).foregroundStyle(Pal.ink2)
                }
                ForEach(Who.allCases, id: \.self) { who in person(who) }
                if journal.sameWave {
                    Label("На одной волне", systemImage: "waveform")
                        .font(.footnote.weight(.semibold)).foregroundStyle(Pal.meText)
                        .transition(motionActive ? .opacity : .identity)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .animation(motionActive ? Motion.enter : nil, value: journal.todayBalls.count)
        }
    }

    private func person(_ who: Who) -> some View {
        let last = journal.last(who)
        let valid = last.flatMap { jarMoods.indices.contains($0.mood) ? jarMoods[$0.mood] : nil }
        return HStack(spacing: 9) {
            AvatarFace(who: who, size: 30)
                .overlay(Circle().strokeBorder(store.color(who), lineWidth: 1.5))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(store.name(who)).font(.subheadline.weight(.semibold)).foregroundStyle(Pal.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text(valid.map { "\($0.emoji) \($0.title)" } ?? (last == nil ? "Нет отметок" : "Без оценки"))
                    .font(.footnote).foregroundStyle(Pal.ink2)
            }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Быстрая отметка

    /// Локальное состояние: набор заметки не перестраивает всю историю.
    private struct Composer: View {
        @EnvironmentObject private var store: Store
        @Environment(\.dynamicTypeSize) private var textSize
        @VDMotionActive private var motionActive
        @State private var selected = 1
        @State private var note = ""
        @State private var lastDrop: TimeInterval?
        @FocusState private var writing: Bool
        let width: CGFloat
        let didSave: () -> Void

        private var expanded: Bool { textSize.isAccessibilitySize || width < 274 }

        var body: some View {
            let layout = expanded ? AnyLayout(VStackLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: 6))
            VStack(alignment: .leading, spacing: 12) {
                heading
                layout {
                    ForEach(jarMoods) { mood in choice(mood) }
                }
                .animation(motionActive ? Motion.spring : nil, value: selected)
                TextField("Заметка для двоих", text: $note,
                          prompt: Text("Заметка для двоих").foregroundColor(Pal.muted), axis: .vertical)
                    .focused($writing).lineLimit(1...4).foregroundStyle(Pal.ink)
                    .font(.body).padding(.horizontal, 12).padding(.vertical, 10)
                    .frame(minHeight: 44)
                    .background(Pal.field, in: RoundedRectangle(cornerRadius: Theme.r(14), style: .continuous))
                    .accessibilityHint("По желанию. Заметку увидит партнёр.")
                    .accessibilityIdentifier("mood.note")
                Button(action: save) {
                    Label("Добавить шарик", systemImage: "plus.circle.fill")
                        .multilineTextAlignment(.center).bigButton()
                }
                .buttonStyle(PressStyle())
                .disabled(store.recoveryRequired)
                .accessibilityIdentifier("mood.add")
            }
            .padding(14).card()
        }

        private var heading: some View {
            let layout = textSize >= .xxLarge || width < 310
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 3))
                : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
            return layout {
                Text("Как вы сейчас?").font(.headline).foregroundStyle(Pal.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if !expanded {
                    Text(moodOf(selected).title).font(.subheadline.weight(.medium)).foregroundStyle(Pal.meText)
                }
            }
        }

        private func choice(_ mood: JarMood) -> some View {
            let on = selected == mood.id
            let color = Color(hex: mood.hex)
            return Button {
                if !on { lastDrop = nil }
                selected = mood.id
                store.selectionTick()
            } label: {
                HStack(spacing: 10) {
                    Text(mood.emoji).font(.system(size: 26))
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(color.opacity(on ? 0.29 : 0.11)))
                        .overlay(Circle().strokeBorder(on ? Pal.ink : color.opacity(0.22), lineWidth: on ? 2 : 1))
                        .overlay(alignment: .bottomTrailing) {
                            if on && !expanded {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 15, weight: .semibold)).foregroundStyle(Pal.ink)
                                    .background(Pal.card, in: Circle())
                            }
                        }
                    if expanded {
                        Text(mood.title).font(.body).foregroundStyle(Pal.ink)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if on { Image(systemName: "checkmark").foregroundStyle(Pal.meText) }
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 48)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel(Text(mood.title))
            .accessibilityAddTraits(on ? .isSelected : [])
            .accessibilityIdentifier("mood.pick.\(mood.id)")
        }

        private func save() {
            guard !store.recoveryRequired, jarMoods.indices.contains(selected) else { return }
            // Два касания одной кнопки не должны отправлять ещё один пустой шарик.
            let now = ProcessInfo.processInfo.systemUptime
            let clean = note.trimmingCharacters(in: .whitespacesAndNewlines)
            if let lastDrop, now - lastDrop < 0.65, clean.isEmpty { return }
            lastDrop = now
            store.addBall(mood: selected, note: clean)
            store.hapticOK()
            writing = false
            note = ""
            didSave()
        }
    }

    // MARK: Две недели

    private func ribbon(width: CGFloat) -> some View {
        let unit = max(44, dateWidth)
        let available = max(0, width - 24)
        let fit = max(1, Int((available + 2) / (unit + 2)))
        let columns = fit >= 14 ? 14 : min(7, fit)
        let grid = Array(repeating: GridItem(.flexible(minimum: 0), spacing: 2), count: columns)
        return VStack(alignment: .leading, spacing: 12) {
            Text("Две недели").font(.headline).foregroundStyle(Pal.ink)
            LazyVGrid(columns: grid, spacing: 4) {
                ForEach(journal.days) { day in dayButton(day) }
            }
            Text("Сверху ваши отметки, снизу — партнёра. Выберите день, чтобы увидеть записи.")
                .font(.footnote).foregroundStyle(Pal.ink2)
        }
        .padding(12).card()
    }

    private func dayButton(_ day: Journal.Day) -> some View {
        let selected = openDay == day.id
        let today = day.id == journal.days.last?.id
        let shape = RoundedRectangle(cornerRadius: Theme.r(12), style: .continuous)
        return Button {
            selectDay(selected ? nil : day.id)
        } label: {
            VStack(spacing: 4) {
                Text(day.id.formatted(Date.FormatStyle().locale(ruLocale).day()))
                    .font(.subheadline.weight(today || selected ? .bold : .regular).monospacedDigit())
                    .foregroundStyle(today ? Pal.meText : Pal.ink)
                moodLine(day.moods(.me))
                moodLine(day.moods(.partner))
            }
            .padding(.horizontal, 5).padding(.vertical, 7)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(shape.fill(selected ? Pal.field : .clear))
            .overlay(shape.strokeBorder(selected ? Pal.ink : .clear, lineWidth: 1.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(Text(day.id.formatted(Date.FormatStyle().locale(ruLocale).weekday(.wide).day().month(.wide))))
        .accessibilityValue(Text("Записей: \(day.records.count)"))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(today ? "mood.day.today" : "mood.day.\(Int(day.id.timeIntervalSince1970))")
    }

    private func moodLine(_ moods: [Int]) -> some View {
        var colors = moods.map { jarMoods.indices.contains($0) ? Color(hex: jarMoods[$0].hex) : Pal.muted }
        if colors.isEmpty { colors.append(Pal.ink.opacity(0.12)) }
        if colors.count == 1 { colors.append(colors[0]) }
        return Capsule().fill(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
            .frame(height: 5)
    }

    private func selectDay(_ date: Date?) {
        store.selectionTick()
        openDay = date
        limit = 10
    }

    // MARK: История без ограничения в десять записей

    private func history(width: CGFloat) -> some View {
        let day = journal.days.first { $0.id == openDay }
        let entries = day?.records ?? journal.history
        let title = day.map { $0.id.formatted(Date.FormatStyle().locale(ruLocale).day().month(.wide)) } ?? "История"
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(title).font(.headline).foregroundStyle(Pal.ink)
                Spacer(minLength: 4)
                if day != nil {
                    Button {
                        selectDay(nil)
                    } label: {
                        Text("Все дни").font(.subheadline.weight(.semibold)).foregroundStyle(Pal.meText)
                            .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle()).accessibilityIdentifier("mood.history.clear")
                }
            }
            if entries.isEmpty {
                Text(day == nil ? "Здесь появятся ваши настроения и заметки." : "В этот день нет отметок.")
                    .font(.subheadline).foregroundStyle(Pal.ink2)
            } else {
                ForEach(entries.prefix(limit)) { ball in
                    if ball.id != entries.first?.id { Divider() }
                    row(ball, wide: width >= 550 && !textSize.isAccessibilitySize)
                }
                if entries.count > limit {
                    Button {
                        limit += 10
                    } label: {
                        Text("Показать ещё").font(.callout.weight(.semibold)).foregroundStyle(Pal.meText)
                            .frame(maxWidth: .infinity, minHeight: 44).background(Pal.field, in: Capsule())
                    }
                    .buttonStyle(PressStyle()).accessibilityIdentifier("mood.history.more")
                }
            }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).card()
    }

    private func row(_ ball: JarBall, wide: Bool) -> some View {
        let mood = jarMoods.indices.contains(ball.mood) ? jarMoods[ball.mood] : nil
        let stamp = ball.date.formatted(Date.FormatStyle().locale(ruLocale).day().month(.abbreviated).year().hour().minute())
        return HStack(alignment: .top, spacing: 12) {
            AvatarFace(who: ball.who, size: 36)
                .overlay(Circle().strokeBorder(store.color(ball.who), lineWidth: 1.5))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(store.name(ball.who)).font(.subheadline.weight(.semibold)).foregroundStyle(Pal.ink)
                Text(mood.map { "\($0.emoji) \($0.title)" } ?? "Без оценки")
                    .font(.body).foregroundStyle(Pal.ink)
                if !ball.note.isEmpty { Text(ball.note).font(.body).foregroundStyle(Pal.ink2) }
                if !wide { Text(stamp).font(.caption).foregroundStyle(Pal.muted) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if wide { Text(stamp).font(.footnote).foregroundStyle(Pal.muted) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("mood.record.\(ball.id.uuidString)")
    }
}
