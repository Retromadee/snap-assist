import AppKit

/// Etichetta a capo che si adatta alla larghezza disponibile: con Auto Layout
/// un NSTextField a più righe ha bisogno di `preferredMaxLayoutWidth`
/// aggiornato quando la finestra cambia dimensione.
final class WrappingLabel: NSTextField {
    override func layout() {
        super.layout()
        let width = bounds.width
        if width > 0, abs(preferredMaxLayoutWidth - width) > 0.5 {
            preferredMaxLayoutWidth = width
            invalidateIntrinsicContentSize()
        }
    }
}

/// Vista documento con l'origine in alto: il contenuto parte dall'inizio e
/// scorre verso il basso.
final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

/// Struttura comune delle finestre dell'app (Impostazioni, editor layout):
/// contenuto scorrevole e ridimensionabile, pulsanti fissi in basso.
enum ScrollingWindowLayout {
    struct Parts {
        let stack: NSStackView
        let footer: NSStackView
    }

    static func install(
        in content: NSView,
        horizontalInset: CGFloat = 24,
        spacing: CGFloat = 16
    ) -> Parts {
        let scroll = NSScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.borderType = .noBorder

        let document = FlippedView()
        document.translatesAutoresizingMaskIntoConstraints = false
        scroll.documentView = document

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = spacing
        stack.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(stack)

        let divider = NSBox()
        divider.boxType = .separator
        divider.translatesAutoresizingMaskIntoConstraints = false

        let footer = NSStackView()
        footer.orientation = .horizontal
        footer.alignment = .centerY
        footer.spacing = 10
        footer.translatesAutoresizingMaskIntoConstraints = false
        footer.setHuggingPriority(.defaultHigh, for: .vertical)

        content.addSubview(scroll)
        content.addSubview(divider)
        content.addSubview(footer)

        let clip = scroll.contentView
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: content.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: divider.topAnchor),

            divider.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            divider.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            divider.bottomAnchor.constraint(equalTo: footer.topAnchor, constant: -12),

            footer.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: horizontalInset),
            footer.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -horizontalInset),
            footer.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -14),

            document.topAnchor.constraint(equalTo: clip.topAnchor),
            document.leadingAnchor.constraint(equalTo: clip.leadingAnchor),
            document.widthAnchor.constraint(equalTo: clip.widthAnchor),

            stack.topAnchor.constraint(equalTo: document.topAnchor, constant: 22),
            stack.leadingAnchor.constraint(equalTo: document.leadingAnchor, constant: horizontalInset),
            stack.trailingAnchor.constraint(equalTo: document.trailingAnchor, constant: -horizontalInset),
            stack.bottomAnchor.constraint(equalTo: document.bottomAnchor, constant: -20)
        ])

        return Parts(stack: stack, footer: footer)
    }

    /// Spazio flessibile che spinge i pulsanti successivi a destra.
    static func flexibleSpace() -> NSView {
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        spacer.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        return spacer
    }
}

enum WindowPlacement {
    /// Alla prima apertura usa la dimensione salvata (se c'è) oppure quella
    /// preferita, ridotta per stare nello schermo. Ogni volta si assicura che
    /// la finestra sia interamente visibile (es. monitor esterno scollegato).
    static func place(
        _ window: NSWindow,
        preferredContentSize: NSSize,
        autosaveName: String,
        firstTime: Bool
    ) {
        if firstTime, !window.setFrameUsingName(autosaveName) {
            let screen = NSScreen.main ?? NSScreen.screens.first
            if let visible = screen?.visibleFrame {
                let maximum = window.contentRect(forFrameRect: visible.insetBy(dx: 24, dy: 24)).size
                window.setContentSize(NSSize(
                    width: max(window.contentMinSize.width, min(preferredContentSize.width, maximum.width)),
                    height: max(window.contentMinSize.height, min(preferredContentSize.height, maximum.height))
                ))
            }
            window.center()
        }
        clampToScreen(window)
    }

    static func clampToScreen(_ window: NSWindow) {
        guard let screen = window.screen ?? NSScreen.main ?? NSScreen.screens.first else { return }
        let visible = screen.visibleFrame
        var frame = window.frame
        frame.size.width = min(frame.width, visible.width)
        frame.size.height = min(frame.height, visible.height)
        frame.origin.x = min(max(frame.minX, visible.minX), visible.maxX - frame.width)
        frame.origin.y = min(max(frame.minY, visible.minY), visible.maxY - frame.height)
        if frame != window.frame {
            window.setFrame(frame, display: false)
        }
    }
}

/// L'app vive nella barra dei menu; mentre una sua finestra è aperta compare
/// anche nel Dock e in ⌘Tab. Torna "solo menu" quando l'ultima si chiude.
enum DockPresence {
    static func windowWillShow() {
        _ = NSApp.setActivationPolicy(.regular)
    }

    static func windowWillClose(_ closing: NSWindow) {
        let othersOpen = NSApp.windows.contains { window in
            window !== closing
                && window.styleMask.contains(.titled)
                && (window.isVisible || window.isMiniaturized)
        }
        if !othersOpen {
            _ = NSApp.setActivationPolicy(.accessory)
        }
    }
}
