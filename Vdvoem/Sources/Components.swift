import SwiftUI
import LocalAuthentication

// MARK: - Цвета

extension Color {
    init(hex: String) {
        let s = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var v: UInt64 = 0
        Scanner(string: s).scanHexInt64(&v)
        self.init(.sRGB,
                  red: Double((v >> 16) & 0xFF) / 255,
                  green: Double((v >> 8) & 0xFF) / 255,
                  blue: Double(v & 0xFF) / 255,
                  opacity: 1)
    }

    init(light: Color, dark: Color) {
        self.init(UIColor { $0.userInterfaceStyle == .dark ? UIColor(dark) : UIColor(light) })
    }

    var hex: String {
        let u = UIColor(self)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        u.getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "%02X%02X%02X", Int(r * 255), Int(g * 255), Int(b * 255))
    }
}

/// Русская локаль для дат: `Date.formatted` берёт язык телефона, а не язык приложения.
let ruLocale = Locale(identifier: "ru_RU")

extension Color {
    /// Выбираем подписной цвет с наибольшим контрастом, в том числе для пользовательской палитры.
    var onAccent: Color {
        HSB.luminance(self) >= 0.179 ? .black : .white
    }
}

struct ColorPair: Identifiable {
    let id: String
    let me: String
    let partner: String
}

let colorPairs: [ColorPair] = [
    ColorPair(id: "Лагуна", me: "0593C6", partner: "DB3996"),
    ColorPair(id: "Полночь", me: "0297DE", partner: "F2683F"),
    ColorPair(id: "Индиго", me: "2A56D6", partner: "EC72B0"),
    ColorPair(id: "Малахит", me: "0F8F6B", partner: "FF7A59"),
    ColorPair(id: "Янтарь", me: "E8A02B", partner: "2BB8A8"),
    ColorPair(id: "Вишня", me: "E4456F", partner: "2FB89A"),
    ColorPair(id: "Мята и коралл", me: "3FC9A5", partner: "FF7A6B"),
    ColorPair(id: "Фиалка и янтарь", me: "8C7BF2", partner: "F5A524"),
    ColorPair(id: "Графит и золото", me: "8E95A5", partner: "E3B341"),
    ColorPair(id: "Закат", me: "E8553D", partner: "7C5CE0"),
    ColorPair(id: "Сирень", me: "7C4DDB", partner: "F29A3C"),
    ColorPair(id: "Океан", me: "0E8A9E", partner: "F2677A"),
    ColorPair(id: "Космос", me: "9B7BFF", partner: "FF7AB8"),
    ColorPair(id: "Эспрессо", me: "D2955A", partner: "5FC2B0"),
    ColorPair(id: "Роза", me: "D6226B", partner: "1C9FC9"),
    ColorPair(id: "Фисташка", me: "5E8C16", partner: "E8622C"),
    ColorPair(id: "Туман", me: "4F6FA8", partner: "D98A5B")
]

// MARK: - Модификаторы

struct CardBG: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var solid
    @EnvironmentObject var store: Store
    @ViewBuilder
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: store.radius, style: .continuous)
        switch store.p.cardStyle {
        case 1:
            content.background(Pal.card, in: shape)
        case 2:
            content.background(Pal.card.opacity(solid ? 1 : 0.65), in: shape)
                .overlay(shape.stroke(Color.primary.opacity(0.12), lineWidth: 1))
        case 3:
            content.background(Pal.card, in: shape).overlay(shape.stroke(Color.primary.opacity(0.85), lineWidth: 2))
                .background { shape.fill(Color.primary.opacity(0.85)).offset(x: 4, y: 4) }
        case 4:
            content.background(Pal.card, in: shape).overlay(shape.stroke(Color(hex: "C9B79A").opacity(0.5), lineWidth: 1))
                .shadow(color: Color(hex: "6B4F2A").opacity(0.12), radius: 10, y: 5)
        case 5:
            content.background(Pal.card, in: shape).overlay(shape.stroke(store.meColor.opacity(0.35), lineWidth: 3))
                .shadow(color: store.meColor.opacity(0.28), radius: 0, x: 0, y: 5)
        case 6:
            content.background(Pal.card.opacity(solid ? 1 : 0.78), in: shape)
                .overlay(shape.stroke(LinearGradient(colors: [store.meColor.opacity(0.9), store.partnerColor.opacity(0.9)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.2))
                .shadow(color: store.meColor.opacity(0.35), radius: 14, y: 4)
        default:
            // Плотная подложка для текста, материал — только у плавающих элементов и панели.
            content.background {
                ZStack {
                    shape.fill(Pal.card.opacity(solid ? 1 : (store.p.glassMode == 1 ? 0.96 : 0.84)))
                    if store.p.glassMode == 2 && !solid { shape.fill(Pal.meWash.opacity(0.12)) }
                }
            }
            .overlay(shape.strokeBorder(Pal.ink.opacity(0.07), lineWidth: 0.6).allowsHitTesting(false))
            .shadow(color: .black.opacity(0.04), radius: 8, y: 3)
        }
    }
}

struct BigButton: ViewModifier {
    @EnvironmentObject var store: Store
    func body(content: Content) -> some View {
        content
            .font(.headline)
            .foregroundStyle(store.meColor.onAccent)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .modifier(AccentGlass(color: store.meColor, shape: RoundedRectangle(cornerRadius: min(store.radius, 26), style: .continuous)))
    }
}

extension View {
    func card() -> some View { modifier(CardBG()) }
    func bigButton() -> some View { modifier(BigButton()) }

    func pairToolbar(scope: Bool = true, add: (() -> Void)? = nil) -> some View {
        toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if let add {
                    Button(action: add) { Image(systemName: "plus").fontWeight(.semibold) }
                        .accessibilityLabel("Добавить")
                }
                if scope { ScopePill() }
            }
        }
    }
}

// MARK: - Компоненты

/// Знак приложения: два пересекающихся кружка в цветах пары.
struct PairMark: View {
    @EnvironmentObject var store: Store
    var size: CGFloat = 24
    var body: some View {
        HStack(spacing: -size * 0.35) {
            Circle().fill(store.meColor).frame(width: size, height: size)
            Circle().fill(store.partnerColor).frame(width: size, height: size)
                .overlay(Circle().stroke(Pal.bg, lineWidth: 2))
        }
        .accessibilityHidden(true)
    }
}

struct ScopePill: View {
    @EnvironmentObject var store: Store
    var body: some View {
        Button { store.cycleScope() } label: {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    Text(store.scopeTitle).font(.subheadline.weight(.semibold))
                    HStack(spacing: -7) {
                        if store.scope != .partner { Circle().fill(store.meColor).frame(width: 16, height: 16) }
                        if store.scope != .me { Circle().fill(store.partnerColor).frame(width: 16, height: 16) }
                    }
                }
                .fixedSize()
                Image(systemName: store.scope == .we ? "person.2.fill" : (store.scope == .me ? "person.fill" : "person.crop.circle"))
            }
            .foregroundStyle(Pal.ink)
            .frame(minWidth: 44, minHeight: 44)
        }
        .accessibilityShowsLargeContentViewer { Text(store.scopeTitle) }
        .accessibilityIdentifier("pair.scope")
        .accessibilityLabel(store.scopeTitle)
        .accessibilityHint("Переключить между общими, моими и партнёрскими записями")
    }
}

struct Screen<Content: View>: View {
    var hardTopEdge = false
    @ViewBuilder let content: Content
    var body: some View {
        ScrollView {
            VStack(spacing: 12) { content }
                .padding(.horizontal, 16)
                .padding(.bottom, 30)
                .frame(maxWidth: 820)
                .frame(maxWidth: .infinity)
        }
        .dockScroll()
        .modifier(SoftTopEdge(hardTopEdge: hardTopEdge))
        .background(ThemeBackground())
        .toolbarBackground(.hidden, for: .navigationBar)
    }
}

struct SectionTitle: View {
    let text: String
    var color: Color = .secondary
    init(_ t: String, color: Color = .secondary) { text = t; self.color = color }
    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(text).font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.primary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
        }
        .padding(.top, 10).padding(.horizontal, 4)
    }
}

struct EmptyState: View {
    let icon: String
    let title: String
    let text: String
    var action: String? = nil
    var onTap: (() -> Void)? = nil
    var hint: String? = nil

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: icon).font(.system(size: 56)).foregroundStyle(Pal.faint).padding(.top, 70)
            Text(title).font(.title2.weight(.medium)).multilineTextAlignment(.center)
            Text(text).font(.subheadline).foregroundStyle(Pal.muted).multilineTextAlignment(.center)
            if let action, let onTap {
                Button(action: onTap) { Text(action).bigButton() }.padding(.top, 10)
            }
            if let hint {
                Text(hint).font(.footnote.monospaced()).foregroundStyle(Pal.muted)
                    .multilineTextAlignment(.center).padding(.top, 4)
            }
        }
        .padding(.horizontal, 12)
    }
}

struct FormSheet<C: View>: View {
    @EnvironmentObject private var themeStore: Store   // перерисовка при смене темы
    @Environment(\.dismiss) private var dismiss
    let title: String
    let canSave: Bool
    let onSave: () -> Void
    let content: C

    init(title: String, canSave: Bool = true, onSave: @escaping () -> Void, @ViewBuilder content: () -> C) {
        self.title = title
        self.canSave = canSave
        self.onSave = onSave
        self.content = content()
    }

    var body: some View {
        NavigationStack {
            Form { content }
                .scrollContentBackground(.hidden)
                .background(Pal.bg.ignoresSafeArea())
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Готово") { onSave(); dismiss() }.fontWeight(.semibold).disabled(!canSave)
                    }
                }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }
}

struct Chip: View {
    @Environment(\.colorScheme) private var scheme
    let text: String
    var color: Color = .secondary

    private var label: Color {
        if color == .secondary { return Pal.muted }
        if color == Theme.accent { return Pal.meText }
        if color == Theme.accent2 { return Pal.partnerText }
        return TodayPalette.readable(color, dark: scheme == .dark)
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        Text(text)
            .font(.caption.weight(.medium))
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .foregroundStyle(label)
            .background(color == .secondary ? Pal.field : color.opacity(0.10), in: shape)
            .background(Pal.card, in: shape)
    }
}

struct WhoPicker: View {
    @EnvironmentObject var store: Store
    @Binding var who: Who
    var body: some View {
        Picker("Кто", selection: $who) {
            Text(store.name(.me)).tag(Who.me)
            Text(store.name(.partner)).tag(Who.partner)
        }
        .modifier(AppearanceChoiceStyle(longLabels: store.name(.me).count > 12 || store.name(.partner).count > 12))
    }
}

// MARK: - Блокировка (Face ID / код)

struct DeviceLockToggle: View {
    @EnvironmentObject private var store: Store
    @State private var unavailable = false

    var body: some View {
        Toggle("Защита при входе", isOn: Binding(
            get: { store.p.lockApp },
            set: { enabled in
                if enabled && !LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) {
                    unavailable = true
                    return
                }
                store.data.profile.lockApp = enabled
            }
        ))
        .accessibilityHint("Face ID, Touch ID или код-пароль устройства")
        .alert("Нужен код-пароль устройства", isPresented: $unavailable) {
            Button("Понятно", role: .cancel) {}
        } message: {
            Text("Настройте код-пароль в системных настройках и повторите попытку.")
        }
    }
}

struct LockGate<Content: View>: View {
    @Environment(\.scenePhase) private var phase
    @Environment(\.screenActive) private var active
    let title: String
    let content: () -> Content
    @State private var ok = false
    @State private var visible = false
    @State private var context: LAContext?
    @State private var problem: String?

    init(title: String, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.content = content
    }

    var body: some View {
        ZStack {
            if ok && active && phase != .background {
                content()
                    .overlay {
                        if phase == .inactive {
                            Color(uiColor: .systemBackground).ignoresSafeArea()
                        }
                    }
                    .accessibilityHidden(phase != .active)
            } else {
                ScrollView {
                    VStack(spacing: 16) {
                        Image(systemName: "lock.fill").font(.largeTitle).accessibilityHidden(true)
                        Text("«\(title)» под защитой").font(.title2.bold())
                        Text(problem ?? "Подтвердите вход с помощью Face ID, Touch ID или кода-пароля устройства.")
                            .foregroundStyle(Pal.muted)
                        Button { auth() } label: { Text("Разблокировать").bigButton() }
                            .disabled(context != nil)
                    }
                    .multilineTextAlignment(.center)
                    .padding(24)
                    .frame(maxWidth: 440)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 40)
                }
                .background(Pal.bg.ignoresSafeArea())
            }
        }
        .onAppear { visible = true; auth() }
        .onDisappear { visible = false; relock() }
        .onChange(of: active) { _, front in
            if front { auth() } else { relock() }
        }
        .onChange(of: phase) { _, next in
            // Системный диалог временно делает сцену inactive. Не перезапускаем его на отмене.
            if next == .background { relock() }
            if next == .active && problem == nil { auth() }
        }
    }

    private func relock() {
        let pending = context
        context = nil
        ok = false
        problem = nil
        pending?.invalidate()
    }

    private func auth() {
        guard visible, active, phase == .active, !ok, context == nil else { return }
        let ctx = LAContext()
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else {
            problem = "Системная проверка недоступна. Настройте код-пароль устройства и нажмите «Разблокировать»."
            return
        }
        problem = nil
        context = ctx
        ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Открыть «\(title)»") { [weak ctx] success, _ in
            DispatchQueue.main.async {
                guard let ctx, context === ctx, visible, active, phase != .background else { return }
                context = nil
                ok = success
                if !success { problem = "Вход не подтверждён. Можно повторить попытку с кодом-паролем устройства." }
            }
        }
    }
}

// MARK: - Данные для экранов-пустышек

extension Calendar {
    static var ru: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.firstWeekday = 2
        c.locale = Locale(identifier: "ru_RU")
        return c
    }
}


/// Основная кнопка: на iOS 26 — цветное Liquid Glass, раньше — плотная заливка. Без двойного фона.
struct AccentGlass<S: Shape>: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var solid
    let color: Color
    let shape: S
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *), !solid {
            content.glassEffect(.regular.tint(color).interactive(), in: shape)
        } else {
            content.background(color, in: shape)
        }
    }
}

/// Нажатие карточки: лёгкое «вдавливание» на 150 мс, одна кривая на всё приложение.
struct PressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .opacity(configuration.isPressed ? 0.9 : 1)
            // Быстро вниз при касании, чуть мягче обратно при отпускании
            .animation(reduceMotion ? nil : (configuration.isPressed ? Motion.press : Motion.curve(0.22)), value: configuration.isPressed)
    }
}
