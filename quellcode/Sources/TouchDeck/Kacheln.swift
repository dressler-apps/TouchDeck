import SwiftUI

extension EnvironmentValues {
    /// Kennung des Bausteins, in dem eine Ansicht liegt.
}

struct KachelView: View {
    var kachel: Kachel
    @Environment(\.moduleAus) private var aus

    var body: some View {
        if let modul = Modul(kachel.typ), aus.contains(modul) {
            ModulAus(modul: modul)
        } else {
            inhalt.modifier(Antippen(kachel: kachel))
        }
    }

    @ViewBuilder private var inhalt: some View {
        switch kachel.typ {
        case .tasten: TastenfeldView(kachel: kachel)
        case .einzeltaste: EinzeltasteView()
        case .sqFader: FaderKachel(kachel: kachel)
        case .sqBridge: MeterbridgeKachel(kachel: kachel)
        case .sqAnsicht: AnsichtKachel(kachel: kachel)
        case .sqBank: FaderbankKachel(kachel: kachel)
        case .sqFXWahl: FXWahlKachel(kachel: kachel)
        case .sqFX: FXKachel()
        case .sqKachel: SQKachel(kachel: kachel)
        case .sqSoftKeys: SoftKeyKachel(kachel: kachel)
        case .sqSzenen: SzenenKachel()
        case .sqPlayer: PlayerKachel(multitrack: false)
        case .sqMehrspur: PlayerKachel(multitrack: true)
        default: PluginKachel(kachel: kachel)
        }
    }
}

private struct ModulAus: View {
    @Environment(\.u) private var u
    var modul: Modul

    var body: some View {
        Glas {
            Text("\(modul.name)\nist ausgeschaltet").schrift(u, 1.8).foregroundStyle(Theme.gedimmt)
                .multilineTextAlignment(.center).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
