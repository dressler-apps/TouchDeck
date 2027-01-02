import IOKit
import SwiftUI
import TouchDeckKit

/// Akkustand von Tastatur, Maus und Trackpad. Geräte, die dem Mac keinen Stand melden, erscheinen nicht.
struct Akkustand: Equatable, Identifiable {
    var name: String
    var prozent: Int
    var id: String { name }

    static func lesen() -> [Akkustand] {
        var liste: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("AppleDeviceManagementHIDEventService"), &liste) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(liste) }
        var ergebnis: [String: Int] = [:]
        while case let dienst = IOIteratorNext(liste), dienst != 0 {
            defer { IOObjectRelease(dienst) }
            func wert(_ k: String) -> Any? { IORegistryEntryCreateCFProperty(dienst, k as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() }
            if let p = wert("BatteryPercent") as? Int, let name = wert("Product") as? String { ergebnis[name] = p }
        }
        return ergebnis.map { Akkustand(name: $0.key, prozent: $0.value) }.sorted { $0.name < $1.name }
    }
}

struct AkkuKachel: View {
    @Environment(\.u) private var u
    var daten: KachelDaten
    @State private var geraete: [Akkustand] = []

    var body: some View {
        Glas {
            VStack(alignment: .leading, spacing: 0.8 * u) {
                Ueberschrift(text: daten.titel ?? "Akku")
                if geraete.isEmpty {
                    Text("kein Gerät meldet einen Stand").schrift(u, 1.8).foregroundStyle(Theme.gedimmt)
                }
                ForEach(geraete) { g in
                    let farbe = g.prozent <= 15 ? Theme.rot : g.prozent <= 30 ? Theme.orange : Theme.gruen
                    VStack(alignment: .leading, spacing: 0.3 * u) {
                        HStack(spacing: 0.6 * u) {
                            Image(systemName: Self.zeichen(g.name)).schrift(u, 1.8)
                            Text(g.name).schrift(u, 1.6).minimumScaleFactor(0.7)
                            Spacer(minLength: 0)
                            Text("\(g.prozent) %").schrift(u, 1.8, .heavy).foregroundStyle(farbe)
                        }
                        .lineLimit(1)
                        GeometryReader { r in
                            ZStack(alignment: .leading) {
                                Capsule().fill(.white.opacity(0.1))
                                Capsule().fill(farbe).frame(width: r.size.width * CGFloat(min(max(g.prozent, 0), 100)) / 100)
                            }
                        }
                        .frame(height: 0.8 * u)
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .task {
            while !Task.isCancelled {
                geraete = Akkustand.lesen()
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }

    private static func zeichen(_ name: String) -> String {
        let n = name.lowercased()
        return n.contains("keyboard") || n.contains("tastatur") ? "keyboard" : n.contains("mouse") || n.contains("maus") ? "magicmouse"
            : n.contains("trackpad") ? "rectangle.and.hand.point.up.left" : n.contains("airpods") || n.contains("head") ? "headphones" : "battery.75percent"
    }
}
