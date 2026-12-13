import Foundation

/// Выборки конкретного экрана. На диске остаются исходные модели.
enum VDHistoryIndex {
    struct Story: Identifiable {
        let item: StatusItem
        let until: Date?
        var id: UUID { item.id }
    }

    struct Day: Identifiable {
        let id: Date
        var stories: [Story] = []
    }

    static func statuses(_ items: [StatusItem], owner: Who?, now: Date = Date(),
                         calendar: Calendar = .current) -> [Day] {
        let sorted = items.filter { owner == nil || $0.who == owner }.sorted { $0.started > $1.started }
        var groups: [Day] = []
        var latest: [Who: Date] = [:]
        var next: [Who: Date] = [:]
        var current = Set<Who>()
        for item in sorted {
            let day = calendar.startOfDay(for: item.started)
            if groups.last?.id != day { groups.append(Day(id: day)) }
            // Следующий статус должен начаться строго позже. Если два
            // пришли с одинаковой датой, они не обрывают друг друга.
            let who = item.who
            if latest[who] != item.started {
                next[who] = latest[who]
                latest[who] = item.started
            }
            let end: Date?
            if let later = next[who] {
                end = later
            } else if item.expires > now && current.insert(who).inserted {
                end = nil
            } else {
                end = min(item.expires, now)
            }
            groups[groups.count - 1].stories.append(Story(item: item, until: end))
        }
        return groups
    }

    /// Экран и счётчики используют одни группы. Старые некорректные
    /// значения не выходят за границы массивов и не создают огромные строки.
    static func movies(_ items: [MovieItem], owner: Who?) -> [[MovieItem]] {
        var sections = [[MovieItem]](repeating: [], count: 3)
        for var item in items where item.owner == owner {
            if !sections.indices.contains(item.state) { item.state = 0 }
            item.kind = min(3, max(0, item.kind))
            item.rating = min(5, max(0, item.rating))
            sections[item.state].append(item)
        }
        for i in sections.indices {
            sections[i].sort { $0.date > $1.date }
        }
        return sections
    }
}
