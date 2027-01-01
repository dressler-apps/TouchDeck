import SwiftUI
// Aussehen, Listen und Mausrad liegen in TouchDeckKit, damit Plugins sie mitbenutzen.
@_exported import TouchDeckKit

extension EnvironmentValues {
    @Entry var moduleAus: Set<Modul> = []
}
