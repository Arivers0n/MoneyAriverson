import SwiftUI
import UserNotifications

struct SettingsView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject private var sync: SyncEngine

    private var locationNote: String {
        if sync.historySuspended { return "Обмен геопозицией приостановлен. Войдите в прежний аккаунт." }
        if !sync.isPaired { return "До подключения пары координаты сохраняются на устройстве. После подключения новые координаты смогут передаваться партнёру." }
        if (sync.checkpoint?.protocolVersion ?? 1) < 2 {
            return "Для расчёта расстояния нужны координаты обоих. Сейчас они сохраняются на устройстве и смогут отправиться партнёру после обновления сервера."
        }
        return "При включении координаты передаются в пару для расчёта расстояния. Обновляются при заметном перемещении."
    }

    var body: some View {
        Screen {
            group("Профиль") {
                TextField("Ваше имя", text: $store.data.profile.myName)
                Divider()
                TextField("Имя партнёра", text: $store.data.profile.partnerName)
                Divider()
                DatePicker("Дата начала", selection: $store.data.profile.start, in: ...Date(), displayedComponents: .date)
            }

            group("Фото") {
                AvatarPickerRow(who: .me)
                Divider()
                AvatarPickerRow(who: .partner)
            }

            group("Цвета") {
                ScrollView(.horizontal) {
                    HStack(spacing: 10) {
                        ForEach(colorPairs) { pair in
                            Button {
                                store.data.profile.myHex = pair.me
                                store.data.profile.partnerHex = pair.partner
                                store.tap()
                            } label: {
                                HStack(spacing: -8) {
                                    Circle().fill(Color(hex: pair.me)).frame(width: 28, height: 28)
                                    Circle().fill(Color(hex: pair.partner)).frame(width: 28, height: 28)
                                }
                                .padding(10)
                                .background(Pal.field, in: Capsule())
                            }
                        }
                    }
                }.scrollIndicators(.hidden)
                Divider()
                ColorPicker(store.name(.me), selection: Binding(
                    get: { Color(hex: store.p.myHex) }, set: { store.data.profile.myHex = $0.hex }), supportsOpacity: false)
                Divider()
                ColorPicker(store.name(.partner), selection: Binding(
                    get: { Color(hex: store.p.partnerHex) }, set: { store.data.profile.partnerHex = $0.hex }), supportsOpacity: false)
            }

            NavigationLink { AppearanceView() } label: {
                HStack(spacing: 12) {
                    ArtIcon(symbol: "paintpalette", color: Color(hex: "C084FC"), size: 20).frame(width: 36, height: 36)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Оформление").font(.headline).foregroundStyle(.primary)
                        Text("Темы, обои чата, значок приложения").font(.footnote).foregroundStyle(Pal.muted)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Pal.faint)
                }
                .padding(16).card()
            }
            .buttonStyle(PressStyle())

            group("Функции") {
                ForEach(Module.allCases) { m in
                    Toggle(isOn: Binding(
                        get: { !store.p.disabled.contains(m) },
                        set: { on in
                            if on { store.data.profile.disabled.removeAll { $0 == m } }
                            else if !store.p.disabled.contains(m) { store.data.profile.disabled.append(m) }
                        })) {
                        HStack(spacing: 10) {
                            ArtIcon(symbol: m.icon, color: Color(hex: m.hex), size: 18).frame(width: 36, height: 36)
                            Text(m.title)
                        }
                    }
                    if m != Module.allCases.last { Divider() }
                }
            }

            NavigationLink { ReorderView() } label: {
                HStack {
                    ArtIcon(symbol: "arrow.up.arrow.down", color: Color(hex: "AEB8C8"), size: 18).frame(width: 36, height: 36)
                    Text("Порядок и нижняя панель").font(.body.weight(.medium))
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(Pal.faint)
                }
                .padding(16).card()
            }
            .buttonStyle(PressStyle())

            VStack(alignment: .leading, spacing: 8) {
                Text("Аккаунт").font(.footnote.weight(.medium)).foregroundStyle(Pal.muted)
                AccountPanel()
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Пара").font(.footnote.weight(.medium)).foregroundStyle(Pal.muted)
                PairPanel()
            }

            group("Геопозиция") {
                Toggle("Показывать расстояние между нами", isOn: $store.data.profile.shareLocation)
                Text(locationNote)
                    .font(.footnote).foregroundStyle(Pal.muted)
                if store.location.denied && store.p.shareLocation {
                    Text("Доступ к геопозиции выключен: Настройки устройства → Вдвоём → Геопозиция.")
                        .font(.footnote).foregroundStyle(.orange)
                }
            }

            .disabled(Demo.screen != nil)

            group("Безопасность и уведомления") {
                DeviceLockToggle()
                Divider()
                PushStatusRow()
                Divider()
                Toggle("Ежедневный «Вопрос дня»", isOn: Binding(
                    get: { store.p.notifications },
                    set: { on in
                        store.data.profile.notifications = on
                        if on {
                            Task {
                                let ok = await Notifier.request()
                                if !ok { store.data.profile.notifications = false }
                                Notifier.setDaily(ok)
                            }
                        } else {
                            Notifier.setDaily(false)
                        }
                    }))
            }

            .disabled(Demo.screen != nil)

            HoldToConfirm(title: "Сбросить на этом устройстве", hold: 1.4) { store.resetAll() }
                .padding(.top, 4)
        }
        .navigationTitle("Настройки")
    }

    private func group<C: View>(_ title: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionTitle(title)
            VStack(alignment: .leading, spacing: 12) { c() }.padding(16).card()
        }
    }
}

struct ReorderView: View {
    @EnvironmentObject var store: Store

    var body: some View {
        List {
            Section {
                ForEach(store.p.order) { m in
                    let off = store.p.disabled.contains(m)
                    HStack(spacing: 12) {
                        ArtIcon(symbol: m.icon, color: Color(hex: m.hex), size: 18).frame(width: 36, height: 36)
                        Text(m.title)
                        Spacer()
                        if off { Chip(text: "выкл") }
                        else if store.bar.contains(m) { Chip(text: "панель", color: store.meColor) }
                    }
                    .opacity(off ? 0.45 : 1)
                    .listRowBackground(Pal.card)
                }
                .onMove { from, to in store.data.profile.order.move(fromOffsets: from, toOffset: to) }
            } header: {
                Text("Первые четыре включённых раздела, кроме чата, закреплены в панели. На широком экране панель слева. Остальные разделы, в том числе чат, ищите в «Ещё».")
                    .textCase(nil)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Pal.bg.ignoresSafeArea())
        .environment(\.editMode, .constant(.active))
        .navigationTitle("Порядок")
        .navigationBarTitleDisplayMode(.inline)
    }
}


/// Состояние уведомлений от партнёра (чат, игры, сигналы…).
struct PushStatusRow: View {
    @EnvironmentObject var sync: SyncEngine
    @Environment(\.scenePhase) private var phase
    @State private var allowed = true

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label("Сообщения и ходы партнёра", systemImage: "bell.badge")
                Spacer()
                Text(!sync.isPaired ? "после пары" : (!allowed ? "выключено" : (Push.working ? "включено" : "проверяем…")))
                    .font(.subheadline).foregroundStyle(Pal.muted)
            }
            if sync.isPaired && !allowed {
                Button("Разрешить в настройках устройства") {
                    if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
                }
                .font(.footnote.weight(.semibold))
            } else if sync.isPaired && !Push.working {
                Text("Если уведомлений нет, откройте приложение, чтобы обновить данные.").font(.footnote).foregroundStyle(Pal.muted)
            }
        }
        .task(id: phase) {
            guard Demo.screen == nil else { return }
            let st = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
            allowed = st != .denied
        }
    }
}
