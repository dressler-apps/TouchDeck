import AppKit
import SwiftUI

/// Eine Fläche oder Linie eines Verlaufs.
public struct Kurve {
    public var pfad: Path
    public var fuellung: Color?
    public var strich: Color?
    public var breite: CGFloat
    public var strichelung: [CGFloat]

    public init(_ pfad: Path, fuellung: Color? = nil, strich: Color? = nil, breite: CGFloat = 1, strichelung: [CGFloat] = []) {
        (self.pfad, self.fuellung, self.strich, self.breite, self.strichelung) = (pfad, fuellung, strich, breite, strichelung)
    }
}

/// Verläufe als Vektorebenen. Ein `Canvas` hält dafür je Kachel große Grafikpuffer vor (rund 160 MB bei fünf Kacheln).
public struct Linienbild: View {
    @Environment(\.standbild) private var standbild
    private let kurven: (CGSize) -> [Kurve]

    public init(_ kurven: @escaping (CGSize) -> [Kurve]) { self.kurven = kurven }

    public var body: some View {
        if standbild {
            // Standbilder können eingebettete Ansichten nicht abbilden.
            Canvas { ctx, g in
                for k in kurven(g) {
                    if let f = k.fuellung { ctx.fill(k.pfad, with: .color(f)) }
                    if let s = k.strich {
                        ctx.stroke(k.pfad, with: .color(s), style: StrokeStyle(lineWidth: k.breite, lineJoin: .round, dash: k.strichelung))
                    }
                }
            }
        } else {
            Ebenen(kurven: kurven)
        }
    }

    private struct Ebenen: NSViewRepresentable {
        var kurven: (CGSize) -> [Kurve]

        func makeNSView(context: Context) -> Ansicht { Ansicht() }

        func updateNSView(_ view: Ansicht, context: Context) {
            view.kurven = kurven
            view.needsLayout = true
        }
    }

    private final class Ansicht: NSView {
        var kurven: ((CGSize) -> [Kurve])?

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func layout() {
            super.layout()
            guard let layer, !bounds.isEmpty else { return }
            let liste = kurven?(bounds.size) ?? []
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            while (layer.sublayers?.count ?? 0) < liste.count { layer.addSublayer(CAShapeLayer()) }
            for (i, ebene) in (layer.sublayers ?? []).enumerated() {
                guard let form = ebene as? CAShapeLayer else { continue }
                form.isHidden = i >= liste.count
                guard i < liste.count else { continue }
                let k = liste[i]
                form.path = k.pfad.cgPath
                form.fillColor = k.fuellung.map { NSColor($0).cgColor }
                form.strokeColor = k.strich.map { NSColor($0).cgColor }
                form.lineWidth = k.breite
                form.lineJoin = .round
                form.lineDashPattern = k.strichelung.isEmpty ? nil : k.strichelung.map { NSNumber(value: $0) }
                form.contentsScale = window?.backingScaleFactor ?? 2
            }
            CATransaction.commit()
        }
    }
}

extension EnvironmentValues {
    /// Für Standbilder, etwa Bildschirmfotos der Anleitung.
    @Entry public var standbild = false
}
