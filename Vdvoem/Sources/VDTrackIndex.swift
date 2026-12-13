import Foundation

/// Вычисления для одного счётчика. Не держим снимки Store между кадрами:
/// при смене часового пояса, дня или истории расчёт сразу актуален.
enum VDTrackIndex {
    static func count(_ events: [TrackerEvent], counter: UUID, who: Who?, on day: Date,
                      calendar: Calendar = .current) -> Int {
        let span = calendar.dateInterval(of: .day, for: day)
        var count = 0
        for event in events where event.counter == counter && (who == nil || event.who == who) {
            if let span {
                // end — полночь уже следующего дня. Длина дня не всегда 24 часа.
                if event.date >= span.start && event.date < span.end { count += 1 }
            } else if calendar.isDate(event.date, inSameDayAs: day) {
                count += 1
            }
        }
        return count
    }

    /// Пропущенный сегодня день не обрывает вчерашнюю серию.
    /// Участники и повторы в один день считаются одной отметкой.
    static func streak(_ events: [TrackerEvent], counter: UUID, on day: Date = Date(),
                       calendar: Calendar = .current) -> Int {
        var days = Set<Date>()
        for event in events where event.counter == counter {
            days.insert(calendar.startOfDay(for: event.date))
        }
        guard !days.isEmpty else { return 0 }
        var cursor = day
        var key = calendar.startOfDay(for: cursor)
        if !days.contains(key) {
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: cursor) else { return 0 }
            cursor = yesterday
            key = calendar.startOfDay(for: cursor)
        }
        var length = 0
        while days.remove(key) != nil {
            length += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = previous
            key = calendar.startOfDay(for: cursor)
        }
        return length
    }
}
