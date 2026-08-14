import SwiftUI

struct QuickPreviewView: View {
    @Bindable var model: AppModel
    let item: ClipboardItem
    @Bindable var closeCoordinator: QuickPreviewCloseCoordinator
    let onRequestClose: () -> Void
    @State private var customTitle: String
    @State private var editedText: String
    @State private var isFavorite: Bool
    @State private var showingDiscardConfirmation = false

    init(
        model: AppModel,
        item: ClipboardItem,
        closeCoordinator: QuickPreviewCloseCoordinator,
        onRequestClose: @escaping () -> Void
    ) {
        self.model = model
        self.item = item
        self.closeCoordinator = closeCoordinator
        self.onRequestClose = onRequestClose
        _customTitle = State(initialValue: item.favoriteTitle ?? "")
        _editedText = State(initialValue: item.effectiveText)
        _isFavorite = State(initialValue: item.isFavorite)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(nsImage: SourceApplicationResolver.icon(for: currentItem.sourceBundleIdentifier))
                    .resizable()
                    .frame(width: 28, height: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text(currentItem.displayTitle)
                        .font(.headline)
                        .lineLimit(1)
                    Text("\(currentItem.sourceName) · \(currentItem.copiedAt.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Закрыть", systemImage: "xmark") { requestDismiss() }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.circle)
            }
            .padding()

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if currentItem.kind != .text {
                        previewContent
                        Divider()
                    }

                    if currentItem.kind == .image {
                        ocrContent
                        Divider()
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Label("Редактирование", systemImage: "pencil")
                            .font(.headline)

                        TextField("Короткое название (необязательно)", text: $customTitle)

                        if item.kind == .text {
                            TextEditor(text: $editedText)
                                .font(.body)
                                .frame(minHeight: 190)
                                .padding(6)
                                .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 8))
                        } else if item.kind == .image {
                            HStack {
                                Text("Добавьте плавные стрелки и сохраните готовый скриншот.")
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Button("Редактировать изображение", systemImage: "pencil.tip.crop.circle") {
                                    model.editImage(currentItem)
                                }
                                .buttonStyle(.borderedProminent)
                            }
                        } else {
                            Text("Содержимое этого типа изменить нельзя, но можно задать короткое название.")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Divider()

                    HStack(spacing: 12) {
                        Image(systemName: isFavorite ? "star.fill" : "star")
                            .font(.title3)
                            .foregroundStyle(isFavorite ? Color.yellow : Color.secondary)
                            .frame(width: 24)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(isFavorite ? "В избранном" : "Обычный элемент истории")
                                .font(.headline)
                            Text("Избранные элементы можно сохранить при очистке истории.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        Toggle("В избранное", isOn: $isFavorite)
                            .labelsHidden()
                            .toggleStyle(.switch)
                    }
                }
                .padding()
            }

            Divider()

            HStack {
                Button("Удалить", role: .destructive) {
                    model.delete(currentItem)
                    onRequestClose()
                }
                Spacer()
                Button(hasUnsavedChanges ? "Отмена" : "Закрыть") { requestDismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Сохранить изменения", systemImage: "checkmark") {
                    saveChanges()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(!hasUnsavedChanges)
            }
            .padding()
        }
        .frame(minWidth: 560, idealWidth: 640, minHeight: 420, idealHeight: 520)
        .onChange(of: closeCoordinator.requestID) { _, _ in
            requestDismiss()
        }
        .alert("Не сохранять изменения?", isPresented: $showingDiscardConfirmation) {
            Button("Продолжить редактирование", role: .cancel) {}
            Button("Не сохранять", role: .destructive) { onRequestClose() }
        } message: {
            Text("Изменённые название, содержимое или состояние избранного будут потеряны.")
        }
    }

    private var currentItem: ClipboardItem {
        model.allItems.first(where: { $0.id == item.id }) ?? item
    }

    private var hasUnsavedChanges: Bool {
        normalizedTitle(customTitle) != normalizedTitle(item.favoriteTitle ?? "")
            || (item.kind == .text && editedText != item.effectiveText)
            || isFavorite != item.isFavorite
    }

    private func normalizedTitle(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private func requestDismiss() {
        if hasUnsavedChanges {
            showingDiscardConfirmation = true
        } else {
            onRequestClose()
        }
    }

    private func saveChanges() {
        model.saveItemEdits(
            item,
            title: customTitle,
            editedText: editedText,
            isFavorite: isFavorite
        )
    }

    @ViewBuilder
    private var previewContent: some View {
        switch currentItem.kind {
        case .text, .link:
            Text(currentItem.effectiveText)
                .font(.body)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        case .image:
            if let url = model.mediaStore.url(for: currentItem.mediaPath),
               let image = NSImage(contentsOf: url) {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: 320)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
            }
        case .files:
            ForEach(currentItem.fileURLs, id: \.self) { url in
                HStack {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                        .resizable()
                        .frame(width: 32, height: 32)
                    VStack(alignment: .leading) {
                        Text(url.lastPathComponent)
                        Text(url.deletingLastPathComponent().path(percentEncoded: false))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if !FileManager.default.fileExists(atPath: url.path) {
                        Label("Недоступен", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var ocrContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Label("Текст на изображении", systemImage: "text.viewfinder")
                    .font(.headline)
                Spacer()
                ocrStatusLabel
            }

            switch currentItem.ocrStatus {
            case .ready:
                if let recognizedText = currentItem.ocrText,
                   !recognizedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    ScrollView(.vertical) {
                        Text(recognizedText)
                            .font(.body)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                    }
                    .frame(minHeight: 72, maxHeight: 180)
                    .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 8))

                    HStack(spacing: 8) {
                        Button("Вставить текст", systemImage: "arrow.turn.down.left") {
                            model.pasteOCRText(from: currentItem)
                        }
                        .buttonStyle(.borderedProminent)

                        Button("Скопировать текст", systemImage: "doc.on.doc") {
                            model.copyOCRText(from: currentItem)
                        }

                        Spacer()

                        Button("Распознать заново", systemImage: "arrow.clockwise") {
                            model.recognizeOCRAgain(currentItem)
                        }
                    }
                } else {
                    Text("На изображении не найден текст. Можно повторить распознавание.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    recognizeAgainButton(title: "Распознать заново")
                }

            case .pending:
                ocrProgress(message: "Изображение ожидает распознавания.")

            case .processing:
                ocrProgress(message: "Распознаём текст локально на этом Mac…")

            case .failed:
                Label(ocrFailureMessage, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(.orange)
                recognizeAgainButton(title: "Распознать заново")

            case .disabled:
                Text("Распознавание текста отключено в настройках.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                recognizeAgainButton(title: "Включить и распознать")

            case .notApplicable:
                Text("Это изображение ещё не обрабатывалось.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                recognizeAgainButton(title: "Распознать текст")
            }
        }
    }

    @ViewBuilder
    private var ocrStatusLabel: some View {
        switch currentItem.ocrStatus {
        case .ready:
            if currentItem.ocrText?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false {
                Label("Готово", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            } else {
                Text("Текст не найден")
                    .foregroundStyle(.secondary)
            }
        case .pending:
            Label("В очереди", systemImage: "clock")
                .foregroundStyle(.secondary)
        case .processing:
            Label("Распознавание", systemImage: "ellipsis")
                .foregroundStyle(.secondary)
        case .failed:
            Label("Ошибка", systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
        case .disabled:
            Label("Выключено", systemImage: "pause.circle")
                .foregroundStyle(.secondary)
        case .notApplicable:
            Text("Не обработано")
                .foregroundStyle(.secondary)
        }
    }

    private func ocrProgress(message: String) -> some View {
        HStack(spacing: 10) {
            ProgressView()
                .controlSize(.small)
            Text(message)
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 4)
    }

    private func recognizeAgainButton(title: String) -> some View {
        Button(title, systemImage: "arrow.clockwise") {
            model.recognizeOCRAgain(currentItem)
        }
    }

    private var ocrFailureMessage: String {
        switch currentItem.ocrErrorCode {
        case "missing_media":
            "Исходное изображение больше недоступно."
        case "invalid_image":
            "Не удалось прочитать изображение."
        default:
            "Не удалось распознать текст. Попробуйте ещё раз."
        }
    }
}
