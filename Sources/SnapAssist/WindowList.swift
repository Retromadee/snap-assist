import AppKit
import CoreGraphics

struct WindowCandidate {
    let id: CGWindowID
    let pid: pid_t
    let appName: String
    let title: String
    /// Frame in coordinate CoreGraphics / Accessibility (origine in alto a sinistra).
    let frame: CGRect
    let icon: NSImage?

    var displayName: String {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.isEmpty ? appName : "\(appName) · \(clean)"
    }
}

/// Finestra visibile ridotta all'essenziale, usata per rilevare le coppie
/// affiancate.
struct VisibleWindow {
    let id: CGWindowID
    let pid: pid_t
    let frame: CGRect
}

/// Finestra di sistema (Dock) usata per capire se è attivo Mission Control.
struct SystemWindow {
    let pid: pid_t
    let layer: Int
    let frame: CGRect
}

/// Una sola lettura dell'elenco finestre con tutto ciò che serve alla barra:
/// finestre normali, stato di Mission Control e posizione del Dock.
struct WindowSnapshot {
    let visible: [VisibleWindow]
    let systemOverlayActive: Bool
    let dockFrames: [CGRect]

    func intersectsDock(_ rect: CGRect) -> Bool {
        dockFrames.contains { $0.intersects(rect) }
    }
}

enum WindowList {
    private static var cachedDock: NSRunningApplication?

    /// PID del Dock, ricordato tra una chiamata e l'altra (cercarlo ogni volta
    /// tra le app in esecuzione costa più della lettura stessa).
    static var dockPid: pid_t? {
        if let cachedDock, !cachedDock.isTerminated {
            return cachedDock.processIdentifier
        }
        cachedDock = NSRunningApplication
            .runningApplications(withBundleIdentifier: "com.apple.dock")
            .first
        return cachedDock?.processIdentifier
    }

    static func snapshot(limit: Int = 80) -> WindowSnapshot {
        guard let raw = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return WindowSnapshot(visible: [], systemOverlayActive: false, dockFrames: [])
        }

        let myPid = ProcessInfo.processInfo.processIdentifier
        let dock = dockPid
        var visible: [VisibleWindow] = []
        var systemWindows: [SystemWindow] = []
        var dockFrames: [CGRect] = []

        for info in raw {
            guard let pid = number(info[kCGWindowOwnerPID as String])?.int32Value,
                  let layer = number(info[kCGWindowLayer as String])?.intValue,
                  let frame = bounds(from: info) else { continue }

            if let dock, pid == dock {
                dockFrames.append(frame)
                if layer >= 18 {
                    systemWindows.append(SystemWindow(pid: pid, layer: layer, frame: frame))
                }
                continue
            }

            guard visible.count < limit, layer == 0, pid != myPid else { continue }
            guard let alpha = number(info[kCGWindowAlpha as String])?.doubleValue, alpha > 0.05 else { continue }
            guard let id = number(info[kCGWindowNumber as String])?.uint32Value else { continue }
            guard frame.width >= 180, frame.height >= 120 else { continue }
            visible.append(VisibleWindow(id: id, pid: pid, frame: frame))
        }

        let overlay = dock.map {
            isSystemOverlay(windows: systemWindows, dockPid: $0, screens: NSScreen.screens)
        } ?? false
        return WindowSnapshot(visible: visible, systemOverlayActive: overlay, dockFrames: dockFrames)
    }

    /// Mission Control, Exposé e Launchpad sono disegnati dal Dock con una
    /// finestra a tutto schermo sopra a tutto. In quel caso il pannello di
    /// scelta non deve comparire (né restare aperto).
    static func isSystemOverlay(windows: [SystemWindow], dockPid: pid_t, screens: [NSScreen]) -> Bool {
        for window in windows {
            guard window.pid == dockPid, window.layer >= 18 else { continue }
            let coversScreen = screens.contains { screen in
                window.frame.width >= screen.frame.width * 0.8
                    && window.frame.height >= screen.frame.height * 0.8
            }
            if coversScreen { return true }
        }
        return false
    }

    static func isSystemOverlayActive() -> Bool {
        guard let raw = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else { return false }

        guard let dockPid else { return false }

        var windows: [SystemWindow] = []
        for info in raw {
            guard let layer = number(info[kCGWindowLayer as String])?.intValue, layer >= 18 else { continue }
            guard let pid = number(info[kCGWindowOwnerPID as String])?.int32Value, pid == dockPid else { continue }
            guard let frame = bounds(from: info) else { continue }
            windows.append(SystemWindow(pid: pid, layer: layer, frame: frame))
        }

        return isSystemOverlay(windows: windows, dockPid: dockPid, screens: NSScreen.screens)
    }

    /// True se il rettangolo (coordinate CG) interseca il Dock: la barra non
    /// deve disegnarsi sopra il Dock.
    static func intersectsDock(_ rect: CGRect) -> Bool {
        guard let raw = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly],
            kCGNullWindowID
        ) as? [[String: Any]] else { return false }

        guard let dockPid else { return false }

        for info in raw {
            guard let pid = number(info[kCGWindowOwnerPID as String])?.int32Value, pid == dockPid else { continue }
            guard let frame = bounds(from: info) else { continue }
            if frame.intersects(rect) { return true }
        }
        return false
    }

    /// Tutte le finestre visibili normali, dalla più in primo piano alla più
    /// indietro. Usata dalla barra di ridimensionamento.
    static func allVisibleWindows(limit: Int = 80) -> [VisibleWindow] {
        guard let raw = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else { return [] }

        let myPid = ProcessInfo.processInfo.processIdentifier
        var result: [VisibleWindow] = []

        for info in raw {
            if result.count >= limit { break }
            guard let layer = number(info[kCGWindowLayer as String])?.intValue, layer == 0 else { continue }
            guard let alpha = number(info[kCGWindowAlpha as String])?.doubleValue, alpha > 0.05 else { continue }
            guard let pid = number(info[kCGWindowOwnerPID as String])?.int32Value, pid != myPid else { continue }
            guard let id = number(info[kCGWindowNumber as String])?.uint32Value else { continue }
            guard let frame = bounds(from: info) else { continue }
            guard frame.width >= 180, frame.height >= 120 else { continue }

            result.append(VisibleWindow(id: id, pid: pid, frame: frame))
        }

        return result
    }

    static func isOccupied(
        _ rect: CGRect,
        windows: [VisibleWindow],
        tolerance: CGFloat = 26
    ) -> Bool {
        windows.contains { window in
            occupies(window.frame, rect: rect, tolerance: tolerance)
        }
    }

    /// Finestre visibili ordinate per attivazione recente dell'app; l'ordine
    /// davanti-dietro resta il criterio per le finestre della stessa app.
    /// Esclude l'app stessa e la finestra agganciata, preferendo il suo ID.
    static func candidates(
        excludingID: CGWindowID? = nil,
        excludingPID: pid_t? = nil,
        excludingFrame: CGRect? = nil,
        limit: Int = 9,
        recentProcessIDs: [pid_t] = []
    ) -> [WindowCandidate] {
        let maximum = max(0, limit)
        guard maximum > 0 else { return [] }
        guard let raw = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else { return [] }

        let myPid = ProcessInfo.processInfo.processIdentifier
        var seen = Set<CGWindowID>()
        var records: [(zOrder: Int, id: CGWindowID, pid: pid_t, frame: CGRect, title: String)] = []
        var excludedFrameFallback = false

        for (zOrder, info) in raw.enumerated() {
            guard let layer = number(info[kCGWindowLayer as String])?.intValue, layer == 0 else { continue }
            guard let alpha = number(info[kCGWindowAlpha as String])?.doubleValue, alpha > 0.05 else { continue }
            guard let pid = number(info[kCGWindowOwnerPID as String])?.int32Value, pid != myPid else { continue }
            guard let id = number(info[kCGWindowNumber as String])?.uint32Value else { continue }
            guard let frame = bounds(from: info) else { continue }
            guard frame.width >= 180, frame.height >= 120 else { continue }

            if let excludingID {
                if id == excludingID { continue }
            } else if let excludingFrame, !excludedFrameFallback,
                      excludingPID == nil || pid == excludingPID,
                      isExcluded(
                        id: id,
                        frame: frame,
                        excludingID: nil,
                        excludingFrame: excludingFrame
                      ) {
                excludedFrameFallback = true
                continue
            }

            guard seen.insert(id).inserted else { continue }

            records.append((
                zOrder: zOrder,
                id: id,
                pid: pid,
                frame: frame,
                title: (info[kCGWindowName as String] as? String) ?? ""
            ))
        }

        let recency = Dictionary(
            recentProcessIDs.enumerated().map { ($0.element, $0.offset) },
            uniquingKeysWith: { first, _ in first }
        )
        let ordered = records.sorted { lhs, rhs in
            let leftRank = recency[lhs.pid] ?? Int.max
            let rightRank = recency[rhs.pid] ?? Int.max
            if leftRank != rightRank { return leftRank < rightRank }
            return lhs.zOrder < rhs.zOrder
        }

        var appCache: [pid_t: (name: String, icon: NSImage?)] = [:]
        var candidates: [WindowCandidate] = []
        candidates.reserveCapacity(maximum)
        for record in ordered {
            guard let app = appInfo(pid: record.pid, cache: &appCache) else { continue }
            candidates.append(WindowCandidate(
                id: record.id,
                pid: record.pid,
                appName: app.name,
                title: record.title,
                frame: record.frame,
                icon: app.icon
            ))
            if candidates.count >= maximum { break }
        }
        return candidates
    }

    private static func number(_ value: Any?) -> NSNumber? {
        value as? NSNumber
    }

    static func isExcluded(
        id: CGWindowID,
        frame: CGRect,
        excludingID: CGWindowID?,
        excludingFrame: CGRect?
    ) -> Bool {
        if let excludingID, id == excludingID { return true }
        if let excludingFrame {
            let distance = abs(frame.minX - excludingFrame.minX)
                + abs(frame.minY - excludingFrame.minY)
                + abs(frame.width - excludingFrame.width)
                + abs(frame.height - excludingFrame.height)
            if distance < 40 { return true }
        }
        return false
    }

    private static func bounds(from info: [String: Any]) -> CGRect? {
        guard let dict = info[kCGWindowBounds as String] as? NSDictionary,
              let x = number(dict["X"])?.doubleValue,
              let y = number(dict["Y"])?.doubleValue,
              let width = number(dict["Width"])?.doubleValue,
              let height = number(dict["Height"])?.doubleValue else { return nil }
        return CGRect(x: x, y: y, width: width, height: height)
    }

    private static func appInfo(
        pid: pid_t,
        cache: inout [pid_t: (name: String, icon: NSImage?)]
    ) -> (name: String, icon: NSImage?)? {
        if let cached = cache[pid] { return cached }
        guard let app = NSRunningApplication(processIdentifier: pid),
              app.activationPolicy != .prohibited else { return nil }
        let info = (app.localizedName ?? "App", app.icon)
        cache[pid] = info
        return info
    }

    /// True se una finestra occupa già l'area indicata (cioè è agganciata lì).
    /// Serve a non proporre il pannello su una metà già piena.
    static func isOccupied(_ rect: CGRect, tolerance: CGFloat = 26) -> Bool {
        guard let raw = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else { return false }

        let myPid = ProcessInfo.processInfo.processIdentifier
        for info in raw {
            guard let layer = number(info[kCGWindowLayer as String])?.intValue, layer == 0 else { continue }
            guard let alpha = number(info[kCGWindowAlpha as String])?.doubleValue, alpha > 0.05 else { continue }
            guard let pid = number(info[kCGWindowOwnerPID as String])?.int32Value, pid != myPid else { continue }
            guard let frame = bounds(from: info) else { continue }

            if occupies(frame, rect: rect, tolerance: tolerance) { return true }
        }
        return false
    }

    static func prioritize(
        _ candidates: [WindowCandidate],
        recentProcessIDs: [pid_t]
    ) -> [WindowCandidate] {
        let recency = Dictionary(
            recentProcessIDs.enumerated().map { ($0.element, $0.offset) },
            uniquingKeysWith: { first, _ in first }
        )
        return candidates.enumerated()
            .sorted { lhs, rhs in
                let leftRank = recency[lhs.element.pid] ?? Int.max
                let rightRank = recency[rhs.element.pid] ?? Int.max
                if leftRank != rightRank { return leftRank < rightRank }
                return lhs.offset < rhs.offset
            }
            .map(\.element)
    }

    private static func occupies(_ frame: CGRect, rect: CGRect, tolerance: CGFloat) -> Bool {
        let horizontal = abs(frame.minX - rect.minX) <= max(tolerance, rect.width * 0.06)
            && abs(frame.width - rect.width) <= max(tolerance, rect.width * 0.06)
        let vertical = abs(frame.minY - rect.minY) <= max(tolerance, rect.height * 0.06)
            && abs(frame.height - rect.height) <= max(tolerance, rect.height * 0.06)
        return horizontal && vertical
    }
}

final class WindowActivationHistory {
    private let notificationCenter = NSWorkspace.shared.notificationCenter
    private var observer: NSObjectProtocol?
    private var processIDs: [pid_t] = []
    private let maximumHistory = 32

    var recentProcessIDs: [pid_t] {
        processIDs
    }

    func start() {
        stop()
        observer = notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
                return
            }
            self?.record(app.processIdentifier)
        }
    }

    func stop() {
        if let observer {
            notificationCenter.removeObserver(observer)
            self.observer = nil
        }
    }

    private func record(_ pid: pid_t) {
        processIDs.removeAll { $0 == pid }
        processIDs.insert(pid, at: 0)
        if processIDs.count > maximumHistory {
            processIDs.removeLast(processIDs.count - maximumHistory)
        }
    }
}
