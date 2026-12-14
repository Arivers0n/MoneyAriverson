import SwiftUI
import UIKit

// MARK: - Общие семантические цвета

private extension VDAdaptivePalette.RGB {
    init(_ color: Color) {
        let c = HSB.rgba(color)
        self.init(Double(c.0), Double(c.1), Double(c.2))
    }

    var color: Color { Color(.sRGB, red: r, green: g, blue: b, opacity: 1) }
}

/// Оба режима готовятся вместе: «Авто» меняет цвета без повторного выбора темы или записи в профиль.
private struct VDInkSet {
    let light, dark: VDAdaptivePalette
    let ink, ink2, muted, faint, meText, partnerText, meWash, partnerWash: Color

    init(theme: ThemeDef, me: Color, partner: Color, bgStyle: Int, pattern: Int) {
        typealias RGB = VDAdaptivePalette.RGB
        let first = RGB(me), second = RGB(partner)
        let shade = RGB(Color(hex: theme.topD))
        func resolve(_ d: Bool) -> VDAdaptivePalette {
            VDAdaptivePalette(
                dark: d, bg: RGB(Color(hex: d ? theme.bgD : theme.bgL)),
                top: d ? shade : RGB(Color(hex: theme.topL)),
                card: RGB(Color(hex: d ? theme.cardD : theme.cardL)),
                field: RGB(Color(hex: d ? theme.fieldD : theme.fieldL)),
                topDark: shade, me: first, partner: second, bgStyle: bgStyle, pattern: pattern
            )
        }
        let day = resolve(false), night = resolve(true)
        light = day
        dark = night
        func adaptive(_ key: KeyPath<VDAdaptivePalette, RGB>) -> Color {
            Color(light: day[keyPath: key].color, dark: night[keyPath: key].color)
        }
        ink = adaptive(\.ink)
        ink2 = adaptive(\.ink2)
        muted = adaptive(\.muted)
        faint = adaptive(\.faint)
        meText = adaptive(\.meText)
        partnerText = adaptive(\.partnerText)
        meWash = adaptive(\.meWash)
        partnerWash = adaptive(\.partnerWash)
    }
}

/// Единственная запись: смена шрифта, радиуса, текста или кадр анимации не пересчитывают палитры.
private final class VDInkCache {
    static let shared = VDInkCache()
    private struct Key: Equatable {
        let themeID: String
        let me, partner: Color
        let bgStyle, pattern: Int
    }
    private let lock = NSLock()
    private var last: (Key, VDInkSet)?

    func resolve(me: Color = Theme.accent, partner: Color = Theme.accent2) -> VDInkSet {
        let theme = Theme.current
        let key = Key(themeID: theme.id, me: me, partner: partner,
                      bgStyle: Theme.bgStyle, pattern: Theme.bgPattern)
        lock.lock()
        defer { lock.unlock() }
        if let last, last.0 == key { return last.1 }
        let result = VDInkSet(theme: theme, me: me, partner: partner, bgStyle: key.bgStyle, pattern: key.pattern)
        last = (key, result)
        return result
    }
}

extension Pal {
    static var ink: Color { VDInkCache.shared.resolve().ink }
    static var ink2: Color { VDInkCache.shared.resolve().ink2 }
    static var muted: Color { VDInkCache.shared.resolve().muted }
    static var faint: Color { VDInkCache.shared.resolve().faint }
    static var meText: Color { VDInkCache.shared.resolve().meText }
    static var partnerText: Color { VDInkCache.shared.resolve().partnerText }
    static var meWash: Color { VDInkCache.shared.resolve().meWash }
    static var partnerWash: Color { VDInkCache.shared.resolve().partnerWash }

    // Feedback colors need the same foreground correction as both partners' tints.
    // Convert a fixed sRGB seed in both modes so Auto also updates on a scheme change.
    static func textColor(_ seed: Color) -> Color {
        let tones = VDInkCache.shared.resolve()
        let rgb = VDAdaptivePalette.RGB(seed)
        return Color(light: tones.light.readable(rgb).color, dark: tones.dark.readable(rgb).color)
    }

    static var warning: Color { textColor(Color(hex: "E87910")) }
    static var overdue: Color { textColor(Color(hex: "D73948")) }
    static var positive: Color { textColor(Color(hex: "198258")) }
}

// MARK: - Палитра экрана «Сегодня»
// Все варианты экрана берут цвета отсюда: фон, карточки, текст и акценты выводятся из выбранной темы,
// светлого/тёмного режима и цветов пары. Поэтому любой вариант выглядит родным в любой теме.

struct TodayPalette {
    let dark: Bool
    /// Фон экрана, тон верха, карточка, поле ввода — как в теме.
    let bg, top, card, field: Color
    /// Насыщенный тёмный тон темы (верх тёмного режима): сцена, занавес, ночь.
    let deep: Color
    /// Бумага: записки, полоски, билеты.
    let paper: Color
    /// Текст: главный, обычный, приглушённый, совсем тихий; линии-разделители.
    let ink, ink2, muted, faint, line: Color
    /// Тёмный текст темы — для того, что всегда лежит на светлом (фотобумага, магниты).
    let inkOnLight: Color
    /// Цвета пары и их версии, которые читаются как текст на фоне темы.
    let me, partner, meText, partnerText: Color
    /// Тень в оттенке темы.
    let shadow: Color
    let hue: CGFloat

    init(scheme: ColorScheme, me: Color, partner: Color) {
        let t = Theme.current
        let d = scheme == .dark
        dark = d
        bg = Color(hex: d ? t.bgD : t.bgL)
        top = Color(hex: d ? t.topD : t.topL)
        card = Color(hex: d ? t.cardD : t.cardL)
        field = Color(hex: d ? t.fieldD : t.fieldL)
        deep = Color(hex: t.topD)
        paper = d ? Color(hex: t.fieldD) : Color(hex: t.cardL)

        // Оттенок темы берём из насыщенного верха тёмного режима: там цвет темы выражен сильнее всего.
        let h = HSB(Color(hex: t.topD)).h
        hue = h
        let tones = VDInkCache.shared.resolve(me: me, partner: partner)
        let resolved = d ? tones.dark : tones.light
        ink = resolved.ink.color
        ink2 = resolved.ink2.color
        muted = resolved.muted.color
        faint = resolved.faint.color
        line = (d ? Color.white : Color(hue: h, saturation: 0.5, brightness: 0.2)).opacity(d ? 0.12 : 0.10)
        inkOnLight = Color(hue: h, saturation: 0.42, brightness: 0.16)

        self.me = me
        self.partner = partner
        meText = resolved.meText.color
        partnerText = resolved.partnerText.color
        shadow = d ? Color.black.opacity(0.42) : Color(hue: h, saturation: 0.55, brightness: 0.25).opacity(0.13)
    }

    /// Цвет пары, который читается как текст: на светлом — темнее, на тёмном — светлее.
    static func readable(_ c: Color, dark: Bool) -> Color {
        let tones = VDInkCache.shared.resolve()
        return (dark ? tones.dark : tones.light).readable(VDAdaptivePalette.RGB(c)).color
    }

    /// Для непрозрачных заливок используем общий контрастный цвет текста.
    func text(on c: Color) -> Color { c.onAccent }

    /// Мягкая заливка цветом поверх фона (для пятен, островов, записок).
    func wash(_ c: Color, _ amount: Double) -> Color { HSB.mix(dark ? bg : .white, c, amount) }

    @MainActor static func make(_ store: Store, _ scheme: ColorScheme) -> TodayPalette {
        TodayPalette(scheme: scheme, me: store.meColor, partner: store.partnerColor)
    }
}

/// Разбор цвета на тон/насыщенность/яркость и простые смеси.
struct HSB {
    let h, s, b: CGFloat
    init(_ c: Color) {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(c).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        self.h = h; self.s = s; self.b = b
    }

    static func rgba(_ c: Color) -> (CGFloat, CGFloat, CGFloat, CGFloat) {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(c).getRed(&r, green: &g, blue: &b, alpha: &a)
        return (r, g, b, a)
    }

    /// Смесь двух цветов: t = 0 — первый, t = 1 — второй.
    static func mix(_ a: Color, _ b: Color, _ t: Double) -> Color {
        let x = rgba(a), y = rgba(b)
        let k = CGFloat(min(1, max(0, t)))
        return Color(.sRGB, red: Double(x.0 + (y.0 - x.0) * k), green: Double(x.1 + (y.1 - x.1) * k),
                     blue: Double(x.2 + (y.2 - x.2) * k), opacity: 1)
    }

    static func luminance(_ c: Color) -> Double {
        VDAdaptivePalette.RGB(c).luminance
    }
}

private struct TodayPaletteKey: EnvironmentKey {
    static let defaultValue = TodayPalette(scheme: .light, me: Color(hex: "0593C6"), partner: Color(hex: "DB3996"))
}

extension EnvironmentValues {
    var todayPalette: TodayPalette {
        get { self[TodayPaletteKey.self] }
        set { self[TodayPaletteKey.self] = newValue }
    }
}

/// Кнопка-капсула экрана «Сегодня»: заливка + подобранный к ней цвет текста.
struct TodayPill: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let title: String
    var symbol: String? = nil
    let fill: Color
    let text: Color
    var height: CGFloat = 48
    var font: Font = .body.weight(.semibold)
    var body: some View {
        HStack(spacing: 7) {
            if let symbol { Image(systemName: symbol) }
            Text(title)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                .minimumScaleFactor(dynamicTypeSize.isAccessibilitySize ? 1 : 0.9)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(font).foregroundStyle(text)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: max(44, height))
        .background(fill, in: RoundedRectangle(cornerRadius: max(44, height) / 2, style: .continuous))
        .background(Pal.card, in: RoundedRectangle(cornerRadius: max(44, height) / 2, style: .continuous))
    }
}
