import SwiftUI
import TouchDeckKit

struct UhrKachel: View {
    @Environment(\.u) private var u

    var body: some View {
        Glas(ausrichtung: .center) {
            TimelineView(.everyMinute) { t in
                VStack(spacing: 0.5 * u) {
                    Text(t.date, format: .dateTime.hour().minute()).schrift(u, 6, .bold)
                    Text(t.date, format: .dateTime.weekday(.abbreviated).day().month())
                        .schrift(u, 2.3).foregroundStyle(Theme.gedimmt)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            }
        }
    }
}
