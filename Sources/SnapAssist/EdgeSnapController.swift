import AppKit
import ApplicationServices

/// Zona di aggancio raggiunta trascinando una finestra verso il bordo.
enum EdgeSnapZone: Equatable {
    case half(SnapZone)
    case quarter(SnapZone)
    case fill

    /// Rettangolo (coordinate AppKit) che la finestra occuperà.
    func rect(in visible: NSRect) -> NSRect {
        switch self {
        case .fill:
            return visible
        case .half(let zone):
            let width = visible.width / 2
            let x = zone == .rightHalf ? visible.minX + width : visible.minX
            return NSRect(x: x, y: visible.minY, width: width, height: visible.height)
        case .quarter(let zone):
            return SnapDetector.quarterRects(in: visible)[zone] ?? visible
        }
    }
}

enum EdgeSnapGeometry {
    /// Distanza dal bordo (in punti) entro cui scatta l'anteprima. Il
    /// puntatore si ferma comunque sul bordo, quindi basta avvicinarsi.
    static let edgeThreshold: CGFloat = 18

    /// Zona sotto il puntatore, oppure nil se non è vicino a un bordo
    /// esterno. I bordi condivisi con un altro monitor non contano: il
    /// puntatore li attraversa per spostare la finestra sull'altro schermo.
    static func zone(for mouse: NSPoint, screen: NSScreen, screens: [NSScreen]) -> EdgeSnapZone? {
        let frame = screen.frame
        let visible = screen.visibleFrame
        let corner = max(70, visible.height * 0.14)

        func isOuterEdge(_ probe: NSPoint) -> Bool {
            !screens.contains { $0.frame.contains(probe) }
        }

        let nearLeft = mouse.x <= frame.minX + edgeThreshold
            && isOuterEdge(NSPoint(x: frame.minX - 2, y: mouse.y))
        let nearRight = mouse.x >= frame.maxX - edgeThreshold
            && isOuterEdge(NSPoint(x: frame.maxX + 2, y: mouse.y))
        let nearTop = mouse.y >= frame.maxY - edgeThreshold
            && isOuterEdge(NSPoint(x: mouse.x, y: frame.maxY + 2))

        if nearLeft || nearRight {
            let isTop = mouse.y >= visible.maxY - corner
            let isBottom = mouse.y <= visible.minY + corner
            if nearLeft {
                if isTop { return .quarter(.topLeft) }
                if isBottom { return .quarter(.bottomLeft) }
                return .half(.leftHalf)
            }
            if isTop { return .quarter(.topRight) }
            if isBottom { return .quarter(.bottomRight) }
            return .half(.rightHalf)
        }

        if nearTop {
            // Angoli in alto raggiunti scorrendo lungo il bordo superiore.
            if mouse.x <= frame.minX + corner, isOuterEdge(NSPoint(x: frame.minX - 2, y: mouse.y)) {
                return .quarter(.topLeft)
            }
            if mouse.x >= frame.maxX - corner, isOuterEdge(NSPoint(x: frame.maxX + 2, y: mouse.y)) {
                return .quarter(.topRight)
            }
            return .fill
        }
        return nil
    }

    /// Quando si trascina fuori una finestra agganciata torna alla sua
    /// dimensione originale, mantenendo il puntatore nello stesso punto
    /// relativo della barra del titolo (come su Windows).
    static func unsnappedFrame(current: CGRect, original: CGSize, mouseX: CGFloat) -> CGRect {
        let ratio = current.width > 0 ? (mouseX - current.minX) / current.width : 0.5
        let clamped = min(max(ratio, 0), 1)
        return CGRect(
            x: mouseX - clamped * original.width,
            y: current.minY,
            width: original.width,
            height: original.height
        )
    }
}

/// Ricorda la dimensione che una finestra aveva prima di essere agganciata,
/// qualunque sia il modo (bordo, pannello di scelta, tiling di macOS,
/// scorciatoie, Rectangle): trascinandola fuori torna a quella dimensione.
final class SnapMemory {
    static let shared = SnapMemory()

    private struct Entry {
        let window: AXUIElement
        var snappedFrames: [CGRect]
        let originalSize: CGSize
    }

    private var entries: [Entry] = []
    private let maximum = 40

    /// `snapped` è il frame (coordinate Accessibility) dell'aggancio.
    /// Se la finestra era già agganciata si conserva la dimensione di prima
    /// del primo aggancio.
    func remember(window: AXUIElement, snapped: CGRect, originalSize: CGSize) {
        guard originalSize.width > 0, originalSize.height > 0 else { return }
        if let index = entries.firstIndex(where: { CFEqual($0.window, window) }) {
            let previous = entries.remove(at: index)
            entries.append(Entry(window: window, snappedFrames: [snapped], originalSize: previous.originalSize))
        } else {
            // Una finestra "originale" grande quanto l'aggancio non ha nulla da ripristinare.
            guard !Self.sameSize(originalSize, snapped.size) else { return }
            entries.append(Entry(window: window, snappedFrames: [snapped], originalSize: originalSize))
        }
        if entries.count > maximum { entries.removeFirst(entries.count - maximum) }

        // Molte app (Chrome, Electron…) completano il ridimensionamento in modo
        // asincrono: registriamo anche il frame effettivo poco dopo.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self, let actual = AX.frame(window),
                  let index = self.entries.firstIndex(where: { CFEqual($0.window, window) }) else { return }
            self.entries[index].snappedFrames.append(actual)
        }
    }

    /// Dimensione da ripristinare se la finestra ha ancora la dimensione
    /// dell'aggancio (non è stata ridimensionata a mano nel frattempo).
    /// La voce viene consumata.
    func takeOriginalSize(for window: AXUIElement, currentSize: CGSize) -> CGSize? {
        guard let index = entries.firstIndex(where: { CFEqual($0.window, window) }) else { return nil }
        let entry = entries.remove(at: index)
        let stillSnapped = entry.snappedFrames.contains { Self.sameSize($0.size, currentSize) }
        return stillSnapped ? entry.originalSize : nil
    }

    func forget(_ window: AXUIElement) {
        entries.removeAll { CFEqual($0.window, window) }
    }

    private static func sameSize(_ a: CGSize, _ b: CGSize) -> Bool {
        // Tolleranza ampia: alcune app arrotondano (es. Terminale alla griglia dei caratteri).
        abs(a.width - b.width) <= 24 && abs(a.height - b.height) <= 24
    }
}

/// Aggancio stile Windows: trascina una finestra dalla barra del titolo verso
/// un bordo dello schermo e l'anteprima compare subito; al rilascio la
/// finestra occupa metà, un quarto o tutto lo schermo.
final class EdgeSnapController {
    var isEnabled = true {
        didSet { if !isEnabled { cancel() } }
    }
    /// Chiamata quando una finestra è stata agganciata.
    var onSnapped: ((pid_t) -> Void)?

    private struct Session {
        let pid: pid_t
        let window: AXUIElement
        let startFrame: CGRect
        var moving = false
        var zone: EdgeSnapZone?
        var screen: NSScreen?
        /// Dimensione da ripristinare durante il trascinamento: alcune app
        /// ignorano il primo tentativo mentre la finestra si muove.
        var restoreSize: CGSize?
        var restoreAttempts = 0
    }

    private var monitors: [Any] = []
    private var timer: Timer?
    private var session: Session?
    private var preview: EdgePreviewPanel?
    private let systemWide = AXUIElementCreateSystemWide()

    func start() {
        stop()
        AXUIElementSetMessagingTimeout(systemWide, 0.15)
        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .leftMouseUp, .flagsChanged]
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] event in
            self?.handle(event)
        }) {
            monitors.append(monitor)
        }
    }

    func stop() {
        for monitor in monitors { NSEvent.removeMonitor(monitor) }
        monitors.removeAll()
        cancel()
    }

    private func handle(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            begin(modifiers: event.modifierFlags)
        case .leftMouseUp:
            finish()
        case .flagsChanged:
            // Shift = zone personalizzate (ZoneDragController): niente bordi.
            if event.modifierFlags.contains(.shift), session != nil { cancel() }
        default:
            break
        }
    }

    // MARK: - Trascinamento

    private func begin(modifiers: NSEvent.ModifierFlags) {
        cancel()
        guard isEnabled, AX.isTrusted,
              modifiers.intersection([.shift, .command, .control]).isEmpty else { return }

        let mouse = NSEvent.mouseLocation
        let point = ScreenGeometry.accessibility(fromAppKit: NSRect(origin: mouse, size: .zero)).origin
        var element: AXUIElement?
        guard AXUIElementCopyElementAtPosition(systemWide, Float(point.x), Float(point.y), &element) == .success,
              let element,
              let window = Self.window(containing: element) else { return }

        var pid: pid_t = 0
        AXUIElementGetPid(window, &pid)
        guard pid != ProcessInfo.processInfo.processIdentifier,
              (AX.attribute(window, kAXSubroleAttribute) as? String) == (kAXStandardWindowSubrole as String),
              (AX.attribute(window, "AXFullScreen") as? Bool) != true,
              let frame = AX.frame(window) else { return }

        // Solo dalla parte alta della finestra (barra del titolo / toolbar):
        // se la finestra poi non si muove (es. selezione di testo) non
        // succede nulla.
        guard point.y >= frame.minY, point.y <= frame.minY + 80,
              point.x >= frame.minX, point.x <= frame.maxX else { return }

        session = Session(pid: pid, window: window, startFrame: frame)
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private static func window(containing element: AXUIElement) -> AXUIElement? {
        if (AX.attribute(element, kAXRoleAttribute) as? String) == (kAXWindowRole as String) {
            return element
        }
        if let value = AX.attribute(element, kAXWindowAttribute),
           CFGetTypeID(value) == AXUIElementGetTypeID() {
            return (value as! AXUIElement)
        }
        return nil
    }

    private func tick() {
        guard var current = session else { return }
        if (NSEvent.pressedMouseButtons & 0x1) == 0 {
            finish()
            return
        }
        if NSEvent.modifierFlags.contains(.shift) {
            cancel()
            return
        }

        let mouse = NSEvent.mouseLocation

        if !current.moving {
            // Conferma che si sta davvero spostando la finestra.
            guard let frame = AX.frame(current.window) else { return cancel() }
            let moved = abs(frame.minX - current.startFrame.minX) + abs(frame.minY - current.startFrame.minY)
            guard moved > 3 else { return }
            current.moving = true
            if let original = SnapMemory.shared.takeOriginalSize(for: current.window, currentSize: frame.size) {
                current.restoreSize = original
                applyRestore(current.window, size: original, frame: frame, mouse: mouse)
            }
        } else if let size = current.restoreSize {
            // Riprova finché la dimensione non è quella giusta (max ~0,5 s).
            if let frame = AX.frame(current.window),
               abs(frame.width - size.width) > 4 || abs(frame.height - size.height) > 4 {
                current.restoreAttempts += 1
                if current.restoreAttempts <= 30 {
                    applyRestore(current.window, size: size, frame: frame, mouse: mouse)
                } else {
                    current.restoreSize = nil
                }
            } else {
                current.restoreSize = nil
            }
        }

        if let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) {
            let zone = EdgeSnapGeometry.zone(for: mouse, screen: screen, screens: NSScreen.screens)
            if zone != current.zone || screen != current.screen {
                current.zone = zone
                current.screen = screen
                if let zone {
                    showPreview(zone.rect(in: screen.visibleFrame))
                } else {
                    hidePreview()
                }
            }
        }
        session = current
    }

    private func finish() {
        guard let current = session else { return }
        timer?.invalidate()
        timer = nil
        session = nil
        hidePreview()

        guard current.moving, let zone = current.zone, let screen = current.screen else { return }
        let target = ScreenGeometry.accessibility(fromAppKit: zone.rect(in: screen.visibleFrame))
        let window = current.window
        let pid = current.pid
        let originalSize = current.startFrame.size

        // Lasciamo finire il drag dell'app prima di imporre il frame.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            AX.setFrame(window, target)
            SnapMemory.shared.remember(window: window, snapped: target, originalSize: originalSize)
            self?.onSnapped?(pid)
        }
    }

    private func cancel() {
        timer?.invalidate()
        timer = nil
        session = nil
        hidePreview()
    }

    // MARK: - Dimensione originale

    private func applyRestore(_ window: AXUIElement, size: CGSize, frame: CGRect, mouse: NSPoint) {
        let mouseX = ScreenGeometry.accessibility(fromAppKit: NSRect(origin: mouse, size: .zero)).minX
        let restored = EdgeSnapGeometry.unsnappedFrame(current: frame, original: size, mouseX: mouseX)
        AX.setFrame(window, restored)
    }

    // MARK: - Anteprima

    private func showPreview(_ rect: NSRect) {
        let panel = preview ?? EdgePreviewPanel()
        preview = panel
        if !panel.isVisible {
            // Parte leggermente più piccola e si allarga: un'animazione
            // breve che fa capire dove andrà la finestra.
            panel.setFrame(rect.insetBy(dx: rect.width * 0.04, dy: rect.height * 0.04), display: false)
            panel.alphaValue = 0
            panel.orderFrontRegardless()
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.12
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().setFrame(rect.insetBy(dx: 6, dy: 6), display: true)
            panel.animator().alphaValue = 1
        }
    }

    private func hidePreview() {
        guard let panel = preview, panel.isVisible else { return }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.08
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak panel] in
            if panel?.alphaValue == 0 { panel?.orderOut(nil) }
        })
    }
}

/// Riquadro semitrasparente che mostra dove andrà la finestra.
final class EdgePreviewPanel: NSPanel {
    init() {
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .floating
        ignoresMouseEvents = true
        hidesOnDeactivate = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]

        let effect = NSVisualEffectView()
        effect.material = .hudWindow
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerRadius = 12
        effect.layer?.masksToBounds = true
        effect.layer?.borderWidth = 1.5
        effect.layer?.borderColor = NSColor.controlAccentColor.withAlphaComponent(0.9).cgColor
        effect.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.18).cgColor
        contentView = effect
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
