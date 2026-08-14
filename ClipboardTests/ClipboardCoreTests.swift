import AppKit
import XCTest
import SQLite3
@testable import Clipboard

final class ClipboardCoreTests: XCTestCase {
    @MainActor
    func testTextHashUsesVisibleTextAndExactHashKeepsFormatting() {
        let plain = ClipboardPayload.text(plain: "Привет", rtf: nil, html: nil)
        let samePlain = ClipboardPayload.text(plain: "Привет", rtf: nil, html: nil)
        let rich = ClipboardPayload.text(plain: "Привет", rtf: Data("rtf".utf8), html: nil)
        let other = ClipboardPayload.text(plain: "Другой текст", rtf: nil, html: nil)

        XCTAssertEqual(ClipboardHasher.hash(plain), ClipboardHasher.hash(samePlain))
        XCTAssertEqual(ClipboardHasher.hash(plain), ClipboardHasher.hash(rich))
        XCTAssertNotEqual(ClipboardHasher.hash(plain), ClipboardHasher.hash(other))
        XCTAssertNotEqual(ClipboardHasher.exactHash(plain), ClipboardHasher.exactHash(rich))
    }

    @MainActor
    func testCopySoundCoalescesRapidRepresentations() {
        let player = ActionSoundPlayer()
        player.isEnabled = false
        let start = Date(timeIntervalSince1970: 100)

        XCTAssertTrue(player.shouldPlayCapture(contentHash: "same", now: start))
        XCTAssertFalse(player.shouldPlayCapture(contentHash: "same", now: start.addingTimeInterval(0.35)))
        XCTAssertTrue(player.shouldPlayCapture(contentHash: "same", now: start.addingTimeInterval(2)))
        XCTAssertTrue(player.shouldPlayCapture(contentHash: "other", now: start.addingTimeInterval(2.1)))
    }

    func testSoundCatalogOffersCopyLessSystemAndCustomChoices() {
        XCTAssertEqual(ActionSoundCatalog.lightChoices.count, 25)
        XCTAssertEqual(ActionSoundCatalog.firmChoices.count, 25)
        XCTAssertEqual(ActionSoundCatalog.utilityChoices.count, 1)
        XCTAssertEqual(ActionSoundCatalog.copyLessChoices.count, 3)
        XCTAssertEqual(ActionSoundCatalog.systemChoices.count, 14)
        XCTAssertEqual(ActionSoundCatalog.allChoices.count, 68)
        XCTAssertEqual(Set(ActionSoundCatalog.allChoices.map(\.id)).count, 68)
        XCTAssertEqual(ActionSoundCatalog.selectableIdentifiers.count, 69)
        XCTAssertFalse(ActionSoundCatalog.contains(ActionSoundCatalog.noneIdentifier))
        XCTAssertTrue(ActionSoundCatalog.containsSelectable(ActionSoundCatalog.noneIdentifier))
        XCTAssertTrue(ActionSoundCatalog.contains(ActionSoundCatalog.defaultCaptureIdentifier))
        XCTAssertTrue(ActionSoundCatalog.contains(ActionSoundCatalog.defaultCopyIdentifier))
        XCTAssertTrue(ActionSoundCatalog.contains(ActionSoundCatalog.defaultPasteIdentifier))
        XCTAssertTrue(ActionSoundCatalog.contains(ActionSoundCatalog.defaultErrorIdentifier))
        XCTAssertEqual(ActionSoundCatalog.defaultDeleteIdentifier, ActionSoundCatalog.noneIdentifier)
        XCTAssertEqual(ActionSoundCatalog.defaultErrorIdentifier, "ERR")
        XCTAssertEqual(ActionSoundCatalog.defaultCaptureIdentifier, "C02")
        XCTAssertEqual(ActionSoundCatalog.defaultCopyIdentifier, "C02")
        XCTAssertEqual(ActionSoundCatalog.defaultPasteIdentifier, "P01")
        XCTAssertEqual(ActionSoundCatalog.copyLessResourceName(for: "CL01"), "multimedia_max_min_interface_sound_wooden_min.mp3")
        XCTAssertEqual(ActionSoundCatalog.systemSoundName(for: "M14"), "Submarine")
    }

    func testSoundSelectionMovesWithArrowOffsetsAndStopsAtEdges() {
        XCTAssertEqual(
            ActionSoundCatalog.adjacentIdentifier(to: ActionSoundCatalog.noneIdentifier, offset: 1),
            ActionSoundCatalog.defaultErrorIdentifier
        )
        XCTAssertEqual(
            ActionSoundCatalog.adjacentIdentifier(to: ActionSoundCatalog.defaultErrorIdentifier, offset: -1),
            ActionSoundCatalog.noneIdentifier
        )
        XCTAssertEqual(ActionSoundCatalog.adjacentIdentifier(to: ActionSoundCatalog.noneIdentifier, offset: -1), ActionSoundCatalog.noneIdentifier)
        XCTAssertEqual(ActionSoundCatalog.adjacentIdentifier(to: "P25", offset: 1), "P25")
    }

    func testHistoryLayoutUsesExpectedKeyboardOffsets() {
        XCTAssertEqual(HistoryLayout.grid.selectionOffset(horizontal: 1, vertical: 0), 1)
        XCTAssertEqual(HistoryLayout.grid.selectionOffset(horizontal: 0, vertical: 1), 2)
        XCTAssertEqual(HistoryLayout.list.selectionOffset(horizontal: 1, vertical: 0), 0)
        XCTAssertEqual(HistoryLayout.list.selectionOffset(horizontal: 0, vertical: 1), 1)
        XCTAssertEqual(HistoryLayout.list.selectionOffset(horizontal: 0, vertical: -1), -1)
    }

    func testSmoothArrowSplinePassesThroughEveryBodyAnchor() {
        let points = [
            CGPoint(x: 20, y: 30),
            CGPoint(x: 80, y: 120),
            CGPoint(x: 170, y: 75),
            CGPoint(x: 260, y: 140)
        ]

        let segments = SmoothArrowGeometry.curveSegments(through: points)

        XCTAssertEqual(segments.count, points.count - 1)
        for index in segments.indices {
            XCTAssertEqual(segments[index].start, points[index])
            XCTAssertEqual(segments[index].end, points[index + 1])
        }
    }

    func testSmoothArrowSplineHasContinuousTangentsAtEditablePoints() {
        let points = [
            CGPoint(x: 10, y: 40),
            CGPoint(x: 80, y: 160),
            CGPoint(x: 190, y: 70),
            CGPoint(x: 300, y: 130)
        ]
        let segments = SmoothArrowGeometry.curveSegments(through: points)

        for index in 1..<(points.count - 1) {
            let incoming = CGPoint(
                x: segments[index - 1].end.x - segments[index - 1].secondControl.x,
                y: segments[index - 1].end.y - segments[index - 1].secondControl.y
            )
            let outgoing = CGPoint(
                x: segments[index].firstControl.x - segments[index].start.x,
                y: segments[index].firstControl.y - segments[index].start.y
            )

            XCTAssertEqual(incoming.x, outgoing.x, accuracy: 0.0001)
            XCTAssertEqual(incoming.y, outgoing.y, accuracy: 0.0001)
        }
    }

    func testSmoothArrowHeadIsSymmetricalAndAlignedWithItsTip() throws {
        let tip = CGPoint(x: 310, y: 130)
        let geometry = try XCTUnwrap(
            SmoothArrowGeometry.make(
                points: [
                    CGPoint(x: 20, y: 30),
                    CGPoint(x: 120, y: 160),
                    CGPoint(x: 230, y: 80),
                    tip
                ],
                lineWidth: 7
            )
        )
        let firstWing = geometry.headWingPoints.0
        let secondWing = geometry.headWingPoints.1
        let wingMidpoint = CGPoint(
            x: (firstWing.x + secondWing.x) / 2,
            y: (firstWing.y + secondWing.y) / 2
        )
        let firstRadius = hypot(
            firstWing.x - geometry.headBaseCenter.x,
            firstWing.y - geometry.headBaseCenter.y
        )
        let secondRadius = hypot(
            secondWing.x - geometry.headBaseCenter.x,
            secondWing.y - geometry.headBaseCenter.y
        )

        XCTAssertEqual(geometry.tip, tip)
        XCTAssertEqual(wingMidpoint.x, geometry.headBaseCenter.x, accuracy: 0.0001)
        XCTAssertEqual(wingMidpoint.y, geometry.headBaseCenter.y, accuracy: 0.0001)
        XCTAssertEqual(firstRadius, secondRadius, accuracy: 0.0001)
        XCTAssertEqual(geometry.bodyAnchorPoints.last, geometry.headBaseCenter)

        let terminalSegment = try XCTUnwrap(
            geometry.bodyCurveSegments.last
        )
        let curveTangent = CGPoint(
            x: terminalSegment.end.x - terminalSegment.secondControl.x,
            y: terminalSegment.end.y - terminalSegment.secondControl.y
        )
        let headDirection = CGPoint(
            x: geometry.tip.x - geometry.headBaseCenter.x,
            y: geometry.tip.y - geometry.headBaseCenter.y
        )
        XCTAssertEqual(
            curveTangent.x * headDirection.y - curveTangent.y * headDirection.x,
            0,
            accuracy: 0.0001
        )
        XCTAssertGreaterThan(
            curveTangent.x * headDirection.x + curveTangent.y * headDirection.y,
            0
        )
    }

    func testSmoothArrowHeadDirectionRespondsToEarlierTrajectoryPoint() throws {
        let sharedLastPoint = CGPoint(x: 240, y: 150)
        let sharedTip = CGPoint(x: 320, y: 70)
        let upperApproach = try XCTUnwrap(
            SmoothArrowGeometry.make(
                points: [
                    CGPoint(x: 20, y: 180),
                    CGPoint(x: 135, y: 35),
                    sharedLastPoint,
                    sharedTip
                ],
                lineWidth: 8
            )
        )
        let lowerApproach = try XCTUnwrap(
            SmoothArrowGeometry.make(
                points: [
                    CGPoint(x: 20, y: 180),
                    CGPoint(x: 135, y: 260),
                    sharedLastPoint,
                    sharedTip
                ],
                lineWidth: 8
            )
        )
        let upperDirection = CGPoint(
            x: upperApproach.tip.x - upperApproach.headBaseCenter.x,
            y: upperApproach.tip.y - upperApproach.headBaseCenter.y
        )
        let lowerDirection = CGPoint(
            x: lowerApproach.tip.x - lowerApproach.headBaseCenter.x,
            y: lowerApproach.tip.y - lowerApproach.headBaseCenter.y
        )

        XCTAssertNotEqual(upperDirection.x, lowerDirection.x, accuracy: 0.5)
        XCTAssertNotEqual(upperDirection.y, lowerDirection.y, accuracy: 0.5)
    }

    func testAccentArrowIsWiderAndHasLargerHeadThanSmoothArrow() throws {
        let points = [
            CGPoint(x: 20, y: 140),
            CGPoint(x: 170, y: 50),
            CGPoint(x: 340, y: 120)
        ]
        let smooth = try XCTUnwrap(
            SmoothArrowGeometry.make(points: points, lineWidth: 7, style: .smooth)
        )
        let accent = try XCTUnwrap(
            SmoothArrowGeometry.make(points: points, lineWidth: 7, style: .accent)
        )
        let smoothHeadWidth = hypot(
            smooth.headWingPoints.0.x - smooth.headWingPoints.1.x,
            smooth.headWingPoints.0.y - smooth.headWingPoints.1.y
        )
        let accentHeadWidth = hypot(
            accent.headWingPoints.0.x - accent.headWingPoints.1.x,
            accent.headWingPoints.0.y - accent.headWingPoints.1.y
        )

        XCTAssertGreaterThan(accent.bodyLineWidth, smooth.bodyLineWidth)
        XCTAssertGreaterThan(accentHeadWidth, smoothHeadWidth)
        XCTAssertEqual(accent.tip, smooth.tip)
    }

    func testArrowAnnotationStoresAccentStyle() {
        let annotation = SmoothArrowAnnotation(
            normalizedPoints: [CGPoint(x: 0.1, y: 0.2), CGPoint(x: 0.9, y: 0.8)],
            style: .accent
        )

        XCTAssertEqual(annotation.style, .accent)
    }

    func testHighlighterStoresClampedEndpointsPixelWidthAndOpacity() {
        let annotation = HighlighterAnnotation(
            normalizedStart: CGPoint(x: -0.2, y: 0.25),
            normalizedEnd: CGPoint(x: 1.4, y: 0.75),
            color: .yellow,
            lineWidthPixels: 48,
            opacity: 1.5
        )

        XCTAssertEqual(annotation.normalizedStart, CGPoint(x: 0, y: 0.25))
        XCTAssertEqual(annotation.normalizedEnd, CGPoint(x: 1, y: 0.75))
        XCTAssertEqual(annotation.lineWidthPixels, 48)
        XCTAssertEqual(annotation.opacity, 1)
    }

    func testHighlighterPreferencesPersistAndClampWidthAndOpacity() throws {
        let suiteName = "ScreenshotEditorHighlighterPreferences.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        XCTAssertEqual(
            ScreenshotEditorHighlighterPreferences.widthPixels(in: defaults),
            Double(HighlighterAnnotation.defaultLineWidthPixels)
        )
        XCTAssertEqual(
            ScreenshotEditorHighlighterPreferences.opacityPercent(in: defaults),
            HighlighterAnnotation.defaultOpacity * 100
        )

        ScreenshotEditorHighlighterPreferences.saveWidthPixels(73, in: defaults)
        ScreenshotEditorHighlighterPreferences.saveOpacityPercent(62, in: defaults)
        XCTAssertEqual(ScreenshotEditorHighlighterPreferences.widthPixels(in: defaults), 73)
        XCTAssertEqual(ScreenshotEditorHighlighterPreferences.opacityPercent(in: defaults), 62)

        ScreenshotEditorHighlighterPreferences.saveWidthPixels(900, in: defaults)
        ScreenshotEditorHighlighterPreferences.saveOpacityPercent(-10, in: defaults)
        XCTAssertEqual(ScreenshotEditorHighlighterPreferences.widthPixels(in: defaults), 500)
        XCTAssertEqual(ScreenshotEditorHighlighterPreferences.opacityPercent(in: defaults), 5)
    }

    func testHighlighterEndpointsCanChangeItsLength() {
        var annotation = HighlighterAnnotation(
            normalizedStart: CGPoint(x: 0.1, y: 0.5),
            normalizedEnd: CGPoint(x: 0.6, y: 0.5)
        )

        annotation.setEndpoint(at: 1, to: CGPoint(x: 900, y: 250), in: CGSize(width: 1000, height: 500))

        XCTAssertEqual(annotation.normalizedStart, CGPoint(x: 0.1, y: 0.5))
        XCTAssertEqual(annotation.normalizedEnd, CGPoint(x: 0.9, y: 0.5))
    }

    func testHighlighterHitTestingUsesVisibleStrokeWidth() {
        let start = CGPoint(x: 20, y: 50)
        let end = CGPoint(x: 220, y: 50)

        XCTAssertTrue(
            HighlighterGeometry.contains(
                CGPoint(x: 120, y: 63),
                start: start,
                end: end,
                lineWidth: 32
            )
        )
        XCTAssertFalse(
            HighlighterGeometry.contains(
                CGPoint(x: 120, y: 95),
                start: start,
                end: end,
                lineWidth: 32
            )
        )
    }

    @MainActor
    func testScreenshotRendererExportsVisibleHighlighterAtOriginalResolution() throws {
        let width = 120
        let height = 80
        let bitmap = try XCTUnwrap(
            NSBitmapImageRep(
                bitmapDataPlanes: nil,
                pixelsWide: width,
                pixelsHigh: height,
                bitsPerSample: 8,
                samplesPerPixel: 4,
                hasAlpha: true,
                isPlanar: false,
                colorSpaceName: .deviceRGB,
                bytesPerRow: 0,
                bitsPerPixel: 0
            )
        )
        bitmap.size = NSSize(width: width, height: height)
        let image = NSImage(size: bitmap.size)
        image.addRepresentation(bitmap)

        let context = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: bitmap))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        NSColor.white.setFill()
        NSRect(x: 0, y: 0, width: width, height: height).fill()
        NSGraphicsContext.restoreGraphicsState()

        let data = try XCTUnwrap(
            ScreenshotEditorRenderer.pngData(
                sourceImage: image,
                annotations: [],
                highlighters: [
                    HighlighterAnnotation(
                        normalizedStart: CGPoint(x: 0.15, y: 0.5),
                        normalizedEnd: CGPoint(x: 0.85, y: 0.5),
                        color: .yellow,
                        lineWidthPixels: 16,
                        opacity: 0.75
                    )
                ]
            )
        )
        let result = try XCTUnwrap(NSBitmapImageRep(data: data))
        let highlightedPixel = try XCTUnwrap(result.colorAt(x: width / 2, y: height / 2))
        let pixelInsideSpecifiedWidth = try XCTUnwrap(
            result.colorAt(x: width / 2, y: height / 2 + 6)
        )
        let pixelOutsideSpecifiedWidth = try XCTUnwrap(
            result.colorAt(x: width / 2, y: height / 2 + 12)
        )
        let untouchedPixel = try XCTUnwrap(result.colorAt(x: width / 2, y: 4))

        XCTAssertEqual(result.pixelsWide, width)
        XCTAssertEqual(result.pixelsHigh, height)
        XCTAssertLessThan(highlightedPixel.blueComponent, 0.4)
        XCTAssertLessThan(pixelInsideSpecifiedWidth.blueComponent, 0.4)
        XCTAssertGreaterThan(pixelOutsideSpecifiedWidth.blueComponent, 0.95)
        XCTAssertGreaterThan(untouchedPixel.redComponent, 0.95)
        XCTAssertGreaterThan(untouchedPixel.greenComponent, 0.95)
        XCTAssertGreaterThan(untouchedPixel.blueComponent, 0.95)
    }

    func testSmoothArrowAddsControlPointOnNearestCurveSegment() throws {
        let geometry = try XCTUnwrap(
            SmoothArrowGeometry.make(
                points: [
                    CGPoint(x: 20, y: 80),
                    CGPoint(x: 280, y: 80)
                ],
                lineWidth: 8
            )
        )
        let insertion = try XCTUnwrap(
            SmoothArrowGeometry.insertion(
                near: CGPoint(x: 145, y: 84),
                geometry: geometry,
                tolerance: 10
            )
        )

        XCTAssertEqual(insertion.pointIndex, 1)
        XCTAssertEqual(insertion.point.y, 80, accuracy: 0.001)
        XCTAssertEqual(insertion.point.x, 145, accuracy: 4)
    }

    func testSmoothArrowDoesNotAddControlPointAwayFromLine() throws {
        let geometry = try XCTUnwrap(
            SmoothArrowGeometry.make(
                points: [
                    CGPoint(x: 20, y: 80),
                    CGPoint(x: 280, y: 80)
                ],
                lineWidth: 8
            )
        )

        XCTAssertNil(
            SmoothArrowGeometry.insertion(
                near: CGPoint(x: 145, y: 130),
                geometry: geometry,
                tolerance: 10
            )
        )
    }

    func testSmoothArrowNormalizedPointsStayInsideImage() {
        let annotation = SmoothArrowAnnotation(
            normalizedPoints: [
                CGPoint(x: -0.5, y: 0.25),
                CGPoint(x: 1.4, y: 2)
            ]
        )

        XCTAssertEqual(annotation.normalizedPoints[0], CGPoint(x: 0, y: 0.25))
        XCTAssertEqual(annotation.normalizedPoints[1], CGPoint(x: 1, y: 1))
    }

    func testSmoothArrowRemovesOnlyIntermediateControlPoint() {
        let start = CGPoint(x: 0.1, y: 0.2)
        let control = CGPoint(x: 0.5, y: 0.7)
        let tip = CGPoint(x: 0.9, y: 0.3)
        var annotation = SmoothArrowAnnotation(
            normalizedPoints: [start, control, tip]
        )

        XCTAssertTrue(annotation.removeControlPoint(at: 1))
        XCTAssertEqual(annotation.normalizedPoints, [start, tip])
    }

    func testSmoothArrowKeepsBaseAndTipWhenRemovingControlPoint() {
        let points = [
            CGPoint(x: 0.1, y: 0.2),
            CGPoint(x: 0.5, y: 0.7),
            CGPoint(x: 0.9, y: 0.3)
        ]
        var annotation = SmoothArrowAnnotation(normalizedPoints: points)

        XCTAssertFalse(annotation.removeControlPoint(at: 0))
        XCTAssertFalse(annotation.removeControlPoint(at: points.count - 1))
        XCTAssertEqual(annotation.normalizedPoints, points)
    }

    @MainActor
    func testMainPanelUsesStandardMacWindowControls() {
        let styleMask = ClipboardPanelController.windowStyleMask

        XCTAssertTrue(styleMask.contains(.titled))
        XCTAssertTrue(styleMask.contains(.closable))
        XCTAssertTrue(styleMask.contains(.miniaturizable))
        XCTAssertTrue(styleMask.contains(.resizable))
    }

    @MainActor
    func testQuickPreviewUsesStandardMacWindowControls() {
        let styleMask = QuickPreviewWindowController.windowStyleMask

        XCTAssertTrue(styleMask.contains(.titled))
        XCTAssertTrue(styleMask.contains(.closable))
        XCTAssertTrue(styleMask.contains(.miniaturizable))
        XCTAssertTrue(styleMask.contains(.resizable))
    }

    func testPreviewKeyboardShortcutAcceptsOnlyPlainSpaceOutsideTextEntry() {
        XCTAssertTrue(
            ClipboardPanelKeyboardRouting.shouldOpenPreview(
                keyCode: 49,
                modifierFlags: [],
                isTextEntryActive: false
            )
        )
        XCTAssertFalse(
            ClipboardPanelKeyboardRouting.shouldOpenPreview(
                keyCode: 49,
                modifierFlags: .control,
                isTextEntryActive: false
            )
        )
        XCTAssertFalse(
            ClipboardPanelKeyboardRouting.shouldOpenPreview(
                keyCode: 49,
                modifierFlags: [],
                isTextEntryActive: true
            )
        )
        XCTAssertFalse(
            ClipboardPanelKeyboardRouting.shouldOpenPreview(
                keyCode: 36,
                modifierFlags: [],
                isTextEntryActive: false
            )
        )
    }

    @MainActor
    func testWindowTransparencyDefaultsOffAndPersistsChanges() throws {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "ClipboardWindowPreferenceTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        let suiteName = "ClipboardWindowPreferenceTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defaults.set(false, forKey: "soundFeedbackEnabled")
        defer {
            defaults.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: directory)
        }

        let model = AppModel(
            repository: try ClipboardRepository(applicationSupportURL: directory),
            mediaStore: try MediaStore(applicationSupportURL: directory),
            sourceResolver: SourceApplicationResolver(),
            defaults: defaults
        )
        var appliedValue: Bool?
        model.onWindowTransparencyChanged = { appliedValue = $0 }

        XCTAssertFalse(model.windowTransparencyEnabled)
        model.windowTransparencyEnabled = true

        XCTAssertTrue(defaults.bool(forKey: "windowTransparencyEnabled"))
        XCTAssertEqual(appliedValue, true)
        model.stop()
    }

    func testPasteActivationWaitsForTheActualTarget() {
        let policy = PasteActivationPolicy(maximumAttempts: 3)
        let targetPID: pid_t = 42

        XCTAssertEqual(
            policy.decision(
                frontmostProcessIdentifier: 7,
                targetProcessIdentifier: targetPID,
                targetIsTerminated: false,
                attempt: 0
            ),
            .wait
        )
        XCTAssertEqual(
            policy.decision(
                frontmostProcessIdentifier: targetPID,
                targetProcessIdentifier: targetPID,
                targetIsTerminated: false,
                attempt: 1
            ),
            .ready
        )
        XCTAssertEqual(
            policy.decision(
                frontmostProcessIdentifier: 7,
                targetProcessIdentifier: targetPID,
                targetIsTerminated: false,
                attempt: 3
            ),
            .failed
        )
        XCTAssertEqual(
            policy.decision(
                frontmostProcessIdentifier: targetPID,
                targetProcessIdentifier: targetPID,
                targetIsTerminated: true,
                attempt: 0
            ),
            .failed
        )
    }

    @MainActor
    func testRecognizedTextCopiesAsPlainTextAndNotifiesClipboardMonitor() throws {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "ClipboardOCRPasteTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: directory) }

        let pasteboard = NSPasteboard.withUniqueName()
        let coordinator = PasteCoordinator(
            sourceResolver: SourceApplicationResolver(),
            mediaStore: try MediaStore(applicationSupportURL: directory),
            pasteboard: pasteboard,
            onPasteboardWrite: { pasteboard.setData(Data([1]), forType: ClipboardDecoder.transientType) }
        )
        var outcome: PasteOutcome?

        coordinator.performText("Строка из OCR\nВторая строка", shouldPaste: false) {
            outcome = $0
        }

        XCTAssertEqual(outcome, .copied)
        XCTAssertEqual(pasteboard.string(forType: .string), "Строка из OCR\nВторая строка")
        XCTAssertNotNil(pasteboard.data(forType: ClipboardDecoder.transientType))
        XCTAssertNil(pasteboard.data(forType: .rtf))
        XCTAssertNil(pasteboard.data(forType: .html))
    }

    @MainActor
    func testDecoderIgnoresConcealedAndTransientClipboardContent() {
        for metadataType in [ClipboardDecoder.concealedType, ClipboardDecoder.transientType] {
            let pasteboard = NSPasteboard.withUniqueName()
            pasteboard.clearContents()
            pasteboard.setString("Служебный текст", forType: .string)
            pasteboard.setData(Data([1]), forType: metadataType)

            XCTAssertTrue(ClipboardDecoder().shouldIgnore(pasteboard))
            XCTAssertNil(ClipboardDecoder().decode(pasteboard))
        }
    }

    @MainActor
    func testMonitorIgnoresConcealedTextAndRestoredClipboard() {
        let pasteboard = NSPasteboard.withUniqueName()
        pasteboard.clearContents()
        pasteboard.setString("Исходный буфер", forType: .string)

        var capturedPayloads: [ClipboardPayload] = []
        let monitor = ClipboardMonitor(
            pasteboard: pasteboard,
            sourceResolver: SourceApplicationResolver()
        ) { payload, _ in
            capturedPayloads.append(payload)
        }

        pasteboard.clearContents()
        pasteboard.setString("Текст диктовки", forType: .string)
        pasteboard.setData(Data([1]), forType: ClipboardDecoder.concealedType)
        monitor.poll()

        pasteboard.clearContents()
        pasteboard.setString("Исходный буфер", forType: .string)
        monitor.poll()

        XCTAssertTrue(capturedPayloads.isEmpty)

        pasteboard.clearContents()
        pasteboard.setString("Явно скопированный текст", forType: .string)
        monitor.poll()

        XCTAssertEqual(capturedPayloads.count, 1)
        XCTAssertEqual(capturedPayloads.first?.plainText, "Явно скопированный текст")
    }

    @MainActor
    func testTextRepresentationsMergeAndKeepRichFormatting() throws {
        let context = try makeRepository()
        defer { try? FileManager.default.removeItem(at: context.directory) }

        let text = "Один видимый текст"
        let html = Data("<strong>Один видимый текст</strong>".utf8)
        let plainPayload = ClipboardPayload.text(plain: text, rtf: nil, html: nil)
        let richPayload = ClipboardPayload.text(plain: text, rtf: nil, html: html)

        var plainItem = makeItem(text: text, sourceName: "ChatGPT", copiedAt: Date(timeIntervalSince1970: 100))
        plainItem.contentHash = ClipboardHasher.hash(plainPayload)
        _ = try context.repository.upsert(plainItem)

        var richItem = makeItem(text: text, sourceName: "ChatGPT", copiedAt: Date(timeIntervalSince1970: 101))
        richItem.contentHash = ClipboardHasher.hash(richPayload)
        richItem.htmlData = html
        _ = try context.repository.upsert(richItem)

        var repeatedPlainItem = makeItem(text: text, sourceName: "ChatGPT", copiedAt: Date(timeIntervalSince1970: 102))
        repeatedPlainItem.contentHash = ClipboardHasher.hash(plainPayload)
        _ = try context.repository.upsert(repeatedPlainItem)

        let items = try context.repository.loadAll()
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0].htmlData, html)
        XCTAssertEqual(items[0].copiedAt, Date(timeIntervalSince1970: 102))
    }

    @MainActor
    func testDuplicateMovesToTopAndKeepsFavoriteMetadata() throws {
        let context = try makeRepository()
        defer { try? FileManager.default.removeItem(at: context.directory) }

        let initial = makeItem(sourceName: "Safari", copiedAt: Date(timeIntervalSince1970: 100))
        let saved = try context.repository.upsert(initial)
        try context.repository.updateMetadata(
            id: saved.id,
            isFavorite: true,
            title: "Мой промпт",
            editedText: "Отредактированный текст"
        )

        var duplicate = makeItem(sourceName: "Terminal", copiedAt: Date(timeIntervalSince1970: 200))
        duplicate.contentHash = initial.contentHash
        let updated = try context.repository.upsert(duplicate)

        XCTAssertEqual(try context.repository.loadAll().count, 1)
        XCTAssertEqual(updated.id, saved.id)
        XCTAssertEqual(updated.sourceName, "Terminal")
        XCTAssertEqual(updated.copiedAt, Date(timeIntervalSince1970: 200))
        XCTAssertTrue(updated.isFavorite)
        XCTAssertEqual(updated.favoriteTitle, "Мой промпт")
        XCTAssertEqual(updated.editedText, "Отредактированный текст")
    }

    @MainActor
    func testOrdinaryItemCanKeepTitleAndEditedTextWithoutBecomingFavorite() throws {
        let context = try makeRepository()
        defer { try? FileManager.default.removeItem(at: context.directory) }

        let saved = try context.repository.upsert(
            makeItem(text: "Исходный текст", sourceName: "Telegram")
        )
        try context.repository.updateMetadata(
            id: saved.id,
            isFavorite: false,
            title: "Рабочая заметка",
            editedText: "Исправленный текст"
        )

        let updated = try XCTUnwrap(context.repository.loadAll().first)
        XCTAssertFalse(updated.isFavorite)
        XCTAssertEqual(updated.favoriteTitle, "Рабочая заметка")
        XCTAssertEqual(updated.editedText, "Исправленный текст")
        XCTAssertEqual(updated.effectiveText, "Исправленный текст")
    }

    @MainActor
    func testClearCanKeepFavorites() throws {
        let context = try makeRepository()
        defer { try? FileManager.default.removeItem(at: context.directory) }

        let favorite = try context.repository.upsert(makeItem(text: "favorite", sourceName: "Notes"))
        try context.repository.updateMetadata(id: favorite.id, isFavorite: true, title: "Промпт", editedText: nil)
        _ = try context.repository.upsert(makeItem(text: "ordinary", sourceName: "Safari"))

        let removed = try context.repository.clear(keepingFavorites: true)
        let remaining = try context.repository.loadAll()

        XCTAssertEqual(removed.count, 1)
        XCTAssertEqual(remaining.count, 1)
        XCTAssertTrue(remaining[0].isFavorite)
    }

    @MainActor
    func testClearCanRemoveEverythingIncludingFavorites() throws {
        let context = try makeRepository()
        defer { try? FileManager.default.removeItem(at: context.directory) }

        let favorite = try context.repository.upsert(makeItem(text: "favorite", sourceName: "Notes"))
        try context.repository.updateMetadata(id: favorite.id, isFavorite: true, title: "Промпт", editedText: nil)
        _ = try context.repository.upsert(makeItem(text: "ordinary", sourceName: "Safari"))

        let removed = try context.repository.clear(keepingFavorites: false)

        XCTAssertEqual(removed.count, 2)
        XCTAssertTrue(try context.repository.loadAll().isEmpty)
    }

    @MainActor
    func testRecentSearchUsesLimitAndFindsLocalOCRText() throws {
        let context = try makeRepository()
        defer { try? FileManager.default.removeItem(at: context.directory) }

        _ = try context.repository.upsert(
            makeItem(text: "Первый элемент", sourceName: "Заметки", copiedAt: Date(timeIntervalSince1970: 100))
        )
        _ = try context.repository.upsert(
            makeItem(text: "Второй элемент", sourceName: "Safari", copiedAt: Date(timeIntervalSince1970: 200))
        )
        let image = try context.repository.upsert(
            makeImageItem(contentHash: "image-ocr", copiedAt: Date(timeIntervalSince1970: 300))
        )
        try context.repository.updateOCR(
            id: image.id,
            text: "Счёт за электричество, август",
            status: .processing,
            updatedAt: Date(timeIntervalSince1970: 300.5)
        )
        XCTAssertTrue(try context.repository.search("электр", limit: 7).isEmpty)

        try context.repository.updateOCR(
            id: image.id,
            text: "Счёт за электричество, август",
            status: .ready,
            updatedAt: Date(timeIntervalSince1970: 301)
        )

        let recent = try context.repository.loadRecent(limit: 2)
        XCTAssertEqual(recent.map(\.copiedAt), [
            Date(timeIntervalSince1970: 300),
            Date(timeIntervalSince1970: 200)
        ])

        let results = try context.repository.search("сч электр", limit: 7)
        XCTAssertEqual(results.map(\.id), [image.id])
        XCTAssertEqual(results.first?.ocrStatus, .ready)
        XCTAssertEqual(results.first?.ocrText, "Счёт за электричество, август")
        XCTAssertEqual(try context.repository.search("!!!", limit: 1).count, 1)
    }

    @MainActor
    func testLegacyDatabaseMigratesBeforeOCRIsSaved() throws {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "ClipboardLegacyTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try createLegacyDatabase(at: directory.appending(path: "Clipboard.sqlite3"))

        let repository = try ClipboardRepository(applicationSupportURL: directory)
        let image = try repository.upsert(makeImageItem(contentHash: "legacy-image"))
        try repository.updateOCR(id: image.id, text: "Архивный документ", status: .ready)

        let migrated = try XCTUnwrap(repository.loadAll().first)
        XCTAssertEqual(migrated.ocrStatus, .ready)
        XCTAssertEqual(migrated.ocrText, "Архивный документ")
        XCTAssertEqual(try repository.search("архив", limit: 10).first?.id, image.id)
    }

    func testImageOffersRecognizedTextActionOnlyWhenReadyAndNonempty() {
        var image = makeImageItem(contentHash: "recognized-action")
        XCTAssertFalse(image.hasRecognizedText)

        image.ocrStatus = .ready
        image.ocrText = "  \n  "
        XCTAssertFalse(image.hasRecognizedText)

        image.ocrText = "Текст на изображении"
        XCTAssertTrue(image.hasRecognizedText)

        image.kind = .text
        XCTAssertFalse(image.hasRecognizedText)
    }

    func testPasteQueueLifecycleRejectsDuplicatesAndCompletesInOrder() {
        let first = UUID()
        let second = UUID()
        var queue = PasteQueueState(itemIDs: [first, second, first])

        XCTAssertEqual(queue.entries.count, 2)
        XCTAssertEqual(queue.mode, .prepared)
        XCTAssertEqual(queue.currentClipboardItemID, first)
        XCTAssertFalse(queue.append(clipboardItemID: first))
        XCTAssertTrue(queue.start())
        XCTAssertEqual(queue.markCurrentPasted(), first)
        XCTAssertEqual(queue.currentClipboardItemID, second)
        XCTAssertEqual(queue.markCurrentPasted(), second)
        XCTAssertEqual(queue.mode, .completed)
        XCTAssertEqual(queue.remainingCount, 0)
        XCTAssertEqual(queue.pastedCount, 2)
    }

    func testActivePasteQueueRestoresPausedAndKeepsCurrentEntry() throws {
        let first = UUID()
        let second = UUID()
        XCTAssertEqual(PasteQueueState(itemIDs: [first]).restoredAfterLaunch().mode, .paused)

        var queue = PasteQueueState(itemIDs: [first, second])
        XCTAssertTrue(queue.start())
        XCTAssertEqual(queue.markCurrentPasted(), first)

        let encoded = try JSONEncoder().encode(queue)
        let decoded = try JSONDecoder().decode(PasteQueueState.self, from: encoded)
        let restored = decoded.restoredAfterLaunch()

        XCTAssertEqual(restored.mode, .paused)
        XCTAssertEqual(restored.currentClipboardItemID, second)
        XCTAssertEqual(restored.remainingCount, 1)
    }

    func testLocalOCRRejectsInvalidImageData() async {
        do {
            _ = try await LocalOCRService().recognizeText(in: Data("not-an-image".utf8))
            XCTFail("Повреждённые данные не должны распознаваться как изображение")
        } catch {
            XCTAssertTrue(error is LocalOCRError)
        }
    }

    @MainActor
    func testLocalOCRRecognizesTextWithoutNetwork() async throws {
        let size = NSSize(width: 1_000, height: 260)
        let image = NSImage(size: size)
        image.lockFocus()
        NSColor.white.setFill()
        NSRect(origin: .zero, size: size).fill()
        ("INVOICE 4821" as NSString).draw(
            at: NSPoint(x: 60, y: 80),
            withAttributes: [
                .font: NSFont.systemFont(ofSize: 76, weight: .bold),
                .foregroundColor: NSColor.black
            ]
        )
        image.unlockFocus()

        let tiffData = try XCTUnwrap(image.tiffRepresentation)
        let bitmap = try XCTUnwrap(NSBitmapImageRep(data: tiffData))
        let pngData = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        let recognized = try await LocalOCRService().recognizeText(in: pngData)

        XCTAssertTrue(recognized.uppercased().contains("INVOICE 4821"))
    }

    @MainActor
    func testOCRProcessingCoordinatorRetriesAndCompletes() async {
        let probe = RetryingOCRProbe(successText: "Распознано с третьей попытки")
        var events: [OCRProcessingEvent] = []
        let coordinator = OCRProcessingCoordinator(
            recognizer: OCRTextRecognizer { imageURL in
                try await probe.recognize(imageURL)
            },
            maximumAttempts: 3,
            retryDelay: .zero,
            onEvent: { events.append($0) }
        )
        let itemID = UUID()

        coordinator.setEnabled(true)
        coordinator.enqueue(itemID: itemID, imageURL: URL(fileURLWithPath: "/tmp/ocr-retry-test.png"))
        let completed = await waitUntil {
            events.contains(.ready(itemID: itemID, text: "Распознано с третьей попытки"))
        }
        let attempts = await probe.attemptCount()
        coordinator.stop()

        XCTAssertTrue(completed)
        XCTAssertEqual(attempts, 3)
        XCTAssertEqual(events.first, .processing(itemID: itemID))
        XCTAssertFalse(events.contains(where: {
            if case .failed = $0 { return true }
            return false
        }))
    }

    @MainActor
    func testAppModelProcessesNewImagesAndHonorsOCRToggle() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "ClipboardOCRFlowTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        let suiteName = "ClipboardOCRFlowTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defaults.set(false, forKey: "soundFeedbackEnabled")
        defer {
            defaults.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: directory)
        }

        let repository = try ClipboardRepository(applicationSupportURL: directory)
        let mediaStore = try MediaStore(applicationSupportURL: directory)
        let probe = SuccessfulOCRProbe(text: "Счёт за электричество — август")
        let model = AppModel(
            repository: repository,
            mediaStore: mediaStore,
            sourceResolver: SourceApplicationResolver(),
            defaults: defaults,
            ocrRecognizer: OCRTextRecognizer { imageURL in
                await probe.recognize(imageURL)
            }
        )

        XCTAssertTrue(model.ocrEnabled)
        model.capture(
            .image(Data([1, 2, 3, 4])),
            source: SourceApplication(name: "Снимки экрана", bundleIdentifier: "com.apple.screencapture")
        )
        let firstImageReady = await waitUntil {
            model.allItems.first?.ocrStatus == .ready
        }
        XCTAssertTrue(firstImageReady)
        XCTAssertEqual(model.allItems.first?.ocrText, "Счёт за электричество — август")

        model.searchText = "электричество"
        XCTAssertEqual(model.visibleItems.count, 1)
        XCTAssertEqual(model.visibleItems.first?.kind, .image)

        model.ocrEnabled = false
        model.searchText = ""
        model.capture(
            .image(Data([5, 6, 7, 8])),
            source: SourceApplication(name: "Снимки экрана", bundleIdentifier: "com.apple.screencapture")
        )
        try? await Task.sleep(for: .milliseconds(30))
        let recognitionCallCount = await probe.callCount()

        XCTAssertEqual(model.allItems.count, 2)
        XCTAssertEqual(model.allItems.first?.ocrStatus, .disabled)
        XCTAssertEqual(model.allItems.last?.ocrStatus, .ready)
        XCTAssertEqual(recognitionCallCount, 1)

        model.searchText = "электричество"
        XCTAssertEqual(model.visibleItems.count, 1)
        XCTAssertEqual(model.visibleItems.first?.ocrStatus, .ready)

        model.searchText = ""
        let disabledImage = try XCTUnwrap(model.allItems.first(where: { $0.ocrStatus == .disabled }))
        model.previewedItem = disabledImage
        model.recognizeOCRAgain(disabledImage)
        let repeatedImageReady = await waitUntil {
            model.allItems.first(where: { $0.id == disabledImage.id })?.ocrStatus == .ready
        }
        let repeatedRecognitionCallCount = await probe.callCount()

        XCTAssertTrue(repeatedImageReady)
        XCTAssertTrue(model.ocrEnabled)
        XCTAssertEqual(repeatedRecognitionCallCount, 2)
        XCTAssertEqual(model.previewedItem?.id, disabledImage.id)
        XCTAssertEqual(model.previewedItem?.ocrStatus, .ready)
        XCTAssertEqual(model.previewedItem?.ocrText, "Счёт за электричество — август")
        model.stop()
    }

    @MainActor
    func testAppModelResumesInterruptedOCRAfterStart() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "ClipboardOCRResumeTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        let suiteName = "ClipboardOCRResumeTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defaults.set(false, forKey: "soundFeedbackEnabled")
        defer {
            defaults.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: directory)
        }

        let repository = try ClipboardRepository(applicationSupportURL: directory)
        let mediaStore = try MediaStore(applicationSupportURL: directory)
        let mediaPath = try mediaStore.storeImage(Data([9, 8, 7, 6]), contentHash: "interrupted-ocr")
        let interruptedItem = try repository.upsert(
            ClipboardItem(
                id: UUID(),
                kind: .image,
                contentHash: "interrupted-ocr",
                plainText: "",
                rtfData: nil,
                htmlData: nil,
                mediaPath: mediaPath,
                fileURLs: [],
                internalByteCount: 4,
                createdAt: .now,
                copiedAt: .now,
                sourceName: "Снимки экрана",
                sourceBundleIdentifier: "com.apple.screencapture",
                isFavorite: false,
                favoriteTitle: nil,
                editedText: nil,
                ocrStatus: .processing
            )
        )
        let probe = SuccessfulOCRProbe(text: "Продолжено после запуска")
        let model = AppModel(
            repository: repository,
            mediaStore: mediaStore,
            sourceResolver: SourceApplicationResolver(),
            defaults: defaults,
            ocrRecognizer: OCRTextRecognizer { imageURL in
                await probe.recognize(imageURL)
            }
        )

        model.start()
        let resumed = await waitUntil {
            model.allItems.first(where: { $0.id == interruptedItem.id })?.ocrStatus == .ready
        }
        let callCount = await probe.callCount()
        model.stop()

        XCTAssertTrue(resumed)
        XCTAssertEqual(callCount, 1)
        XCTAssertEqual(
            model.allItems.first(where: { $0.id == interruptedItem.id })?.ocrText,
            "Продолжено после запуска"
        )
    }

    @MainActor
    private func waitUntil(
        attempts: Int = 200,
        condition: @MainActor () -> Bool
    ) async -> Bool {
        for _ in 0..<attempts {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return condition()
    }

    @MainActor
    private func makeRepository() throws -> (repository: ClipboardRepository, directory: URL) {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "ClipboardTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        return (try ClipboardRepository(applicationSupportURL: directory), directory)
    }

    private func makeItem(
        text: String = "Одинаковый текст",
        sourceName: String,
        copiedAt: Date = .now
    ) -> ClipboardItem {
        let payload = ClipboardPayload.text(plain: text, rtf: nil, html: nil)
        return ClipboardItem(
            id: UUID(),
            kind: .text,
            contentHash: ClipboardHasher.hash(payload),
            plainText: text,
            rtfData: nil,
            htmlData: nil,
            mediaPath: nil,
            fileURLs: [],
            internalByteCount: 0,
            createdAt: copiedAt,
            copiedAt: copiedAt,
            sourceName: sourceName,
            sourceBundleIdentifier: nil,
            isFavorite: false,
            favoriteTitle: nil,
            editedText: nil
        )
    }

    private func makeImageItem(
        contentHash: String,
        copiedAt: Date = .now
    ) -> ClipboardItem {
        ClipboardItem(
            id: UUID(),
            kind: .image,
            contentHash: contentHash,
            plainText: "",
            rtfData: nil,
            htmlData: nil,
            mediaPath: "Media/\(contentHash).png",
            fileURLs: [],
            internalByteCount: 128,
            createdAt: copiedAt,
            copiedAt: copiedAt,
            sourceName: "Снимки экрана",
            sourceBundleIdentifier: "com.apple.screencapture",
            isFavorite: false,
            favoriteTitle: nil,
            editedText: nil,
            ocrStatus: .pending
        )
    }

    private func createLegacyDatabase(at databaseURL: URL) throws {
        var database: OpaquePointer?
        guard sqlite3_open(databaseURL.path, &database) == SQLITE_OK else {
            sqlite3_close(database)
            throw NSError(domain: "ClipboardTests", code: 1)
        }
        defer { sqlite3_close(database) }

        let legacySchema = """
            CREATE TABLE clipboard_items (
                id TEXT PRIMARY KEY NOT NULL,
                content_hash TEXT UNIQUE NOT NULL,
                kind TEXT NOT NULL,
                plain_text TEXT NOT NULL DEFAULT '',
                rtf_data BLOB,
                html_data BLOB,
                media_path TEXT,
                file_urls TEXT NOT NULL DEFAULT '[]',
                internal_byte_count INTEGER NOT NULL DEFAULT 0,
                created_at REAL NOT NULL,
                copied_at REAL NOT NULL,
                source_name TEXT NOT NULL,
                source_bundle_id TEXT,
                is_favorite INTEGER NOT NULL DEFAULT 0,
                favorite_title TEXT,
                edited_text TEXT
            );
            """
        var errorMessage: UnsafeMutablePointer<CChar>?
        guard sqlite3_exec(database, legacySchema, nil, nil, &errorMessage) == SQLITE_OK else {
            let message = errorMessage.map { String(cString: $0) } ?? "Неизвестная ошибка SQLite"
            sqlite3_free(errorMessage)
            throw NSError(domain: "ClipboardTests", code: 2, userInfo: [NSLocalizedDescriptionKey: message])
        }
    }
}

private actor RetryingOCRProbe {
    private let successText: String
    private var attempts = 0

    init(successText: String) {
        self.successText = successText
    }

    func recognize(_ imageURL: URL) throws -> String {
        attempts += 1
        if attempts < 3 {
            throw LocalOCRError.recognitionFailed("Проверочная ошибка")
        }
        return successText
    }

    func attemptCount() -> Int {
        attempts
    }
}

private actor SuccessfulOCRProbe {
    private let text: String
    private var calls = 0

    init(text: String) {
        self.text = text
    }

    func recognize(_ imageURL: URL) -> String {
        calls += 1
        return text
    }

    func callCount() -> Int {
        calls
    }
}
