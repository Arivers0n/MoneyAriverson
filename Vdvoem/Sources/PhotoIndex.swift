import Foundation

/// Снимок для текущего кадра ленты или карты. При обновлении данных
/// не остаётся устаревших реакций, удалённых фотографий и прежних меток.
enum VDPhotoIndex {
    struct Reactions: Equatable {
        var mine: String?
        var theirs: String?
    }

    static func reactions(_ records: [PhotoReaction]) -> [UUID: Reactions] {
        var result: [UUID: Reactions] = [:]
        for record in records {
            // Старые файлы могут содержать дубликаты. Как и у first(where:),
            // оставляем первую запись каждого участника, а не последнюю.
            switch record.who {
            case .me:
                if result[record.photo]?.mine == nil {
                    result[record.photo, default: Reactions()].mine = record.emoji
                }
            case .partner:
                if result[record.photo]?.theirs == nil {
                    result[record.photo, default: Reactions()].theirs = record.emoji
                }
            }
        }
        return result
    }

    static func pinIDs(in photos: [PhotoItem]) -> Set<UUID> {
        var pins = Set<UUID>()
        for photo in photos {
            if let pin = photo.pin { pins.insert(pin) }
        }
        return pins
    }
}
