import SwiftUI
import UIKit
import LocalAuthentication
import BackgroundTasks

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
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @State private var requested: Module?

    private var tabs: [AppTab] {
        store.bar.map { AppTab(id: $0.rawValue, title: $0.title, symbol: $0.icon, hex: $0.hex) }
            + [AppTab(id: "more", title: "Ещё", symbol: "square.grid.2x2", hex: "B7A6FF")]
    }
    private var current: String { tabs.contains { $0.id == selected } ? selected : (tabs.first?.id ?? "more") }

    @State private var typing = false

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
    private var pages: some View {
        ZStack {
            ForEach(tabs) { t in
                let on = t.id == current
                NavigationStack {
                    if t.id == "more" { MoreView() }
                    else if let m = Module(rawValue: t.id) { ModuleView(module: m) }
                }
                .environment(\.screenActive, on)
                .environment(\.vdTodayBackdrop, t.id == Module.today.rawValue)
                .opacity(on ? 1 : 0)
                .allowsHitTesting(on)
                .accessibilityHidden(!on)
                .zIndex(on ? 1 : 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.16), value: current)
    }

    var body: some View {
        GeometryReader { proxy in
            let rail = proxy.size.width >= 760 && !type.isAccessibilitySize
            let showDock = !rail && !typing && !dock.hidden
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    if rail {
                        VDSidebar(tabs: tabs, selected: selection, expanded: proxy.size.width >= 940)
                    }
                    pages.modifier(VDNoBottomHaze())
                        .clipped()
                        .mask {
                            VStack(spacing: 0) {
                                Rectangle().fill(.black)
                                LinearGradient(colors: [.black, .black.opacity(0.85), .clear],
                                               startPoint: .top, endPoint: .bottom)
                                    .frame(height: showDock && !opaque && !type.isAccessibilitySize ? 22 : 0)
                            }
                        }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                if showDock {
                    // A separate dock row gives scrollable content a hard lower edge.
                    // A safe-area overlay lets the glass sample text on some iOS 26 screens.
                    GlassDock(tabs: tabs, selected: selection)
                        .frame(maxWidth: 580)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity)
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
            if selected.isEmpty { selected = tabs.first(where: { $0.id == Module.today.rawValue })?.id ?? tabs.first?.id ?? "more" }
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

/// На прокрутке в обычном режиме эффект применялся повторно поверх безопасного отступа.
private struct VDNoBottomHaze: ViewModifier {
    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 26.0, *) { content.scrollEdgeEffectHidden(true, for: .bottom) }
        else { content }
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
    }
}
