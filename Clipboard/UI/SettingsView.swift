import AppKit
import SwiftUI

struct SettingsView: View {
    @Bindable var model: AppModel
    @State private var clearConfirmation: ClearConfirmation?

    var body: some View {
        VStack(spacing: 0) {
            TabView {
                Form {
                    Section {
                        Picker("Внешний вид", selection: $model.appearance) {
                            ForEach(AppearancePreference.allCases) { preference in
                                Text(preference.title).tag(preference)
                            }
                        }

                        Toggle("Прозрачное окно", isOn: $model.windowTransparencyEnabled)

                        Toggle(
                            "Запускать при входе в macOS",
                            isOn: Binding(
                                get: { model.isLaunchAtLoginEnabled },
                                set: { model.setLaunchAtLogin($0) }
                            )
                        )
                    } header: {
                        Text("Интерфейс")
                    } footer: {
                        Text("Прозрачность выключена по умолчанию. При включении фон за окном становится видимым и размытым.")
                    }

                    Section {
                        Toggle(
                            "Распознавать текст на изображениях",
                            isOn: $model.ocrEnabled
                        )

                        if model.pendingOCRItemCount > 0 {
                            LabeledContent("Ожидают обработки") {
                                HStack(spacing: 7) {
                                    if model.isOCRProcessing {
                                        ProgressView()
                                            .controlSize(.small)
                                    }
                                    Text(model.pendingOCRItemCount, format: .number)
                                        .monospacedDigit()
                                }
                            }
                        }
                    } header: {
                        Text("Распознавание текста")
                    } footer: {
                        Text("Работает локально на Mac и применяется к новым изображениям. Уже распознанный текст остаётся доступен в поиске после выключения.")
                    }

                    Section {
                        Toggle("Использовать звуковые эффекты", isOn: $model.soundFeedbackEnabled)

                        soundPicker(
                            title: "Новый элемент",
                            selection: $model.captureSoundIdentifier,
                            event: .captured
                        )
                        .disabled(!model.soundFeedbackEnabled)

                        soundPicker(
                            title: "Копирование из истории",
                            selection: $model.copySoundIdentifier,
                            event: .copied
                        )
                        .disabled(!model.soundFeedbackEnabled)

                        soundPicker(
                            title: "Прямая вставка",
                            selection: $model.pasteSoundIdentifier,
                            event: .pasted
                        )
                        .disabled(!model.soundFeedbackEnabled)

                        soundPicker(
                            title: "Удаление элемента",
                            selection: $model.deleteSoundIdentifier,
                            event: .deleted
                        )
                        .disabled(!model.soundFeedbackEnabled)

                        soundPicker(
                            title: "Сигнал ошибки",
                            selection: $model.errorSoundIdentifier,
                            event: .failed
                        )
                        .disabled(!model.soundFeedbackEnabled)

                        LabeledContent("Громкость") {
                            HStack(spacing: 8) {
                                Slider(value: $model.soundFeedbackVolume, in: 0...1)
                                    .frame(width: 150)
                                Text(model.soundFeedbackVolume, format: .percent.precision(.fractionLength(0)))
                                    .monospacedDigit()
                                    .frame(width: 38, alignment: .trailing)
                            }
                        }
                        .disabled(!model.soundFeedbackEnabled)
                    } header: {
                        Text("Звуковая обратная связь")
                    } footer: {
                        Text("Наводите курсор или используйте ↑/↓ — звук проигрывается сразу. Доступны стандартный сигнал ошибки, 17 звуков из списка CopyLess 2 и 50 наших щелчков.")
                    }

                    Section("Управление") {
                        LabeledContent("Глобальное сочетание") {
                            Text("⌥⌘V")
                                .font(.body.monospaced())
                        }

                        LabeledContent("Прямая вставка") {
                            if model.isAccessibilityGranted {
                                Label("Разрешена", systemImage: "checkmark.circle.fill")
                                    .foregroundStyle(.green)
                            } else {
                                Button("Разрешить Accessibility…") {
                                    model.requestAccessibilityPermission()
                                }
                            }
                        }
                    }
                }
                .formStyle(.grouped)
                .tabItem { Label("Основные", systemImage: "gearshape") }

                Form {
                    Section("Хранилище") {
                        LabeledContent("Элементов") {
                            Text(model.storageStatistics.itemCount, format: .number)
                        }
                        LabeledContent("Размер базы и медиа") {
                            Text(model.storageStatistics.totalBytes, format: .byteCount(style: .file))
                        }
                        LabeledContent("Самый старый элемент") {
                            if let date = model.storageStatistics.oldestItemDate {
                                Text(date, format: .dateTime.day().month(.wide).year())
                            } else {
                                Text("—").foregroundStyle(.secondary)
                            }
                        }
                    }

                    Section {
                        Button {
                            clearConfirmation = .keepingFavorites
                        } label: {
                            Label("Очистить, сохранив избранное", systemImage: "star")
                        }

                        Button(role: .destructive) {
                            clearConfirmation = .everything
                        } label: {
                            Label("Удалить всю историю", systemImage: "trash")
                        }
                    } header: {
                        Text("Очистка истории")
                    } footer: {
                        Text("Текущее содержимое системного буфера и исходные файлы не изменяются.")
                    }
                }
                .formStyle(.grouped)
                .tabItem { Label("Очистка", systemImage: "trash") }
            }

            Divider()

            HStack(spacing: 6) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 16, height: 16)
                Text("ABPocket")
                Spacer()
                Text(versionDescription)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 20)
            .frame(height: 42)
        }
        .frame(width: 620, height: 560)
        .preferredColorScheme(model.appearance.colorScheme)
        .confirmationDialog(
            clearConfirmation?.title ?? "Очистить историю?",
            isPresented: Binding(
                get: { clearConfirmation != nil },
                set: { if !$0 { clearConfirmation = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let clearConfirmation {
                Button(clearConfirmation.actionTitle, role: .destructive) {
                    model.clearHistory(keepingFavorites: clearConfirmation.keepsFavorites)
                    self.clearConfirmation = nil
                }
            }
            Button("Отмена", role: .cancel) {
                clearConfirmation = nil
            }
        } message: {
            Text(clearConfirmation?.message ?? "")
        }
    }

    private var versionDescription: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—"
        return "Версия \(version) · сборка \(build)"
    }

    private func soundPicker(
        title: String,
        selection: Binding<String>,
        event: ActionSoundPlayer.Event
    ) -> some View {
        return LabeledContent(title) {
            HStack(spacing: 8) {
                SoundPreviewPicker(
                    title: title,
                    selection: selection,
                    onPreview: { identifier in
                        model.previewSound(event, identifier: identifier)
                    }
                )
                .frame(width: 250, height: 24)
                .help("Откройте список и двигайтесь мышью или стрелками для предпрослушивания")

                Button {
                    model.previewSound(event)
                } label: {
                    Image(systemName: "play.fill")
                }
                .buttonStyle(.borderless)
                .help("Прослушать выбранный звук")
                .accessibilityLabel("Прослушать \(title.lowercased())")
            }
        }
    }
}

private struct SoundPreviewPicker: NSViewRepresentable {
    let title: String
    @Binding var selection: String
    let onPreview: (String) -> Void
    @Environment(\.isEnabled) private var isEnabled

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> SoundPreviewPopUpButton {
        let button = SoundPreviewPopUpButton(frame: .zero, pullsDown: false)
        button.controlSize = .regular
        button.setAccessibilityLabel(title)
        button.target = context.coordinator
        button.action = #selector(Coordinator.selectionChanged(_:))
        button.menu = makeMenu(delegate: context.coordinator)
        button.onArrowSelection = { [weak coordinator = context.coordinator] identifier in
            coordinator?.commit(identifier: identifier, shouldPreview: true)
        }
        context.coordinator.button = button
        select(selection, in: button)
        return button
    }

    func updateNSView(_ button: SoundPreviewPopUpButton, context: Context) {
        context.coordinator.parent = self
        button.isEnabled = isEnabled
        select(selection, in: button)
    }

    private func makeMenu(delegate: NSMenuDelegate) -> NSMenu {
        let menu = NSMenu(title: title)
        menu.autoenablesItems = false
        menu.delegate = delegate
        menu.addItem(menuItem(title: "Нет", identifier: ActionSoundCatalog.noneIdentifier))
        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title: "Служебные звуки"))
        ActionSoundCatalog.utilityChoices.forEach {
            menu.addItem(menuItem(title: $0.title, identifier: $0.id))
        }
        menu.addItem(.sectionHeader(title: "CopyLess 2"))
        ActionSoundCatalog.copyLessChoices.forEach {
            menu.addItem(menuItem(title: $0.title, identifier: $0.id))
        }
        menu.addItem(.sectionHeader(title: "Системные звуки macOS"))
        ActionSoundCatalog.systemChoices.forEach {
            menu.addItem(menuItem(title: $0.title, identifier: $0.id))
        }
        menu.addItem(.sectionHeader(title: "Лёгкие щелчки"))
        ActionSoundCatalog.lightChoices.forEach {
            menu.addItem(menuItem(title: $0.displayTitle, identifier: $0.id))
        }
        menu.addItem(.sectionHeader(title: "Плотные щелчки"))
        ActionSoundCatalog.firmChoices.forEach {
            menu.addItem(menuItem(title: $0.displayTitle, identifier: $0.id))
        }
        return menu
    }

    private func menuItem(title: String, identifier: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.representedObject = identifier
        return item
    }

    private func select(_ identifier: String, in button: NSPopUpButton) {
        guard let index = button.itemArray.firstIndex(where: {
            $0.representedObject as? String == identifier
        }) else { return }
        button.selectItem(at: index)
    }

    @MainActor
    final class Coordinator: NSObject, NSMenuDelegate {
        var parent: SoundPreviewPicker
        weak var button: NSPopUpButton?

        init(parent: SoundPreviewPicker) {
            self.parent = parent
        }

        func menu(_ menu: NSMenu, willHighlight item: NSMenuItem?) {
            guard let identifier = item?.representedObject as? String else { return }
            parent.onPreview(identifier)
        }

        @objc func selectionChanged(_ sender: NSPopUpButton) {
            guard let identifier = sender.selectedItem?.representedObject as? String else { return }
            commit(identifier: identifier, shouldPreview: false)
        }

        func commit(identifier: String, shouldPreview: Bool) {
            parent.selection = identifier
            if shouldPreview {
                parent.onPreview(identifier)
            }
        }
    }
}

private final class SoundPreviewPopUpButton: NSPopUpButton {
    var onArrowSelection: ((String) -> Void)?

    override var acceptsFirstResponder: Bool { true }

    override func keyDown(with event: NSEvent) {
        let offset: Int
        switch event.keyCode {
        case 125: offset = 1
        case 126: offset = -1
        default:
            super.keyDown(with: event)
            return
        }

        let currentIdentifier = selectedItem?.representedObject as? String
            ?? ActionSoundCatalog.noneIdentifier
        let nextIdentifier = ActionSoundCatalog.adjacentIdentifier(
            to: currentIdentifier,
            offset: offset
        )
        guard nextIdentifier != currentIdentifier,
              let nextIndex = itemArray.firstIndex(where: {
                  $0.representedObject as? String == nextIdentifier
              }) else { return }

        selectItem(at: nextIndex)
        onArrowSelection?(nextIdentifier)
    }
}

private enum ClearConfirmation: Equatable {
    case keepingFavorites
    case everything

    var keepsFavorites: Bool { self == .keepingFavorites }

    var title: String {
        switch self {
        case .keepingFavorites: "Очистить историю, сохранив избранное?"
        case .everything: "Удалить всю историю?"
        }
    }

    var actionTitle: String {
        switch self {
        case .keepingFavorites: "Очистить"
        case .everything: "Удалить всю историю"
        }
    }

    var message: String {
        switch self {
        case .keepingFavorites:
            "Все обычные элементы будут удалены. Избранные промпты останутся."
        case .everything:
            "Будут удалены все элементы, включая избранные. Это действие нельзя отменить."
        }
    }
}
