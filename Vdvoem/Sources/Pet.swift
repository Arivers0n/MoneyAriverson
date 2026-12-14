import SwiftUI

let petPalette: [(a: String, b: String, title: String)] = [
    ("FFB86B", "FF8A5B", "Персиковый"), ("9BE7C4", "3FC9A5", "Мятный"),
    ("C4B5FD", "8C7BF2", "Сиреневый"), ("FFC2D9", "F472B6", "Розовый"),
    ("A5D8FF", "4C9AF0", "Голубой"), ("FDE68A", "F5B83D", "Золотистый")
]

extension Store {
    var pet: PetState? { data.pets.first }

    func hatchPet(name: String) {
        guard data.pets.isEmpty else { return }
        var p = PetState()
        p.name = name.trimmingCharacters(in: .whitespaces).isEmpty ? "Малыш" : name.trimmingCharacters(in: .whitespaces)
        data.pets = [p]
        success()
    }

    func updatePet(_ f: (inout PetState) -> Void) {
        guard var p = pet else { return }
        f(&p)
        data.pets = [p]
    }

    /// Опыт растёт от всего, что вы делаете вместе.
    var petXP: Int {
        data.signals.count + data.tracks.count + data.jar.count + data.messages.count / 2
            + data.photos.count * 3 + data.matches.count * 2 + data.moods.count
    }
    var petLevel: Int { Int(Double(petXP / 3).squareRoot()) + 1 }
    var petLevelProgress: Double {
        let lvl = petLevel
        let lo = (lvl - 1) * (lvl - 1) * 3, hi = lvl * lvl * 3
        return Double(petXP - lo) / Double(max(hi - lo, 1))
    }
}

enum PetMood { case happy, hungry, starving }

struct PetView: View {
    @VDMotionActive private var motionActive
    @Environment(\.dynamicTypeSize) private var type
    @EnvironmentObject var store: Store
    @State private var name = ""
    @State private var hearts: [UUID] = []
    @State private var tiltEgg = false
    @State private var jump = false

    private var mood: PetMood {
        guard let p = store.pet else { return .happy }
        let h = Date().timeIntervalSince(p.lastFed) / 3600
        return h < 8 ? .happy : (h < 18 ? .hungry : .starving)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                if let p = store.pet { alive(p) } else { egg }
            }
            .padding(.horizontal, 16).padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .background(ThemeBackground())
        .navigationTitle("Питомец")
    }

    private var egg: some View {
        VStack(spacing: 16) {
            Button { if motionActive { tiltEgg.toggle() } } label: {
                Text("🥚").font(.system(size: 120)).padding(.top, 30)
                    .rotationEffect(.degrees(motionActive ? (tiltEgg ? 6 : -6) : 0))
                    .animation(motionActive ? Motion.spring : nil, value: tiltEgg)
                    .onAppear { tiltEgg = true }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(motionActive ? "Покачать яйцо" : "Яйцо питомца")
            .disabled(!motionActive)
            Text("Вылупите питомца").font(.title2.weight(.medium))
            Text("Он будет расти от того, что вы делаете вместе: сообщений, сигналов, фото, игр.")
                .font(.footnote).foregroundStyle(Pal.muted).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            TextField("Имя питомца", text: $name, prompt: Text("Имя питомца").foregroundColor(Pal.muted))
                .accessibilityLabel("Имя питомца")
                .padding(14).background(Pal.field, in: RoundedRectangle(cornerRadius: Theme.r(14), style: .continuous))
            Button { store.hatchPet(name: name) } label: { Text("Вылупить").bigButton() }
        }
        .padding(18).card()
    }

    private func alive(_ p: PetState) -> some View {
        let pal = petPalette[min(max(0, p.colorIndex), petPalette.count - 1)]
        let scale = min(1.25, 0.9 + Double(store.petLevel) * 0.04)
        // The ears sit 138 pt above the centre. Breathing scales them by up to
        // 1.025, and the spring moves the whole pet upwards by about 22 pt.
        let headroom = max(0, CGFloat(142 * scale) + (motionActive ? 26 : 0) - 145)
        let actions = type >= .xLarge
            ? AnyLayout(VStackLayout(spacing: 8))
            : AnyLayout(HStackLayout(spacing: 12))
        return VStack(spacing: 16) {
            VStack(spacing: 4) {
                Text(p.name).font(.title.weight(.medium)).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                Text("Уровень \(store.petLevel)").font(.subheadline.weight(.semibold)).foregroundStyle(Pal.muted)
                ProgressView(value: store.petLevelProgress).tint(Color(hex: pal.b)).frame(maxWidth: 180)
                    .accessibilityLabel("Прогресс до следующего уровня")
            }
            ZStack {
                Ellipse().fill(.black.opacity(0.12)).frame(width: 150, height: 22).offset(y: 120)
                Button(action: cuddle) {
                    PetBody(a: Color(hex: pal.a), b: Color(hex: pal.b), mood: mood)
                        .scaleEffect(scale)
                        .offset(y: jump && motionActive ? -20 : 0)
                        .animation(motionActive ? .interpolatingSpring(stiffness: 180, damping: 14) : nil, value: jump)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Погладить питомца: \(p.name)")
                ForEach(hearts, id: \.self) { id in
                    // Положение берётся из id, а не из random(): сердечко не прыгает при каждой перерисовке.
                    let dx = CGFloat(id.hashValue.magnitude % 120) - 60
                    Text("💗").font(.title)
                        .transition(motionActive ? .move(edge: .top).combined(with: .opacity) : .opacity)
                        .offset(x: dx, y: -110).allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .frame(height: 290).padding(.top, headroom)

            Text(statusLine(p)).font(.subheadline).foregroundStyle(Pal.muted).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            actions {
                action("🍎", "Покормить") {
                    store.updatePet { $0.lastFed = Date(); $0.fedBy = .me }
                    store.success(); bounce()
                }
                action("🤍", "Погладить") { cuddle() }
                action("🎾", "Играть") {
                    store.updatePet { $0.lastPlayed = Date() }
                    store.tap(); bounce()
                }
            }

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 4) { colorChoices(petPalette.indices, selected: p.colorIndex) }
                    .fixedSize(horizontal: true, vertical: false)
                VStack(spacing: 4) {
                    let split = (petPalette.count + 1) / 2
                    HStack { colorChoices(0..<split, selected: p.colorIndex) }
                    HStack { colorChoices(split..<petPalette.count, selected: p.colorIndex) }
                }
            }
        }
        .padding(18).card()
    }

    private func colorChoices(_ indices: Range<Int>, selected: Int) -> some View {
        ForEach(indices, id: \.self) { i in
            let swatch = petPalette[i]
            Button {
                store.updatePet { $0.colorIndex = i }
                store.tap()
            } label: {
                Circle()
                    .fill(LinearGradient(colors: [Color(hex: swatch.a), Color(hex: swatch.b)], startPoint: .top, endPoint: .bottom))
                    .frame(width: 30, height: 30)
                    .overlay(Circle().stroke(Color.primary, lineWidth: selected == i ? 2.5 : 0).padding(-3))
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Цвет питомца: \(swatch.title)")
            .accessibilityAddTraits(selected == i ? .isSelected : [])
        }
    }

    private func statusLine(_ p: PetState) -> String {
        switch mood {
        case .happy: return "\(p.name) доволен. В последний раз кормил(а) \(store.name(p.fedBy)) — \(p.lastFed.agoText)."
        case .hungry: return "\(p.name) проголодался — \(p.lastFed.agoText) его никто не кормил."
        case .starving: return "\(p.name) очень голоден! Покормите его скорее."
        }
    }

    private func action(_ emoji: String, _ title: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            let label = type >= .xLarge
                ? AnyLayout(HStackLayout(spacing: 10))
                : AnyLayout(VStackLayout(spacing: 4))
            label {
                Text(emoji).font(.system(size: 30))
                Text(title).font(.caption.weight(.semibold)).foregroundStyle(Pal.ink)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 12)
            .glass(RoundedRectangle(cornerRadius: Theme.r(18), style: .continuous), interactive: true)
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(title)
    }

    private func bounce() {
        guard motionActive else { return }
        jump = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { jump = false }
    }

    private func cuddle() {
        store.updatePet { $0.lastCuddled = Date() }
        store.tap()
        bounce()
        let id = UUID()
        withAnimation(motionActive ? Motion.curve(0.6) : nil) { hearts.append(id) }
        store.sfx(.heart)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) {
            withAnimation(motionActive ? Motion.curve(0.4) : nil) { hearts.removeAll { $0 == id } }
        }
    }
}

/// Нарисованный питомец: мягкий «комочек» с глазами, щёчками и ротиком.
struct PetBody: View {
    let a: Color, b: Color
    let mood: PetMood

    var body: some View {
        LiveTimeline(fps: 24) { date in
            let t = date.timeIntervalSinceReferenceDate
            let breathe = 1 + CGFloat(sin(t * 2)) * 0.025
            // Фаза покоя (t = 0) всегда с открытыми глазами.
            let blink = (Int(t * 10) % 40) == 39
            ZStack {
                Capsule().fill(b).frame(width: 34, height: 60).rotationEffect(.degrees(-24)).offset(x: -52, y: -108)
                Capsule().fill(b).frame(width: 34, height: 60).rotationEffect(.degrees(24)).offset(x: 52, y: -108)
                RoundedRectangle(cornerRadius: Theme.r(90), style: .continuous)
                    .fill(LinearGradient(colors: [a, b], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 190, height: 170)
                    .shadow(color: b.opacity(0.5), radius: 16, y: 12)
                RoundedRectangle(cornerRadius: Theme.r(40), style: .continuous).fill(.white.opacity(0.25)).frame(width: 70, height: 26).rotationEffect(.degrees(-20)).offset(x: -45, y: -52)
                HStack(spacing: 46) { eye(blink); eye(blink) }.offset(y: -12)
                HStack(spacing: 96) { Circle().fill(Color(hex: "FF8FB1").opacity(0.6)).frame(width: 24, height: 16); Circle().fill(Color(hex: "FF8FB1").opacity(0.6)).frame(width: 24, height: 16) }.offset(y: 14)
                mouth.offset(y: 22)
            }
            .scaleEffect(x: breathe, y: 2 - breathe)
        }
    }

    private func eye(_ blink: Bool) -> some View {
        ZStack {
            Ellipse().fill(.white).frame(width: 30, height: blink ? 4 : 38)
            if !blink { Circle().fill(Color(hex: "2B2440")).frame(width: 16, height: 16).offset(y: mood == .happy ? 0 : 5)
                Circle().fill(.white).frame(width: 6, height: 6).offset(x: -3, y: -4) }
        }
    }

    @ViewBuilder private var mouth: some View {
        switch mood {
        case .happy:
            Path { p in p.move(to: CGPoint(x: -18, y: 0)); p.addQuadCurve(to: CGPoint(x: 18, y: 0), control: CGPoint(x: 0, y: 22)) }
                .stroke(Color(hex: "2B2440"), style: StrokeStyle(lineWidth: 5, lineCap: .round)).frame(width: 40, height: 24)
        case .hungry:
            Capsule().fill(Color(hex: "2B2440")).frame(width: 22, height: 6)
        case .starving:
            Path { p in p.move(to: CGPoint(x: -16, y: 14)); p.addQuadCurve(to: CGPoint(x: 16, y: 14), control: CGPoint(x: 0, y: -8)) }
                .stroke(Color(hex: "2B2440"), style: StrokeStyle(lineWidth: 5, lineCap: .round)).frame(width: 40, height: 24)
        }
    }
}
