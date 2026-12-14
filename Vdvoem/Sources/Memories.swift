import SwiftUI

// MARK: - Фотолента

struct MemoriesView: View {
    @VDMotionActive private var motionActive
    @EnvironmentObject var store: Store
    @State private var composing = false
    @State private var opened: PhotoItem?

    var body: some View {
        let photos = store.data.photos.sorted { $0.date > $1.date }
        let reactions = VDPhotoIndex.reactions(store.data.reactions)
        Screen {
            if photos.isEmpty {
                EmptyState(icon: "photo.on.rectangle.angled", title: "Ваши воспоминания",
                           text: "Делитесь фото — партнёр увидит их сразу и сможет ответить реакцией.",
                           action: "Добавить фото", onTap: { composing = true })
            } else {
                LazyVStack(spacing: 12) {
                    ForEach(photos) { p in
                        card(p, reactions: reactions[p.id] ?? .init())
                            .transition(.asymmetric(insertion: .scale(scale: 0.92).combined(with: .opacity), removal: .opacity))
                    }
                }
            }
        }
        .navigationTitle("Воспоминания")
        .animation(motionActive ? Motion.spring : nil, value: store.data.photos.count)
        .pairToolbar(scope: false) { composing = true }
        .sheet(isPresented: $composing) { PhotoComposer().environmentObject(store).environmentObject(store.sync) }
        .fullScreenCover(item: $opened) { p in PhotoViewer(photo: p).environmentObject(store) }
    }

    private func card(_ p: PhotoItem, reactions: VDPhotoIndex.Reactions) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Circle().fill(store.color(p.who)).frame(width: 10, height: 10)
                Text(store.name(p.who)).font(.subheadline.weight(.semibold))
                Spacer()
                Text(p.date.agoText).font(.caption).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14).padding(.top, 12)

            RemoteImage(media: p.media, file: p.file)
                .aspectRatio(CGFloat(min(max(p.ratio, 0.75), 1.6)), contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: Theme.r(16), style: .continuous))
                .padding(.horizontal, 10)
                .doubleTapHeart {
                    if store.data.reactions.first(where: { $0.photo == p.id && $0.who == .me })?.emoji != "❤️" {
                        withAnimation(motionActive ? Motion.spring : nil) { store.react(p.id, emoji: "❤️") }
                    }
                }
                .onTapGesture { opened = p }

            if !p.caption.isEmpty {
                Text(p.caption).font(.body).padding(.horizontal, 14)
            }
            ReactionBar(photo: p, reactions: reactions).padding(.horizontal, 12).padding(.bottom, 12)
        }
        .card()
        .contextMenu {
            if p.who == .me {
                Button("Удалить", role: .destructive) { withAnimation(motionActive ? Motion.curve(0.22) : nil) { store.deletePhoto(p) } }
            }
        }
    }
}

struct ReactionBar: View {
    @VDMotionActive private var motionActive
    @EnvironmentObject var store: Store
    let photo: PhotoItem
    let reactions: VDPhotoIndex.Reactions

    var body: some View {
        HStack(spacing: 6) {
            // 6 × 44 пт и ответ партнёра на узком iPhone не всегда помещаются.
            // Сохраняем доступными все реакции, не сжимая зоны нажатия.
            ViewThatFits(in: .horizontal) {
                buttons(reactionEmojis[...])
                VStack(alignment: .leading, spacing: 2) {
                    buttons(reactionEmojis.prefix(3))
                    buttons(reactionEmojis.dropFirst(3))
                }
            }
            Spacer(minLength: 0)
            if let t = reactions.theirs {
                HStack(spacing: 4) {
                    Circle().fill(store.partnerColor).frame(width: 7, height: 7)
                    Text(t).font(.system(size: 20))
                }
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(store.partnerColor.opacity(0.18), in: Capsule())
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("\(store.name(.partner)): \(t)"))
                .transition(.scale.combined(with: .opacity))
            }
        }
    }

    private func buttons(_ emojis: ArraySlice<String>) -> some View {
        HStack(spacing: 2) {
            ForEach(emojis, id: \.self) { e in
                let selected = reactions.mine == e
                Button {
                    withAnimation(motionActive ? Motion.spring : nil) { store.react(photo.id, emoji: e) }
                    store.sfx(.pop)
                } label: {
                    Text(e).font(.system(size: 20))
                        .frame(width: 38, height: 34)
                        .background(selected ? store.meColor.opacity(0.25) : Pal.field.opacity(0.6), in: Capsule())
                        .scaleEffect(selected && motionActive ? 1.12 : 1)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel(Text(selected ? "Убрать реакцию \(e)" : "Реакция \(e)"))
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }
}

struct PhotoViewer: View {
    @VDMotionActive private var motionActive
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    let photo: PhotoItem
    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            RemoteImage(media: photo.media, file: photo.file, thumb: nil, contentMode: .fit)
                .scaleEffect(scale)
                .gesture(MagnificationGesture()
                    .onChanged { scale = max(1, min(4, lastScale * $0)) }
                    .onEnded { _ in
                        lastScale = scale
                        if scale < 1.05 {
                            withAnimation(motionActive ? Motion.curve(0.16) : nil) { scale = 1; lastScale = 1 }
                        }
                    })
                .onTapGesture(count: 2) {
                    withAnimation(motionActive ? Motion.curve(0.24) : nil) {
                        scale = scale > 1 ? 1 : 2.5
                        lastScale = scale
                    }
                }
            Button { dismiss() } label: {
                Image(systemName: "xmark.circle.fill").font(.system(size: 32)).symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.white).padding(16)
            }
            .accessibilityLabel("Закрыть фото")
        }
    }
}
