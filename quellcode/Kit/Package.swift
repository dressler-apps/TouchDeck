// swift-tools-version: 6.0
import PackageDescription

// Gemeinsames von App und Plugins. Ein eigenes Paket, damit SwiftPM es als eine dynamische Bibliothek baut,
// die beide zur Laufzeit teilen (im selben Paket würde es in jedes Ziel hineinkopiert).
let package = Package(
    name: "TouchDeckKit",
    platforms: [.macOS(.v15)],
    products: [.library(name: "TouchDeckKit", type: .dynamic, targets: ["TouchDeckKit"])],
    // Library Evolution: Ein gebautes Plugin läuft weiter, auch wenn die Schnittstelle wächst.
    targets: [.target(name: "TouchDeckKit", swiftSettings: [.unsafeFlags(["-enable-library-evolution"])])]
)
