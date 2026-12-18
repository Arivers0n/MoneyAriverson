import SwiftUI
import UIKit
import LocalAuthentication
import BackgroundTasks
import Combine

@main
struct VdvoemApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var store = Store()
    @StateObject private var links = VDLinkQueue()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            Group {
                if Demo.screen != nil {
                    DemoRoot()
                } else if store.recoveryRequired {
                    StorageRecovery()
                } else if store.data.profile.onboarded {
                    if store.data.profile.lockApp {
                        LockGate(title: "Вдвоём") { RootView() }
                    } else {
                        RootView()
                    }
                } else {
                    OnboardingView()
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                if Demo.screen == nil, !store.recoveryRequired, store.persistenceIssue != nil {
                    StorageWarning()
                }
            }
            .environmentObject(links)
            .onOpenURL { url in
                guard Demo.screen == nil else { return }
                links.open(url)
            }
            .environmentObject(store)
            .environmentObject(store.sync)
            .onChange(of: phase) { _, new in
                guard Demo.screen == nil, !store.recoveryRequired else { return }
                if new == .active { store.sync.resume(); store.updateBattery() }
                if new == .background { store.flushSave(); Push.scheduleRefresh() }
            }
            .environment(\.locale, Locale(identifier: "ru_RU"))
            .fontDesign(store.p.design.design)
            .preferredColorScheme(store.scheme)
            .tint(Pal.meText)
            .animation(Store.spring, value: store.p.design)
            .onAppear { NavFont.apply(store.p.design) }
            .onReceive(NotificationCenter.default.publisher(for: UIContentSizeCategory.didChangeNotification)) { _ in
                NavFont.apply(store.p.design)
            }
            .onReceive(NotificationCenter.default.publisher(for: UIAccessibility.reduceTransparencyStatusDidChangeNotification)) { _ in
                NavFont.apply(store.p.design)
            }
            .onChange(of: store.p.design) { _, d in NavFont.apply(d) }
            .onChange(of: store.p.themeID) { _, _ in NavFont.apply(store.p.design) }
            // Короткое содержимое не «пружинит» вверх-вниз: шапка и экран стоят на месте.
            .scrollBounceBehavior(.basedOnSize)
        }
        // Запасной вариант без пушей: iOS изредка будит приложение, оно проверяет новое.
        .backgroundTask(.appRefresh(Push.refreshID)) {
            guard Demo.screen == nil else { return }
            let ready = await MainActor.run { !store.recoveryRequired }
            guard ready else { return }
            await Push.fallbackCheck(store.sync)
        }
    }
}

/// Состояние принадлежит идентификатору вкладки, а не её месту в панели.
/// До первого выбора не создаём экран и его навигацию. Затем сохраняем
/// стек, позицию прокрутки и ввод даже при переходе с дока на боковую панель.
private struct VDTabStack: View {
    let tabID: String
    let active: Bool
    let backdropFrame: CGRect
    @State private var visited = false

    @ViewBuilder private var destination: some View {
        if tabID == "more" { MoreView() }
        else if let module = Module(rawValue: tabID) { ModuleView(module: module) }
    }

    var body: some View {
        if active || visited {
            NavigationStack {
                // У содержимого и у панели навигации разные системные контейнеры.
                destination
                    .allowsHitTesting(active)
                    .accessibilityHidden(!active)
            }
            .environment(\.screenActive, active)
            .environment(\.vdTodayBackdrop, tabID == Module.today.rawValue ? backdropFrame : nil)
            .opacity(active ? 1 : 0)
            .allowsHitTesting(active)
            .accessibilityHidden(!active)
            .onAppear { if !visited { visited = true } }
            .transition(.opacity)
        }
    }
}

// The navigation controller can consume a safe-area inset before it reaches
// the Today scroll view. Keep the actual dock edge available to that view.
private struct VDTodayDockTopKey: EnvironmentKey {
    static let defaultValue: CGFloat? = nil
}

extension EnvironmentValues {
    var vdTodayDockTop: CGFloat? {
        get { self[VDTodayDockTopKey.self] }
        set { self[VDTodayDockTopKey.self] = newValue }
    }
}

/// Prevent system scroll-edge material behind the floating capsule.
private struct VDFloatingDockEdges: ViewModifier {
    let dockVisible: Bool
    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.scrollEdgeEffectHidden(dockVisible, for: .bottom)
        } else {
            content
        }
    }
}

struct RootView: View {
    @EnvironmentObject var store: Store
    @StateObject private var dock = DockState()
    @StateObject private var dial = DialState()
    @State private var selected = ""
    @EnvironmentObject var sync: SyncEngine
    @State private var gate = false
    @AppStorage(TodayStyle.key) private var todayStyleRaw = TodayStyle.nearby.rawValue
    @EnvironmentObject private var links: VDLinkQueue
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var requested: Module?

    private var tabs: [AppTab] {
        store.bar.map { AppTab(id: $0.rawValue, title: $0.title, symbol: $0.icon, hex: $0.hex) }
            + [AppTab(id: "more", title: "Ещё", symbol: "square.grid.2x2", hex: "B7A6FF")]
    }
    private var current: String {
        // Сразу показываем «Сегодня» и не запускаем на один кадр соседнюю вкладку.
        let initial = Demo.screen == "more-root" ? "more" : Module.today.rawValue
        let target = selected.isEmpty ? initial : selected
        let available = tabs
        return available.contains { $0.id == target } ? target : (available.first?.id ?? "more")
    }

    @State private var typing = false
    @State private var dockTop: CGFloat?

    private var selection: Binding<String> {
        Binding(get: { current }, set: { selected = $0 })
    }

    private var backdrop: some View {
        ZStack {
            ThemeBackground(animated: !reduceMotion)
            if current == Module.today.rawValue && dock.todayOnTop && !dock.hidden {
                TodayStyleBackground(style: TodayStyle(rawValue: Demo.value("-layout") ?? todayStyleRaw) ?? .nearby)
            }
            if dock.hidden { WallpaperView(id: store.p.wallpaper) }
        }
        .ignoresSafeArea()
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: store.p.themeID)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // Одна и та же иерархия стеков и при изменении ширины окна: сохраняются ввод и позиция.
    private func pages(backdropFrame: CGRect) -> some View {
        let front = current
        return ZStack {
            ForEach(tabs) { t in
                let on = t.id == front
                VDTabStack(tabID: t.id, active: on, backdropFrame: backdropFrame)
                    .zIndex(on ? 1 : 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.16), value: front)
    }

    var body: some View {
        GeometryReader { proxy in
            let frame = proxy.frame(in: .global)
            let safe = proxy.safeAreaInsets
            let backdropFrame = CGRect(x: frame.minX - safe.leading, y: frame.minY - safe.top,
                                       width: frame.width + safe.leading + safe.trailing,
                                       height: frame.height + safe.top + safe.bottom)
            let rail = proxy.size.width >= 760 && !type.isAccessibilitySize
            let showDock = !rail && !typing && !dock.hidden
            HStack(spacing: 0) {
                if rail {
                    VDSidebar(tabs: tabs, selected: selection, expanded: proxy.size.width >= 940)
                }
                pages(backdropFrame: backdropFrame)
                    .modifier(VDFloatingDockEdges(dockVisible: showDock))
                    .environment(\.vdTodayDockTop, showDock ? dockTop : nil)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // Measure actual dock height without ending the page viewport or
            // painting any full-width surface behind the capsule.
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if showDock {
                    GlassDock(tabs: tabs, selected: selection)
                        .frame(maxWidth: 580)
                        .onGeometryChange(for: CGFloat.self) { proxy in
                            proxy.frame(in: .global).minY
                        } action: { top in
                            if top.isFinite { dockTop = top }
                        }
                        .padding(.vertical, 6)
                }
            }
            .background(backdrop)
            .onChange(of: rail) { _, visible in
                if visible && dock.editing { dock.edit(false, haptics: false) }
                dock.set(false, haptics: false)
            }
        }
        .overlay { SignalOverlay() }
        .overlay { DialOverlay() }
        .overlay { ToastHost() }
        .environmentObject(dock)
        .environmentObject(dial)
        // Запуск всегда с «Сегодня» (если раздел в панели), а не с того, что окажется первым.
        .onAppear {
            if selected.isEmpty { selected = current }
            guard Demo.screen == nil else { return }
            if needsConnect { gate = true }
            else { handleLink() }
        }
        .fullScreenCover(isPresented: $gate, onDismiss: handleLink) { ConnectGate() }
        .sheet(item: $requested, onDismiss: handleLink) { target in
            VDLinkedScreen(target: target)
        }
        .task(id: "\(sync.isPaired)|\(sync.accountEmail)") {
            guard Demo.screen == nil, !store.recoveryRequired, sync.isPaired else { return }
            await Push.enable()
            guard !Task.isCancelled, sync.isPaired else { return }
            await Push.upload(sync)
        }
        .onReceive(NotificationCenter.default.publisher(for: .vdPushToken)) { _ in
            guard Demo.screen == nil, !store.recoveryRequired, sync.isPaired else { return }
            Task { await Push.upload(sync) }
        }
        .onChange(of: links.pending) { _, _ in handleLink() }
        .onChange(of: current) { _, _ in
            dock.set(false, haptics: false)
            if !tabs.contains(where: { $0.id == selected }) { selected = current }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in typing = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in typing = false }
    }
    private var needsConnect: Bool {
        !sync.isSignedIn && !sync.isPaired && !UserDefaults.standard.bool(forKey: "vd.skipConnect")
    }

    private func handleLink() {
        guard Demo.screen == nil, !gate, requested == nil, let target = links.pending else { return }
        links.pending = nil
        guard store.active.contains(target) else {
            Toasts.shared.show("Раздел выключен в настройках", symbol: "eye.slash")
            return
        }
        if tabs.contains(where: { $0.id == target.rawValue }) {
            selected = target.rawValue
        } else {
            requested = target
        }
    }
}

struct ModuleView: View {
    let module: Module
    var body: some View {
        Group {
            switch module {
            case .tasks: TasksView()
            case .calendar: CalendarView()
            case .wishes: WishesView()
            case .lists: ListsView()
            case .chat: ChatView()
            case .plans: PlansView()
            case .files: LockGate(title: "Файлы") { FilesView() }
            case .cards: LockGate(title: "Карты") { CardsView() }
            case .question: QuestionView()
            case .compat: CompatView()
            case .games: GamesView()
            case .capsule: CapsuleView()
            case .vote: VoteView()
            case .radar: RadarView()
            case .notes: NotesView()
            case .days: DaysView()
            case .mood: JarView()
            case .today: TodayView()
            case .memories: MemoriesView()
            case .places: PlacesView()
            case .signal: SignalView()
            case .pet: PetView()
            case .dates: DatesView()
            case .movies: MoviesView()
            }
        }
        .navigationTitle(module.title)
        .toolbarBackground(.hidden, for: .navigationBar)
    }
}
