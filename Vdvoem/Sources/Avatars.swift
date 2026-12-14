import SwiftUI
import PhotosUI

// MARK: - Аватарки: своё фото у каждого, синхронизируется с партнёром

struct AvatarItem: Identifiable, Codable, Hashable {
    var id = UUID()
    var who: Who
    var jpeg: Data
    var date = Date()
}

enum AvatarCache {
    private static let cache = NSCache<NSString, UIImage>()

    static func image(_ item: AvatarItem) -> UIImage? {
        let key = (item.id.uuidString + "\(item.jpeg.count)") as NSString
        if let c = cache.object(forKey: key) { return c }
        guard let img = UIImage(data: item.jpeg) else { return nil }
        cache.setObject(img, forKey: key)
        return img
    }

    /// Квадрат по центру, 360×360, лёгкий JPEG — чтобы быстро уходило на сервер.
    static func encode(_ img: UIImage) -> Data? {
        let side: CGFloat = 360
        let s = min(img.size.width, img.size.height)
        guard s > 0 else { return nil }
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: fmt)
        let out = renderer.image { _ in
            let k = side / s
            let w = img.size.width * k
            let h = img.size.height * k
            img.draw(in: CGRect(x: (side - w) / 2, y: (side - h) / 2, width: w, height: h))
        }
        return out.jpegData(compressionQuality: 0.78)
    }
}

extension Store {
    func avatarItem(_ w: Who) -> AvatarItem? {
        data.avatars.filter { $0.who == w }.max { $0.date < $1.date }
    }

    func setAvatar(_ w: Who, image: UIImage?) {
        var list = data.avatars.filter { $0.who != w }
        if let image, let d = AvatarCache.encode(image) { list.append(AvatarItem(who: w, jpeg: d)) }
        data.avatars = list
        Toasts.shared.show(image == nil ? "Фото убрано" : "Фото обновлено", symbol: "person.crop.circle.badge.checkmark")
    }
}

/// Круглое лицо: фото, если есть, иначе цветной круг с первой буквой имени.
struct AvatarFace: View {
    @EnvironmentObject var store: Store
    let who: Who
    var size: CGFloat = 40
    @ScaledMetric(relativeTo: .body) private var monogramScale: CGFloat = 1

    var body: some View {
        ZStack {
            if let item = store.avatarItem(who), let img = AvatarCache.image(item) {
                Image(uiImage: img).resizable().scaledToFill()
            } else {
                // Оба конца непрозрачного градиента сохраняют контраст инициала
                // независимо от цвета карточки, пользовательского оттенка и фотофона.
                let base = store.color(who)
                let edge: Color = HSB.luminance(base) >= 0.179 ? .white : .black
                let shades = [HSB.mix(base, edge, 0.04), HSB.mix(base, edge, 0.20)]
                Circle().fill(LinearGradient(colors: shades, startPoint: .topLeading, endPoint: .bottomTrailing))
                Text(String(store.name(who).uppercased().prefix(1)))
                    .font(.system(size: size * min(0.60, 0.44 * monogramScale), weight: .semibold, design: .rounded))
                    .foregroundStyle(base.onAccent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .frame(width: size * 0.82)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(store.name(who))
        .accessibilityAddTraits(.isImage)
    }
}

/// Строка в настройках: превью, выбрать фото, убрать фото.
struct AvatarPickerRow: View {
    @EnvironmentObject var store: Store
    let who: Who
    @State private var picked: PhotosPickerItem?
    @State private var loading = false

    var body: some View {
        let hasAvatar = store.avatarItem(who) != nil
        HStack(spacing: 14) {
            AvatarFace(who: who, size: 56)
                .overlay(Circle().stroke(store.color(who), lineWidth: 2).padding(-3))
            VStack(alignment: .leading, spacing: 2) {
                Text(store.name(who)).font(.subheadline.weight(.semibold))
                Text(hasAvatar ? "Фото установлено" : "Без фото").font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            if loading { ProgressView() }
            PhotosPicker(selection: $picked, matching: .images) {
                Text(hasAvatar ? "Заменить" : "Выбрать")
                    .font(.footnote.weight(.semibold))
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(Pal.field, in: Capsule())
            }
            if hasAvatar {
                Button { withAnimation(Motion.spring) { store.setAvatar(who, image: nil) } } label: {
                    Image(systemName: "trash").font(.footnote.weight(.semibold)).foregroundStyle(.red)
                        .padding(8).background(Pal.field, in: Circle())
                }
            }
        }
        .onChange(of: picked) { _, item in load(item) }
    }

    private func load(_ item: PhotosPickerItem?) {
        guard let item else { return }
        loading = true
        Task {
            defer { loading = false; picked = nil }
            if let d = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: d) {
                withAnimation(Motion.spring) { store.setAvatar(who, image: img) }
            }
        }
    }
}
