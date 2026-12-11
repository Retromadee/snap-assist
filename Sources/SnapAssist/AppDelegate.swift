import AppKit
import ApplicationServices
import CoreGraphics

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let monitor = SnapMonitor()
    private let picker = PickerController()
    private let divider = DividerController()
    private let zones = ZoneDragController()
    private let edgeSnap = EdgeSnapController()
    private let centerWindow = CenterWindowController()
    private let permissions = PermissionsWindowController()
    private let activationHistory = WindowActivationHistory()
    private var layoutEditor: LayoutEditorWindowController?

    private var statusItem: NSStatusItem?
    private var enabledItem: NSMenuItem?
    private var thumbnailsItem: NSMenuItem?
    private var dividerItem: NSMenuItem?
    private var accessibilityItem: NSMenuItem?
    private var screenItem: NSMenuItem?
    private var updateItem: NSMenuItem?
    private var updateSeparator: NSMenuItem?
    private var trustTimer: Timer?
    private var askedScreenRecording = false

    // MARK: - Preferenze

    private var enabled: Bool {
        get { UserDefaults.standard.object(forKey: "enabled") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "enabled") }
    }

    private var thumbnailsEnabled: Bool {
        get { UserDefaults.standard.object(forKey: "thumbnails") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "thumbnails") }
    }

    private var dividerEnabled: Bool {
        get { UserDefaults.standard.object(forKey: "divider") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "divider") }
    }

    private var edgeSnapEnabled: Bool {
        get { UserDefaults.standard.object(forKey: "edgeSnap") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "edgeSnap") }
    }

    /// Icona nella barra dei menu. Se nascosta, riaprire l'app (Finder,
    /// Spotlight, Launchpad) mostra le impostazioni.
    private var showMenuBarIcon: Bool {
        get { UserDefaults.standard.object(forKey: "showMenuBarIcon") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "showMenuBarIcon") }
    }

    private var centerTaps: Int {
        get { UserDefaults.standard.object(forKey: "centerTaps") as? Int ?? 2 }
        set { UserDefaults.standard.set(newValue, forKey: "centerTaps") }
    }

    private var snapSelectionMode: SnapSelectionMode {
        get { SnapSelectionMode.resolve(UserDefaults.standard.string(forKey: "snapSelectionMode")) }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "snapSelectionMode") }
    }

    // MARK: - Avvio

    func applicationDidFinishLaunching(_ notification: Notification) {
        if showMenuBarIcon { setupStatusItem() }
        setupCallbacks()
        activationHistory.start()

        monitor.isEnabled = enabled
        monitor.start()
        divider.isEnabled = dividerEnabled
        divider.start()
        zones.start()
        edgeSnap.isEnabled = edgeSnapEnabled
        edgeSnap.start()
        centerWindow.tapsRequired = max(2, centerTaps)
        centerWindow.isEnabled = centerTaps > 0
        centerWindow.onCentered = { [weak self] pid, window in
            guard let self else { return }
            self.monitor.pauseDetection(for: 1.2)
            self.monitor.noteProgrammaticMove(pid: pid, window: window)
        }
        centerWindow.start()
        permissions.configure(
            suggest: enabled,
            previews: thumbnailsEnabled,
            divider: dividerEnabled,
            edgeSnap: edgeSnapEnabled,
            login: LoginItem.isEnabled || LoginItem.requiresApproval,
            menuBarIcon: showMenuBarIcon,
            centerTaps: centerTaps,
            selectionMode: snapSelectionMode
        )
        permissions.updateLayout(LayoutStore.current)
        startTrustTimer()
        Updater.shared.start()

        if AX.isTrusted {
            requestScreenRecordingIfNeeded()
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in
                self?.permissions.show()
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        trustTimer?.invalidate()
        activationHistory.stop()
        monitor.stop()
        divider.stop()
        zones.stop()
        edgeSnap.stop()
        centerWindow.stop()
        picker.dismiss(silently: true)
    }

    /// Riaprendo l'app (Finder, Dock, `open`) senza finestre visibili torna il
    /// pannello dei permessi: utile se l'icona nella barra è nascosta.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { permissions.show() }
        return true
    }

    private func setupCallbacks() {
        monitor.onSnap = { [weak self] event in
            guard let self else { return false }
            self.divider.isSuspended = true
            let mode = self.snapSelectionMode
            if event.targetOccupied && mode != .ask {
                self.divider.isSuspended = false
                return false
            }

            let excluded = ScreenGeometry.accessibility(fromAppKit: event.frame)
            let candidates = WindowList.candidates(
                excludingID: event.windowID,
                excludingPID: event.pid,
                excludingFrame: event.windowID == nil ? excluded : nil,
                recentProcessIDs: self.activationHistory.recentProcessIDs
            )
            let action = SnapSelectionPolicy.action(
                mode: mode,
                destinationOccupied: event.targetOccupied,
                hasCandidate: !candidates.isEmpty
            )
            let shown: Bool
            var automaticMoveStarted = false
            switch action {
            case .showPicker:
                self.requestScreenRecordingIfNeeded()
                shown = self.picker.present(
                    for: event,
                    thumbnails: self.thumbnailsEnabled,
                    items: candidates
                )
            case .automaticallyPlace:
                automaticMoveStarted = true
                self.move(candidates[0], to: event.target) { [weak self] in
                    self?.divider.isSuspended = false
                }
                shown = false
            case .ignore:
                shown = false
            }
            if !shown && !automaticMoveStarted { self.divider.isSuspended = false }
            return shown
        }

        monitor.onShouldDismiss = { [weak self] in
            self?.picker.dismiss()
        }

        picker.onDismiss = { [weak self] in
            guard let self else { return }
            self.monitor.pickerDidDismiss()
            self.divider.isSuspended = false
            self.updateStatusIcon()
        }

        picker.onPick = { [weak self] candidate, target in
            self?.move(candidate, to: target)
        }

        divider.onDraggingChanged = { [weak self] dragging in
            guard let self else { return }
            self.monitor.pauseDetection(for: 1.5)
            guard !dragging else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                self?.monitor.syncWithFrontmostWindow()
            }
        }

        permissions.onSuggestChanged = { [weak self] value in
            guard let self else { return }
            self.enabled = value
            self.monitor.isEnabled = value
            self.refreshMenuState()
        }

        permissions.onPreviewsChanged = { [weak self] value in
            guard let self else { return }
            self.thumbnailsEnabled = value
            if value { self.requestScreenRecordingIfNeeded() }
            self.refreshMenuState()
        }

        permissions.onDividerChanged = { [weak self] value in
            guard let self else { return }
            self.dividerEnabled = value
            self.divider.isEnabled = value
            self.refreshMenuState()
        }

        permissions.onEdgeSnapChanged = { [weak self] value in
            guard let self else { return }
            self.edgeSnapEnabled = value
            self.edgeSnap.isEnabled = value
            self.refreshMenuState()
        }

        permissions.onCenterTapsChanged = { [weak self] taps in
            guard let self else { return }
            self.centerTaps = taps
            self.centerWindow.tapsRequired = max(2, taps)
            self.centerWindow.isEnabled = taps > 0
            self.refreshMenuState()
        }

        permissions.onSelectionModeChanged = { [weak self] mode in
            guard let self else { return }
            self.snapSelectionMode = mode
            self.refreshMenuState()
        }

        permissions.onLoginChanged = { [weak self] value in
            self?.setLogin(value)
        }

        permissions.onMenuBarIconChanged = { [weak self] value in
            guard let self else { return }
            self.showMenuBarIcon = value
            self.setStatusItemShown(value)
            if !value {
                let alert = NSAlert()
                alert.alertStyle = .informational
                alert.messageText = L10n.t("menubar.hidden.title")
                alert.informativeText = L10n.t("menubar.hidden.message")
                alert.addButton(withTitle: "OK")
                if let window = self.permissions.window, window.isVisible {
                    alert.beginSheetModal(for: window)
                } else {
                    alert.runModal()
                }
            }
        }

        permissions.onEditLayout = { [weak self] in
            self?.showLayoutEditor()
        }

        zones.onDragStateChanged = { [weak self] dragging in
            guard let self else { return }
            if dragging {
                self.monitor.pauseDetection(for: 60)
            } else {
                self.monitor.pauseDetection(for: 1.5)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                    self?.monitor.syncWithFrontmostWindow()
                }
            }
        }

        zones.onWindowPlaced = { [weak self] pid, window in
            self?.monitor.noteProgrammaticMove(pid: pid, window: window)
        }
    }

    // MARK: - Login e layout

    private func setLogin(_ enabled: Bool) {
        do {
            try LoginItem.setEnabled(enabled)
            if enabled, LoginItem.requiresApproval {
                let alert = NSAlert()
                alert.alertStyle = .informational
                alert.messageText = L10n.t("login.approval.title")
                alert.informativeText = L10n.t("login.approval.message")
                alert.addButton(withTitle: "OK")
                alert.runModal()
            }
        } catch {
            permissions.configure(
                suggest: self.enabled,
                previews: thumbnailsEnabled,
                divider: dividerEnabled,
                edgeSnap: edgeSnapEnabled,
                login: LoginItem.isEnabled || LoginItem.requiresApproval,
                menuBarIcon: showMenuBarIcon,
                centerTaps: centerTaps,
                selectionMode: snapSelectionMode
            )
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = L10n.t("login.error.title")
            alert.informativeText = L10n.t("login.error.message")
            alert.addButton(withTitle: "OK")
            alert.runModal()
        }
    }

    private func showLayoutEditor() {
        if layoutEditor == nil {
            let editor = LayoutEditorWindowController()
            editor.onSave = { [weak self] layout in
                LayoutStore.current = layout
                self?.permissions.updateLayout(layout)
            }
            layoutEditor = editor
        }
        layoutEditor?.show()
    }

    // MARK: - Spostamento finestra

    private func move(
        _ candidate: WindowCandidate,
        to target: NSRect,
        onFinished: (() -> Void)? = nil
    ) {
        let targetFrame = ScreenGeometry.accessibility(fromAppKit: target)
        let pid = candidate.pid
        let cgFrame = candidate.frame

        guard let window = AX.window(pid: pid, matching: cgFrame) else {
            NSSound.beep()
            onFinished?()
            return
        }

        AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        if let original = AX.frame(window) {
            SnapMemory.shared.remember(window: window, snapped: targetFrame, originalSize: original.size)
        }
        AX.setFrame(window, targetFrame)
        AX.activate(window)
        NSRunningApplication(processIdentifier: pid)?.activate()
        monitor.noteProgrammaticMove(pid: pid, window: window)
        onFinished?()
    }

    // MARK: - Permessi

    private func requestScreenRecordingIfNeeded() {
        guard thumbnailsEnabled, !askedScreenRecording, !CGPreflightScreenCaptureAccess() else { return }
        askedScreenRecording = true
        CGRequestScreenCaptureAccess()
    }

    private func openSettings(_ anchor: String) {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") else { return }
        NSWorkspace.shared.open(url)
    }

    @objc private func showPermissions() {
        permissions.show()
    }

    private func startTrustTimer() {
        var wasTrusted = AX.isTrusted
        trustTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            guard let self else { return }
            let trusted = AX.isTrusted
            guard trusted != wasTrusted else { return }
            wasTrusted = trusted
            self.updateStatusIcon()
            if trusted { self.requestScreenRecordingIfNeeded() }
        }
    }

    // MARK: - Menu barra

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.image = Self.snapLayoutIcon()
            button.toolTip = L10n.t("menu.tooltip")
        }

        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false

        // Visibile solo quando c'è un aggiornamento (o mentre si installa).
        let updateItem = NSMenuItem(title: "", action: #selector(offerUpdate), keyEquivalent: "")
        updateItem.target = self
        menu.addItem(updateItem)
        self.updateItem = updateItem
        let updateSeparator = NSMenuItem.separator()
        menu.addItem(updateSeparator)
        self.updateSeparator = updateSeparator

        let enabledItem = NSMenuItem(
            title: L10n.t("menu.suggest"),
            action: #selector(toggleEnabled),
            keyEquivalent: ""
        )
        enabledItem.target = self
        menu.addItem(enabledItem)
        self.enabledItem = enabledItem

        let thumbnailsItem = NSMenuItem(
            title: L10n.t("menu.thumbnails"),
            action: #selector(toggleThumbnails),
            keyEquivalent: ""
        )
        thumbnailsItem.target = self
        menu.addItem(thumbnailsItem)
        self.thumbnailsItem = thumbnailsItem

        let dividerItem = NSMenuItem(
            title: L10n.t("menu.divider"),
            action: #selector(toggleDivider),
            keyEquivalent: ""
        )
        dividerItem.target = self
        menu.addItem(dividerItem)
        self.dividerItem = dividerItem

        let permissionsItem = NSMenuItem(
            title: L10n.t("menu.permissions"),
            action: #selector(showPermissions),
            keyEquivalent: ""
        )
        permissionsItem.target = self
        menu.addItem(permissionsItem)

        menu.addItem(.separator())

        let accessibilityItem = NSMenuItem(title: L10n.t("menu.accessibility.needed"), action: nil, keyEquivalent: "")
        accessibilityItem.isEnabled = false
        menu.addItem(accessibilityItem)
        self.accessibilityItem = accessibilityItem

        let accessibilityRequest = NSMenuItem(
            title: L10n.t("menu.accessibility.request"),
            action: #selector(requestAccessibility),
            keyEquivalent: ""
        )
        accessibilityRequest.target = self
        menu.addItem(accessibilityRequest)

        let screenItem = NSMenuItem(title: L10n.t("menu.screen.needed"), action: nil, keyEquivalent: "")
        screenItem.isEnabled = false
        menu.addItem(screenItem)
        self.screenItem = screenItem

        let screenRequest = NSMenuItem(
            title: L10n.t("menu.screen.request"),
            action: #selector(requestScreenRecording),
            keyEquivalent: ""
        )
        screenRequest.target = self
        menu.addItem(screenRequest)

        menu.addItem(.separator())

        let checkUpdates = NSMenuItem(title: L10n.t("menu.update.check"), action: #selector(checkForUpdates), keyEquivalent: "")
        checkUpdates.target = self
        menu.addItem(checkUpdates)

        let restart = NSMenuItem(title: L10n.t("menu.restart"), action: #selector(restart), keyEquivalent: "")
        restart.target = self
        menu.addItem(restart)

        let quit = NSMenuItem(title: L10n.t("menu.quit"), action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)

        item.menu = menu
        statusItem = item
        refreshMenuState()
    }

    /// Aggiunge o toglie l'icona: senza icona l'app resta attiva in background
    /// e si riapre dalle impostazioni rilanciandola.
    private func setStatusItemShown(_ shown: Bool) {
        if shown {
            if statusItem == nil { setupStatusItem() }
        } else if let item = statusItem {
            NSStatusBar.system.removeStatusItem(item)
            statusItem = nil
            enabledItem = nil
            thumbnailsItem = nil
            dividerItem = nil
            accessibilityItem = nil
            screenItem = nil
            updateItem = nil
            updateSeparator = nil
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        refreshMenuState()
    }

    private func refreshMenuState() {
        if let item = updateItem {
            var title = ""
            switch Updater.shared.state {
            case .available(let v): title = String(format: L10n.t("menu.update.available"), v)
            case .downloading: title = L10n.t("menu.update.downloading")
            case .installing: title = L10n.t("menu.update.installing")
            case .idle: break
            }
            item.isHidden = title.isEmpty
            updateSeparator?.isHidden = title.isEmpty
            item.isEnabled = Updater.shared.state != .downloading && Updater.shared.state != .installing
            item.attributedTitle = NSAttributedString(string: title, attributes: [
                .font: NSFontManager.shared.convert(NSFont.menuFont(ofSize: 0), toHaveTrait: .boldFontMask)])
        }
        enabledItem?.state = enabled ? .on : .off
        thumbnailsItem?.state = thumbnailsEnabled ? .on : .off
        dividerItem?.state = dividerEnabled ? .on : .off

        if let item = accessibilityItem {
            let trusted = AX.isTrusted
            item.title = L10n.t(trusted ? "menu.accessibility.granted" : "menu.accessibility.needed")
            item.image = symbol(trusted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
        }

        if let item = screenItem {
            let granted = CGPreflightScreenCaptureAccess()
            item.title = L10n.t(granted ? "menu.screen.granted" : "menu.screen.needed")
            item.image = symbol(granted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
        }

        updateStatusIcon()
        permissions.configure(
            suggest: enabled,
            previews: thumbnailsEnabled,
            divider: dividerEnabled,
            edgeSnap: edgeSnapEnabled,
            login: LoginItem.isEnabled || LoginItem.requiresApproval,
            menuBarIcon: showMenuBarIcon,
            centerTaps: centerTaps,
            selectionMode: snapSelectionMode
        )
    }

    private func symbol(_ name: String) -> NSImage? {
        let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)
        image?.isTemplate = true
        return image
    }

    /// Icona della barra dei menu in stile Snap Layouts di Windows 11:
    /// un riquadro alto a sinistra e due riquadri sovrapposti a destra.
    private static func snapLayoutIcon() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 16), flipped: false) { _ in
            NSColor.black.setFill()
            let r: CGFloat = 1.5
            let tiles = [
                NSRect(x: 1, y: 1.5, width: 7.25, height: 13),     // sinistra, alto
                NSRect(x: 9.75, y: 8.75, width: 7.25, height: 5.75), // destra, sopra
                NSRect(x: 9.75, y: 1.5, width: 7.25, height: 5.75),  // destra, sotto
            ]
            for tile in tiles {
                NSBezierPath(roundedRect: tile, xRadius: r, yRadius: r).fill()
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Snap Assist"
        return image
    }

    private func updateStatusIcon() {
        guard let button = statusItem?.button else { return }
        if AX.isTrusted {
            button.image = Self.snapLayoutIcon()
        } else {
            button.image = NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: "Snap Assist")
            button.image?.isTemplate = true
        }
        button.alphaValue = enabled ? 1 : 0.45
    }

    // MARK: - Azioni

    @objc private func toggleEnabled() {
        enabled.toggle()
        monitor.isEnabled = enabled
        refreshMenuState()
    }

    @objc private func toggleThumbnails() {
        thumbnailsEnabled.toggle()
        if thumbnailsEnabled { requestScreenRecordingIfNeeded() }
        refreshMenuState()
    }

    @objc private func toggleDivider() {
        dividerEnabled.toggle()
        divider.isEnabled = dividerEnabled
        refreshMenuState()
    }

    @objc private func requestAccessibility() {
        AX.requestTrust()
        openSettings("Privacy_Accessibility")
    }

    @objc private func requestScreenRecording() {
        askedScreenRecording = true
        if !CGPreflightScreenCaptureAccess() {
            CGRequestScreenCaptureAccess()
        }
        openSettings("Privacy_ScreenCapture")
        refreshMenuState()
    }

    @objc private func restart() {
        // Riapre il bundle dopo che questo processo è uscito: evita il vincolo
        // "istanza unica" e i permessi restano quelli del bundle.
        let path = Bundle.main.bundleURL.path.replacingOccurrences(of: "'", with: "'\\''")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "sleep 0.6; open '\(path)'"]
        try? process.run()
        NSApp.terminate(nil)
    }

    @objc private func offerUpdate() { Updater.shared.offer() }
    @objc private func checkForUpdates() { Updater.shared.check(userInitiated: true) }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
