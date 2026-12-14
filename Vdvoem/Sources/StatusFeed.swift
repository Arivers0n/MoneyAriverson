import SwiftUI

// MARK: - Лента статусов: большие карточки-«истории», сгруппированные по дням

struct StatusFeedView: View {
    @EnvironmentObject var store: Store
    @State private var scope: Int = 0   // 0 все, 1 я, 2 партнёр

    private func dayTitle(_ d: Date) -> String {
        let c = Calendar.current
        if c.isDateInToday(d) { return "Сегодня" }
        if c.isDateInYesterday(d) { return "Вчера" }
        return d.formatted(Date.FormatStyle().locale(ruLocale).day().month(.wide))
    }

    var body: some View {
        let owner: Who? = scope == 0 ? nil : (scope == 1 ? .me : .partner)
        let days = VDHistoryIndex.statuses(store.data.statuses, owner: owner)
        Screen {
            Picker("Чьи", selection: $scope) {
                Text("Все").tag(0)
                Text(store.name(.me)).tag(1)
                Text(store.name(.partner)).tag(2)
            }.pickerStyle(.segmented)
            if days.isEmpty {
                EmptyState(icon: "sparkles", title: "Статусов пока не было", text: "Поставьте статус на экране «Сегодня» — он сохранится здесь как история дня.")
            } else {
                LazyVStack(spacing: 12) {
                    ForEach(days) { day in
                        Section {
                            ForEach(day.stories) { story in
                                StatusStoryCard(s: story.item, until: story.until)
                            }
                        } header: {
                            Text(dayTitle(day.id)).font(.footnote.weight(.semibold)).foregroundStyle(Pal.muted)
                                .frame(maxWidth: .infinity, alignment: .center).padding(.top, 8)
                        }
                    }
                }
            }
        }
        .navigationTitle("История статусов")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct StatusStoryCard: View {
    @EnvironmentObject var store: Store
    let s: StatusItem
    let until: Date?
    @VDMotionActive private var motionActive
    @State private var visible = false
    @Environment(\.dynamicTypeSize) private var type

    private func symbol(_ symbol: String, lifted: Bool) -> some View {
        VStack(spacing: 18) {
            Group {
                if let e = s.emoji, !e.isEmpty { Text(e).font(.system(size: 92)) }
                else { Image(systemName: symbol).font(.system(size: 84, weight: .semibold)).foregroundStyle(.white) }
            }
            .offset(y: lifted ? -8 : 6)
            Ellipse().fill(.black.opacity(0.28)).frame(width: 150, height: 20)
                .scaleEffect(x: lifted ? 0.8 : 1, y: 1)
        }
        .offset(y: -10)
        .accessibilityHidden(true)
    }

    var body: some View {
        let k = statusKind(s.kind)
        let c = Color(hex: k.hex)
        let t = Date.FormatStyle().locale(ruLocale).hour().minute()
        ZStack {
            if s.hasPhoto, let m = s.media, let f = s.file {
                GeometryReader { proxy in
                    RemoteImage(media: m, file: f, thumb: "1080x0")
                        .frame(width: proxy.size.width, height: proxy.size.height).clipped()
                }
            } else {
                LinearGradient(colors: [c, c.opacity(0.68), .black.opacity(0.55)], startPoint: .top, endPoint: .bottom)
                if visible && motionActive {
                    PhaseAnimator([false, true]) { lifted in
                        symbol(k.symbol, lifted: lifted)
                    } animation: { _ in .easeInOut(duration: 2.4) }
                } else {
                    symbol(k.symbol, lifted: false)
                }
            }
            VStack(spacing: 8) {
                let layout = type >= .xLarge
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                    : AnyLayout(HStackLayout(spacing: 6))
                layout {
                    Label("\(s.started.formatted(t))" + (until.map { " — \($0.formatted(t))" } ?? " — сейчас"),
                          systemImage: "clock")
                        .fixedSize(horizontal: false, vertical: true)
                    if type < .xLarge { Spacer(minLength: 4) }
                    HStack(spacing: 6) {
                        Circle().fill(store.color(s.who)).frame(width: 9, height: 9)
                        Text(store.name(s.who)).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 12).padding(.vertical, 9)
                .background(.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .padding(14)
                Spacer(minLength: 144)
                VStack(alignment: .leading, spacing: 4) {
                    Text(s.title).font(.title.bold()).fixedSize(horizontal: false, vertical: true)
                    if !s.place.isEmpty || !s.note.isEmpty {
                        Text([s.place, s.note].filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.subheadline).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(18)
                .background(.black.opacity(0.7))
                .overlay(alignment: .top) {
                    LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .top, endPoint: .bottom)
                        .frame(height: 44).offset(y: -44).allowsHitTesting(false)
                }
            }
        }
        .frame(minHeight: 380)
        .clipShape(RoundedRectangle(cornerRadius: Theme.r(34), style: .continuous))
        .shadow(color: c.opacity(0.25), radius: 14, y: 8)
        .onAppear { visible = true }
        .onDisappear { visible = false }
    }
}
