import SwiftUI

/// «Рядом»: сначала живой статус, затем ближайшие совместные дела.
/// Одни и те же элементы меняют раскладку, а не идентичность, при повороте и Split View.
struct TodayNearby: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var sync: SyncEngine
    @Environment(\.todayPalette) private var pal
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .body) private var avatarSide: CGFloat = 40
    @ScaledMetric(relativeTo: .body) private var actionHeight: CGFloat = 48
    @ScaledMetric(relativeTo: .body) private var statusHeight: CGFloat = 60
    @Binding var showStatus: Bool
    let width: CGFloat
    let height: CGFloat
    @State private var meeting = false
    @State private var hugged = false

    private var wide: Bool { width >= 640 && type < .xxLarge }
    private var panelWidth: CGFloat { wide ? (width - 56) / 2 : max(0, width - 32) }
    // On a short display trim the water at the foot of the illustration, not
    // the sun, the heart, a line of text, or the user's chosen font size.
    private var landscapeHeight: CGFloat {
        let full = panelWidth * 136 / 360
        return wide ? full : min(full, max(panelWidth * 100 / 360, height * 0.16))
    }
    private var active: [Module] { store.active }
    private var showConnect: Bool {
        Demo.screen == nil && (!sync.isPaired || sync.status == .waitingPartner)
    }
    private var surface: RoundedRectangle {
        RoundedRectangle(cornerRadius: min(28, max(12, store.radius)), style: .continuous)
    }
    private var sky: [Color] {
        let start = Color(hex: pal.dark ? "18354F" : "DFEEF6")
        let end = Color(hex: pal.dark ? "724653" : "FFF0DC")
        return [HSB.mix(start, pal.bg, 0.12), end]
    }

    var body: some View {
        let layout = wide
            ? AnyLayout(HStackLayout(alignment: .top, spacing: 16))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: 20))
        layout {
            VStack(spacing: 12) {
                postcard
                personal
                syncNote
            }
            .frame(maxWidth: .infinity)
            upNext.frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, wide ? 20 : 16)
        .padding(.bottom, 28)
        .foregroundStyle(pal.ink)
        .sheet(isPresented: $meeting) { MeetingSheet() }
        .task(id: hugged) {
            guard hugged else { return }
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            hugged = false
        }
    }

    private var postcard: some View {
        let shape = RoundedRectangle(cornerRadius: min(32, max(16, store.radius + 6)), style: .continuous)
        return VStack(spacing: 0) {
            NavigationLink { StatusFeedView() } label: {
                VStack(spacing: 0) {
                    statusBlock(store.statusNow(.partner))
                    Image(decorative: "NearbyHills").resizable()
                        .aspectRatio(360.0 / 136.0, contentMode: .fill)
                        .frame(maxWidth: .infinity)
                        .frame(height: landscapeHeight, alignment: .top)
                        .clipped()
                        .accessibilityHidden(true)
                }
                .background(LinearGradient(colors: sky, startPoint: .top, endPoint: .bottom))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("История статусов")
            .accessibilityIdentifier("nearby.partner")
            if showConnect || active.contains(.chat) || active.contains(.signal) { actions }
        }
        .background(pal.card)
        .clipShape(shape)
        .overlay(shape.strokeBorder(pal.line, lineWidth: 0.6).allowsHitTesting(false))
        .shadow(color: pal.shadow.opacity(0.55), radius: 11, y: 5)
    }

    private func statusBlock(_ status: StatusItem?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                AvatarFace(who: .partner, size: min(60, max(40, avatarSide))).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.name(.partner)).font(.headline)
                        .lineLimit(type >= .xLarge ? nil : 2)
                        .fixedSize(horizontal: false, vertical: true)
                    if let status {
                        Text(status.started, style: .relative)
                            .font(.body).monospacedDigit().fixedSize(horizontal: false, vertical: true)
                            .accessibilityLabel("Статус: \(status.started.agoText)")
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
                    .accessibilityHidden(true)
            }
            Text(status?.title ?? (showConnect ? "Будем на связи?" : "Пока без статуса"))
                .font(.system(.title, design: .serif, weight: .semibold))
                .lineLimit(type >= .xLarge ? nil : 4)
                .fixedSize(horizontal: false, vertical: true)
            if let status, !status.detailLine.isEmpty {
                Text(status.detailLine).font(.body)
                    .lineLimit(type >= .xLarge ? nil : 3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if status?.hasPhoto == true {
                Label("Смотреть фото", systemImage: "photo").font(.subheadline.weight(.medium))
            }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.top, 20)
        .padding(.bottom, 4)
        .foregroundStyle(pal.dark ? Color(hex: "FFFFFF") : Color(hex: "182530"))
    }

    private func actionTitle(_ title: String, _ symbol: String, primary: Bool) -> some View {
        Label(title, systemImage: symbol)
            .font(.headline)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 8)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: max(48, actionHeight))
            .foregroundStyle(primary ? pal.ink.onAccent : pal.partnerText)
            .background(primary ? pal.ink : pal.field, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .contentShape(Rectangle())
    }

    private var actions: some View {
        let layout = panelWidth < 306 || type >= .xLarge
            ? AnyLayout(VStackLayout(spacing: 10))
            : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            if showConnect {
                NavigationLink { pairDetails } label: {
                    actionTitle(sync.isPaired ? "Пригласить в пару" : "Подключить пару", "person.2", primary: true)
                }
            } else {
                if active.contains(.chat) {
                    NavigationLink { ModuleView(module: .chat) } label: {
                        actionTitle("Написать", "bubble.left", primary: true)
                    }
                    .accessibilityIdentifier("nearby.chat")
                }
                if active.contains(.signal) {
                    Button {
                        guard !hugged else { return }
                        store.hug()
                        hugged = true
                    } label: {
                        actionTitle(hugged ? "Обнимаю" : "Обнять", hugged ? "heart.fill" : "heart", primary: false)
                            .contentTransition(.opacity)
                    }
                    .disabled(hugged)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: hugged)
                    .accessibilityIdentifier("nearby.hug")
                }
            }
        }
        .buttonStyle(PressStyle())
        .padding(12)
    }

    private var personal: some View {
        let count = store.daysTogether
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                store.tap()
                showStatus = true
            } label: {
                HStack(spacing: 12) {
                    AvatarFace(who: .me, size: min(58, max(38, avatarSide - 2))).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Мой статус").font(.headline)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(store.statusNow(.me)?.title ?? "Как вы сейчас?")
                            .font(.body).foregroundStyle(pal.ink2)
                            .lineLimit(type >= .xLarge ? nil : 2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "pencil").foregroundStyle(pal.meText)
                        .font(.headline).accessibilityHidden(true)
                }
                .frame(maxWidth: .infinity, minHeight: max(60, statusHeight), alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel("Мой статус")
            .accessibilityValue(store.statusNow(.me)?.title ?? "Не задан")
            .accessibilityHint("Изменить статус")
            .accessibilityIdentifier("nearby.myStatus")
            Divider()
            HStack(spacing: 10) {
                PairMark(size: 16).frame(width: 38)
                Text("Вместе \(count.formatted(.number.locale(ruLocale))) \(daysWord(count))")
                    .font(.body.weight(.medium))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(minHeight: 42, alignment: .leading)
        }
        .multilineTextAlignment(.leading)
        .padding(.vertical, 6)
        .padding(.horizontal, 16)
        .background(pal.card, in: surface)
    }

    private var pairDetails: some View {
        Screen {
            PairPanel()
            AccountPanel()
        }
        .navigationTitle("Пара и связь")
    }

    private var connectionLabel: String {
        if sync.syncNotice != nil || sync.checkpoint?.conflicts.isEmpty == false || sync.checkpoint?.pending.isEmpty == false {
            return sync.statusText
        }
        return sync.status == .live ? "Синхронизация подключена" : sync.statusText
    }

    @ViewBuilder private var syncNote: some View {
        if Demo.screen != nil {
            Label("Демо · без отправки", systemImage: "eye")
                .font(.body.weight(.medium)).foregroundStyle(pal.ink)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            NavigationLink { pairDetails } label: {
                Label(connectionLabel,
                      systemImage: sync.status == .offline ? "icloud.slash" : "arrow.triangle.2.circlepath")
                    .font(.body.weight(.medium)).foregroundStyle(pal.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .padding(.horizontal, 12)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .accessibilityHint("Открыть настройки пары")
        }
    }

    private var upNext: some View {
        Group {
            // A type-size change can move the side column below the first screen.
            // Keep its controls mounted on tablet-width windows throughout that
            // reflow. Use width, not "wide", so the text-size change never swaps
            // the stack and VoiceOver can keep its focused row.
            if width >= 640 {
                VStack(alignment: .leading, spacing: 12) { agendaRows }
            } else {
                LazyVStack(alignment: .leading, spacing: 12) { agendaRows }
            }
        }
        .buttonStyle(PressStyle())
    }

    @ViewBuilder private var agendaRows: some View {
        Text("Впереди").font(.title2.bold()).foregroundStyle(pal.ink)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
        if active.contains(.calendar) {
            Button { meeting = true } label: {
                row("calendar", "Встреча", meetingLine, color: pal.partnerText)
            }
            .accessibilityIdentifier("nearby.meeting")
        }
        if active.contains(.chat), !showConnect, let message = store.lastPartnerMessage {
            NavigationLink { ModuleView(module: .chat) } label: {
                row("bubble.left", store.name(.partner) + " · " + message.date.agoText,
                    preview(message), color: pal.meText)
            }
        }
        if active.contains(.tasks) { taskPanel }
        if active.contains(.mood) {
            NavigationLink { ModuleView(module: .mood) } label: {
                row("face.smiling", "Настроение", moodLine, color: pal.partnerText)
            }
        }
        NavigationLink { SleepView() } label: {
            row("moon.stars", "Сон", store.sleepLine, color: pal.meText)
        }
        .accessibilityIdentifier("nearby.sleep")
    }

    private var meetingLine: String {
        guard let (event, days) = store.nextMeeting else { return "Выбрать дату" }
        let date = event.date.formatted(Date.FormatStyle().locale(ruLocale).day().month(.wide))
        return "\(date) · \(inDaysText(days))"
    }

    private var moodLine: String {
        if let m = store.lastMood(.me) { return moodOf(m.mood).title }
        return "Отметить настроение"
    }

    private func preview(_ m: ChatMessage) -> String {
        if m.kind == "voice" { return "Голосовое сообщение" }
        if m.kind == "circle" { return "Видеосообщение" }
        return m.text.isEmpty ? "Открыть чат" : m.text
    }

    private func row(_ symbol: String, _ title: String, _ detail: String, color: Color) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.title3).foregroundStyle(color)
                .frame(minWidth: 30).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.subheadline).foregroundStyle(pal.muted)
                    .fixedSize(horizontal: false, vertical: true)
                Text(detail).font(.headline).lineLimit(type >= .xLarge ? nil : 3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.footnote).foregroundStyle(pal.muted)
                .accessibilityHidden(true)
        }
        .multilineTextAlignment(.leading)
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
        .background(pal.card, in: surface)
        .contentShape(Rectangle())
    }

    private var taskPanel: some View {
        let tasks = store.openTasks
        return VStack(alignment: .leading, spacing: 4) {
            NavigationLink { ModuleView(module: .tasks) } label: {
                HStack(spacing: 8) {
                    Text("Наши дела").font(.headline)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Text(String(tasks.count)).font(.subheadline.monospacedDigit())
                        .fixedSize()
                        .foregroundStyle(pal.muted)
                    Image(systemName: "chevron.right").font(.footnote)
                        .foregroundStyle(pal.muted).accessibilityHidden(true)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            ForEach(Array(tasks.prefix(3))) { task in
                Divider()
                TaskCheckRow(task: task, accent: pal.meText, ink: pal.ink, muted: pal.muted, compact: true)
            }
            if tasks.isEmpty {
                Text("Все дела сделаны").font(.subheadline).foregroundStyle(pal.muted)
                    .padding(.bottom, 8)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(pal.card, in: surface)
    }
}
