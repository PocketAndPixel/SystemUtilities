import AppKit

/// AppKit redraws and measures a status item several times for every change, so texts are measured
/// once per update and reused by `preferredWidth` and `draw`.
public final class MenuBarStatusView: NSView {
    private var lines: [MenuBarStatusLine] = [MenuBarStatusLine(text: "CPU --  ↕ --")]
    private let horizontalPadding: CGFloat = 7
    private let segmentSeparator = "  "
    private let compactSegmentSpacing: CGFloat = 6
    private let iconTextSpacing: CGFloat = 3
    private let minimumWidth: CGFloat = 48
    private var symbolImageCache: [SymbolImageKey: NSImage] = [:]
    private var textCache: [MeasuredTextKey: MeasuredText] = [:]
    private var previousTextCache: [MeasuredTextKey: MeasuredText] = [:]
    private var cachedLayout: StatusLayout?

    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    public override var isFlipped: Bool {
        true
    }

    public var preferredWidth: CGFloat {
        currentLayout().width
    }

    public override var intrinsicContentSize: NSSize {
        NSSize(width: preferredWidth, height: NSStatusBar.system.thickness)
    }

    public func update(lines: [MenuBarStatusLine]) {
        let lines = Array(lines.prefix(2))
        guard lines != self.lines else {
            return
        }

        let oldWidth = preferredWidth
        self.lines = lines
        cachedLayout = nil
        if preferredWidth != oldWidth {
            invalidateIntrinsicContentSize()
        }
        needsDisplay = true
    }

    public override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    public override func draw(_ dirtyRect: NSRect) {
        guard !lines.isEmpty, let context = NSGraphicsContext.current?.cgContext else {
            return
        }

        let layout = currentLayout()
        let top = floor((bounds.height - layout.height) / 2)

        for symbol in layout.symbols {
            symbol.image.draw(
                in: NSRect(
                    origin: NSPoint(x: symbol.origin.x, y: top + symbol.origin.y),
                    size: symbol.image.size
                ),
                from: NSRect(origin: .zero, size: symbol.image.size),
                operation: .sourceOver,
                fraction: 1,
                respectFlipped: true,
                hints: nil
            )
        }

        context.saveGState()
        context.setFillColor(NSColor.labelColor.cgColor)
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        for item in layout.texts {
            context.textPosition = CGPoint(
                x: item.origin.x,
                y: top + item.origin.y + item.text.baseline
            )
            CTLineDraw(item.text.line, context)
        }
        context.restoreGState()
    }

    private var drawingFont: NSFont {
        lines.count > 1
            ? .menuBarFont(ofSize: 8.5)
            : .menuBarFont(ofSize: 0)
    }

    private func currentLayout() -> StatusLayout {
        if let cachedLayout {
            return cachedLayout
        }

        // Keeps only the texts of the last two layouts, so changing values cannot pile up.
        previousTextCache = textCache
        textCache = [:]
        let layout = makeLayout()
        cachedLayout = layout
        return layout
    }

    private func makeLayout() -> StatusLayout {
        let font = drawingFont
        let columnWidths = sharedColumnWidths(font: font)
        let gap: CGFloat = lines.count > 1 ? -1 : 0
        var layout = StatusLayout()
        var y: CGFloat = 0

        for line in lines {
            let lineHeight = height(of: line, font: font)
            let spacing = segmentSpacing(for: line, font: font)
            var x = horizontalPadding

            for (index, segment) in line.segments.enumerated() {
                place(segment, font: font, x: x, y: y, lineHeight: lineHeight, in: &layout)
                x += (columnWidths?[index] ?? segmentWidth(segment, font: font)) + spacing
            }
            y += lineHeight + gap
        }

        layout.height = y - gap
        layout.width = max(
            minimumWidth,
            ceil(contentWidth(columnWidths: columnWidths, font: font)) + horizontalPadding * 2
        )
        return layout
    }

    private func place(
        _ segment: MenuBarStatusSegment,
        font: NSFont,
        x: CGFloat,
        y: CGFloat,
        lineHeight: CGFloat,
        in layout: inout StatusLayout
    ) {
        var textX = x
        var string = displayTextWithFallback(for: segment)

        if let image = symbolImage(for: segment, font: font) {
            let iconY = y + floor((lineHeight - image.size.height) / 2)
            layout.symbols.append(
                StatusLayout.Symbol(image: image, origin: NSPoint(x: x, y: iconY))
            )
            textX += image.size.width + iconTextSpacing
            string = segment.text
        }

        let text = measuredText(string, font: font)
        let textY = y + floor((lineHeight - text.size.height) / 2)
        layout.texts.append(
            StatusLayout.Text(text: text, origin: NSPoint(x: textX, y: textY))
        )
    }

    private func measuredText(_ string: String, font: NSFont) -> MeasuredText {
        let key = MeasuredTextKey(string: string, pointSize: font.pointSize)
        if let text = textCache[key] {
            return text
        }

        let text = previousTextCache[key] ?? MeasuredText(string: string, font: font)
        textCache[key] = text
        return text
    }

    private func contentWidth(columnWidths: [CGFloat]?, font: NSFont) -> CGFloat {
        if let columnWidths {
            return columnWidths.reduce(0, +)
                + segmentSpacing(for: lines[0], font: font) * CGFloat(columnWidths.count - 1)
        }

        return lines
            .map { lineWidth($0, font: font) }
            .max() ?? 0
    }

    private func lineWidth(_ line: MenuBarStatusLine, font: NSFont) -> CGFloat {
        guard !line.segments.isEmpty else {
            return 0
        }

        let segmentsWidth = line.segments.reduce(CGFloat.zero) { total, segment in
            total + segmentWidth(segment, font: font)
        }
        return segmentsWidth + segmentSpacing(for: line, font: font) * CGFloat(line.segments.count - 1)
    }

    private func height(of line: MenuBarStatusLine, font: NSFont) -> CGFloat {
        line.segments.map { segment in
            max(
                measuredText(segment.text, font: font).size.height,
                symbolImage(for: segment, font: font)?.size.height ?? 0
            )
        }
            .max() ?? measuredText("", font: font).size.height
    }

    private func segmentWidth(_ segment: MenuBarStatusSegment, font: NSFont) -> CGFloat {
        if let image = symbolImage(for: segment, font: font) {
            return image.size.width + iconTextSpacing + reservedTextWidth(for: segment, font: font)
        }

        return reservedFallbackWidth(for: segment, font: font)
    }

    private func segmentSpacing(for line: MenuBarStatusLine, font: NSFont) -> CGFloat {
        if line.segments.contains(where: { $0.symbolName != nil }) {
            return compactSegmentSpacing
        }

        return measuredText(segmentSeparator, font: font).size.width
    }

    private func sharedColumnWidths(font: NSFont) -> [CGFloat]? {
        guard
            lines.count > 1,
            let firstLine = lines.first,
            !firstLine.segments.isEmpty,
            lines.allSatisfy({ $0.segments.count == firstLine.segments.count }),
            lines.allSatisfy({ line in line.segments.allSatisfy { $0.symbolName == nil } })
        else {
            return nil
        }

        return firstLine.segments.indices.map { index in
            lines
                .map { segmentWidth($0.segments[index], font: font) }
                .max() ?? 0
        }
    }

    private func reservedTextWidth(for segment: MenuBarStatusSegment, font: NSFont) -> CGFloat {
        max(
            measuredText(segment.text, font: font).size.width,
            measuredText(segment.reservedText, font: font).size.width
        )
    }

    private func reservedFallbackWidth(for segment: MenuBarStatusSegment, font: NSFont) -> CGFloat {
        max(
            measuredText(displayTextWithFallback(for: segment), font: font).size.width,
            measuredText(reservedTextWithFallback(for: segment), font: font).size.width
        )
    }

    private func displayTextWithFallback(for segment: MenuBarStatusSegment) -> String {
        guard let fallbackPrefix = segment.fallbackPrefix else {
            return segment.text
        }

        return "\(fallbackPrefix) \(segment.text)"
    }

    private func reservedTextWithFallback(for segment: MenuBarStatusSegment) -> String {
        guard let fallbackPrefix = segment.fallbackPrefix else {
            return segment.reservedText
        }

        return "\(fallbackPrefix) \(segment.reservedText)"
    }

    private func symbolImage(for segment: MenuBarStatusSegment, font: NSFont) -> NSImage? {
        guard
            let symbolName = segment.symbolName
        else {
            return nil
        }

        let key = SymbolImageKey(
            name: symbolName,
            pointSize: font.pointSize,
            fallbackPrefix: segment.fallbackPrefix
        )
        if let image = symbolImageCache[key] {
            return image
        }

        guard
            let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: segment.fallbackPrefix)
        else {
            return nil
        }

        let configuration = NSImage.SymbolConfiguration(pointSize: font.pointSize, weight: .medium)
            .applying(NSImage.SymbolConfiguration(hierarchicalColor: .labelColor))
        let configuredImage = image.withSymbolConfiguration(configuration) ?? image
        symbolImageCache[key] = configuredImage
        return configuredImage
    }
}

private struct StatusLayout {
    struct Text {
        var text: MeasuredText
        var origin: NSPoint
    }

    struct Symbol {
        var image: NSImage
        var origin: NSPoint
    }

    var width: CGFloat = 0
    var height: CGFloat = 0
    var texts: [Text] = []
    var symbols: [Symbol] = []
}

private struct MeasuredText {
    let line: CTLine
    let size: NSSize
    /// Distance from the top of the text to its baseline.
    let baseline: CGFloat

    init(string: String, font: NSFont) {
        // The color comes from the drawing context, because it depends on the menu bar appearance.
        let attributedString = NSAttributedString(
            string: string,
            attributes: [
                .font: font,
                NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true
            ]
        )
        line = CTLineCreateWithAttributedString(attributedString)
        size = attributedString.size()
        baseline = size.height + attributedString.boundingRect(with: .zero, options: []).minY
    }
}

private struct MeasuredTextKey: Hashable {
    var string: String
    var pointSize: CGFloat
}

private struct SymbolImageKey: Hashable {
    var name: String
    var pointSize: CGFloat
    var fallbackPrefix: String?
}
