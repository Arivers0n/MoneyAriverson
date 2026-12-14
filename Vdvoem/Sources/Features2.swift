import SwiftUI

// MARK: - Вопрос дня

private let dayQuestions: [String] = [
    "Какой момент за последний месяц ты хочешь пережить ещё раз?",
    "За что ты мне больше всего благодарен(на)?",
    "Куда бы ты поехал(а) со мной завтра, если бы не нужно было думать о деньгах?",
    "Что я делаю такого, отчего тебе становится спокойно?",
    "Какая наша общая привычка тебе нравится больше всего?",
    "Чему ты хочешь научиться вместе?",
    "Какое наше первое воспоминание самое тёплое?",
    "Что тебя в последнее время беспокоит и я могу помочь?",
    "Каким ты видишь наш идеальный выходной?",
    "Что бы ты изменил(а) в нашем быту?",
    "Какая песня напоминает тебе обо мне?",
    "Какая мечта у тебя самая смелая?",
    "Что мы должны попробовать в этом году?",
    "Когда ты почувствовал(а), что я «свой человек»?",
    "Какое моё качество ты ценишь больше всего?",
    "Какой фильм мы обязаны посмотреть вместе?",
    "Что тебя во мне удивляет до сих пор?",
    "Что бы ты хотел(а), чтобы я делал(а) чаще?",
    "Какой подарок от меня был самым запоминающимся?",
    "Как ты представляешь нас через 10 лет?",
    "Какое блюдо мы должны научиться готовить вместе?",
    "Что тебе нужно от меня в трудный день?",
    "Какой маленький ритуал мы могли бы завести?",
    "О чём мы давно не разговаривали, а стоило бы?"
]

struct QuestionView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject private var sync: SyncEngine
    @State private var date = Date()
    @State private var editor: Draft?

    private struct Draft: Identifiable {
        let id = UUID()
        let day: String
        let question: String
        let who: Who
        let previous: String
    }

    private var key: String { date.dayKey }
    private var question: String {
        let d = Calendar.current.ordinality(of: .day, in: .year, for: date) ?? 0
        return dayQuestions[d % dayQuestions.count]
    }
    private var answer: DayAnswer { store.data.answers.first { $0.id == key } ?? DayAnswer(id: key) }
    private var paired: Bool { sync.isPaired }

    var body: some View {
        let current = answer
        let both = DailyAnswerPolicy.ready(current)
        Screen {
            VStack(alignment: .leading, spacing: 8) {
                Text(date.formatted(Date.FormatStyle().locale(ruLocale).day().month(.wide)))
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Pal.meText)
                Text(question).font(.title2.weight(.semibold)).foregroundStyle(Pal.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(18).card()
            status(.me, value: current.me)
            status(.partner, value: current.partner)
            if both {
                ScratchCard(key: "answers-" + key, tint: store.partnerColor) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(store.name(.me)).font(.caption.weight(.semibold)).foregroundStyle(Pal.meText)
                        Text(current.me)
                        Divider()
                        Text(store.name(.partner)).font(.caption.weight(.semibold)).foregroundStyle(Pal.partnerText)
                        Text(current.partner)
                    }
                    .foregroundStyle(Pal.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 150, alignment: .leading).padding(16).card()
                }
                .id(key)
            } else {
                Text("Ответы скрыты, пока не ответят оба.")
                    .font(.footnote).foregroundStyle(Pal.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .navigationTitle("Вопрос дня")
        .onAppear { date = Date() }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in date = Date() }
        .sheet(item: $editor) { d in
            DailyAnswerEditor(question: d.question, initial: d.previous) { reply in
                guard d.who == .me || !paired, d.day == Date().dayKey else { return }
                let rows = store.data.answers
                let current = rows.first(where: { $0.id == d.day }) ?? DayAnswer(id: d.day)
                guard let next = DailyAnswerPolicy.updating(current, who: d.who, previous: d.previous, text: reply)
                else {
                    Toasts.shared.show("Ответ уже изменился. Откройте его снова.", symbol: "arrow.clockwise")
                    return
                }
                if let i = rows.firstIndex(where: { $0.id == d.day }) { store.data.answers[i] = next }
                else { store.data.answers.append(next) }
            }
        }
    }

    private func status(_ who: Who, value: String) -> some View {
        let answered = !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return VStack(alignment: .leading, spacing: 8) {
            Label(store.name(who), systemImage: answered ? "checkmark.circle.fill" : "circle")
                .font(.headline).foregroundStyle(who == .me ? Pal.meText : Pal.partnerText)
            Text(answered ? "Ответ сохранён" : "Ответа пока нет")
                .font(.subheadline).foregroundStyle(Pal.muted)
            if who == .me || !paired {
                Button(answered ? "Изменить ответ" : "Ответить") {
                    editor = Draft(day: key, question: question, who: who, previous: value)
                }
                .frame(minHeight: 44)
                .accessibilityIdentifier(who == .me ? "question.reply.me" : "question.reply.partner")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14).card()
    }
}

private struct DailyAnswerEditor: View {
    let question: String
    let onSave: (String) -> Void
    @State private var text: String

    init(question: String, initial: String, onSave: @escaping (String) -> Void) {
        self.question = question
        self.onSave = onSave
        _text = State(initialValue: initial)
    }

    var body: some View {
        FormSheet(title: "Ответ", canSave: !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  onSave: { onSave(text) }) {
            Section { Text(question).font(.headline) }
            Section { TextField("Ваш ответ", text: $text, axis: .vertical).lineLimit(4...12) }
        }
    }
}

enum DailyAnswerPolicy {
    static func ready(_ answer: DayAnswer) -> Bool {
        !answer.me.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        && !answer.partner.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    static func updating(_ current: DayAnswer, who: Who, previous: String, text: String) -> DayAnswer? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, (who == .me ? current.me : current.partner) == previous else { return nil }
        var result = current
        if who == .me { result.me = trimmed } else { result.partner = trimmed }
        return result
    }
}

// MARK: - Тест на совместимость

private struct CompatibilityPercent: View {
    let percent: Int
    @ScaledMetric private var fontSize: CGFloat
    private let design: Font.Design

    init(_ percent: Int, size: CGFloat, design: Font.Design = .default) {
        self.percent = percent
        _fontSize = ScaledMetric(wrappedValue: size, relativeTo: .largeTitle)
        self.design = design
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            Text("\(percent)%").font(.system(size: fontSize, weight: .semibold, design: design)).fixedSize()
            Text("\(percent)%").font(.system(.largeTitle, design: design, weight: .semibold)).fixedSize()
            Text("\(percent)%").font(.system(.title2, design: design, weight: .semibold))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct CQ { let q: String; let a: [String] }
private let compatQuestions: [CQ] = [
    CQ(q: "Идеальный вечер пятницы", a: ["Дома с фильмом", "Ресторан или бар", "Прогулка", "Гости"]),
    CQ(q: "Отпуск мечты", a: ["Море и ничего не делать", "Города и музеи", "Горы и походы", "Дорожное приключение"]),
    CQ(q: "Утро выходного", a: ["Спать до обеда", "Завтрак в кафе", "Спорт", "Дела по дому"]),
    CQ(q: "Как решаете спор", a: ["Сразу обсуждаем", "Берём паузу", "Шутим", "Пишем сообщения"]),
    CQ(q: "Деньги — это", a: ["Копить", "Тратить на впечатления", "Вкладывать", "Баланс"]),
    CQ(q: "Питомец", a: ["Кошка", "Собака", "Другое", "Никого"]),
    CQ(q: "Идеальный подарок", a: ["Вещь", "Впечатление", "Сделанное руками", "Сюрприз"]),
    CQ(q: "Как говорите «люблю»", a: ["Словами", "Поступками", "Подарками", "Объятиями"]),
    CQ(q: "Переезд", a: ["В другой город", "В другую страну", "Остаёмся", "Дом за городом"]),
    CQ(q: "Музыка в машине", a: ["Попса", "Рок", "Рэп", "Что угодно"])
]

struct LocalCompatView: View {
    @EnvironmentObject var store: Store
    @State private var phase = 0            // 0 старт, 1 я, 2 партнёр, 3 итог
    @State private var q = 0
    @State private var mine: [Int] = []
    @State private var theirs: [Int] = []

    var body: some View {
        Screen {
            switch phase {
            case 0: start
            case 1, 2: question
            default: result
            }
        }
        .navigationTitle("Тест на совместимость")
    }

    private var start: some View {
        VStack(spacing: 14) {
            Image(systemName: "heart.circle").font(.system(size: 56)).foregroundStyle(store.partnerColor).padding(.top, 40)
            Text("10 вопросов. Сначала отвечает \(store.name(.me)), потом \(store.name(.partner)) — на одном телефоне, не подглядывая.")
                .multilineTextAlignment(.center).foregroundStyle(.secondary)
            if let r = store.data.compat {
                Text("Прошлый результат: \(r.percent)% · \(r.date.formatted(Date.FormatStyle().locale(ruLocale).day().month()))").font(.subheadline)
            }
            Button { phase = 1; q = 0; mine = []; theirs = [] } label: { Text("Начать").bigButton() }
        }
    }

    private var question: some View {
        let item = compatQuestions[q]
        let w: Who = phase == 1 ? .me : .partner
        return VStack(spacing: 12) {
            Text("\(store.name(w)) · вопрос \(q + 1) из \(compatQuestions.count)")
                .font(.caption.weight(.semibold)).foregroundStyle(w == .me ? Pal.meText : Pal.partnerText)
                .fixedSize(horizontal: false, vertical: true)
            Text(item.q).font(.title2.weight(.semibold)).frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 6)
            ForEach(item.a.indices, id: \.self) { i in
                Button { pick(i) } label: {
                    Text(item.a[i]).font(.body.weight(.medium)).frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16).card()
                }
                .buttonStyle(PressStyle())
            }
        }
    }

    private var result: some View {
        let same = zip(mine, theirs).filter { $0.0 == $0.1 }.count
        let pct = same * 100 / compatQuestions.count
        return VStack(spacing: 14) {
            CompatibilityPercent(pct, size: 72).padding(.top, 30)
            Text(pct >= 70 ? "Вы на одной волне" : (pct >= 40 ? "Отличный баланс — есть о чём поговорить" : "Противоположности притягиваются"))
                .multilineTextAlignment(.center).foregroundStyle(.secondary)
            ForEach(compatQuestions.indices, id: \.self) { i in
                HStack {
                    Text(compatQuestions[i].q).font(.subheadline)
                    Spacer()
                    Image(systemName: mine[i] == theirs[i] ? "checkmark.circle.fill" : "xmark.circle")
                        .foregroundStyle(mine[i] == theirs[i] ? Pal.positive : Pal.muted)
                        .accessibilityLabel(mine[i] == theirs[i] ? "Ответы совпали" : "Разные ответы")
                }
                .padding(12).card()
            }
            Button { phase = 0 } label: { Text("Готово").bigButton() }
        }
        .onAppear { store.data.compat = CompatResult(percent: pct, date: Date()) }
    }

    private func pick(_ i: Int) {
        store.tap()
        if phase == 1 { mine.append(i) } else { theirs.append(i) }
        if q + 1 < compatQuestions.count { q += 1 }
        else if phase == 1 { phase = 2; q = 0 }
        else { phase = 3 }
    }
}

/// Тест на совместимость: каждый отвечает на своём телефоне, итог открывается, когда ответили оба.
struct CompatView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var sync: SyncEngine

    var body: some View {
        if sync.status == .notPaired { LocalCompatView() } else { PairCompatView() }
    }
}

/// Ответы приходят и с других устройств. В старой версии число вопросов
/// или вариантов могло отличаться. В экран передаём уже проверенные строки.
private struct VDCompatScore {
    struct Row: Identifiable {
        let id: Int
        let question: String
        let mine: String
        let theirs: String
        let same: Bool
    }

    let rows: [Row]
    let percent: Int

    init?(_ mine: CompatAnswer, _ theirs: CompatAnswer) {
        guard !compatQuestions.isEmpty,
              mine.answers.count == compatQuestions.count,
              theirs.answers.count == compatQuestions.count else { return nil }
        var checked = [Row]()
        for i in compatQuestions.indices {
            let item = compatQuestions[i]
            let a = mine.answers[i], b = theirs.answers[i]
            guard item.a.indices.contains(a), item.a.indices.contains(b) else { return nil }
            checked.append(Row(id: i, question: item.q, mine: item.a[a], theirs: item.a[b], same: a == b))
        }
        rows = checked
        percent = checked.filter(\.same).count * 100 / checked.count
    }
}

struct PairCompatView: View {
    @VDMotionActive private var motionActive
    @Environment(\.dynamicTypeSize) private var type
    @EnvironmentObject var store: Store
    @State private var q = 0
    @State private var picks: [Int] = []
    @State private var revealed = false

    private func answer(_ round: Int, _ w: Who) -> CompatAnswer? {
        store.data.compatAnswers.filter { $0.round == round && $0.who == w }.max { $0.date < $1.date }
    }

    @State private var skipped = 0

    private var lastRound: Int { store.data.compatAnswers.map { $0.round }.max() ?? 0 }
    private var lastDone: Bool { lastRound > 0 && answer(lastRound, .me) != nil && answer(lastRound, .partner) != nil }

    /// Раунд, который идёт сейчас. Завершённый показывается как итог, пока вы не начнёте новый.
    private var round: Int {
        let last = lastRound
        return lastDone && skipped >= last && last < Int.max ? last + 1 : max(1, last)
    }

    private var finished: [Int] {
        Set(store.data.compatAnswers.map { $0.round }).filter { answer($0, .me) != nil && answer($0, .partner) != nil }.sorted(by: >)
    }

    private func historyScore(_ r: Int) -> String {
        guard let a = answer(r, .me), let b = answer(r, .partner),
              let score = VDCompatScore(a, b) else { return "Нет данных" }
        return "\(score.percent)%"
    }

    var body: some View {
        let r = round
        let mine = answer(r, .me), theirs = answer(r, .partner)
        Screen {
            if let mine, let theirs {
                if let score = VDCompatScore(mine, theirs) {
                    result(r, score: score)
                } else {
                    Text("Вопросы или варианты ответов не совпадают с этой версией теста.")
                        .multilineTextAlignment(.center)
                    newRound(r)
                }
            } else if mine != nil { waiting }
            else { question(r) }
            if !finished.isEmpty && mine == nil { history }
        }
        .animation(motionActive ? Motion.spring : nil, value: mine != nil)
        .animation(motionActive ? Motion.spring : nil, value: theirs != nil)
        .navigationTitle("Тест на совместимость")
    }

    // Вопросы

    private func question(_ r: Int) -> some View {
        let item = compatQuestions[min(q, compatQuestions.count - 1)]
        return VStack(spacing: 12) {
            HStack {
                Text("Раунд \(r) · вопрос \(q + 1) из \(compatQuestions.count)")
                    .font(.caption.weight(.semibold)).foregroundStyle(Pal.meText)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            ProgressView(value: Double(q), total: Double(compatQuestions.count)).tint(store.meColor)
            Text(item.q).font(.title2.weight(.semibold)).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 8)
                .id("q\(q)")
                .transition(motionActive ? .asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                                       removal: .move(edge: .leading).combined(with: .opacity)) : .identity)
            ForEach(item.a.indices, id: \.self) { i in
                Button { pick(i, round: r) } label: {
                    Text(item.a[i]).font(.body.weight(.medium)).frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16).card()
                }
                .buttonStyle(PressStyle())
            }
            Text("Отвечайте честно: партнёр увидит ваши ответы только после того, как ответит сам.")
                .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.top, 6)
        }
        .animation(motionActive ? Motion.curve(0.24) : nil, value: q)
    }

    private func pick(_ i: Int, round r: Int) {
        store.tap()
        picks.append(i)
        if q + 1 < compatQuestions.count { q += 1 }
        else {
            store.data.compatAnswers.append(CompatAnswer(round: r, who: .me, answers: picks))
            store.success()
            picks = []; q = 0
        }
    }

    // Ожидание партнёра

    private var waiting: some View {
        VStack(spacing: 18) {
            LiveTimeline(fps: 30) { date in
                let t = date.timeIntervalSinceReferenceDate
                ZStack {
                    ForEach(0..<3) { i in
                        Circle().stroke(store.partnerColor.opacity(0.35 - Double(i) * 0.1), lineWidth: 2)
                            .frame(width: 80 + CGFloat((t * 40 + Double(i) * 30).truncatingRemainder(dividingBy: 90)))
                    }
                    Image(systemName: "heart.fill").font(.system(size: 40)).foregroundStyle(store.partnerColor)
                        .scaleEffect(1 + 0.08 * CGFloat(sin(t * 3)))
                }
                .frame(height: 170)
            }
            Text("Вы ответили!").font(.title2.weight(.semibold))
            Text("Ждём, пока \(store.name(.partner)) пройдёт тест на своём телефоне. Результат появится сам.")
                .multilineTextAlignment(.center).foregroundStyle(.secondary)
            if !finished.isEmpty { history }
        }
        .padding(.top, 20)
    }

    // Итог

    private func newRound(_ r: Int) -> some View {
        Button {
            revealed = false
            withAnimation(motionActive ? Motion.spring : nil) { skipped = r }
        } label: { Text("Новый раунд").bigButton() }
        .disabled(r == Int.max)
    }

    private func result(_ r: Int, score: VDCompatScore) -> some View {
        let pct = score.percent
        return VStack(spacing: 14) {
            ZStack {
                Circle().stroke(Pal.field, lineWidth: 14)
                Circle().trim(from: 0, to: revealed || !motionActive ? CGFloat(pct) / 100 : 0)
                    .stroke(AngularGradient(colors: [store.meColor, store.partnerColor], center: .center), style: StrokeStyle(lineWidth: 14, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                CompatibilityPercent(pct, size: 52, design: .rounded)
                    .padding(14).contentTransition(.numericText())
            }
            .frame(width: type.isAccessibilitySize ? 236 : 180, height: type.isAccessibilitySize ? 236 : 180)
            .padding(.top, 20)
            .onAppear { withAnimation(motionActive ? .easeOut(duration: 0.6) : nil) { revealed = true } }
            Text(pct >= 70 ? "Вы на одной волне" : (pct >= 40 ? "Отличный баланс — есть о чём поговорить" : "Противоположности притягиваются"))
                .multilineTextAlignment(.center).foregroundStyle(.secondary)
            ForEach(score.rows) { row in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(row.question).font(.subheadline.weight(.semibold))
                        Spacer()
                        Image(systemName: row.same ? "checkmark.circle.fill" : "xmark.circle")
                            .foregroundStyle(row.same ? Pal.positive : Pal.muted)
                            .accessibilityLabel(row.same ? "Ответы совпали" : "Разные ответы")
                    }
                    Text("\(store.name(.me)): \(row.mine)  ·  \(store.name(.partner)): \(row.theirs)")
                        .font(.caption).foregroundStyle(Pal.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(12).frame(maxWidth: .infinity, alignment: .leading).card()
            }
            newRound(r)
        }
        .onAppear { store.data.compat = CompatResult(percent: pct, date: Date()) }
    }

    private var history: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Прошлые раунды").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            ForEach(finished.prefix(5), id: \.self) { r in
                HStack {
                    Text("Раунд \(r)").font(.subheadline)
                    Spacer()
                    Text(historyScore(r)).font(.subheadline.weight(.semibold).monospacedDigit())
                }
                .padding(12).card()
            }
        }
    }
}

// MARK: - Капсула времени

struct CapsuleView: View {
    @EnvironmentObject var store: Store
    @State private var adding = false
    @State private var opened: TimeCapsule?

    var body: some View {
        Screen {
            if store.data.capsules.isEmpty {
                EmptyState(icon: "envelope", title: "Капсула времени", text: "Напишите письмо в будущее. Откроется только в выбранный день.",
                           action: "Написать письмо", onTap: { adding = true })
            }
            ForEach(store.data.capsules.sorted { $0.opens < $1.opens }) { c in
                let ready = c.opens <= Date()
                HStack(spacing: 10) {
                    if ready {
                        Button { opened = c } label: { capsuleLabel(c, ready: true) }
                            .buttonStyle(PressStyle())
                    } else {
                        capsuleLabel(c, ready: false)
                        HoldTrash { remove(c) }
                    }
                }
                .padding(14).card()
            }
        }
        .pairToolbar(scope: false, add: { adding = true })
        .sheet(isPresented: $adding) { AddCapsuleSheet() }
        .sheet(item: $opened) { c in
            NavigationStack {
                ScrollView {
                    ScratchCard(key: "capsule-" + c.id.uuidString, hint: "Сотрите, чтобы прочитать письмо", tint: store.color(c.from)) {
                        Text(c.text).padding(20).frame(maxWidth: .infinity, minHeight: 260, alignment: .topLeading)
                    }
                    .padding(16)
                }
                    .background(Pal.bg.ignoresSafeArea())
                    .navigationTitle(c.title).navigationBarTitleDisplayMode(.inline)
            }
        }
    }

    private func capsuleLabel(_ c: TimeCapsule, ready: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: ready ? "envelope.open" : "lock.fill")
                .font(.title2).foregroundStyle(Pal.meText)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(c.title).font(.body.weight(.semibold)).foregroundStyle(Pal.ink)
                Text(ready ? "Можно открыть" : "Откроется \(c.opens.formatted(Date.FormatStyle().locale(ruLocale).day().month(.wide).year()))")
                    .font(.caption).foregroundStyle(Pal.muted)
            }
            .fixedSize(horizontal: false, vertical: true)
            .multilineTextAlignment(.leading)
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
    }

    private func remove(_ c: TimeCapsule) {
        guard store.data.capsules.contains(c), c.opens > Date() else { return }
        store.data.capsules.removeAll { $0.id == c.id }
        for id in CapsuleReminder.removalIDs(for: c, remaining: store.data.capsules) {
            Notifier.cancel(id)
        }
    }
}

enum CapsuleReminder {
    static func id(_ capsule: TimeCapsule) -> String { "capsule-" + capsule.id.uuidString }

    static func removalIDs(for capsule: TimeCapsule, remaining: [TimeCapsule], now: Date = Date()) -> [String] {
        let hasOtherLegacy = remaining.contains { $0.id != capsule.id && $0.title == capsule.title && $0.opens > now }
        return hasOtherLegacy ? [id(capsule)] : [id(capsule), "capsule-" + capsule.title]
    }
}

struct AddCapsuleSheet: View {
    @EnvironmentObject var store: Store
    @State private var title = ""
    @State private var text = ""
    @State private var date = Calendar.current.date(byAdding: .year, value: 1, to: Date()) ?? Date()
    @State private var from: Who = .me

    private var earliestDay: Date {
        let calendar = Calendar.current
        let now = Date()
        return calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
    }

    var body: some View {
        let subject = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let letter = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let opens = Calendar.current.startOfDay(for: date)
        FormSheet(title: "Письмо в будущее", canSave: !subject.isEmpty && !letter.isEmpty && opens >= earliestDay, onSave: {
            guard !subject.isEmpty, !letter.isEmpty, opens >= earliestDay else { return }
            let capsule = TimeCapsule(title: subject, text: letter, opens: opens, from: from)
            store.data.capsules.append(capsule)
            if store.p.notifications {
                Notifier.schedule(id: CapsuleReminder.id(capsule), title: "Капсула времени", body: "Письмо можно открыть", at: capsule.opens)
            }
        }) {
            Section {
                TextField("Тема", text: $title)
                TextField("Текст письма", text: $text, axis: .vertical).lineLimit(6...20)
                WhoPicker(who: $from)
            }
            Section("Когда открыть") {
                DatePicker("Дата", selection: $date, in: earliestDay..., displayedComponents: .date)
            }
        }
    }
}

// MARK: - Голосование

struct VoteView: View {
    @EnvironmentObject var store: Store
    @State private var adding = false
    @State private var voter: Who = .me

    var body: some View {
        Screen {
            WhoPicker(who: $voter).padding(12).card()
            if store.data.polls.isEmpty {
                EmptyState(icon: "checkmark.circle", title: "Решаем вместе", text: "Где ужинать, какой фильм, куда поехать — голосуйте.",
                           action: "Создать голосование", onTap: { adding = true })
            }
            ForEach(store.data.polls) { p in
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(p.question).font(.headline)
                        Spacer()
                        HoldTrash { withAnimation { store.data.polls.removeAll { $0.id == p.id } } }
                    }
                    ForEach(p.options) { o in
                        Button { vote(p, o) } label: {
                            HStack {
                                Text(o.text)
                                Spacer()
                                HStack(spacing: 4) { ForEach(o.voters, id: \.self) { Circle().fill(store.color($0)).frame(width: 12, height: 12) } }
                                if o.voters.contains(voter) { Image(systemName: "checkmark.circle.fill").foregroundStyle(store.color(voter)) }
                            }
                            .padding(12).background(Pal.field, in: RoundedRectangle(cornerRadius: Theme.r(12), style: .continuous))
                        }
                        .buttonStyle(PressStyle())
                    }
                }
                .padding(14).card()
            }
        }
        .pairToolbar(scope: false, add: { adding = true })
        .sheet(isPresented: $adding) { AddPollSheet() }
    }

    private func vote(_ p: Poll, _ o: PollOption) {
        guard let pi = store.data.polls.firstIndex(where: { $0.id == p.id }),
              let latest = PollVoting.cast(on: store.data.polls[pi], option: o.id, voter: voter)
        else { return }
        if latest != store.data.polls[pi] { store.data.polls[pi] = latest }
        store.tap()
    }
}

enum PollVoting {
    static func cast(on current: Poll, option: UUID, voter: Who) -> Poll? {
        guard current.options.filter({ $0.id == option }).count == 1 else { return nil }
        var result = current
        for index in result.options.indices {
            if result.options[index].id == option {
                if result.options[index].voters.filter({ $0 == voter }).count != 1 {
                    result.options[index].voters.removeAll { $0 == voter }
                    result.options[index].voters.append(voter)
                }
            } else {
                result.options[index].voters.removeAll { $0 == voter }
            }
        }
        return result
    }

    static func cleanOptions(_ raw: [String]) -> [String] {
        var seen = Set<String>()
        return raw.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    }
}

struct AddPollSheet: View {
    @EnvironmentObject var store: Store
    @State private var question = ""
    @State private var options = ["", ""]

    var body: some View {
        let prompt = question.trimmingCharacters(in: .whitespacesAndNewlines)
        let choices = PollVoting.cleanOptions(options)
        FormSheet(title: "Голосование", canSave: !prompt.isEmpty && choices.count >= 2, onSave: {
            guard !prompt.isEmpty, choices.count >= 2 else { return }
            store.data.polls.insert(Poll(question: prompt, options: choices.map { PollOption(text: $0) }), at: 0)
        }) {
            Section { TextField("Вопрос", text: $question) }
            Section("Варианты") {
                ForEach(options.indices, id: \.self) { i in TextField("Вариант \(i + 1)", text: $options[i]) }
                Button("Добавить вариант") { options.append("") }
            }
        }
    }
}

// MARK: - Подарочный радар

struct RadarView: View {
    @EnvironmentObject var store: Store
    @State private var adding = false

    var body: some View {
        let partnerWishes = store.data.wishes.filter { $0.owner == .partner && !$0.got && !$0.reserved }
        Screen {
            if !partnerWishes.isEmpty {
                SectionTitle("Хотелки: \(store.name(.partner))", color: store.partnerColor)
                ForEach(partnerWishes) { w in
                    HStack {
                        Text(w.title).font(.body.weight(.medium))
                        Spacer()
                        if !w.price.isEmpty { Chip(text: w.price + " ₽") }
                    }
                    .padding(14).card()
                }
            }
            SectionTitle("Мои идеи")
            if store.data.gifts.isEmpty {
                EmptyState(icon: "dot.radiowaves.left.and.right", title: "Подарочный радар",
                           text: "Записывайте идеи подарков, когда они приходят. Тайно — их увидите только вы.",
                           action: "Добавить идею", onTap: { adding = true })
            }
            ForEach(store.data.gifts) { g in
                HStack(spacing: 12) {
                    Button {
                        if let i = store.data.gifts.firstIndex(where: { $0.id == g.id }) { store.data.gifts[i].bought.toggle() }
                    } label: {
                        Image(systemName: g.bought ? "checkmark.circle.fill" : "circle").font(.title3)
                            .foregroundStyle(g.bought ? store.meColor : Color.secondary)
                    }.buttonStyle(PressStyle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text(g.title).strikethrough(g.bought)
                        if !g.occasion.isEmpty { Text(g.occasion).font(.caption).foregroundStyle(.secondary) }
                    }
                    Spacer()
                    if !g.price.isEmpty { Chip(text: g.price + " ₽") }
                    Button(role: .destructive) { store.data.gifts.removeAll { $0.id == g.id } } label: {
                        Image(systemName: "xmark").font(.caption).foregroundStyle(.tertiary)
                    }
                }
                .padding(14).card()
            }
        }
        .pairToolbar(scope: false, add: { adding = true })
        .sheet(isPresented: $adding) { AddGiftSheet() }
    }
}

struct AddGiftSheet: View {
    @EnvironmentObject var store: Store
    @State private var title = ""
    @State private var occasion = ""
    @State private var price = ""

    var body: some View {
        FormSheet(title: "Идея подарка", canSave: !title.isEmpty, onSave: {
            store.data.gifts.append(GiftIdea(title: title, occasion: occasion, price: price))
        }) {
            TextField("Что подарить?", text: $title)
            TextField("Повод (день рождения, годовщина)", text: $occasion)
            TextField("Примерная цена, ₽", text: $price).keyboardType(.numberPad)
        }
    }
}

// MARK: - Наши даты (новое)

struct DaysView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dynamicTypeSize) private var type
    @ScaledMetric(relativeTo: .largeTitle) private var numberSize: CGFloat = 72

    private var milestoneLayout: AnyLayout {
        type >= .xLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: 8))
    }

    var body: some View {
        let c = Calendar.current
        let comps = c.dateComponents([.year, .month, .day], from: c.startOfDay(for: store.p.start), to: c.startOfDay(for: Date()))
        let milestones = [100, 200, 365, 500, 730, 1000, 1500, 2000, 3000, 3650]
        Screen {
            VStack(spacing: 6) {
                ViewThatFits(in: .horizontal) {
                    Text("\(store.daysTogether)").font(.system(size: numberSize, weight: .semibold)).fixedSize()
                    Text("\(store.daysTogether)").font(.largeTitle.bold()).fixedSize()
                    Text("\(store.daysTogether)").font(.title2.bold()).fixedSize(horizontal: false, vertical: true)
                }
                Text("дней вместе").foregroundStyle(Pal.ink2)
                Text("\(comps.year ?? 0) г. \(comps.month ?? 0) мес. \(comps.day ?? 0) дн.")
                    .font(.footnote.monospaced()).foregroundStyle(Pal.muted)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity).padding(24).card()

            SectionTitle("Ближайшие рубежи")
            ForEach(milestones, id: \.self) { m in
                let date = c.date(byAdding: .day, value: m, to: store.p.start) ?? Date()
                let left = m - store.daysTogether
                milestoneLayout {
                    Text("\(m) дней").font(.body.weight(.semibold))
                        .foregroundStyle(left > 0 ? Pal.ink : Pal.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                    if type < .xLarge { Spacer(minLength: 0) }
                    Text(left > 0 ? "через \(left) дн. · \(date.formatted(Date.FormatStyle().locale(ruLocale).day().month().year()))" : "было \(date.formatted(Date.FormatStyle().locale(ruLocale).day().month().year()))")
                        .font(.caption).foregroundStyle(Pal.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    Image(systemName: left > 0 ? "hourglass" : "checkmark.seal.fill")
                        .foregroundStyle(left > 0 ? Pal.muted : Pal.partnerText)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14).card()
            }
        }
        .navigationTitle("Наши даты")
    }
}

// MARK: - Настроение (новое)

struct MoodView: View {
    @EnvironmentObject var store: Store
    private let moods = ["😞", "😕", "😐", "🙂", "😍"]

    private func current(_ w: Who) -> Int? {
        store.data.moods.first { $0.day == Date().dayKey && $0.who == w }?.mood
    }

    var body: some View {
        Screen {
            ForEach(Who.allCases, id: \.self) { w in
                VStack(alignment: .leading, spacing: 12) {
                    SectionTitle("Как дела у \(store.name(w))?", color: store.color(w))
                    HStack {
                        ForEach(moods.indices, id: \.self) { i in
                            Button { set(w, i) } label: {
                                Text(moods[i]).font(.system(size: 34)).frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                                    .background(current(w) == i ? store.color(w).opacity(0.3) : Color.clear, in: RoundedRectangle(cornerRadius: Theme.r(14), style: .continuous))
                            }
                            .buttonStyle(PressStyle())
                        }
                    }
                }
                .padding(14).card()
            }
            SectionTitle("Последние дни")
            let days = Array(Set(store.data.moods.map(\.day))).sorted(by: >).prefix(7)
            if days.isEmpty { Text("Отмечайте настроение каждый день — тут появится история.").font(.footnote).foregroundStyle(.secondary) }
            ForEach(Array(days), id: \.self) { d in
                HStack {
                    Text(d).font(.caption.monospaced()).foregroundStyle(.secondary)
                    Spacer()
                    ForEach(Who.allCases, id: \.self) { w in
                        if let m = store.data.moods.first(where: { $0.day == d && $0.who == w }) {
                            Text(moods[m.mood])
                        } else { Text("·").foregroundStyle(.tertiary) }
                    }
                }
                .padding(14).card()
            }
        }
        .navigationTitle("Настроение")
    }

    private func set(_ w: Who, _ i: Int) {
        let day = Date().dayKey
        let id = day + w.rawValue
        if let idx = store.data.moods.firstIndex(where: { $0.id == id }) { store.data.moods[idx].mood = i }
        else { store.data.moods.append(MoodEntry(id: id, day: day, who: w, mood: i)) }
        store.tap()
    }
}

// MARK: - Идеи свиданий (новое)

private let dateIdeas = [
    "Ужин при свечах дома", "Кино под открытым небом", "Пикник в парке", "Вечер настолок",
    "Кулинарный мастер-класс", "Прогулка по незнакомому району", "Поход на каток", "Фотосессия друг другу",
    "Готовим блюдо другой страны", "Закат на крыше", "Квест-комната", "Тематический вечер: фильмы 90-х",
    "Музей или выставка", "Поездка за город на день", "Вечер без телефонов", "Купить билеты на концерт",
    "Мини-путешествие на выходные", "Спа-вечер дома", "Рисуем портреты друг друга", "Поход по кофейням"
]

struct DatesView: View {
    @EnvironmentObject var store: Store
    @State private var idea = "Нажмите «Крутить»"
    @State private var added = false

    var body: some View {
        Screen {
            VStack(spacing: 18) {
                Text("🎲").font(.system(size: 60))
                Text(idea).font(.title2.weight(.semibold)).multilineTextAlignment(.center).frame(minHeight: 70)
                Button { roll() } label: { Text("Крутить").bigButton() }
                if idea != "Нажмите «Крутить»" {
                    Button {
                        store.data.tasks.insert(TaskItem(title: idea), at: 0)
                        added = true
                        store.success()
                    } label: { Label(added ? "Добавлено в задачи" : "В задачи", systemImage: added ? "checkmark" : "plus") }
                    .disabled(added)
                }
            }
            .frame(maxWidth: .infinity).padding(20).card()
        }
        .navigationTitle("Идеи свиданий")
    }

    private func roll() {
        store.tap()
        added = false
        withAnimation { idea = dateIdeas.randomElement() ?? idea }
    }
}
