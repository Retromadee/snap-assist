import AppKit

/// Test funzionali eseguibili con `SnapAssist --test`.
/// Non richiedono il pannello di scelta: usano finestre reali e simulate.
enum FunctionalTests {
    private static var passed = 0
    private static var failed = 0
    private static var skipped = 0
    private static var failures: [String] = []
    private static var currentGroup = ""

    static func run() -> Int32 {
        print("Snap Assist — test funzionali")
        print("")

        geometry()
        windowList()
        selectionModes()
        systemOverlay()
        layouts()
        edgeSnap()
        centerControl()
        picker()
        divider()
        menuBarIcon()
        accessibility()

        print("")
        print("────────────────────────────────")
        print("Passati: \(passed)   Falliti: \(failed)   Saltati: \(skipped)")

        if !failures.isEmpty {
            print("")
            print("Falliti:")
            for failure in failures {
                print("  ✗ \(failure)")
            }
        }

        return failed == 0 ? 0 : 1
    }

    // MARK: - Utilità

    private static func group(_ name: String) {
        currentGroup = name
        print("▸ \(name)")
    }

    @discardableResult
    private static func expect(_ condition: Bool, _ name: String) -> Bool {
        if condition {
            passed += 1
            print("  ✓ \(name)")
        } else {
            failed += 1
            failures.append("\(currentGroup) → \(name)")
            print("  ✗ \(name)")
        }
        return condition
    }

    private static func skip(_ name: String) {
        skipped += 1
        print("  – \(name) (saltato)")
    }

    private static func pump(_ seconds: TimeInterval = 0.25) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    // MARK: - Geometria

    private static func geometry() {
        group("Geometria e rilevamento")

        guard let screen = NSScreen.screens.first else {
            expect(false, "schermo disponibile")
            return
        }

        let base = screen.visibleFrame
        let halfWidth = base.width / 2
        let left = NSRect(x: base.minX, y: base.minY, width: halfWidth, height: base.height)
        let right = NSRect(x: base.midX, y: base.minY, width: halfWidth, height: base.height)

        expect(SnapDetector.detect(left)?.zone == .leftHalf, "metà sinistra riconosciuta")
        expect(SnapDetector.detect(right)?.zone == .rightHalf, "metà destra riconosciuta")

        let fullLeft = NSRect(x: screen.frame.minX, y: screen.frame.minY, width: screen.frame.width / 2, height: screen.frame.height)
        let fullRight = NSRect(x: screen.frame.midX, y: screen.frame.minY, width: screen.frame.width / 2, height: screen.frame.height)
        expect(SnapDetector.detect(fullLeft)?.zone == .leftHalf, "metà sinistra a schermo intero riconosciuta")
        expect(SnapDetector.detect(fullRight)?.zone == .rightHalf, "metà destra a schermo intero riconosciuta")

        expect(SnapDetector.detect(base.insetBy(dx: base.width * 0.15, dy: base.height * 0.1)) == nil, "finestra centrata ignorata")
        expect(SnapDetector.detect(screen.frame) == nil, "schermo intero ignorato")
        expect(SnapDetector.detect(.zero) == nil, "rettangolo nullo ignorato")

        let shortHalf = NSRect(x: base.minX, y: base.minY, width: halfWidth, height: base.height * 0.6)
        expect(SnapDetector.detect(shortHalf) == nil, "mezza larghezza ma altezza ridotta ignorata")

        let gapLeft = NSRect(x: base.minX + 20, y: base.minY, width: halfWidth - 20, height: base.height)
        let gapRight = NSRect(x: base.midX, y: base.minY, width: halfWidth - 20, height: base.height)
        expect(SnapDetector.detect(gapLeft)?.zone == .leftHalf, "snap sinistro con gap riconosciuto")
        expect(SnapDetector.detect(gapRight)?.zone == .rightHalf, "snap destro con gap riconosciuto")

        let wide = NSRect(x: base.minX, y: base.minY, width: base.width * 0.6, height: base.height)
        expect(SnapDetector.detect(wide) == nil, "larghezza 60% ignorata")

        let nearHalf = NSRect(x: base.minX, y: base.minY, width: base.width * 0.47, height: base.height)
        expect(SnapDetector.detect(nearHalf)?.zone == .leftHalf, "larghezza 47% riconosciuta")

        let roundTrip = ScreenGeometry.appKit(fromAccessibility: ScreenGeometry.accessibility(fromAppKit: left))
        expect(
            abs(roundTrip.minX - left.minX) < 0.5
                && abs(roundTrip.minY - left.minY) < 0.5
                && abs(roundTrip.width - left.width) < 0.5
                && abs(roundTrip.height - left.height) < 0.5,
            "conversione coordinate stabile"
        )

        let targetLeft = SnapDetector.oppositeHalf(of: left, zone: .leftHalf, base: base)
        expect(abs(targetLeft.minX - base.midX) < 0.5 && abs(targetLeft.width - halfWidth) < 0.5, "metà opposta da sinistra")

        let targetRight = SnapDetector.oppositeHalf(of: right, zone: .rightHalf, base: base)
        expect(abs(targetRight.minX - base.minX) < 0.5 && abs(targetRight.width - halfWidth) < 0.5, "metà opposta da destra")

        let offset = NSRect(x: base.minX, y: base.minY + 30, width: halfWidth, height: base.height - 30)
        let targetOffset = SnapDetector.oppositeHalf(of: offset, zone: .leftHalf, base: base)
        expect(abs(targetOffset.minY - offset.minY) < 0.5 && abs(targetOffset.height - offset.height) < 0.5, "metà opposta mantiene l'offset verticale")

        let quarterWidth = base.width / 2
        let quarterHeight = base.height / 2
        let topLeft = NSRect(x: base.minX, y: base.midY, width: quarterWidth, height: quarterHeight)
        let topRight = NSRect(x: base.midX, y: base.midY, width: quarterWidth, height: quarterHeight)
        let bottomLeft = NSRect(x: base.minX, y: base.minY, width: quarterWidth, height: quarterHeight)
        let bottomRight = NSRect(x: base.midX, y: base.minY, width: quarterWidth, height: quarterHeight)

        expect(SnapDetector.detect(topLeft)?.zone == .topLeft, "quarto in alto a sinistra riconosciuto")
        expect(SnapDetector.detect(topRight)?.zone == .topRight, "quarto in alto a destra riconosciuto")
        expect(SnapDetector.detect(bottomLeft)?.zone == .bottomLeft, "quarto in basso a sinistra riconosciuto")
        expect(SnapDetector.detect(bottomRight)?.zone == .bottomRight, "quarto in basso a destra riconosciuto")

        let quarters = SnapDetector.quarterRects(in: base)
        expect(quarters.count == 4, "quattro quarti calcolati")
        expect(abs((quarters[.topLeft]?.width ?? 0) - quarterWidth) < 1, "larghezza quarto corretta")

        let freeTarget = SnapDetector.target(for: .topLeft, rect: topLeft, base: base) { _ in false }
        expect(abs(freeTarget.minX - base.midX) < 1 && abs(freeTarget.minY - base.midY) < 1, "primo quarto libero scelto a destra")

        let occupiedTarget = SnapDetector.target(for: .topLeft, rect: topLeft, base: base) { candidate in
            abs(candidate.minX - topRight.minX) < 1 && abs(candidate.minY - topRight.minY) < 1
        }
        expect(abs(occupiedTarget.minX - base.minX) < 1 && abs(occupiedTarget.minY - base.minY) < 1, "se il quarto adiacente è occupato passa a quello sotto")

        if NSScreen.screens.count > 1 {
            let other = NSScreen.screens[1]
            let otherBase = other.visibleFrame
            let otherLeft = NSRect(x: otherBase.minX, y: otherBase.minY, width: otherBase.width / 2, height: otherBase.height)
            expect(SnapDetector.detect(otherLeft)?.zone == .leftHalf, "secondo schermo: metà sinistra riconosciuta")
        } else {
            skip("secondo schermo non collegato")
        }
    }

    // MARK: - Finestre

    private static func windowList() {
        group("Elenco finestre")
        let windows = WindowList.allVisibleWindows()

        guard expect(!windows.isEmpty, "finestre visibili trovate") else {
            skip("test successivi sulle finestre")
            return
        }

        expect(windows.allSatisfy { $0.frame.width >= 180 && $0.frame.height >= 120 }, "dimensioni minime rispettate")

        let myPid = ProcessInfo.processInfo.processIdentifier
        expect(windows.allSatisfy { $0.pid != myPid }, "finestre dell'app escluse")
        expect(Set(windows.map { $0.id }).count == windows.count, "nessun ID duplicato")

        let candidates = WindowList.candidates(excludingFrame: nil)
        expect(!candidates.isEmpty, "candidati per il pannello trovati")
        expect(candidates.allSatisfy { $0.pid != myPid }, "candidati senza l'app stessa")

        if let first = windows.first {
            let filtered = WindowList.candidates(excludingID: first.id, excludingPID: first.pid)
            expect(!filtered.contains { $0.id == first.id }, "la finestra agganciata è esclusa per ID")

            expect(
                !WindowList.isExcluded(
                    id: 2,
                    frame: first.frame,
                    excludingID: 1,
                    excludingFrame: nil
                ),
                "un'altra finestra sullo stesso frame non è esclusa"
            )
            expect(
                WindowList.isExcluded(
                    id: 1,
                    frame: first.frame,
                    excludingID: 1,
                    excludingFrame: nil
                ),
                "la finestra agganciata è esclusa per ID"
            )
            expect(
                WindowList.isExcluded(
                    id: 2,
                    frame: first.frame,
                    excludingID: nil,
                    excludingFrame: first.frame
                ),
                "fallback per frame quando l'ID non è disponibile"
            )
        }

        expect(WindowList.candidates(excludingFrame: nil, limit: 2).count <= 2, "limite candidati rispettato")

        if let first = windows.first {
            expect(WindowList.isOccupied(first.frame), "area occupata riconosciuta")
        }
        expect(!WindowList.isOccupied(CGRect(x: 100_000, y: 100_000, width: 500, height: 500)), "area fuori schermo non occupata")
    }

    private static func selectionModes() {
        group("Modalità di selezione finestre")

        expect(SnapSelectionMode.resolve(nil) == .windowsAssist, "Snap Assist stile Windows è il valore predefinito")
        expect(SnapSelectionMode.resolve("unknown") == .windowsAssist, "valore salvato non valido usa il valore predefinito")
        expect(
            SnapSelectionPolicy.action(mode: .ask, destinationOccupied: true, hasCandidate: true) == .showPicker,
            "modalità chiedi mostra il pannello anche se la destinazione è occupata"
        )
        expect(
            SnapSelectionPolicy.action(mode: .ask, destinationOccupied: false, hasCandidate: true) == .showPicker,
            "modalità chiedi mostra il pannello per una destinazione libera"
        )
        expect(
            SnapSelectionPolicy.action(mode: .automatic, destinationOccupied: false, hasCandidate: true) == .automaticallyPlace,
            "modalità automatica posiziona il candidato in una destinazione libera"
        )
        expect(
            SnapSelectionPolicy.action(mode: .automatic, destinationOccupied: true, hasCandidate: true) == .ignore,
            "modalità automatica non copre una destinazione occupata"
        )
        expect(
            SnapSelectionPolicy.action(mode: .windowsAssist, destinationOccupied: false, hasCandidate: true) == .showPicker,
            "Snap Assist mostra la scelta per una destinazione libera"
        )
        expect(
            SnapSelectionPolicy.action(mode: .windowsAssist, destinationOccupied: true, hasCandidate: true) == .ignore,
            "Snap Assist non interrompe per una destinazione occupata"
        )
        expect(
            SnapSelectionPolicy.action(mode: .windowsAssist, destinationOccupied: false, hasCandidate: false) == .ignore,
            "nessuna modalità mostra o sposta finestre senza candidati"
        )

        let target = CGRect(x: 400, y: 200, width: 600, height: 800)
        let occupyingWindow = VisibleWindow(id: 99, pid: 10, frame: target)
        expect(
            WindowList.isOccupied(target, windows: [occupyingWindow]),
            "occupazione calcolata dallo snapshot condiviso delle finestre"
        )
        expect(
            !WindowList.isOccupied(target, windows: []),
            "destinazione libera riconosciuta dallo snapshot condiviso"
        )

        func candidate(_ id: UInt32, _ pid: pid_t) -> WindowCandidate {
            WindowCandidate(
                id: CGWindowID(id),
                pid: pid,
                appName: "App \(pid)",
                title: "Window \(id)",
                frame: .zero,
                icon: nil
            )
        }

        let windows = [candidate(1, 10), candidate(2, 10), candidate(3, 20)]
        let ordered = WindowList.prioritize(windows, recentProcessIDs: [20, 10])
        expect(ordered.map(\.id) == [3, 1, 2], "recency orders apps while preserving their window stacking order")
    }

    // MARK: - Mission Control

    private static func systemOverlay() {
        group("Mission Control / Launchpad")

        guard let screen = NSScreen.screens.first else { return }
        let full = screen.frame
        let dockBar = NSRect(x: full.midX - 300, y: full.minY + 6, width: 600, height: 60)

        func window(_ rect: NSRect, layer: Int, pid: pid_t) -> SystemWindow {
            SystemWindow(pid: pid, layer: layer, frame: rect)
        }

        expect(
            WindowList.isSystemOverlay(windows: [window(full, layer: 20, pid: 777)], dockPid: 777, screens: [screen]),
            "overlay di Mission Control riconosciuto"
        )
        expect(
            !WindowList.isSystemOverlay(windows: [window(dockBar, layer: 20, pid: 777)], dockPid: 777, screens: [screen]),
            "barra del Dock non scambiata per overlay"
        )
        expect(
            !WindowList.isSystemOverlay(windows: [window(full, layer: 20, pid: 888)], dockPid: 777, screens: [screen]),
            "finestra a tutto schermo di un'altra app ignorata"
        )
        expect(
            !WindowList.isSystemOverlay(windows: [window(full, layer: 0, pid: 777)], dockPid: 777, screens: [screen]),
            "finestra normale di layer 0 ignorata"
        )
        expect(
            !WindowList.isSystemOverlay(windows: [], dockPid: 777, screens: [screen]),
            "nessuna finestra, nessun overlay"
        )
    }

    // MARK: - Pannello

    private static func centerControl() {
        group("Centra con Control")

        let start = Date()
        var double = ControlTapSequence()
        double.tapsRequired = 2
        expect(!double.registerTap(at: start), "prima pressione di Control non basta")
        expect(double.registerTap(at: start.addingTimeInterval(0.2)), "seconda pressione centra la finestra")

        var slow = ControlTapSequence()
        slow.tapsRequired = 2
        expect(!slow.registerTap(at: start), "prima pressione registrata")
        expect(!slow.registerTap(at: start.addingTimeInterval(1.0)), "intervallo troppo lungo non centra")

        var triple = ControlTapSequence()
        triple.tapsRequired = 3
        expect(!triple.registerTap(at: start), "triplo: prima pressione")
        expect(!triple.registerTap(at: start.addingTimeInterval(0.1)), "triplo: seconda pressione")
        expect(triple.registerTap(at: start.addingTimeInterval(0.2)), "triplo: terza pressione centra")

        let screen = NSRect(x: 0, y: 0, width: 1600, height: 1000)
        let window = NSRect(x: 100, y: 100, width: 400, height: 300)
        let centered = Centering.frame(for: window, in: screen)
        expect(abs(centered.midX - screen.midX) < 1 && abs(centered.midY - screen.midY) < 1, "finestra centrata nel monitor")
        expect(abs(centered.width - window.width) < 1 && abs(centered.height - window.height) < 1, "dimensione invariata se entra nello schermo")

        let big = Centering.frame(
            for: NSRect(x: 0, y: 0, width: 2200, height: 1400),
            in: screen
        )
        expect(abs(big.width - screen.width) < 1 && abs(big.height - screen.height) < 1, "finestra più grande ridotta allo schermo")
    }

    private static func edgeSnap() {
        group("Aggancio trascinando sul bordo")

        guard let screen = NSScreen.screens.first else { return }
        let screens = [screen]
        let frame = screen.frame
        let visible = screen.visibleFrame

        func zone(_ x: CGFloat, _ y: CGFloat) -> EdgeSnapZone? {
            EdgeSnapGeometry.zone(for: NSPoint(x: x, y: y), screen: screen, screens: screens)
        }

        expect(zone(frame.minX + 1, frame.midY) == .half(.leftHalf), "bordo sinistro = metà sinistra")
        expect(zone(frame.minX + 12, frame.midY) == .half(.leftHalf), "vicino al bordo sinistro basta")
        expect(zone(frame.maxX - 1, frame.midY) == .half(.rightHalf), "bordo destro = metà destra")
        expect(zone(frame.midX, frame.midY) == nil, "centro dello schermo ignorato")
        expect(zone(frame.minX + 60, frame.midY) == nil, "lontano dal bordo ignorato")
        expect(zone(frame.minX + 1, visible.maxY - 5) == .quarter(.topLeft), "angolo in alto a sinistra = quarto")
        expect(zone(frame.maxX - 1, visible.minY + 5) == .quarter(.bottomRight), "angolo in basso a destra = quarto")
        expect(zone(frame.midX, frame.maxY - 1) == .fill, "bordo superiore = tutto schermo")

        let left = EdgeSnapZone.half(.leftHalf).rect(in: visible)
        expect(abs(left.minX - visible.minX) < 1 && abs(left.width - visible.width / 2) < 1
            && abs(left.height - visible.height) < 1, "rettangolo metà sinistra")
        let quarter = EdgeSnapZone.quarter(.topRight).rect(in: visible)
        expect(abs(quarter.maxX - visible.maxX) < 1 && abs(quarter.maxY - visible.maxY) < 1, "rettangolo quarto in alto a destra")

        let restored = EdgeSnapGeometry.unsnappedFrame(
            current: CGRect(x: 0, y: 25, width: 720, height: 850),
            original: CGSize(width: 400, height: 300),
            mouseX: 360
        )
        expect(abs(restored.width - 400) < 1 && abs(restored.height - 300) < 1, "sgancio ripristina la dimensione")
        expect(abs(restored.midX - 360) < 1, "sgancio mantiene il puntatore sulla barra del titolo")

        // Memoria della dimensione prima dell'aggancio (elementi AX finti).
        let memory = SnapMemory()
        let windowA = AXUIElementCreateApplication(1)
        let windowB = AXUIElementCreateApplication(2)
        let half = CGRect(x: 0, y: 25, width: 720, height: 850)
        let original = CGSize(width: 900, height: 600)

        memory.remember(window: windowA, snapped: half, originalSize: original)
        expect(memory.takeOriginalSize(for: windowA, currentSize: half.size) == original, "sgancio: torna alla dimensione di prima")
        expect(memory.takeOriginalSize(for: windowA, currentSize: half.size) == nil, "sgancio: la memoria si consuma")

        memory.remember(window: windowA, snapped: half, originalSize: original)
        memory.remember(window: windowA, snapped: CGRect(x: 0, y: 25, width: 720, height: 425), originalSize: half.size)
        expect(memory.takeOriginalSize(for: windowA, currentSize: CGSize(width: 720, height: 425)) == original,
               "da metà a quarto: conserva la dimensione originale")

        memory.remember(window: windowA, snapped: half, originalSize: original)
        expect(memory.takeOriginalSize(for: windowA, currentSize: CGSize(width: 500, height: 850)) == nil,
               "ridimensionata a mano: nessun ripristino")

        memory.remember(window: windowA, snapped: half, originalSize: original)
        expect(memory.takeOriginalSize(for: windowA, currentSize: CGSize(width: 712, height: 840)) == original,
               "app che arrotondano la dimensione: ripristino comunque")

        memory.remember(window: windowB, snapped: half, originalSize: half.size)
        expect(memory.takeOriginalSize(for: windowB, currentSize: half.size) == nil, "già della dimensione dell'aggancio: niente da fare")
    }

    private static func layouts() {
        group("Layout e zone")

        guard let screen = NSScreen.screens.first else { return }
        let halves = ZoneLayout.presets[0]

        let rects = halves.rects(in: screen)
        let base = screen.visibleFrame
        expect(rects.count == 2, "layout a due colonne ha due zone")
        if rects.count == 2 {
            expect(abs(rects[0].minX - base.minX) < 1 && abs(rects[0].maxX - base.midX) < 1, "prima zona = metà sinistra")
            expect(abs(rects[1].minX - base.midX) < 1 && abs(rects[1].maxX - base.maxX) < 1, "seconda zona = metà destra")
        }

        expect(halves.zoneIndex(at: NSPoint(x: base.minX + 20, y: base.midY), in: screen) == 0, "hit test sulla zona sinistra")
        expect(halves.zoneIndex(at: NSPoint(x: base.maxX - 20, y: base.midY), in: screen) == 1, "hit test sulla zona destra")

        let grid = ZoneLayout.grid(columns: 2, rows: 3)
        expect(grid.zones.count == 6, "griglia 2×3 ha sei zone")
        let area = grid.zones.reduce(CGFloat.zero) { $0 + $1.width * $1.height }
        expect(abs(area - 1) < 0.0001, "le zone coprono tutta l'area")
        expect(grid.zones.allSatisfy { $0.minX >= 0 && $0.maxX <= 1 && $0.minY >= 0 && $0.maxY <= 1 }, "zone dentro i limiti normalizzati")

        expect(ZoneLayout.presets.allSatisfy { !$0.zones.isEmpty }, "tutti i preset hanno zone")
        expect(ZoneLayout.presets.count >= 6, "almeno sei preset disponibili")

        let data = try? JSONEncoder().encode(halves)
        let decoded = data.flatMap { try? JSONDecoder().decode(ZoneLayout.self, from: $0) }
        expect(decoded == halves, "layout serializzabile e rileggibile")

        let mainStack = ZoneLayout.presets.first { $0.name == "Main + stack" }
        expect(mainStack?.zones.count == 3, "preset main + stack ha tre zone")
        if let mainStack {
            let mapped = mainStack.rects(in: screen)
            expect(abs(mapped[0].width - base.width * 2 / 3) < 1, "zona principale larga due terzi")
        }

        let custom = ZoneLayout.custom(columns: [0.25, 0.75], rows: [0.4, 0.6])
        expect(custom.zones.count == 4, "griglia custom ha quattro celle")
        expect(abs(custom.zones[1].width - 0.75) < 0.001, "larghezza colonna personalizzata")
        expect(abs(custom.zones[2].height - 0.6) < 0.001, "altezza riga personalizzata")

        let components = custom.gridComponents()
        expect(components != nil, "griglia custom ricostruibile")
        if let components {
            expect(abs(components.columns[0] - 0.25) < 0.001, "colonne ricostruite")
            expect(abs(components.rows[1] - 0.6) < 0.001, "righe ricostruite")
        }

        if let mainStack {
            expect(mainStack.gridComponents() == nil, "layout asimmetrico non è una griglia")
        }

        let centerSides = ZoneLayout.presets.first { $0.name == "Center + sides" }
        expect(centerSides?.zones.count == 3, "preset centro + lati ha tre zone")
        if let centerSides {
            let mapped = centerSides.rects(in: screen)
            expect(abs(mapped[1].width - base.width * 0.6) < 1, "zona centrale larga il 60%")
            expect(abs(mapped[0].width - base.width * 0.2) < 1, "zona laterale larga il 20%")
        }

        let free = ZoneLayout(name: "Free", zones: [
            CGRect(x: 0, y: 0, width: 0.5, height: 0.7),
            CGRect(x: 0.5, y: 0, width: 0.5, height: 1)
        ])
        expect(free.zones.count == 2, "layout libero accetta zone arbitrarie")
        expect(free.zoneIndex(at: NSPoint(x: base.minX + 10, y: base.maxY - 10), in: screen) == 0, "hit test su zona libera in alto a sinistra")
        expect(free.zoneIndex(at: NSPoint(x: base.maxX - 10, y: base.minY + 10), in: screen) == 1, "hit test su zona libera in basso a destra")
    }

    private static func picker() {
        group("Pannello di scelta")

        guard let screen = NSScreen.screens.first else { return }
        let base = screen.visibleFrame
        let snapped = NSRect(x: base.minX, y: base.minY, width: base.width / 2, height: base.height)
        let target = NSRect(x: base.midX, y: base.minY, width: base.width / 2, height: base.height)

        let items = (0..<5).map { index in
            WindowCandidate(
                id: CGWindowID(index + 1),
                pid: pid_t(1000 + index),
                appName: "App \(index)",
                title: "Finestra \(index)",
                frame: .zero,
                icon: nil
            )
        }
        let view = PickerView(frame: NSRect(x: 0, y: 0, width: 900, height: 900), items: items, note: "test")
        view.layoutSubtreeIfNeeded()
        let cards = view.subviews.compactMap { $0 as? CardView }

        expect(cards.count == items.count, "una scheda per ogni finestra")
        expect(cards.allSatisfy { $0.frame.width > 100 && $0.frame.height > 80 }, "schede con dimensioni sensate")
        expect(cards.allSatisfy { view.bounds.contains($0.frame) }, "schede dentro il pannello")

        let controller = PickerController()
        let event = SnapEvent(
            pid: 0,
            windowID: nil,
            window: AXUIElementCreateSystemWide(),
            frame: snapped,
            zone: .leftHalf,
            screen: screen,
            target: target,
            targetOccupied: false
        )
        let shown = controller.present(for: event, thumbnails: false)
        guard expect(shown, "pannello mostrato") else { return }
        pump(0.4)

        let visiblePanels = NSApp.windows.filter { $0.level == .statusBar && $0.isVisible }
        expect(visiblePanels.count == 1, "un solo pannello visibile")

        if let panel = visiblePanels.first {
            expect(
                abs(panel.frame.minX - target.minX) < 2
                    && abs(panel.frame.width - target.width) < 2
                    && abs(panel.frame.minY - target.minY) < 2,
                "pannello nella metà opposta"
            )
            expect(panel.styleMask.contains(.nonactivatingPanel), "pannello non attivante")
        }

        controller.dismiss()
        pump(0.5)
        expect(!NSApp.windows.contains { $0.level == .statusBar && $0.isVisible }, "pannello chiuso dopo l'annullamento")
    }

    // MARK: - Barra

    private static func divider() {
        group("Barra tra finestre")

        guard let screen = NSScreen.screens.first else { return }
        let base = screen.visibleFrame
        let left = NSRect(x: base.minX, y: base.minY, width: base.width / 2, height: base.height)
        let right = NSRect(x: base.midX, y: base.minY, width: base.width / 2, height: base.height)

        func placed(_ rect: NSRect, id: CGWindowID, pid: pid_t) -> DividerGeometry.PlacedWindow {
            DividerGeometry.PlacedWindow(id: id, pid: pid, rect: rect)
        }

        let leftWindow = placed(left, id: 11, pid: 1001)
        let rightWindow = placed(right, id: 12, pid: 1002)
        let pairs = DividerGeometry.detectPairs(windows: [leftWindow, rightWindow], screens: [screen])
        let pair = pairs.first

        expect(pair != nil, "coppia affiancata rilevata")
        if let pair {
            expect(pair.orientation == .vertical, "coppia orizzontale usa barra verticale")

            let rect = DividerGeometry.dividerRect(for: pair)
            expect(abs(rect.midX - base.midX) < 1, "barra al centro esatto")
            expect(abs(rect.height - base.height) < 1, "barra alta come le finestre")
            expect(abs(rect.width - 14) < 0.5, "larghezza barra corretta")

            let nearPointer = NSPoint(x: base.midX + 4, y: base.midY)
            expect(
                DividerGeometry.shouldReveal(pair: pair, mouse: nearPointer),
                "barra visibile col puntatore vicino"
            )
            let farPointer = NSPoint(x: base.midX + 200, y: base.midY)
            expect(
                !DividerGeometry.shouldReveal(pair: pair, mouse: farPointer),
                "barra nascosta col puntatore lontano"
            )

            let fullCover = placed(base, id: 1, pid: 900)
            expect(
                DividerGeometry.isCovered(pair: pair, windows: [fullCover, leftWindow, rightWindow]),
                "barra coperta da una finestra davanti"
            )
            expect(
                !DividerGeometry.isCovered(pair: pair, windows: [leftWindow, rightWindow, fullCover]),
                "finestra dietro alla coppia non copre la barra"
            )
            let smallWindow = placed(
                NSRect(x: base.minX + 40, y: base.maxY - 90, width: 120, height: 60),
                id: 2,
                pid: 901
            )
            expect(
                !DividerGeometry.isCovered(pair: pair, windows: [smallWindow, leftWindow, rightWindow]),
                "finestra davanti ma lontana dal confine non copre la barra"
            )

            let frames = DividerGeometry.splitFrames(for: pair, at: base.minX + base.width * 0.7)
            expect(frames != nil, "calcolo della divisione disponibile")
            if let frames {
                expect(abs(frames.first.maxX - frames.second.minX) < 0.5, "divisione senza buchi")
                expect(abs(frames.first.width + frames.second.width - base.width) < 0.5, "larghezze sommate al totale")
            }
            let clampedLow = DividerGeometry.splitFrames(for: pair, at: base.minX + 10)
            expect(clampedLow != nil && clampedLow!.first.width >= 120, "larghezza minima a sinistra")
            let clampedHigh = DividerGeometry.splitFrames(for: pair, at: base.maxX - 10)
            expect(clampedHigh != nil && clampedHigh!.second.width >= 120, "larghezza minima a destra")
        }

        let gap = 10.0
        let withGap = [
            placed(NSRect(x: base.minX + gap / 2, y: base.minY, width: base.width / 2 - gap / 2, height: base.height), id: 21, pid: 2001),
            placed(NSRect(x: base.midX + gap / 2, y: base.minY, width: base.width / 2 - gap / 2, height: base.height), id: 22, pid: 2002)
        ]
        expect(DividerGeometry.detectPairs(windows: withGap, screens: [screen]).count == 1, "coppia con gap rilevata")

        let split = [
            placed(NSRect(x: base.minX, y: base.minY, width: base.width * 0.6, height: base.height), id: 31, pid: 3001),
            placed(NSRect(x: base.minX + base.width * 0.6, y: base.minY, width: base.width * 0.4, height: base.height), id: 32, pid: 3002)
        ]
        expect(DividerGeometry.detectPairs(windows: split, screens: [screen]).count == 1, "coppia 60/40 rilevata")

        let differentHeights = [
            placed(left, id: 41, pid: 4001),
            placed(NSRect(x: base.midX, y: base.minY, width: base.width / 2, height: base.height * 0.6), id: 42, pid: 4002)
        ]
        expect(DividerGeometry.detectPairs(windows: differentHeights, screens: [screen]).isEmpty, "altezze diverse ignorate")

        expect(
            DividerGeometry.detectPairs(windows: [placed(left, id: 51, pid: 5001)], screens: [screen]).isEmpty,
            "finestra singola ignorata"
        )

        let sameSide = [
            placed(left, id: 61, pid: 6001),
            placed(NSRect(x: base.minX + 40, y: base.minY, width: base.width / 2, height: base.height), id: 62, pid: 6002)
        ]
        expect(DividerGeometry.detectPairs(windows: sameSide, screens: [screen]).isEmpty, "due finestre sullo stesso lato ignorate")

        // Finestre impilate: barra orizzontale.
        let top = NSRect(x: base.minX, y: base.midY, width: base.width, height: base.height / 2)
        let bottom = NSRect(x: base.minX, y: base.minY, width: base.width, height: base.height / 2)
        let stacked = [
            placed(top, id: 71, pid: 7001),
            placed(bottom, id: 72, pid: 7002)
        ]
        let horizontalPairs = DividerGeometry.detectPairs(windows: stacked, screens: [screen])
        expect(horizontalPairs.first?.orientation == .horizontal, "finestre impilate usano barra orizzontale")
        if let horizontal = horizontalPairs.first {
            let rect = DividerGeometry.dividerRect(for: horizontal)
            expect(abs(rect.midY - base.midY) < 1, "barra orizzontale al centro")
            expect(abs(rect.width - base.width) < 1, "barra orizzontale larga come le finestre")

            let frames = DividerGeometry.splitFrames(for: horizontal, at: base.midY - 40)
            expect(frames != nil, "divisione verticale calcolata")
            if let frames {
                expect(abs(frames.first.height + frames.second.height - base.height) < 0.5, "altezze sommate al totale")
            }
        }

        // Quattro quarti: due barre verticali e due orizzontali.
        let quarterWidth = base.width / 2
        let quarterHeight = base.height / 2
        let quarters = [
            placed(NSRect(x: base.minX, y: base.midY, width: quarterWidth, height: quarterHeight), id: 81, pid: 8001),
            placed(NSRect(x: base.midX, y: base.midY, width: quarterWidth, height: quarterHeight), id: 82, pid: 8002),
            placed(NSRect(x: base.minX, y: base.minY, width: quarterWidth, height: quarterHeight), id: 83, pid: 8003),
            placed(NSRect(x: base.midX, y: base.minY, width: quarterWidth, height: quarterHeight), id: 84, pid: 8004)
        ]
        let quarterPairs = DividerGeometry.detectPairs(windows: quarters, screens: [screen])
        expect(quarterPairs.count == 4, "quattro quarti producono quattro barre")
        expect(quarterPairs.contains { $0.orientation == .vertical }, "barre verticali tra quarti affiancati")
        expect(quarterPairs.contains { $0.orientation == .horizontal }, "barre orizzontali tra quarti impilati")
    }

    // MARK: - Icona nella barra dei menu

    private static func menuBarIcon() {
        group("Icona nella barra dei menu")

        let title = L10n.t("settings.menuBarIcon")
        expect(title != "settings.menuBarIcon", "testo dell'opzione localizzato")

        let settings = PermissionsWindowController()
        func findSwitch(in view: NSView) -> NSSwitch? {
            if let row = view as? NSStackView,
               row.arrangedSubviews.contains(where: { ($0 as? NSTextField)?.stringValue == title }) {
                return row.arrangedSubviews.compactMap { $0 as? NSSwitch }.first
            }
            for sub in view.subviews {
                if let found = findSwitch(in: sub) { return found }
            }
            return nil
        }
        guard let content = settings.window?.contentView,
              let toggle = findSwitch(in: content) else {
            expect(false, "interruttore presente nelle impostazioni")
            return
        }
        expect(true, "interruttore presente nelle impostazioni")

        func configure(_ visible: Bool) {
            settings.configure(
                suggest: true, previews: true, divider: true, edgeSnap: true,
                login: false, menuBarIcon: visible, centerTaps: 2, selectionMode: .ask
            )
        }
        configure(false)
        expect(toggle.state == .off, "configure(false) spegne l'interruttore")
        configure(true)
        expect(toggle.state == .on, "configure(true) accende l'interruttore")

        var received: Bool?
        settings.onMenuBarIconChanged = { received = $0 }
        toggle.performClick(nil)
        expect(received == false, "spegnere l'interruttore notifica false")
        toggle.performClick(nil)
        expect(received == true, "riaccenderlo notifica true")

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.isVisible = false
        expect(!item.isVisible, "l'icona di stato si può nascondere")
        item.isVisible = true
        expect(item.isVisible, "l'icona di stato si può mostrare di nuovo")
        NSStatusBar.system.removeStatusItem(item)
    }

    // MARK: - Accessibilità

    private static func accessibility() {
        group("Accessibilità (integrazione reale)")

        guard AX.isTrusted else {
            skip("permesso Accessibilità non concesso")
            skip("lettura finestra in primo piano")
            skip("spostamento e ripristino finestra")
            return
        }
        expect(true, "permesso Accessibilità concesso")

        guard let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              let focused = AX.focusedWindowWithFrame(pid: app.processIdentifier) else {
            skip("lettura finestra in primo piano")
            skip("spostamento e ripristino finestra")
            return
        }

        let window = focused.window
        let frame = focused.frame
        expect(frame.width > 0 && frame.height > 0, "frame della finestra in primo piano")
        expect(AX.window(pid: app.processIdentifier, matching: frame) != nil, "finestra ritrovata per frame")

        guard let screen = NSScreen.screens.first else { return }
        let base = screen.visibleFrame
        let target = ScreenGeometry.accessibility(fromAppKit: NSRect(
            x: base.minX,
            y: base.minY,
            width: base.width / 2,
            height: base.height
        ))

        AX.setFrame(window, target)
        pump(0.25)
        let moved = AX.frame(window) ?? .zero
        expect(abs(moved.minX - target.minX) < 60 && abs(moved.width - target.width) < 80, "finestra spostata a metà sinistra")

        AX.setFrame(window, frame)
        pump(0.25)
        let restored = AX.frame(window) ?? .zero
        expect(abs(restored.minX - frame.minX) < 60 && abs(restored.width - frame.width) < 80, "finestra ripristinata")
    }
}

final class TestRunner: NSObject, NSApplicationDelegate {
    var exitCode: Int32 = 1

    func applicationDidFinishLaunching(_ notification: Notification) {
        exitCode = FunctionalTests.run()
        fflush(stdout)
        exit(exitCode)
    }
}
