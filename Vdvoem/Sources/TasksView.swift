import SwiftUI

struct TasksView: View {
    @EnvironmentObject var store: Store
    @State private var adding = false
    @State private var showCompleted = false

    var body: some View {
        let all = store.data.tasks
        let open = all.filter { !$0.done && store.visible($0.owner) }
        let free = open.filter { $0.owner == nil }
        let mine = open.filter { $0.owner == .me }
        let theirs = open.filter { $0.owner == .partner }
        let done = all.filter { t in
            guard t.done else { return false }
            if store.scope == .we { return true }
            return store.visible(t.owner)
        }

        Screen {
            if all.isEmpty {
                EmptyState(icon: "checklist", title: "Список дел на двоих",
                           text: "Пишите, что нужно сделать. Любой берёт задачу себе — или ставит её партнёру.",
                           action: "Добавить задачу", onTap: { adding = true },
                           hint: "никто никому не начальник — задачу можно вернуть")
            } else {
                if store.scope == .we { group("Свободные", free, nil) }
                if store.scope != .partner { group(store.name(.me), mine, .me) }
                if store.scope != .me { group(store.name(.partner), theirs, .partner) }
                if open.isEmpty {
                    VStack(alignment: .leading, spacing: 5) {
                        Label("Нет активных задач", systemImage: "checkmark.circle")
                            .font(.headline).foregroundStyle(.primary)
                        Text(done.isEmpty ? "В этой вкладке пока ничего нет." : "Завершённые задачи остаются в истории ниже.")
                            .font(.subheadline).foregroundStyle(Pal.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(16).card()
                }
                if !done.isEmpty {
                    VStack(spacing: 0) {
                        Button {
                            withAnimation(Motion.spring) { showCompleted.toggle() }
                        } label: {
                            HStack(spacing: 10) {
                                Text("Готово · \(done.count)")
                                    .font(.headline)
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 4)
                                Image(systemName: showCompleted ? "chevron.down" : "chevron.right")
                                    .font(.body.weight(.semibold))
                                    .accessibilityHidden(true)
                            }
                            .foregroundStyle(Pal.ink)
                            .padding(.vertical, 10)
                            .padding(.horizontal, 4)
                            .frame(minHeight: 50)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(PressStyle())
                        .accessibilityLabel("Готово · \(done.count)")
                        .accessibilityIdentifier("tasks.completed")
                        .accessibilityValue(showCompleted ? "Развёрнуто" : "Свёрнуто")
                        if showCompleted {
                            VStack(spacing: 8) {
                                ForEach(done) { task in
                                    TaskRow(t: store.bind(\.tasks, task), showOwner: true)
                                }
                            }
                            .padding(.vertical, 8)
                        }
                    }
                    .padding(.horizontal, 12)
                    .card()
                    .background(Pal.card, in: RoundedRectangle(cornerRadius: store.radius, style: .continuous))
                }
            }
        }
        // Задача, которую отметили или передали, плавно переезжает в другую группу, а не перескакивает
        .animation(Motion.spring, value: store.data.tasks)
        .navigationTitle("Задачи")
        .pairToolbar(add: { adding = true })
        .sheet(isPresented: $adding) { AddTaskSheet() }
    }

    @ViewBuilder
    private func group(_ title: String, _ items: [TaskItem], _ who: Who?) -> some View {
        if !items.isEmpty {
            HStack(spacing: 8) {
                Circle().fill(who == nil ? Pal.muted : (who == .me ? Pal.meText : Pal.partnerText))
                    .frame(width: 9, height: 9)
                    .accessibilityHidden(true)
                Text(title).font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                Text(String(items.count))
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Pal.field, in: Capsule())
            }
            .foregroundStyle(Pal.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 6).padding(.horizontal, 4)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(title) · \(items.count)")
            .accessibilityAddTraits(.isHeader)
            ForEach(items) { t in
                TaskRow(t: store.bind(\.tasks, t), showOwner: false)
            }
        }
    }
}

struct TaskRow: View {
    @EnvironmentObject var store: Store
    @Binding var t: TaskItem
    /// В группах по человеку имя уже в заголовке; показываем его только там, где группа смешанная.
    var showOwner = true
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        Group {
            if type >= .xxLarge {
                VStack(alignment: .leading, spacing: 6) {
                    details
                    HStack { completion; Spacer(); actions }
                }
            } else {
                HStack(spacing: 12) {
                    completion
                    details
                    Spacer(minLength: 0)
                    actions
                }
            }
        }
        .padding(10)
        .card()
    }

    private var completion: some View {
        Button {
            withAnimation(Motion.spring) { t.done.toggle() }
            if t.done {
                Notifier.cancel(t.id.uuidString)
                store.success()
            } else {
                if store.p.notifications, let due = t.due {
                    Notifier.schedule(id: t.id.uuidString, title: "Задача", body: t.title, at: due)
                }
                store.tap()
            }
        } label: {
            DrawnCheck(done: t.done, color: t.owner == .partner ? Pal.partnerText : Pal.meText, size: 26)
                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(t.done ? "Вернуть задачу в активные" : "Завершить задачу")
        .accessibilityHint(t.title)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(t.title).font(.body.weight(.medium))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) { metadata }
                    .fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading, spacing: 4) { metadata }
            }
            if !t.note.isEmpty {
                Text(t.note).font(.caption).foregroundStyle(Pal.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var actions: some View {
        Menu {
            if t.owner != .me { Button("Взять себе", systemImage: "hand.raised") { t.owner = .me } }
            if t.owner != .partner { Button("Поставить: \(store.name(.partner))", systemImage: "arrowshape.turn.up.right") { t.owner = .partner } }
            if t.owner != nil { Button("Вернуть в свободные", systemImage: "arrow.uturn.backward") { t.owner = nil } }
            Button("Удалить", systemImage: "trash", role: .destructive) {
                let id = t.id
                store.data.tasks.removeAll { $0.id == id }
                Notifier.cancel(id.uuidString)
            }
        } label: {
            Image(systemName: "ellipsis")
                .foregroundStyle(Pal.ink2)
                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }
        .accessibilityLabel("Действия с задачей")
        .accessibilityHint(t.title)
    }

    @ViewBuilder private var metadata: some View {
        if showOwner {
            if let owner = t.owner { Chip(text: store.name(owner), color: store.color(owner)) }
            else { Chip(text: "Свободная") }
        }
        if let date = t.due {
            let overdue = date < Date() && !t.done
            let due = date.formatted(Date.FormatStyle().locale(ruLocale).day().month(.abbreviated))
            Label(overdue ? "Просрочено · \(due)" : due, systemImage: "calendar")
                .font(.caption).foregroundStyle(overdue ? Pal.overdue : Pal.ink2)
                .fixedSize(horizontal: false, vertical: true)
        }
        if !t.done && t.priority > 0 {
            Text(t.priority == 1 ? "Важная" : "Срочная").font(.caption.weight(.medium))
                .foregroundStyle(Pal.warning).fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct AddTaskSheet: View {
    @EnvironmentObject var store: Store
    @State private var title = ""
    @State private var note = ""
    @State private var owner: Who? = nil
    @State private var hasDue = false
    @State private var due = Date()
    @State private var priority = 0

    var body: some View {
        FormSheet(title: "Новая задача", canSave: !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, onSave: save) {
            Section {
                TextField("Что нужно сделать?", text: $title)
                TextField("Заметка", text: $note, axis: .vertical)
            }
            Section("Кому") {
                Picker("Исполнитель", selection: $owner) {
                    Text("Свободная").tag(Who?.none)
                    Text(store.name(.me)).tag(Who?.some(.me))
                    Text(store.name(.partner)).tag(Who?.some(.partner))
                }
                .modifier(AppearanceChoiceStyle(longLabels: max(store.name(.me).count, store.name(.partner).count) >= 9))
            }
            Section {
                Toggle("Срок", isOn: $hasDue)
                if hasDue { DatePicker("Когда", selection: $due) }
                Picker("Важность", selection: $priority) {
                    Text("Обычная").tag(0); Text("Важная").tag(1); Text("Срочная").tag(2)
                }
                .modifier(AppearanceChoiceStyle())
            }
        }
    }

    private func save() {
        let t = TaskItem(title: title.trimmingCharacters(in: .whitespacesAndNewlines), note: note, owner: owner,
                         due: hasDue ? due : nil, priority: priority)
        store.data.tasks.insert(t, at: 0)
        if hasDue, store.p.notifications {
            Notifier.schedule(id: t.id.uuidString, title: "Задача", body: t.title, at: due)
        }
        store.success()
    }
}
