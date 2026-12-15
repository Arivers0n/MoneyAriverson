import SwiftUI
import QuickLook
import AVFoundation
import UniformTypeIdentifiers

// MARK: - Чат

/// При открытии чата видна последняя реплика. При смене кегля не уводим
/// читаемую строку за верхнюю кромку; во время набора учитываем клавиатуру.
private struct ChatHistoryAnchor: ViewModifier {
    let composing: Bool

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.defaultScrollAnchor(.bottom)
                .defaultScrollAnchor(composing ? .bottom : .top, for: .sizeChanges)
        } else {
            content.defaultScrollAnchor(.bottom)
        }
    }
}

/// Одна пара цветов на кадр: надпись и её подложка не должны брать
/// разные режимы у системной панели, стекла и обоев во время смены темы.
private struct ChatCaptionPalette {
    let ink: Color
    let surface: Color

    init(theme: ThemeDef, scheme: ColorScheme) {
        let dark = scheme == .dark
        ink = dark ? .white : .black
        surface = Color(hex: dark ? theme.cardD : theme.cardL)
    }
}

struct ChatView: View {
    @Environment(\.colorScheme) private var scheme
    @EnvironmentObject var store: Store
    @State private var text = ""
    @EnvironmentObject var sync: SyncEngine
    @State private var sender: Who = .me
    @StateObject private var voice = VoiceRecorder()
    @Environment(\.scenePhase) private var phase
    @Environment(\.screenActive) private var active
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var visible = false
    @FocusState private var composing: Bool

    private func bubbleRadius() -> CGFloat {
        switch store.p.bubbleStyle {
        case 1: return 12
        case 2: return 5
        default: return 20
        }
    }

    var body: some View {
        let messages = store.data.messages
        let caption = ChatCaptionPalette(theme: Theme.current, scheme: scheme)
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 4) {
                    if messages.isEmpty {
                        EmptyState(icon: "bubble.left.and.bubble.right", title: "Ваш чат",
                                   text: "Короткие сообщения друг другу. Для общения между устройствами нужна синхронизация.")
                    }
                    ForEach(Array(messages.enumerated()), id: \.element.id) { index, message in
                        messageRow(message, index: index, history: messages, caption: caption)
                            .id(message.id)
                    }
                }
                .padding(16)
                .frame(maxWidth: 820)
                .frame(maxWidth: .infinity)
            }
            .onChange(of: messages.last?.id) { _, id in
                guard let id, active, visible else { return }
                withAnimation(reduced ? nil : Motion.enter) { proxy.scrollTo(id, anchor: .bottom) }
            }
            .modifier(ChatHistoryAnchor(composing: composing))
            .scrollIndicators(.hidden)
            .modifier(SoftTopEdge())
        }
        .floatingFooter { composer.frame(maxWidth: 820).frame(maxWidth: .infinity) }
        .background { WallpaperView(id: store.p.wallpaper).ignoresSafeArea() }
        .hidesDock()
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // Защищаем только заголовок, без полосы во всю ширину поверх обоев.
            // На особо крупном кегле системный заголовок ModuleView сам
            // выбирает доступную высоту и поддерживает увеличенный просмотр.
            if !size.isAccessibilitySize {
                ToolbarItem(placement: .principal) {
                    Text(Module.chat.title)
                        .font(.headline)
                        .foregroundStyle(caption.ink)
                        .padding(.horizontal, 12).padding(.vertical, 4)
                        .background(caption.surface, in: Capsule())
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityShowsLargeContentViewer { Text(Module.chat.title) }
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .onAppear { visible = true }
        .onDisappear { visible = false; voice.suspend() }
        .onChange(of: phase) { _, next in if next == .background { voice.suspend() } }
        .onChange(of: active) { _, front in if !front { voice.suspend() } }
        .onChange(of: sync.pair?.id) { _, _ in
            voice.cancel()
            text = ""
            sender = .me
        }
    }

    private func messageRow(_ m: ChatMessage, index: Int, history: [ChatMessage],
                            caption: ChatCaptionPalette) -> some View {
        let prev: ChatMessage? = index > 0 ? history[index - 1] : nil
        let next: ChatMessage? = index + 1 < history.count ? history[index + 1] : nil
        let start = prev?.from != m.from || (prev.map { m.date.timeIntervalSince($0.date) > 300 } ?? true)
        let showTime = next?.from != m.from || (next.map { $0.date.timeIntervalSince(m.date) > 300 } ?? true)
        let inset: CGFloat = size.isAccessibilitySize ? 8 : 32
        return VStack(spacing: 4) {
            if prev.map({ !Calendar.current.isDate($0.date, inSameDayAs: m.date) }) ?? true {
                Text(m.date, format: .dateTime.day().month(.wide).year())
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(caption.ink)
                    .multilineTextAlignment(.center).lineLimit(nil)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(caption.surface, in: RoundedRectangle(cornerRadius: Theme.r(16), style: .continuous))
                    .padding(.vertical, 6)
                    .accessibilityAddTraits(.isHeader)
            }
            HStack(spacing: 0) {
                if m.from == .me { Spacer(minLength: inset) }
                VStack(alignment: m.from == .me ? .trailing : .leading, spacing: 4) {
                    if m.kind == "voice" { VoiceBubble(m: m) }
                    else { textBubble(m) }
                    if showTime {
                        Text(m.date.formatted(Date.FormatStyle().locale(ruLocale).hour().minute()))
                            .font(.subheadline.weight(.semibold)).monospacedDigit()
                            .foregroundStyle(caption.ink)
                            .lineLimit(nil).fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(caption.surface, in: RoundedRectangle(cornerRadius: Theme.r(12), style: .continuous))
                            .padding(.bottom, 2)
                    }
                }
                if m.from == .partner { Spacer(minLength: inset) }
            }
        }
        .padding(.top, start ? 6 : 0)
    }

    private func textBubble(_ m: ChatMessage) -> some View {
        let mine = m.from == .me
        let color = mine ? store.meColor : Pal.card
        return Text(m.text)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(color, in: RoundedRectangle(cornerRadius: bubbleRadius(), style: .continuous))
            .foregroundStyle(mine ? store.meColor.onAccent : Pal.ink)
            .overlay(alignment: mine ? .bottomLeading : .bottomTrailing) {
                if m.liked == true {
                    Image(systemName: "heart.fill").font(.system(size: 13)).foregroundStyle(Color(hex: "D52554"))
                        .padding(5).background(Pal.card, in: Circle())
                        .offset(x: mine ? -6 : 6, y: 9)
                        .accessibilityHidden(true)
                }
            }
            .padding(.bottom, m.liked == true ? 8 : 0)
            .doubleTapHeart { react(to: m) }
            .accessibilityLabel(store.name(m.from) + ": " + m.text)
            .accessibilityValue(m.liked == true ? "Нравится" : "")
            .accessibilityAction(named: Text(m.liked == true ? "Убрать сердечко" : "Поставить сердечко")) { react(to: m) }
    }

    private func react(to message: ChatMessage) {
        guard let index = store.data.messages.firstIndex(where: { $0.id == message.id }) else { return }
        let liked = store.data.messages[index].liked == true
        withAnimation(reduced ? nil : Motion.bouncy) { store.data.messages[index].liked = liked ? nil : true }
    }

    private var composer: some View {
        VStack(spacing: 4) {
            if sync.status != .live {
                let local = size.isAccessibilitySize ? "Локально, без отправки" : "Локальный чат · сообщения не отправляются"
                Text(sync.status == .notPaired ? local : sync.statusText)
                    .font(.footnote.weight(.medium)).foregroundStyle(Pal.ink)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 12).padding(.vertical, 4)
                    .background(Pal.card, in: RoundedRectangle(cornerRadius: 14))
            }
            if voice.hasDraft || voice.sending || voice.issue != nil {
                VoiceDraftControls(voice: voice).padding(6)
                    .background(Pal.card, in: RoundedRectangle(cornerRadius: 18))
            }
            if voice.recording { recorder }
            else if voice.requesting {
                Button("Отменить запись") { voice.cancel() }.frame(minHeight: 44)
            } else if !voice.hasDraft && !voice.sending {
                input
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .animation(reduced ? nil : Motion.enter, value: voice.recording)
    }

    private var recorder: some View {
        HStack(spacing: 10) {
            Button { voice.cancel(); store.tap() } label: {
                Image(systemName: "trash").font(.headline).foregroundStyle(.red)
                    .frame(width: 44, height: 44).glass(Circle(), tint: nil)
            }
            .accessibilityLabel("Отменить запись")
            RecordingWave(voice: voice, color: store.meColor)
                .padding(.horizontal, 14).frame(minHeight: 44)
                .glass(Capsule(), tint: store.glassTint)
            Button { Task { await voice.submit(using: store) } } label: {
                roundIcon("arrow.up")
            }
            .accessibilityLabel("Отправить голосовое сообщение")
        }
        .buttonStyle(PressStyle())
    }

    private var input: some View {
        let empty = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return HStack(alignment: .bottom, spacing: 8) {
            if sync.status == .notPaired {
                Menu {
                    Button(store.name(.me)) { sender = .me }
                    Button(store.name(.partner)) { sender = .partner }
                } label: {
                    Circle().fill(store.color(sender)).frame(width: 28, height: 28)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Автор: \(store.name(sender))")
            }
            TextField("Сообщение", text: $text,
                      prompt: Text(size >= .xLarge ? "Текст" : "Сообщение").foregroundColor(Pal.ink2),
                      axis: .vertical)
                .focused($composing)
                .foregroundStyle(Pal.ink)
                .accessibilityLabel("Сообщение")
                .lineLimit(1...(size.isAccessibilitySize ? 2 : 4))
                .padding(.horizontal, size.isAccessibilitySize ? 10 : 16).padding(.vertical, 11)
                .frame(minHeight: 44)
                .glass(RoundedRectangle(cornerRadius: 22, style: .continuous), tint: store.glassTint)
            if empty && sync.isPaired && sync.status != .waitingPartner && Demo.screen == nil {
                Button {
                    Task {
                        guard visible, active, phase == .active else { return }
                        await voice.start(for: sync)
                    }
                } label: { roundIcon("mic.fill") }
                .accessibilityLabel("Записать голосовое сообщение")
            } else {
                Button(action: send) { roundIcon("arrow.up", inactive: empty) }
                    .disabled(empty)
                    .accessibilityLabel("Отправить сообщение")
            }
        }
        .buttonStyle(PressStyle())
    }

    private func roundIcon(_ symbol: String, inactive: Bool = false) -> some View {
        Image(systemName: symbol).font(.system(size: 17, weight: .semibold))
            .foregroundStyle(inactive ? Pal.muted : store.meColor.onAccent)
            .frame(width: 44, height: 44)
            .background(inactive ? Pal.field : store.meColor, in: Circle())
    }

    private func send() {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        store.data.messages.append(ChatMessage(text: t, from: sync.status == .notPaired ? sender : .me))
        text = ""
        store.tap()
        store.sfx(.send)
    }
}

// MARK: - Планы

struct PlansView: View {
    @EnvironmentObject var store: Store
    @State private var adding = false

    var body: some View {
        Screen {
            if store.data.plans.isEmpty {
                EmptyState(icon: "flag", title: "Общие планы", text: "Поездка, ремонт, большая покупка — разбейте на шаги и двигайтесь вместе.",
                           action: "Новый план", onTap: { adding = true })
            }
            ForEach(store.data.plans) { p in
                NavigationLink { PlanDetail(plan: store.bind(\.plans, p)) } label: {
                    let done = p.steps.filter { $0.done }.count
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text(p.emoji).font(.title)
                            VStack(alignment: .leading) {
                                Text(p.title).font(.body.weight(.semibold))
                                if let d = p.target {
                                    Text(d.formatted(Date.FormatStyle().locale(ruLocale).day().month(.wide).year())).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Text("\(done)/\(p.steps.count)").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                        }
                        ProgressView(value: p.steps.isEmpty ? 0 : Double(done) / Double(p.steps.count)).tint(store.meColor)
                    }
                    .padding(14).card()
                }
                .buttonStyle(PressStyle())
            }
        }
        .navigationTitle("Планы")
        .pairToolbar(scope: false, add: { adding = true })
        .sheet(isPresented: $adding) { AddPlanSheet() }
    }
}

struct AddPlanSheet: View {
    @EnvironmentObject var store: Store
    @State private var title = ""
    @State private var emoji = "✈️"
    @State private var hasDate = false
    @State private var date = Date()

    var body: some View {
        FormSheet(title: "Новый план", canSave: !title.trimmingCharacters(in: .whitespaces).isEmpty, onSave: {
            store.data.plans.append(Plan(title: title, emoji: emoji, target: hasDate ? date : nil))
        }) {
            Section {
                TextField("Название", text: $title)
                TextField("Эмодзи", text: $emoji)
                Toggle("Целевая дата", isOn: $hasDate)
                if hasDate { DatePicker("Дата", selection: $date, displayedComponents: .date) }
            }
        }
    }
}

struct PlanDetail: View {
    @EnvironmentObject var store: Store
    @Binding var plan: Plan
    @State private var text = ""

    var body: some View {
        Screen {
            HStack {
                TextField("Новый шаг", text: $text).onSubmit(add)
                Button(action: add) { Image(systemName: "plus.circle.fill").font(.title2) }
            }
            .padding(14).card()
            ForEach($plan.steps) { $s in
                HStack(spacing: 12) {
                    Button { s.done.toggle(); store.tap() } label: {
                        Image(systemName: s.done ? "checkmark.circle.fill" : "circle").font(.title3)
                            .foregroundStyle(s.done ? store.meColor : Color.secondary)
                    }.buttonStyle(PressStyle())
                    Text(s.title).strikethrough(s.done)
                    Spacer()
                }
                .padding(14).card()
            }
        }
        .navigationTitle("\(plan.emoji) \(plan.title)")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(role: .destructive) {
                    let id = plan.id
                    store.data.plans.removeAll { $0.id == id }
                } label: { Image(systemName: "trash") }
            }
        }
    }

    private func add() {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        plan.steps.append(ListEntry(title: t))
        text = ""
    }
}

// MARK: - Заметки

struct NotesView: View {
    @EnvironmentObject var store: Store
    @State private var editing: Note?

    var body: some View {
        let sorted = store.data.notes.sorted { ($0.pinned ? 1 : 0, $0.date) > ($1.pinned ? 1 : 0, $1.date) }
        Screen {
            if sorted.isEmpty {
                EmptyState(icon: "note.text", title: "Общие заметки", text: "Списки, размеры и идеи в одном месте.",
                           action: "Новая заметка", onTap: { editing = Note(title: "") })
            }
            ForEach(sorted) { n in
                Button { editing = n } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(n.title.isEmpty ? "Без названия" : n.title).font(.body.weight(.semibold))
                            Spacer()
                            if n.pinned { Image(systemName: "pin.fill").font(.caption).foregroundStyle(store.partnerColor) }
                        }
                        if !n.body.isEmpty { Text(n.body).font(.subheadline).foregroundStyle(.secondary).lineLimit(3) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(14).card()
                }
                .buttonStyle(PressStyle())
            }
        }
        .navigationTitle("Заметки")
        .pairToolbar(scope: false, add: { editing = Note(title: "") })
        .sheet(item: $editing) { n in NoteEditor(note: n) }
    }
}

struct NoteEditor: View {
    @EnvironmentObject var store: Store
    @State var note: Note

    var body: some View {
        FormSheet(title: "Заметка", onSave: {
            var n = note
            n.date = Date()
            if let i = store.data.notes.firstIndex(where: { $0.id == n.id }) { store.data.notes[i] = n }
            else if !(n.title.isEmpty && n.body.isEmpty) { store.data.notes.append(n) }
        }) {
            Section {
                TextField("Название", text: $note.title)
                TextField("Текст", text: $note.body, axis: .vertical).lineLimit(5...20)
                Toggle("Закрепить", isOn: $note.pinned)
            }
            if store.data.notes.contains(where: { $0.id == note.id }) {
                Section {
                    Button("Удалить", role: .destructive) {
                        let id = note.id
                        store.data.notes.removeAll { $0.id == id }
                    }
                }
            }
        }
    }
}

// MARK: - Файлы

struct FilesView: View {
    @EnvironmentObject var store: Store
    @Environment(\.scenePhase) private var phase
    @State private var importing = false
    @State private var preview: URL?
    @State private var pendingDelete: FileItem?
    @State private var problem: String?
    @State private var showError = false

    private var dir: URL {
        let d = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Files")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    var body: some View {
        Screen {
            if store.data.files.isEmpty {
                EmptyState(icon: "folder", title: "Файлы на устройстве",
                           text: "Билеты, документы и фото. Для входа нужен Face ID, Touch ID или код устройства.",
                           action: "Добавить файл", onTap: { importing = true })
            }
            ForEach(store.data.files) { f in
                HStack(spacing: 8) {
                    Button {
                        guard let url = storedFile(f) else {
                            showProblem("Файл больше не доступен на этом устройстве."); return
                        }
                        preview = url
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "doc").font(.title2).foregroundStyle(Pal.meText)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(f.name).font(.body.weight(.medium)).foregroundStyle(Pal.ink)
                                Text(f.date.formatted(Date.FormatStyle().locale(ruLocale).day().month().year()))
                                    .font(.caption).foregroundStyle(Pal.muted)
                            }
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle())
                    Menu {
                        if let url = storedFile(f) {
                            ShareLink(item: url) { Label("Поделиться", systemImage: "square.and.arrow.up") }
                        }
                        Button("Удалить", systemImage: "trash", role: .destructive) { pendingDelete = f }
                    } label: {
                        Image(systemName: "ellipsis").foregroundStyle(Pal.meText)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Действия с файлом")
                }
                .padding(12).card()
            }
        }
        .pairToolbar(scope: false, add: { importing = true })
        .fileImporter(isPresented: $importing, allowedContentTypes: [.data], allowsMultipleSelection: true) { res in
            guard case .success(let urls) = res else { return }
            var added: [FileItem] = []
            for u in urls {
                let scoped = u.startAccessingSecurityScopedResource()
                defer { if scoped { u.stopAccessingSecurityScopedResource() } }
                guard regularFile(u) else { continue }
                let stored = UUID().uuidString + "-" + u.lastPathComponent
                if (try? FileManager.default.copyItem(at: u, to: dir.appendingPathComponent(stored))) != nil {
                    added.append(FileItem(name: u.lastPathComponent, stored: stored))
                }
            }
            if !added.isEmpty { store.data.files.append(contentsOf: added) }
            if added.count != urls.count { showProblem("Не все файлы удалось скопировать. Проверьте, доступны ли они на устройстве.") }
        }
        .quickLookPreview($preview)
        .onChange(of: phase) { _, value in
            if value != .active { preview = nil }
        }
        .confirmationDialog("Удалить файл с этого устройства?", isPresented: Binding(
            get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }
        ), titleVisibility: .visible, presenting: pendingDelete) { f in
            Button("Удалить", role: .destructive) { remove(f) }
            Button("Отмена", role: .cancel) {}
        }
        .alert("Файлы", isPresented: $showError) {
            Button("OK") {}
        } message: { Text(problem ?? "") }
    }

    private func localPath(_ name: String) -> URL? {
        VDSavedFilePath.url(for: name, in: dir)
    }

    private func storedFile(_ file: FileItem) -> URL? {
        guard let u = localPath(file.stored), regularFile(u) else { return nil }
        return u
    }

    private func regularFile(_ url: URL) -> Bool {
        guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]) else { return false }
        return values.isRegularFile == true && values.isSymbolicLink != true
    }

    private func remove(_ f: FileItem) {
        guard store.data.files.contains(f), let u = storedFile(f) else {
            showProblem("Файл не найден. Запись оставлена без изменений."); return
        }
        do {
            try FileManager.default.removeItem(at: u)
            store.data.files.removeAll { $0.id == f.id }
        } catch { showProblem("Не удалось удалить файл. Запись сохранена.") }
    }

    private func showProblem(_ text: String) {
        problem = text
        showError = true
    }
}

enum VDSavedFilePath {
    static func url(for name: String, in directory: URL) -> URL? {
        guard !name.isEmpty, name != ".", name != "..", !name.contains("/"), !name.contains("\\"), !name.utf8.contains(0) else { return nil }
        let parent = directory.standardizedFileURL
        let child = parent.appendingPathComponent(name, isDirectory: false).standardizedFileURL
        return child.deletingLastPathComponent().path == parent.path ? child : nil
    }
}


