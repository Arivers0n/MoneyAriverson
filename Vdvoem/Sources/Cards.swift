import SwiftUI
import VisionKit
import Vision
import CoreImage.CIFilterBuiltins
import PhotosUI

// MARK: - Штрих-коды

enum BarcodeKind {
    static func name(_ k: String) -> String {
        switch k {
        case "qr": return "QR-код"
        case "pdf417": return "PDF417"
        case "aztec": return "Aztec"
        case "ean13": return "EAN-13"
        default: return "Штрих-код"
        }
    }

    static func kind(from s: VNBarcodeSymbology) -> String {
        switch s {
        case .qr, .microQR: return "qr"
        case .pdf417, .microPDF417: return "pdf417"
        case .aztec: return "aztec"
        case .ean13: return "ean13"
        default: return "code128"
        }
    }

    /// Рисует код нужного типа. Если тип не умеет рисовать CoreImage (EAN), используется Code 128.
    static func image(_ text: String, kind: String) -> UIImage? {
        let ctx = CIContext()
        let data = Data(text.utf8)
        var out: CIImage?
        switch kind {
        case "qr":
            let f = CIFilter.qrCodeGenerator(); f.message = data; f.correctionLevel = "M"; out = f.outputImage
        case "pdf417":
            let f = CIFilter.pdf417BarcodeGenerator(); f.message = data; out = f.outputImage
        case "aztec":
            let f = CIFilter.aztecCodeGenerator(); f.message = data; out = f.outputImage
        default:
            let f = CIFilter.code128BarcodeGenerator(); f.message = data; f.quietSpace = 8; out = f.outputImage
        }
        guard let img = out else { return nil }
        let isLinear = kind != "qr" && kind != "aztec"
        let scaled = img.transformed(by: CGAffineTransform(scaleX: isLinear ? 4 : 10, y: isLinear ? 4 : 10))
        guard let cg = ctx.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}

struct BarcodeView: View {
    let text: String
    let kind: String
    var body: some View {
        if let img = BarcodeKind.image(text, kind: kind) {
            Image(uiImage: img).interpolation(.none).resizable().scaledToFit()
        } else {
            Text(text).font(.title.monospaced())
        }
    }
}

// MARK: - Код с фото из галереи

enum BarcodeReader {
    /// Ищет штрих-код или QR на готовом снимке (из галереи). Возвращает значение и тип.
    static func detect(in image: UIImage) async -> (String, String)? {
        guard let cg = image.cgImage else { return nil }
        let orientation = CGImagePropertyOrientation(image.imageOrientation)
        return await Task.detached(priority: .userInitiated) { () -> (String, String)? in
            let req = VNDetectBarcodesRequest()
            let handler = VNImageRequestHandler(cgImage: cg, orientation: orientation, options: [:])
            guard (try? handler.perform([req])) != nil else { return nil }
            let items = (req.results ?? []).compactMap { r -> (String, String, CGFloat)? in
                guard let v = r.payloadStringValue, !v.isEmpty else { return nil }
                return (v, BarcodeKind.kind(from: r.symbology), r.boundingBox.width * r.boundingBox.height)
            }
            guard let best = items.max(by: { $0.2 < $1.2 }) else { return nil }
            return (best.0, best.1)
        }.value
    }
}

extension CGImagePropertyOrientation {
    init(_ o: UIImage.Orientation) {
        switch o {
        case .up: self = .up
        case .down: self = .down
        case .left: self = .left
        case .right: self = .right
        case .upMirrored: self = .upMirrored
        case .downMirrored: self = .downMirrored
        case .leftMirrored: self = .leftMirrored
        case .rightMirrored: self = .rightMirrored
        @unknown default: self = .up
        }
    }
}

// MARK: - Сканер

struct BarcodeScanner: UIViewControllerRepresentable {
    var onFound: (String, String) -> Void

    static var supported: Bool { DataScannerViewController.isSupported && DataScannerViewController.isAvailable }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let vc = DataScannerViewController(recognizedDataTypes: [.barcode()],
                                           qualityLevel: .accurate,
                                           recognizesMultipleItems: false,
                                           isHighFrameRateTrackingEnabled: false,
                                           isPinchToZoomEnabled: true,
                                           isGuidanceEnabled: true,
                                           isHighlightingEnabled: true)
        vc.delegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ vc: DataScannerViewController, context: Context) {
        if !vc.isScanning { try? vc.startScanning() }
    }

    func makeCoordinator() -> Coordinator { Coordinator(onFound: onFound) }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onFound: (String, String) -> Void
        private var done = false
        init(onFound: @escaping (String, String) -> Void) { self.onFound = onFound }

        private func handle(_ item: RecognizedItem) {
            guard !done, case .barcode(let b) = item, let v = b.payloadStringValue, !v.isEmpty else { return }
            done = true
            onFound(v, BarcodeKind.kind(from: b.observation.symbology))
        }

        func dataScanner(_ s: DataScannerViewController, didAdd items: [RecognizedItem], allItems: [RecognizedItem]) {
            if let f = items.first { handle(f) }
        }
        func dataScanner(_ s: DataScannerViewController, didTapOn item: RecognizedItem) { handle(item) }
    }
}

// MARK: - Список карт

let cardBrands: [(name: String, hex: String)] = [
    ("Магнит", "E5322D"), ("Пятёрочка", "E4572E"), ("Перекрёсток", "1E9E57"), ("Лента", "2457C5"),
    ("ВкусВилл", "6BB43C"), ("Дикси", "F28C1A"), ("Ашан", "D6232A"), ("Аптека", "19A974"),
    ("Кофейня", "9A6B4B"), ("Одежда", "7C5CE0"), ("Техника", "2F3C7E"), ("Другая", "34C38F")
]

struct CardsView: View {
    @EnvironmentObject var store: Store
    @State private var adding = false
    @State private var opened: SecureCard?

    var body: some View {
        Screen {
            if store.data.cards.isEmpty {
                EmptyState(icon: "barcode.viewfinder", title: "Карты магазинов",
                           text: "Наведите камеру на штрих-код карты или выберите фото карты из галереи — номер вводить не нужно. Покажете кассиру прямо с экрана.",
                           action: "Сканировать карту", onTap: { adding = true })
            }
            ForEach(store.data.cards) { c in
                Button { opened = c; store.tap() } label: { CardTile(card: c) }
                    .buttonStyle(PressStyle())
                    .contextMenu {
                        Button("Удалить", role: .destructive) {
                            withAnimation { store.data.cards.removeAll { $0.id == c.id } }
                            Keychain.remove("card." + c.id.uuidString)
                        }
                    }
                    .transition(.scale(scale: 0.95).combined(with: .opacity))
            }
            Text("Для скидочных и бонусных карт. Банковские карты здесь не храните. Удалить карту — долгое нажатие.")
                .font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 6)
        }
        .animation(Motion.spring, value: store.data.cards.count)
        .pairToolbar(scope: false, add: { adding = true })
        .sheet(isPresented: $adding) { AddCardSheet().environmentObject(store) }
        .fullScreenCover(item: $opened) { c in CardShowView(card: c).environmentObject(store) }
    }
}

struct CardTile: View {
    let card: SecureCard
    var body: some View {
        let c = Color(hex: card.hex)
        ZStack(alignment: .bottomLeading) {
            RoundedRectangle(cornerRadius: Theme.r(24), style: .continuous)
                .fill(LinearGradient(colors: [c, c.opacity(0.65)], startPoint: .topLeading, endPoint: .bottomTrailing))
            Circle().fill(.white.opacity(0.14)).frame(width: 180).offset(x: 150, y: -60)
            Circle().fill(.white.opacity(0.10)).frame(width: 120).offset(x: 220, y: 30)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(String(card.name.prefix(1)).uppercased())
                        .font(.system(size: 20, weight: .medium)).foregroundStyle(c)
                        .frame(width: 40, height: 40).background(.white, in: Circle())
                    Spacer()
                    Image(systemName: "barcode").font(.title2).foregroundStyle(.white.opacity(0.85))
                }
                Spacer()
                Text(card.name).font(.title3.weight(.semibold)).foregroundStyle(.white)
                Text(masked(card.number)).font(.subheadline.monospaced()).foregroundStyle(.white.opacity(0.85))
            }
            .padding(18)
        }
        .frame(height: 170)
        .clipShape(RoundedRectangle(cornerRadius: Theme.r(24), style: .continuous))
        .shadow(color: .black.opacity(0.12), radius: 12, y: 6)
    }

    private func masked(_ n: String) -> String {
        n.count > 8 ? "•••• " + n.suffix(4) : n
    }
}

// MARK: - Показ на кассе

struct CardShowView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    let card: SecureCard
    @State private var oldBrightness: CGFloat?

    var body: some View {
        Group {
            if phase == .active {
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        Button { dismiss() } label: {
                            Label("Готово", systemImage: "xmark")
                                .font(.subheadline.weight(.semibold))
                                .frame(minHeight: 44)
                        }
                        .buttonStyle(PressStyle())
                        Text(card.name)
                            .font(.largeTitle.weight(.semibold))
                            .fixedSize(horizontal: false, vertical: true)
                        VStack(spacing: 14) {
                            BarcodeView(text: card.number, kind: card.symbology)
                                .frame(height: card.symbology == "qr" || card.symbology == "aztec" ? 244 : 128)
                                .accessibilityHidden(true)
                            Text(card.number)
                                .font(.title3.monospaced())
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityLabel("Номер карты: \(card.number)")
                        }
                        .foregroundStyle(Color.black)
                        .padding(22).frame(maxWidth: .infinity)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: Theme.r(22)))
                        if !card.note.isEmpty {
                            Text(card.note).font(.footnote).foregroundStyle(Pal.muted)
                        }
                        if oldBrightness != nil {
                            Text("Яркость экрана увеличена").font(.caption).foregroundStyle(Pal.muted)
                        }
                    }
                    .foregroundStyle(Pal.ink)
                    .padding(20)
                    .frame(maxWidth: 560)
                    .frame(maxWidth: .infinity)
                }
                .accessibilityIdentifier("cards.show")
            } else {
                Label("Карта скрыта", systemImage: "lock")
                    .accessibilityIdentifier("cards.masked")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Pal.bg.ignoresSafeArea())
        .onAppear { if phase == .active { raiseBrightness() } }
        .onChange(of: phase) { _, value in
            if value == .active { raiseBrightness() }
            else { restoreBrightness() }
            if value == .background { dismiss() }
        }
        .onDisappear { restoreBrightness() }
    }

    private func raiseBrightness() {
        guard Demo.screen == nil, oldBrightness == nil else { return }
        oldBrightness = UIScreen.main.brightness
        UIScreen.main.brightness = 1
    }

    private func restoreBrightness() {
        guard let oldBrightness else { return }
        self.oldBrightness = nil
        // Honor changes the person made manually while the card was open.
        if UIScreen.main.brightness >= 0.999 { UIScreen.main.brightness = oldBrightness }
    }
}

// MARK: - Добавление

struct AddCardSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var number = ""
    @State private var note = ""
    @State private var kind = "code128"
    @State private var hex = "34C38F"
    @State private var scanning = false
    @State private var manual = false
    @State private var typed = ""
    @State private var pickedPhoto: PhotosPickerItem?
    @State private var photoNote: String?
    @State private var reading = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if number.isEmpty {
                        scanBlock
                    } else {
                        VStack(spacing: 10) {
                            BarcodeView(text: number, kind: kind).frame(maxHeight: 110)
                            Text(number).font(.headline.monospaced())
                            Text(BarcodeKind.name(kind)).font(.caption).foregroundStyle(.secondary)
                            Button("Сканировать заново") { number = ""; scanning = true }.font(.footnote)
                        }
                        .padding(16).frame(maxWidth: .infinity)
                        .background(Pal.card, in: RoundedRectangle(cornerRadius: Theme.r(20), style: .continuous))
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Магазин (по желанию)").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        ScrollView(.horizontal) {
                            HStack(spacing: 8) {
                                ForEach(cardBrands, id: \.name) { b in
                                    Button {
                                        hex = b.hex
                                        if b.name != "Другая" { name = b.name }
                                    } label: {
                                        Text(b.name).font(.subheadline.weight(.semibold))
                                            .padding(.horizontal, 14).padding(.vertical, 9)
                                            .foregroundStyle(hex == b.hex ? .white : .primary)
                                            .background(hex == b.hex ? Color(hex: b.hex) : Pal.card, in: Capsule())
                                    }
                                    .buttonStyle(PressStyle())
                                }
                            }
                        }.scrollIndicators(.hidden)
                        TextField("Своё название", text: $name)
                            .padding(14).background(Pal.field, in: RoundedRectangle(cornerRadius: Theme.r(14), style: .continuous))
                        TextField("Заметка (скидка 5%, чья карта)", text: $note)
                            .padding(14).background(Pal.field, in: RoundedRectangle(cornerRadius: Theme.r(14), style: .continuous))
                    }

                    Button {
                        let n = name.trimmingCharacters(in: .whitespaces)
                        store.data.cards.append(SecureCard(name: n.isEmpty ? "Карта" : n, number: number, note: note,
                                                           symbology: kind, hex: hex))
                        store.success()
                        dismiss()
                    } label: { Text("Сохранить").bigButton().opacity(number.isEmpty ? 0.4 : 1) }
                        .disabled(number.isEmpty)
                }
                .padding(16)
            }
            .background(ThemeBackground())
            .onChange(of: pickedPhoto) { _, item in readPhoto(item) }
            .navigationTitle("Новая карта")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Закрыть") { dismiss() } } }
            .fullScreenCover(isPresented: $scanning) {
                ZStack(alignment: .topTrailing) {
                    BarcodeScanner { value, k in
                        number = value; kind = k; scanning = false
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                    }
                    .ignoresSafeArea()
                    Button { scanning = false } label: {
                        Image(systemName: "xmark.circle.fill").font(.system(size: 34)).foregroundStyle(.white).padding(20)
                    }
                }
            }
        }
    }

    private func readPhoto(_ item: PhotosPickerItem?) {
        guard let item else { return }
        reading = true; photoNote = nil
        Task {
            defer { reading = false; pickedPhoto = nil }
            guard let d = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: d) else {
                photoNote = "Не удалось открыть фото"; return
            }
            if let (v, k) = await BarcodeReader.detect(in: img) {
                withAnimation(Motion.spring) { number = v; kind = k }
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            } else {
                photoNote = "Код на фото не нашёлся. Выберите снимок, где штрих-код виден крупно и чётко, или введите номер вручную."
                UINotificationFeedbackGenerator().notificationOccurred(.warning)
            }
        }
    }

    private var scanBlock: some View {
        VStack(spacing: 14) {
            Image(systemName: "barcode.viewfinder").font(.system(size: 64)).foregroundStyle(store.meColor)
            if BarcodeScanner.supported {
                Text("Наведите камеру на штрих-код карты").font(.headline).multilineTextAlignment(.center)
                Button { scanning = true } label: { Text("Открыть камеру").bigButton() }
            } else {
                Text("Сканер недоступен на этом устройстве — введите номер вручную.")
                    .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            PhotosPicker(selection: $pickedPhoto, matching: .images) {
                HStack(spacing: 8) {
                    if reading { ProgressView() } else { Image(systemName: "photo.on.rectangle.angled") }
                    Text(reading ? "Ищу код на фото…" : "Выбрать фото из галереи")
                }
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 16).padding(.vertical, 11)
                .background(Pal.card, in: Capsule())
            }
            .disabled(reading)
            if let photoNote { Text(photoNote).font(.footnote).foregroundStyle(.red).multilineTextAlignment(.center) }
            Button(manual ? "Скрыть ввод" : "Ввести номер вручную") { manual.toggle() }.font(.footnote)
            if manual {
                HStack {
                    TextField("Номер под штрих-кодом", text: $typed)
                        .keyboardType(.asciiCapable)
                        .padding(14).background(Pal.field, in: RoundedRectangle(cornerRadius: Theme.r(14), style: .continuous))
                    Button("Готово") {
                        let t = typed.trimmingCharacters(in: .whitespaces)
                        if !t.isEmpty { number = t; kind = "code128" }
                    }
                    .font(.headline)
                }
            }
        }
        .padding(18).frame(maxWidth: .infinity)
        .background(Pal.card, in: RoundedRectangle(cornerRadius: Theme.r(22), style: .continuous))
    }
}
