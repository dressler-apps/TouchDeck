import Foundation
import TouchDeckKit

/// Fragt die FRITZ!Box regelmäßig ab, solange eine Kachel zu sehen ist.
@MainActor
final class FritzDienst: Dienst {
    static let aktuell = FritzDienst()

    private enum Schluessel {
        static let adresse = "fritzboxAdresse", nutzer = "fritzboxNutzer"
        static let tarifRunter = "fritzboxTarifRunter", tarifRauf = "fritzboxTarifRauf"
    }

    private static let passwortDatei = URL.applicationSupportDirectory.appending(path: "TouchDeck/fritzbox-passwort")
    private static let takt = 5
    /// Fünf Minuten im Takt von fünf Sekunden.
    private static let verlaufLaenge = 60

    let kanal = Kanal()
    private(set) var zustand = FritzZustand() { didSet { kanal.veroeffentlichen(zustand) } }
    /// Nach einer Ablehnung nicht weiter versuchen: Die Box verzögert sonst jede Anmeldung.
    private var abgelehnt = false
    private var geraetZuletzt = Date.distantPast

    init() {
        let ablage = UserDefaults.standard
        zustand.adresse = ablage.string(forKey: Schluessel.adresse) ?? FritzAdresse.vorgabe
        zustand.nutzer = ablage.string(forKey: Schluessel.nutzer) ?? ""
        zustand.tarifRunter = ablage.object(forKey: Schluessel.tarifRunter) as? Double
        zustand.tarifRauf = ablage.object(forKey: Schluessel.tarifRauf) as? Double
        zustand.angemeldet = Geheimdatei.lesen(Self.passwortDatei) != nil
        kanal.dienst = self
        kanal.veroeffentlichen(zustand)
    }

    func laufen() async {
        // Nach einer Pause hätte der Verlauf eine unsichtbare Lücke.
        zustand.verlauf = []
        while !Task.isCancelled {
            await abfragen()
            try? await Task.sleep(for: .seconds(Self.takt))
        }
    }

    func ausfuehren(_ befehl: String, _ werte: [String: String]) async {
        switch befehl {
        case "einrichten":
            einrichten(adresse: werte["adresse"] ?? "", runter: werte["runter"] ?? "", rauf: werte["rauf"] ?? "")
            await abfragen()
        case "anmelden": await anmelden(nutzer: werte["nutzer"] ?? "", passwort: werte["passwort"] ?? "")
        case "abmelden": abmelden()
        default: NSLog("TouchDeck FRITZ!Box: unbekannter Befehl %@", befehl)
        }
    }

    // MARK: Abfragen

    func abfragen() async {
        let adresse = zustand.adresse
        do {
            let abfrage = try await FritzAbfrage(adresse: adresse)
            let stand = try await abfrage.stand()
            // Inzwischen kann in den Einstellungen eine andere Box stehen.
            guard !Task.isCancelled, adresse == zustand.adresse else { return }
            uebernehmen(stand)
            await geraetAbfragen(abfrage)
        } catch {
            guard !Task.isCancelled, adresse == zustand.adresse else { return }
            if zustand.meldung != error.localizedDescription { protokoll(error) }
            var neu = zustand
            (neu.stand, neu.geraet, neu.verlauf, neu.meldung) = (nil, nil, [], error.localizedDescription)
            zustand = neu
            geraetZuletzt = .distantPast
        }
    }

    private func uebernehmen(_ stand: FritzStand) {
        var neu = zustand
        (neu.stand, neu.meldung) = (stand, "")
        neu.verlauf = Array((neu.verlauf + [.init(runter: stand.runter, rauf: stand.rauf)]).suffix(Self.verlaufLaenge))
        zustand = neu
    }

    /// Uptime und Version ändern sich langsam, einmal je Minute genügt.
    private func geraetAbfragen(_ abfrage: FritzAbfrage) async {
        guard zustand.angemeldet, !abgelehnt, Date().timeIntervalSince(geraetZuletzt) >= 60,
              let passwort = Geheimdatei.lesen(Self.passwortDatei) else { return }
        geraetZuletzt = Date()
        let (adresse, nutzer) = (zustand.adresse, zustand.nutzer)
        do {
            let geraet = try await abfrage.geraet(.init(nutzer: nutzer, passwort: passwort))
            guard zustand.angemeldet, (adresse, nutzer) == (zustand.adresse, zustand.nutzer) else { return }
            (zustand.geraet, zustand.anmeldung) = (geraet, "angemeldet")
        } catch {
            guard !Task.isCancelled, zustand.angemeldet, (adresse, nutzer) == (zustand.adresse, zustand.nutzer) else { return }
            abgelehnt = error as? FritzFehler == .abgelehnt
            (zustand.geraet, zustand.anmeldung) = (nil, error.localizedDescription)
            protokoll(error)
        }
    }

    // MARK: Einstellungen

    private func einrichten(adresse eingabe: String, runter: String, rauf: String) {
        let adresse = FritzAdresse.rechner(eingabe) ?? FritzAdresse.vorgabe
        if adresse != zustand.adresse {
            // Die Zugangsdaten gehören zur bisherigen Box und dürfen an keine andere gehen.
            abmelden()
            (zustand.stand, zustand.verlauf) = (nil, [])
        }
        (zustand.adresse, zustand.tarifRunter, zustand.tarifRauf) = (adresse, FritzText.tarif(runter), FritzText.tarif(rauf))
        let ablage = UserDefaults.standard
        ablage.set(adresse, forKey: Schluessel.adresse)
        ablage.set(zustand.tarifRunter, forKey: Schluessel.tarifRunter)
        ablage.set(zustand.tarifRauf, forKey: Schluessel.tarifRauf)
    }

    /// Gespeichert wird das Passwort erst, wenn die Box es angenommen hat.
    private func anmelden(nutzer: String, passwort: String) async {
        let adresse = zustand.adresse
        zustand.anmeldung = "melde an …"
        do {
            let geraet = try await FritzAbfrage(adresse: adresse).geraet(.init(nutzer: nutzer, passwort: passwort))
            guard adresse == zustand.adresse else { return }
            guard Geheimdatei.speichern(passwort, in: Self.passwortDatei) else {
                zustand.anmeldung = "Passwort ließ sich nicht speichern"
                return
            }
            UserDefaults.standard.set(nutzer, forKey: Schluessel.nutzer)
            (abgelehnt, geraetZuletzt) = (false, Date())
            (zustand.nutzer, zustand.angemeldet, zustand.geraet, zustand.anmeldung) = (nutzer, true, geraet, "angemeldet")
        } catch {
            guard adresse == zustand.adresse else { return }
            zustand.anmeldung = error.localizedDescription
            protokoll(error)
        }
    }

    private func abmelden() {
        if zustand.angemeldet, !Geheimdatei.speichern("", in: Self.passwortDatei) {
            NSLog("TouchDeck FRITZ!Box: Passwortdatei ließ sich nicht leeren")
        }
        UserDefaults.standard.removeObject(forKey: Schluessel.nutzer)
        (abgelehnt, geraetZuletzt) = (false, .distantPast)
        (zustand.nutzer, zustand.angemeldet, zustand.geraet, zustand.anmeldung) = ("", false, nil, "")
    }

    private func protokoll(_ fehler: any Error) { NSLog("TouchDeck FRITZ!Box: %@", fehler.localizedDescription) }
}
