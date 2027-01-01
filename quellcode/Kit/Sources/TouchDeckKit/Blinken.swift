import SwiftUI

/// Rot, das im Sekundentakt an- und ausgeht.
public struct Blinken: View {
    @Environment(\.u) private var u

    public init() {}

    public var body: some View { Blinkrahmen() }
}

/// Eigener Typ aus demselben Grund wie `Glasrahmen`.
private struct Blinkrahmen: View {
    @Environment(\.u) private var u
    @Environment(\.rahmenmass) private var rahmenmass

    var body: some View {
        let mass = rahmenmass ?? u
        TimelineView(.periodic(from: .now, by: 0.8)) { t in
            let an = Int(t.date.timeIntervalSinceReferenceDate / 0.8) % 2 == 0
            RoundedRectangle(cornerRadius: 2.4 * mass)
                .fill(Theme.rot.opacity(an ? 0.35 : 0))
                .strokeBorder(Theme.rot.opacity(an ? 1 : 0.25), lineWidth: 0.6 * mass)
        }
        .allowsHitTesting(false)
    }
}
