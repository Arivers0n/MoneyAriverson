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
            HStack(alignment: .top) {
                Circle().fill(store.color(w.owner)).frame(width: 10, height: 10).padding(.top, 7)
                VStack(alignment: .leading, spacing: 4) {
                    Text(w.title).font(.body.weight(.semibold)).strikethrough(w.got)
                        .fixedSize(horizontal: false, vertical: true)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 6) { details }.fixedSize(horizontal: true, vertical: false)
                        VStack(alignment: .leading, spacing: 5) { details }
                    }
                    if !w.note.isEmpty {
                        Text(w.note).font(.caption).foregroundStyle(Pal.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let u = WishLink.normalized(w.link) {
                        Link(destination: u) {
                            Label("Ссылка", systemImage: "link").font(.subheadline)
                                .foregroundStyle(Pal.meText)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(minHeight: 44).contentShape(Rectangle())
                        }
                    }
                }
                Spacer()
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
            if w.reserved && w.owner == .partner {
                Label("Вы забронировали этот подарок", systemImage: "lock.fill")
                    .font(.caption.weight(.medium)).foregroundStyle(Pal.positive)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(type.isAccessibilitySize ? 10 : 14).card()
    }

    @ViewBuilder private var details: some View {
        Chip(text: store.name(w.owner), color: store.color(w.owner))
        if !w.price.isEmpty { Chip(text: w.price + " ₽") }
        let stars = min(max(w.priority, 0), 2) + 1
        Text(String(repeating: "★", count: stars)).font(.caption)
            .foregroundStyle(Pal.warning)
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
                .pickerStyle(.segmented)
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
                        Text(l.emoji).font(.title).frame(width: 44, height: 44)
                            .background(Pal.field, in: RoundedRectangle(cornerRadius: Theme.r(12), style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(l.title).font(.body.weight(.semibold))
                            Text("\(l.items.filter { $0.done }.count) из \(l.items.count)")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(.tertiary)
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
    @Binding var list: UserList
    @State private var text = ""

    var body: some View {
        Screen {
            HStack {
                TextField("Добавить пункт", text: $text).submitLabel(.done).onSubmit(add)
                Button(action: add) { Image(systemName: "plus.circle.fill").font(.title2) }
                    .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(14).card()

            ForEach($list.items) { $e in
                HStack(spacing: 12) {
                    Button { e.done.toggle(); store.tap() } label: {
                        Image(systemName: e.done ? "checkmark.circle.fill" : "circle").font(.title3)
                            .foregroundStyle(e.done ? store.meColor : Color.secondary)
                    }
                    .buttonStyle(PressStyle())
                    Text(e.title).strikethrough(e.done).foregroundStyle(e.done ? .secondary : .primary)
                    Spacer()
                    Button {
                        let id = e.id
                        list.items.removeAll { $0.id == id }
                    } label: { Image(systemName: "xmark").font(.caption).foregroundStyle(.tertiary) }
                    .buttonStyle(PressStyle())
                }
                .padding(14).card()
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
            }
        }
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

struct MoreView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dynamicTypeSize) private var type
    @State private var search = ""

    private var answeredToday: Bool {
        let a = store.data.answers.first { $0.id == Date().dayKey }
        return !(a?.me.isEmpty ?? true)
    }

    private var query: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var sections: [Module] {
        if query.isEmpty { return store.more }
        return store.active.filter {
            $0.title.localizedStandardContains(query) || $0.subtitle.localizedStandardContains(query)
        }
    }

    private var columns: [GridItem] {
        if type.isAccessibilitySize { return [GridItem(.flexible())] }
        if type >= .xLarge { return [GridItem(.adaptive(minimum: 190, maximum: 320), spacing: 12, alignment: .top)] }
        return [GridItem(.adaptive(minimum: 142, maximum: 260), spacing: 12, alignment: .top)]
    }

    var body: some View {
        Screen {
            if query.isEmpty {
                tools
            }
            if sections.isEmpty {
                if query.isEmpty {
                    ContentUnavailableView("Здесь пока нет разделов", systemImage: "square.grid.2x2",
                                           description: Text("Откройте настройки, чтобы выбрать функции для двоих."))
                } else {
                    ContentUnavailableView.search(text: query)
                    Button("Очистить поиск") { search = "" }.frame(minHeight: 44)
                }
            } else {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
                    ForEach(sections) { module in
                        NavigationLink { ModuleView(module: module) } label: { tile(module) }
                            .buttonStyle(PressStyle())
                            .accessibilityLabel(module.title)
                            .accessibilityValue(accessibilityInfo(module))
                            .accessibilityIdentifier("more." + module.rawValue)
                    }
                }
            }
        }
        .navigationTitle("Ещё")
        .toolbarBackground(Pal.bg, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Поиск по разделам")
        .scrollDismissesKeyboard(.interactively)
        .pairToolbar()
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

    private func accessibilityInfo(_ module: Module) -> String {
        if module.locked { return "Защищено" }
        if module == .question && !answeredToday { return "Вы ещё не ответили" }
        return module.subtitle
    }

    private func tile(_ module: Module) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                ArtIcon(symbol: module.icon, color: Color(hex: module.hex), size: 19)
                    .accessibilityHidden(true)
                Spacer(minLength: 2)
                if module == .question && !answeredToday {
                    Circle().fill(Pal.partnerText).frame(width: 9, height: 9)
                }
                if module.locked { Image(systemName: "lock.fill").font(.footnote).foregroundStyle(Pal.faint) }
                if store.bar.contains(module) {
                    Image(systemName: "pin.fill").font(.footnote).foregroundStyle(Pal.faint)
                }
            }
            Text(module.title).font(.subheadline.weight(.semibold))
                .foregroundStyle(Pal.ink)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
            Text(module.subtitle).font(.caption).foregroundStyle(Pal.muted)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
        }
        .multilineTextAlignment(.leading)
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 104, alignment: .topLeading)
        .card()
    }
}
