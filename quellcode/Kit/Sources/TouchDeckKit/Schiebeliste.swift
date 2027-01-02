import SwiftUI

/// Liste, die sich mit dem Finger schieben lässt. Der Touchscreen liefert Mausziehen, und damit scrollt
/// eine `ScrollView` unter macOS nicht. Gebaut wird nur, was sichtbar ist.
public struct Schiebeliste<Element, Zeile: View>: View {
    @Environment(\.u) private var u
    public var elemente: [Element]
    public var abstand: CGFloat
    public var hoehe: (Element) -> CGFloat
    @ViewBuilder public var zeile: (Element) -> Zeile
    @State private var versatz: CGFloat = 0
    @State private var beginn: CGFloat?

    public init(elemente: [Element], abstand: CGFloat, hoehe: @escaping (Element) -> CGFloat,
                @ViewBuilder zeile: @escaping (Element) -> Zeile) {
        (self.elemente, self.abstand, self.hoehe, self.zeile) = (elemente, abstand, hoehe, zeile)
    }

    public var body: some View {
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
            // Ab ein paar Punkten Weg gehört die Geste der Liste; ein Antippen bleibt bei der Zeile.
            .highPriorityGesture(DragGesture(minimumDistance: max(10, 2 * u), coordinateSpace: .global)
                .onChanged { d in
                    let start = beginn ?? v
                    beginn = start
                    versatz = min(max(start - d.translation.height, 0), ende)
                }
                .onEnded { _ in beginn = nil })
            .background(Mausrad { d in versatz = min(max(v - d * 600, 0), ende) })
        }
    }
}
