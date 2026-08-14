import AppKit
import SwiftUI
import UniformTypeIdentifiers

private enum ScreenshotEditorTool: String, CaseIterable, Identifiable {
    case select
    case smoothArrow
    case accentArrow
    case highlighter

    var id: String { rawValue }

    var title: String {
        switch self {
        case .select: "Выбор"
        case .smoothArrow: "Плавная стрелка"
        case .accentArrow: "Акцентная стрелка"
        case .highlighter: "Маркер"
        }
    }

    var systemImage: String {
        switch self {
        case .select: "arrow.up.left"
        case .smoothArrow: "arrow.up.right"
        case .accentArrow: "arrow.up.right.circle.fill"
        case .highlighter: "highlighter"
        }
    }

    var arrowStyle: ScreenshotArrowStyle? {
        switch self {
        case .select: nil
        case .smoothArrow: .smooth
        case .accentArrow: .accent
        case .highlighter: nil
        }
    }

    var isDrawingTool: Bool {
        self != .select
    }
}

private enum ArrowLineWeight: String, CaseIterable, Identifiable {
    case thin
    case medium
    case thick

    var id: String { rawValue }

    var title: String {
        switch self {
        case .thin: "Тонкая"
        case .medium: "Средняя"
        case .thick: "Толстая"
        }
    }

    var relativeWidth: CGFloat {
        switch self {
        case .thin: 0.0055
        case .medium: 0.009
        case .thick: 0.014
        }
    }

}

private enum EditorHandleReference: Equatable {
    case arrow(annotationID: UUID, pointIndex: Int)
    case highlighter(annotationID: UUID, endpointIndex: Int)
}

private struct ScreenshotEditorSnapshot {
    var arrows: [SmoothArrowAnnotation]
    var highlighters: [HighlighterAnnotation]
}

@MainActor
struct ScreenshotEditorView: View {
    let sourceImage: NSImage
    let sourceTitle: String
    let onCopy: (Data) -> Void
    let onPaste: (Data) -> Void
    let onClose: () -> Void
    private let preferences: UserDefaults

    @State private var annotations: [SmoothArrowAnnotation] = []
    @State private var highlighters: [HighlighterAnnotation] = []
    @State private var undoStack: [ScreenshotEditorSnapshot] = []
    @State private var redoStack: [ScreenshotEditorSnapshot] = []
    @State private var selectedAnnotationID: UUID?
    @State private var draftPoints: [CGPoint] = []
    @State private var selectedTool: ScreenshotEditorTool = .smoothArrow
    @State private var selectedColor: ScreenshotAnnotationColor = .red
    @State private var selectedLineWeight: ArrowLineWeight = .medium
    @State private var selectedHighlighterWidthPixels: Double
    @State private var selectedHighlighterOpacityPercent: Double
    @State private var isHighlighterWidthSliderEditing = false
    @State private var isHighlighterOpacitySliderEditing = false
    @State private var activeHandleDrag: EditorHandleReference?
    @State private var errorMessage: String?
    @State private var statusMessage: String?
    @State private var isCloseConfirmationPresented = false

    init(
        sourceImage: NSImage,
        sourceTitle: String,
        preferences: UserDefaults = .standard,
        onCopy: @escaping (Data) -> Void,
        onPaste: @escaping (Data) -> Void,
        onClose: @escaping () -> Void
    ) {
        self.sourceImage = sourceImage
        self.sourceTitle = sourceTitle
        self.preferences = preferences
        self.onCopy = onCopy
        self.onPaste = onPaste
        self.onClose = onClose
        _selectedHighlighterWidthPixels = State(
            initialValue: ScreenshotEditorHighlighterPreferences.widthPixels(in: preferences)
        )
        _selectedHighlighterOpacityPercent = State(
            initialValue: ScreenshotEditorHighlighterPreferences.opacityPercent(in: preferences)
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            commandBar
            Divider()
            editorCanvas
            Divider()
            statusBar
        }
        .frame(minWidth: 1040, minHeight: 560)
        .alert("Не удалось выполнить действие", isPresented: errorBinding) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "Неизвестная ошибка")
        }
        .alert("Закрыть редактор?", isPresented: $isCloseConfirmationPresented) {
            Button("Отмена", role: .cancel) {}
            Button("Закрыть без сохранения", role: .destructive, action: closeEditor)
        } message: {
            Text("Несохранённые изменения будут отменены. Исходное изображение останется без изменений.")
        }
        .onExitCommand(perform: handleEscape)
        .onDeleteCommand(perform: deleteSelection)
    }

    private var commandBar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                HStack(spacing: 6) {
                    commandButton("Копировать", systemImage: "doc.on.doc") {
                        exportForCopy()
                    }
                    commandButton("Сохранить", systemImage: "square.and.arrow.down") {
                        saveToFile()
                    }
                    commandButton("Вставить", systemImage: "arrow.turn.down.left") {
                        exportForPaste()
                    }
                    commandButton("Закрыть", systemImage: "xmark.circle") {
                        requestClose()
                    }
                }

                Divider()
                    .frame(height: 32)

                Picker("Инструмент", selection: $selectedTool) {
                    ForEach(ScreenshotEditorTool.allCases) { tool in
                        Label(tool.title, systemImage: tool.systemImage)
                            .tag(tool)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 390)

                Spacer(minLength: 10)

                Button("Отменить", systemImage: "arrow.uturn.backward", action: undo)
                    .keyboardShortcut("z", modifiers: .command)
                    .disabled(undoStack.isEmpty)
                    .help("Отменить · ⌘Z")
                Button("Повторить", systemImage: "arrow.uturn.forward", action: redo)
                    .keyboardShortcut("z", modifiers: [.command, .shift])
                    .disabled(redoStack.isEmpty)
                    .help("Повторить · ⇧⌘Z")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            Divider()

            HStack(spacing: 12) {
                Text("Цвет")
                    .foregroundStyle(.secondary)

                HStack(spacing: 5) {
                    ForEach(ScreenshotAnnotationColor.palette) { color in
                        Button {
                            chooseColor(color)
                        } label: {
                            Circle()
                                .fill(color.swiftUIColor)
                                .frame(width: 18, height: 18)
                                .overlay {
                                    Circle()
                                        .stroke(
                                            selectedColor.id == color.id ? Color.accentColor : Color.primary.opacity(0.25),
                                            lineWidth: selectedColor.id == color.id ? 2.5 : 1
                                        )
                                }
                                .padding(3)
                        }
                        .buttonStyle(.plain)
                        .help(color.title)
                        .accessibilityLabel(color.title)
                    }
                }

                Divider()
                    .frame(height: 24)

                if isHighlighterContext {
                    Text("Ширина")
                        .foregroundStyle(.secondary)

                    Slider(
                        value: highlighterWidthSliderBinding,
                        in: highlighterWidthRange,
                        step: 1,
                        onEditingChanged: highlighterWidthSliderEditingChanged
                    )
                    .frame(width: 130)
                    .help("Изменить ширину маркера от 1 до 500 пикселей")
                    .accessibilityLabel("Ширина маркера")
                    .accessibilityValue("\(Int(selectedHighlighterWidthPixels)) пикселей")

                    TextField(
                        "32",
                        value: highlighterWidthFieldBinding,
                        format: .number.precision(.fractionLength(0))
                    )
                    .frame(width: 58)
                    .multilineTextAlignment(.trailing)
                    .help("Введите точную ширину от 1 до 500 пикселей")
                    .accessibilityLabel("Ширина маркера в пикселях")

                    Text("px")
                        .foregroundStyle(.secondary)

                    Divider()
                        .frame(height: 24)

                    Text("Непрозрачность")
                        .foregroundStyle(.secondary)

                    Slider(
                        value: highlighterOpacitySliderBinding,
                        in: highlighterOpacityRange,
                        step: 1,
                        onEditingChanged: highlighterOpacitySliderEditingChanged
                    )
                    .frame(width: 120)
                    .help("Изменить непрозрачность маркера от 5 до 100 процентов")
                    .accessibilityLabel("Непрозрачность маркера")
                    .accessibilityValue("\(Int(selectedHighlighterOpacityPercent)) процентов")

                    TextField(
                        "35",
                        value: highlighterOpacityFieldBinding,
                        format: .number.precision(.fractionLength(0))
                    )
                    .frame(width: 52)
                    .multilineTextAlignment(.trailing)
                    .help("Введите непрозрачность от 5 до 100 процентов")
                    .accessibilityLabel("Непрозрачность маркера в процентах")

                    Text("%")
                        .foregroundStyle(.secondary)
                } else {
                    Text("Толщина")
                        .foregroundStyle(.secondary)

                    Picker("Толщина", selection: lineWeightBinding) {
                        ForEach(ArrowLineWeight.allCases) { weight in
                            Text(weight.title).tag(weight)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 126)
                }

                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(Color.primary.opacity(0.035))
        }
        .controlSize(.regular)
    }

    private func commandButton(
        _ title: String,
        systemImage: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: systemImage)
                    .font(.system(size: 17))
                Text(title)
                    .font(.caption)
            }
            .frame(minWidth: 62)
        }
        .buttonStyle(.plain)
    }

    private var editorCanvas: some View {
        GeometryReader { proxy in
            let imageRect = aspectFitRect(
                imageSize: sourceImage.size,
                availableSize: proxy.size
            )

            ZStack(alignment: .topLeading) {
                Color(nsColor: .windowBackgroundColor)

                Image(nsImage: sourceImage)
                    .resizable()
                    .scaledToFit()
                    .frame(width: imageRect.width, height: imageRect.height)
                    .position(x: imageRect.midX, y: imageRect.midY)
                    .shadow(color: .black.opacity(0.16), radius: 12, y: 4)

                Canvas { context, _ in
                    for highlighter in highlighters {
                        draw(highlighter, in: imageRect, context: &context)
                    }
                    for annotation in annotations {
                        draw(annotation, in: imageRect, context: &context)
                    }
                    drawDraft(in: imageRect, context: &context)
                }

                selectionHandles(in: imageRect)
                draftHandles(in: imageRect)
            }
            .coordinateSpace(name: "ScreenshotEditorCanvas")
            .contentShape(Rectangle())
            .simultaneousGesture(
                DragGesture(
                    minimumDistance: 1,
                    coordinateSpace: .named("ScreenshotEditorCanvas")
                )
                .onChanged { value in
                    handleDrawingDragChanged(value, imageRect: imageRect)
                }
                .onEnded { _ in
                    handleDrawingDragEnded(imageRect: imageRect)
                }
            )
            .simultaneousGesture(
                SpatialTapGesture(coordinateSpace: .named("ScreenshotEditorCanvas"))
                    .onEnded { value in
                        handleCanvasTap(value.location, imageRect: imageRect)
                    }
            )
            .overlay(alignment: .topLeading) {
                if selectedTool.isDrawingTool, draftPoints.isEmpty {
                    Label(
                        selectedTool == .highlighter
                            ? "Протяните маркер по строке, которую нужно выделить"
                            : "Нажмите в основании и протяните к наконечнику",
                        systemImage: "cursorarrow.click"
                    )
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(9)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                    .padding(14)
                    .allowsHitTesting(false)
                }
            }
        }
        .onChange(of: selectedTool) { _, tool in
            if tool.isDrawingTool {
                selectedAnnotationID = nil
                draftPoints.removeAll()
                if tool == .highlighter, selectedColor == .red {
                    selectedColor = .yellow
                }
            }
        }
    }

    private var statusBar: some View {
        HStack(spacing: 10) {
            Text(sourceTitle)
                .lineLimit(1)
            Spacer()
            if let statusMessage {
                Label(statusMessage, systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .transition(.opacity)
            } else if !draftPoints.isEmpty {
                Text(
                    selectedTool == .highlighter
                        ? "Длина выделения задаётся протягиванием — отпустите кнопку мыши"
                        : "Протяните стрелку к нужной точке и отпустите кнопку мыши"
                )
                    .foregroundStyle(.secondary)
            } else if selectedAnnotationID != nil {
                Text(selectionStatusText)
                    .foregroundStyle(.secondary)
            } else if selectedTool == .highlighter {
                Text("Маркер выделяет строку · длина — мышью · ширина и непрозрачность — в панели")
                    .foregroundStyle(.secondary)
            } else {
                Text("Стрелка рисуется одним движением от основания к наконечнику")
                    .foregroundStyle(.secondary)
            }
        }
        .font(.caption)
        .padding(.horizontal, 14)
        .frame(height: 34)
    }

    private var selectionStatusText: String {
        if highlighters.contains(where: { $0.id == selectedAnnotationID }) {
            return "Крайние точки меняют длину · ширина и непрозрачность задаются в панели"
        }
        return "Щелчок по линии — добавить точку · перетаскивание — изгиб · двойной щелчок — удалить"
    }

    private var isHighlighterContext: Bool {
        selectedTool == .highlighter
            || highlighters.contains(where: { $0.id == selectedAnnotationID })
    }

    private func draw(
        _ annotation: SmoothArrowAnnotation,
        in imageRect: CGRect,
        context: inout GraphicsContext
    ) {
        let points = annotation.points(in: imageRect.size).map { point in
            CGPoint(x: point.x + imageRect.minX, y: point.y + imageRect.minY)
        }
        let lineWidth = renderedLineWidth(for: annotation, in: imageRect.size)
        guard let geometry = SmoothArrowGeometry.make(
            points: points,
            lineWidth: lineWidth,
            style: annotation.style
        ) else { return }

        let color = annotation.color.swiftUIColor
        context.stroke(
            Path(geometry.bodyPath),
            with: .color(color),
            style: StrokeStyle(lineWidth: geometry.bodyLineWidth, lineCap: .round, lineJoin: .round)
        )
        context.fill(Path(geometry.headPath), with: .color(color))
    }

    private func draw(
        _ highlighter: HighlighterAnnotation,
        in imageRect: CGRect,
        context: inout GraphicsContext
    ) {
        let endpoints = highlighter.endpoints(in: imageRect.size)
        var path = Path()
        path.move(to: CGPoint(
            x: imageRect.minX + endpoints.start.x,
            y: imageRect.minY + endpoints.start.y
        ))
        path.addLine(to: CGPoint(
            x: imageRect.minX + endpoints.end.x,
            y: imageRect.minY + endpoints.end.y
        ))
        context.stroke(
            path,
            with: .color(highlighter.color.swiftUIColor.opacity(highlighter.opacity)),
            style: StrokeStyle(
                lineWidth: renderedLineWidth(for: highlighter, in: imageRect.size),
                lineCap: .round,
                lineJoin: .round
            )
        )
    }

    private func drawDraft(in imageRect: CGRect, context: inout GraphicsContext) {
        guard draftPoints.count >= 2 else { return }
        if selectedTool == .highlighter {
            let draft = HighlighterAnnotation(
                normalizedStart: draftPoints[0],
                normalizedEnd: draftPoints[1],
                color: selectedColor,
                lineWidthPixels: selectedHighlighterWidthPixels,
                opacity: selectedHighlighterOpacityPercent / 100
            )
            draw(draft, in: imageRect, context: &context)
            return
        }
        let draft = SmoothArrowAnnotation(
            normalizedPoints: draftPoints,
            color: selectedColor,
            relativeLineWidth: selectedLineWeight.relativeWidth,
            style: selectedTool.arrowStyle ?? .smooth
        )
        draw(draft, in: imageRect, context: &context)
    }

    @ViewBuilder
    private func selectionHandles(in imageRect: CGRect) -> some View {
        if let annotationIndex = annotations.firstIndex(where: { $0.id == selectedAnnotationID }) {
            let annotation = annotations[annotationIndex]
            ForEach(Array(annotation.normalizedPoints.enumerated()), id: \.offset) { pointIndex, point in
                editorHandle(
                    at: point,
                    color: annotation.color.swiftUIColor,
                    imageRect: imageRect,
                    isTip: pointIndex == annotation.normalizedPoints.count - 1,
                    isRemovable: pointIndex > 0 && pointIndex < annotation.normalizedPoints.count - 1
                )
                .highPriorityGesture(
                    TapGesture(count: 2)
                        .onEnded {
                            removeControlPoint(
                                annotationID: annotation.id,
                                pointIndex: pointIndex
                            )
                        }
                )
                .simultaneousGesture(
                    DragGesture(
                        minimumDistance: 1,
                        coordinateSpace: .named("ScreenshotEditorCanvas")
                    )
                    .onChanged { value in
                        moveArrowHandle(
                            annotationID: annotation.id,
                            pointIndex: pointIndex,
                            to: value.location,
                            imageRect: imageRect
                        )
                    }
                    .onEnded { _ in
                        activeHandleDrag = nil
                    }
                )
            }
        } else if let highlighterIndex = highlighters.firstIndex(where: { $0.id == selectedAnnotationID }) {
            let highlighter = highlighters[highlighterIndex]
            let endpoints = [highlighter.normalizedStart, highlighter.normalizedEnd]
            ForEach(Array(endpoints.enumerated()), id: \.offset) { endpointIndex, point in
                highlighterHandle(
                    at: point,
                    color: highlighter.color.swiftUIColor,
                    imageRect: imageRect
                )
                .simultaneousGesture(
                    DragGesture(
                        minimumDistance: 1,
                        coordinateSpace: .named("ScreenshotEditorCanvas")
                    )
                    .onChanged { value in
                        moveHighlighterEndpoint(
                            annotationID: highlighter.id,
                            endpointIndex: endpointIndex,
                            to: value.location,
                            imageRect: imageRect
                        )
                    }
                    .onEnded { _ in
                        activeHandleDrag = nil
                    }
                )
            }
        }
    }

    @ViewBuilder
    private func draftHandles(in imageRect: CGRect) -> some View {
        if let startPoint = draftPoints.first {
            editorHandle(
                at: startPoint,
                color: selectedColor.swiftUIColor,
                imageRect: imageRect,
                isTip: false,
                isRemovable: false
            )
                .allowsHitTesting(false)
        }
    }

    private func editorHandle(
        at normalizedPoint: CGPoint,
        color: Color,
        imageRect: CGRect,
        isTip: Bool,
        isRemovable: Bool
    ) -> some View {
        ZStack {
            if isTip {
                Circle()
                    .fill(color)
                    .frame(width: 7, height: 7)
                    .overlay {
                        Circle().stroke(.white.opacity(0.95), lineWidth: 1)
                    }
            } else {
                Circle()
                    .fill(.white)
                    .frame(width: 11, height: 11)
                    .overlay {
                        Circle().stroke(color, lineWidth: 2.5)
                    }
            }
        }
            .frame(width: 18, height: 18)
            .contentShape(Circle())
            .shadow(color: .black.opacity(0.25), radius: 1.2)
            .position(
                x: imageRect.minX + normalizedPoint.x * imageRect.width,
                y: imageRect.minY + normalizedPoint.y * imageRect.height
            )
            .help(
                isRemovable
                    ? "Перетащите для изменения изгиба · двойной щелчок удаляет точку"
                    : "Перетащите точку для изменения стрелки"
            )
            .accessibilityLabel(
                isTip ? "Наконечник стрелки" : (isRemovable ? "Точка изгиба" : "Основание стрелки")
            )
            .accessibilityHint(isRemovable ? "Двойной щелчок удаляет точку" : "Перетаскивайте для изменения стрелки")
    }

    private func highlighterHandle(
        at normalizedPoint: CGPoint,
        color: Color,
        imageRect: CGRect
    ) -> some View {
        Capsule()
            .fill(.white)
            .frame(width: 10, height: 18)
            .overlay {
                Capsule().stroke(color, lineWidth: 2.5)
            }
            .frame(width: 24, height: 30)
            .contentShape(Rectangle())
            .shadow(color: .black.opacity(0.25), radius: 1.2)
            .position(
                x: imageRect.minX + normalizedPoint.x * imageRect.width,
                y: imageRect.minY + normalizedPoint.y * imageRect.height
            )
            .help("Перетащите для изменения длины и направления выделения")
            .accessibilityLabel("Край маркера")
            .accessibilityHint("Перетаскивайте для изменения длины выделения")
    }

    private func handleCanvasTap(_ location: CGPoint, imageRect: CGRect) {
        guard imageRect.contains(location) else { return }
        let localPoint = CGPoint(
            x: location.x - imageRect.minX,
            y: location.y - imageRect.minY
        )

        switch selectedTool {
        case .smoothArrow, .accentArrow, .highlighter:
            return
        case .select:
            let hitAnnotationID = annotationID(
                at: localPoint,
                imageSize: imageRect.size
            )
            if hitAnnotationID == selectedAnnotationID,
               let hitAnnotationID,
               addControlPoint(
                   to: hitAnnotationID,
                   near: localPoint,
                   imageSize: imageRect.size
               ) {
                showStatus("Точка добавлена")
                return
            }
            selectedAnnotationID = hitAnnotationID
            synchronizeStyleWithSelection()
        }
    }

    private func handleDrawingDragChanged(
        _ value: DragGesture.Value,
        imageRect: CGRect
    ) {
        guard selectedTool.isDrawingTool,
              imageRect.contains(value.startLocation) else { return }

        let start = localPoint(value.startLocation, in: imageRect)
        let end = localPoint(clamped(value.location, to: imageRect), in: imageRect)
        draftPoints = [
            HighlighterAnnotation.normalized(start, in: imageRect.size),
            HighlighterAnnotation.normalized(end, in: imageRect.size)
        ]
    }

    private func handleDrawingDragEnded(imageRect: CGRect) {
        guard selectedTool.isDrawingTool,
              draftPoints.count == 2 else { return }

        let points = draftPoints.map { point in
            CGPoint(x: point.x * imageRect.width, y: point.y * imageRect.height)
        }
        guard hypot(points[1].x - points[0].x, points[1].y - points[0].y) >= 12 else {
            draftPoints.removeAll()
            showStatus(
                selectedTool == .highlighter
                    ? "Протяните маркер немного дальше"
                    : "Протяните стрелку немного дальше"
            )
            return
        }
        finishDraft()
    }

    private func addControlPoint(
        to annotationID: UUID,
        near point: CGPoint,
        imageSize: CGSize
    ) -> Bool {
        guard let annotationIndex = annotations.firstIndex(where: { $0.id == annotationID }) else {
            return false
        }
        let annotation = annotations[annotationIndex]
        let points = annotation.points(in: imageSize)
        guard !points.contains(where: { existingPoint in
            hypot(existingPoint.x - point.x, existingPoint.y - point.y) < 14
        }) else {
            return false
        }

        let lineWidth = renderedLineWidth(for: annotation, in: imageSize)
        guard let geometry = SmoothArrowGeometry.make(
                  points: points,
                  lineWidth: lineWidth,
                  style: annotation.style
              ),
              let insertion = SmoothArrowGeometry.insertion(
                  near: point,
                  geometry: geometry,
                  tolerance: max(10, lineWidth)
              ),
              insertion.pointIndex < annotation.normalizedPoints.count else {
            return false
        }

        pushUndoState()
        annotations[annotationIndex].normalizedPoints.insert(
            SmoothArrowAnnotation.normalized(insertion.point, in: imageSize),
            at: insertion.pointIndex
        )
        return true
    }

    private func annotationID(at point: CGPoint, imageSize: CGSize) -> UUID? {
        for annotation in annotations.reversed() {
            let lineWidth = renderedLineWidth(for: annotation, in: imageSize)
            guard let geometry = SmoothArrowGeometry.make(
                points: annotation.points(in: imageSize),
                lineWidth: lineWidth,
                style: annotation.style
            ) else { continue }
            if SmoothArrowGeometry.contains(
                point,
                geometry: geometry,
                lineWidth: lineWidth
            ) {
                return annotation.id
            }
        }
        for highlighter in highlighters.reversed() {
            let endpoints = highlighter.endpoints(in: imageSize)
            if HighlighterGeometry.contains(
                point,
                start: endpoints.start,
                end: endpoints.end,
                lineWidth: renderedLineWidth(for: highlighter, in: imageSize)
            ) {
                return highlighter.id
            }
        }
        return nil
    }

    private func moveArrowHandle(
        annotationID: UUID,
        pointIndex: Int,
        to location: CGPoint,
        imageRect: CGRect
    ) {
        let handle = EditorHandleReference.arrow(
            annotationID: annotationID,
            pointIndex: pointIndex
        )
        if activeHandleDrag != handle {
            pushUndoState()
            activeHandleDrag = handle
        }
        guard let annotationIndex = annotations.firstIndex(where: { $0.id == annotationID }),
              annotations[annotationIndex].normalizedPoints.indices.contains(pointIndex) else {
            return
        }

        let localPoint = CGPoint(
            x: location.x - imageRect.minX,
            y: location.y - imageRect.minY
        )
        annotations[annotationIndex].normalizedPoints[pointIndex] = SmoothArrowAnnotation.normalized(
            localPoint,
            in: imageRect.size
        )
    }

    private func moveHighlighterEndpoint(
        annotationID: UUID,
        endpointIndex: Int,
        to location: CGPoint,
        imageRect: CGRect
    ) {
        let handle = EditorHandleReference.highlighter(
            annotationID: annotationID,
            endpointIndex: endpointIndex
        )
        if activeHandleDrag != handle {
            pushUndoState()
            activeHandleDrag = handle
        }
        guard let annotationIndex = highlighters.firstIndex(where: { $0.id == annotationID }) else {
            return
        }

        let local = localPoint(clamped(location, to: imageRect), in: imageRect)
        highlighters[annotationIndex].setEndpoint(
            at: endpointIndex,
            to: local,
            in: imageRect.size
        )
    }

    private func removeControlPoint(
        annotationID: UUID,
        pointIndex: Int
    ) {
        guard let annotationIndex = annotations.firstIndex(where: { $0.id == annotationID }),
              pointIndex > 0,
              pointIndex < annotations[annotationIndex].normalizedPoints.count - 1 else {
            return
        }

        pushUndoState()
        guard annotations[annotationIndex].removeControlPoint(at: pointIndex) else {
            undoStack.removeLast()
            return
        }
        activeHandleDrag = nil
        showStatus("Точка удалена")
    }

    private func finishDraft() {
        guard draftPoints.count >= 2 else { return }
        pushUndoState()
        if selectedTool == .highlighter {
            let highlighter = HighlighterAnnotation(
                normalizedStart: draftPoints[0],
                normalizedEnd: draftPoints[1],
                color: selectedColor,
                lineWidthPixels: selectedHighlighterWidthPixels,
                opacity: selectedHighlighterOpacityPercent / 100
            )
            highlighters.append(highlighter)
            selectedAnnotationID = highlighter.id
            draftPoints.removeAll()
            selectedTool = .select
            return
        }
        let annotation = SmoothArrowAnnotation(
            normalizedPoints: draftPoints,
            color: selectedColor,
            relativeLineWidth: selectedLineWeight.relativeWidth,
            style: selectedTool.arrowStyle ?? .smooth
        )
        annotations.append(annotation)
        selectedAnnotationID = annotation.id
        draftPoints.removeAll()
        selectedTool = .select
    }

    private func deleteSelection() {
        if !draftPoints.isEmpty {
            draftPoints.removeLast()
            return
        }
        guard let selectedAnnotationID,
              annotations.contains(where: { $0.id == selectedAnnotationID })
                || highlighters.contains(where: { $0.id == selectedAnnotationID }) else { return }
        pushUndoState()
        annotations.removeAll(where: { $0.id == selectedAnnotationID })
        highlighters.removeAll(where: { $0.id == selectedAnnotationID })
        self.selectedAnnotationID = nil
    }

    private func chooseColor(_ color: ScreenshotAnnotationColor) {
        selectedColor = color
        if let index = annotations.firstIndex(where: { $0.id == selectedAnnotationID }),
           annotations[index].color != color {
            pushUndoState()
            annotations[index].color = color
        } else if let index = highlighters.firstIndex(where: { $0.id == selectedAnnotationID }),
                  highlighters[index].color != color {
            pushUndoState()
            highlighters[index].color = color
        }
    }

    private var lineWeightBinding: Binding<ArrowLineWeight> {
        Binding(
            get: { selectedLineWeight },
            set: { weight in
                selectedLineWeight = weight
                if let index = annotations.firstIndex(where: { $0.id == selectedAnnotationID }),
                   annotations[index].relativeLineWidth != weight.relativeWidth {
                    pushUndoState()
                    annotations[index].relativeLineWidth = weight.relativeWidth
                }
            }
        )
    }

    private var highlighterWidthRange: ClosedRange<Double> {
        ScreenshotEditorHighlighterPreferences.widthPixelsRange
    }

    private var highlighterOpacityRange: ClosedRange<Double> {
        ScreenshotEditorHighlighterPreferences.opacityPercentRange
    }

    private var highlighterWidthSliderBinding: Binding<Double> {
        Binding(
            get: { selectedHighlighterWidthPixels },
            set: { width in
                applyHighlighterWidth(width, recordsUndo: false)
            }
        )
    }

    private var highlighterWidthFieldBinding: Binding<Double> {
        Binding(
            get: { selectedHighlighterWidthPixels },
            set: { width in
                applyHighlighterWidth(width, recordsUndo: true)
            }
        )
    }

    private var highlighterOpacitySliderBinding: Binding<Double> {
        Binding(
            get: { selectedHighlighterOpacityPercent },
            set: { opacity in
                applyHighlighterOpacity(opacity, recordsUndo: false)
            }
        )
    }

    private var highlighterOpacityFieldBinding: Binding<Double> {
        Binding(
            get: { selectedHighlighterOpacityPercent },
            set: { opacity in
                applyHighlighterOpacity(opacity, recordsUndo: true)
            }
        )
    }

    private func highlighterWidthSliderEditingChanged(_ isEditing: Bool) {
        if isEditing,
           !isHighlighterWidthSliderEditing,
           highlighters.contains(where: { $0.id == selectedAnnotationID }) {
            pushUndoState()
        }
        isHighlighterWidthSliderEditing = isEditing
    }

    private func highlighterOpacitySliderEditingChanged(_ isEditing: Bool) {
        if isEditing,
           !isHighlighterOpacitySliderEditing,
           highlighters.contains(where: { $0.id == selectedAnnotationID }) {
            pushUndoState()
        }
        isHighlighterOpacitySliderEditing = isEditing
    }

    private func applyHighlighterWidth(_ width: Double, recordsUndo: Bool) {
        guard width.isFinite else { return }
        let clampedWidth = min(
            max(width.rounded(), highlighterWidthRange.lowerBound),
            highlighterWidthRange.upperBound
        )
        selectedHighlighterWidthPixels = ScreenshotEditorHighlighterPreferences.saveWidthPixels(
            clampedWidth,
            in: preferences
        )

        guard let index = highlighters.firstIndex(where: { $0.id == selectedAnnotationID }),
              highlighters[index].lineWidthPixels != CGFloat(clampedWidth) else { return }
        if recordsUndo {
            pushUndoState()
        }
        highlighters[index].lineWidthPixels = CGFloat(clampedWidth)
    }

    private func applyHighlighterOpacity(_ opacity: Double, recordsUndo: Bool) {
        guard opacity.isFinite else { return }
        let clampedOpacity = min(
            max(opacity.rounded(), highlighterOpacityRange.lowerBound),
            highlighterOpacityRange.upperBound
        )
        selectedHighlighterOpacityPercent = ScreenshotEditorHighlighterPreferences.saveOpacityPercent(
            clampedOpacity,
            in: preferences
        )

        let normalizedOpacity = clampedOpacity / 100
        guard let index = highlighters.firstIndex(where: { $0.id == selectedAnnotationID }),
              highlighters[index].opacity != normalizedOpacity else { return }
        if recordsUndo {
            pushUndoState()
        }
        highlighters[index].opacity = normalizedOpacity
    }

    private func synchronizeStyleWithSelection() {
        if let annotation = annotations.first(where: { $0.id == selectedAnnotationID }) {
            selectedColor = annotation.color
            selectedLineWeight = ArrowLineWeight.allCases.min { lhs, rhs in
                abs(lhs.relativeWidth - annotation.relativeLineWidth)
                    < abs(rhs.relativeWidth - annotation.relativeLineWidth)
            } ?? .medium
        } else if let highlighter = highlighters.first(where: { $0.id == selectedAnnotationID }) {
            selectedColor = highlighter.color
            selectedHighlighterWidthPixels = Double(highlighter.lineWidthPixels)
            selectedHighlighterOpacityPercent = highlighter.opacity * 100
        }
    }

    private func pushUndoState() {
        undoStack.append(currentSnapshot)
        if undoStack.count > 50 {
            undoStack.removeFirst(undoStack.count - 50)
        }
        redoStack.removeAll()
    }

    private func undo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(currentSnapshot)
        restore(previous)
        normalizeSelection()
    }

    private func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(currentSnapshot)
        restore(next)
        normalizeSelection()
    }

    private func normalizeSelection() {
        if let selectedAnnotationID,
           !annotations.contains(where: { $0.id == selectedAnnotationID }),
           !highlighters.contains(where: { $0.id == selectedAnnotationID }) {
            self.selectedAnnotationID = annotations.last?.id ?? highlighters.last?.id
        }
        synchronizeStyleWithSelection()
    }

    private var currentSnapshot: ScreenshotEditorSnapshot {
        ScreenshotEditorSnapshot(arrows: annotations, highlighters: highlighters)
    }

    private func restore(_ snapshot: ScreenshotEditorSnapshot) {
        annotations = snapshot.arrows
        highlighters = snapshot.highlighters
    }

    private func handleEscape() {
        if !draftPoints.isEmpty {
            draftPoints.removeAll()
        } else if selectedAnnotationID != nil {
            selectedAnnotationID = nil
        } else {
            requestClose()
        }
    }

    private func closeEditor() {
        draftPoints.removeAll()
        selectedAnnotationID = nil
        onClose()
    }

    private func requestClose() {
        if annotations.isEmpty && highlighters.isEmpty && draftPoints.isEmpty {
            closeEditor()
        } else {
            isCloseConfirmationPresented = true
        }
    }

    private func exportForCopy() {
        guard let data = renderedData() else { return }
        onCopy(data)
        showStatus("Скопировано")
    }

    private func exportForPaste() {
        guard let data = renderedData() else { return }
        onClose()
        onPaste(data)
    }

    private func saveToFile() {
        guard let data = renderedData() else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = defaultFileName
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                try data.write(to: url, options: .atomic)
                Task { @MainActor in showStatus("Сохранено") }
            } catch {
                Task { @MainActor in errorMessage = error.localizedDescription }
            }
        }
    }

    private func renderedData() -> Data? {
        guard draftPoints.isEmpty else {
            errorMessage = "Сначала завершите или отмените текущую стрелку."
            return nil
        }
        guard let data = ScreenshotEditorRenderer.pngData(
            sourceImage: sourceImage,
            annotations: annotations,
            highlighters: highlighters
        ) else {
            errorMessage = "Не удалось подготовить PNG-изображение."
            return nil
        }
        return data
    }

    private func showStatus(_ message: String) {
        statusMessage = message
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            if statusMessage == message {
                statusMessage = nil
            }
        }
    }

    private var defaultFileName: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH-mm-ss"
        return "\(formatter.string(from: .now)) ABPocket.png"
    }

    private var errorBinding: Binding<Bool> {
        Binding(
            get: { errorMessage != nil },
            set: { isPresented in
                if !isPresented { errorMessage = nil }
            }
        )
    }

    private func renderedLineWidth(
        for annotation: SmoothArrowAnnotation,
        in imageSize: CGSize
    ) -> CGFloat {
        max(2, annotation.relativeLineWidth * min(imageSize.width, imageSize.height))
    }

    private func renderedLineWidth(
        for highlighter: HighlighterAnnotation,
        in imageSize: CGSize
    ) -> CGFloat {
        let pixelSize = sourcePixelSize
        guard pixelSize.width > 0, pixelSize.height > 0 else {
            return max(1, highlighter.lineWidthPixels)
        }
        let displayScale = min(
            imageSize.width / pixelSize.width,
            imageSize.height / pixelSize.height
        )
        return max(1, highlighter.lineWidthPixels * displayScale)
    }

    private var sourcePixelSize: CGSize {
        guard let image = sourceImage.cgImage(
            forProposedRect: nil,
            context: nil,
            hints: nil
        ) else { return sourceImage.size }
        return CGSize(width: image.width, height: image.height)
    }

    private func aspectFitRect(imageSize: CGSize, availableSize: CGSize) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0 else { return .zero }
        let inset: CGFloat = 30
        let availableWidth = max(1, availableSize.width - inset * 2)
        let availableHeight = max(1, availableSize.height - inset * 2)
        let scale = min(
            availableWidth / imageSize.width,
            availableHeight / imageSize.height
        )
        let fittedSize = CGSize(
            width: imageSize.width * scale,
            height: imageSize.height * scale
        )
        return CGRect(
            x: (availableSize.width - fittedSize.width) / 2,
            y: (availableSize.height - fittedSize.height) / 2,
            width: fittedSize.width,
            height: fittedSize.height
        )
    }

    private func localPoint(_ point: CGPoint, in imageRect: CGRect) -> CGPoint {
        CGPoint(x: point.x - imageRect.minX, y: point.y - imageRect.minY)
    }

    private func clamped(_ point: CGPoint, to rect: CGRect) -> CGPoint {
        CGPoint(
            x: min(max(point.x, rect.minX), rect.maxX),
            y: min(max(point.y, rect.minY), rect.maxY)
        )
    }
}

private extension ScreenshotAnnotationColor {
    var swiftUIColor: Color {
        Color(red: red, green: green, blue: blue, opacity: alpha)
    }
}
