import Foundation

/// Antwortet ein Dienst? Für `ausgefallen(_:)`: fragt selbst nach, auch wenn keine Kachel zu sehen ist.
@MainActor
public enum Erreichbarkeit {
    private struct Stand {
        var fehlschlaege = 0
        var gefragt = Date.distantPast
        var laeuft = false
    }

    private static var staende: [String: Stand] = [:]

    /// `true`, wenn zwei Anfragen hintereinander ohne Antwort blieben. Gibt den letzten Stand sofort zurück und
    /// fragt im Hintergrund höchstens alle `abstand` Sekunden neu.
    public static func fehlt(_ adresse: String, abstand: TimeInterval = 30) -> Bool {
        guard let url = URL(string: adresse) else { return false }
        var stand = staende[adresse] ?? Stand()
        // Nach einer langen Pause gilt der alte Stand nicht mehr.
        if !stand.laeuft && Date().timeIntervalSince(stand.gefragt) > 10 * abstand { stand.fehlschlaege = 0 }
        if !stand.laeuft && Date().timeIntervalSince(stand.gefragt) >= abstand {
            (stand.laeuft, stand.gefragt) = (true, Date())
            Task {
                let da = await antwortet(url)
                var neu = staende[adresse] ?? Stand()
                (neu.laeuft, neu.fehlschlaege) = (false, da ? 0 : neu.fehlschlaege + 1)
                staende[adresse] = neu
            }
        }
        staende[adresse] = stand
        return stand.fehlschlaege >= 2
    }

    /// Jede Antwort unter 500 zählt, auch „nicht angemeldet“; ebenso ein selbst ausgestelltes Zertifikat.
    private nonisolated static func antwortet(_ url: URL) async -> Bool {
        var anfrage = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
        anfrage.httpMethod = "HEAD"
        anfrage.setValue("TouchDeck (https://dressler-apps.github.io/TouchDeck/)", forHTTPHeaderField: "User-Agent")
        let sitzung = URLSession(configuration: .ephemeral)
        defer { sitzung.finishTasksAndInvalidate() }
        do {
            let (_, antwort) = try await sitzung.data(for: anfrage)
            return ((antwort as? HTTPURLResponse)?.statusCode ?? 0) < 500
        } catch {
            let zertifikat: [URLError.Code] = [.serverCertificateUntrusted, .serverCertificateHasBadDate,
                                               .serverCertificateNotYetValid, .serverCertificateHasUnknownRoot]
            return zertifikat.contains((error as? URLError)?.code ?? .unknown)
        }
    }
}
