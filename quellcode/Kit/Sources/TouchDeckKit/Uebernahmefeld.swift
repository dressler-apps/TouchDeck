import SwiftUI

/// Text, der erst beim Übernehmen gilt, etwa eine Adresse.
public struct Uebernahmefeld: View {
    var titel: String
    var hinweis: String
    var wert: String
    var uebernehmen: (String) -> Void
    @State private var eingabe = ""

    public init(titel: String, hinweis: String, wert: String, uebernehmen: @escaping (String) -> Void) {
        (self.titel, self.hinweis, self.wert, self.uebernehmen) = (titel, hinweis, wert, uebernehmen)
    }

    public var body: some View {
        TextField(titel, text: $eingabe, prompt: Text(hinweis))
            .onSubmit { uebernehmen(eingabe) }
            .onChange(of: wert, initial: true) { eingabe = wert }
        if eingabe != wert { Button("Übernehmen") { uebernehmen(eingabe) } }
    }
}
