import SwiftUI

struct CalendarView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dynamicTypeSize) private var type
    @ScaledMetric(relativeTo: .body) private var columnWidth: CGFloat = 34
    @ScaledMetric(relativeTo: .body) private var rowHeight: CGFloat = 44
    @State private var month = Date()
    @State private var selected = Date()
    @State private var adding = false

    private var cal: Calendar { Calendar.ru }
    private let weekdays = [
        ("Пн", "Понедельник"), ("Вт", "Вторник"), ("Ср", "Среда"),
        ("Чт", "Четверг"), ("Пт", "Пятница"), ("Сб", "Суббота"), ("Вс", "Воскресенье")
    ]
    private var dayWidth: CGFloat { max(44, columnWidth.rounded(.up)) }

    private var dayHeight: CGFloat { max(44, rowHeight.rounded(.up)) }

    private func sentenceCase(_ value: String) -> String {
        value.prefix(1).uppercased() + String(value.dropFirst())
    }

    private func days() -> [Date?] {
        let c = cal
        guard let start = c.date(from: c.dateComponents([.year, .month], from: month)),
              let range = c.range(of: .day, in: .month, for: start) else { return [] }
        let offset = (c.component(.weekday, from: start) - c.firstWeekday + 7) % 7
        var out: [Date?] = Array(repeating: nil, count: offset)
        for d in range { out.append(c.date(byAdding: .day, value: d - 1, to: start)) }
        return out
    }

    private func shift(_ n: Int) {
        guard let next = VDCalendarMarkers.shifted(month, selected: selected, by: n, calendar: cal) else { return }
        month = next.month
        selected = next.selected
        store.tap()
    }

    private var entryLayout: AnyLayout {
        type.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 12))
    }

    private var monthTitle: some View {
        Text(sentenceCase(month.formatted(Date.FormatStyle().locale(ruLocale).month(.wide).year())))
            .font(.title3.weight(.semibold)).multilineTextAlignment(.center)
            .foregroundStyle(Pal.ink)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }

    var body: some View {
        let cells = days()
        let eventItems = store.data.events
        let tasks = store.data.tasks
        let markers = VDCalendarMarkers(
            days: cells.compactMap { $0 },
            datedEvents: eventItems.compactMap { $0.yearly ? nil : $0.date },
            yearlyEvents: eventItems.compactMap { $0.yearly ? $0.date : nil },
            activeDueDates: tasks.compactMap { $0.done ? nil : $0.due },
            anniversaryStart: store.p.start,
            eventCalendar: Calendar.current,
            gridCalendar: cal
        )
        Screen {
            VStack(spacing: 10) {
                // A long month should never have to fit between two fixed tap targets at AX sizes.
                if type >= .xLarge { monthTitle }
                HStack {
                    Button { shift(-1) } label: {
                        Image(systemName: "chevron.left").frame(minWidth: 44, minHeight: 44)
                    }
                    .foregroundStyle(.primary).accessibilityLabel("Предыдущий месяц")
                    .accessibilityIdentifier("calendar.previous")
                    Spacer()
                    if type < .xLarge {
                        monthTitle
                        Spacer()
                    }
                    Button { shift(1) } label: {
                        Image(systemName: "chevron.right").frame(minWidth: 44, minHeight: 44)
                    }
                    .foregroundStyle(.primary).accessibilityLabel("Следующий месяц")
                    .accessibilityIdentifier("calendar.next")
                }
                .foregroundStyle(Pal.ink)
                .background(Pal.field, in: RoundedRectangle(cornerRadius: min(16, store.radius), style: .continuous))
                // One grid and one identity for each date even when a larger
                // text size requires horizontal scrolling. No second button tree.
                let gridWidth = dayWidth * 7 + 6
                ScrollView(.horizontal) {
                    monthGrid(cells, markers: markers)
                        .containerRelativeFrame(.horizontal) { width, _ in max(width, gridWidth) }
                }
                .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            }
            .padding(14).card()
            .background(Pal.card, in: RoundedRectangle(cornerRadius: store.radius, style: .continuous))

            if !cal.isDateInToday(selected) {
                Button {
                    month = Date()
                    selected = month
                    store.tap()
                } label: {
                    Label("Вернуться к сегодня", systemImage: "calendar").font(.subheadline.weight(.semibold))
                        .frame(minHeight: 44)
                }
                .foregroundStyle(.primary).frame(maxWidth: .infinity, alignment: .leading)
            }
            SectionTitle(sentenceCase(selected.formatted(Date.FormatStyle().locale(ruLocale).weekday(.wide).day().month(.wide))))
            let evs = store.events(on: selected)
            let dueTasks = store.data.tasks.filter { t in
                guard let d = t.due, !t.done else { return false }
                return cal.isDate(d, inSameDayAs: selected)
            }
            if evs.isEmpty && dueTasks.isEmpty {
                Text("В этот день ничего не запланировано")
                    .font(.subheadline).foregroundStyle(Pal.ink2).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity).padding(20).card()
            }
            ForEach(evs) { e in
                entryLayout {
                    CalendarEventBadge(emoji: e.emoji)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(e.title).font(.headline).foregroundStyle(Pal.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(e.yearly ? "каждый год" : e.date.formatted(Date.FormatStyle().locale(ruLocale).hour().minute()))
                            .font(.subheadline.weight(.medium)).monospacedDigit()
                            .foregroundStyle(Pal.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                    if !type.isAccessibilitySize { Spacer() }
                    if store.data.events.contains(where: { $0.id == e.id }) {
                        Button(role: .destructive) {
                            guard let i = store.data.events.firstIndex(of: e) else { return }
                            store.data.events.remove(at: i)
                            Notifier.cancel(e.id.uuidString)
                        } label: {
                            Image(systemName: "trash").foregroundStyle(Pal.overdue)
                                .frame(minWidth: 44, minHeight: 44)
                        }
                        .accessibilityLabel("Удалить событие")
                        .accessibilityHint(e.title)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .card()
                .background(Pal.card, in: RoundedRectangle(cornerRadius: store.radius, style: .continuous))
            }
            ForEach(dueTasks) { t in
                entryLayout {
                    Image(systemName: "checklist").foregroundStyle(Pal.ink2)
                    Text(t.title).font(.body.weight(.medium))
                        .fixedSize(horizontal: false, vertical: true)
                    if !type.isAccessibilitySize { Spacer() }
                    Chip(text: "задача", color: store.color(t.owner))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14).card()
            }
        }
        .navigationTitle("Календарь")
        .pairToolbar(scope: false, add: { adding = true })
        .sheet(isPresented: $adding) { AddEventSheet(date: selected) }
    }

    private func monthGrid(_ cells: [Date?], markers: VDCalendarMarkers) -> some View {
        Grid(horizontalSpacing: 1, verticalSpacing: 6) {
            GridRow {
                ForEach(weekdays.indices, id: \.self) { i in
                    Text(weekdays[i].0).font(.body.weight(.medium))
                        .foregroundStyle(Pal.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(minWidth: dayWidth, maxWidth: .infinity)
                        .accessibilityLabel(weekdays[i].1)
                        .accessibilityAddTraits(.isHeader)
                }
            }
            ForEach(0..<((cells.count + 6) / 7), id: \.self) { week in
                GridRow {
                    ForEach(0..<7, id: \.self) { weekday in
                        let i = week * 7 + weekday
                        if cells.indices.contains(i), let day = cells[i] {
                            dayCell(day, has: markers.events.contains(day), hasTask: markers.tasks.contains(day))
                        } else {
                            Color.clear
                                .frame(minWidth: dayWidth, maxWidth: .infinity, minHeight: dayHeight)
                                .gridCellUnsizedAxes(.vertical)
                                .accessibilityHidden(true)
                        }
                    }
                }
            }
        }
        .background(Pal.card)
    }

    private func dayCell(_ d: Date, has: Bool, hasTask: Bool) -> some View {
        let isSel = cal.isDate(d, inSameDayAs: selected)
        let isToday = cal.isDateInToday(d)
        let summary = [isToday ? "Сегодня" : nil, has ? "Есть события" : nil, hasTask ? "Есть задачи" : nil]
            .compactMap { $0 }.joined(separator: ", ")
        return Button { selected = d; store.tap() } label: {
            // The number drives the button's intrinsic size. Reserve space below it
            // for the two optional marks; neither mark changes text alignment.
            Text(cal.component(.day, from: d), format: .number.grouping(.never))
                .font(.body.weight(isToday || isSel ? .bold : .medium))
                .monospacedDigit()
                .foregroundStyle(isSel ? Pal.card : Pal.ink)
                .padding(.top, 4)
                .padding(.bottom, 12)
                .frame(minWidth: dayWidth, maxWidth: .infinity, minHeight: dayHeight)
                .background {
                    let shape = RoundedRectangle(cornerRadius: min(store.radius, 16), style: .continuous)
                    if isSel { shape.fill(Pal.ink) }
                    else if isToday { shape.strokeBorder(Pal.meText, lineWidth: 2) }
                }
                .overlay(alignment: .bottom) {
                    HStack(spacing: 3) {
                        if has { Circle().fill(isSel ? Pal.card : Pal.partnerText).frame(width: 5, height: 5) }
                        if hasTask { Capsule().fill(isSel ? Pal.card : Pal.meText).frame(width: 10, height: 5) }
                    }
                    .padding(.bottom, 5)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true) // The day button announces both markers in its value.
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(d.formatted(Date.FormatStyle().locale(ruLocale).weekday(.wide).day().month(.wide).year()))
        .accessibilityValue(summary)
        .accessibilityAddTraits(isSel ? .isSelected : [])
        .accessibilityIdentifier("calendar.day.\(cal.component(.day, from: d))")
    }
}

// В модели остаётся исходный эмодзи: старые записи, уведомления и виджет совместимы.
// В календаре и его редакторе используем один набор масштабируемых знаков.
private struct CalendarEventIcon: Identifiable {
    let id: String
    let symbol: String
    let title: String

    static let all: [CalendarEventIcon] = [
        .init(id: "📌", symbol: "pin.fill", title: "Событие"),
        .init(id: "🎂", symbol: "birthday.cake.fill", title: "День рождения"),
        .init(id: "💞", symbol: "heart.fill", title: "Вдвоём"),
        .init(id: "🍽️", symbol: "fork.knife", title: "Еда"),
        .init(id: "✈️", symbol: "airplane", title: "Перелёт"),
        .init(id: "🎬", symbol: "film.fill", title: "Фильм"),
        .init(id: "🎁", symbol: "gift.fill", title: "Подарок"),
        .init(id: "🏠", symbol: "house.fill", title: "Дом"),
        .init(id: "🏋️", symbol: "dumbbell.fill", title: "Тренировка"),
        .init(id: "👨‍👩‍👧", symbol: "person.3.fill", title: "Семья"),
        .init(id: "🚆", symbol: "tram.fill", title: "Поездка"),
        .init(id: "🍿", symbol: "popcorn.fill", title: "Кинотеатр"),
        .init(id: "🌿", symbol: "leaf.fill", title: "Прогулка")
    ]
}

private struct CalendarEventBadge: View {
    let emoji: String
    var selected = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.r(13), style: .continuous)
        Group {
            if let icon = CalendarEventIcon.all.first(where: { $0.id == emoji }) {
                Label(icon.title, systemImage: icon.symbol)
                    .labelStyle(.iconOnly).symbolRenderingMode(.monochrome)
            } else {
                // Не теряем нестандартный значок из уже сохранённой записи.
                Text(emoji).fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(.title3.weight(.medium))
        .foregroundStyle(Pal.partnerText)
        .padding(6).frame(minWidth: 44, minHeight: 44)
        .background(Pal.field, in: shape)
        .overlay { if selected { shape.strokeBorder(Color.primary, lineWidth: 2) } }
    }
}

struct AddEventSheet: View {
    @EnvironmentObject var store: Store
    @State var date: Date
    @State private var title = ""
    @State private var emoji = "📌"
    @State private var yearly = false
    @State private var remind = true

    var body: some View {
        FormSheet(title: "Новое событие", canSave: !title.trimmingCharacters(in: .whitespaces).isEmpty, onSave: save) {
            Section {
                TextField("Название", text: $title)
                DatePicker("Когда", selection: $date)
                Toggle("Повторять каждый год", isOn: $yearly)
                if store.p.notifications { Toggle("Напомнить", isOn: $remind) }
            }
            Section("Значок") {
                ScrollView(.horizontal) {
                    HStack {
                        ForEach(CalendarEventIcon.all) { icon in
                            Button { emoji = icon.id } label: {
                                CalendarEventBadge(emoji: icon.id, selected: icon.id == emoji)
                            }
                            .buttonStyle(PressStyle())
                            .accessibilityLabel(icon.title)
                            .accessibilityAddTraits(icon.id == emoji ? .isSelected : [])
                        }
                    }
                }.scrollIndicators(.hidden)
            }
        }
    }

    private func save() {
        let e = EventItem(title: title.trimmingCharacters(in: .whitespaces), date: date, emoji: emoji, yearly: yearly)
        store.data.events.append(e)
        if store.p.notifications && remind { Notifier.schedule(id: e.id.uuidString, title: e.emoji + " " + e.title, body: "Скоро", at: date) }
        store.success()
    }
}
