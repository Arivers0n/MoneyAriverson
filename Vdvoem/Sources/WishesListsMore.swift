import SwiftUI

// MARK: - Хотелки

struct WishesView: View {
    @EnvironmentObject var store: Store
    @State private var adding = false


    var body: some View {
        let items = store.data.wishes.filter { store.visible($0.owner) }
        Screen {
            if items.isEmpty {
                EmptyState(icon: "gift",
                           title: store.scope == .partner ? "У партнёра пока нет идей" : "Добавьте первую идею",
                           text: store.scope == .partner ? "Можно записать идею для партнёра. Бронь останется сюрпризом." : "Сохраните подарок, ссылку или пожелание. Партнёр сможет оставить сюрприз в секрете.",
                           action: "Добавить хотелку", onTap: { adding = true })
            }
            ForEach(items) { w in WishRow(w: store.bind(\.wishes, w)) }
        }
        .navigationTitle("Хотелки")
        .pairToolbar(add: { adding = true })
        .sheet(isPresented: $adding) { AddWishSheet(owner: store.scope == .partner ? .partner : .me) }
    }
}

struct WishRow: View {
    @EnvironmentObject var store: Store
    @Binding var w: Wish
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                Text(w.title)
                    .font(.headline)
                    .foregroundStyle(Pal.ink)
                    .strikethrough(w.got)
                    .lineLimit(nil)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 3)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .accessibilityValue(w.got ? "Получено" : "Не получено")
                Menu {
                    Button(w.got ? "Не получено" : "Получено", systemImage: "checkmark.circle") { w.got.toggle() }
                    // Бронь видит только «чужой» человек: у владельца статус не показывается.
                    if w.owner == .partner {
                        Button(w.reserved ? "Снять бронь" : "Тайно забронировать", systemImage: "lock") { w.reserved.toggle() }
                    }
                    Button("Удалить", systemImage: "trash", role: .destructive) {
                        let id = w.id
                        store.data.wishes.removeAll { $0.id == id }
                    }
                } label: {
                    Image(systemName: "ellipsis").foregroundStyle(Pal.ink2)
                        .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("Действия с хотелкой")
                .accessibilityHint(w.title)
            }
            // Реквизиты получают всю ширину, в том числе под кнопкой меню.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { details }.fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading, spacing: 8) { details }
            }
            if !w.note.isEmpty {
                Text(w.note).font(.subheadline).foregroundStyle(Pal.ink2)
                    .lineLimit(nil).fixedSize(horizontal: false, vertical: true)
            }
            if let url = WishLink.normalized(w.link) {
                Link(destination: url) {
                    Label("Ссылка", systemImage: "link")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Pal.ink)
                        .lineLimit(nil).fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .frame(minHeight: 44)
                        .background(Pal.field, in: RoundedRectangle(cornerRadius: Theme.r(14), style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(w.title)
            }
            if w.reserved && w.owner == .partner {
                Label("Вы забронировали этот подарок", systemImage: "lock.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.primary)
                    .lineLimit(nil).fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(Pal.field, in: RoundedRectangle(cornerRadius: Theme.r(14), style: .continuous))
            }
        }
        .padding(type.isAccessibilitySize ? 10 : 14).card()
    }

    @ViewBuilder private var details: some View {
        HStack(spacing: 6) {
            Circle().fill(store.color(w.owner))
                .frame(width: 10, height: 10)
                .overlay(Circle().strokeBorder(Pal.ink2, lineWidth: 0.6))
            Text(store.name(w.owner))
                .font(.footnote.weight(.medium))
                .foregroundStyle(Pal.ink)
                .lineLimit(nil).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 9).padding(.vertical, 5)
        .background(Pal.field, in: RoundedRectangle(cornerRadius: Theme.r(12), style: .continuous))
        if !w.price.isEmpty { Chip(text: w.price + " ₽") }
        let stars = min(max(w.priority, 0), 2) + 1
        // Приоритет — одно текстовое значение, а не ряд маленьких кнопок.
        Text(String(repeating: "★", count: stars))
            .font(.subheadline.weight(.semibold))
            .tracking(1)
            .foregroundStyle(Pal.warning)
            .fixedSize(horizontal: false, vertical: true)
            .frame(minWidth: 44, minHeight: 44, alignment: .leading)
            .accessibilityLabel("Приоритет: \(stars) из 3")
    }
}

extension Who {
    var asScope: Scope { self == .me ? .me : .partner }
}

private enum WishLink {
    static func normalized(_ raw: String) -> URL? {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        guard let parsed = URLComponents(string: value) else { return nil }
        let input = parsed.scheme == nil ? "https://" + value : value
        guard let split = input.range(of: "://"),
              let authority = input[split.upperBound...].split(omittingEmptySubsequences: false, whereSeparator: { "/?#".contains($0) }).first,
              !authority.contains("%"), !authority.contains("@"),
              let parts = URLComponents(string: input),
              !authority.contains(":") || parts.port != nil,
              let scheme = parts.scheme?.lowercased(), scheme == "http" || scheme == "https",
              parts.user == nil, parts.password == nil, parts.port.map({ (1...65535).contains($0) }) ?? true,
              let url = parts.url, let host = url.host, host.utf8.count <= 253 else { return nil }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2, labels.allSatisfy({ label in
            let bytes = label.utf8
            return (1...63).contains(bytes.count) && bytes.first != 45 && bytes.last != 45 &&
                bytes.allSatisfy { (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 }
        }) else { return nil }
        return url
    }
}

struct AddWishSheet: View {
    @EnvironmentObject var store: Store
    @State private var title = ""
    @State private var owner: Who = .me
    @State private var price = ""
    @State private var link = ""
    @State private var note = ""
    @State private var priority = 1

    init(owner: Who = .me) { self._owner = State(initialValue: owner) }

    private var cleanTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var cleanLink: String { link.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var validLink: Bool { cleanLink.isEmpty || WishLink.normalized(cleanLink) != nil }

    var body: some View {
        FormSheet(title: "Новая хотелка", canSave: !cleanTitle.isEmpty && validLink, onSave: {
            guard !cleanTitle.isEmpty, validLink else { return }
            let url = WishLink.normalized(cleanLink)?.absoluteString ?? ""
            store.data.wishes.insert(Wish(title: cleanTitle, owner: owner, price: price, link: url, note: note, priority: priority), at: 0)
            store.success()
        }) {
            Section {
                TextField("Что хочется?", text: $title)
                WhoPicker(who: $owner)
            }
            Section {
                TextField("Цена, ₽", text: $price).keyboardType(.numberPad)
                TextField("Ссылка", text: $link).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                if !validLink {
                    Label("Укажите ссылку на сайт, например shop.ru/gift.", systemImage: "exclamationmark.circle")
                        .font(.footnote).foregroundStyle(.primary)
                }
                TextField("Заметка (размер, цвет)", text: $note)
                Picker("Как сильно", selection: $priority) {
                    Text("★").tag(0); Text("★★").tag(1); Text("★★★").tag(2)
                }
                .modifier(AppearanceChoiceStyle())
            }
        }
    }
}

// MARK: - Списки

struct ListsView: View {
    @EnvironmentObject var store: Store
    @State private var adding = false

    var body: some View {
        Screen {
            if store.data.lists.isEmpty {
                EmptyState(icon: "list.bullet.rectangle", title: "Общие списки",
                           text: "Покупки, фильмы, места, рецепты — всё, что хочется собрать вдвоём.",
                           action: "Создать список", onTap: { adding = true })
            }
            ForEach(store.data.lists) { l in
                NavigationLink { ListDetail(list: store.bind(\.lists, l)) } label: {
                    HStack(spacing: 14) {
                        Text(l.emoji).font(.title).frame(minWidth: 44, minHeight: 44)
                            .background(Pal.field, in: RoundedRectangle(cornerRadius: Theme.r(12), style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(l.title).font(.body.weight(.semibold))
                                .fixedSize(horizontal: false, vertical: true)
                            Text("\(l.items.filter { $0.done }.count) из \(l.items.count)")
                                .font(.caption).foregroundStyle(Pal.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(Pal.muted)
                    }
                    .padding(14).card()
                }
                .buttonStyle(PressStyle())
            }
        }
        .navigationTitle("Списки")
        .pairToolbar(scope: false, add: { adding = true })
        .sheet(isPresented: $adding) { AddListSheet() }
    }
}

struct AddListSheet: View {
    @EnvironmentObject var store: Store
    @State private var title = ""
    @State private var emoji = "🛒"
    private let presets: [(String, String)] = [("🛒", "Покупки"), ("🎬", "Фильмы"), ("📍", "Места"),
                                               ("🍝", "Рецепты"), ("📚", "Книги"), ("🧳", "В поездку")]

    var body: some View {
        FormSheet(title: "Новый список", canSave: !title.trimmingCharacters(in: .whitespaces).isEmpty, onSave: {
            store.data.lists.append(UserList(title: title, emoji: emoji))
        }) {
            Section { TextField("Название", text: $title) }
            Section("Быстрый выбор") {
                ForEach(presets, id: \.1) { p in
                    Button { emoji = p.0; title = p.1 } label: { Text("\(p.0)  \(p.1)").foregroundStyle(.primary) }
                }
            }
        }
    }
}

struct ListDetail: View {
    @EnvironmentObject var store: Store
    @Environment(\.dynamicTypeSize) private var type
    @Binding var list: UserList
    @State private var text = ""

    var body: some View {
        Screen {
            HStack {
                TextField("Добавить пункт", text: $text, prompt: Text("Новый пункт").foregroundColor(Pal.muted))
                    .submitLabel(.done).onSubmit(add).frame(minHeight: 44)
                Button(action: add) {
                    Image(systemName: "plus.circle.fill").font(.title2)
                        .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("Добавить пункт")
                .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(14).card()

            ForEach($list.items) { $e in
                VStack(alignment: .leading, spacing: 6) {
                    if type >= .xxLarge { itemTitle(e) }
                    HStack(spacing: 12) {
                        Button { e.done.toggle(); store.tap() } label: {
                            Image(systemName: e.done ? "checkmark.circle.fill" : "circle").font(.title3)
                                .foregroundStyle(e.done ? Pal.meText : Pal.muted)
                                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(PressStyle())
                        .accessibilityLabel(e.done ? "Вернуть пункт: \(e.title)" : "Отметить выполненным: \(e.title)")
                        .accessibilityValue(e.done ? "Выполнено" : "Не выполнено")
                        if type < .xxLarge { itemTitle(e) }
                        Spacer(minLength: 0)
                        Button {
                            let id = e.id
                            list.items.removeAll { $0.id == id }
                        } label: {
                            Image(systemName: "xmark").font(.subheadline.weight(.semibold)).foregroundStyle(Pal.muted)
                                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(PressStyle())
                        .accessibilityLabel("Удалить пункт: \(e.title)")
                    }
                }
                .padding(.horizontal, 10).padding(.vertical, 6).card()
            }
        }
        .navigationTitle("\(list.emoji) \(list.title)")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Убрать выполненные", systemImage: "checkmark.circle") { list.items.removeAll { $0.done } }
                    Button("Удалить список", systemImage: "trash", role: .destructive) {
                        let id = list.id
                        store.data.lists.removeAll { $0.id == id }
                    }
                } label: { Image(systemName: "ellipsis.circle") }
                .accessibilityLabel("Действия со списком")
            }
        }
    }

    private func itemTitle(_ entry: ListEntry) -> some View {
        Text(entry.title).strikethrough(entry.done).foregroundStyle(entry.done ? Pal.muted : Pal.ink)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func add() {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        list.items.append(ListEntry(title: t))
        text = ""
        store.tap()
    }
}

// MARK: - Ещё

// В «Ещё» и «Оформлении» не больше 24 вариантов. Меряем и невидимые
// строки: при смене системного шрифта они должны вырасти вместе с видимыми.
struct VDAdaptiveTiles: Layout {
    let minimum: CGFloat
    let singleColumn: Bool
    var columnLimit: Int = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        plan(proposal.width, subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let layout = plan(bounds.width, subviews)
        for (index, rect) in layout.frames.enumerated() {
            subviews[index].place(at: CGPoint(x: bounds.minX + rect.minX, y: bounds.minY + rect.minY),
                                  anchor: .topLeading,
                                  proposal: ProposedViewSize(width: rect.width, height: rect.height))
        }
    }

    private func plan(_ proposed: CGFloat?, _ subviews: Subviews) -> VDTilePlan {
        VDTilePlan(proposed: proposed, minimum: minimum, singleColumn: singleColumn,
                   count: subviews.count, columnLimit: columnLimit) { i, width in
            subviews[i].sizeThatFits(ProposedViewSize(width: width, height: nil)).height
        }
    }
}

private struct VDTilePlan {
    let size: CGSize
    let frames: [CGRect]

    init(proposed: CGFloat?, minimum: CGFloat, singleColumn: Bool,
         count: Int, columnLimit: Int, measure: (Int, CGFloat) -> CGFloat) {
        let gap: CGFloat = 12
        let ideal = max(44, minimum)
        let width = proposed.flatMap { $0.isFinite ? max(0, $0) : nil } ?? ideal
        guard count > 0, width > 0 else {
            size = CGSize(width: width, height: 0)
            frames = []
            return
        }
        let limit = singleColumn ? 1 : min(max(1, columnLimit), count)
        var columns = limit
        while columns > 1, (width + gap) / CGFloat(columns) - gap < ideal { columns -= 1 }
        let cell = (width + gap) / CGFloat(columns) - gap
        var rects = [CGRect]()
        rects.reserveCapacity(count)
        var y: CGFloat = 0
        for start in stride(from: 0, to: count, by: columns) {
            let end = min(start + columns, count)
            var height: CGFloat = 0
            for i in start..<end {
                height = max(height, measure(i, cell).rounded(.up))
            }
            for i in start..<end {
                rects.append(CGRect(x: CGFloat(i - start) * (cell + gap), y: y,
                                    width: cell, height: height))
            }
            y += height + (end == count ? 0 : gap)
        }
        size = CGSize(width: width, height: y)
        frames = rects
    }
}

struct MoreView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var type
    @State private var search = ""
    @FocusState private var searchFocused: Bool
    @ScaledMetric(relativeTo: .subheadline) private var minimumTileWidth: CGFloat = 156

    private var answeredToday: Bool {
        let a = store.data.answers.first { $0.id == Date().dayKey }
        return !(a?.me.isEmpty ?? true)
    }

    // Короткое пояснение на плитке, полная формулировка остаётся в VoiceOver.
    // Поиск понимает обе, в том числе старые слова «устройстве» и «сообщения».
    private func tileSummary(_ module: Module) -> String? {
        switch module {
        case .chat: return "Ваша переписка"
        case .games: return "Рядом и онлайн"
        default: return nil
        }
    }

    private var query: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var sections: [Module] {
        if query.isEmpty { return store.more }
        return store.active.filter {
            $0.title.localizedStandardContains(query)
                || $0.subtitle.localizedStandardContains(query)
                || (tileSummary($0)?.localizedStandardContains(query) ?? false)
        }
    }

    var body: some View {
        let entries = sections
        let pins = Set(store.bar)
        let captions = VDTileCaptionColors(theme: ThemeDef.find(store.p.themeID), scheme: colorScheme)
        Screen(hardTopEdge: false) {
            searchField
            if query.isEmpty {
                tools
            }
            if entries.isEmpty {
                if query.isEmpty {
                    ContentUnavailableView("Здесь пока нет разделов", systemImage: "square.grid.2x2",
                                           description: Text("Откройте настройки, чтобы выбрать функции для двоих."))
                } else {
                    ContentUnavailableView.search(text: query)
                    Button("Очистить поиск") { search = "" }.frame(minHeight: 44)
                }
            } else {
                VDAdaptiveTiles(minimum: max(156, minimumTileWidth), singleColumn: type.isAccessibilitySize) {
                    ForEach(entries) { module in
                        let pinned = pins.contains(module)
                        NavigationLink { ModuleView(module: module) } label: {
                            tile(module, pinned: pinned, captions: captions)
                        }
                        .buttonStyle(PressStyle())
                        .accessibilityLabel(module.title)
                        .accessibilityValue(accessibilityInfo(module, pinned: pinned))
                        .accessibilityIdentifier("more." + module.rawValue)
                    }
                }
            }
        }
        .navigationTitle("Ещё")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .scrollDismissesKeyboard(.interactively)
        .pairToolbar()
    }

    // Поле растёт с системным шрифтом; у подсказки свой контраст в каждой теме.
    private var searchField: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.r(16), style: .continuous)
        return HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(Pal.ink2)
                .accessibilityHidden(true)
            TextField("Поиск по разделам", text: $search, prompt: Text("Поиск").foregroundColor(Pal.ink2))
                .textFieldStyle(.plain)
                .font(.body)
                .foregroundStyle(Pal.ink)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .focused($searchFocused)
                .onSubmit { searchFocused = false }
                .padding(.vertical, 9)
                .frame(minHeight: 44)
                .accessibilityLabel("Поиск по разделам")
            if searchFocused || !search.isEmpty {
                Button {
                    if search.isEmpty { searchFocused = false } else { search = "" }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.body).foregroundStyle(Pal.ink2)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(search.isEmpty ? "Закрыть клавиатуру" : "Очистить поиск")
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .background(Pal.field, in: shape)
        .overlay(shape.strokeBorder(searchFocused ? Pal.meText : Pal.ink.opacity(0.18), lineWidth: searchFocused ? 1.5 : 0.75)
            .allowsHitTesting(false))
    }

    private var tools: some View {
        let layout = type >= .xLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 4))
        return layout {
            NavigationLink { SettingsView() } label: { tool("Настройки", "gearshape") }
            NavigationLink { AppearanceView() } label: { tool("Оформление", "paintpalette") }
            NavigationLink { ReorderView() } label: { tool("Порядок", "arrow.up.arrow.down") }
                .accessibilityLabel("Порядок разделов")
        }
        .padding(6)
        .background(Pal.card, in: RoundedRectangle(cornerRadius: store.radius, style: .continuous))
        .buttonStyle(PressStyle())
        .padding(.vertical, 4)
    }

    private func tool(_ title: String, _ symbol: String) -> some View {
        let stacked = type < .xLarge
        let layout = stacked
            ? AnyLayout(VStackLayout(spacing: 6))
            : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            Image(systemName: symbol).font(.headline).foregroundStyle(Pal.meText)
                .frame(minWidth: 24).accessibilityHidden(true)
            Text(title)
                .font(stacked ? .caption.weight(.medium) : .body.weight(.medium))
                .foregroundStyle(Pal.ink)
                .lineLimit(nil)
                .multilineTextAlignment(stacked ? .center : .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: 48, alignment: stacked ? .center : .leading)
        .contentShape(Rectangle())
    }

    private func accessibilityInfo(_ module: Module, pinned: Bool) -> String {
        var parts = [module.subtitle]
        if module.locked { parts.append("Защищено") }
        if module == .question && !answeredToday { parts.append("Вы ещё не ответили") }
        if pinned { parts.append("В нижней панели") }
        return parts.joined(separator: ". ")
    }

    private func tile(_ module: Module, pinned: Bool, captions: VDTileCaptionColors) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                ArtIcon(symbol: module.icon, color: Color(hex: module.hex), size: 19)
                    .accessibilityHidden(true)
                Spacer(minLength: 2)
                if module == .question && !answeredToday {
                    Circle().fill(Pal.partnerText).frame(width: 9, height: 9)
                }
                if module.locked { Image(systemName: "lock.fill").font(.footnote).foregroundStyle(Pal.ink2) }
                if pinned {
                    Image(systemName: "pin.fill").font(.footnote).foregroundStyle(Pal.ink2)
                }
            }
            .padding(.bottom, 4)
            Text(module.title)
                .font(.headline)
                .foregroundStyle(Color.primary)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 2)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(tileSummary(module) ?? module.subtitle)
                .font(.subheadline)
                .foregroundStyle(captions.ink)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 2)
                .frame(maxWidth: .infinity, alignment: .leading)
                // Только под подписью: стекло, цвет и узор самой карточки остаются.
                .background {
                    RoundedRectangle(cornerRadius: Theme.r(5), style: .continuous)
                        .fill(captions.card)
                        .padding(.horizontal, -4)
                        .allowsHitTesting(false)
                }
                .animation(nil, value: colorScheme)
        }
        .multilineTextAlignment(.leading)
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 112, maxHeight: .infinity, alignment: .topLeading)
        .card()
        .contentShape(Rectangle())
    }
}
