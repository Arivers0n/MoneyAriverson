import SwiftUI

// MARK: - Фильмы: у каждого свой список и общий

private let movieKinds = ["Фильм", "Сериал", "Мультфильм", "Аниме"]
private let movieEmoji = ["🎬", "📺", "🧸", "🌸"]
private let movieStates = ["Хочу посмотреть", "Смотрю", "Посмотрел"]

struct MoviesView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dynamicTypeSize) private var type
    /// 0 — мой список, 1 — партнёра, 2 — общий
    @State private var tab = 2
    @State private var editing: MovieItem?

    private func owner(for tab: Int) -> Who? { tab == 0 ? .me : (tab == 1 ? .partner : nil) }

    var body: some View {
        let sections = VDHistoryIndex.movies(store.data.movies, owner: owner(for: tab))
        Screen {
            Picker("Список", selection: $tab.animation(Motion.spring)) {
                Text(store.name(.me)).tag(0)
                Text(store.name(.partner)).tag(1)
                Text("Вместе").tag(2)
            }
            .modifier(AppearanceChoiceStyle(longLabels: store.name(.me).count > 9 || store.name(.partner).count > 9))
            .padding(.top, 4)

            stats(sections)

            if sections.allSatisfy({ $0.isEmpty }) {
                EmptyState(icon: "film", title: tab == 2 ? "Общий список пуст" : "Здесь пока пусто",
                           text: tab == 2 ? "Добавьте то, что хотите посмотреть вдвоём, и отмечайте просмотренное."
                                          : "Записывайте, что хочется посмотреть и что уже видели.",
                           action: "Добавить", onTap: { editing = MovieItem(title: "", owner: owner(for: tab)) })
            }
            LazyVStack(spacing: 12) {
                ForEach([1, 0, 2], id: \.self) { state in
                    let list = sections[state]
                    if !list.isEmpty {
                        Section {
                            ForEach(list) { m in row(m) }
                        } header: {
                            SectionTitle("\(movieStates[state]) · \(list.count)",
                                         color: [store.meColor, Color.orange, Color.green][state])
                        }
                    }
                }
            }
        }
        .navigationTitle("Фильмы")
        .pairToolbar(scope: false, add: { editing = MovieItem(title: "", owner: owner(for: tab)) })
        .sheet(item: $editing) { m in MovieSheet(item: m) }
        .animation(Motion.spring, value: sections.map(\.count))
    }

    private func stats(_ sections: [[MovieItem]]) -> some View {
        let seen = sections[2].count
        let now = sections[1].count
        let want = sections[0].count
        let layout = type.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 8))
            : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            stat("\(seen)", "посмотрено")
            stat("\(now)", "смотрим")
            stat("\(want)", "в планах")
        }
    }

    private func stat(_ n: String, _ t: String) -> some View {
        VStack(spacing: 2) {
            Text(n).font(.title2.weight(.semibold)).monospacedDigit().contentTransition(.numericText())
            Text(t).font(.caption).foregroundStyle(Pal.muted).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 12).card()
    }

    private func row(_ m: MovieItem) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Button { editing = m } label: {
                HStack(alignment: .top, spacing: 12) {
                    Text(movieEmoji[m.kind]).font(.system(size: 28))
                        .frame(width: 44, height: 44)
                        .background(Pal.field, in: RoundedRectangle(cornerRadius: Theme.r(12), style: .continuous))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(m.title).font(.body.weight(.semibold))
                            .foregroundStyle(Pal.ink).multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Text([movieKinds[m.kind], m.year].filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.caption).foregroundStyle(Pal.muted).multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        if m.rating > 0 {
                            Text(String(repeating: "★", count: m.rating)).font(.caption).foregroundStyle(Pal.warning)
                                .accessibilityLabel("Оценка \(m.rating) из 5")
                        }
                        if !m.progress.isEmpty && m.state == 1 {
                            Text(m.progress).font(.caption).foregroundStyle(Pal.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if !m.note.isEmpty {
                            Text(m.note).font(.caption).foregroundStyle(Pal.muted)
                                .lineLimit(type >= .xLarge ? nil : 2)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            Menu {
                ForEach(0..<3, id: \.self) { s in
                    Button(movieStates[s], systemImage: m.state == s ? "checkmark" : "circle") { setState(m, s) }
                }
                Button("Удалить", systemImage: "trash", role: .destructive) {
                    store.data.movies.removeAll { $0.id == m.id }
                }
            } label: {
                Image(systemName: "ellipsis").frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("Действия: \(m.title)")
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading).card()
    }

    private func setState(_ m: MovieItem, _ s: Int) {
        guard let i = store.data.movies.firstIndex(where: { $0.id == m.id }) else { return }
        guard store.data.movies[i].state != s else { return }
        var changed = store.data.movies[i]
        changed.state = s
        changed.date = Date()
        store.data.movies[i] = changed
        store.tap()
        if s == 2 { store.success() }
    }
}

struct MovieSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State var item: MovieItem
    /// 0 — я, 1 — партнёр, 2 — вместе
    @State private var who: Int

    init(item: MovieItem) {
        _item = State(initialValue: item)
        _who = State(initialValue: item.owner == .me ? 0 : (item.owner == .partner ? 1 : 2))
    }

    private var exists: Bool { store.data.movies.contains { $0.id == item.id } }

    var body: some View {
        FormSheet(title: exists ? "Фильм" : "Новый фильм", canSave: !item.title.trimmingCharacters(in: .whitespaces).isEmpty, onSave: save) {
            Section {
                TextField("Название", text: $item.title)
                TextField("Год (по желанию)", text: $item.year).keyboardType(.numberPad)
                Picker("Тип", selection: $item.kind) {
                    ForEach(0..<4, id: \.self) { Text(movieKinds[$0]).tag($0) }
                }
            }
            Section("Чей список") {
                Picker("Список", selection: $who) {
                    Text(store.name(.me)).tag(0)
                    Text(store.name(.partner)).tag(1)
                    Text("Вместе").tag(2)
                }
                .modifier(AppearanceChoiceStyle(longLabels: store.name(.me).count > 9 || store.name(.partner).count > 9))
            }
            Section("Статус") {
                Picker("Просмотр", selection: $item.state) {
                    ForEach(0..<3, id: \.self) { Text(movieStates[$0]).tag($0) }
                }
                .pickerStyle(.menu)
                if item.state == 1 && item.kind != 0 {
                    TextField("Где остановились (сезон, серия)", text: $item.progress)
                }
                if item.state == 2 {
                    Picker("Оценка", selection: $item.rating) {
                        Text("Без оценки").tag(0)
                        ForEach(1...5, id: \.self) { n in
                            Text("\(n) из 5").tag(n)
                        }
                    }
                }
            }
            Section { TextField("Заметка (где смотреть, впечатления)", text: $item.note, axis: .vertical).lineLimit(1...5) }
            if exists {
                Section {
                    Button("Удалить", role: .destructive) {
                        let id = item.id
                        store.data.movies.removeAll { $0.id == id }
                        dismiss()
                    }
                }
            }
        }
    }

    private func save() {
        var m = item
        m.owner = who == 0 ? .me : (who == 1 ? .partner : nil)
        m.title = m.title.trimmingCharacters(in: .whitespaces)
        m.date = Date()
        if let i = store.data.movies.firstIndex(where: { $0.id == m.id }) { store.data.movies[i] = m }
        else { store.data.movies.insert(m, at: 0) }
        if m.state == 2 { store.success() }
    }
}
