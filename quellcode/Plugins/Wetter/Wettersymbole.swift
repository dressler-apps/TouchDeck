import SwiftUI
import TouchDeckKit

enum Wetterlage: CaseIterable {
    case sonnig, heiter, heiterBisWolkig, bewoelkt, nebel, regen, sonneRegen, gewitter, schnee, sonneSchnee
    case klarNacht, wolkigNacht
}

/// Eigene Vektorsymbole auf einem 64×64-Raster: helle Wolken, Sonne oder Mond dahinter.
struct Wettersymbol: View {
    var lage: Wetterlage

    var body: some View {
        Canvas { ctx, groesse in
            ctx.scaleBy(x: groesse.width / 64, y: groesse.height / 64)
            switch lage {
            case .sonnig:
                sonne(&ctx, mitte: CGPoint(x: 32, y: 32), radius: 15)
            case .heiter:
                sonne(&ctx, mitte: CGPoint(x: 34, y: 27), radius: 15)
                wolke(&ctx, x: 2, y: 22, mass: 0.66)
            case .heiterBisWolkig:
                sonne(&ctx, mitte: CGPoint(x: 42, y: 21), radius: 12)
                wolke(&ctx, x: -1, y: 4)
            case .bewoelkt:
                wolke(&ctx, x: 15, y: -5, mass: 0.8, farben: Self.dunkel)
                wolke(&ctx, x: -2, y: 5)
            case .nebel:
                wolke(&ctx, x: 1, y: -6)
                for (x, y, breite) in [(10.0, 49.0, 40.0), (16, 55, 40), (10, 61, 30)] {
                    var p = Path()
                    p.move(to: CGPoint(x: x, y: y))
                    p.addLine(to: CGPoint(x: x + breite, y: y))
                    ctx.stroke(p, with: .color(Color(hex: 0xAAB8CC)), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                }
            case .regen:
                wolke(&ctx, x: 15, y: -9, mass: 0.8, farben: Self.dunkel)
                wolke(&ctx, x: -2, y: -1, farben: Self.grau)
                tropfen(&ctx, [22, 33, 44])
            case .sonneRegen:
                sonne(&ctx, mitte: CGPoint(x: 42, y: 18), radius: 12)
                wolke(&ctx, x: -1, y: -1)
                tropfen(&ctx, [24, 37])
            case .gewitter:
                wolke(&ctx, x: 15, y: -9, mass: 0.8, farben: Self.dunkel)
                wolke(&ctx, x: -2, y: -1, farben: Self.grau)
                var blitz = Path()
                blitz.addLines([CGPoint(x: 33, y: 40), CGPoint(x: 25, y: 53), CGPoint(x: 31, y: 53),
                                CGPoint(x: 28, y: 63), CGPoint(x: 40, y: 48), CGPoint(x: 33, y: 48), CGPoint(x: 38, y: 40)])
                blitz.closeSubpath()
                ctx.fill(blitz, with: .color(Theme.gold))
            case .schnee:
                wolke(&ctx, x: 15, y: -9, mass: 0.8, farben: Self.dunkel)
                wolke(&ctx, x: -2, y: -1)
                flocken(&ctx, [(21, 54), (32, 60), (43, 54)])
            case .sonneSchnee:
                sonne(&ctx, mitte: CGPoint(x: 42, y: 18), radius: 12)
                wolke(&ctx, x: -1, y: -1)
                flocken(&ctx, [(23, 55), (37, 59)])
            case .klarNacht:
                mond(&ctx, mitte: CGPoint(x: 32, y: 32), radius: 17)
            case .wolkigNacht:
                mond(&ctx, mitte: CGPoint(x: 42, y: 21), radius: 13)
                wolke(&ctx, x: -1, y: 4)
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private static let hell = [Color(hex: 0xF4F7FB), Color(hex: 0xC3CDDC)]
    private static let grau = [Color(hex: 0xC9D2E0), Color(hex: 0x95A3BA)]
    private static let dunkel = [Color(hex: 0x98A6BD), Color(hex: 0x6E7D98)]

    /// Die Wolke, verschoben um `x`/`y` und auf `mass` verkleinert, oben heller als unten.
    private func wolke(_ ctx: inout GraphicsContext, x: CGFloat, y: CGFloat, mass: CGFloat = 1, farben: [Color] = hell) {
        let pfad = Self.wolke.applying(CGAffineTransform(a: mass, b: 0, c: 0, d: mass, tx: x, ty: y))
        let r = pfad.boundingRect
        ctx.fill(pfad, with: .linearGradient(Gradient(colors: farben), startPoint: CGPoint(x: r.midX, y: r.minY),
                                             endPoint: CGPoint(x: r.midX, y: r.maxY)))
    }

    private func tropfen(_ ctx: inout GraphicsContext, _ stellen: [CGFloat]) {
        for x in stellen {
            var p = Path()
            p.move(to: CGPoint(x: x + 2, y: 50))
            p.addQuadCurve(to: CGPoint(x: x + 3, y: 59), control: CGPoint(x: x + 6, y: 56))
            p.addQuadCurve(to: CGPoint(x: x - 3, y: 59), control: CGPoint(x: x, y: 66))
            p.addQuadCurve(to: CGPoint(x: x + 2, y: 50), control: CGPoint(x: x - 4, y: 56))
            ctx.fill(p, with: .color(Theme.blau))
        }
    }

    private func flocken(_ ctx: inout GraphicsContext, _ stellen: [(CGFloat, CGFloat)]) {
        for (x, y) in stellen {
            var p = Path()
            for i in 0..<3 {
                let w = Double(i) * .pi / 3
                p.move(to: CGPoint(x: x - cos(w) * 4, y: y - sin(w) * 4))
                p.addLine(to: CGPoint(x: x + cos(w) * 4, y: y + sin(w) * 4))
            }
            ctx.stroke(p, with: .color(.white), style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
        }
    }

    private func sonne(_ ctx: inout GraphicsContext, mitte: CGPoint, radius: CGFloat) {
        var strahlen = Path()
        for i in 0..<10 {
            let w = Double(i) * .pi / 5 - .pi / 2
            strahlen.move(to: CGPoint(x: mitte.x + cos(w) * (radius + 2.5), y: mitte.y + sin(w) * (radius + 2.5)))
            strahlen.addLine(to: CGPoint(x: mitte.x + cos(w) * (radius + 7), y: mitte.y + sin(w) * (radius + 7)))
        }
        ctx.stroke(strahlen, with: .color(Color(hex: 0xFFD21F)), style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
        let kreis = Path(ellipseIn: CGRect(x: mitte.x - radius, y: mitte.y - radius, width: radius * 2, height: radius * 2))
        ctx.fill(kreis, with: .linearGradient(Gradient(colors: [Color(hex: 0xFFE93B), Color(hex: 0xFFB800)]),
                                              startPoint: CGPoint(x: mitte.x, y: mitte.y - radius),
                                              endPoint: CGPoint(x: mitte.x, y: mitte.y + radius)))
    }

    private func mond(_ ctx: inout GraphicsContext, mitte: CGPoint, radius: CGFloat) {
        func kreis(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> CGPath {
            CGPath(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2), transform: nil)
        }
        let sichel = kreis(mitte.x, mitte.y, radius).subtracting(kreis(mitte.x + radius * 0.6, mitte.y - radius * 0.35, radius * 0.85))
        ctx.fill(Path(sichel), with: .color(Color(hex: 0xFFE27A)))
    }

    static let wolke: Path = {
        var p = Path()
        p.move(to: CGPoint(x: 18, y: 50))
        p.bogen(nach: CGPoint(x: 20, y: 28), radius: 11)
        p.bogen(nach: CGPoint(x: 48, y: 25), radius: 15)
        p.bogen(nach: CGPoint(x: 47, y: 50), radius: 12.5)
        p.closeSubpath()
        return p
    }()
}

private extension Path {
    /// Kurzer Kreisbogen im Uhrzeigersinn (entspricht SVG „a r r 0 0 1“).
    mutating func bogen(nach b: CGPoint, radius: CGFloat) {
        guard let a = currentPoint else { return }
        let dx = b.x - a.x, dy = b.y - a.y
        let sehne = hypot(dx, dy)
        let r = max(radius, sehne / 2)
        let h = sqrt(max(r * r - sehne * sehne / 4, 0))
        let m = CGPoint(x: (a.x + b.x) / 2 - dy / sehne * h, y: (a.y + b.y) / 2 + dx / sehne * h)
        addArc(center: m, radius: r,
               startAngle: .radians(atan2(a.y - m.y, a.x - m.x)),
               endAngle: .radians(atan2(b.y - m.y, b.x - m.x)), clockwise: false)
    }
}
