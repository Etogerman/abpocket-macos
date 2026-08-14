import CoreGraphics
import Foundation

struct ScreenshotAnnotationColor: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let red: Double
    let green: Double
    let blue: Double
    let alpha: Double

    static let red = ScreenshotAnnotationColor(
        id: "red",
        title: "Красный",
        red: 0.94,
        green: 0.20,
        blue: 0.16,
        alpha: 1
    )
    static let blue = ScreenshotAnnotationColor(
        id: "blue",
        title: "Синий",
        red: 0.12,
        green: 0.48,
        blue: 0.96,
        alpha: 1
    )
    static let yellow = ScreenshotAnnotationColor(
        id: "yellow",
        title: "Жёлтый",
        red: 1,
        green: 0.76,
        blue: 0.12,
        alpha: 1
    )
    static let green = ScreenshotAnnotationColor(
        id: "green",
        title: "Зелёный",
        red: 0.28,
        green: 0.76,
        blue: 0.30,
        alpha: 1
    )
    static let black = ScreenshotAnnotationColor(
        id: "black",
        title: "Чёрный",
        red: 0.08,
        green: 0.08,
        blue: 0.09,
        alpha: 1
    )
    static let white = ScreenshotAnnotationColor(
        id: "white",
        title: "Белый",
        red: 1,
        green: 1,
        blue: 1,
        alpha: 1
    )
    static let purple = ScreenshotAnnotationColor(
        id: "purple",
        title: "Фиолетовый",
        red: 0.60,
        green: 0.30,
        blue: 0.88,
        alpha: 1
    )

    static let palette: [ScreenshotAnnotationColor] = [
        .black,
        .white,
        .blue,
        .yellow,
        .red,
        .green,
        .purple
    ]
}

enum ScreenshotArrowStyle: String, CaseIterable, Identifiable, Sendable {
    case smooth
    case accent

    var id: String { rawValue }

    var title: String {
        switch self {
        case .smooth: "Плавная"
        case .accent: "Акцентная"
        }
    }

    var systemImage: String {
        switch self {
        case .smooth: "arrow.up.right"
        case .accent: "arrow.up.right.circle.fill"
        }
    }

    fileprivate func bodyLineWidth(for baseLineWidth: CGFloat) -> CGFloat {
        switch self {
        case .smooth:
            baseLineWidth
        case .accent:
            max(baseLineWidth * 2.15, baseLineWidth + 4)
        }
    }
}

struct SmoothArrowAnnotation: Identifiable, Equatable, Sendable {
    let id: UUID
    var normalizedPoints: [CGPoint]
    var color: ScreenshotAnnotationColor
    var relativeLineWidth: CGFloat
    var style: ScreenshotArrowStyle

    init(
        id: UUID = UUID(),
        normalizedPoints: [CGPoint],
        color: ScreenshotAnnotationColor = .red,
        relativeLineWidth: CGFloat = 0.009,
        style: ScreenshotArrowStyle = .smooth
    ) {
        self.id = id
        self.normalizedPoints = normalizedPoints.map(Self.clamped)
        self.color = color
        self.relativeLineWidth = relativeLineWidth
        self.style = style
    }

    func points(in size: CGSize) -> [CGPoint] {
        normalizedPoints.map { point in
            CGPoint(x: point.x * size.width, y: point.y * size.height)
        }
    }

    @discardableResult
    mutating func removeControlPoint(at index: Int) -> Bool {
        guard normalizedPoints.count > 2,
              index > normalizedPoints.startIndex,
              index < normalizedPoints.index(before: normalizedPoints.endIndex) else {
            return false
        }
        normalizedPoints.remove(at: index)
        return true
    }

    static func normalized(_ point: CGPoint, in size: CGSize) -> CGPoint {
        guard size.width > 0, size.height > 0 else { return .zero }
        return clamped(CGPoint(x: point.x / size.width, y: point.y / size.height))
    }

    private static func clamped(_ point: CGPoint) -> CGPoint {
        CGPoint(
            x: min(max(point.x, 0), 1),
            y: min(max(point.y, 0), 1)
        )
    }
}

struct HighlighterAnnotation: Identifiable, Equatable, Sendable {
    static let defaultOpacity = 0.35
    static let defaultLineWidthPixels: CGFloat = 32

    let id: UUID
    var normalizedStart: CGPoint
    var normalizedEnd: CGPoint
    var color: ScreenshotAnnotationColor
    var lineWidthPixels: CGFloat
    var opacity: Double

    init(
        id: UUID = UUID(),
        normalizedStart: CGPoint,
        normalizedEnd: CGPoint,
        color: ScreenshotAnnotationColor = .yellow,
        lineWidthPixels: CGFloat = HighlighterAnnotation.defaultLineWidthPixels,
        opacity: Double = HighlighterAnnotation.defaultOpacity
    ) {
        self.id = id
        self.normalizedStart = Self.clamped(normalizedStart)
        self.normalizedEnd = Self.clamped(normalizedEnd)
        self.color = color
        self.lineWidthPixels = max(lineWidthPixels, 1)
        self.opacity = min(max(opacity, 0), 1)
    }

    func endpoints(in size: CGSize) -> (start: CGPoint, end: CGPoint) {
        (
            CGPoint(x: normalizedStart.x * size.width, y: normalizedStart.y * size.height),
            CGPoint(x: normalizedEnd.x * size.width, y: normalizedEnd.y * size.height)
        )
    }

    mutating func setEndpoint(at index: Int, to point: CGPoint, in size: CGSize) {
        guard index == 0 || index == 1 else { return }
        let normalizedPoint = Self.normalized(point, in: size)
        if index == 0 {
            normalizedStart = normalizedPoint
        } else {
            normalizedEnd = normalizedPoint
        }
    }

    static func normalized(_ point: CGPoint, in size: CGSize) -> CGPoint {
        guard size.width > 0, size.height > 0 else { return .zero }
        return clamped(CGPoint(x: point.x / size.width, y: point.y / size.height))
    }

    private static func clamped(_ point: CGPoint) -> CGPoint {
        CGPoint(
            x: min(max(point.x, 0), 1),
            y: min(max(point.y, 0), 1)
        )
    }
}

enum ScreenshotEditorHighlighterPreferences {
    static let widthPixelsKey = "screenshotEditorHighlighterWidthPixels"
    static let opacityPercentKey = "screenshotEditorHighlighterOpacityPercent"
    static let widthPixelsRange: ClosedRange<Double> = 1...500
    static let opacityPercentRange: ClosedRange<Double> = 5...100

    static func widthPixels(in defaults: UserDefaults) -> Double {
        guard defaults.object(forKey: widthPixelsKey) != nil else {
            return Double(HighlighterAnnotation.defaultLineWidthPixels)
        }
        return normalizedWidthPixels(defaults.double(forKey: widthPixelsKey))
    }

    @discardableResult
    static func saveWidthPixels(_ value: Double, in defaults: UserDefaults) -> Double {
        let normalized = normalizedWidthPixels(value)
        defaults.set(normalized, forKey: widthPixelsKey)
        return normalized
    }

    static func opacityPercent(in defaults: UserDefaults) -> Double {
        guard defaults.object(forKey: opacityPercentKey) != nil else {
            return HighlighterAnnotation.defaultOpacity * 100
        }
        return normalizedOpacityPercent(defaults.double(forKey: opacityPercentKey))
    }

    @discardableResult
    static func saveOpacityPercent(_ value: Double, in defaults: UserDefaults) -> Double {
        let normalized = normalizedOpacityPercent(value)
        defaults.set(normalized, forKey: opacityPercentKey)
        return normalized
    }

    private static func normalizedWidthPixels(_ value: Double) -> Double {
        normalized(
            value,
            defaultValue: Double(HighlighterAnnotation.defaultLineWidthPixels),
            range: widthPixelsRange
        )
    }

    private static func normalizedOpacityPercent(_ value: Double) -> Double {
        normalized(
            value,
            defaultValue: HighlighterAnnotation.defaultOpacity * 100,
            range: opacityPercentRange
        )
    }

    private static func normalized(
        _ value: Double,
        defaultValue: Double,
        range: ClosedRange<Double>
    ) -> Double {
        guard value.isFinite else { return defaultValue }
        return min(max(value.rounded(), range.lowerBound), range.upperBound)
    }
}

enum HighlighterGeometry {
    static func contains(
        _ point: CGPoint,
        start: CGPoint,
        end: CGPoint,
        lineWidth: CGFloat,
        extraTolerance: CGFloat = 6
    ) -> Bool {
        let segmentX = end.x - start.x
        let segmentY = end.y - start.y
        let squaredLength = segmentX * segmentX + segmentY * segmentY
        guard squaredLength > 0.25 else { return false }

        let projected = (
            (point.x - start.x) * segmentX + (point.y - start.y) * segmentY
        ) / squaredLength
        let t = min(max(projected, 0), 1)
        let closest = CGPoint(
            x: start.x + segmentX * t,
            y: start.y + segmentY * t
        )
        let distance = hypot(point.x - closest.x, point.y - closest.y)
        return distance <= max(lineWidth / 2 + extraTolerance, 12)
    }
}

struct SmoothArrowCurveSegment: Equatable, Sendable {
    let start: CGPoint
    let firstControl: CGPoint
    let secondControl: CGPoint
    let end: CGPoint
}

struct SmoothArrowRenderGeometry {
    let bodyPath: CGPath
    let headPath: CGPath
    let bodyLineWidth: CGFloat
    let bodyAnchorPoints: [CGPoint]
    let bodyCurveSegments: [SmoothArrowCurveSegment]
    let tip: CGPoint
    let headBaseCenter: CGPoint
    let headWingPoints: (CGPoint, CGPoint)
}

struct SmoothArrowInsertion: Equatable, Sendable {
    let pointIndex: Int
    let point: CGPoint
}

enum SmoothArrowGeometry {
    static func make(
        points: [CGPoint],
        lineWidth: CGFloat,
        style: ScreenshotArrowStyle = .smooth
    ) -> SmoothArrowRenderGeometry? {
        guard points.count >= 2,
              let tip = points.last else { return nil }

        let previousPoint = points[points.count - 2]
        let terminalVector = tip - previousPoint
        let terminalDistance = terminalVector.length
        guard terminalDistance > 0.5 else { return nil }

        let bodyLineWidth = style.bodyLineWidth(for: lineWidth)
        let preferredHeadLength: CGFloat
        let maximumHeadShare: CGFloat
        switch style {
        case .smooth:
            preferredHeadLength = max(bodyLineWidth * 4.6, 16)
            maximumHeadShare = 0.72
        case .accent:
            preferredHeadLength = max(bodyLineWidth * 3.6, 26)
            maximumHeadShare = 0.80
        }
        let headLength = min(preferredHeadLength, terminalDistance * maximumHeadShare)
        let fullCurveSegments = curveSegments(through: points)
        let fallbackDirection = terminalVector / terminalDistance
        let direction = terminalTrajectoryDirection(
            segments: fullCurveSegments,
            lookbackDistance: max(headLength * 2.2, 30),
            fallback: fallbackDirection
        )
        let normal = CGPoint(x: -direction.y, y: direction.x)
        let halfHeadWidth: CGFloat
        switch style {
        case .smooth:
            halfHeadWidth = min(
                max(bodyLineWidth * 1.9, headLength * 0.46),
                headLength * 0.68
            )
        case .accent:
            halfHeadWidth = min(
                max(bodyLineWidth * 1.45, headLength * 0.54),
                headLength * 0.78
            )
        }
        let baseCenter = tip - (direction * headLength)
        let firstWing = baseCenter + (normal * halfHeadWidth)
        let secondWing = baseCenter - (normal * halfHeadWidth)

        var bodyAnchorPoints = Array(points.dropLast())
        bodyAnchorPoints.append(baseCenter)
        var bodyCurveSegments = curveSegments(through: bodyAnchorPoints)
        if let lastIndex = bodyCurveSegments.indices.last {
            let last = bodyCurveSegments[lastIndex]
            let terminalHandleLength = max((last.end - last.start).length / 3, bodyLineWidth * 1.5)
            bodyCurveSegments[lastIndex] = SmoothArrowCurveSegment(
                start: last.start,
                firstControl: last.firstControl,
                secondControl: last.end - (direction * terminalHandleLength),
                end: last.end
            )
        }

        let bodyPath = CGMutablePath()
        bodyPath.move(to: bodyAnchorPoints[0])
        for segment in bodyCurveSegments {
            bodyPath.addCurve(
                to: segment.end,
                control1: segment.firstControl,
                control2: segment.secondControl
            )
        }

        let headPath = CGMutablePath()
        headPath.move(to: tip)
        headPath.addLine(to: firstWing)
        headPath.addLine(to: secondWing)
        headPath.closeSubpath()

        return SmoothArrowRenderGeometry(
            bodyPath: bodyPath,
            headPath: headPath,
            bodyLineWidth: bodyLineWidth,
            bodyAnchorPoints: bodyAnchorPoints,
            bodyCurveSegments: bodyCurveSegments,
            tip: tip,
            headBaseCenter: baseCenter,
            headWingPoints: (firstWing, secondWing)
        )
    }

    static func curveSegments(through points: [CGPoint]) -> [SmoothArrowCurveSegment] {
        guard points.count >= 2 else { return [] }

        return (0..<(points.count - 1)).map { index in
            let previous = points[max(index - 1, 0)]
            let start = points[index]
            let end = points[index + 1]
            let following = points[min(index + 2, points.count - 1)]

            return SmoothArrowCurveSegment(
                start: start,
                firstControl: start + ((end - previous) / 6),
                secondControl: end - ((following - start) / 6),
                end: end
            )
        }
    }

    static func contains(
        _ point: CGPoint,
        geometry: SmoothArrowRenderGeometry,
        lineWidth: CGFloat,
        tolerance: CGFloat = 10
    ) -> Bool {
        if geometry.headPath.contains(point) { return true }
        let hitPath = geometry.bodyPath.copy(
            strokingWithWidth: max(geometry.bodyLineWidth, lineWidth) + tolerance * 2,
            lineCap: .round,
            lineJoin: .round,
            miterLimit: 1
        )
        return hitPath.contains(point)
    }

    static func insertion(
        near point: CGPoint,
        geometry: SmoothArrowRenderGeometry,
        tolerance: CGFloat = 12
    ) -> SmoothArrowInsertion? {
        let segments = geometry.bodyCurveSegments
        guard !segments.isEmpty else { return nil }

        var closestSegmentIndex = 0
        var closestPoint = segments[0].start
        var closestSquaredDistance = CGFloat.greatestFiniteMagnitude
        let samplesPerSegment = 48

        for (segmentIndex, segment) in segments.enumerated() {
            for sampleIndex in 0...samplesPerSegment {
                let t = CGFloat(sampleIndex) / CGFloat(samplesPerSegment)
                let candidate = cubicPoint(on: segment, at: t)
                let delta = candidate - point
                let squaredDistance = delta.x * delta.x + delta.y * delta.y
                if squaredDistance < closestSquaredDistance {
                    closestSquaredDistance = squaredDistance
                    closestSegmentIndex = segmentIndex
                    closestPoint = candidate
                }
            }
        }

        guard closestSquaredDistance <= tolerance * tolerance else { return nil }
        return SmoothArrowInsertion(
            pointIndex: closestSegmentIndex + 1,
            point: closestPoint
        )
    }

    private static func terminalTrajectoryDirection(
        segments: [SmoothArrowCurveSegment],
        lookbackDistance: CGFloat,
        fallback: CGPoint
    ) -> CGPoint {
        guard let tip = segments.last?.end else { return fallback }

        var samples: [CGPoint] = []
        let samplesPerSegment = 32
        for (segmentIndex, segment) in segments.enumerated() {
            let firstSample = segmentIndex == 0 ? 0 : 1
            for sampleIndex in firstSample...samplesPerSegment {
                let t = CGFloat(sampleIndex) / CGFloat(samplesPerSegment)
                samples.append(cubicPoint(on: segment, at: t))
            }
        }
        guard samples.count >= 2 else { return fallback }

        var remainingDistance = lookbackDistance
        var lookbackPoint = samples[0]
        for index in stride(from: samples.count - 1, to: 0, by: -1) {
            let newer = samples[index]
            let older = samples[index - 1]
            let step = (newer - older).length
            guard step > 0.001 else { continue }

            if remainingDistance <= step {
                lookbackPoint = newer + ((older - newer) * (remainingDistance / step))
                remainingDistance = 0
                break
            }
            remainingDistance -= step
            lookbackPoint = older
        }

        let trajectory = tip - lookbackPoint
        guard trajectory.length > 0.5 else { return fallback }
        return trajectory / trajectory.length
    }

    private static func cubicPoint(
        on segment: SmoothArrowCurveSegment,
        at t: CGFloat
    ) -> CGPoint {
        let oneMinusT = 1 - t
        return segment.start * (oneMinusT * oneMinusT * oneMinusT)
            + segment.firstControl * (3 * oneMinusT * oneMinusT * t)
            + segment.secondControl * (3 * oneMinusT * t * t)
            + segment.end * (t * t * t)
    }
}

private extension CGPoint {
    static func + (lhs: CGPoint, rhs: CGPoint) -> CGPoint {
        CGPoint(x: lhs.x + rhs.x, y: lhs.y + rhs.y)
    }

    static func - (lhs: CGPoint, rhs: CGPoint) -> CGPoint {
        CGPoint(x: lhs.x - rhs.x, y: lhs.y - rhs.y)
    }

    static func * (lhs: CGPoint, rhs: CGFloat) -> CGPoint {
        CGPoint(x: lhs.x * rhs, y: lhs.y * rhs)
    }

    static func / (lhs: CGPoint, rhs: CGFloat) -> CGPoint {
        CGPoint(x: lhs.x / rhs, y: lhs.y / rhs)
    }

    var length: CGFloat {
        hypot(x, y)
    }
}
