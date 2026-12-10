import AppKit

/// Sorveglia la finestra in primo piano e segnala quando viene agganciata a
/// metà schermo. Il rilevamento è indipendente da Rectangle: funziona con
/// qualunque strumento (Rectangle, Magnet, scorciatoie, trascinamento).
final class SnapMonitor {
    /// Restituisce true se il suggerimento è stato mostrato davvero.
    var onSnap: ((SnapEvent) -> Bool)?
    var onShouldDismiss: (() -> Void)?

    var isEnabled = true {
        didSet {
            if !isEnabled { onShouldDismiss?() }
        }
    }

    private var timer: Timer?
    private var lastSignature: String?
    private var pendingSignature: String?
    private var currentEvent: SnapEvent?
    private var pickerOpen = false
    private var suppressUntil = Date.distantPast
    /// Ultima finestra in primo piano e il suo frame: serve a capire se è
    /// appena stata spostata/ridimensionata senza interrogare l'elenco di
    /// tutte le finestre a ogni controllo (costoso).
    private var lastFocusedWindow: AXUIElement?
    private var lastFocusedFrame: CGRect?
    private var frameChangedAt = Date.distantPast
    /// Ultimo frame "libero" (non agganciato) della finestra in primo piano:
    /// è la dimensione da ripristinare quando la si sgancia, anche se lo
    /// snap l'ha fatto macOS, una scorciatoia o Rectangle.
    private var preSnapWindow: AXUIElement?
    private var preSnapFrame: CGRect?

    func start() {
        stop()
        let timer = Timer(timeInterval: 0.06, repeats: true) { [weak self] _ in
            self?.tick()
        }
        timer.tolerance = 0.01
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func pickerDidDismiss() {
        pickerOpen = false
        currentEvent = nil
    }

    /// Blocca il rilevamento per qualche istante: serve mentre l'utente
    /// ridimensiona le finestre con la barra, per non far comparire il pannello.
    func pauseDetection(for interval: TimeInterval) {
        suppressUntil = max(suppressUntil, Date().addingTimeInterval(interval))
        pendingSignature = nil
        resetFrameTracking()
    }

    /// Allinea lo stato alla finestra in primo piano senza mostrare nulla.
    func syncWithFrontmostWindow() {
        pendingSignature = nil
        resetFrameTracking()
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              let focused = AX.focusedWindowWithFrame(pid: app.processIdentifier) else { return }

        let rect = ScreenGeometry.appKit(fromAccessibility: focused.frame)
        if let hit = SnapDetector.detect(rect) {
            lastSignature = Self.signature(pid: app.processIdentifier, rect: rect, zone: hit.zone)
        }
    }

    /// Da chiamare dopo uno spostamento fatto dall'app: evita che la finestra
    /// appena sistemata faccia ricomparire subito il suggerimento.
    func noteProgrammaticMove(pid: pid_t, window: AXUIElement) {
        suppressUntil = Date().addingTimeInterval(1.2)
        pendingSignature = nil
        resetFrameTracking()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
            guard let self, let raw = AX.frame(window) else { return }
            let rect = ScreenGeometry.appKit(fromAccessibility: raw)
            if let hit = SnapDetector.detect(rect) {
                self.lastSignature = Self.signature(pid: pid, rect: rect, zone: hit.zone)
            }
        }
    }

    private func resetFrameTracking() {
        lastFocusedWindow = nil
        lastFocusedFrame = nil
        frameChangedAt = .distantPast
    }

    // MARK: - Ciclo di controllo

    private func tick() {
        guard isEnabled else { return }

        if pickerOpen {
            // Mission Control, Exposé e Launchpad: il pannello va chiuso subito.
            if WindowList.isSystemOverlayActive() {
                onShouldDismiss?()
                return
            }
            guard let event = currentEvent else { return }
            let frontPid = NSWorkspace.shared.frontmostApplication?.processIdentifier
            let isOurs = frontPid == ProcessInfo.processInfo.processIdentifier
            if let frontPid, frontPid != event.pid, !isOurs {
                onShouldDismiss?()
                return
            }
            if !isStillSnapped(event) { onShouldDismiss?() }
            return
        }

        guard Date() >= suppressUntil else { return }
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              app.activationPolicy == .regular,
              let focused = AX.focusedWindowWithFrame(pid: app.processIdentifier) else { return }
        let window = focused.window
        let raw = focused.frame

        let rect = ScreenGeometry.appKit(fromAccessibility: raw)

        // Un cambiamento del frame della stessa finestra in primo piano
        // significa che è stata appena agganciata (o ridimensionata). Serve a
        // distinguere un nuovo snap da un semplice clic su una finestra che
        // era già a metà schermo.
        if let previousWindow = lastFocusedWindow,
           CFEqual(previousWindow, window),
           let previousFrame = lastFocusedFrame,
           !Self.framesMatch(previousFrame, raw) {
            frameChangedAt = Date()
            if SnapDetector.detect(ScreenGeometry.appKit(fromAccessibility: previousFrame)) == nil {
                preSnapWindow = window
                preSnapFrame = previousFrame
            }
        }
        lastFocusedWindow = window
        lastFocusedFrame = raw

        guard let hit = SnapDetector.detect(rect) else {
            lastSignature = nil
            pendingSignature = nil
            currentEvent = nil
            return
        }

        let signature = Self.signature(pid: app.processIdentifier, rect: rect, zone: hit.zone)
        guard signature != lastSignature else { return }

        // Il pannello compare solo per uno snap appena avvenuto: un clic su
        // una finestra già affiancata non deve riaprirlo.
        guard Date().timeIntervalSince(frameChangedAt) < 1.2 else {
            pendingSignature = nil
            return
        }

        // Lo snap deve restare identico per due controlli di fila: evita che
        // il pannello compaia mentre la finestra viene ancora trascinata.
        guard signature == pendingSignature else {
            pendingSignature = signature
            return
        }
        // Niente pannello sopra Mission Control / Launchpad. Il controllo
        // (e l'elenco delle finestre) serve solo quando uno snap è confermato.
        if WindowList.isSystemOverlayActive() {
            pendingSignature = nil
            return
        }
        pendingSignature = nil
        lastSignature = signature

        if let preSnapWindow, let preSnapFrame, CFEqual(preSnapWindow, window) {
            SnapMemory.shared.remember(window: window, snapped: raw, originalSize: preSnapFrame.size)
        }

        let visible = WindowList.allVisibleWindows()
        let focusedID = visible.first(where: { candidate in
            candidate.pid == app.processIdentifier && Self.framesMatch(candidate.frame, raw)
        })?.id

        let target: NSRect
        if hit.zone.isHalf {
            target = SnapDetector.oppositeHalf(of: rect, zone: hit.zone, base: hit.base)
        } else {
            target = SnapDetector.target(for: hit.zone, rect: rect, base: hit.base) { candidate in
                WindowList.isOccupied(
                    ScreenGeometry.accessibility(fromAppKit: candidate),
                    windows: visible
                )
            }
        }
        let targetOccupied = visible.isEmpty || WindowList.isOccupied(
            ScreenGeometry.accessibility(fromAppKit: target),
            windows: visible
        )

        let event = SnapEvent(
            pid: app.processIdentifier,
            windowID: focusedID,
            window: window,
            frame: rect,
            zone: hit.zone,
            screen: hit.screen,
            target: target,
            targetOccupied: targetOccupied
        )

        currentEvent = event
        pickerOpen = onSnap?(event) ?? false
        if !pickerOpen { currentEvent = nil }
    }

    private static func framesMatch(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) < 4
            && abs(a.minY - b.minY) < 4
            && abs(a.width - b.width) < 4
            && abs(a.height - b.height) < 4
    }

    private func isStillSnapped(_ event: SnapEvent) -> Bool {
        guard let raw = AX.frame(event.window) else { return false }
        let rect = ScreenGeometry.appKit(fromAccessibility: raw)
        guard let hit = SnapDetector.detect(rect) else { return false }
        return hit.zone == event.zone
    }

    private static func signature(pid: pid_t, rect: NSRect, zone: SnapZone) -> String {
        let x = Int(rect.minX.rounded())
        let y = Int(rect.minY.rounded())
        let w = Int(rect.width.rounded())
        let h = Int(rect.height.rounded())
        return "\(pid)|\(zone.rawValue)|\(x)|\(y)|\(w)|\(h)"
    }
}
