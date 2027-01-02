import AppKit
import CryptoKit

/// Holt neue Versionen aus den Releases von dressler-apps/TouchDeck und tauscht die App selbst aus.
@MainActor
final class Updater {
    static let shared = Updater()
    private static let quelle = URL(string: "https://api.github.com/repos/dressler-apps/TouchDeck/releases/latest")!
    private static let datei = "TouchDeck-Mac.zip"
    private var laeuft = false

    struct Release: Decodable {
        struct Anhang: Decodable {
            let name: String
            let digest: String?
            let browser_download_url: URL
        }
        let tag_name: String
        let assets: [Anhang]
    }

    private struct Meldung: LocalizedError {
        let errorDescription: String?
        init(_ text: String) { errorDescription = text }
    }

    nonisolated static func neuer(_ a: String, als b: String) -> Bool {
        a.trimmingCharacters(in: CharacterSet(charactersIn: "v"))
            .compare(b.trimmingCharacters(in: CharacterSet(charactersIn: "v")), options: .numeric) == .orderedDescending
    }

    private var installiert: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    /// Bei jedem Start und danach alle sechs Stunden still prüfen; „Nein“ gilt dauerhaft für diese Version.
    func starten() {
        guard Bundle.main.bundlePath.hasSuffix(".app") else { return }
        Task {
            while true {
                try? await Task.sleep(for: .seconds(2))
                await pruefen(vonHand: false)
                try? await Task.sleep(for: .seconds(6 * 3600))
            }
        }
    }

    /// Abgelehnte Version: wird nicht mehr von selbst angeboten, nur noch über „Nach Updates suchen“.
    private var abgelehnt: String? {
        get { UserDefaults.standard.string(forKey: "updateAbgelehnt") }
        set { UserDefaults.standard.set(newValue, forKey: "updateAbgelehnt") }
    }

    func pruefen(vonHand: Bool) async {
        guard !laeuft else { return }
        laeuft = true
        defer { laeuft = false }
        do {
            let release = try await Self.neuestes()
            if Self.neuer(release.tag_name, als: installiert) && (vonHand || abgelehnt != release.tag_name) {
                guard fragen(release.tag_name) else { abgelehnt = release.tag_name; return }
                try await installieren(release)
            } else if try await !pluginsPruefen(vonHand: vonHand) && vonHand {
                melden("TouchDeck \(installiert) und alle Plugins sind aktuell.")
            }
        } catch {
            if vonHand || (error is Meldung) { melden("Update nicht möglich: \(error.localizedDescription)") }
        }
    }

    /// Bietet neuere Plugins an. `false`: Es gibt keine.
    private func pluginsPruefen(vonHand: Bool) async throws -> Bool {
        var vorhanden: [String: String] = [:]
        for e in Plugins.eintraege where e.mitgeliefert && e.kennung != nil {
            vorhanden[e.datei.lastPathComponent] = e.version ?? "0"
        }
        // Schon geladen, aber noch nicht neu gestartet: nicht noch einmal anbieten.
        for (datei, jetzt) in vorhanden {
            if let bereit = Plugins.version(PluginUpdate.ordner.appending(path: datei)), Self.neuer(bereit, als: jetzt) {
                vorhanden[datei] = bereit
            }
        }
        let abgelehnte = UserDefaults.standard.dictionary(forKey: "pluginsAbgelehnt") as? [String: String] ?? [:]
        let neue = PluginUpdate.passend(try await PluginUpdate.verzeichnis(), vorhanden: vorhanden, app: installiert,
                                        abgelehnt: vonHand ? [:] : abgelehnte)
        guard !neue.isEmpty, let zertifikat = PluginUpdate.eigenesZertifikat() else { return false }
        NSApp.activate(ignoringOtherApps: true)
        let frage = NSAlert()
        frage.messageText = neue.count == 1 ? "\(neue[0].name) \(neue[0].version) ist verfügbar" : "Neue Plugin-Versionen sind verfügbar"
        frage.informativeText = neue.map { "\($0.name) \($0.version): \($0.neu)" }.joined(separator: "\n\n")
            + "\n\nBei „Nein“ fragt TouchDeck nicht erneut; später über „Nach Updates suchen“."
        frage.addButton(withTitle: "Installieren")
        frage.addButton(withTitle: "Nein")
        Dialog.vorn(frage.window)
        guard frage.runModal() == .alertFirstButtonReturn else {
            let merken = neue.reduce(into: abgelehnte) { $0[$1.datei] = $1.version }
            UserDefaults.standard.set(merken, forKey: "pluginsAbgelehnt")
            return true
        }
        for angebot in neue { try await PluginUpdate.laden(angebot, zertifikat: zertifikat) }
        neuStartenFragen()
        return true
    }

    private func neuStartenFragen() {
        let frage = NSAlert()
        frage.messageText = "Installiert. Jetzt neu starten?"
        frage.informativeText = "Die neuen Plugins gelten ab dem nächsten Start von TouchDeck."
        frage.addButton(withTitle: "Neu starten")
        frage.addButton(withTitle: "Später")
        Dialog.vorn(frage.window)
        guard frage.runModal() == .alertFirstButtonReturn else { return }
        let helfer = Process()
        helfer.executableURL = URL(fileURLWithPath: "/bin/bash")
        helfer.arguments = ["-c", "for i in $(seq 1 300); do kill -0 \"$1\" 2>/dev/null || break; sleep 0.1; done; open \"$2\"",
                            "neustart", String(ProcessInfo.processInfo.processIdentifier), Bundle.main.bundlePath]
        guard (try? helfer.run()) != nil else { return }
        NSApp.terminate(nil)
    }

    private func fragen(_ version: String) -> Bool {
        NSApp.activate(ignoringOtherApps: true)
        let frage = NSAlert()
        frage.messageText = "TouchDeck \(version) ist verfügbar"
        frage.informativeText = "Installiert ist \(installiert). Jetzt laden und installieren? TouchDeck startet danach neu. Bei „Nein“ fragt TouchDeck nicht erneut; später über „Nach Updates suchen“."
        frage.addButton(withTitle: "Installieren")
        frage.addButton(withTitle: "Nein")
        Dialog.vorn(frage.window)
        return frage.runModal() == .alertFirstButtonReturn
    }

    private func melden(_ text: String) {
        NSApp.activate(ignoringOtherApps: true)
        let hinweis = NSAlert()
        hinweis.messageText = text
        Dialog.vorn(hinweis.window)
        hinweis.runModal()
    }

    private func installieren(_ release: Release) async throws {
        let ziel = Bundle.main.bundleURL
        guard FileManager.default.isWritableFile(atPath: ziel.deletingLastPathComponent().path) else {
            throw Meldung("Kein Schreibrecht im Programmordner.")
        }
        let neu = try await Self.vorbereiten(release, kennung: Bundle.main.bundleIdentifier)
        // Ein laufendes Programm ersetzt sich nicht selbst: das übernimmt ein kurzer Helfer nach dem Beenden.
        let helfer = Process()
        helfer.executableURL = URL(fileURLWithPath: "/bin/bash")
        helfer.arguments = ["-c", Self.tausch, "tausch", String(ProcessInfo.processInfo.processIdentifier), ziel.path, neu.path]
        try helfer.run()
        NSApp.terminate(nil)
    }

    /// Lädt, prüft und entpackt das Release und liefert die neue App.
    static func vorbereiten(_ release: Release, kennung: String?) async throws -> URL {
        guard let anhang = release.assets.first(where: { $0.name == datei }),
              let soll = anhang.digest, soll.hasPrefix("sha256:") else { throw Meldung("Im Release fehlt die Datei.") }
        let ordner = FileManager.default.temporaryDirectory.appendingPathComponent("TouchDeck-Update-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
        let (geladen, _) = try await URLSession.shared.download(from: anhang.browser_download_url)
        let archiv = ordner.appendingPathComponent(datei)
        try FileManager.default.moveItem(at: geladen, to: archiv)
        let ist = SHA256.hash(data: try Data(contentsOf: archiv)).map { String(format: "%02x", $0) }.joined()
        guard "sha256:" + ist == soll else { throw Meldung("Die geladene Datei ist beschädigt.") }
        try ausfuehren("/usr/bin/ditto", ["-x", "-k", archiv.path, ordner.path])
        let neu = ordner.appendingPathComponent("TouchDeck.app")
        try ausfuehren("/usr/bin/codesign", ["--verify", "--deep", neu.path])
        guard Bundle(url: neu)?.bundleIdentifier == kennung else { throw Meldung("Die geladene Datei ist nicht TouchDeck.") }
        return neu
    }

    static func neuestes() async throws -> Release {
        let (daten, antwort) = try await URLSession.shared.data(from: quelle)
        guard (antwort as? HTTPURLResponse)?.statusCode == 200 else { throw Meldung("GitHub antwortet gerade nicht.") }
        return try JSONDecoder().decode(Release.self, from: daten)
    }

    /// $1 Prozess, $2 installierte App, $3 neue App. Schlägt das Verschieben fehl, bleibt die alte.
    nonisolated static let tausch = """
    for i in $(seq 1 300); do kill -0 "$1" 2>/dev/null || break; sleep 0.1; done
    mv "$2" "$3.alt" || exit 1
    if mv "$3" "$2"; then xattr -cr "$2"; rm -rf "$3.alt"; else mv "$3.alt" "$2"; fi
    open "$2"
    """

    private static func ausfuehren(_ programm: String, _ argumente: [String]) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: programm)
        p.arguments = argumente
        try p.run()
        p.waitUntilExit()
        if p.terminationStatus != 0 { throw Meldung("Die geladene Datei ließ sich nicht prüfen.") }
    }
}
