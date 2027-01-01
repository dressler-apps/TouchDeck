import AppKit
import AVFoundation
import Contacts
import EventKit
import IOKit.hid
import SwiftUI

/// Alle Erlaubnisse, die macOS für die eingeschalteten Funktionen verlangt, an einer Stelle:
/// mit Stand, Zweck und einem Knopf je Eintrag.
@MainActor @Observable
final class Freigaben {
    static let aktuell = Freigaben()

    typealias Stand = FreigabeStand

    struct Eintrag: Identifiable {
        var id: Art
        var stand: Stand
        var hinweis = ""
    }

    /// Die eingebauten Arten; Plugins ergänzen eigene.
    struct Art: RawRepresentable, Hashable, CaseIterable {
        let rawValue: String
        init(rawValue: String) { self.rawValue = rawValue }

        static let eingabe = Art(rawValue: "eingabe"), bedienung = Art(rawValue: "bedienung"), vollzugriff = Art(rawValue: "vollzugriff")
        static let kontakte = Art(rawValue: "kontakte"), kalender = Art(rawValue: "kalender")
        static let downloads = Art(rawValue: "downloads"), netz = Art(rawValue: "netz")

        /// Reihenfolge in der Liste.
        @MainActor static var alle: [Art] {
            [.eingabe, .bedienung] + plugins.map { Art(rawValue: $0.kennung) } + [.vollzugriff, .kontakte, .kalender, .downloads, .netz]
        }
        static var allCases: [Art] { [.eingabe, .bedienung, .vollzugriff, .kontakte, .kalender, .downloads, .netz] }

        @MainActor private static var plugins: [PluginFreigabe] {
            Plugins.geladen.sorted { $0.key < $1.key }.flatMap(\.value.eigeneFreigaben)
        }
        @MainActor var plugin: PluginFreigabe? { Self.plugins.first { $0.kennung == rawValue } }

        @MainActor var name: String {
            switch self {
            case .eingabe: "Eingabeüberwachung"
            case .bedienung: "Bedienungshilfen"
            case .vollzugriff: "Festplattenvollzugriff"
            case .kontakte: "Kontakte"
            case .kalender: "Kalender"
            case .downloads: "Ordner „Downloads“"
            case .netz: "Lokales Netzwerk"
            default: plugin?.name ?? rawValue
            }
        }

        @MainActor var wozu: String {
            switch self {
            case .eingabe: "Berührungen des Touchscreens lesen"
            case .bedienung: "Touch als Klick weitergeben, Tastenkürzel und Medientasten senden"
            case .vollzugriff: "Chats von Nachrichten und WhatsApp lesen. Achtung: Damit darf TouchDeck alle Dateien lesen."
            case .kontakte: "Namen statt Telefonnummern zeigen (freiwillig)"
            case .kalender: "Termine und Monatsblatt anzeigen"
            case .downloads: "Neueste Dateien zeigen"
            case .netz: "Home Assistant und Mischpult erreichen"
            default: plugin?.wozu ?? ""
            }
        }

        /// Liste in den Systemeinstellungen.
        @MainActor var liste: String {
            switch self {
            case .eingabe: "Privacy_ListenEvent"
            case .bedienung: "Privacy_Accessibility"
            case .vollzugriff: "Privacy_AllFiles"
            case .kontakte: "Privacy_Contacts"
            case .kalender: "Privacy_Calendars"
            case .downloads: "Privacy_FilesAndFolders"
            case .netz: "Privacy_LocalNetwork"
            default: plugin?.liste ?? ""
            }
        }
    }

    private(set) var eintraege: [Eintrag] = []
    private(set) var laeuft: Art?
    var fehlende: Int { eintraege.count { $0.stand == .fehlt } }
    var ueberschrift: String {
        let offen = eintraege.count { $0.stand == .offen || $0.stand == .unbekannt }
        if fehlende > 0 { return "\(fehlende) Freigabe(n) fehlen. Bitte von oben nach unten erlauben." }
        return offen > 0 ? "\(offen) noch zu prüfen." : "Alles erteilt."
    }

    /// Von der App gesetzt: Welche Einträge gerade gebraucht werden, und ob Netzgeräte verbunden sind.
    @ObservationIgnored var gebraucht: () -> Set<Art> = { [] }
    @ObservationIgnored var netzVerbunden: () -> Bool = { false }
    @ObservationIgnored private var fenster: NSWindow?

    private static let downloadsSchluessel = "freigabeDownloads"

    private func gemerkt(_ schluessel: String) -> Stand {
        (UserDefaults.standard.object(forKey: schluessel) as? Bool).map { $0 ? .erteilt : .fehlt } ?? .unbekannt
    }

    func lesen() {
        let brauche = gebraucht()
        eintraege = Art.alle.filter(brauche.contains).map { art in
            switch art {
            case .eingabe:
                let s = IOHIDCheckAccess(kIOHIDRequestTypeListenEvent)
                return Eintrag(id: art, stand: s == kIOHIDAccessTypeGranted ? .erteilt : s == kIOHIDAccessTypeDenied ? .fehlt : .offen,
                               hinweis: s == kIOHIDAccessTypeGranted ? "" : "Wirkt erst nach einem Neustart von TouchDeck.")
            case .bedienung:
                return Eintrag(id: art, stand: CGPreflightPostEventAccess() ? .erteilt : .fehlt)
            case .vollzugriff:
                let da = Self.vollzugriff
                return Eintrag(id: art, stand: da ? .erteilt : .fehlt,
                               hinweis: da ? "" : "In der Liste TouchDeck einschalten (ggf. mit „+“ hinzufügen), dann neu starten.")
            case .kontakte:
                let s = CNContactStore.authorizationStatus(for: .contacts)
                return Eintrag(id: art, stand: s == .authorized ? .erteilt : s == .notDetermined ? .offen : .fehlt)
            case .kalender:
                let s = EKEventStore.authorizationStatus(for: .event)
                return Eintrag(id: art, stand: s == .fullAccess ? .erteilt : s == .notDetermined ? .offen : .fehlt)
            case .downloads:
                return Eintrag(id: art, stand: gemerkt(Self.downloadsSchluessel))
            case .netz:
                return Eintrag(id: art, stand: netzVerbunden() ? .erteilt : .unbekannt,
                               hinweis: netzVerbunden() ? "" : "macOS fragt beim ersten Verbinden.")
            default:
                let (stand, hinweis) = art.plugin?.stand() ?? (.unbekannt, "")
                return Eintrag(id: art, stand: stand, hinweis: hinweis)
            }
        }
    }

    /// Ohne Vollzugriff verweigert macOS schon das Öffnen.
    static var vollzugriff: Bool {
        let datei = NSHomeDirectory() + "/Library/Application Support/com.apple.TCC/TCC.db"
        guard let offen = FileHandle(forReadingAtPath: datei) else { return false }
        try? offen.close()
        return true
    }

    /// Fragt macOS; wo es keinen Dialog gibt, öffnet sich die passende Liste.
    func erlauben(_ art: Art) async {
        laeuft = art
        defer { laeuft = nil; lesen() }
        switch art {
        case .eingabe, .bedienung:
            TouchEingabe.aktuell.freigeben(lesen: art == .eingabe)
        case .vollzugriff:
            oeffnen(art)
        case .kontakte:
            if CNContactStore.authorizationStatus(for: .contacts) == .notDetermined {
                _ = try? await CNContactStore().requestAccess(for: .contacts)
            } else { oeffnen(art) }
        case .kalender:
            if EKEventStore.authorizationStatus(for: .event) == .notDetermined {
                _ = try? await EKEventStore().requestFullAccessToEvents()
            } else { oeffnen(art) }
        case .downloads:
            let da = (try? FileManager.default.contentsOfDirectory(atPath: URL.downloadsDirectory.path)) != nil
            UserDefaults.standard.set(da, forKey: Self.downloadsSchluessel)
            if !da { oeffnen(art) }
        case .netz:
            oeffnen(art)
        default:
            if await art.plugin?.erlauben() == false { oeffnen(art) }
        }
    }

    func oeffnen(_ art: Art) {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?" + art.liste) else { return }
        NSWorkspace.shared.open(url)
    }

    func zeigen() {
        lesen()
        if fenster == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: FreigabenAnsicht()))
            w.title = "TouchDeck Freigaben"
            w.styleMask = [.titled, .closable, .resizable]
            w.setContentSize(NSSize(width: 620, height: 560))
            w.isReleasedWhenClosed = false
            fenster = w
        }
        fenster?.level = NSWindow.Level(rawValue: max(NSWindow.Level.floating.rawValue, Dialog.ueber.rawValue + 1))
        if let platz = NSApp.windows.first(where: { $0.identifier?.rawValue == "deck" })?.screen?.visibleFrame, let fenster {
            fenster.setFrameOrigin(NSPoint(x: platz.midX - fenster.frame.width / 2, y: platz.midY - fenster.frame.height / 2))
        }
        NSApp.activate(ignoringOtherApps: true)
        fenster?.makeKeyAndOrderFront(nil)
    }
}

private struct FreigabenAnsicht: View {
    private let freigaben = Freigaben.aktuell

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    Text(freigaben.ueberschrift)
                        .font(.headline)
                }
                ForEach(freigaben.eintraege) { e in zeile(e) }
            }
            .formStyle(.grouped)
            Divider()
            HStack {
                Button("TouchDeck neu starten") { TouchEingabe.aktuell.neuerProgrammstart() }
                Spacer()
                Button("Alle zurücksetzen und neu fragen …") {
                    guard Dialog.fragen("Alle Freigaben von TouchDeck zurücksetzen? macOS fragt danach neu.", knopf: "Zurücksetzen") else { return }
                    UserDefaults.standard.removeObject(forKey: "freigabeTon")
                    TouchEingabe.aktuell.freigabenZuruecksetzen(alle: true)
                }
            }
            .padding(10)
        }
        .frame(minWidth: 520, minHeight: 380)
        .task {
            while !Task.isCancelled {
                freigaben.lesen()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private static func text(_ stand: FreigabeStand) -> String {
        switch stand {
        case .erteilt: "erteilt"
        case .fehlt: "fehlt"
        case .offen: "noch nicht gefragt"
        case .unbekannt: "noch nicht geprüft"
        }
    }

    private func zeile(_ e: Freigaben.Eintrag) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: e.stand == .erteilt ? "checkmark.circle.fill" : e.stand == .fehlt ? "xmark.circle.fill" : "questionmark.circle")
                .font(.title2)
                .foregroundStyle(e.stand == .erteilt ? Color.green : e.stand == .fehlt ? Color.red : Color.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(e.id.name).font(.headline)
                Text(e.id.wozu).font(.callout)
                Text(Self.text(e.stand) + (e.hinweis.isEmpty ? "" : " · " + e.hinweis)).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if freigaben.laeuft == e.id {
                ProgressView().controlSize(.small)
            } else {
                if e.stand != .erteilt && e.id != .netz {
                    Button(e.id.plugin?.pruefen == true || e.id == .downloads ? "Prüfen" : "Erlauben") {
                        Task { await freigaben.erlauben(e.id) }
                    }
                    .buttonStyle(.borderedProminent)
                }
                Button("Einstellungen") { freigaben.oeffnen(e.id) }
            }
        }
    }
}
