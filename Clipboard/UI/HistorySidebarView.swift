import AppKit
import SwiftUI

struct HistorySidebarView: View {
    @Bindable var model: AppModel
    let isCollapsed: Bool
    let onToggleCollapse: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 22, height: 22)
                if !isCollapsed {
                    Text("ABPocket")
                        .font(.system(size: 13, weight: .semibold))
                    Spacer()
                }
                Button(action: onToggleCollapse) {
                    Image(systemName: "sidebar.leading")
                        .font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(.plain)
                .help(isCollapsed ? "Развернуть сайдбар" : "Свернуть сайдбар")
            }
            .padding(.horizontal, 8)
            .frame(height: 34)

            SidebarRow(
                title: "Вся история",
                systemImage: "clock.arrow.circlepath",
                count: model.allItems.count,
                isSelected: !model.favoritesOnly && model.selectedKind == nil && model.selectedSourceIdentifier == nil,
                isCollapsed: isCollapsed,
                action: model.showAllHistory
            )

            SidebarRow(
                title: "Избранное",
                systemImage: "star.fill",
                count: model.allItems.filter(\.isFavorite).count,
                isSelected: model.favoritesOnly,
                isCollapsed: isCollapsed,
                tint: .yellow,
                action: model.showFavorites
            )

            if !isCollapsed {
                sectionTitle("ТИП")
            } else {
                Divider().padding(.vertical, 2)
            }

            ForEach(ClipboardItemKind.allCases) { kind in
                SidebarRow(
                    title: kind.title,
                    systemImage: kind.symbolName,
                    count: model.allItems.filter { $0.kind == kind }.count,
                    isSelected: model.selectedKind == kind,
                    isCollapsed: isCollapsed,
                    action: { model.toggleKind(kind) }
                )
            }

            if !isCollapsed {
                sectionTitle("ПРОГРАММА")
            } else {
                Divider().padding(.vertical, 2)
            }

            ScrollView {
                LazyVStack(spacing: 3) {
                    ForEach(model.sources.prefix(isCollapsed ? 7 : 12)) { source in
                        Button {
                            model.toggleSource(source.id)
                        } label: {
                            HStack(spacing: 8) {
                                Image(nsImage: SourceApplicationResolver.icon(for: source.bundleIdentifier))
                                    .resizable()
                                    .frame(width: 18, height: 18)
                                if !isCollapsed {
                                    Text(source.name)
                                        .font(.system(size: 12.5))
                                        .lineLimit(1)
                                    Spacer()
                                    Text(source.count, format: .number)
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                }
                            }
                            .padding(.horizontal, isCollapsed ? 10 : 8)
                            .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
                            .background(
                                model.selectedSourceIdentifier == source.id ? Color.primary.opacity(0.14) : .clear,
                                in: RoundedRectangle(cornerRadius: 7)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(source.name)
                    }
                }
            }

            Spacer(minLength: 4)

            if !isCollapsed {
                Text("⌥⌘V · открыть")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 8)
            }
        }
        .padding(8)
        .background(Color.black.opacity(0.12))
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 10, weight: .semibold))
            .tracking(0.55)
            .foregroundStyle(.tertiary)
            .padding(.horizontal, 8)
            .padding(.top, 4)
    }
}
