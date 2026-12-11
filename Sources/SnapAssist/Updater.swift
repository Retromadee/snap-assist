import AppKit
import Security

/// Aggiornamenti dall'app: controlla GitHub all'avvio e una volta al giorno e, se c'è una versione nuova,
/// la scarica, verifica che sia Snap Assist firmato con lo stesso certificato (così i permessi di
/// Accessibilità e Registrazione schermo restano validi), la sostituisce e riapre l'app.
/// Le uniche richieste sono per la pagina pubblica della release e il suo zip: nessun dato dell'utente.
final class Updater {
    static let shared = Updater()
    static let repo = "https://github.com/Retromadee/snap-assist"

    enum State: Equatable { case idle, available(String), downloading, installing }

    private(set) var state = State.idle
    private var notes = ""
    private var timer: Timer?
    private let defaults = UserDefaults.standard

    static var current: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    }

    func start() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in self?.check(userInitiated: false) }
        let t = Timer.scheduledTimer(withTimeInterval: 24 * 3600, repeats: true) { [weak self] _ in
            self?.check(userInitiated: false)
        }
        t.tolerance = 3600
        timer = t
    }

    /// Una richiesta HEAD: GitHub reindirizza …/releases/latest a …/releases/tag/vX.Y.Z.
    /// (Non l'API di GitHub, che limita le richieste dalle reti condivise.)
    func check(userInitiated: Bool) {
        guard state != .downloading, state != .installing else { return }
        var req = URLRequest(url: URL(string: Self.repo + "/releases/latest")!, timeoutInterval: 20)
        req.httpMethod = "HEAD"
        req.setValue("SnapAssist/\(Self.current)", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: req) { _, resp, _ in
            let http = resp as? HTTPURLResponse
            let tag = http?.statusCode == 200 ? http?.url.flatMap(Self.tag(fromReleasePage:)) : nil
            DispatchQueue.main.async { self.finishCheck(tag: tag, userInitiated: userInitiated) }
        }.resume()
    }

    private func finishCheck(tag: String?, userInitiated: Bool) {
        guard let tag else {
            if userInitiated { Self.say(L10n.t("update.error.title"), L10n.t("update.error.offline")) }
            return
        }
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        guard Self.isNewer(version, than: Self.current) else {
            state = .idle
            if userInitiated {
                Self.say(L10n.t("update.current.title"), String(format: L10n.t("update.current.text"), Self.current))
            }
            return
        }
        let isNew = state != .available(version)
        state = .available(version)
        // Si apre da sola una volta per versione (o quando lo chiedi); poi aspetta nel menu.
        let skipped = defaults.string(forKey: "skippedUpdateVersion") == version
        let shown = defaults.string(forKey: "offeredUpdateVersion") == version
        guard userInitiated || (isNew && !skipped && !shown) else { return }
        defaults.set(version, forKey: "offeredUpdateVersion")
        fetchNotes(tag: tag) { self.offer() }
    }

    /// Le note della release dall'API di GitHub, se risponde. L'aggiornamento funziona anche senza.
    private func fetchNotes(tag: String, then done: @escaping () -> Void) {
        let url = URL(string: "https://api.github.com/repos/Retromadee/snap-assist/releases/tags/\(tag)")!
        var req = URLRequest(url: url, timeoutInterval: 10)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        URLSession.shared.dataTask(with: req) { data, _, _ in
            let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            let body = Self.plain(json?["body"] as? String ?? "")
            DispatchQueue.main.async {
                self.notes = body.count > 1200 ? String(body.prefix(1200)) + "…" : body
                done()
            }
        }.resume()
    }

    func offer() {
        guard case .available(let version) = state else { return }
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = String(format: L10n.t("update.available.title"), version)
        var text = String(format: L10n.t("update.available.text"), Self.current)
        if !notes.isEmpty { text += "\n\n" + notes }
        alert.informativeText = text
        alert.addButton(withTitle: L10n.t("update.install"))
        alert.addButton(withTitle: L10n.t("update.later"))
        alert.addButton(withTitle: L10n.t("update.skip"))
        switch alert.runModal() {
        case .alertFirstButtonReturn: install(version)
        case .alertThirdButtonReturn:
            defaults.set(version, forKey: "skippedUpdateVersion")
            state = .idle
        default: break
        }
    }

    // MARK: Installazione

    private func install(_ version: String) {
        let zip = URL(string: "\(Self.repo)/releases/download/v\(version)/SnapAssist-\(version).zip")!
        let app = Bundle.main.bundleURL
        // Un'app aperta dal DMG o da una cartella non scrivibile non si può sostituire: scarica lo zip.
        guard app.pathExtension == "app", !app.path.hasPrefix("/Volumes/"),
              FileManager.default.isWritableFile(atPath: app.deletingLastPathComponent().path) else {
            NSWorkspace.shared.open(URL(string: Self.repo + "/releases/latest")!)
            return
        }
        state = .downloading
        URLSession.shared.downloadTask(with: zip) { file, resp, _ in
            var staged: URL?
            if let file, (resp as? HTTPURLResponse)?.statusCode == 200 {
                DispatchQueue.main.async { self.state = .installing }
                staged = Self.stage(zip: file, version: version)
            }
            DispatchQueue.main.async {
                guard let staged else {
                    self.state = .available(version)
                    Self.say(L10n.t("update.error.title"), String(format: L10n.t("update.error.install"), version))
                    NSWorkspace.shared.open(URL(string: Self.repo + "/releases/latest")!)
                    return
                }
                self.relaunch(replacing: app, with: staged)
            }
        }.resume()
    }

    /// Estrae lo zip e controlla che l'app sia Snap Assist alla versione attesa, firmata come questa.
    static func stage(zip: URL, version: String) -> URL? {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("snapassist-update-\(UUID().uuidString)")
        guard (try? fm.createDirectory(at: dir, withIntermediateDirectories: true)) != nil,
              run("/usr/bin/ditto", ["-x", "-k", zip.path, dir.path]) else { return nil }
        let src = dir.appendingPathComponent("SnapAssist.app")
        guard let info = Bundle(url: src)?.infoDictionary,
              info["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier,
              info["CFBundleShortVersionString"] as? String == version,
              sameSigner(src) else {
            try? fm.removeItem(at: dir)
            return nil
        }
        return src
    }

    /// La firma della nuova app dev'essere valida e, se questa è firmata con un certificato (non ad-hoc),
    /// soddisfare il suo stesso requisito di firma: solo build firmate con lo stesso certificato vengono
    /// accettate, e macOS mantiene i permessi.
    static func sameSigner(_ app: URL) -> Bool {
        var newCode: SecStaticCode?, me: SecCode?, meStatic: SecStaticCode?, req: SecRequirement?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &newCode) == errSecSuccess, let newCode,
              SecCodeCopySelf([], &me) == errSecSuccess, let me,
              SecCodeCopyStaticCode(me, [], &meStatic) == errSecSuccess, let meStatic,
              SecCodeCopyDesignatedRequirement(meStatic, [], &req) == errSecSuccess, let req else { return false }
        var text: CFString?
        SecRequirementCopyString(req, [], &text)
        let adHoc = (text as String?)?.contains("cdhash") ?? true
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
        return SecStaticCodeCheckValidity(newCode, flags, adHoc ? nil : req) == errSecSuccess
    }

    /// Uno script attende la chiusura dell'app, mette al suo posto quella nuova e la riapre.
    private func relaunch(replacing old: URL, with new: URL) {
        let script = """
        while kill -0 \(ProcessInfo.processInfo.processIdentifier) 2>/dev/null; do sleep 0.2; done
        rm -rf "$1" && mv "$2" "$1" && xattr -dr com.apple.quarantine "$1" 2>/dev/null; open "$1"
        """
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", script, "sh", old.path, new.path]
        do { try p.run() } catch { state = .idle; return }
        NSApp.terminate(nil)
    }

    // MARK: Utilità

    /// "…/releases/tag/v2.1.0" → "v2.1.0".
    static func tag(fromReleasePage url: URL) -> String? {
        let parts = url.pathComponents
        guard let i = parts.lastIndex(of: "tag"), i + 1 < parts.count else { return nil }
        return parts[i + 1]
    }

    /// "2.10.0" è più nuova di "2.9.1".
    static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }
        let y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return false
    }

    /// Le note sono in Markdown; un avviso mostra testo semplice. Toglie le istruzioni di installazione
    /// (ci pensa il pulsante) e i blocchi di codice.
    static func plain(_ md: String) -> String {
        var out: [String] = [], inCode = false
        for line in md.components(separatedBy: "\n") {
            if line.hasPrefix("```") { inCode.toggle(); continue }
            if inCode || line.hasPrefix("Install with Homebrew") || line.hasPrefix("Or download") { continue }
            out.append(line)
        }
        return out.joined(separator: "\n")
            .replacingOccurrences(of: #"\[([^\]]+)\]\([^)]+\)"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: #"(?m)^#+ +"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "`", with: "")
            .replacingOccurrences(of: "\n- ", with: "\n• ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    @discardableResult
    static func run(_ exe: String, _ args: [String]) -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return false }
        p.waitUntilExit()
        return p.terminationStatus == 0
    }

    static func say(_ title: String, _ text: String) {
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
}
