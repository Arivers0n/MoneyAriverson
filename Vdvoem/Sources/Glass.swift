import SwiftUI
import UIKit

// MARK: - Движение: одна кривая на всё приложение

enum Motion {
    /// Включено «Уменьшение движения» в настройках iPhone: переходы становятся короткими и без пружин.
    static var reduced: Bool { UIAccessibility.isReduceMotionEnabled }

    /// cubic-bezier(0.22, 1, 0.36, 1): быстро стартует, мягко садится.
    static func curve(_ d: Double) -> Animation {
        reduced ? .easeOut(duration: min(d, 0.18)) : .timingCurve(0.22, 1, 0.36, 1, duration: d)
    }
    /// Появление и уход экранов: быстрее 300 мс, иначе частые переходы утомляют.
    static var enter: Animation { curve(0.26) }
    /// Нажатие: мгновенный отклик.
    static var press: Animation { .easeOut(duration: 0.1) }
    /// Обычная пружина: почти без отскока, всегда можно перехватить на лету.
    static var spring: Animation {
        if reduced { return curve(0.2) }
        switch Theme.cardStyle {
        case 5: return .spring(response: 0.42, dampingFraction: 0.58)
        case 3: return .easeOut(duration: 0.12)
        default: return .spring(response: 0.38, dampingFraction: 0.92)
        }
    }
    /// Для движений после жеста (перетаскивание, сброс на место): чуть пружинит, как физический предмет.
    static var bouncy: Animation { reduced ? curve(0.2) : .spring(response: 0.32, dampingFraction: 0.8) }
}

// MARK: - Экономия батареи: анимации стоят, когда их не видно

private struct ScreenActiveKey: EnvironmentKey { static let defaultValue = true }
extension EnvironmentValues {
    /// Экран (вкладка) сейчас на виду. Все вкладки создаются сразу, и скрытые не должны крутить анимации.
    var screenActive: Bool {
        get { self[ScreenActiveKey.self] }
        set { self[ScreenActiveKey.self] = newValue }
    }
}

/// Единый живой флаг для декоративного движения. Изменения системной настройки
/// учитываются сразу, в том числе у вкладок, которые остаются в иерархии.
@propertyWrapper
struct VDMotionActive: DynamicProperty {
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.screenActive) private var active
    @Environment(\.scenePhase) private var phase

    var wrappedValue: Bool { active && phase == .active && !reduced }
}

/// Только для декоративных эффектов, не для часов или таймеров.
/// В покое показываем один и тот же кадр, даже при обновлении родителя.
struct LiveTimeline<Content: View>: View {
    @VDMotionActive private var motionActive
    var fps: Double = 30
    @ViewBuilder let content: (Date) -> Content
    var body: some View {
        let running = motionActive
        TimelineView(.animation(minimumInterval: 1 / max(1, fps), paused: !running)) { tl in
            content(running ? tl.date : Date(timeIntervalSinceReferenceDate: 0))
        }
    }
}

// MARK: - Жидкое стекло iOS 26 (на старых iOS — материал)

private struct VDGlassSurface<S: InsettableShape>: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var solid
    let shape: S
    let tint: Color?
    let interactive: Bool

    @ViewBuilder func body(content: Content) -> some View {
        if solid {
            content.background(Pal.card, in: shape)
                .overlay(shape.strokeBorder(Color.primary.opacity(0.18), lineWidth: 0.6).allowsHitTesting(false))
        } else if #available(iOS 26.0, *) {
            if let tint {
                if interactive { content.glassEffect(.regular.tint(tint).interactive(), in: shape) }
                else { content.glassEffect(.regular.tint(tint), in: shape) }
            } else {
                if interactive { content.glassEffect(.regular.interactive(), in: shape) }
                else { content.glassEffect(.regular, in: shape) }
            }
        } else {
            content.background(.thinMaterial, in: shape)
                .background(shape.fill(tint ?? .clear))
                .overlay(shape.strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5).allowsHitTesting(false))
        }
    }
}

extension View {
    /// Настоящее стекло — только на iOS 26+, материал — на старых iOS, сплошной фон — по системному выбору.
    func glass<S: InsettableShape>(_ shape: S, tint: Color? = nil, interactive: Bool = false) -> some View {
        modifier(VDGlassSurface(shape: shape, tint: tint, interactive: interactive))
    }

    /// Стекло только для плавающих элементов (док, кнопки, подписи поверх контента).
    /// Карточки в прокручиваемом контенте стеклом не делаем: стекло на стекле мутнеет и грузит GPU.
    @ViewBuilder
    func glassCapsule(tint: Color? = nil, interactive: Bool = false) -> some View {
        glass(Capsule(style: .continuous), tint: tint, interactive: interactive)
    }

    /// Нижняя панель сворачивается при прокрутке (iOS 26).
    @ViewBuilder
    func tabBarCollapses() -> some View {
        if #available(iOS 26.0, *) { self.tabBarMinimizeBehavior(.onScrollDown) } else { self }
    }
}

/// Покачивание значков в режиме правки — как на рабочем столе iOS. Считается от времени, поэтому гладкое и без накопления состояния.
struct Jiggle: ViewModifier {
    @VDMotionActive private var motionActive
    let on: Bool
    let seed: Double
    func body(content: Content) -> some View {
        if on && motionActive {
            LiveTimeline { date in
                let t = date.timeIntervalSinceReferenceDate
                content.rotationEffect(.degrees(sin(t * 19 + seed) * 1.7))
                    .offset(y: CGFloat(sin(t * 23 + seed * 1.7)) * 0.6)
            }
        } else {
            content
        }
    }
}

extension View {
    func jiggle(_ on: Bool, seed: Double = 0) -> some View { modifier(Jiggle(on: on, seed: seed)) }
}


// MARK: - Шрифт заголовков навигации

/// Заголовки экранов рисует система, поэтому `.fontDesign` на них не действует: задаём шрифт через внешний вид панели.
enum NavFont {
    static func apply(_ style: DesignStyle) {
        let design: UIFontDescriptor.SystemDesign
        switch style {
        case .rounded: design = .rounded
        case .serif: design = .serif
        case .mono: design = .monospaced
        case .standard: design = .default
        }
        // Keep the text style in the descriptor; a fixed point size loses Dynamic Type.
        func font(_ role: UIFont.TextStyle) -> UIFont {
            let base = UIFont.preferredFont(forTextStyle: role)
            var descriptor = base.fontDescriptor.withDesign(design) ?? base.fontDescriptor
            if role == .largeTitle {
                descriptor = descriptor.withSymbolicTraits(descriptor.symbolicTraits.union(.traitBold)) ?? descriptor
            }
            return UIFont(descriptor: descriptor, size: 0)
        }
        func make(_ transparent: Bool) -> UINavigationBarAppearance {
            let a = UINavigationBarAppearance()
            if transparent {
                a.configureWithTransparentBackground()
            } else {
                if UIAccessibility.isReduceTransparencyEnabled {
                    a.configureWithOpaqueBackground()
                    a.backgroundColor = UIColor(Pal.bg)
                } else {
                    a.configureWithTransparentBackground()
                    a.backgroundEffect = UIBlurEffect(style: .systemUltraThinMaterial)
                }
            }
            // The navigation bar owns fitting, Bold Text and the large-content viewer.
            // At accessibility sizes let UIKit apply its own title metrics.
            if design != .default && !UIApplication.shared.preferredContentSizeCategory.isAccessibilityCategory {
                a.largeTitleTextAttributes = [.font: font(.largeTitle)]
                a.titleTextAttributes = [.font: font(.headline)]
            }
            return a
        }
        // При прокрутке оставляем лёгкое стекло вместо сплошной плашки.
        let standard = make(false), edge = make(true)
        let proxy = UINavigationBar.appearance()
        proxy.standardAppearance = standard
        proxy.compactAppearance = standard
        proxy.scrollEdgeAppearance = edge
        // Уже созданные панели обновляем сразу.
        for scene in UIApplication.shared.connectedScenes {
            guard let ws = scene as? UIWindowScene else { continue }
            for w in ws.windows { refresh(w, standard, edge) }
        }
    }

    private static func refresh(_ v: UIView, _ s: UINavigationBarAppearance, _ e: UINavigationBarAppearance) {
        if let bar = v as? UINavigationBar {
            bar.standardAppearance = s
            bar.compactAppearance = s
            bar.scrollEdgeAppearance = e
        }
        for sub in v.subviews { refresh(sub, s, e) }
    }
}

/// Плавное растворение контента под шапкой или под полем ввода (вместо резкого обреза).
/// Один материал с маской-градиентом: дёшево для GPU, края без полосы.
struct EdgeFade: View {
    enum Side { case top, bottom }
    @Environment(\.accessibilityReduceTransparency) private var solid
    let side: Side
    var body: some View {
        ZStack {
            if !solid { Rectangle().fill(.regularMaterial) }
            Pal.bg.opacity(solid ? 1 : 0.88)
        }
        .mask {
            if solid {
                Rectangle().fill(.black)
            } else {
                LinearGradient(stops: [
                    .init(color: .black, location: 0),
                    .init(color: .black, location: 0.72),
                    .init(color: .black.opacity(0.70), location: 0.88),
                    .init(color: .clear, location: 1)
                ], startPoint: side == .top ? .top : .bottom,
                   endPoint: side == .top ? .bottom : .top)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

extension View {
    /// Шапка поверх прокрутки: контент уходит под неё и растворяется.
    func floatingHeader<H: View>(@ViewBuilder _ header: () -> H) -> some View {
        safeAreaInset(edge: .top, spacing: 0) {
            header().padding(.bottom, 14)
                .background(alignment: .top) { EdgeFade(side: .top).padding(.bottom, -6).ignoresSafeArea(edges: .top) }
        }
    }
    /// Панель ввода поверх прокрутки: сообщения уходят под неё и растворяются.
    func floatingFooter<F: View>(@ViewBuilder _ footer: () -> F) -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) {
            footer().padding(.top, 10)
                .background(alignment: .bottom) { EdgeFade(side: .bottom).padding(.top, -6).ignoresSafeArea(edges: .bottom) }
        }
    }
}

/// Отдельный стеклянный слой для собственной шапки «Сегодня».
/// Отступ резервирует место для кнопок только в начале прокрутки.
private struct VDScrollHeader<Header: View>: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let visible: Bool
    let header: () -> Header

    @ViewBuilder func body(content: Content) -> some View {
        if visible {
            content.safeAreaInset(edge: .top, spacing: 0) {
                header()
                    .padding(.bottom, 12)
                    .background(alignment: .top) {
                        if reduceTransparency {
                            Pal.bg.ignoresSafeArea(edges: .top)
                        } else {
                            Rectangle().fill(.ultraThinMaterial)
                                .mask(LinearGradient(stops: [
                                    .init(color: .black, location: 0),
                                    .init(color: .black, location: 0.30),
                                    .init(color: .black.opacity(0.65), location: 0.64),
                                    .init(color: .clear, location: 1)
                                ], startPoint: .top, endPoint: .bottom))
                                .ignoresSafeArea(edges: .top)
                        }
                    }
            }
        } else {
            content
        }
    }
}

extension View {
    func vdScrollHeader<H: View>(visible: Bool, @ViewBuilder header: @escaping () -> H) -> some View {
        modifier(VDScrollHeader(visible: visible, header: header))
    }
}

/// Мягкий верхний край на iOS 26: содержимое уходит под шапку плавно, без полосы с резкой границей.
struct SoftTopEdge: ViewModifier {
    var hardTopEdge = false
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.scrollEdgeEffectHidden(true, for: .bottom).scrollEdgeEffectStyle(hardTopEdge ? .hard : .soft, for: .top)
        } else {
            content
        }
    }
}
