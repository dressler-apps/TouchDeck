// swift-tools-version: 6.0
import PackageDescription

let kit = Target.Dependency.product(name: "TouchDeckKit", package: "Kit")

/// Zielname und Ordner unter „Plugins“.
let plugins = [(ziel: "HomeAssistantPlugin", ordner: "HomeAssistant"),
               (ziel: "MesswertePlugin", ordner: "Messwerte"), (ziel: "SpeicherPlugin", ordner: "Speicher"),
               (ziel: "UhrPlugin", ordner: "Uhr"),
               (ziel: "FritzboxPlugin", ordner: "FritzBox"),
               (ziel: "SynologyPlugin", ordner: "Synology"), (ziel: "ClaudePlugin", ordner: "Claude"),
               (ziel: "DevonthinkPlugin", ordner: "DEVONthink"), (ziel: "NachrichtenPlugin", ordner: "Nachrichten"),
               (ziel: "AbfahrtenPlugin", ordner: "Abfahrten"), (ziel: "TimerPlugin", ordner: "Timer"),
               (ziel: "KalenderPlugin", ordner: "Kalender"),
               (ziel: "TonPlugin", ordner: "Ton"),
               (ziel: "AkkuPlugin", ordner: "Akku"),
               (ziel: "ZwischenablagePlugin", ordner: "Zwischenablage"),
               (ziel: "ProgrammePlugin", ordner: "Programme"),
               (ziel: "DownloadsPlugin", ordner: "Downloads"),
               (ziel: "TimeMachinePlugin", ordner: "TimeMachine"),
               (ziel: "WetterPlugin", ordner: "Wetter"),
               (ziel: "TeamsPlugin", ordner: "Teams"),
               (ziel: "SpotifyPlugin", ordner: "Spotify")]

let package = Package(
    name: "TouchDeck",
    defaultLocalization: "de",
    platforms: [.macOS(.v15)],
    // Jedes Plugin ist eine eigene Bibliothek, die die App beim Start lädt.
    products: plugins.map { .library(name: $0.ziel, type: .dynamic, targets: [$0.ziel]) },
    dependencies: [.package(path: "Kit")],
    targets: [
        .executableTarget(name: "TouchDeck", dependencies: [kit]),
        .testTarget(name: "TouchDeckTests", dependencies: ["TouchDeck", kit] + plugins.map { .target(name: $0.ziel) }),
    ] + plugins.map { .target(name: $0.ziel, dependencies: [kit], path: "Plugins/" + $0.ordner,
                                  exclude: ["lib\($0.ziel).version"]) }
)
