import AppKit
import SwiftUI

struct ClipboardCardView: View {
    @Bindable var model: AppModel
    let item: ClipboardItem
    let isSelected: Bool
    let layout: HistoryLayout
    @State private var isHovering = false

    var body: some View {
        Group {
            switch layout {
            case .grid:
                gridCard
            case .list:
                listRow
            }
        }
        .simultaneousGesture(TapGesture().onEnded { model.selectedItemID = item.id })
        .onHover { isHovering = $0 }
        .contextMenu { contextMenu }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityAction(named: "Вставить") { model.perform(item) }
        .accessibilityAction(named: "Скопировать") { model.perform(item, modifiers: .option) }
        .accessibilityRecognizedTextAction(isAvailable: item.hasRecognizedText) {
            model.pasteOCRText(from: item)
        }
        .accessibilityEditImageAction(isAvailable: item.kind == .image) {
            model.editImage(item)
        }
        .accessibilityAction(named: "Быстрый просмотр") { model.showPreview(item) }
        .accessibilityAction(named: item.isFavorite ? "Убрать из избранного" : "В избранное") { model.toggleFavorite(item) }
        .accessibilityAction(named: "Удалить") { model.delete(item) }
    }

    private var gridCard: some View {
        ZStack(alignment: .bottom) {
            Button {
                model.perform(item, modifiers: NSEvent.modifierFlags)
            } label: {
                cardContent
                    .frame(maxWidth: .infinity, minHeight: 88, maxHeight: 88, alignment: .topLeading)
                    .background(cardBackground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(borderColor, style: StrokeStyle(lineWidth: isSelected ? 2 : 0.5, dash: item.hasAvailableFiles ? [] : [4]))
                    }
                    .shadow(color: isSelected ? Color.accentColor.opacity(0.22) : .clear, radius: 4)
                    .contentShape(RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)

            selectedActions
        }
    }

    private var listRow: some View {
        ZStack(alignment: .trailing) {
            Button {
                model.perform(item, modifiers: NSEvent.modifierFlags)
            } label: {
                listRowContent
                    .padding(.trailing, showsActions ? listActionReservedWidth : 0)
                    .frame(maxWidth: .infinity, minHeight: 56, maxHeight: 56, alignment: .leading)
                    .background(cardBackground, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .stroke(
                                borderColor,
                                style: StrokeStyle(
                                    lineWidth: isSelected ? 2 : 0.5,
                                    dash: item.hasAvailableFiles ? [] : [4]
                                )
                            )
                    }
                    .shadow(color: isSelected ? Color.accentColor.opacity(0.18) : .clear, radius: 3)
                    .contentShape(RoundedRectangle(cornerRadius: 9))
            }
            .buttonStyle(.plain)

            if showsActions {
                listSelectedActions
                    .padding(.trailing, 8)
            }
        }
    }

    private var listRowContent: some View {
        HStack(spacing: 9) {
            Image(nsImage: SourceApplicationResolver.icon(for: item.sourceBundleIdentifier))
                .resizable()
                .frame(width: 22, height: 22)
                .clipShape(RoundedRectangle(cornerRadius: 5))

            Button {
                model.toggleSource(item.sourceBundleIdentifier ?? "name:\(item.sourceName)")
            } label: {
                Text(item.sourceName)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .frame(width: 96, alignment: .leading)
            }
            .buttonStyle(.plain)

            Button {
                model.toggleFavorite(item)
            } label: {
                Image(systemName: item.isFavorite ? "star.fill" : "star")
                    .font(.system(size: 11))
                    .foregroundStyle(item.isFavorite ? Color.yellow : Color.secondary.opacity(0.55))
                    .frame(width: 18, height: 24)
            }
            .buttonStyle(.plain)
            .help(item.isFavorite ? "Убрать из избранного" : "В избранное")

            listPreview

            VStack(alignment: .leading, spacing: 2) {
                Text(item.displayTitle)
                    .font(.system(size: 12.5, weight: .semibold))
                    .strikethrough(item.kind == .files && !item.hasAvailableFiles)
                    .foregroundStyle(item.kind == .files && !item.hasAvailableFiles ? Color.secondary : Color.primary)
                    .lineLimit(1)

                if let listSecondaryText {
                    Text(listSecondaryText)
                        .font(.system(size: 10.5))
                        .foregroundStyle(item.kind == .files && !item.hasAvailableFiles ? Color.orange : Color.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            kindBadge
            Text(timeText)
                .font(.system(size: 10.5))
                .foregroundStyle(.tertiary)
                .monospacedDigit()
                .frame(minWidth: 42, alignment: .trailing)
        }
        .padding(.horizontal, 10)
    }

    @ViewBuilder
    private var listPreview: some View {
        switch item.kind {
        case .image:
            imagePreview
                .frame(width: 44, height: 38)
                .clipShape(RoundedRectangle(cornerRadius: 6))
        case .files:
            fileIcon
                .frame(width: 34, height: 34)
        case .link:
            Image(systemName: "link")
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 32, height: 32)
                .foregroundStyle(.blue)
                .background(Color.blue.opacity(0.14), in: RoundedRectangle(cornerRadius: 7))
        case .text:
            Image(systemName: "textformat")
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 32, height: 32)
                .foregroundStyle(.secondary)
                .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 7))
        }
    }

    private var listSelectedActions: some View {
        HStack(spacing: 4) {
            listActionButton(
                systemImage: model.isAccessibilityGranted ? "arrow.turn.down.left" : "doc.on.doc",
                help: primaryActionHelp,
                isPrimary: true
            ) {
                model.perform(item)
            }
            if item.hasRecognizedText {
                listRecognizedTextActionButton {
                    model.pasteOCRText(from: item)
                }
            }
            if item.kind == .image {
                listActionButton(systemImage: "pencil.tip.crop.circle", help: "Редактировать изображение") {
                    model.editImage(item)
                }
            }
            listActionButton(systemImage: "doc.on.doc", help: "Скопировать") {
                model.perform(item, modifiers: .option)
            }
            if item.kind == .text {
                listActionButton(systemImage: "textformat", help: "Вставить без форматирования") {
                    model.perform(item, modifiers: .shift)
                }
            }
            listActionButton(systemImage: "eye", help: "Показать полностью") {
                model.showPreview(item)
            }
        }
        .padding(4)
        .background(Color.accentColor.opacity(0.16), in: RoundedRectangle(cornerRadius: 7))
    }

    private func listActionButton(
        systemImage: String,
        help: String,
        isPrimary: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 24, height: 24)
                .foregroundStyle(isPrimary ? Color.primary : Color.secondary)
                .background(
                    isPrimary ? Color.accentColor.opacity(0.45) : Color.primary.opacity(0.08),
                    in: RoundedRectangle(cornerRadius: 5)
                )
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }

    private func listRecognizedTextActionButton(action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text("Aa")
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .frame(width: 24, height: 24)
                .foregroundStyle(.green)
                .background(Color.green.opacity(0.14), in: RoundedRectangle(cornerRadius: 5))
        }
        .buttonStyle(.plain)
        .help("Вставить текст")
        .accessibilityLabel("Вставить текст")
    }

    @ViewBuilder
    private var cardContent: some View {
        if item.kind == .image {
            imageLayout
        } else {
            VStack(alignment: .leading, spacing: 3) {
                metadataRow
                mainContent
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .padding(.bottom, showsActions ? 24 : 8)
        }
    }

    private var imageLayout: some View {
        HStack(spacing: 0) {
            imagePreview
                .frame(width: 118, height: 88)
                .clipped()
            VStack(alignment: .leading, spacing: 4) {
                metadataRow
                Text(item.displayTitle)
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1)
                Text(item.previewText)
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .padding(.bottom, showsActions ? 24 : 8)
        }
    }

    private var metadataRow: some View {
        HStack(spacing: 7) {
            Image(nsImage: SourceApplicationResolver.icon(for: item.sourceBundleIdentifier))
                .resizable()
                .frame(width: 20, height: 20)
                .clipShape(RoundedRectangle(cornerRadius: 5))
            Button {
                model.toggleSource(item.sourceBundleIdentifier ?? "name:\(item.sourceName)")
            } label: {
                Text(item.sourceName)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .buttonStyle(.plain)

            Button {
                model.toggleFavorite(item)
            } label: {
                Image(systemName: item.isFavorite ? "star.fill" : "star")
                    .font(.system(size: 11))
                    .foregroundStyle(item.isFavorite ? Color.yellow : Color.secondary.opacity(0.6))
            }
            .buttonStyle(.plain)
            .help(item.isFavorite ? "Убрать из избранного" : "В избранное")

            Spacer(minLength: 2)
            kindBadge
            Text(timeText)
                .font(.system(size: 10.5))
                .foregroundStyle(.tertiary)
                .monospacedDigit()
        }
    }

    @ViewBuilder
    private var mainContent: some View {
        switch item.kind {
        case .text:
            Text(item.displayTitle)
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
            Text(item.previewText)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        case .link:
            HStack(spacing: 9) {
                Image(systemName: "link")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 30, height: 30)
                    .background(Color.blue.opacity(0.18), in: RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.displayTitle)
                        .font(.system(size: 12.5, weight: .semibold))
                        .lineLimit(1)
                    Text(item.previewText)
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }
        case .files:
            HStack(spacing: 10) {
                fileIcon
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.displayTitle)
                        .font(.system(size: 12.5, weight: .semibold))
                        .strikethrough(!item.hasAvailableFiles)
                        .foregroundStyle(item.hasAvailableFiles ? Color.primary : Color.secondary)
                        .lineLimit(1)
                    Text(item.hasAvailableFiles ? item.previewText : "Файл недоступен")
                        .font(.system(size: 11))
                        .foregroundStyle(item.hasAvailableFiles ? Color.secondary.opacity(0.65) : Color.orange)
                        .lineLimit(1)
                }
            }
        case .image:
            EmptyView()
        }
    }

    @ViewBuilder
    private var imagePreview: some View {
        if let url = model.mediaStore.url(for: item.mediaPath),
           let image = NSImage(contentsOf: url) {
            Image(nsImage: image)
                .resizable()
                .scaledToFill()
        } else {
            Rectangle()
                .fill(Color.primary.opacity(0.07))
                .overlay { Image(systemName: "photo").foregroundStyle(.secondary) }
        }
    }

    private var fileIcon: some View {
        Group {
            if let firstURL = item.fileURLs.first, item.hasAvailableFiles {
                Image(nsImage: NSWorkspace.shared.icon(forFile: firstURL.path))
                    .resizable()
                    .scaledToFit()
            } else {
                Image(systemName: "doc.badge.xmark")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 26, height: 30)
    }

    private var kindBadge: some View {
        HStack(spacing: 3) {
            Image(systemName: item.kind.symbolName)
                .font(.system(size: 9))
            Text(item.kind.singularTitle.uppercased())
                .font(.system(size: 9.5, weight: .semibold))
        }
        .foregroundStyle(badgeColor)
        .padding(.horizontal, 5)
        .padding(.vertical, 2)
        .background(badgeColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 5))
    }

    @ViewBuilder
    private var selectedActions: some View {
        if showsActions {
            HStack(spacing: 9) {
                keyActionButton(
                    key: "↵",
                    title: primaryActionTitle,
                    isActive: true,
                    help: primaryActionHelp
                ) {
                    model.perform(item)
                }
                if item.hasRecognizedText {
                    keyActionButton(key: "Aa", title: "текст", help: "Вставить текст") {
                        model.pasteOCRText(from: item)
                    }
                }
                if item.kind == .image {
                    keyActionButton(key: "✎", title: "править", help: "Редактировать изображение") {
                        model.editImage(item)
                    }
                }
                keyActionButton(key: "⌥", title: "копировать", help: "Скопировать") {
                    model.perform(item, modifiers: .option)
                }
                if item.kind == .text {
                    keyActionButton(key: "⇧", title: "без форм.", help: "Вставить без форматирования") {
                        model.perform(item, modifiers: .shift)
                    }
                }
                Spacer(minLength: 0)
                keyActionButton(key: "␣", title: "просмотр", help: "Показать полностью · Пробел") {
                    model.showPreview(item)
                }
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity)
            .frame(height: 23)
            .background(Color.accentColor.opacity(0.19))
        }
    }

    private func keyActionButton(
        key: String,
        title: String,
        isActive: Bool = false,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            KeyHint(key: key, title: title, isActive: isActive)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    @ViewBuilder
    private var contextMenu: some View {
        Button(primaryActionHelp) { model.perform(item) }
        if item.hasRecognizedText {
            Button("Вставить текст") { model.pasteOCRText(from: item) }
        }
        if item.kind == .image {
            Button("Редактировать изображение") { model.editImage(item) }
        }
        Button("Скопировать") { model.perform(item, modifiers: .option) }
        if item.kind == .text {
            Button("Вставить без форматирования") { model.perform(item, modifiers: .shift) }
        }
        Button("Показать полностью") { model.showPreview(item) }
        if item.kind == .files, item.hasAvailableFiles {
            Button("Показать в Finder") { model.revealInFinder(item) }
        }
        Divider()
        Button(item.isFavorite ? "Убрать из избранного" : "В избранное") { model.toggleFavorite(item) }
        Button("Удалить", role: .destructive) { model.delete(item) }
    }

    private var cardBackground: Color {
        if isSelected || isHovering { return Color.primary.opacity(0.12) }
        return Color.primary.opacity(0.055)
    }

    private var showsActions: Bool {
        isSelected || isHovering
    }

    private var borderColor: Color {
        if isSelected { return .accentColor }
        return Color.primary.opacity(item.hasAvailableFiles ? 0.10 : 0.18)
    }

    private var badgeColor: Color {
        switch item.kind {
        case .text: .secondary
        case .link: .blue
        case .image: .green
        case .files: .purple
        }
    }

    private var listActionReservedWidth: CGFloat {
        100
            + (item.kind == .text ? 28 : 0)
            + (item.hasRecognizedText ? 28 : 0)
            + (item.kind == .image ? 28 : 0)
    }

    private var primaryActionTitle: String {
        guard model.isAccessibilityGranted else { return "копировать" }
        return item.hasRecognizedText ? "изображ." : "вставить"
    }

    private var primaryActionHelp: String {
        guard model.isAccessibilityGranted else { return "Скопировать" }
        return item.hasRecognizedText ? "Вставить изображение" : "Вставить"
    }

    private var listSecondaryText: String? {
        if item.kind == .files, !item.hasAvailableFiles { return "Файл недоступен" }
        let preview = item.previewText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !preview.isEmpty, preview != item.displayTitle else { return nil }
        return preview
    }

    private var timeText: String {
        if Date.now.timeIntervalSince(item.copiedAt) < 60 { return "сейчас" }
        if Calendar.current.isDateInToday(item.copiedAt) {
            return item.copiedAt.formatted(.dateTime.hour().minute())
        }
        return item.copiedAt.formatted(.dateTime.day().month(.abbreviated))
    }

    private var accessibilityLabel: String {
        var parts = [item.kind.singularTitle, item.displayTitle, item.sourceName, timeText]
        if item.isFavorite { parts.append("в избранном") }
        if !item.hasAvailableFiles { parts.append("файл недоступен") }
        return parts.joined(separator: ", ")
    }
}

private extension View {
    @ViewBuilder
    func accessibilityRecognizedTextAction(
        isAvailable: Bool,
        action: @escaping () -> Void
    ) -> some View {
        if isAvailable {
            accessibilityAction(named: "Вставить текст с изображения", action)
        } else {
            self
        }
    }

    @ViewBuilder
    func accessibilityEditImageAction(
        isAvailable: Bool,
        action: @escaping () -> Void
    ) -> some View {
        if isAvailable {
            accessibilityAction(named: "Редактировать изображение", action)
        } else {
            self
        }
    }
}
