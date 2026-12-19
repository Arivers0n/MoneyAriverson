import SwiftUI

/// Входящие ссылки ждут разблокировки и завершения подключения. Не меняют порядок панели.
@MainActor
final class VDLinkQueue: ObservableObject {
    @Published var pending: Module?

    func open(_ url: URL) {
        guard url.scheme?.lowercased() == "vdvoem-amsterdam", let host = url.host?.lowercased() else { return }
        let aliases = ["home": "today", "capsules": "capsule", "polls": "vote", "photos": "memories"]
        guard let target = Module(rawValue: aliases[host] ?? host) else { return }
        pending = target
    }
}

struct VDLinkedScreen: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: Store
    @StateObject private var dock = DockState()
    @StateObject private var dial = DialState()
    let target: Module

    var body: some View {
        NavigationStack {
            Group {
                if store.active.contains(target) {
                    ModuleView(module: target)
                } else {
                    ContentUnavailableView("Раздел выключен", systemImage: "eye.slash")
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }
                }
            }
        }
        .overlay { DialOverlay() }
        .overlay { ToastHost() }
        .environmentObject(dock)
        .environmentObject(dial)
        .environment(\.screenActive, true)
    }
}

/// Для iPad важна ширина *окна*, а не модель устройства. Узкое окно получает тот же док, что iPhone.
struct VDSidebar: View {
    @EnvironmentObject private var store: Store
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var solid
    @Namespace private var selection
    let tabs: [AppTab]
    @Binding var selected: String
    let expanded: Bool

    private var palette: TodayPalette { TodayPalette.make(store, scheme) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) {
                    PairMark(size: 19)
                    if expanded {
                        Text("Вдвоём").font(.title3.bold()).foregroundStyle(palette.ink)
                    }
                }
                .frame(maxWidth: .infinity, alignment: expanded ? .leading : .center)
                .padding(.horizontal, expanded ? 12 : 0)
                .padding(.vertical, 16)

                ForEach(tabs) { tab in item(tab) }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 16)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(width: expanded ? 188 : 82)
        .background {
            if solid { palette.card.ignoresSafeArea() }
            else { Rectangle().fill(.thinMaterial).ignoresSafeArea() }
        }
        .overlay(alignment: .trailing) { Divider().ignoresSafeArea() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Разделы")
    }

    private func item(_ tab: AppTab) -> some View {
        let active = selected == tab.id
        return Button {
            guard !active else { return }
            store.tap()
            selected = tab.id
        } label: {
            HStack(spacing: 10) {
                Image(systemName: tab.symbol)
                    .symbolVariant(active ? .fill : .none)
                    .font(.system(size: 20, weight: .medium))
                    .frame(width: 24)
                if expanded {
                    Text(tab.title)
                        .font(.subheadline.weight(active ? .semibold : .regular))
                        .fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(.leading)
                }
            }
            .padding(.horizontal, expanded ? 12 : 4)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 50, alignment: expanded ? .leading : .center)
            .foregroundStyle(active ? palette.ink : palette.muted)
            .background {
                if active {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(HSB.mix(palette.card, palette.me, palette.dark ? 0.21 : 0.13))
                        .matchedGeometryEffect(id: "railSelection", in: selection)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: selected)
        .accessibilityLabel(tab.title)
        .accessibilityIdentifier("tab." + tab.id)
        .accessibilityAddTraits(active ? .isSelected : [])
        .help(tab.title)
    }
}

/// Повреждённая история не должна выглядеть как новая установка или пустой профиль.
struct StorageRecovery: View {
    @EnvironmentObject private var store: Store
    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                Image(systemName: "externaldrive.badge.exclamationmark")
                    .font(.largeTitle).accessibilityHidden(true)
                Text("Историю не удалось открыть")
                    .font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Text(store.persistenceIssue ?? "Не удалось прочитать данные")
                    .fixedSize(horizontal: false, vertical: true)
                Button("Попробовать снова") { store.retryPersistence() }
                    .buttonStyle(.borderedProminent).controlSize(.large)
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 24)
            .frame(maxWidth: 480)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 56)
        }
    }
}

struct StorageWarning: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dynamicTypeSize) private var type
    var body: some View {
        let layout = type.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 12))
        layout {
            Text("Изменения ещё не сохранены. Не закрывайте приложение.")
                .font(.subheadline.weight(.medium))
                .fixedSize(horizontal: false, vertical: true)
            Button("Повторить") { store.retryPersistence() }
                .frame(minHeight: 44)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .background(Color(uiColor: .secondarySystemBackground))
        .accessibilityElement(children: .contain)
    }
}
