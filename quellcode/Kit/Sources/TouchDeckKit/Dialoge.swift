import AppKit

/// Dialoge über dem schwebenden Hauptfenster.
@MainActor
public enum Dialog {
    /// Das Hauptfenster aktiviert die App nicht, Dialoge müssen es.
    /// Erst nach dem laufenden Knopfdruck öffnen: Ein Fenster mit eigener Ereignisschleife,
    /// das mitten darin startet, zeichnet seine SwiftUI-Ansicht nie neu.
    public static func nachher(_ tun: @escaping @MainActor () -> Void) {
        RunLoop.main.perform(inModes: [.common]) { MainActor.assumeIsolated(tun) }
    }

    /// Ebene des Decks; Dialoge liegen darüber, auch im Vollbild.
    public static var ueber = NSWindow.Level.floating
    public static weak var deck: NSWindow?

    public static func vorn(_ fenster: NSWindow) {
        let ebene = NSWindow.Level(rawValue: max(NSWindow.Level.modalPanel.rawValue, ueber.rawValue) + 1)
        fenster.level = ebene
        NSApp.activate(ignoringOtherApps: true)
        // `runModal` setzt Dialoge mitten auf den Hauptbildschirm und die Ebene zurück – liegt das Deck woanders,
        // wartet die App dann auf eine Frage, die niemand sieht. Deshalb danach über das Deck holen.
        RunLoop.main.perform(inModes: [.common]) {
            MainActor.assumeIsolated {
                if let deck, deck.isVisible {
                    fenster.setFrameOrigin(NSPoint(x: deck.frame.midX - fenster.frame.width / 2,
                                                   y: deck.frame.midY - fenster.frame.height / 2))
                }
                fenster.level = ebene
                fenster.orderFrontRegardless()
            }
        }
    }

    public static func eingabe(_ titel: String, _ hinweis: String, _ inhalt: NSView, erst: NSView? = nil, knopf: String = "Sichern") -> Bool {
        let dialog = NSAlert()
        dialog.messageText = titel
        dialog.informativeText = hinweis
        dialog.accessoryView = inhalt
        dialog.addButton(withTitle: knopf)
        dialog.addButton(withTitle: "Abbrechen")
        dialog.window.initialFirstResponder = erst ?? inhalt
        vorn(dialog.window)
        return dialog.runModal() == .alertFirstButtonReturn
    }

    public static func text(_ titel: String, _ hinweis: String, _ vorgabe: String?) -> String? {
        let feld = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        feld.stringValue = vorgabe ?? ""
        guard eingabe(titel, hinweis, feld) else { return nil }
        return feld.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func bestaetigen(_ frage: String) -> Bool {
        let dialog = NSAlert()
        dialog.messageText = frage
        dialog.addButton(withTitle: "Entfernen")
        dialog.addButton(withTitle: "Abbrechen")
        vorn(dialog.window)
        return dialog.runModal() == .alertFirstButtonReturn
    }

    public static func fragen(_ frage: String, knopf: String, sonst: String = "Abbrechen") -> Bool {
        let dialog = NSAlert()
        dialog.messageText = frage
        dialog.addButton(withTitle: knopf)
        dialog.addButton(withTitle: sonst)
        vorn(dialog.window)
        return dialog.runModal() == .alertFirstButtonReturn
    }

    /// Liste zum Anhaken, alle vorbelegt; `nil` bei Abbruch.
    public static func haken(_ titel: String, _ hinweis: String, _ punkte: [String], knopf: String = "Übertragen", vorbelegt: Bool = true) -> [Int]? {
        let kaesten = punkte.map { NSButton(checkboxWithTitle: $0, target: nil, action: nil) }
        let stapel = NSStackView(views: kaesten)
        stapel.orientation = .vertical
        stapel.alignment = .leading
        for k in kaesten { k.state = vorbelegt ? .on : .off }
        stapel.frame = NSRect(origin: .zero, size: stapel.fittingSize)
        let rahmen = NSScrollView(frame: NSRect(x: 0, y: 0, width: max(360, stapel.fittingSize.width + 20),
                                                height: min(300, stapel.fittingSize.height + 4)))
        rahmen.documentView = stapel
        rahmen.hasVerticalScroller = true
        rahmen.drawsBackground = false
        guard eingabe(titel, hinweis, rahmen, knopf: knopf) else { return nil }
        return kaesten.indices.filter { kaesten[$0].state == .on }
    }

    public static func melden(_ text: String) {
        let dialog = NSAlert()
        dialog.messageText = text
        vorn(dialog.window)
        dialog.runModal()
    }
}
