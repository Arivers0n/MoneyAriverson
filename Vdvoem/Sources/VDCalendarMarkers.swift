import Foundation

/// A render-local index. It does not own or cache application records.
struct VDCalendarMarkers {
    let events: Set<Date>
    let tasks: Set<Date>

    init(days: [Date], datedEvents: [Date], yearlyEvents: [Date], activeDueDates: [Date],
         anniversaryStart: Date, eventCalendar: Calendar, gridCalendar: Calendar) {
        struct MonthDay: Hashable { let month: Int; let day: Int }
        func monthDay(_ date: Date) -> MonthDay {
            let parts = eventCalendar.dateComponents([.month, .day], from: date)
            return MonthDay(month: parts.month ?? 0, day: parts.day ?? 0)
        }
        let ordinary = Set(datedEvents.map { eventCalendar.startOfDay(for: $0) })
        let recurring = Set(yearlyEvents.map(monthDay))
        let anniversary = monthDay(anniversaryStart)
        let firstYear = eventCalendar.component(.year, from: anniversaryStart)
        events = Set(days.filter { d in
            if ordinary.contains(eventCalendar.startOfDay(for: d)) { return true }
            let md = monthDay(d)
            return recurring.contains(md) || (md == anniversary && eventCalendar.component(.year, from: d) > firstYear)
        })
        let due = Set(activeDueDates.map { gridCalendar.startOfDay(for: $0) })
        tasks = Set(days.filter { due.contains(gridCalendar.startOfDay(for: $0)) })
    }

    static func shifted(_ month: Date, selected: Date, by n: Int, calendar: Calendar) -> (month: Date, selected: Date)? {
        guard let start = calendar.dateInterval(of: .month, for: month)?.start,
              let next = calendar.date(byAdding: .month, value: n, to: start),
              let days = calendar.range(of: .day, in: .month, for: next) else { return nil }
        let day = min(calendar.component(.day, from: selected), days.count)
        guard let target = calendar.date(byAdding: .day, value: day - 1, to: next) else { return nil }
        return (next, target)
    }
}
