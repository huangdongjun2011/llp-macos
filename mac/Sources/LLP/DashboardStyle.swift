import AppKit

/// Shared layout and native control styling for the dashboard.
enum DashboardStyle {
    static func stack(_ views: [NSView], vertical: Bool = false, spacing: CGFloat = 8) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = vertical ? .vertical : .horizontal
        stack.alignment = vertical ? .leading : .centerY
        stack.spacing = spacing
        stack.translatesAutoresizingMaskIntoConstraints = false
        return stack
    }

    static func spacer() -> NSView {
        let view = NSView()
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return view
    }

    static func divider() -> NSBox {
        let line = NSBox()
        line.boxType = .separator
        return line
    }

    static func card(_ views: [NSView]) -> NSStackView {
        let card = stack(views, vertical: true, spacing: 10)
        card.edgeInsets = NSEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
        card.wantsLayer = true
        card.layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
        card.layer?.cornerRadius = 12
        card.layer?.borderWidth = 1
        card.layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.5).cgColor
        for child in views {
            child.translatesAutoresizingMaskIntoConstraints = false
            child.widthAnchor.constraint(equalTo: card.widthAnchor, constant: -24).isActive = true
        }
        return card
    }

    static func decorate(_ button: NSButton, symbol: String, hint: String) {
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: hint)
        button.imagePosition = button.title.isEmpty ? .imageOnly : .imageLeading
        button.bezelStyle = .rounded
        button.toolTip = hint
        button.setAccessibilityLabel(hint)
    }
}
