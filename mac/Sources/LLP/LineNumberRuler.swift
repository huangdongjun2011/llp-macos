import AppKit

/// Displays logical line numbers without modifying the editor's text.
final class LineNumberRuler: NSRulerView {
    static func install(in scrollView: NSScrollView) {
        guard let editor = scrollView.documentView as? NSTextView else { return }
        let ruler = LineNumberRuler(scrollView: scrollView, orientation: .verticalRuler)
        ruler.clientView = editor
        ruler.ruleThickness = 44
        scrollView.verticalRulerView = ruler
        scrollView.hasVerticalRuler = true
        scrollView.rulersVisible = true

        scrollView.contentView.postsBoundsChangedNotifications = true
        editor.postsFrameChangedNotifications = true
        let center = NotificationCenter.default
        center.addObserver(ruler, selector: #selector(refresh), name: NSView.boundsDidChangeNotification, object: scrollView.contentView)
        center.addObserver(ruler, selector: #selector(refresh), name: NSView.frameDidChangeNotification, object: editor)
        center.addObserver(ruler, selector: #selector(refresh), name: NSTextStorage.didProcessEditingNotification, object: editor.textStorage)
    }

    @objc private func refresh() {
        needsDisplay = true
    }

    override func drawHashMarksAndLabels(in rect: NSRect) {
        guard let editor = clientView as? NSTextView,
              let layout = editor.layoutManager,
              let container = editor.textContainer else { return }

        let text = editor.string as NSString
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular),
            .foregroundColor: NSColor.secondaryLabelColor
        ]
        let origin = editor.textContainerOrigin
        let visible = editor.visibleRect.offsetBy(dx: -origin.x, dy: -origin.y)
        layout.ensureLayout(forBoundingRect: visible, in: container)
        let visibleGlyphs = layout.glyphRange(forBoundingRect: visible, in: container)
        let start = visibleGlyphs.length > 0
            ? layout.characterIndexForGlyph(at: visibleGlyphs.location)
            : text.length

        var line = 1
        var offset = 0
        while offset < text.length {
            let range = text.lineRange(for: NSRange(location: offset, length: 0))
            if range.location >= start {
                let glyph = layout.glyphIndexForCharacter(at: range.location)
                if glyph >= NSMaxRange(visibleGlyphs) { break }
                let fragment = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
                drawNumber(line, at: fragment, origin: origin, editor: editor, attributes: attributes)
            }
            line += 1
            offset = NSMaxRange(range)
        }

        if offset == text.length,
           layout.extraLineFragmentTextContainer === container {
            drawNumber(line, at: layout.extraLineFragmentRect, origin: origin, editor: editor, attributes: attributes)
        }
    }

    private func drawNumber(_ number: Int, at fragment: NSRect, origin: NSPoint,
                            editor: NSTextView, attributes: [NSAttributedString.Key: Any]) {
        let label = String(number) as NSString
        let size = label.size(withAttributes: attributes)
        let point = convert(NSPoint(x: 0, y: origin.y + fragment.midY), from: editor)
        label.draw(at: NSPoint(x: ruleThickness - size.width - 6, y: point.y - size.height / 2),
                   withAttributes: attributes)
    }
}
