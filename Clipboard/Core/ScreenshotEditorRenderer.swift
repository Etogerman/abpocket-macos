import AppKit

@MainActor
enum ScreenshotEditorRenderer {
    static func pngData(
        sourceImage: NSImage,
        annotations: [SmoothArrowAnnotation],
        highlighters: [HighlighterAnnotation] = []
    ) -> Data? {
        guard let sourceRepresentation = sourceImage.cgImage(
            forProposedRect: nil,
            context: nil,
            hints: nil
        ) else { return nil }

        let pixelWidth = sourceRepresentation.width
        let pixelHeight = sourceRepresentation.height
        guard pixelWidth > 0, pixelHeight > 0,
              let bitmap = NSBitmapImageRep(
                bitmapDataPlanes: nil,
                pixelsWide: pixelWidth,
                pixelsHigh: pixelHeight,
                bitsPerSample: 8,
                samplesPerPixel: 4,
                hasAlpha: true,
                isPlanar: false,
                colorSpaceName: .deviceRGB,
                bytesPerRow: 0,
                bitsPerPixel: 0
              ),
              let graphicsContext = NSGraphicsContext(bitmapImageRep: bitmap) else {
            return nil
        }

        bitmap.size = NSSize(width: pixelWidth, height: pixelHeight)
        let canvasSize = CGSize(width: pixelWidth, height: pixelHeight)
        let canvasRect = CGRect(origin: .zero, size: canvasSize)

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = graphicsContext
        NSColor.clear.setFill()
        canvasRect.fill()
        sourceImage.draw(
            in: canvasRect,
            from: .zero,
            operation: .sourceOver,
            fraction: 1,
            respectFlipped: false,
            hints: [.interpolation: NSImageInterpolation.high]
        )

        for highlighter in highlighters {
            let endpoints = highlighter.endpoints(in: canvasSize)
            let start = CGPoint(x: endpoints.start.x, y: canvasSize.height - endpoints.start.y)
            let end = CGPoint(x: endpoints.end.x, y: canvasSize.height - endpoints.end.y)
            let lineWidth = max(1, highlighter.lineWidthPixels)
            let color = NSColor(
                calibratedRed: highlighter.color.red,
                green: highlighter.color.green,
                blue: highlighter.color.blue,
                alpha: highlighter.color.alpha * highlighter.opacity
            )
            let context = graphicsContext.cgContext
            context.saveGState()
            context.setStrokeColor(color.cgColor)
            context.setLineWidth(lineWidth)
            context.setLineCap(.round)
            context.move(to: start)
            context.addLine(to: end)
            context.strokePath()
            context.restoreGState()
        }

        for annotation in annotations {
            let points = annotation.normalizedPoints.map { point in
                CGPoint(
                    x: point.x * canvasSize.width,
                    y: (1 - point.y) * canvasSize.height
                )
            }
            let lineWidth = max(
                2,
                annotation.relativeLineWidth * min(canvasSize.width, canvasSize.height)
            )
            guard let geometry = SmoothArrowGeometry.make(
                points: points,
                lineWidth: lineWidth,
                style: annotation.style
            ) else { continue }

            let color = NSColor(
                calibratedRed: annotation.color.red,
                green: annotation.color.green,
                blue: annotation.color.blue,
                alpha: annotation.color.alpha
            )
            let context = graphicsContext.cgContext
            context.saveGState()
            context.setStrokeColor(color.cgColor)
            context.setFillColor(color.cgColor)
            context.setLineWidth(geometry.bodyLineWidth)
            context.setLineCap(.round)
            context.setLineJoin(.round)
            context.addPath(geometry.bodyPath)
            context.strokePath()
            context.addPath(geometry.headPath)
            context.fillPath()
            context.restoreGState()
        }

        NSGraphicsContext.restoreGraphicsState()
        return bitmap.representation(using: .png, properties: [:])
    }
}
