import AppKit
import SwiftUI

struct FirstRunView: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Добро пожаловать в ABPocket")
                        .font(.title2.weight(.semibold))
                    Text("История хранится только на этом Mac и не отправляется в сеть.")
                        .foregroundStyle(.secondary)
                }
            }

            VStack(spacing: 12) {
                onboardingRow(
                    symbol: "keyboard",
                    title: "Быстрое открытие",
                    detail: "По умолчанию: ⌥⌘V"
                )

                HStack(spacing: 12) {
                    Image(systemName: model.isAccessibilityGranted ? "checkmark.circle.fill" : "cursorarrow.click.2")
                        .font(.title2)
                        .foregroundStyle(model.isAccessibilityGranted ? Color.green : Color.orange)
                        .frame(width: 30)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Прямая вставка")
                            .font(.headline)
                        Text(model.isAccessibilityGranted
                             ? "Разрешение Accessibility уже предоставлено"
                             : "Без разрешения приложение продолжит работать в режиме копирования")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if !model.isAccessibilityGranted {
                        Button("Разрешить…") { model.requestAccessibilityPermission() }
                    }
                }
                .padding(12)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))

                Toggle(
                    "Запускать ABPocket при входе в macOS",
                    isOn: Binding(
                        get: { model.isLaunchAtLoginEnabled },
                        set: { model.setLaunchAtLogin($0) }
                    )
                )
                .padding(12)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
            }

            HStack {
                Spacer()
                Button("Начать", systemImage: "arrow.right") {
                    model.hasCompletedOnboarding = true
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 560)
    }

    private func onboardingRow(symbol: String, title: String, detail: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(.secondary)
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(12)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
    }
}
