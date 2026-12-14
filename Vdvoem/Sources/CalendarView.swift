import SwiftUI

struct CalendarView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dynamicTypeSize) private var type
    @ScaledMetric(relativeTo: .body) private var numberWidth: CGFloat = 28
    @ScaledMetric(relativeTo: .caption) private var weekdayWidth: CGFloat = 25
    @State private var month = Date()
    @State private var selected = Date()
    @State private var adding = false

    private var cal: Calendar { Calendar.ru }
    private let weekdays = ["Пн", "Вт", "Ср", "Чт", "Пт", "Сб", "Вс"]
    private var dayWidth: CGFloat { max(44, max(numberWidth, weekdayWidth).rounded(.up)) }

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
            .font(.headline).multilineTextAlignment(.center)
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
                if type >= .xxLarge { monthTitle }
                HStack {
                    Button { shift(-1) } label: {
                        Image(systemName: "chevron.left").frame(minWidth: 44, minHeight: 44)
                    }
                    .foregroundStyle(.primary).accessibilityLabel("Предыдущий месяц")
                    .accessibilityIdentifier("calendar.previous")
                    Spacer()
                    if type < .xxLarge {
                        monthTitle
                        Spacer()
                    }
                    Button { shift(1) } label: {
                        Image(systemName: "chevron.right").frame(minWidth: 44, minHeight: 44)
                    }
                    .foregroundStyle(.primary).accessibilityLabel("Следующий месяц")
                    .accessibilityIdentifier("calendar.next")
                }
                // Keep all seven columns aligned; a large font scrolls instead of shrinking.
                let gridWidth = dayWidth * 7 + 6
                ViewThatFits(in: .horizontal) {
                    monthGrid(cells, markers: markers).frame(minWidth: gridWidth)
                    ScrollView(.horizontal) {
                        monthGrid(cells, markers: markers).frame(width: gridWidth)
                    }
                }
            }
            .padding(14).card()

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
                    Text(e.emoji).font(.title2)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(e.title).font(.body.weight(.medium)).foregroundStyle(Pal.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(e.yearly ? "каждый год" : e.date.formatted(Date.FormatStyle().locale(ruLocale).hour().minute()))
                            .font(.caption).foregroundStyle(Pal.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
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
                .padding(14).card()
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
        VStack(spacing: 6) {
            HStack(spacing: 1) {
                ForEach(weekdays, id: \.self) {
                    Text($0).font(.caption.weight(.semibold)).foregroundStyle(Pal.ink2)
                        .fixedSize().frame(maxWidth: .infinity).accessibilityHidden(true)
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: dayWidth), spacing: 1), count: 7), spacing: 6) {
                ForEach(cells.indices, id: \.self) { i in
                    if let day = cells[i] {
                        dayCell(day, has: markers.events.contains(day), hasTask: markers.tasks.contains(day))
                    } else {
                        Color.clear.frame(minHeight: 44).accessibilityHidden(true)
                    }
                }
            }
        }
    }

    private func dayCell(_ d: Date, has: Bool, hasTask: Bool) -> some View {
        let isSel = cal.isDate(d, inSameDayAs: selected)
        let isToday = cal.isDateInToday(d)
        return Button { selected = d; store.tap() } label: {
            VStack(spacing: 3) {
                Text("\(cal.component(.day, from: d))")
                    .font(.body.weight(isToday ? .semibold : .regular))
                    .monospacedDigit().fixedSize()
                    .foregroundStyle(isSel ? Pal.card : Pal.ink)
                HStack(spacing: 3) {
                    if has { Circle().fill(isSel ? Pal.card : Pal.partnerText).frame(width: 5, height: 5) }
                    if hasTask { Capsule().fill(isSel ? Pal.card : Pal.meText).frame(width: 10, height: 5) }
                    if !has && !hasTask { Color.clear.frame(width: 5, height: 5) }
                }
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(isSel ? Pal.ink : Color.clear, in: RoundedRectangle(cornerRadius: min(store.radius, 16), style: .continuous))
            .overlay {
                if isToday && !isSel {
                    RoundedRectangle(cornerRadius: min(store.radius, 16), style: .continuous)
                        .strokeBorder(Pal.faint, lineWidth: 1)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(d.formatted(Date.FormatStyle().locale(ruLocale).weekday(.wide).day().month(.wide)))
        .accessibilityValue(has && hasTask ? "События и задачи" : (has ? "Есть события" : (hasTask ? "Есть задачи" : "")))
        .accessibilityAddTraits(isSel ? .isSelected : [])
        .accessibilityIdentifier("calendar.day.\(cal.component(.day, from: d))")
    }
}

struct AddEventSheet: View {
    @EnvironmentObject var store: Store
    @State var date: Date
    @State private var title = ""
    @State private var emoji = "📌"
    @State private var yearly = false
    @State private var remind = true
    private let emojis = ["📌", "🎂", "💞", "🍽️", "✈️", "🎬", "🎁", "🏠", "🏋️", "👨‍👩‍👧"]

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
                        ForEach(emojis, id: \.self) { e in
                            Text(e).font(.title)
                                .padding(8)
                                .background(e == emoji ? store.meColor.opacity(0.25) : Color.clear, in: Circle())
                                .onTapGesture { emoji = e }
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
