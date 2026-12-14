import SwiftUI
import AVFoundation
import AVKit
import UIKit

// MARK: - Запись голоса

@MainActor
final class VoiceRecorder: NSObject, ObservableObject {
    @Published private(set) var recording = false
    @Published private(set) var requesting = false
    @Published private(set) var sending = false
    @Published private(set) var hasDraft = false
    @Published private(set) var seconds: Double = 0
    @Published private(set) var level: CGFloat = 0
    @Published private(set) var live: [CGFloat] = Array(repeating: 0.04, count: 36)
    @Published private(set) var issue: String?
    private var samples: [Float] = []
    private var rec: AVAudioRecorder?
    private var timer: Timer?
    private var request: UUID?
    private var pairID: String?
    private var draft: Data?

    /// Одно разрешение, одна запись. Отпущенная до системного запроса кнопка не включает микрофон.
    func start(for sync: SyncEngine) async {
        guard !recording, !requesting, !sending, !hasDraft else { return }
        guard Demo.screen == nil else { issue = "Микрофон отключён в деморежиме."; return }
        guard let id = sync.pair?.id, sync.status != .waitingPartner else {
            issue = "Для голосовых сообщений нужно подключить пару."
            return
        }
        let ticket = UUID()
        request = ticket
        requesting = true
        issue = nil
        let ok: Bool = await withCheckedContinuation { c in
            AVAudioApplication.requestRecordPermission { c.resume(returning: $0) }
        }
        guard request == ticket else { return }
        request = nil
        requesting = false
        guard !Task.isCancelled, id == sync.pair?.id else { return }
        guard ok else {
            issue = "Разрешите «Вдвоём» доступ к микрофону в настройках устройства."
            return
        }
        MediaPlayer.shared.stop()
        let session = AVAudioSession.sharedInstance()
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("voice-\(UUID().uuidString).m4a")
        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: 24000, AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: 32000
        ]
        do {
            try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
            try session.setActive(true)
            let recorder = try AVAudioRecorder(url: file, settings: settings)
            recorder.isMeteringEnabled = true
            guard recorder.record(forDuration: 300) else {
                throw CocoaError(.fileWriteUnknown)
            }
            rec = recorder
        } catch {
            resetAudio()
            try? FileManager.default.removeItem(at: file)
            issue = "Не удалось начать запись. Проверьте микрофон и свободное место."
            return
        }
        pairID = id
        recording = true
        seconds = 0
        samples = []
        live = Array(repeating: 0.04, count: 36)
        startMetering()
    }

    private func startMetering() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            Task { @MainActor in self.sample() }
        }
    }

    private func sample() {
        guard let r = rec, recording else { return }
        if !r.isRecording || r.currentTime >= 300 {
            finishCapture()
            return
        }
        r.updateMeters()
        seconds = r.currentTime
        let l = max(0, min(1, (r.averagePower(forChannel: 0) + 48) / 48))
        level = CGFloat(l)
        samples.append(Float(l))
        live.removeFirst()
        live.append(max(0.04, CGFloat(l)))
    }

    /// Форма голоса: 44 столбика 0...31 (берётся самый громкий момент каждого отрезка).
    func wave(bars: Int = 44) -> [Int] {
        guard !samples.isEmpty else { return Array(repeating: 6, count: bars) }
        var out: [Int] = []
        let n = samples.count
        for i in 0..<bars {
            let a = i * n / bars, b = max(a + 1, (i + 1) * n / bars)
            let m = samples[a..<min(b, n)].max() ?? 0
            out.append(Int((pow(Double(m), 0.8) * 31).rounded()))
        }
        return out
    }

    private func resetAudio() {
        let session = AVAudioSession.sharedInstance()
        try? session.setActive(false, options: [.notifyOthersOnDeactivation])
        try? session.setCategory(.ambient, options: [.mixWithOthers])
    }

    func cancel() {
        guard !sending else { return }
        request = nil
        requesting = false
        timer?.invalidate()
        timer = nil
        if let recorder = rec {
            recorder.stop()
            try? FileManager.default.removeItem(at: recorder.url)
            resetAudio()
        }
        rec = nil
        recording = false
        draft = nil
        hasDraft = false
        pairID = nil
        issue = nil
        seconds = 0
        samples = []
        level = 0
    }

    func suspend() {
        if requesting { request = nil; requesting = false }
        if recording { finishCapture() }
        if MediaPlayer.shared.playingId != nil { MediaPlayer.shared.stop() }
    }

    private func finishCapture() {
        guard let recorder = rec else { return }
        timer?.invalidate()
        timer = nil
        let duration = min(300, max(seconds, recorder.currentTime))
        recorder.stop()
        rec = nil
        recording = false
        level = 0
        resetAudio()
        defer { try? FileManager.default.removeItem(at: recorder.url) }
        guard duration >= 0.6 else { issue = "Слишком коротко. Запишите хотя бы секунду."; return }
        guard let data = try? Data(contentsOf: recorder.url), !data.isEmpty else {
            issue = "Запись не удалось прочитать. Попробуйте ещё раз."
            return
        }
        seconds = duration
        draft = data
        hasDraft = true
    }

    /// Повтор всегда относится к тому же черновику и той же паре; сам файл остаётся лишь в памяти.
    func submit(using store: Store) async {
        guard !sending else { return }
        if requesting { cancel(); return }
        if recording { finishCapture() }
        guard let data = draft, let id = pairID, Demo.screen == nil else { return }
        guard store.sync.pair?.id == id else { cancel(); return }
        sending = true
        issue = nil
        defer { sending = false }
        do {
            let r = try await store.sync.upload(data: data, name: "voice.m4a", mime: "audio/mp4")
            guard !Task.isCancelled, store.sync.pair?.id == id else { throw CancellationError() }
            var m = ChatMessage(text: "🎤 Голосовое", from: .me)
            m.media = r.id
            m.file = r.file
            m.kind = "voice"
            m.dur = seconds
            m.wave = wave()
            store.data.messages.append(m)
            draft = nil
            pairID = nil
            hasDraft = false
            store.sfx(.send)
        } catch {
            if error is CancellationError || store.sync.pair?.id != id {
                draft = nil; hasDraft = false; pairID = nil
                issue = "Отправка отменена: соединение изменилось."
            } else {
                issue = "Не отправлено. Черновик доступен на этом экране."
            }
        }
    }
}

struct VoiceDraftControls: View {
    @ObservedObject var voice: VoiceRecorder
    @EnvironmentObject private var store: Store
    @Environment(\.dynamicTypeSize) private var type
    @State private var confirmDiscard = false

    var body: some View {
        VStack(spacing: 4) {
            if let issue = voice.issue {
                Text(issue).font(.footnote.weight(.medium))
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 12)
            }
            if voice.sending {
                ProgressView("Отправка…").frame(minHeight: 44)
            } else if voice.hasDraft {
                let arrangement = type.isAccessibilitySize
                    ? AnyLayout(VStackLayout(spacing: 6))
                    : AnyLayout(HStackLayout(spacing: 12))
                arrangement {
                    Button(role: .destructive) { confirmDiscard = true } label: {
                        Image(systemName: "trash").frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Удалить голосовой черновик")
                    Text(mmss(voice.seconds)).font(.body.monospacedDigit())
                    Button(voice.issue == nil ? "Отправить" : "Повторить") {
                        Task { await voice.submit(using: store) }
                    }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                }
                .confirmationDialog("Удалить запись?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                    Button("Удалить", role: .destructive) { voice.cancel() }
                    Button("Отмена", role: .cancel) {}
                }
            }
        }
    }
}

// MARK: - Воспроизведение

@MainActor
final class MediaPlayer: ObservableObject {
    static let shared = MediaPlayer()
    @Published var playingId: UUID?
    @Published var progress: Double = 0
    private(set) var player: AVPlayer?
    private var obs: Any?
    private var end: NSObjectProtocol?
    private var failure: NSObjectProtocol?

    func toggle(id: UUID, url: URL) {
        if playingId == id { stop(); return }
        stop()
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        try? AVAudioSession.sharedInstance().setActive(true)
        let p = AVPlayer(url: url)
        player = p; playingId = id; progress = 0
        obs = p.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.1, preferredTimescale: 600), queue: .main) { [weak self, weak p] t in
            guard let d = p?.currentItem?.duration.seconds, d.isFinite, d > 0 else { return }
            Task { @MainActor in
                guard let self, let p, self.player === p, t.seconds.isFinite else { return }
                self.progress = min(1, max(0, t.seconds / d))
            }
        }
        end = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: p.currentItem, queue: .main) { [weak self, weak p] _ in
            Task { @MainActor in
                guard let self, let p, self.player === p else { return }
                self.stop()
            }
        }
        failure = NotificationCenter.default.addObserver(forName: .AVPlayerItemFailedToPlayToEndTime, object: p.currentItem, queue: .main) { [weak self, weak p] _ in
            Task { @MainActor in
                guard let self, let p, self.player === p else { return }
                self.stop()
                Toasts.shared.show("Не удалось воспроизвести запись", symbol: "speaker.slash")
            }
        }
        p.play()
    }

    func seek(id: UUID, fraction: Double) {
        guard playingId == id, let p = player, let d = p.currentItem?.duration.seconds, d.isFinite, d > 0 else { return }
        p.seek(to: CMTime(seconds: d * max(0, min(1, fraction)), preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        progress = max(0, min(1, fraction))
    }

    func stop() {
        if let o = obs { player?.removeTimeObserver(o) }
        if let e = end { NotificationCenter.default.removeObserver(e) }
        if let failure { NotificationCenter.default.removeObserver(failure) }
        obs = nil; end = nil; failure = nil
        player?.pause(); player = nil
        playingId = nil; progress = 0
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
    }
}

func mmss(_ s: Double) -> String {
    let n = Int(min(86400, max(0, s.isFinite ? s.rounded() : 0)))
    return String(format: "%d:%02d", n / 60, n % 60)
}

// MARK: - Пузырь голосового

/// Столбики голоса: проигранная часть заливается цветом, рядом с головкой столбики «пружинят».
struct WaveBars: View {
    @VDMotionActive private var motionActive
    let bars: [Int]
    let progress: Double
    let active: Bool
    let on: Color

    var body: some View {
        GeometryReader { g in
            let n = max(1, bars.count)
            let step = max(0, g.size.width) / CGFloat(n)
            let gap = min(2, step * 0.37)
            let w = max(0, step - gap)
            HStack(alignment: .center, spacing: gap) {
                ForEach(bars.indices, id: \.self) { i in
                    let f = Double(i) / Double(max(1, n - 1))
                    let played = f <= progress
                    let near = active && motionActive ? max(0, 1 - abs(f - progress) * 9) : 0
                    let h = max(4, g.size.height * (0.16 + 0.84 * CGFloat(max(0, min(31, bars[i]))) / 31))
                    Capsule()
                        .fill(on.opacity(!active || played ? 1 : 0.70))
                        .frame(width: w, height: h * (1 + 0.28 * CGFloat(near)))
                        .animation(motionActive ? .spring(response: 0.25, dampingFraction: 0.6) : nil, value: near > 0.2)
                }
            }
            .frame(maxHeight: .infinity)
        }
    }
}

func fallbackWave(_ id: UUID, bars: Int = 44) -> [Int] {
    var h = UInt64(truncatingIfNeeded: id.uuidString.hashValue)
    return (0..<bars).map { _ in
        h = h &* 6364136223846793005 &+ 1442695040888963407
        return 6 + Int((h >> 33) % 20)
    }
}

struct VoiceBubble: View {
    @VDMotionActive private var motionActive
    @EnvironmentObject var store: Store
    @ObservedObject private var mp = MediaPlayer.shared
    @Environment(\.dynamicTypeSize) private var type
    let m: ChatMessage

    private var metadata: AnyLayout {
        type >= .xLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 3))
            : AnyLayout(HStackLayout(spacing: 8))
    }

    var body: some View {
        let c = store.color(m.from)
        let on = c.onAccent
        let ink = m.from == .me ? Pal.meText : Pal.partnerText
        let playing = mp.playingId == m.id
        let src = m.wave ?? []
        let bars = src.count >= 8 ? Array(src.prefix(64)) : fallbackWave(m.id)
        let left = max(0, (m.dur ?? 0) * (1 - (playing ? mp.progress : 0)))
        let duration = mmss(playing ? left : (m.dur ?? 0))
        HStack(spacing: 10) {
            Button {
                if Demo.screen == nil, let mid = m.media, let f = m.file, let u = ImageCache.url(media: mid, file: f, thumb: nil) {
                    store.tap(); mp.toggle(id: m.id, url: u)
                } else {
                    Toasts.shared.show("Запись недоступна", symbol: "speaker.slash")
                }
            } label: {
                ZStack {
                    Circle().fill(c)
                    Image(systemName: playing ? "stop.fill" : "play.fill")
                        .font(.system(size: 14, weight: .bold)).foregroundStyle(on)
                        .contentTransition(motionActive ? .symbolEffect(.replace) : .identity)
                }
                .frame(width: 44, height: 44)
                .scaleEffect(playing && motionActive ? 1.06 : 1)
                .animation(motionActive ? .spring(response: 0.3, dampingFraction: 0.55) : nil, value: playing)
            }.buttonStyle(PressStyle())
            .accessibilityLabel(playing ? "Остановить запись" : "Воспроизвести запись")
            .accessibilityHint("Автор: \(store.name(m.from))")
            metadata {
                if playing {
                    scrubber(bars: bars, ink: ink)
                } else {
                    WaveBars(bars: bars, progress: 0, active: false, on: ink)
                        .frame(minWidth: 48, maxWidth: 150, minHeight: 26, maxHeight: 26)
                        .frame(height: 44)
                }
                Text(duration).font(.footnote.weight(.semibold)).monospacedDigit()
                    .foregroundStyle(Color.primary)
                    .fixedSize().contentTransition(.numericText())
                    .accessibilityLabel(playing ? "Осталось \(duration)" : "Длительность записи \(duration)")
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background(Pal.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func scrubber(bars: [Int], ink: Color) -> some View {
        GeometryReader { g in
            WaveBars(bars: bars, progress: mp.progress, active: true, on: ink)
                .frame(height: 26).frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                    mp.seek(id: m.id, fraction: Double(v.location.x / max(1, g.size.width)))
                })
        }
        .frame(minWidth: 48, maxWidth: 150, minHeight: 44, maxHeight: 44)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Перемотка записи")
        .accessibilityValue("\(Int((mp.progress * 100).rounded())) %")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: mp.seek(id: m.id, fraction: mp.progress + 0.1)
            case .decrement: mp.seek(id: m.id, fraction: mp.progress - 0.1)
            @unknown default: break
            }
        }
    }
}

/// Живая запись: пульсирующая точка и бегущие столбики голоса.
struct RecordingWave: View {
    @VDMotionActive private var motionActive
    @ObservedObject var voice: VoiceRecorder
    let color: Color

    var body: some View {
        HStack(spacing: 10) {
            Circle().fill(.red).frame(width: 9, height: 9)
                .scaleEffect(motionActive ? 1 + voice.level * 0.8 : 1)
                .shadow(color: .red.opacity(0.6), radius: motionActive ? 4 + voice.level * 6 : 0)
                .animation(motionActive ? .easeOut(duration: 0.08) : nil, value: voice.level)
            Text(mmss(voice.seconds)).font(.body.monospacedDigit())
            GeometryReader { g in
                let step = max(0, g.size.width) / CGFloat(max(1, voice.live.count))
                HStack(alignment: .center, spacing: step * 0.36) {
                    ForEach(Array(voice.live.enumerated()), id: \.offset) { i, v in
                        Capsule().fill(color.opacity(0.35 + 0.65 * Double(i) / 36))
                            .frame(width: step * 0.64, height: max(4, g.size.height * v))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                .animation(motionActive ? .linear(duration: 0.05) : nil, value: voice.live)
            }
            .frame(height: 26)
        }
    }
}
