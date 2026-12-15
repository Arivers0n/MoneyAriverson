import SwiftUI

// MARK: - Пресеты тем

struct ThemeDef: Identifiable, Hashable {
    let id: String
    let title: String
    let bgL: String, bgD: String
    let topL: String, topD: String
    let cardL: String, cardD: String
    let fieldL: String, fieldD: String

    static let all: [ThemeDef] = [
        // Лагуна: небесно-голубой и ярко-розовый
        ThemeDef(id: "lagoon", title: "Лагуна", bgL: "EEF6FA", bgD: "0A141B", topL: "BFE3F2", topD: "0E3A52",
                 cardL: "FFFFFF", cardD: "111D26", fieldL: "DFEDF4", fieldD: "1A2B38"),

        // Малахит: тёмная хвоя, светлая мята и коралл
        ThemeDef(id: "malachite", title: "Малахит", bgL: "F2F6F2", bgD: "08140F", topL: "CDE6DA", topD: "0F3A2B",
                 cardL: "FFFFFF", cardD: "0F1D17", fieldL: "E2ECE6", fieldD: "182B22"),
        // Янтарь: тёплый мёд на тёмном дереве и бирюза
        ThemeDef(id: "amber", title: "Янтарь", bgL: "FAF3E6", bgD: "14100A", topL: "F3DDB0", topD: "3A2A10",
                 cardL: "FFFDF8", cardD: "1E1810", fieldL: "F0E6D2", fieldD: "2B2318"),
        // Вишня: винный, вишнёвый и мята
        ThemeDef(id: "cherry", title: "Вишня", bgL: "FBF1F3", bgD: "16080E", topL: "F5CCD6", topD: "4A1328",
                 cardL: "FFFFFF", cardD: "230F17", fieldL: "F4E2E7", fieldD: "351A24"),

        // Закат: персиковое небо и сиреневая тень
        ThemeDef(id: "sunset", title: "Закат", bgL: "FDF3EE", bgD: "1A0E10", topL: "FAD3C4", topD: "4A1D25",
                 cardL: "FFFFFF", cardD: "26151A", fieldL: "F7E4DC", fieldD: "36212A"),
        // Сирень: лавандовая дымка
        ThemeDef(id: "lilac", title: "Сирень", bgL: "F6F2FC", bgD: "120C1E", topL: "E0D3F7", topD: "2E1A5C",
                 cardL: "FFFFFF", cardD: "1B1430", fieldL: "EBE3F7", fieldD: "2A2048"),
        // Океан: морская бирюза
        ThemeDef(id: "ocean", title: "Океан", bgL: "EDF7F7", bgD: "06161A", topL: "BDE6E8", topD: "0B4650",
                 cardL: "FFFFFF", cardD: "0C2229", fieldL: "DCEEEF", fieldD: "143239"),
        // Космос: глубокий фиолетовый, всегда тёмная
        ThemeDef(id: "cosmos", title: "Космос", bgL: "EFEDFA", bgD: "0C0A1F", topL: "D4CCF5", topD: "2A1B6B",
                 cardL: "FFFFFF", cardD: "15122E", fieldL: "E2DEF5", fieldD: "211C42"),
        // Эспрессо: тёмный шоколад и карамель, всегда тёмная
        ThemeDef(id: "espresso", title: "Эспрессо", bgL: "F7F1EB", bgD: "120D0A", topL: "E6D3C0", topD: "3B2618",
                 cardL: "FFFDFB", cardD: "1C1511", fieldL: "EDE2D6", fieldD: "2A201A"),
        // Роза: нежно-розовый и лазурь
        ThemeDef(id: "rose", title: "Роза", bgL: "FDF0F5", bgD: "1A0A12", topL: "F9CFE0", topD: "52153A",
                 cardL: "FFFFFF", cardD: "26121C", fieldL: "F7DFEA", fieldD: "38202D"),
        // Фисташка: свежая зелень
        ThemeDef(id: "pistachio", title: "Фисташка", bgL: "F5F8EC", bgD: "0E1408", topL: "DDEBBE", topD: "2E4410",
                 cardL: "FFFFFF", cardD: "172010", fieldL: "E7EED3", fieldD: "232F18"),
        // «Миры»: у каждой свои карточки, фон, шрифт и пружина
        ThemeDef(id: "paper", title: "Бумага", bgL: "FAF4E8", bgD: "16120D", topL: "F1E3C8", topD: "2E2416", cardL: "FFFCF4", cardD: "211B14", fieldL: "F0E7D3", fieldD: "2C241A"),
        ThemeDef(id: "toy", title: "Игривый", bgL: "FFF3FA", bgD: "1B0F1F", topL: "FFD3EC", topD: "4A1B49", cardL: "FFFFFF", cardD: "2A1630", fieldL: "FFE3F2", fieldD: "3A2142"),
        ThemeDef(id: "retro", title: "Ретро", bgL: "F1EDD6", bgD: "0F130F", topL: "E4DEB8", topD: "1E2A1E", cardL: "FBF8E8", cardD: "182018", fieldL: "E6E1C5", fieldD: "223022"),
        ThemeDef(id: "grainient", title: "Зернистый", bgL: "F6F1FA", bgD: "0E0B16", topL: "E7D9F8", topD: "2A1650", cardL: "FFFFFF", cardD: "1B1626", fieldL: "EEE6F8", fieldD: "2A2140"),
        // Новые: шёлковая сетка, неон, мокко
        ThemeDef(id: "aurora", title: "Сияние", bgL: "EEF8F4", bgD: "070F14", topL: "C6F0E2", topD: "0B3A3F", cardL: "FFFFFF", cardD: "0D1B21", fieldL: "DDF0EA", fieldD: "15303A"),
        ThemeDef(id: "neon", title: "Неон", bgL: "F3F0FA", bgD: "07060F", topL: "DCD2F7", topD: "1E0F3F", cardL: "FFFFFF", cardD: "100D1E", fieldL: "E6E0F5", fieldD: "1B1633"),
        ThemeDef(id: "mocha", title: "Мокко", bgL: "F6EEE8", bgD: "130E0C", topL: "EBD3C4", topD: "3A241C", cardL: "FFFBF8", cardD: "1E1613", fieldL: "EEDFD4", fieldD: "2B201B"),
    ]

    static func find(_ id: String) -> ThemeDef { all.first { $0.id == id } ?? all[0] }
}

enum Theme {
    /// Текущая тема и стили. Обновляются хранилищем при каждой смене.
    static var current = ThemeDef.all[0]   // Лагуна
    static var bgStyle = 0
    static var cardStyle = 0
    static var bgPattern = 0
    /// Текущее скругление (px). Обновляется хранилищем, в том числе во время движения слайдера.
    static var radius: CGFloat = 20
    /// Любое «жёсткое» скругление в коде умножается на этот масштаб: слайдер двигает все углы разом.
    static func r(_ base: CGFloat) -> CGFloat { max(0, base * radius / 22) }
    static var accent = Color(hex: "0593C6")
    static var accent2 = Color(hex: "DB3996")
}

enum Pal {
    static var bg: Color { Color(light: Color(hex: Theme.current.bgL), dark: Color(hex: Theme.current.bgD)) }
    static var top: Color { Color(light: Color(hex: Theme.current.topL), dark: Color(hex: Theme.current.topD)) }
    static var card: Color { Color(light: Color(hex: Theme.current.cardL), dark: Color(hex: Theme.current.cardD)) }
    static var field: Color { Color(light: Color(hex: Theme.current.fieldL), dark: Color(hex: Theme.current.fieldD)) }
}

/// Фон экрана: тон верха в оттенке темы; по желанию — медленная «аврора».
struct ThemeBackground: View {
    @EnvironmentObject private var store: Store     // перерисовка при смене темы без пересоздания экрана
    @Environment(\.colorScheme) private var scheme
    /// Живая «аврора» рисуется только на одном общем фоне приложения; на экранах — спокойная картинка без анимации.
    var animated = false

    var body: some View {
        ZStack {
            // Смена темы/узора — плавное растворение, без мигания
            ZStack {
                Pal.bg
                if Theme.bgStyle != 2 {
                    // Тон верха: один оттенок темы, плавно уходящий в фон
                    GeometryReader { g in
                        LinearGradient(colors: [Pal.top, Pal.top.opacity(0)], startPoint: .top, endPoint: .bottom)
                            .frame(height: g.size.height * 0.5)
                    }
                    if Theme.bgStyle == 1 || Theme.bgStyle == 3 || Theme.bgStyle == 5 {
                        if Motion.reduced || !animated {
                            blobs(t: 0)
                        } else {
                            LiveTimeline(fps: 15) { d in blobs(t: d.timeIntervalSinceReferenceDate) }
                        }
                    }
                }
            }
            .id(store.p.themeID)
            .transition(.opacity)
            if Theme.bgStyle == 3 || Theme.bgStyle == 4 {
                GrainOverlay(strength: Theme.bgStyle == 3 ? 0.22 : 0.16).allowsHitTesting(false)
            }
            PatternOverlay(kind: store.p.bgPattern)
                .id(store.p.bgPattern)
                .transition(.opacity)
        }
        .ignoresSafeArea()
    }

    /// «Аврора» — по выбору: два мягких пятна одной пары цветов, без яркости и без фона-радуги.
    private func blobs(t: Double) -> some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            let a = scheme == .dark ? 0.22 : 0.30
            ZStack {
                RadialGradient(colors: [Pal.meWash.opacity(a), Pal.meWash.opacity(0)], center: .center, startRadius: 0, endRadius: w * 0.62)
                    .frame(width: w * 1.3, height: w * 1.3).offset(x: -w * 0.35 + CGFloat(sin(t / 5)) * 40, y: -h * 0.32 + CGFloat(cos(t / 6)) * 30)
                RadialGradient(colors: [Pal.partnerWash.opacity(a * 0.8), Pal.partnerWash.opacity(0)], center: .center, startRadius: 0, endRadius: w * 0.6)
                    .frame(width: w * 1.2, height: w * 1.2).offset(x: w * 0.4 + CGFloat(cos(t / 7)) * 40, y: h * 0.05 + CGFloat(sin(t / 4)) * 40)
            if Theme.bgStyle == 5 {
                RadialGradient(colors: [Pal.partnerWash.opacity(a), Pal.partnerWash.opacity(0)], center: .center, startRadius: 0, endRadius: w * 0.55)
                    .frame(width: w * 1.1, height: w * 1.1).offset(x: -w * 0.3 + CGFloat(cos(t / 8)) * 60, y: h * 0.38 + CGFloat(sin(t / 7)) * 50)
                RadialGradient(colors: [Pal.meWash.opacity(a * 0.7), Pal.meWash.opacity(0)], center: .center, startRadius: 0, endRadius: w * 0.5)
                    .frame(width: w, height: w).offset(x: w * 0.35 + CGFloat(sin(t / 9)) * 50, y: h * 0.3 + CGFloat(cos(t / 6)) * 40)
            }
            }
            .frame(width: w, height: h)
        }
    }
}

/// Зерно поверх фона: плитка случайного шума 128×128, смешивается с фоном.
struct GrainOverlay: View {
    @Environment(\.colorScheme) private var scheme
    var strength: Double
    private static let tile: UIImage = {
        let n = 128
        var px = [UInt8](repeating: 0, count: n * n * 4)
        for i in 0..<(n * n) { let v = UInt8.random(in: 0...255); px[i*4] = v; px[i*4+1] = v; px[i*4+2] = v; px[i*4+3] = 255 }
        let cs = CGColorSpaceCreateDeviceRGB()
        return px.withUnsafeMutableBytes { raw -> UIImage in
            guard let ctx = CGContext(data: raw.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                                      space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
                  let image = ctx.makeImage() else { return UIImage() }
            return UIImage(cgImage: image)
        }
    }()
    var body: some View {
        Image(uiImage: Self.tile).resizable(resizingMode: .tile)
            .blendMode(scheme == .dark ? .screen : .multiply)
            .opacity(strength * (scheme == .dark ? 0.25 : 0.26))
            .ignoresSafeArea()
    }
}

// MARK: - Обои чата

enum WallPattern { case none, dots, hearts, grid, waves, stars }

struct WallpaperDef: Identifiable, Hashable {
    let id: String
    let title: String
    let lightA: String, lightB: String
    let darkA: String, darkB: String
    let pattern: WallPattern

    static let all: [WallpaperDef] = [
        WallpaperDef(id: "none", title: "Без обоев", lightA: "F4F3F0", lightB: "F4F3F0", darkA: "0D0E12", darkB: "0D0E12", pattern: .none),
        WallpaperDef(id: "dots", title: "Точки", lightA: "F1EEFB", lightB: "E4E9FB", darkA: "14131F", darkB: "0F1424", pattern: .dots),
        WallpaperDef(id: "hearts", title: "Сердечки", lightA: "FDEFF3", lightB: "FBE0EA", darkA: "21121A", darkB: "2D1523", pattern: .hearts),
        WallpaperDef(id: "grid", title: "Клетка", lightA: "EEF5F2", lightB: "E3EFEA", darkA: "0F1A17", darkB: "0B1411", pattern: .grid),
        WallpaperDef(id: "waves", title: "Волны", lightA: "E7F2FB", lightB: "D3E8F8", darkA: "0C1824", darkB: "0A2036", pattern: .waves),
        WallpaperDef(id: "stars", title: "Звёзды", lightA: "EDE9FB", lightB: "DAD2F5", darkA: "0E0C1E", darkB: "1A1440", pattern: .stars),
        WallpaperDef(id: "sunset", title: "Закат", lightA: "FFE9DC", lightB: "FBD3DF", darkA: "2A1620", darkB: "3A1A33", pattern: .none),
        WallpaperDef(id: "forest", title: "Лес", lightA: "E6F3E4", lightB: "CFE8CD", darkA: "0E1A12", darkB: "10261A", pattern: .dots)
    ]

    static func find(_ id: String) -> WallpaperDef { all.first { $0.id == id } ?? all[0] }
}

struct WallpaperView: View {
    let id: String
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let w = WallpaperDef.find(id)
        let dark = scheme == .dark
        if id == "none" || w.id == "none" {
            // Без обоев — фон самой темы, чтобы чат не выбивался из экрана.
            ThemeBackground()
        } else { paper(w, dark: dark) }
    }

    @ViewBuilder private func paper(_ w: WallpaperDef, dark: Bool) -> some View {
        let a = Color(hex: dark ? w.darkA : w.lightA)
        let b = Color(hex: dark ? w.darkB : w.lightB)
        ZStack {
            LinearGradient(colors: [a, b], startPoint: .top, endPoint: .bottom)
            if w.pattern != .none {
                WallCanvas(pattern: w.pattern).equatable()
                    .allowsHitTesting(false)
            }
        }
        .ignoresSafeArea()
    }

}

/// Узор обоев. Equatable: рисуется один раз и не перерисовывается при каждом обновлении экрана.
struct WallCanvas: View, Equatable {
    let pattern: WallPattern
    var body: some View {
        Canvas { ctx, size in Self.draw(pattern, ctx: &ctx, size: size) }
            .drawingGroup()
    }

    private static func draw(_ p: WallPattern, ctx: inout GraphicsContext, size: CGSize) {
        let ink = Color.primary
        switch p {
        case .none: break
        case .dots:
            var y: CGFloat = 14
            while y < size.height {
                var x: CGFloat = 14
                while x < size.width {
                    ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 3, height: 3)), with: .color(ink.opacity(0.05)))
                    x += 28
                }
                y += 28
            }
        case .hearts:
            var row = 0
            var y: CGFloat = 20
            while y < size.height {
                var x: CGFloat = row % 2 == 0 ? 16 : 40
                while x < size.width {
                    ctx.draw(Text("♥").font(.system(size: 15)).foregroundStyle(ink.opacity(0.05)), at: CGPoint(x: x, y: y))
                    x += 48
                }
                y += 34
                row += 1
            }
        case .grid:
            var x: CGFloat = 0
            while x < size.width {
                ctx.stroke(Path { $0.move(to: CGPoint(x: x, y: 0)); $0.addLine(to: CGPoint(x: x, y: size.height)) },
                           with: .color(ink.opacity(0.05)), lineWidth: 1)
                x += 30
            }
            var y: CGFloat = 0
            while y < size.height {
                ctx.stroke(Path { $0.move(to: CGPoint(x: 0, y: y)); $0.addLine(to: CGPoint(x: size.width, y: y)) },
                           with: .color(ink.opacity(0.05)), lineWidth: 1)
                y += 30
            }
        case .waves:
            var y: CGFloat = 30
            while y < size.height {
                var path = Path()
                path.move(to: CGPoint(x: 0, y: y))
                var x: CGFloat = 0
                while x <= size.width {
                    path.addLine(to: CGPoint(x: x, y: y + sin(x / 22) * 6))
                    x += 4
                }
                ctx.stroke(path, with: .color(ink.opacity(0.05)), lineWidth: 1)
                y += 36
            }
        case .stars:
            var row = 0
            var y: CGFloat = 18
            while y < size.height {
                var x: CGFloat = row % 2 == 0 ? 14 : 44
                while x < size.width {
                    ctx.draw(Text("✦").font(.system(size: 11)).foregroundStyle(ink.opacity(0.05)), at: CGPoint(x: x, y: y))
                    x += 56
                }
                y += 40
                row += 1
            }
        }
    }
}

// MARK: - Значки приложения

struct AppIconDef: Identifiable, Hashable {
    let id: String            // имя набора значков; пусто — основной
    let title: String
    let a: String             // фон: сверху-слева
    let b: String             // фон: снизу-справа
    var pair: (String, String)? = nil    // цветные круги на светлом фоне (у остальных круги — белое стекло)

    static func == (l: AppIconDef, r: AppIconDef) -> Bool { l.id == r.id }
    func hash(into h: inout Hasher) { h.combine(id) }

    /// Те же значки, что рисует Vdvoem/tools/make_icons.py. Названия совпадают с темами приложения.
    static let all: [AppIconDef] = [
        AppIconDef(id: "", title: "Лагуна", a: "8FDDF5", b: "0889BF"),
        AppIconDef(id: "AppIcon-Night", title: "Полночь", a: "24398A", b: "060A22"),
        AppIconDef(id: "AppIcon-Indigo", title: "Индиго", a: "7B88FF", b: "2328A0"),
        AppIconDef(id: "AppIcon-Mint", title: "Малахит", a: "4FD9B3", b: "0A5F49"),
        AppIconDef(id: "AppIcon-Gold", title: "Янтарь", a: "FFD98A", b: "D4771F"),
        AppIconDef(id: "AppIcon-Berry", title: "Вишня", a: "FF86A6", b: "A81E4B"),
        AppIconDef(id: "AppIcon-Sunset", title: "Закат", a: "FFCDA3", b: "7C5CE0"),
        AppIconDef(id: "AppIcon-Lavender", title: "Сирень", a: "E0D2FF", b: "7240D6"),
        AppIconDef(id: "AppIcon-Aurora", title: "Аврора", a: "6EE7B7", b: "6D3FE0"),
        AppIconDef(id: "AppIcon-Mono", title: "Графит", a: "646B7A", b: "15181F"),
        AppIconDef(id: "AppIcon-Ink", title: "Тушь", a: "26262C", b: "000000"),
        AppIconDef(id: "AppIcon-Neon", title: "Неон", a: "5B22B8", b: "07060F"),
        AppIconDef(id: "AppIcon-Mocha", title: "Мокко", a: "E3B08A", b: "4A2A1E"),
        AppIconDef(id: "AppIcon-Toy", title: "Игривый", a: "FFB8DE", b: "7E74FF"),
        AppIconDef(id: "AppIcon-Paper", title: "Бумага", a: "FAF4E8", b: "E8D9B8", pair: ("B5533C", "4F7A5A")),
        AppIconDef(id: "AppIcon-Pearl", title: "Жемчуг", a: "FBFAF7", b: "E2DED7", pair: ("E4456F", "0593C6"))
    ]
}

// MARK: - Экран «Оформление»

/// Long names and large type don't belong in an unscrollable segmented control.
struct AppearanceChoiceStyle: ViewModifier {
    @Environment(\.dynamicTypeSize) private var type
    private let longLabels: Bool

    init(longLabels: Bool = false) { self.longLabels = longLabels }

    @ViewBuilder func body(content: Content) -> some View {
        if longLabels || type >= .xLarge { content.pickerStyle(.menu) }
        else { content.pickerStyle(.segmented) }
    }
}

/// У мелких подписей один источник режима для текста и непрозрачного фона.
/// Выбор выделяется полем темы, обводкой и галочкой, без инверсии букв.
struct VDTileCaptionColors {
    let ink: Color
    let card: Color
    let field: Color

    init(theme: ThemeDef, scheme: ColorScheme) {
        let dark = scheme == .dark
        ink = dark ? .white : .black
        card = Color(hex: dark ? theme.cardD : theme.cardL)
        field = Color(hex: dark ? theme.fieldD : theme.fieldL)
    }
}

struct AppearanceView: View {
    @EnvironmentObject var store: Store
    @State private var iconError: String?
    @AppStorage(TodayStyle.key) private var todayStyle = TodayStyle.nearby.rawValue
    @State private var confirmReset = false
    @State private var wholeStyle = false
    @State private var undoTheme: VDThemeUndo?
    @Environment(\.colorScheme) private var colorScheme
    @State private var changingIcon = false
    @Environment(\.dynamicTypeSize) private var type
    @ScaledMetric(relativeTo: .subheadline) private var paletteWidth: CGFloat = 95
    @ScaledMetric(relativeTo: .caption) private var pairWidth: CGFloat = 96

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(spacing: 16) {
                themeChooser
                LivePreview()
                section("Экран «Сегодня»") {
                    TodayStylePicker(selection: $todayStyle)
                }
                section("Цвета пары") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: type.isAccessibilitySize ? 210 : max(96, pairWidth)),
                                                 spacing: 10, alignment: .top)], spacing: 10) {
                        ForEach(colorPairs) { p in pairTile(p) }
                    }
                    pairPickerLayout {
                        ColorPicker(store.name(.me), selection: Binding(
                            get: { Color(hex: store.p.myHex) }, set: { store.data.profile.myHex = $0.hex }), supportsOpacity: false)
                        ColorPicker(store.name(.partner), selection: Binding(
                            get: { Color(hex: store.p.partnerHex) }, set: { store.data.profile.partnerHex = $0.hex }), supportsOpacity: false)
                    }
                    .font(.subheadline)
                }
                section("Фон") {
                    choice([("Тон", "circle.lefthalf.filled"), ("Аврора", "wind"), ("Однотонный", "square.fill")], $store.data.profile.bgStyle)
                    Text("«Тон» — мягкий оттенок темы сверху. «Аврора» — два пятна, которые медленно плывут за карточками.").font(.caption).foregroundStyle(Pal.muted)
                    Text("Узор").font(.subheadline.weight(.medium)).foregroundStyle(Pal.muted).padding(.top, 4)
                    HStack(spacing: 0) {
                        ForEach(0..<4, id: \.self) { k in patternDot(k).frame(maxWidth: .infinity) }
                    }
                    .padding(.vertical, 6)
                }
                section("Иконки") {
                    Picker("Стиль иконок", selection: Binding(get: { store.p.iconStyle }, set: { store.setIconStyle($0) })) {
                        Text("Мягкие").tag(0)
                        Text("Цветные").tag(1)
                        Text("Тонкие").tag(2)
                    }.modifier(AppearanceChoiceStyle())
                    HStack {
                        ForEach([("heart", "FF8FB1"), ("calendar", "FFB38A"), ("bubble.left.and.bubble.right", "8EC5FF"),
                                 ("gift", "FFD36E"), ("gearshape", "AEB8C8")], id: \.0) { it in
                            ArtIcon(symbol: it.0, color: Color(hex: it.1), size: 24).frame(maxWidth: .infinity)
                        }
                    }
                    Text("Применяется к нижней панели, плиткам «Ещё» и спискам функций.")
                        .font(.caption).foregroundStyle(Pal.muted)
                }
                section("Карточки") {
                    choice([("Мягкие", "rectangle.fill"), ("Плоские", "rectangle"), ("Контур", "rectangle.dashed")], $store.data.profile.cardStyle)
                }
                section("Стекло") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: type >= .xxLarge ? 148 : 78), spacing: 10)]) {
                        ForEach(0..<3, id: \.self) { glassTile($0) }
                    }
                    Text("Прозрачное — фон просвечивает. Матовое — плотнее, текст читается лучше. Цветное — стекло в цвете вашей пары. Работает в карточках, нижней панели и поле ввода.")
                        .font(.caption).foregroundStyle(Pal.muted)
                }
                section("Обои чата") {
                    ScrollView(.horizontal) {
                        HStack(spacing: 10) { ForEach(WallpaperDef.all) { w in wallTile(w) } }.padding(.vertical, 4)
                    }.scrollIndicators(.hidden)
                    Picker("Пузыри", selection: $store.data.profile.bubbleStyle) {
                        Text("Круглые").tag(0)
                        Text("Мягкие").tag(1)
                        Text("Острые").tag(2)
                    }.modifier(AppearanceChoiceStyle())
                }
                section("Значок приложения") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: type.isAccessibilitySize ? 145 : 78), spacing: 12)], spacing: 14) {
                        ForEach(AppIconDef.all) { i in iconTile(i) }
                    }
                    if let e = iconError { Text(e).font(.footnote).foregroundStyle(.red) }
                }
                section("Шрифт и форма") {
                    Picker("Шрифт", selection: Binding(get: { store.p.design }, set: { store.setFont($0) })) {
                        ForEach(DesignStyle.allCases, id: \.self) { Text($0.title).tag($0) }
                    }.modifier(AppearanceChoiceStyle())
                    VStack(spacing: 6) {
                        HStack {
                            Text("Скругление").font(.subheadline)
                            Spacer()
                            Text("\(Int(store.radius)) пт").font(.subheadline.monospacedDigit()).foregroundStyle(Pal.muted)
                        }
                        Slider(value: Binding(get: { Double(store.radius) }, set: { store.setRadius($0) }), in: 0...30, step: 1,
                               onEditingChanged: { editing in if !editing { store.commitRadius() } })
                            .accessibilityLabel("Скругление")
                            .accessibilityValue("\(Int(store.radius)) пт")
                    }
                    Toggle("Вибро-отклик", isOn: $store.data.profile.haptics)
                    Toggle("Звуки приложения", isOn: $store.data.profile.sound)
                }
            }
            .padding(.horizontal, 16).padding(.bottom, 30)
            .frame(maxWidth: 820)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .background(ThemeBackground())
        .modifier(SoftTopEdge())
        .navigationTitle("Оформление")
        .toolbarBackground(Pal.bg, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { confirmReset = true } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .foregroundStyle(Pal.ink)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Сбросить оформление")
                .accessibilityHint("Попросит подтвердить возврат к стандартному виду")
                .accessibilityShowsLargeContentViewer { Text("Сбросить оформление") }
                .confirmationDialog("Вернуть стандартное оформление?", isPresented: $confirmReset, titleVisibility: .visible) {
                    Button("Сбросить оформление", role: .destructive) {
                        undoTheme = nil
                        wholeStyle = false
                        store.resetAppearance()
                        todayStyle = TodayStyle.nearby.rawValue
                    }
                    Button("Отмена", role: .cancel) {}
                } message: {
                    Text("Вернутся исходные цвета, формы и вид «Рядом». Записи и порядок разделов не изменятся.")
                }
            }
        }
        .animation(Store.spring, value: store.p.themeID)
        .animation(Store.spring, value: store.p.cardStyle)
        .animation(Store.spring, value: store.p.design)
        .scrollBounceBehavior(.basedOnSize)
        .onAppear {
            // Только для скриншотов в CI: `-scroll glass` прокручивает экран к нужному блоку.
            guard let k = Demo.value("-scroll") else { return }
            let map = ["today": "Экран «Сегодня»", "themes": "Тема", "glass": "Стекло", "icon": "Значок приложения", "pairs": "Цвета пары"]
            guard let id = map[k] else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { proxy.scrollTo(id, anchor: .top) }
        }
        }
    }

    private var pairPickerLayout: AnyLayout {
        type >= .xLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(spacing: 14))
    }

    private func glassTile(_ k: Int) -> some View {
        let on = store.p.glassMode == k
        let titles = ["Прозрачное", "Матовое", "Цветное"]
        let tint: Color = k == 1 ? Pal.card.opacity(0.72) : (k == 2 ? store.meColor.opacity(0.22) : Pal.card.opacity(0.32))
        let shape = RoundedRectangle(cornerRadius: Theme.r(16), style: .continuous)
        return Button {
            guard store.p.glassMode != k else { return }
            withAnimation(Store.spring) { store.data.profile.glassMode = k }
            store.tap()
            store.sfx(.pop)
        } label: {
            VStack(spacing: 8) {
                ZStack {
                    LinearGradient(colors: [store.meColor.opacity(0.85), store.partnerColor.opacity(0.85)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    Circle().fill(.white.opacity(0.35)).frame(width: 34).offset(x: -22, y: -14)
                    Color.clear.frame(width: 64, height: 36).glass(Capsule(style: .continuous), tint: tint)
                }
                .frame(height: 74)
                .clipShape(shape)
                .overlay(shape.strokeBorder(on ? Color.primary : Color.primary.opacity(0.1), lineWidth: on ? 2 : 1))
                Text(titles[k]).font(.caption.weight(on ? .semibold : .regular)).foregroundStyle(Pal.ink)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func patternDot(_ k: Int) -> some View {
        let on = store.p.bgPattern == k
        return Button { store.setPattern(k) } label: {
            ZStack {
                Circle().fill(store.meColor)
                Image(systemName: PatternOverlay.symbol(k)).font(.system(size: 14, weight: .medium)).foregroundStyle(store.meColor.onAccent)
            }
            .frame(width: 38, height: 38)
            .overlay(Circle().strokeBorder(Color.primary, lineWidth: on ? 2 : 0).padding(-4))
            .frame(width: 46, height: 46)
            .accessibilityLabel(PatternOverlay.title(k))
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func section<C: View>(_ title: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.footnote.weight(.semibold)).foregroundStyle(Pal.ink2)
                .accessibilityAddTraits(.isHeader)
            c()
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).card()
        .id(title)
    }

    private func choice(_ items: [(String, String)], _ sel: Binding<Int>) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: type >= .xxLarge ? 148 : 78), spacing: 8)]) {
            ForEach(Array(items.enumerated()), id: \.offset) { i, it in
                let on = sel.wrappedValue == i
                Button { sel.wrappedValue = i; store.tap() } label: {
                    VStack(spacing: 6) {
                        Image(systemName: it.1).font(.title3)
                        Text(it.0).font(.caption.weight(.medium))
                            .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    }
                    .foregroundStyle(on ? store.meColor.onAccent : Pal.ink)
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                    .background(on ? AnyShapeStyle(store.meColor) : AnyShapeStyle(Pal.field), in: RoundedRectangle(cornerRadius: Theme.r(14), style: .continuous))
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel(it.0)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }

    private func pairTile(_ p: ColorPair) -> some View {
        let on = store.p.myHex == p.me && store.p.partnerHex == p.partner
        let shape = RoundedRectangle(cornerRadius: Theme.r(14), style: .continuous)
        return Button {
            store.data.profile.myHex = p.me; store.data.profile.partnerHex = p.partner; store.tap()
        } label: {
            VStack(spacing: 8) {
                HStack(spacing: -10) {
                    pairSample(p.me)
                    pairSample(p.partner)
                }
                Text(p.id)
                    .font(.caption.weight(on ? .semibold : .medium))
                    .foregroundStyle(Pal.ink)
                    .lineLimit(nil).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(Pal.field, in: shape)
            .overlay(shape.strokeBorder(on ? Pal.ink : Pal.ink2.opacity(0.18), lineWidth: on ? 2 : 0.75))
            .contentShape(shape)
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel("Цвета пары: \(p.id)")
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func pairSample(_ hex: String) -> some View {
        Circle().fill(Color(hex: hex))
            .frame(width: 30, height: 30)
            .overlay(Circle().strokeBorder(Pal.ink2, lineWidth: 1))
    }

    // Два самостоятельных пояснения вместо строки, рассчитанной на всю ширину
    // экрана. Каждый текст получает собственную высоту при крупном шрифте.
    private func scopeNote(_ change: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(change)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Pal.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text(detail)
                .font(.subheadline)
                .foregroundStyle(Pal.ink2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .lineLimit(nil)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Pal.field, in: RoundedRectangle(cornerRadius: Theme.r(14), style: .continuous))
    }

    /// По умолчанию меняется только палитра поверхностей. Режим полного пресета
    /// действует лишь пока открыт экран, чтобы следующий выбор снова был безопасным.
    private var themeChooser: some View {
        section("Тема") {
            Picker("При выборе темы", selection: $wholeStyle) {
                Text("Только палитра").tag(false)
                Text("Весь стиль").tag(true)
            }
            .modifier(AppearanceChoiceStyle())
            .accessibilityIdentifier("appearance.scope")
            if wholeStyle {
                scopeNote("Изменятся фон, карточки, шрифт, иконки и цвета пары",
                          "Некоторые стили включат тёмный режим")
                ScrollView(.horizontal) {
                    HStack(spacing: 14) {
                        ForEach(ThemeDef.all) { theme in
                            ThemePreviewCard(def: theme) { chooseTheme(theme, wholeStyle: true) }
                        }
                    }
                    .scrollTargetLayout()
                    .padding(.vertical, 6)
                }
                .scrollIndicators(.hidden)
                .scrollTargetBehavior(.viewAligned)
            } else {
                scopeNote("Изменятся фон и карточки", "Цвета пары сохранятся")
                let captions = VDTileCaptionColors(theme: ThemeDef.find(store.p.themeID), scheme: colorScheme)
                VDAdaptiveTiles(minimum: max(95, paletteWidth), singleColumn: type.isAccessibilitySize,
                                columnLimit: 6) {
                    ForEach(ThemeDef.all) { t in themeTile(t, captions: captions) }
                }
            }
            Picker("Режим", selection: $store.data.profile.theme) {
                ForEach(ThemeMode.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .modifier(AppearanceChoiceStyle())
            if let original = undoTheme?.restorePoint(for: VDThemeSelection(store.p)) {
                Button {
                    guard undoTheme?.restorePoint(for: VDThemeSelection(store.p)) == original else { return }
                    store.applySelection(original)
                    undoTheme = nil
                } label: {
                    Label("Вернуть, как было", systemImage: "arrow.uturn.backward")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .accessibilityIdentifier("appearance.revertTheme")
                .accessibilityHint("Вернуть оформление, которое было до примерки тем")
            }
        }
    }

    private func chooseTheme(_ theme: ThemeDef, wholeStyle: Bool) {
        let before = VDThemeSelection(store.p)
        let after = before.choosing(theme, wholeStyle: wholeStyle)
        guard before != after else { return }
        undoTheme = VDThemeUndo(before: before, after: after, continuing: undoTheme)
        store.applySelection(after)
    }

    private func themeTile(_ t: ThemeDef, captions: VDTileCaptionColors) -> some View {
        let on = store.p.themeID == t.id
        let layout = type.isAccessibilitySize
            ? AnyLayout(HStackLayout(spacing: 10))
            : AnyLayout(VStackLayout(spacing: 4))
        return Button {
            chooseTheme(t, wholeStyle: false)
        } label: {
            layout {
                themeSample(t, selected: on)
                Text(t.title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(captions.ink)
                    .lineLimit(nil).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 5)
                    .frame(maxWidth: .infinity)
                    .background(on ? captions.field : captions.card,
                                in: RoundedRectangle(cornerRadius: Theme.r(10), style: .continuous))
                    .animation(nil, value: colorScheme)
                    .animation(nil, value: on)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(t.title)
        .accessibilityIdentifier("appearance.palette." + t.id)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    // Без окантовки тёмные образцы сливались с фоном и друг с другом.
    // Показываем реальные оттенки; выбор виден и без различения цветов.
    private func themeSample(_ t: ThemeDef, selected: Bool) -> some View {
        let dark = colorScheme == .dark
        let top = Color(hex: dark ? t.topD : t.topL)
        let bg = Color(hex: dark ? t.bgD : t.bgL)
        let card = Color(hex: dark ? t.cardD : t.cardL)
        return ZStack {
            Circle().fill(LinearGradient(colors: [top, bg], startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(Circle().strokeBorder(Pal.ink2, lineWidth: 1))
            Capsule().fill(card)
                .overlay(Capsule().strokeBorder(Pal.ink2, lineWidth: 1))
                .frame(width: 30, height: 13).offset(y: 9)
            if selected {
                Circle().strokeBorder(Pal.ink, lineWidth: 2).padding(-4)
                Image(systemName: "checkmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Pal.card)
                    .frame(width: 22, height: 22)
                    .background(Pal.ink, in: Circle())
                    .offset(x: 21, y: -21)
            }
        }
        .frame(width: 54, height: 54)
        .padding(6)
    }

    private func wallTile(_ w: WallpaperDef) -> some View {
        let on = store.p.wallpaper == w.id
        return Button {
            store.data.profile.wallpaper = w.id
            store.tap()
        } label: {
            VStack(spacing: 6) {
                WallpaperPreview(id: w.id)
                    .frame(width: 74, height: 110)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.r(14), style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Theme.r(14), style: .continuous)
                        .stroke(on ? store.meColor : Color.primary.opacity(0.1), lineWidth: on ? 2.5 : 1))
                Text(w.title).font(.caption.weight(on ? .semibold : .regular)).foregroundStyle(Pal.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func iconTile(_ i: AppIconDef) -> some View {
        let on = store.p.iconID == i.id
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return Button { setIcon(i) } label: {
            VStack(spacing: 6) {
                ZStack {
                    LinearGradient(colors: [Color(hex: i.a), Color(hex: i.b)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    HStack(spacing: -14) {
                        if let p = i.pair {
                            Circle().fill(Color(hex: p.0).opacity(0.95)).frame(width: 29, height: 29)
                            Circle().fill(Color(hex: p.1).opacity(0.95)).frame(width: 29, height: 29)
                        } else {
                            Circle().fill(.white.opacity(0.38)).overlay(Circle().strokeBorder(.white.opacity(0.85), lineWidth: 1)).frame(width: 29, height: 29)
                            Circle().fill(.white.opacity(0.38)).overlay(Circle().strokeBorder(.white.opacity(0.85), lineWidth: 1)).frame(width: 29, height: 29)
                        }
                    }
                }
                .frame(width: 58, height: 58)
                .clipShape(shape)
                .overlay(shape.strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
                .overlay(shape.stroke(on ? store.meColor : Color.clear, lineWidth: 3).padding(-4))
                Text(i.title).font(.caption2.weight(on ? .semibold : .regular)).foregroundStyle(.primary).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(PressStyle())
        .disabled(changingIcon)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func setIcon(_ i: AppIconDef) {
        guard !changingIcon else { return }
        iconError = nil
        guard Demo.screen == nil else {
            store.data.profile.iconID = i.id
            return
        }
        guard UIApplication.shared.supportsAlternateIcons else {
            iconError = "На этом устройстве смена значка недоступна."
            return
        }
        if (UIApplication.shared.alternateIconName ?? "") == i.id {
            if store.p.iconID != i.id { store.data.profile.iconID = i.id }
            return
        }
        changingIcon = true
        UIApplication.shared.setAlternateIconName(i.id.isEmpty ? nil : i.id) { err in
            DispatchQueue.main.async {
                changingIcon = false
                if let err {
                    iconError = "Не удалось сменить значок: \(err.localizedDescription)"
                } else {
                    store.data.profile.iconID = i.id
                    store.tap()
                }
            }
        }
    }
}

/// Мини-экран: показывает, как выглядят выбранные тема, цвета, карточки и пузыри.
struct LivePreview: View {
    @EnvironmentObject var store: Store
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        let bubble: CGFloat = store.p.bubbleStyle == 1 ? 12 : (store.p.bubbleStyle == 2 ? 5 : 18)
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: "frying.pan.fill").font(.title3).foregroundStyle(Pal.warning)
                    .padding(8).frame(minWidth: 42, minHeight: 42).background(Color(hex: "E8590C").opacity(0.10), in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Готовлю").font(.headline).foregroundStyle(Pal.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("\(store.name(.partner)) · 10 мин назад").font(.caption).foregroundStyle(Pal.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(12)
            .background(Pal.card, in: RoundedRectangle(cornerRadius: store.radius, style: .continuous))
            HStack {
                Text("Что на ужин?").font(.body).fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(Pal.card, in: RoundedRectangle(cornerRadius: bubble, style: .continuous)).foregroundStyle(Pal.ink)
                Spacer()
            }
            HStack {
                Spacer()
                Text("Паста, скоро буду").font(.body).fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(store.meColor, in: RoundedRectangle(cornerRadius: bubble, style: .continuous)).foregroundStyle(store.meColor.onAccent)
            }
            let tabs = type.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: 8))
                : AnyLayout(HStackLayout(spacing: 8))
            tabs {
                Label("Чат", systemImage: "bubble.left.fill")
                    .font(.caption.weight(.medium)).foregroundStyle(store.meColor.onAccent)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .frame(minHeight: 36).background(store.meColor, in: Capsule())
                HStack(spacing: 8) {
                    ForEach(["heart", "photo", "map"], id: \.self) {
                        Image(systemName: $0).foregroundStyle(Pal.muted).frame(maxWidth: .infinity)
                    }
                }
                .font(.callout)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Пример панели: чат, избранное, фото и карта")
            .padding(8).background(Pal.card, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 252)
        .background { WallpaperView(id: store.p.wallpaper) }
        .clipShape(RoundedRectangle(cornerRadius: Theme.r(28), style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.r(28), style: .continuous).stroke(Color.primary.opacity(0.1), lineWidth: 1))
        .shadow(color: .black.opacity(0.06), radius: 12, y: 6)
    }
}

struct WallpaperPreview: View {
    let id: String
    var body: some View {
        WallpaperView(id: id).allowsHitTesting(false)
    }
}


