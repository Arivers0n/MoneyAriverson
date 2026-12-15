import SwiftUI
import PhotosUI

struct Avatar: View {
    @EnvironmentObject var store: Store
    let who: Who
    var size: CGFloat = 54
    var body: some View {
        let st = store.statusNow(who)
        let ring = st.map { Color(hex: statusKind($0.kind).hex) } ?? store.color(who)
        ZStack(alignment: .bottomTrailing) {
            AvatarFace(who: who, size: size)
                .overlay(Circle().stroke(ring, lineWidth: 2).padding(-4))
            if let st {
                Group {
                    if let e = st.emoji, !e.isEmpty {
                        Text(e).font(.system(size: size * 0.26))
                    } else {
                        Image(systemName: statusKind(st.kind).symbol).font(.system(size: size * 0.24, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                }
                .frame(width: size * 0.42, height: size * 0.42)
                .background(ring, in: Circle()).overlay(Circle().stroke(Pal.bg, lineWidth: 2))
                .offset(x: 4, y: 4)
            }
        }
        .padding(6)
    }
}

private struct VDTodayBackdropKey: EnvironmentKey {
    static let defaultValue: CGRect? = nil
}

private struct VDTodayDockFadeKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var vdTodayDockFade: Bool {
        get { self[VDTodayDockFadeKey.self] }
        set { self[VDTodayDockFadeKey.self] = newValue }
    }
    var vdTodayBackdrop: CGRect? {
        get { self[VDTodayBackdropKey.self] }
        set { self[VDTodayBackdropKey.self] = newValue }
    }
}

/// Fade only the edge of moving content, without drawing a second header background.
private struct VDTodayScrollFade: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var scrolled = false
    @State private var scrolling = false
    var enabled: Bool
    var dockFade: Bool
    var nativeEdges: Bool

    @ViewBuilder func body(content: Content) -> some View {
        if nativeEdges {
            // The dock already has its own layout space. Let the scroll view
            // clip and scroll its own text rather than masking the whole page.
            if #available(iOS 26.0, *) {
                content
                    .scrollEdgeEffectHidden(true, for: .bottom)
                    .scrollEdgeEffectStyle(.soft, for: .top)
                    .clipped()
            } else {
                content.clipped()
            }
        } else if #available(iOS 18.0, *) {
            content
                .onScrollGeometryChange(for: Bool.self, of: { $0.contentOffset.y + $0.contentInsets.top > 6 }) { _, next in
                    scrolled = next
                }
                .onScrollPhaseChange { _, phase in
                    scrolling = phase.isScrolling
                }
                .mask {
                    // Do not dim resting text, or paint a separate backdrop behind the dock.
                    let fading = scrolling && !opaque && !reduced
                    VStack(spacing: 0) {
                        LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                            .frame(height: fading && scrolled && enabled ? 20 : 0)
                        Rectangle().fill(.black)
                        LinearGradient(stops: [
                            .init(color: .black, location: 0),
                            .init(color: .black.opacity(0.82), location: 0.30),
                            .init(color: .black.opacity(0.26), location: 0.75),
                            .init(color: .clear, location: 1)
                        ], startPoint: .top, endPoint: .bottom)
                        .frame(height: fading && dockFade ? 18 : 0)
                    }
                    .animation(reduced ? nil : .easeOut(duration: 0.16), value: scrolled)
                    .animation(reduced ? nil : .easeOut(duration: 0.16), value: scrolling)
                }
        } else {
            content.clipped()
        }
    }
}

// MARK: - Экран «Сегодня»

struct TodayView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var sync: SyncEngine
    @State private var showStatus = false
    @State private var history = false
    @Environment(\.colorScheme) private var scheme
    @EnvironmentObject var dock: DockState
    @AppStorage(TodayStyle.key) private var savedStyle = TodayStyle.nearby.rawValue
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.screenActive) private var active
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.vdTodayBackdrop) private var rootBackdrop
    @Environment(\.vdTodayDockFade) private var dockFade

    /// Вид экрана: выбирается в «Оформлении»; для скриншотов в CI — аргументом `-layout <имя>`.
    private var style: TodayStyle {
        TodayStyle(rawValue: Demo.value("-layout") ?? savedStyle) ?? .nearby
    }

    private var subtitle: String {
        switch style {
        case .okna:
            let km = store.distanceKm().map { ", между вами " + $0.kmText } ?? ""
            return "У обоих \(store.dayPart)" + km
        case .foto:
            let n = store.daysTogether
            return "\(n.formatted(.number.locale(ruLocale)))-й день вместе"
        case .journal:
            switch store.dayPart {
            case "утро": return "Утренний выпуск"
            case "день": return "Дневной выпуск"
            case "вечер": return "Вечерний выпуск"
            default: return "Ночной выпуск"
            }
        default:
            return dateTitle
        }
    }

    var body: some View {
        GeometryReader { proxy in
            VStack(spacing: 0) {
                if type < .xxLarge { title(style).padding(.bottom, 12) }
                page(style, width: max(0, proxy.size.width), height: max(0, proxy.size.height))
            }
        }
        .background {
            if let rootBackdrop {
                // UIKit can insert an opaque surface behind a navigation destination.
                // Repaint the same full-screen canvas in-place, not a second local gradient.
                GeometryReader { proxy in
                    let local = proxy.frame(in: .global)
                    TodayStyleBackground(style: style)
                        .frame(width: rootBackdrop.width, height: rootBackdrop.height)
                        .offset(x: rootBackdrop.minX - local.minX, y: rootBackdrop.minY - local.minY)
                }
                .clipped()
                .ignoresSafeArea(.container)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            } else {
                TodayStyleBackground(style: style).ignoresSafeArea()
            }
        }
        // The Nearby tab has its own heading. Do not reserve an empty bar above
        // it, but keep the system Back/Close buttons on pushed and linked screens.
        .toolbar(rootBackdrop != nil && style == .nearby ? .hidden : .automatic, for: .navigationBar)
        .toolbarBackground(rootBackdrop != nil ? .hidden : .automatic, for: .navigationBar)
        .environment(\.todayPalette, TodayPalette.make(store, scheme))
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: store.p.themeID)
    }

    private func title(_ st: TodayStyle) -> some View {
        TodayStyleHeader(style: st, subtitle: subtitle, unread: hasUnread)
            .padding(.horizontal, st == .ostrova || st == .journal ? 22 : 16)
            .frame(maxWidth: st == .nearby ? 1160 : 680)
            .frame(maxWidth: .infinity)
    }

    private func page(_ st: TodayStyle, width: CGFloat, height: CGFloat) -> some View {
        ScrollView {
            if type >= .xxLarge { title(st).padding(.bottom, 12) }
            Group {
                switch st {
                case .nearby: TodayNearby(showStatus: $showStatus, width: min(width, 1160), height: height)
                case .pismo: TodayPismo(showStatus: $showStatus)
                case .dvoe: TodayDvoe(showStatus: $showStatus)
                case .scena: TodayScena(showStatus: $showStatus)
                case .widgets: TodayWidgets(showStatus: $showStatus)
                case .journal: TodayJournal(showStatus: $showStatus)
                case .lenta: TodayLenta(showStatus: $showStatus)
                case .fridge: TodayFridge(showStatus: $showStatus)
                case .pogoda: TodayPogoda(showStatus: $showStatus)
                case .foto: TodayFoto(showStatus: $showStatus)
                case .bilet: TodayBilet(showStatus: $showStatus)
                case .kasseta: TodayKasseta(showStatus: $showStatus)
                case .okna: TodayOkna(showStatus: $showStatus)
                case .racia: TodayRacia(showStatus: $showStatus)
                case .ostrova: TodayOstrova(showStatus: $showStatus)
                case .classic: classic.padding(.horizontal, 16).padding(.bottom, 24)
                }
            }
            .id(st)
            .frame(maxWidth: st == .nearby ? 1160 : 680)
            .frame(maxWidth: .infinity)
            .padding(.top, 4)
            .animation(Motion.spring, value: store.data.statuses)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .dockScroll()
        .modifier(VDTodayScrollFade(enabled: type < .xxLarge, dockFade: dockFade && type < .xxLarge,
                                    nativeEdges: st == .nearby))
        .navigationTitle(st == .nearby && rootBackdrop != nil ? "Сегодня" : "")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showStatus) { StatusSheet().environmentObject(store) }
        .onAppear {
            if Demo.screen == nil, active, store.p.shareLocation { store.location.refresh() }
            dock.todayOnTop = true
        }
        .onChange(of: active) { _, front in
            if Demo.screen == nil, front, store.p.shareLocation { store.location.refresh() }
        }
        .onDisappear { dock.todayOnTop = false }
    }

    /// Прежний вид — оставлен как вариант.
    private var classic: some View {
        VStack(spacing: 16) {
            Color.clear.frame(height: 2)
            pairHero
            nowCard
            statusCard
            tiles
            infoRow
            historyBlock
        }
    }

    // Шапка с аватарами

    private var dateTitle: String {
        let t = Date().formatted(Date.FormatStyle().locale(ruLocale).weekday(.wide).day().month(.wide))
        return t.prefix(1).uppercased() + t.dropFirst()
    }

    /// Есть сообщение от партнёра за последний час.
    private var hasUnread: Bool {
        guard let m = store.data.messages.last, m.from == .partner else { return false }
        return (0..<3600).contains(Date().timeIntervalSince(m.date))
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Сегодня").font(.system(size: 32, weight: .medium))
                Text(dateTitle)
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            NavigationLink { ModuleView(module: .chat) } label: {
                Image(systemName: "bubble.left.and.bubble.right.fill").font(.system(size: 17, weight: .medium))
                    .foregroundStyle(store.meColor).frame(width: 44, height: 44)
                    .glass(Circle(), tint: store.glassTint, interactive: true)
                    .overlay(alignment: .topTrailing) {
                        if hasUnread { Circle().fill(store.partnerColor).frame(width: 11, height: 11)
                            .overlay(Circle().stroke(Pal.bg, lineWidth: 2)).offset(x: 1, y: -1) }
                    }
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel("Чат")
        }
        .padding(.top, 4)
    }

    // Пара: два фото и сердце между ними

    private func daysWord(_ n: Int) -> String {
        let m = n % 100, d = n % 10
        if m >= 11 && m <= 14 { return "дней" }
        if d == 1 { return "день" }
        if d >= 2 && d <= 4 { return "дня" }
        return "дней"
    }

    private var pairHero: some View {
        let n = store.daysTogether
        return HStack(spacing: 16) {
            HStack(spacing: 8) {
                Avatar(who: .me, size: 54)
                LiveTimeline(fps: 24) { date in
                    let beat = max(0, sin(date.timeIntervalSinceReferenceDate * 3))
                    Image(systemName: "heart.fill").font(.system(size: 16))
                        .foregroundStyle(LinearGradient(colors: [store.meColor, store.partnerColor], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .scaleEffect(1 + 0.18 * CGFloat(beat))
                }
                Avatar(who: .partner, size: 54)
                    .dialMenu(signalKinds.map { DialItem(id: $0.id, emoji: $0.emoji, title: $0.title) }) { store.sendSignal($0.id) }
            }
            VStack(alignment: .leading, spacing: 0) {
                Text("\(n)").font(.system(size: 34, weight: .semibold, design: .rounded)).contentTransition(.numericText())
                Text("\(daysWord(n)) вместе").font(.footnote).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16).padding(.vertical, 10).frame(maxWidth: .infinity).card()
    }

    // Статусы обоих в одной карточке

    @ViewBuilder private var statusCard: some View {
        VStack(spacing: 0) {
            statusLine(.me)
            if store.statusNow(.partner) != nil {
                Divider().padding(.leading, 68)
                statusLine(.partner)
            }
        }
        .card()
        .animation(Motion.spring, value: store.data.statuses)
    }

    private func statusLine(_ who: Who) -> some View {
        let st = store.statusNow(who)
        return Button {
            if who == .me { showStatus = true; store.tap() }
        } label: {
            HStack(spacing: 12) {
                if let s = st {
                    let k = statusKind(s.kind)
                    let c = Color(hex: k.hex).boosted(minS: 0.55, minB: 0.8)
                    Group {
                        if s.hasPhoto, let m = s.media, let f = s.file {
                            RemoteImage(media: m, file: f, thumb: "160x160").frame(width: 44, height: 44)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        } else if let e = s.emoji, !e.isEmpty {
                            Text(e).font(.system(size: 22)).frame(width: 44, height: 44).background(c.opacity(0.14), in: Circle())
                        } else {
                            Image(systemName: k.symbol).font(.system(size: 19)).foregroundStyle(c)
                                .frame(width: 44, height: 44).background(c.opacity(0.14), in: Circle())
                        }
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(s.title).font(.system(size: 17, weight: .medium)).lineLimit(1)
                        let extra = [s.place, s.note].filter { !$0.isEmpty }.joined(separator: " · ")
                        Text((who == .me ? "Я" : store.name(who)) + " · " + (extra.isEmpty ? s.started.agoText : extra + " · " + s.started.agoText))
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                } else {
                    Image(systemName: "plus").font(.system(size: 18, weight: .semibold)).foregroundStyle(store.meColor)
                        .frame(width: 44, height: 44).background(store.meColor.opacity(0.14), in: Circle())
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Добавить статус").font(.system(size: 17, weight: .medium))
                        Text("\(store.name(.partner)) увидит его сразу").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
                if who == .me { Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary) }
            }
            .padding(.horizontal, 16).padding(.vertical, 12).contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
    }

    // Главное сейчас: последнее сообщение, дела и ближайшая дата — то, ради чего открывают приложение

    private struct NowRow: Identifiable {
        let id: String
        let symbol: String
        let hex: String
        let title: String
        let detail: String
        let module: Module
    }

    /// Та же дата, что в календаре и виджетах, включая 29 февраля.
    private func nextDate(_ e: EventItem) -> Date? {
        VDCalendarMarkers.nextOccurrence(start: e.date, yearly: e.yearly, from: Date(), calendar: .current)
    }

    private func inDays(_ n: Int) -> String {
        switch n {
        case 0: return "сегодня"
        case 1: return "завтра"
        default: return "через \(n) дн."
        }
    }

    private var nowRows: [NowRow] {
        var rows: [NowRow] = []
        if let m = store.data.messages.last(where: { $0.from == .partner }) {
            rows.append(NowRow(id: "msg", symbol: "bubble.left.fill", hex: "6EA8FF",
                               title: "\(store.name(.partner)): \(m.text)", detail: m.date.agoText, module: .chat))
        }
        let open = store.data.tasks.filter { !$0.done && $0.owner != .partner }
        if !open.isEmpty {
            let urgent = open.filter { $0.priority > 0 }.count
            rows.append(NowRow(id: "tasks", symbol: "checklist", hex: "3DBE8B",
                               title: "Дел впереди: \(open.count)",
                               detail: urgent > 0 ? "из них важных: \(urgent)" : "ничего срочного", module: .tasks))
        }
        let cal = Calendar.current
        let next = store.data.events.compactMap { e -> (EventItem, Date)? in nextDate(e).map { (e, $0) } }
            .min { $0.1 < $1.1 }
        if let (e, d) = next {
            let n = cal.dateComponents([.day], from: cal.startOfDay(for: Date()), to: d).day ?? 0
            rows.append(NowRow(id: "event", symbol: "calendar", hex: "FF9E5E",
                               title: e.title, detail: inDays(n), module: .calendar))
        }
        return rows
    }

    @ViewBuilder private var nowCard: some View {
        let rows = nowRows
        if !rows.isEmpty {
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.element.id) { i, r in
                    NavigationLink { ModuleView(module: r.module) } label: {
                        HStack(spacing: 12) {
                            let c = Color(hex: r.hex).boosted(minS: 0.5, minB: 0.75)
                            Image(systemName: r.symbol).font(.system(size: 15, weight: .medium)).foregroundStyle(c)
                                .frame(width: 34, height: 34).background(c.opacity(0.14), in: Circle())
                            VStack(alignment: .leading, spacing: 1) {
                                Text(r.title).font(.subheadline.weight(.medium)).lineLimit(1)
                                Text(r.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer(minLength: 8)
                            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, 16).padding(.vertical, 12)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle())
                    if i < rows.count - 1 { Divider().padding(.leading, 62) }
                }
            }
            .card()
        }
    }

    // Что случилось?

    private var askCard: some View {
        VStack(spacing: 16) {
            PairMark(size: 44)
            VStack(spacing: 4) {
                Text("Ваш статус").font(.title3.weight(.medium))
                Text("\(store.name(.partner)) увидит его сразу. Он держится, пока вы его не смените")
                    .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            Button { showStatus = true; store.tap() } label: {
                Label("Добавить статус", systemImage: "plus").bigButton()
            }
            .padding(.horizontal, 24)
        }
        .padding(.vertical, 24).frame(maxWidth: .infinity).card()
    }

    // Большая карточка статуса

    private func statusHero(_ s: StatusItem, who: Who) -> some View {
        let k = statusKind(s.kind)
        let c = Color(hex: k.hex).boosted(minS: 0.55, minB: 0.8)
        let shape = RoundedRectangle(cornerRadius: Theme.r(20), style: .continuous)
        let extra = [s.place, s.note].filter { !$0.isEmpty }.joined(separator: " · ")
        return Button {
            if who == .me { showStatus = true; store.tap() }
        } label: {
            VStack(spacing: 0) {
                if s.hasPhoto, let m = s.media, let f = s.file {
                    RemoteImage(media: m, file: f, thumb: "720x0")
                        .frame(maxWidth: .infinity).frame(height: 190).clipped()
                }
                HStack(spacing: 16) {
                    Group {
                        if let e = s.emoji, !e.isEmpty { Text(e).font(.system(size: 28)) }
                        else { Image(systemName: k.symbol).font(.system(size: 26, weight: .regular)).foregroundStyle(c) }
                    }
                    .frame(width: 56, height: 56)
                    .background(c.opacity(0.14), in: Circle())
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            Circle().fill(store.color(who)).frame(width: 8, height: 8)
                            Text(who == .me ? "Я" : store.name(who)).font(.footnote).foregroundStyle(.secondary)
                        }
                        Text(s.title).font(.system(size: 22, weight: .medium)).lineLimit(2)
                        Text(extra.isEmpty ? s.started.agoText : extra + " · " + s.started.agoText)
                            .font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                    }
                    Spacer(minLength: 0)
                }
                .padding(16)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(c.opacity(0.08), in: shape)
            .clipShape(shape)
            .modifier(CardBG())
            .overlay(shape.strokeBorder(c.opacity(0.28), lineWidth: 0.5))
        }
        .buttonStyle(PressStyle())
        .transition(.scale(scale: 0.94).combined(with: .opacity))
    }

    // Быстрые разделы

    private var tiles: some View {
        HStack(spacing: 12) {
            tile("Сон", "moon.zzz", "9DB7FF", detail: sleepDetail) { SleepView() }
            tile("Трекер", "chart.bar", "FFC25C", detail: trackerDetail) { TrackerView() }
            tile("Настроение", "face.smiling", "7EE0C0", detail: jarDetail) { JarView() }
        }
    }

    private func tile<D: View>(_ title: String, _ icon: String, _ hex: String, detail: String, @ViewBuilder dest: @escaping () -> D) -> some View {
        NavigationLink { dest() } label: {
            VStack(alignment: .leading, spacing: 6) {
                ArtIcon(symbol: icon, color: Color(hex: hex), size: 22)
                Text(title).font(.subheadline.weight(.medium)).foregroundStyle(.primary).lineLimit(1).minimumScaleFactor(0.75)
                Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .padding(14).frame(maxWidth: .infinity, alignment: .leading).card()
        }
        .buttonStyle(PressStyle())
    }

    private var sleepDetail: String {
        if let e = store.lastSleep(of: .me) { return hoursText(e.hours) }
        return "Записать сон"
    }
    private var trackerDetail: String {
        let n = store.data.counters.reduce(0) { $0 + store.count($1.id, who: nil) }
        return n == 0 ? "Пока пусто" : "Сегодня: \(n)"
    }
    private var jarDetail: String {
        let n = VDTodayMood.visible(in: store.data.jar).count
        return n == 0 ? "Как вы сейчас?" : "Сегодня: \(n)"
    }

    // Расстояние и дни

    private var infoRow: some View {
        VStack(spacing: 12) {
            HStack {
                Label("Между нами", systemImage: "location").font(.subheadline).foregroundStyle(.secondary)
                Spacer()
                if let d = store.distanceKm() {
                    Text(d.kmText).font(.system(size: 20, weight: .medium).monospacedDigit())
                        .contentTransition(.numericText()).animation(Motion.curve(0.3), value: d.kmText)
                } else {
                    Text(store.p.shareLocation ? "Ждём партнёра" : "Скрыто").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            Divider()
            HStack(spacing: 16) {
                ForEach(Who.allCases, id: \.self) { w in batteryMini(w) }
            }
        }
        .padding(16).card()
    }

    private func batteryMini(_ w: Who) -> some View {
        let b = store.data.batteries.first { $0.who == w }
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Circle().fill(store.color(w)).frame(width: 7, height: 7)
                Text(store.name(w)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Spacer(minLength: 0)
                Text(b.map { "\(Int($0.level * 100))%" } ?? "—").font(.caption.weight(.semibold).monospacedDigit())
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.08))
                    if let b { Capsule().fill(batteryColor(b.level)).frame(width: max(6, g.size.width * CGFloat(b.level))) }
                }
            }
            .frame(height: 6)
        }
        .frame(maxWidth: .infinity)
    }

    // Батарея

    private var batteryRow: some View {
        HStack(spacing: 12) {
            ForEach(Who.allCases, id: \.self) { w in
                let b = store.data.batteries.first { $0.who == w }
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Circle().fill(store.color(w)).frame(width: 8, height: 8)
                        Text(store.name(w)).font(.caption.weight(.medium)).foregroundStyle(.secondary).lineLimit(1).layoutPriority(1)
                        if b?.charging == true {
                            Image(systemName: "bolt.fill").font(.caption).foregroundStyle(.tertiary)
                        }
                        Spacer()
                        Text(b.map { "\(Int($0.level * 100))%" } ?? "—").font(.subheadline.weight(.medium).monospacedDigit())
                            .contentTransition(.numericText()).animation(Motion.curve(0.3), value: b?.level)
                    }
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.primary.opacity(0.08))
                            if let b {
                                Capsule().fill(batteryColor(b.level))
                                    .frame(width: max(8, g.size.width * CGFloat(b.level)))
                            }
                        }
                    }
                    .frame(height: 8)
                }
                .padding(16).frame(maxWidth: .infinity).card()
            }
        }
    }

    private func batteryColor(_ l: Double) -> Color {
        l < 0.2 ? Color(hex: "EF4444") : (l < 0.5 ? Color(hex: "F5B83D") : Color(hex: "34C38F"))
    }

    // История статусов

    private var historyBlock: some View {
        NavigationLink { StatusFeedView() } label: {
            HStack(spacing: 10) {
                Image(systemName: "rectangle.stack.fill").foregroundStyle(store.meColor)
                VStack(alignment: .leading, spacing: 1) {
                    Text("История статусов").font(.subheadline.weight(.semibold))
                    Text("Что вы делали и когда").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(14).card()
        }
        .buttonStyle(PressStyle())
    }
}

func hoursText(_ h: Double) -> String {
    let m = Int((h * 60).rounded())
    return "\(m / 60) ч \(m % 60) мин"
}

// MARK: - Выбор статуса

// Расчёт от ширины самого окна: одинаково работает в листе, Split View и на iPhone.
// В ряд помещаются только целые кнопки; текст определяет высоту каждой строки.
private struct VDStatusColumns {
    let count: Int
    let width: CGFloat

    init(available: CGFloat, minimum: CGFloat, gap: CGFloat, limit: Int) {
        let span = max(0, available.isFinite ? available : 0)
        let slots = min(CGFloat(limit), (span + gap) / (max(44, minimum) + gap))
        count = max(1, Int(slots.rounded(.down)))
        width = max(0, span - CGFloat(count - 1) * gap) / CGFloat(count)
    }
}

/// Свой статус или готовый, с эмодзи, подписью и фото. Держится, пока его не сменят.
struct StatusSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var type
    @ScaledMetric(relativeTo: .title2) private var emojiSide: CGFloat = 52
    @ScaledMetric(relativeTo: .subheadline) private var presetWidth: CGFloat = 103
    @State private var picked: StatusKind?
    @State private var customTitle = ""
    @State private var customEmoji = ""
    @State private var note = ""
    @State private var place = ""
    @State private var pickedPhoto: PhotosPickerItem?
    @State private var photo: UIImage?
    @State private var photoRaw: Data?
    @State private var keepOldPhoto: (media: String, file: String)?
    @State private var sending = false
    @State private var error: String?

    private var isCustom: Bool { picked?.id == "custom" }
    private var canSend: Bool {
        guard let picked else { return false }
        return picked.id != "custom" || !customTitle.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        NavigationStack {
            GeometryReader { proxy in
                form(width: min(820, max(0, proxy.size.width - 32)))
            }
            .background(ThemeBackground())
            .navigationTitle("Мой статус")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Pal.ink)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Закрыть")
                    .accessibilityShowsLargeContentViewer { Label("Закрыть", systemImage: "xmark") }
                }
            }
            .onChange(of: pickedPhoto) { _, item in
                Task {
                    guard let item, let d = try? await item.loadTransferable(type: Data.self) else { return }
                    photoRaw = d
                    keepOldPhoto = nil
                    withAnimation(Motion.spring) { photo = UIImage(data: d) }
                }
            }
        }
        .presentationDetents([.large])
        .onAppear {
            if let s = store.statusNow(.me) {
                picked = statusKind(s.kind)
                if s.kind == "custom" { customTitle = s.title; customEmoji = s.emoji ?? "" }
                note = s.note
                place = s.place
                if s.hasPhoto, let m = s.media, let f = s.file { keepOldPhoto = (m, f) }
            }
        }
    }

    private func form(width: CGFloat) -> some View {
        ScrollView {
            VStack(spacing: 16) {
                customCard(width: max(0, width - 28))
                if !store.recentCustomStatuses.isEmpty { recent }
                presets(width: width)
                photoCard
                VStack(spacing: 10) {
                    statusField("Где вы? (по желанию)", text: $place)
                    statusField("Пара слов к статусу", text: $note)
                }
                if let error {
                    Text(error).font(.footnote).foregroundStyle(Pal.overdue)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Button { Task { await send() } } label: {
                    HStack(spacing: 8) {
                        if sending { ProgressView().tint(.primary) }
                        Text(sending ? "Отправляю…" : "Поставить статус")
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.headline)
                    .padding(.horizontal, 12).padding(.vertical, 10)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .foregroundStyle(canSend && !sending ? store.meColor.onAccent : Color.primary)
                    .background(canSend && !sending ? store.meColor : Pal.field,
                                in: RoundedRectangle(cornerRadius: Theme.r(16), style: .continuous))
                }
                .buttonStyle(PressStyle())
                .disabled(!canSend || sending)
                Text("Статус виден партнёру, пока вы его не смените или не уберёте.")
                    .font(.footnote).foregroundStyle(Pal.muted).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                if store.statusNow(.me) != nil {
                    Button("Убрать статус", role: .destructive) { store.clearStatus(); dismiss() }
                        .frame(minHeight: 44)
                }
            }
            .frame(width: width)
            .padding(16)
            .frame(maxWidth: .infinity)
            .animation(Motion.spring, value: picked?.id)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    // MARK: Свой статус

    private func statusField(_ title: String, text: Binding<String>) -> some View {
        TextField(text: text, prompt: Text(title).foregroundColor(Pal.muted), axis: .vertical) { Text(title) }
            .accessibilityLabel(title)
            .foregroundStyle(Pal.ink)
            .lineLimit(1...4)
            .padding(.horizontal, 14).padding(.vertical, 10).frame(minHeight: 52)
            .background(Pal.field, in: RoundedRectangle(cornerRadius: Theme.r(14), style: .continuous))
    }

    private func customCard(width: CGFloat) -> some View {
        let on = isCustom
        let c = Color(hex: customStatusKind.hex)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "pencil.line").foregroundStyle(Pal.textColor(c))
                    .accessibilityHidden(true)
                Text("Свой статус").font(.subheadline.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                Spacer()
            }
            let editor = type >= .xxLarge
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                : AnyLayout(HStackLayout(spacing: 10))
            editor {
                TextField("🙂", text: $customEmoji)
                    .accessibilityLabel("Эмодзи статуса")
                    .font(.title2).multilineTextAlignment(.center)
                    .frame(width: max(56, emojiSide), height: max(52, emojiSide))
                    .background(Pal.field, in: RoundedRectangle(cornerRadius: Theme.r(14), style: .continuous))
                    .onChange(of: customEmoji) { _, v in
                        // Только один символ-эмодзи
                        if v.count > 1 { customEmoji = String(v.suffix(1)) }
                        if !v.isEmpty { select(customStatusKind) }
                    }
                statusField("Название статуса", text: $customTitle)
                    .onChange(of: customTitle) { _, v in if !v.isEmpty { select(customStatusKind) } }
            }
            emojiChoices(width: width, tint: Pal.textColor(c))
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(on ? c.opacity(0.10) : Color.clear, in: RoundedRectangle(cornerRadius: store.radius, style: .continuous))
        .card()
        .overlay(RoundedRectangle(cornerRadius: store.radius, style: .continuous).strokeBorder(on ? c : .clear, lineWidth: 2))
    }

    private func emojiChoices(width: CGFloat, tint: Color) -> some View {
        let side = max(44, emojiSide - 8)
        let slots = VDStatusColumns(available: width, minimum: side, gap: 8, limit: statusEmojis.count)
        return ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(statusEmojis, id: \.self) { emoji in
                    let chosen = customEmoji == emoji
                    Button { customEmoji = emoji; select(customStatusKind) } label: {
                        Text(verbatim: emoji)
                            .font(.title2)
                            .fixedSize()
                            .padding(5)
                            .frame(minWidth: side, minHeight: side)
                            .background(Pal.field, in: Circle())
                            .overlay { Circle().strokeBorder(chosen ? tint : Color.clear, lineWidth: 2) }
                            .frame(width: slots.width)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityLabel("Эмодзи \(emoji)")
                    .accessibilityAddTraits(chosen ? .isSelected : [])
                }
            }
            .padding(.vertical, 4)
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned)
        .scrollIndicators(.hidden)
        .frame(width: width)
    }

    /// Свои статусы, которые уже ставили.
    private var recent: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Недавние").font(.footnote.weight(.medium)).foregroundStyle(Pal.muted)
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(store.recentCustomStatuses) { s in
                        Button {
                            customTitle = s.title; customEmoji = s.emoji ?? ""; select(customStatusKind)
                        } label: {
                            Text([s.emoji ?? "", s.title].filter { !$0.isEmpty }.joined(separator: " "))
                                .font(.subheadline).foregroundStyle(Pal.ink)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: 250, alignment: .leading)
                                .padding(.horizontal, 14).padding(.vertical, 8).frame(minHeight: 44)
                                .background(Pal.field, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                        .buttonStyle(PressStyle())
                    }
                }
            }.scrollIndicators(.hidden)
        }
    }

    // MARK: Готовые

    // Набор небольшой и постоянный: измеряем подписи всех вариантов заново
    // при смене размера шрифта, включая строки за краем видимой области.
    private func presets(width: CGFloat) -> some View {
        let columns = VDStatusColumns(available: width,
            minimum: max(type.isAccessibilitySize ? 210 : 100, presetWidth), gap: 10, limit: 5)
        let rows = (statusKinds.count + columns.count - 1) / columns.count
        return Grid(alignment: .topLeading, horizontalSpacing: 10, verticalSpacing: 10) {
            ForEach(0..<rows, id: \.self) { row in
                let start = row * columns.count
                let end = min(start + columns.count, statusKinds.count)
                GridRow {
                    ForEach(statusKinds[start..<end]) { kind in
                        presetTile(kind).frame(width: columns.width)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func presetTile(_ k: StatusKind) -> some View {
        let on = picked?.id == k.id
        let dark = scheme == .dark
        let base = Color(hex: dark ? Theme.current.cardD : Theme.current.cardL)
        let ink: Color = dark ? .white : .black
        let seed = Color(hex: k.hex)
        let accent = TodayPalette.readable(seed, dark: dark)
        let shape = RoundedRectangle(cornerRadius: Theme.r(16), style: .continuous)
        // Цвет статуса остаётся на плашке и рамке. Знак и подпись читаются
        // одинаково, без полупрозрачного слоя под текстом выбранной кнопки.
        let badge = HSB.mix(base, seed, dark ? 0.26 : 0.20)
        return Button { select(k) } label: {
            VStack(spacing: 4) {
                Image(systemName: k.symbol)
                    .symbolRenderingMode(.monochrome)
                    .font(.title2.weight(.semibold))
                    .padding(.horizontal, 5).padding(.vertical, 3)
                    .frame(minWidth: 36, minHeight: 36)
                    .background(badge, in: RoundedRectangle(cornerRadius: Theme.r(12), style: .continuous))
                    .accessibilityHidden(true)
                Text(k.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(nil)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
            }
            .foregroundStyle(ink)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, minHeight: 78, maxHeight: .infinity)
            .background(base, in: shape)
            .overlay {
                if on {
                    shape.strokeBorder(accent, lineWidth: 2).allowsHitTesting(false)
                }
            }
            .overlay(alignment: .topTrailing) {
                if on {
                    Image(systemName: "checkmark.circle.fill")
                        .symbolRenderingMode(.monochrome)
                        .font(.caption.weight(.bold)).foregroundStyle(ink)
                        .padding(7).allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(k.title)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func select(_ k: StatusKind) {
        guard picked?.id != k.id else { return }
        withAnimation(Motion.curve(0.18)) { picked = k }
        store.tap()
    }

    // MARK: Фото

    private var photoCard: some View {
        let pickerAccent = Pal.meText
        let has = photo != nil || keepOldPhoto != nil
        return VStack(spacing: 10) {
            PhotosPicker(selection: $pickedPhoto, matching: .images) {
                ZStack {
                    RoundedRectangle(cornerRadius: Theme.r(18), style: .continuous).fill(Pal.card)
                    if let photo {
                        Image(uiImage: photo).resizable().scaledToFill()
                            .frame(maxWidth: .infinity).frame(height: 180).clipped()
                    } else if let old = keepOldPhoto {
                        RemoteImage(media: old.media, file: old.file, thumb: "720x0").frame(height: 180)
                    } else {
                        HStack(spacing: 10) {
                            Image(systemName: "photo.badge.plus").font(.title2).foregroundStyle(pickerAccent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Добавить фото к статусу").font(.subheadline.weight(.medium)).foregroundStyle(.primary)
                                Text("Партнёр увидит его на экране «Сегодня»").font(.caption).foregroundStyle(Pal.muted)
                            }
                            .fixedSize(horizontal: false, vertical: true)
                            .multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 16).padding(.vertical, 12)
                    }
                }
                .frame(minHeight: has ? 180 : 68, maxHeight: has ? 180 : nil)
                .clipShape(RoundedRectangle(cornerRadius: Theme.r(18), style: .continuous))
            }
            .buttonStyle(PressStyle())
            if has {
                Button("Убрать фото") {
                    withAnimation(Motion.spring) { photo = nil; photoRaw = nil; keepOldPhoto = nil; pickedPhoto = nil }
                }
                .font(.footnote).frame(minHeight: 44)
            }
        }
    }

    // MARK: Отправка

    private func send() async {
        guard let picked, canSend else { return }
        sending = true
        error = nil
        var ph = keepOldPhoto
        if let raw = photoRaw {
            do { ph = try await store.uploadStatusPhoto(raw) }
            catch { self.error = SyncEngine.human(error); sending = false; return }
        }
        if picked.id == "custom" {
            store.setStatus(picked, title: customTitle, emoji: customEmoji, note: note, place: place, photo: ph)
        } else {
            store.setStatus(picked, note: note, place: place, photo: ph)
        }
        sending = false
        dismiss()
    }
}

// MARK: - Сон

struct SleepRing: View {
    let hours: Double?
    let quality: Int
    let color: Color
    var size: CGFloat = 130
    @State private var shown = false

    var body: some View {
        let q = min(max(quality, 1), 5)
        let c = hours == nil ? Color.gray.opacity(0.4) : Color(hex: sleepHexes[q])
        ZStack {
            Circle().stroke(c.opacity(0.18), lineWidth: size * 0.11)
            Circle().trim(from: 0, to: shown ? CGFloat(min((hours ?? 0) / 10, 1)) : 0)
                .stroke(c, style: StrokeStyle(lineWidth: size * 0.11, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
                if let hours {
                    Text(String(format: "%.1f", hours).replacingOccurrences(of: ".", with: ","))
                        .font(.system(size: size * 0.26, weight: .medium))
                    Text("часов").font(.system(size: size * 0.09)).foregroundStyle(.secondary)
                } else {
                    Text("—").font(.system(size: size * 0.3, weight: .semibold)).foregroundStyle(.secondary)
                }
            }
        }
        .frame(width: size, height: size)
        .onAppear { withAnimation(Motion.curve(0.9)) { shown = true } }
    }
}

struct SleepView: View {
    @EnvironmentObject var store: Store
    @State private var bed = Calendar.current.date(bySettingHour: 23, minute: 0, second: 0, of: Date().addingTimeInterval(-86400)) ?? Date()
    @State private var wake = Calendar.current.date(bySettingHour: 7, minute: 0, second: 0, of: Date()) ?? Date()
    @State private var quality = 4
    @State private var manualQuality = false

    private var hours: Double { max(0, wake.timeIntervalSince(bed) / 3600) }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                HStack(spacing: 12) {
                    ForEach(Who.allCases, id: \.self) { w in
                        let e = store.lastSleep(of: w)
                        VStack(spacing: 8) {
                            Text(store.name(w)).font(.caption.weight(.medium)).foregroundStyle(store.color(w))
                            SleepRing(hours: e?.hours, quality: e?.quality ?? 3, color: store.color(w), size: 118)
                            if let e {
                                Text(sleepTitles[min(max(e.quality, 1), 5)]).font(.caption.weight(.medium))
                                    .padding(.horizontal, 12).padding(.vertical, 4)
                                    .background(Color(hex: sleepHexes[min(max(e.quality, 1), 5)]).opacity(0.2), in: Capsule())
                            } else {
                                Text("нет данных").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 16).card()
                    }
                }

                VStack(alignment: .leading, spacing: 16) {
                    Text("Записать мой сон").font(.headline)
                    DatePicker("Лёг(ла)", selection: $bed, displayedComponents: [.date, .hourAndMinute])
                    DatePicker("Проснулся(ась)", selection: $wake, displayedComponents: [.date, .hourAndMinute])
                    HStack {
                        Text("Всего").foregroundStyle(.secondary)
                        Spacer()
                        Text(hoursText(hours)).font(.headline)
                    }
                    HStack(spacing: 6) {
                        ForEach(1...5, id: \.self) { q in
                            Button {
                                quality = q; manualQuality = true; store.tap()
                            } label: {
                                Text(sleepTitles[q]).font(.caption2.weight(.medium)).lineLimit(1).minimumScaleFactor(0.6)
                                    .frame(maxWidth: .infinity).padding(.vertical, 10)
                                    .foregroundStyle(quality == q ? .white : .primary)
                                    .background(quality == q ? Color(hex: sleepHexes[q]) : Color(hex: sleepHexes[q]).opacity(0.14), in: Capsule())
                            }
                            .buttonStyle(PressStyle())
                        }
                    }
                    Button {
                        store.saveSleep(bed: bed, wake: wake, quality: quality)
                    } label: { Text("Сохранить").bigButton().opacity(hours < 0.5 ? 0.4 : 1) }
                        .disabled(hours < 0.5)
                }
                .padding(16).card()
                .onChange(of: hours) { _, h in if !manualQuality { quality = sleepQuality(forHours: h) } }

                VStack(alignment: .leading, spacing: 12) {
                    Text("Последние 7 дней").font(.headline)
                    HStack(alignment: .bottom, spacing: 8) {
                        ForEach(lastDays(), id: \.self) { day in
                            VStack(spacing: 6) {
                                HStack(alignment: .bottom, spacing: 3) {
                                    column(store.sleep(of: .me, day: day), .me)
                                    column(store.sleep(of: .partner, day: day), .partner)
                                }
                                .frame(height: 110, alignment: .bottom)
                                Text(shortDay(day)).font(.system(size: 11).monospacedDigit()).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                }
                .padding(16).card()
            }
            .padding(.horizontal, 16).padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .background(ThemeBackground())
        .navigationTitle("Сон")
        .animation(Motion.curve(0.2), value: quality)
        .onAppear {
            if let e = store.sleep(of: .me, day: Date().dayKey) {
                bed = e.bedtime; wake = e.wake; quality = e.quality; manualQuality = true
            } else {
                quality = sleepQuality(forHours: hours)
            }
        }
    }

    private func column(_ e: SleepEntry?, _ w: Who) -> some View {
        let h = CGFloat(min((e?.hours ?? 0) / 12, 1)) * 110
        return RoundedRectangle(cornerRadius: Theme.r(5), style: .continuous)
            .fill(e == nil ? Color.gray.opacity(0.15) : store.color(w))
            .frame(width: 12, height: max(6, h))
    }

    private func lastDays() -> [String] {
        (0..<7).reversed().map { Calendar.current.date(byAdding: .day, value: -$0, to: Date())!.dayKey }
    }

    private func shortDay(_ key: String) -> String {
        let parts = key.split(separator: "-")
        return parts.count == 3 ? "\(parts[2]).\(parts[1])" : key
    }
}

// MARK: - Трекер

struct TrackerView: View {
    @EnvironmentObject var store: Store
    @State private var adding = false
    @State private var title = ""
    @State private var emoji = "⭐️"
    @State private var hex = "8C7BF2"
    @State private var bump: UUID?
    private let palette = ["38BDF8", "F43F5E", "F59E0B", "A0674B", "8C7BF2", "10B981", "E0457B", "64748B"]

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                ForEach(store.data.counters) { c in counterCard(c) }
                Button { adding = true } label: {
                    Label("Новый счётчик", systemImage: "plus.circle.fill").bigButton()
                }
            }
            .padding(.horizontal, 16).padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .background(ThemeBackground())
        .navigationTitle("Трекер")
        .sheet(isPresented: $adding) { addSheet }
    }

    private func counterCard(_ c: TrackerCounter) -> some View {
        let tint = Color(hex: c.hex)
        let deep = tint.hsb(dS: 0.05, dB: -0.2)
        let total = store.count(c.id, who: nil)
        let st = store.streak(c.id)
        let shape = RoundedRectangle(cornerRadius: Theme.r(24), style: .continuous)
        return VStack(spacing: 16) {
            HStack {
                Text(c.emoji).font(.title)
                Text(c.title).font(.title3.weight(.medium)).foregroundStyle(.white)
                Spacer()
                if st > 0 {
                    Text("\(st) дн. подряд").font(.footnote.weight(.medium)).foregroundStyle(.white)
                        .padding(.horizontal, 12).padding(.vertical, 4).background(.white.opacity(0.18), in: Capsule())
                }
            }
            Button {
                bump = c.id
                withAnimation(Motion.curve(0.2)) { store.addTrack(c.id) }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { bump = nil }
            } label: {
                ZStack {
                    Circle().fill(.white).frame(width: 160, height: 160)
                        .shadow(color: .black.opacity(0.12), radius: 12, y: 6)
                    Text("\(total)").font(.system(size: 64, weight: .medium).monospacedDigit()).foregroundStyle(deep)
                        .contentTransition(.numericText())
                }
                .scaleEffect(bump == c.id ? 0.97 : 1)
            }
            .buttonStyle(PressStyle())
            HStack(spacing: 8) {
                ForEach(Who.allCases, id: \.self) { w in
                    HStack(spacing: 8) {
                        Circle().fill(store.color(w)).frame(width: 12, height: 12).overlay(Circle().stroke(.white, lineWidth: 1.5))
                        Text("\(store.name(w)): \(store.count(c.id, who: w))").font(.footnote.weight(.medium)).lineLimit(1)
                    }
                    .foregroundStyle(.white).frame(maxWidth: .infinity).padding(.vertical, 8)
                    .background(.white.opacity(0.18), in: Capsule())
                }
                Button { withAnimation { store.undoTrack(c.id) } } label: {
                    Image(systemName: "arrow.uturn.backward").font(.footnote.weight(.medium)).foregroundStyle(.white)
                        .frame(width: 40, height: 36).background(.white.opacity(0.18), in: Capsule())
                }
            }
        }
        .padding(16)
        .background(deep, in: shape)
        .contextMenu {
            Button("Удалить счётчик", role: .destructive) {
                store.data.counters.removeAll { $0.id == c.id }
                store.data.tracks.removeAll { $0.counter == c.id }
            }
        }
    }

    private var addSheet: some View {
        NavigationStack {
            Form {
                TextField("Название", text: $title)
                TextField("Эмодзи", text: $emoji)
                HStack {
                    ForEach(palette, id: \.self) { h in
                        Circle().fill(Color(hex: h)).frame(width: 28, height: 28)
                            .overlay(Circle().stroke(Color.primary, lineWidth: hex == h ? 2.5 : 0).padding(-3))
                            .onTapGesture { hex = h }
                    }
                }
            }
            .navigationTitle("Новый счётчик")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { adding = false } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Добавить") {
                        let t = title.trimmingCharacters(in: .whitespaces)
                        guard !t.isEmpty else { return }
                        store.data.counters.append(TrackerCounter(title: t, emoji: String(emoji.prefix(2)), hex: hex))
                        title = ""
                        adding = false
                    }
                }
            }
        }
        .presentationDetents([.medium])
    }
}
