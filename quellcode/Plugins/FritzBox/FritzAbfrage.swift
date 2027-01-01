import Foundation

/// Adresse der Box. Angesprochen wird immer die aufgelöste IP-Adresse: Unverschlüsseltes HTTP erlaubt macOS der App
/// nur im lokalen Netz, und „fritz.box“ gilt dort als gewöhnliche Internetadresse.
enum FritzAdresse {
    static let vorgabe = "fritz.box"

    /// Nur der Name oder die IP-Adresse, ohne „http://“ und Pfad.
    static func rechner(_ eingabe: String) -> String? {
        let text = eingabe.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, let teile = URLComponents(string: text.contains("://") ? text : "http://" + text),
              let host = teile.host, !host.isEmpty else { return nil }
        return host.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
    }

    /// „fritz.box“ kann zu einem fremden Server führen, „.box“ ist eine öffentliche Endung. Das kommt auch im Heimnetz
    /// vor: Dann nennt macOS eine öffentliche IPv4-Adresse, und nur die private IPv6-Adresse führt zur Box.
    static func privat(_ ip: String) -> Bool {
        var sechs = in6_addr()
        // fc00::/7, die privaten Adressen von IPv6.
        if inet_pton(AF_INET6, ip, &sechs) == 1 { return withUnsafeBytes(of: sechs) { $0[0] & 0xFE == 0xFC } }
        let z = ip.split(separator: ".", omittingEmptySubsequences: false).compactMap { UInt8($0) }
        guard z.count == 4 else { return false }
        return z[0] == 10 || (z[0] == 172 && (16...31).contains(z[1])) || (z[0] == 192 && z[1] == 168) || (z[0] == 169 && z[1] == 254)
    }

    /// Eine IPv6-Adresse steht in einer URL in eckigen Klammern.
    static func oberflaeche(_ host: String) -> String { "http://" + (host.contains(":") ? "[\(host)]" : host) }

    /// Löst den Namen auf; blockiert, deshalb nicht auf dem Haupt-Thread.
    static func aufloesen(_ host: String) async -> [String] {
        await Task.detached {
            var wunsch = addrinfo()
            (wunsch.ai_family, wunsch.ai_socktype) = (AF_UNSPEC, SOCK_STREAM)
            var liste: UnsafeMutablePointer<addrinfo>?
            guard getaddrinfo(host, nil, &wunsch, &liste) == 0 else { return [] }
            defer { freeaddrinfo(liste) }
            return sequence(first: liste, next: { $0?.pointee.ai_next }).compactMap { eintrag in
                guard let info = eintrag?.pointee else { return nil }
                var text = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                guard getnameinfo(info.ai_addr, info.ai_addrlen, &text, socklen_t(text.count), nil, 0, NI_NUMERICHOST) == 0 else { return nil }
                return String(decoding: text.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
            }
        }.value
    }
}

enum FritzFehler: LocalizedError, Equatable {
    case unbekannt(String), fremd(String), stumm(String), abgeschaltet, abgelehnt, unlesbar

    var errorDescription: String? {
        switch self {
        case let .unbekannt(host): "„\(host)“ nicht gefunden"
        case let .fremd(host): "„\(host)“ führt nicht ins Heimnetz. Trage die IP-Adresse der FRITZ!Box ein, meist 192.168.178.1"
        case let .stumm(grund): "FRITZ!Box nicht erreichbar: \(grund)"
        case .abgeschaltet: "Die FRITZ!Box gibt keine Auskunft. Dort unter „Heimnetz → Netzwerk → Netzwerkeinstellungen“ den Zugriff für Anwendungen und die Statusinformationen über UPnP erlauben"
        case .abgelehnt: "Benutzer oder Passwort falsch, oder dem Benutzer fehlt das Recht"
        case .unlesbar: "Antwort der FRITZ!Box unlesbar"
        }
    }
}

/// Liest Werte über die SOAP-Schnittstelle der Box. Ruft nur Auskünfte ab, verstellt nichts.
struct FritzAbfrage: Sendable {
    struct Zugang: Sendable {
        var nutzer: String
        var passwort: String
    }

    let basis: URL

    init(adresse: String) async throws {
        guard let host = FritzAdresse.rechner(adresse) else { throw FritzFehler.unbekannt(adresse) }
        let adressen = await FritzAdresse.aufloesen(host)
        guard !adressen.isEmpty else { throw FritzFehler.unbekannt(host) }
        guard let ip = adressen.first(where: FritzAdresse.privat), let url = URL(string: FritzAdresse.oberflaeche(ip) + ":49000") else {
            throw FritzFehler.fremd(host)
        }
        basis = url
    }

    func stand() async throws -> FritzStand {
        let allgemein = "urn:schemas-upnp-org:service:WANCommonInterfaceConfig:1"
        async let raten = rufen("igdupnp/control/WANCommonIFC1", allgemein, "GetAddonInfos")
        async let leitung = rufen("igdupnp/control/WANCommonIFC1", allgemein, "GetCommonLinkProperties")
        async let verbindung = rufen("igdupnp/control/WANIPConn1", "urn:schemas-upnp-org:service:WANIPConnection:1", "GetStatusInfo")
        guard let stand = try await FritzStand.lesen(raten: raten, leitung: leitung, verbindung: verbindung) else {
            throw FritzFehler.unlesbar
        }
        return stand
    }

    func geraet(_ zugang: Zugang) async throws -> FritzGeraet {
        let w = try await rufen("upnp/control/deviceinfo", "urn:dslforum-org:service:DeviceInfo:1", "GetInfo", zugang)
        guard let geraet = FritzGeraet.lesen(w) else { throw FritzFehler.unlesbar }
        return geraet
    }

    private func rufen(_ pfad: String, _ dienst: String, _ aktion: String, _ zugang: Zugang? = nil) async throws -> [String: String] {
        var anfrage = URLRequest(url: basis.appending(path: pfad), timeoutInterval: 8)
        anfrage.httpMethod = "POST"
        anfrage.setValue("text/xml; charset=\"utf-8\"", forHTTPHeaderField: "Content-Type")
        anfrage.setValue("\"\(dienst)#\(aktion)\"", forHTTPHeaderField: "SOAPAction")
        anfrage.httpBody = Data("""
        <?xml version="1.0"?><s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" \
        s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/"><s:Body><u:\(aktion) xmlns:u="\(dienst)"/></s:Body></s:Envelope>
        """.utf8)
        let sitzung = URLSession(configuration: .ephemeral)
        defer { sitzung.finishTasksAndInvalidate() }
        let wache = FritzAnmeldung(zugang)
        let (daten, antwort): (Data, URLResponse)
        do {
            (daten, antwort) = try await sitzung.data(for: anfrage, delegate: wache)
        } catch {
            // Eine abgebrochene Anmeldung meldet URLSession als „abgebrochen“, wie das Ende der Abfrage.
            try Task.checkCancellation()
            if (error as? URLError)?.code == .cancelled || (error as? URLError)?.code == .userCancelledAuthentication { throw FritzFehler.abgelehnt }
            throw FritzFehler.stumm(error.localizedDescription)
        }
        return try Self.auswerten(daten, status: (antwort as? HTTPURLResponse)?.statusCode ?? 0)
    }

    static func auswerten(_ daten: Data, status: Int) throws -> [String: String] {
        let werte = FritzXML.lesen(daten)
        switch status {
        case 200:
            guard let werte, !werte.isEmpty else { throw FritzFehler.unlesbar }
            return werte
        case 401, 403: throw FritzFehler.abgelehnt
        // 606: Dem Benutzer fehlt das Recht für diese Auskunft.
        case 500 where werte?["errorCode"] == "606": throw FritzFehler.abgelehnt
        default: throw FritzFehler.abgeschaltet
        }
    }
}

/// Meldet sich nur per Digest an, damit das Passwort nie im Klartext durchs Netz geht, und nur einmal je Anfrage.
private final class FritzAnmeldung: NSObject, URLSessionTaskDelegate, Sendable {
    private let zugang: FritzAbfrage.Zugang?

    init(_ zugang: FritzAbfrage.Zugang?) { self.zugang = zugang }

    func urlSession(_ session: URLSession, task: URLSessionTask, didReceive frage: URLAuthenticationChallenge) async
        -> (URLSession.AuthChallengeDisposition, URLCredential?) {
        guard let zugang, frage.previousFailureCount == 0,
              frage.protectionSpace.authenticationMethod == NSURLAuthenticationMethodHTTPDigest else {
            return (.cancelAuthenticationChallenge, nil)
        }
        return (.useCredential, URLCredential(user: zugang.nutzer, password: zugang.passwort, persistence: .none))
    }

    /// Keiner Umleitung folgen, sie könnte aus dem Heimnetz hinausführen.
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection antwort: HTTPURLResponse,
                    newRequest: URLRequest) async -> URLRequest? { nil }
}

/// Sammelt die Textwerte einer SOAP-Antwort nach Elementnamen.
private final class FritzXML: NSObject, XMLParserDelegate {
    private var werte: [String: String] = [:]
    private var text = ""

    static func lesen(_ daten: Data) -> [String: String]? {
        let (sammler, leser) = (FritzXML(), XMLParser(data: daten))
        leser.delegate = sammler
        return leser.parse() ? sammler.werte : nil
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
                attributes: [String: String]) { text = "" }
    func parser(_ parser: XMLParser, foundCharacters zeichen: String) { text += zeichen }
    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        let wert = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !wert.isEmpty { werte[name] = wert }
        text = ""
    }
}
