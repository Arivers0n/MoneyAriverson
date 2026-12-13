import Foundation

// sRGB без UIKit: одни вычисления в приложении и в проверке матрицы тем.
// Пересчитываем только цвет надписи. Выбранные человеком заливки и значения в профиле неизменны.
struct VDAdaptivePalette {
    struct RGB: Equatable {
        let r, g, b: Double

        init(_ r: Double, _ g: Double, _ b: Double) {
            func unit(_ x: Double) -> Double { x.isFinite ? min(1, max(0, x)) : 0 }
            self.r = unit(r)
            self.g = unit(g)
            self.b = unit(b)
        }

        static let black = RGB(0, 0, 0)
        static let white = RGB(1, 1, 1)

        var luminance: Double {
            func linear(_ v: Double) -> Double {
                v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
        }

        func mixed(with color: RGB, by amount: Double) -> RGB {
            let t = min(1, max(0, amount))
            return RGB(r + (color.r - r) * t, g + (color.g - g) * t, b + (color.b - b) * t)
        }

        /// Поканальная граница для всех точек градиента, а не только его центра.
        fileprivate func envelope(with other: RGB, dark: Bool) -> RGB {
            func bound(_ a: Double, _ b: Double) -> Double { dark ? max(a, b) : min(a, b) }
            return RGB(bound(r, other.r), bound(g, other.g), bound(b, other.b))
        }
    }

    let ink, ink2, muted, faint: RGB
    let meText, partnerText, meWash, partnerWash: RGB
    let dark: Bool
    private let surface: Double

    init(dark: Bool, bg: RGB, top: RGB, card: RGB, field: RGB, topDark: RGB,
         me: RGB, partner: RGB, bgStyle: Int, pattern: Int) {
        self.dark = dark
        let inverse: RGB = dark ? .white : .black
        let a = bg.mixed(with: me, by: dark ? 0.22 : 0.18)
        let b = bg.mixed(with: partner, by: dark ? 0.22 : 0.18)
        meWash = a
        partnerWash = b

        // Худшая точка фона, в том числе при наложении всех ореолов, зерна и узора.
        var backdrop = bg.envelope(with: top, dark: dark)
        if bgStyle == 1 || bgStyle == 3 || bgStyle == 5 {
            let strength = dark ? 0.22 : 0.30
            func layer(_ color: RGB, _ amount: Double) {
                let bound = backdrop.envelope(with: color, dark: dark)
                backdrop = backdrop.mixed(with: bound, by: amount * strength)
            }
            layer(a, 1)
            layer(b, 0.8)
            if bgStyle == 5 {
                layer(b, 1)
                layer(a, 0.7)
            }
        }
        if bgStyle == 3 || bgStyle == 4 {
            let grain = (bgStyle == 3 ? 0.22 : 0.16) * (dark ? 0.25 : 0.26)
            backdrop = backdrop.mixed(with: inverse, by: grain)
        }
        if pattern != 0 { backdrop = backdrop.mixed(with: inverse, by: 0.03) }

        // Резерв под стекло и подписи на тонированной подложке: светлый текст на самом
        // светлом тёмном фоне и наоборот. Система может менять блики, они сюда не входят.
        let glass = card.mixed(with: inverse, by: 0.16)
        let surfaces = [backdrop, card, field, glass, glass.mixed(with: a, by: 0.12),
                        card.mixed(with: me, by: dark ? 0.24 : 0.14),
                        card.mixed(with: partner, by: dark ? 0.24 : 0.14)]
        let limit = surfaces.reduce(dark ? 0.0 : 1.0) { previous, value in
            dark ? max(previous, value.luminance) : min(previous, value.luminance)
        }
        surface = limit

        // Слегка окрашенные нейтральные тона поддерживают оттенок темы, не копируя акцент.
        let average = (topDark.r + topDark.g + topDark.b) / 3
        func neutral(_ gray: Double, _ ratio: Double) -> RGB {
            let seed = RGB(gray + (topDark.r - average) * 0.23,
                           gray + (topDark.g - average) * 0.23,
                           gray + (topDark.b - average) * 0.23)
            return Self.fit(seed, dark: dark, surface: limit, ratio: ratio)
        }
        ink = neutral(dark ? 0.97 : 0.09, 7)
        ink2 = neutral(dark ? 0.85 : 0.21, 6.25)
        muted = neutral(dark ? 0.71 : 0.32, 5.45)
        faint = neutral(dark ? 0.60 : 0.40, 4.65)
        meText = Self.fit(me, dark: dark, surface: limit, ratio: 4.8)
        partnerText = Self.fit(partner, dark: dark, surface: limit, ratio: 4.8)
    }

    func readable(_ seed: RGB) -> RGB {
        Self.fit(seed, dark: dark, surface: surface, ratio: 4.8)
    }

    /// Минимальная правка в сторону белого/чёрного сохраняет исходный hue и не красит серый.
    /// 11 шагов дают точность лучше одного уровня 8-битного канала.
    private static func fit(_ seed: RGB, dark: Bool, surface: Double, ratio: Double) -> RGB {
        let threshold = (surface + 0.05) * (dark ? ratio : 1 / ratio) - 0.05
        func enough(_ c: RGB) -> Bool { dark ? c.luminance >= threshold : c.luminance <= threshold }
        guard !enough(seed) else { return seed }
        let target: RGB = dark ? .white : .black
        var low = 0.0, high = 1.0
        for _ in 0..<11 {
            let t = (low + high) / 2
            if enough(seed.mixed(with: target, by: t)) { high = t } else { low = t }
        }
        return seed.mixed(with: target, by: high)
    }
}
