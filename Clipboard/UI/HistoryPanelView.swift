import SwiftUI

struct HistoryPanelView: View {
    @Bindable var model: AppModel
    @FocusState private var searchIsFocused: Bool
    @State private var sidebarManuallyCollapsed = false

    var body: some View {
        GeometryReader { geometry in
            let sidebarIsCollapsed = sidebarManuallyCollapsed || geometry.size.width <= 760

            HStack(spacing: 0) {
                HistorySidebarView(
                    model: model,
                    isCollapsed: sidebarIsCollapsed,
                    onToggleCollapse: {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            sidebarManuallyCollapsed.toggle()
                        }
                    }
                )
                .frame(width: sidebarIsCollapsed ? 54 : 204)

                Rectangle()
                    .fill(Color.primary.opacity(0.10))
                    .frame(width: 0.5)

                VStack(spacing: 0) {
                    toolbar
                    Divider().opacity(0.55)
                    historyContent
                }
            }
            .background(Color.primary.opacity(0.025))
        }
        .frame(minWidth: 720, minHeight: 480)
        .background {
            if !model.windowTransparencyEnabled {
                Color(nsColor: .windowBackgroundColor)
            }
        }
        .preferredColorScheme(model.appearance.colorScheme)
        .onAppear { searchIsFocused = true }
        .onChange(of: model.focusRequestID) { _, _ in searchIsFocused = true }
        .sheet(
            isPresented: Binding(
                get: { !model.hasCompletedOnboarding },
                set: { if !$0 { model.hasCompletedOnboarding = true } }
            )
        ) {
            FirstRunView(model: model)
        }
        .alert(
            "ABPocket",
            isPresented: Binding(
                get: { model.errorMessage != nil },
                set: { if !$0 { model.errorMessage = nil } }
            ),
            actions: { Button("Закрыть", role: .cancel) {} },
            message: { Text(model.errorMessage ?? "Неизвестная ошибка") }
        )
        .overlay(alignment: .bottom) {
            if let toastMessage = model.toastMessage {
                Text(toastMessage)
                    .font(.callout)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.regularMaterial, in: Capsule())
                    .shadow(radius: 12, y: 4)
                    .padding(.bottom, 14)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.18), value: model.toastMessage)
    }

    private var toolbar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Поиск по истории", text: $model.searchText)
                    .textFieldStyle(.plain)
                    .focused($searchIsFocused)
                    .onSubmit { model.performSelected() }
                if model.searchText.isEmpty {
                    Text("⌘F")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                } else {
                    Button {
                        model.searchText = ""
                        searchIsFocused = true
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Очистить поиск")
                    .accessibilityLabel("Очистить поиск")
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .stroke(searchIsFocused ? Color.accentColor : Color.primary.opacity(0.09), lineWidth: searchIsFocused ? 2 : 0.5)
            }

            Menu {
                ForEach(ClipboardPeriod.allCases) { period in
                    Button {
                        model.period = period
                    } label: {
                        if model.period == period {
                            Label(period.title, systemImage: "checkmark")
                        } else {
                            Text(period.title)
                        }
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Text(model.period.title)
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.caption2)
                }
            }
            .menuStyle(.borderlessButton)
            .buttonStyle(PanelButtonStyle(isSelected: model.period != .all))
            .fixedSize()

            Menu {
                ForEach(ClipboardSort.allCases) { sort in
                    Button {
                        model.sort = sort
                    } label: {
                        if model.sort == sort {
                            Label(sort.title, systemImage: "checkmark")
                        } else {
                            Text(sort.title)
                        }
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.up.arrow.down")
                    Text(model.sort.shortTitle)
                }
            }
            .menuStyle(.borderlessButton)
            .buttonStyle(PanelButtonStyle(isSelected: model.sort != .newest))
            .fixedSize()

            if model.activeConditionCount > 0 {
                Button {
                    model.resetFilters()
                } label: {
                    Label("Сбросить · \(model.activeConditionCount)", systemImage: "xmark")
                }
                .buttonStyle(PanelButtonStyle())
                .fixedSize()
            }

            Picker("Вид истории", selection: $model.historyLayout) {
                ForEach(HistoryLayout.allCases) { layout in
                    Image(systemName: layout.symbolName)
                        .tag(layout)
                        .accessibilityLabel(layout.title)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(width: 72)
            .help("Вид истории: \(model.historyLayout.title)")

            SettingsLink {
                Image(systemName: "gearshape")
                    .frame(width: 16)
            }
            .buttonStyle(PanelButtonStyle())
            .help("Настройки")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private var historyContent: some View {
        if model.allItems.isEmpty {
            ContentUnavailableView(
                "Скопируйте что-нибудь, чтобы начать",
                systemImage: "doc.on.clipboard",
                description: Text("История хранится только на этом Mac")
            )
        } else if model.visibleItems.isEmpty {
            ContentUnavailableView.search(text: model.searchText)
                .overlay(alignment: .bottom) {
                    Button("Сбросить фильтры") { model.resetFilters() }
                        .buttonStyle(.bordered)
                        .padding(.bottom, 46)
                }
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14, pinnedViews: [.sectionHeaders]) {
                    ForEach(model.groups) { group in
                        Section {
                            LazyVGrid(columns: historyColumns, spacing: model.historyLayout == .grid ? 8 : 5) {
                                ForEach(group.items) { item in
                                    ClipboardCardView(
                                        model: model,
                                        item: item,
                                        isSelected: model.selectedItem?.id == item.id,
                                        layout: model.historyLayout
                                    )
                                }
                            }
                        } header: {
                            HStack {
                                Text(group.title)
                                    .font(.system(size: 11, weight: .semibold))
                                    .tracking(0.45)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text(group.items.count, format: .number)
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.vertical, 4)
                            .background(.bar)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
            .scrollIndicators(.visible)
        }
    }

    private var historyColumns: [GridItem] {
        switch model.historyLayout {
        case .grid:
            [
                GridItem(.flexible(), spacing: 8),
                GridItem(.flexible(), spacing: 8)
            ]
        case .list:
            [GridItem(.flexible())]
        }
    }
}
