import SwiftUI
import PhotosUI

// MARK: - Загрузка и показ фото

enum ImageCache {
    // Бюджет распакованных изображений, не размер JPEG на диске.
    private static let budget = 64 * 1024 * 1024
    static let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 120
        c.totalCostLimit = budget
        return c
    }()
    static func remember(_ image: UIImage, key: NSString) {
        guard let cg = image.cgImage, cg.height > 0, cg.bytesPerRow > 0,
              cg.bytesPerRow <= budget / cg.height else { return }
        cache.setObject(image, forKey: key, cost: cg.bytesPerRow * cg.height)
    }

    static let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.urlCache = URLCache(memoryCapacity: 30_000_000, diskCapacity: 300_000_000)
        cfg.requestCachePolicy = .returnCacheDataElseLoad
        return URLSession(configuration: cfg)
    }()

    static func url(media: String, file: String, thumb: String?) -> URL? {
        guard Demo.screen == nil else { return nil }
        var s = "\(VDConfig.base)/api/files/vd_media/\(media)/\(file)"
        if let t = thumb { s += "?thumb=\(t)" }
        return URL(string: s)
    }
}

/// Картинка с сервера: кэш в памяти и на диске, плавное появление.
struct RemoteImage: View {
    @EnvironmentObject private var themeStore: Store   // перерисовка при смене темы
    let media: String
    let file: String
    var thumb: String? = "480x0"
    var contentMode: ContentMode = .fill
    @State private var image: UIImage?
    @State private var failed = false
    @State private var displayedKey = ""

    var body: some View {
        let key = "\(media)/\(file)/\(thumb ?? "")"
        let current = displayedKey == key
        ZStack {
            Pal.field
            if current, let image {
                Image(uiImage: image).resizable().aspectRatio(contentMode: contentMode)
                    .transition(.opacity)
            } else if current && failed {
                Image(systemName: "photo").foregroundStyle(.secondary)
            } else {
                SkeletonBox()
            }
        }
        .animation(Motion.curve(0.25), value: current && image != nil)
        .task(id: key) { await load(key) }
        .onDisappear { displayedKey = ""; image = nil }
    }

    @MainActor private func load(_ key: String) async {
        guard !Task.isCancelled else { return }
        if displayedKey == key, image != nil { return }
        displayedKey = key
        image = nil
        failed = false
        if let hit = ImageCache.cache.object(forKey: key as NSString) { image = hit; return }
        guard let url = ImageCache.url(media: media, file: file, thumb: thumb) else { failed = true; return }
        for attempt in 0..<3 {
            if attempt > 0 {
                do { try await Task.sleep(nanoseconds: UInt64(600_000_000 * attempt)) }
                catch { return }
            }
            guard !Task.isCancelled, displayedKey == key else { return }
            guard let (data, response) = try? await ImageCache.session.data(from: url),
                  !Task.isCancelled, displayedKey == key,
                  (response as? HTTPURLResponse)?.statusCode == 200,
                  let source = UIImage(data: data) else { continue }
            let ready = await source.byPreparingForDisplay() ?? source
            guard !Task.isCancelled, displayedKey == key else { return }
            ImageCache.remember(ready, key: key as NSString)
            image = ready
            return
        }
        guard !Task.isCancelled, displayedKey == key else { return }
        failed = true
    }
}

// MARK: - Добавление фото

enum PhotoPrep {
    // Одна тяжёлая конвертация за раз. Никаких UIImage через границу
    // актора: обратно передаём только готовый JPEG и пропорции кадра.
    private actor Encoder {
        func encode(_ data: Data) -> (Data, Double)? {
            guard !Task.isCancelled else { return nil }
            return autoreleasepool { PhotoPrep.jpeg(from: data) }
        }
    }

    private static let encoder = Encoder()

    static func prepare(from data: Data) async -> (Data, Double)? {
        await encoder.encode(data)
    }

    /// Уменьшает до 1600 px по длинной стороне и сжимает в JPEG.
    static func jpeg(from data: Data) -> (Data, Double)? {
        guard let img = UIImage(data: data) else { return nil }
        let maxSide: CGFloat = 1600
        let size = img.size
        guard size.width > 0, size.height > 0 else { return nil }
        let scale = min(1, maxSide / max(size.width, size.height))
        let target = CGSize(width: size.width * scale, height: size.height * scale)
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1
        let out = UIGraphicsImageRenderer(size: target, format: fmt).image { _ in
            img.draw(in: CGRect(origin: .zero, size: target))
        }
        guard let j = out.jpegData(compressionQuality: 0.8) else { return nil }
        return (j, Double(size.width / max(size.height, 1)))
    }
}

extension Store {
    /// Загружает фото и добавляет его в ленту. Бросает ошибку с понятным текстом.
    func addPhoto(jpeg: Data, ratio: Double, caption: String, pin: UUID?) async throws {
        try Task.checkCancellation()
        let r = try await sync.upload(jpeg: jpeg)
        var item = PhotoItem(who: .me, media: r.id, file: r.file)
        item.caption = caption.trimmingCharacters(in: .whitespaces)
        if let pin, data.pins.contains(where: { $0.id == pin }) { item.pin = pin }
        item.ratio = ratio
        data.photos.append(item)
        success()
    }

    func react(_ photo: UUID, emoji: String) {
        let id = photo.uuidString + Who.me.rawValue
        if let i = data.reactions.firstIndex(where: { $0.id == id }) {
            if data.reactions[i].emoji == emoji { data.reactions.remove(at: i) } else { data.reactions[i].emoji = emoji }
        } else {
            data.reactions.append(PhotoReaction(id: id, photo: photo, who: .me, emoji: emoji))
        }
        tap()
    }

    func deletePhoto(_ p: PhotoItem) {
        var next = data
        next.photos.removeAll { $0.id == p.id }
        next.reactions.removeAll { $0.photo == p.id }
        data = next
    }
}

/// Выбор фото + подпись + отправка. Используется в ленте и на карте.
struct PhotoComposer: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var sync: SyncEngine
    @Environment(\.dismiss) private var dismiss
    var pin: UUID? = nil
    @State private var picked: PhotosPickerItem?
    private struct Draft {
        let selection: PhotosPickerItem
        let pairID: String?
        let jpeg: Data
        let ratio: Double
        let preview: UIImage
    }

    @State private var draft: Draft?
    @State private var preparing = false
    @State private var caption = ""
    @State private var sending = false
    @State private var error: String?

    private var ready: Draft? {
        guard let draft, draft.selection == picked, draft.pairID == sync.pair?.id else { return nil }
        return draft
    }

    var body: some View {
        let pickerAccent = store.meColor
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    PhotosPicker(selection: $picked, matching: .images) {
                        ZStack {
                            RoundedRectangle(cornerRadius: Theme.r(20), style: .continuous).fill(Pal.card)
                            if let ready {
                                Image(uiImage: ready.preview).resizable().scaledToFill()
                                    .frame(maxWidth: .infinity).frame(height: 320).clipped()
                                    .clipShape(RoundedRectangle(cornerRadius: Theme.r(20), style: .continuous))
                            } else if preparing {
                                ProgressView("Подготовка фото…")
                            } else {
                                VStack(spacing: 8) {
                                    Image(systemName: "photo.badge.plus").font(.system(size: 38)).foregroundStyle(pickerAccent)
                                    Text("Выбрать фото").font(.headline).foregroundStyle(.primary)
                                }
                            }
                        }
                        .frame(height: 320)
                    }
                    .disabled(sending)
                    TextField("Подпись (по желанию)", text: $caption, axis: .vertical)
                        .padding(14).background(Pal.field, in: RoundedRectangle(cornerRadius: Theme.r(14), style: .continuous))
                        .disabled(sending)
                    if sync.status == .notPaired {
                        Text("Сначала соединитесь с партнёром в настройках — фото хранятся на вашем сервере.")
                            .font(.footnote).foregroundStyle(.orange)
                    }
                    if let draft, draft.pairID != sync.pair?.id {
                        Text("Пара изменилась. Выберите фото заново.").font(.footnote).foregroundStyle(.secondary)
                    }
                    if let error { Text(error).font(.footnote).foregroundStyle(.red) }
                    Button { Task { await send() } } label: {
                        HStack {
                            if sending { ProgressView().tint(Pal.bg) }
                            Text(sending ? "Отправляю…" : "Опубликовать")
                        }
                        .bigButton().opacity(ready == nil || sync.status == .notPaired ? 0.4 : 1)
                    }
                    .disabled(ready == nil || sending || sync.status == .notPaired)
                }
                .padding(16)
            }
            .background(ThemeBackground())
            .navigationTitle("Новое фото")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Закрыть") { dismiss() } } }
            .task(id: picked) { await prepareSelection(picked) }
            .onChange(of: sync.pair?.id) { _, _ in
                guard picked != nil, !sending else { return }
                draft = nil
                picked = nil
                error = "Пара изменилась. Выберите фото заново."
            }
        }
    }

    @MainActor private func prepareSelection(_ item: PhotosPickerItem?) async {
        guard !Task.isCancelled, item == picked else { return }
        if ready != nil { return }
        draft = nil
        preparing = item != nil
        guard let item else { return }
        error = nil
        let pairID = sync.pair?.id
        defer { if !Task.isCancelled, item == picked { preparing = false } }
        guard let source = try? await item.loadTransferable(type: Data.self),
              !Task.isCancelled, item == picked,
              let (jpeg, ratio) = await PhotoPrep.prepare(from: source),
              !Task.isCancelled, item == picked,
              let sourcePreview = UIImage(data: jpeg) else {
            if !Task.isCancelled, item == picked {
                error = "Не удалось прочитать фото. Выберите его ещё раз."
                picked = nil
            }
            return
        }
        let preview = await sourcePreview.byPreparingForDisplay() ?? sourcePreview
        guard !Task.isCancelled, item == picked else { return }
        draft = Draft(selection: item, pairID: pairID, jpeg: jpeg, ratio: ratio, preview: preview)
    }

    @MainActor private func send() async {
        guard let ready, !sending else { return }
        sending = true
        error = nil
        do {
            try await store.addPhoto(jpeg: ready.jpeg, ratio: ready.ratio, caption: caption, pin: pin)
            dismiss()
        } catch {
            self.error = SyncEngine.human(error)
        }
        sending = false
    }
}
