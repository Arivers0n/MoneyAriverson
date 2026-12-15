import SwiftUI

// MARK: - Действия

extension Store {
    func sendSignal(_ kind: String) {
        var d = data
        d.signals.append(SignalItem(who: .me, kind: kind))
        let old = Date().addingTimeInterval(-30 * 24 * 3600)
        d.signals.removeAll { $0.date < old }
        data = d
        hapticOK()
        sfx(.heart)
    }

    func signalCount(_ kind: String, who: Who, today: Bool = false) -> Int {
        data.signals.filter { $0.kind == kind && $0.who == who && (!today || Calendar.current.isDateInToday($0.date)) }.count
    }

    // Батарея
    func updateBattery() {
        let dev = UIDevice.current
        dev.isBatteryMonitoringEnabled = true
        guard dev.batteryLevel >= 0 else { return }
        let level = Double(dev.batteryLevel)
        let charging = dev.batteryState == .charging || dev.batteryState == .full
        let cur = data.batteries.first { $0.who == .me }
        if let cur, abs(cur.level - level) < 0.03, cur.charging == charging, Date().timeIntervalSince(cur.updated) < 900 { return }
        var d = data
        let info = BatteryInfo(id: Who.me.rawValue, who: .me, level: level, charging: charging, updated: Date())
        if let i = d.batteries.firstIndex(where: { $0.who == .me }) { d.batteries[i] = info } else { d.batteries.append(info) }
        data = d
    }
}

// MARK: - Экран «Сигнал»

struct SignalView: View {
    @EnvironmentObject private var sync: SyncEngine
    @VDMotionActive private var motionActive
    @Environment(\.dynamicTypeSize) private var type
    private var canSend: Bool { Demo.screen != nil || (sync.isPaired && sync.status != .waitingPartner) }
    private var subtitle: String {
        if Demo.screen != nil { return "Демо · без отправки" }
        if !canSend { return "Подключите пару, чтобы обмениваться сигналами." }
        if sync.status != .live { return "Сигнал будет ждать восстановления связи." }
        return "Нажмите на сердце, чтобы передать «Скучаю»."
    }
    @EnvironmentObject var store: Store
    @State private var pulse = false
    @State private var burst = 0

    private var missMe: Int { store.signalCount("miss", who: .me) }
    private var missThem: Int { store.signalCount("miss", who: .partner) }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                VStack(spacing: 6) {
                    Text("Скучаю по тебе").font(.title.bold()).multilineTextAlignment(.center)
                    Text(subtitle)
                        .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                .padding(.top, 6)
                if !canSend {
                    NavigationLink("Подключить пару") { SettingsView() }.frame(minHeight: 44)
                }

                Button {
                    guard canSend else { return }
                    store.sendSignal("miss")
                    guard motionActive else { return }
                    burst &+= 1
                    withAnimation(Motion.spring) { pulse = true }
                } label: {
                    ZStack {
                        Circle().fill(Color(hex: "FF5C8A").opacity(0.14)).frame(width: 250, height: 250)
                        Circle().fill(Color(hex: "FF5C8A").opacity(0.2)).frame(width: 205, height: 205)
                        Image(systemName: "heart.fill")
                            .font(.system(size: 130))
                            .foregroundStyle(Color(hex: "F43F5E"))
                            
                            .scaleEffect(pulse && motionActive ? 1.12 : 1)
                        Text("\(missMe + missThem)").font(.title.weight(.semibold)).foregroundStyle(.white)
                            .contentTransition(.numericText()).offset(y: -4)
                    }
                }
                .buttonStyle(PressStyle())
                .overlay { if motionActive { HeartBurst(trigger: burst).allowsHitTesting(false) } }
                .task(id: burst) {
                    guard pulse, motionActive else { return }
                    do { try await Task.sleep(for: .milliseconds(210)) } catch { return }
                    withAnimation(motionActive ? Motion.spring : nil) { pulse = false }
                }
                .onChange(of: motionActive) { _, on in
                    if !on { pulse = false }
                }
                .disabled(!canSend)
                .accessibilityLabel("Скучаю по тебе")
                .accessibilityValue("Всего сигналов: \(missMe + missThem)")

                let countLayout = type.isAccessibilitySize
                    ? AnyLayout(VStackLayout(spacing: 8))
                    : AnyLayout(HStackLayout(spacing: 12))
                countLayout {
                    count(.me, missMe)
                    count(.partner, missThem)
                }

                Text("Другие сигналы").font(.headline).frame(maxWidth: .infinity, alignment: .leading)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: type >= .xxLarge ? 230 : 144), spacing: 12)], spacing: 12) {
                    ForEach(signalKinds.dropFirst()) { k in
                        Button { if canSend { store.sendSignal(k.id) } } label: {
                            HStack(spacing: 10) {
                                Text(k.emoji).font(.system(size: 30))
                                Text(k.title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary).fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
                                Spacer(minLength: 0)
                            }
                            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(hex: k.hex).opacity(0.16), in: RoundedRectangle(cornerRadius: store.radius, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: store.radius, style: .continuous).stroke(Color(hex: k.hex).opacity(0.35), lineWidth: 1))
                        }
                        .buttonStyle(PressStyle())
                        .disabled(!canSend)
                        .accessibilityLabel(k.title)
                    }
                }

                let recent = store.data.signals.sorted { $0.date > $1.date }.prefix(8)
                if !recent.isEmpty {
                    Text("Недавние").font(.headline).frame(maxWidth: .infinity, alignment: .leading)
                    ForEach(Array(recent)) { s in
                        let k = signalKind(s.kind)
                        HStack(spacing: 12) {
                            Text(k.emoji).font(.title2)
                            Text("\(store.name(s.who)): \(k.title)").font(.subheadline.weight(.semibold))
                            Spacer()
                            Text(s.date.agoText).font(.caption).foregroundStyle(.secondary)
                        }
                        .padding(12).card()
                    }
                }
            }
            .padding(.horizontal, 16).padding(.bottom, 24)
            .frame(maxWidth: 720).frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .background(ThemeBackground())
        .navigationTitle("Сигнал")
        .animation(motionActive ? Motion.spring : nil, value: store.data.signals.count)
    }

    private func count(_ w: Who, _ n: Int) -> some View {
        VStack(spacing: 2) {
            Text("\(n)").font(.title2.weight(.semibold)).contentTransition(.numericText())
            Text("\(store.name(w)) скучает").font(.caption).foregroundStyle(w == .me ? Pal.meText : Pal.partnerText).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 12).card()
    }
}

// MARK: - Сердечки, разлетающиеся от кнопки

struct HeartBurst: View {
    let trigger: Int
    private struct St { var x: CGFloat = 0; var y: CGFloat = 0; var o: Double = 0; var sc: Double = 0.3 }
    private let tints = ["F43F5E", "FF5C8A", "FB7185", "F472B6", "E11D48"]

    var body: some View {
        ZStack {
            ForEach(0..<9, id: \.self) { i in
                let dx = CGFloat((i * 37) % 200) - 100
                let rise = -150 - CGFloat((i * 29) % 90)
                let dur = 1.0 + Double(i % 3) * 0.2
                Image(systemName: "heart.fill")
                    .font(.system(size: CGFloat(14 + (i % 3) * 7)))
                    .foregroundStyle(Color(hex: tints[i % tints.count]))
                    .keyframeAnimator(initialValue: St(), trigger: trigger) { v, s in
                        v.offset(x: s.x, y: s.y).opacity(s.o).scaleEffect(s.sc)
                    } keyframes: { _ in
                        KeyframeTrack(\.x) { CubicKeyframe(dx, duration: dur) }
                        KeyframeTrack(\.y) { CubicKeyframe(rise, duration: dur) }
                        KeyframeTrack(\.o) {
                            LinearKeyframe(1, duration: 0.12)
                            LinearKeyframe(1, duration: dur * 0.45)
                            LinearKeyframe(0, duration: dur * 0.43)
                        }
                        KeyframeTrack(\.sc) {
                            SpringKeyframe(1.15, duration: 0.3, spring: .bouncy)
                            LinearKeyframe(1, duration: dur - 0.3)
                        }
                    }
            }
        }
    }
}

// MARK: - Всплывающая анимация при получении сигнала

struct SignalOverlay: View {
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.dynamicTypeSize) private var type
    @EnvironmentObject var store: Store
    @State private var current: SignalItem?
    @State private var shown = Set<UUID>()
    @State private var rise = false

    var body: some View {
        // Keep listening while idle, but do not expose an empty full-screen
        // gesture target until a signal actually arrives.
        ZStack {
            if let s = current { incoming(s) }
        }
        .allowsHitTesting(current != nil)
        .accessibilityHidden(current == nil)
        .onChange(of: store.data.signals) { _, list in
            guard store.active.contains(.signal),
                  let s = list.filter({ $0.who == .partner }).max(by: { $0.date < $1.date }),
                  !shown.contains(s.id), (0..<25).contains(Date().timeIntervalSince(s.date)) else { return }
            shown.insert(s.id)
            withAnimation(Motion.spring) { current = s }
            rise = false
            DispatchQueue.main.async { rise = true }
            if store.p.haptics { UINotificationFeedbackGenerator().notificationOccurred(.success) }
            guard !voiceOver, !type.isAccessibilitySize else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.2) { if current?.id == s.id { dismiss() } }
        }
    }

    private func incoming(_ signal: SignalItem) -> some View {
        let k = signalKind(signal.kind)
        return ZStack {
            Color.black.opacity(0.35).ignoresSafeArea().transition(.opacity)
            ForEach(0..<(reduced ? 0 : 14), id: \.self) { i in
                Text(k.emoji).font(.system(size: CGFloat(24 + (i * 7) % 30)))
                    .offset(x: CGFloat((i * 53) % 260) - 130, y: rise ? -420 - CGFloat((i * 31) % 160) : 360)
                    .opacity(rise ? 0 : 1)
                    .animation(Motion.curve(2.4).delay(Double(i) * 0.07), value: rise)
                    .accessibilityHidden(true)
            }
            VStack(spacing: 12) {
                if !type.isAccessibilitySize {
                    Text(k.emoji).font(.system(size: 68)).accessibilityHidden(true)
                }
                Text(k.title).font(.title2.bold())
                Text("от \(store.name(signal.who))").font(.subheadline).lineLimit(3)
                Button("Закрыть") { dismiss() }.frame(minHeight: 44)
            }
            .multilineTextAlignment(.center)
            .foregroundStyle(Pal.ink)
            .padding(22)
            .frame(maxWidth: 360)
            .background(Pal.card, in: RoundedRectangle(cornerRadius: Theme.r(30), style: .continuous))
            .padding(16)
            .transition(reduced ? .opacity : .scale(scale: 0.94).combined(with: .opacity))
        }
        .onTapGesture { dismiss() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Входящий сигнал")
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { dismiss() }
    }

    private func dismiss() { withAnimation(Motion.curve(0.25)) { current = nil } }
}
