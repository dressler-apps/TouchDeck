import CryptoKit
import Foundation
import Security

/// Einzelne Plugins erneuern, ohne die ganze App: Die Dateien liegen im Release „plugins“, ein Verzeichnis
/// nennt Version, Mindestversion der App und Prüfsumme. Geladen wird nur, was wie die App signiert ist.
enum PluginUpdate {
    static let quelle = URL(string: "https://github.com/dressler-apps/TouchDeck/releases/download/plugins/")!
    static let verzeichnisName = "plugins.json"
    /// Hier liegen geladene Updates; „Eigene“ bleibt den selbst hinzugefügten vorbehalten.
    static let ordner = URL.applicationSupportDirectory.appending(path: "TouchDeck/Plugins/Aktualisiert")

    struct Angebot: Decodable, Equatable, Sendable {
        var datei: String
        var name: String
        var version: String
        /// Ab dieser Version der App.
        var ab: String
        var sha256: String
        var neu: String
    }

    private struct Fehler: LocalizedError {
        let errorDescription: String?
    }

    /// Was neuer ist als das Vorhandene und zu dieser App passt. `vorhanden`: Version je Plugin-Datei.
    static func passend(_ angebote: [Angebot], vorhanden: [String: String], app: String,
                        abgelehnt: [String: String] = [:]) -> [Angebot] {
        angebote.filter { a in
            guard let jetzt = vorhanden[a.datei], Updater.neuer(a.version, als: jetzt) else { return false }
            return !Updater.neuer(a.ab, als: app) && abgelehnt[a.datei] != a.version
        }
    }

    /// Fehlt das Verzeichnis, gibt es noch keine Plugin-Updates.
    static func verzeichnis(_ basis: URL = quelle) async throws -> [Angebot] {
        var anfrage = URLRequest(url: basis.appending(path: verzeichnisName))
        anfrage.cachePolicy = .reloadIgnoringLocalCacheData
        let (daten, antwort) = try await URLSession.shared.data(for: anfrage)
        if (antwort as? HTTPURLResponse)?.statusCode == 404 { return [] }
        return try JSONDecoder().decode([Angebot].self, from: daten)
    }

    /// Lädt, prüft und legt Bibliothek und Versionsdatei ab. Gilt ab dem nächsten Start.
    static func laden(_ angebot: Angebot, basis: URL = quelle, nach ziel: URL = ordner, zertifikat: Data) async throws {
        guard angebot.datei == URL(fileURLWithPath: angebot.datei).lastPathComponent,
              angebot.datei.hasPrefix("lib"), angebot.datei.hasSuffix("Plugin.dylib") else {
            throw Fehler(errorDescription: "Unerwarteter Dateiname.")
        }
        let (geladen, _) = try await URLSession.shared.download(from: basis.appending(path: angebot.datei))
        let ist = SHA256.hash(data: try Data(contentsOf: geladen)).map { String(format: "%02x", $0) }.joined()
        guard ist == angebot.sha256 else { throw Fehler(errorDescription: "\(angebot.name): Die geladene Datei ist beschädigt.") }
        guard signiert(geladen, mit: zertifikat) else { throw Fehler(errorDescription: "\(angebot.name): Die Signatur passt nicht.") }
        let dateien = FileManager.default, neu = ziel.appending(path: angebot.datei)
        try dateien.createDirectory(at: ziel, withIntermediateDirectories: true)
        // Erst löschen: Ein geladenes Programmstück darf nicht überschrieben werden.
        try? dateien.removeItem(at: neu)
        try dateien.moveItem(at: geladen, to: neu)
        try Data((angebot.version + "\n").utf8).write(to: neu.deletingPathExtension().appendingPathExtension("version"))
    }

    /// Zertifikat, mit dem das laufende Programm signiert ist; `nil` ohne richtige Signatur.
    static func eigenesZertifikat(_ programm: URL = Bundle.main.bundleURL) -> Data? {
        var code: SecStaticCode?, angaben: CFDictionary?
        guard SecStaticCodeCreateWithPath(programm as CFURL, [], &code) == errSecSuccess, let code,
              SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &angaben) == errSecSuccess,
              let zertifikate = (angaben as? [String: Any])?[kSecCodeInfoCertificates as String] as? [SecCertificate],
              let erstes = zertifikate.first else { return nil }
        return SecCertificateCopyData(erstes) as Data
    }

    /// Die Datei ist unverändert und mit genau diesem Zertifikat signiert.
    static func signiert(_ datei: URL, mit zertifikat: Data) -> Bool {
        let abdruck = Insecure.SHA1.hash(data: zertifikat).map { String(format: "%02x", $0) }.joined()
        var code: SecStaticCode?, regel: SecRequirement?
        guard SecStaticCodeCreateWithPath(datei as CFURL, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString("certificate leaf = H\"\(abdruck)\"" as CFString, [], &regel) == errSecSuccess
        else { return false }
        return SecStaticCodeCheckValidity(code, [], regel) == errSecSuccess
    }
}
