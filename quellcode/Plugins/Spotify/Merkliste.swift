import AppKit
import ImageIO
import SwiftUI
import TouchDeckKit

/// Wie `Schiebeliste`, die Stelle liegt aber außen: Nach „Zurück“ steht die Liste wieder, wo sie war.
struct Merkliste<Element, Zeile: View>: View {
    var elemente: [Element]
    var abstand: CGFloat
    @Binding var versatz: CGFloat
    var hoehe: (Element) -> CGFloat
    var schiebt: () -> Void = {}
    @ViewBuilder var zeile: (Element) -> Zeile
    @Environment(\.u) private var u
    @State private var beginn: CGFloat?

    var body: some View {
        GeometryReader { g in
            var y: CGFloat = 0
            let oben = elemente.map { e in
                defer { y += hoehe(e) + abstand }
                return y
            }
            let gesamt = max(y - abstand, 0)
            let ende = max(gesamt - g.size.height, 0)
            let v = min(versatz, ende)
            ZStack(alignment: .topLeading) {
                Color.clear
                ForEach(elemente.indices.filter { oben[$0] + hoehe(elemente[$0]) > v && oben[$0] < v + g.size.height }, id: \.self) { i in
                    zeile(elemente[i]).frame(width: g.size.width, height: hoehe(elemente[i])).offset(y: oben[i] - v)
                }
                if ende > 0 {
                    let balken = max(g.size.height * g.size.height / gesamt, 3 * u)
                    Capsule().fill(.white.opacity(0.35)).frame(width: 0.4 * u, height: balken)
                        .offset(x: g.size.width - 0.4 * u, y: v / ende * (g.size.height - balken))
                        .allowsHitTesting(false)
                }
            }
            .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
            .contentShape(Rectangle())
            .clipped()
            .highPriorityGesture(DragGesture(minimumDistance: max(10, 2 * u), coordinateSpace: .global)
                .onChanged { d in
                    if beginn == nil { schiebt() }
                    let start = beginn ?? v
                    beginn = start
                    versatz = min(max(start - d.translation.height, 0), ende)
                }
                .onEnded { _ in beginn = nil })
            .background(Mausrad { d in versatz = min(max(v - d * 600, 0), ende) })
        }
    }
}

/// Kleines Titelbild aus dem Speicher; `AsyncImage` lädt beim Schieben jedes Mal neu.
struct Titelbild<Ersatz: View>: View {
    var adresse: String?
    @ViewBuilder var ersatz: () -> Ersatz
    @State private var bild: NSImage?

    var body: some View {
        // Ein Rahmen ohne eigene Größe, damit ein breites Bild die Zeile nicht aufbläht.
        Color.clear
            .overlay {
                if let bild = bild ?? adresse.flatMap({ Bildspeicher.bekannt($0) }) {
                    Image(nsImage: bild).resizable().scaledToFill()
                } else {
                    ersatz()
                }
            }
            .task(id: adresse) {
                bild = nil
                guard let adresse else { return }
                let neu = await Bildspeicher.laden(adresse)
                if !Task.isCancelled { bild = neu }
            }
    }
}

/// Verkleinerte Cover, höchstens rund 20 MB.
@MainActor
enum Bildspeicher {
    private static let speicher: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.totalCostLimit = 20 << 20
        return c
    }()

    static func bekannt(_ adresse: String) -> NSImage? { speicher.object(forKey: adresse as NSString) }

    static func laden(_ adresse: String) async -> NSImage? {
        if let bild = bekannt(adresse) { return bild }
        guard let url = URL(string: adresse), url.scheme == "https",
              let (daten, _) = try? await URLSession.shared.data(from: url), let klein = verkleinern(daten) else { return nil }
        let bild = NSImage(cgImage: klein, size: NSSize(width: klein.width, height: klein.height))
        speicher.setObject(bild, forKey: adresse as NSString, cost: klein.bytesPerRow * klein.height)
        return bild
    }

    private nonisolated static func verkleinern(_ daten: Data) -> CGImage? {
        guard let quelle = CGImageSourceCreateWithData(daten as CFData, nil) else { return nil }
        let wunsch = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 240] as CFDictionary
        return CGImageSourceCreateThumbnailAtIndex(quelle, 0, wunsch)
    }
}
