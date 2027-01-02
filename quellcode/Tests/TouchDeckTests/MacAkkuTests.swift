import Foundation
import Testing
@testable import TouchDeck
@testable import MacPlugin

private func felder(_ weitere: [String: Any] = [:]) -> [String: Any] {
    ["BatteryInstalled": true, "CurrentCapacity": 31, "MaxCapacity": 100, "ExternalConnected": false,
     "IsCharging": false, "FullyCharged": false, "Voltage": 11317,
     // So meldet IOKit −463 mA.
     "InstantAmperage": NSNumber(value: UInt64(bitPattern: -463))].merging(weitere) { $1 }
}

@Test func macAkkuEntlaedt() throws {
    let akku = try #require(MacAkku(felder()))
    #expect(akku.stand == 31 && akku.zustand == .entlaedt)
    #expect(abs(try #require(akku.watt) + 5.24) < 0.01)
    let g = akku.groessen()
    #expect(g["akku.entladen"]?.zahl == "5,2" && g["akku.laden"]?.zahl == "0,0")
    #expect(g["akku.zustand"]?.zahl == "entlädt" && g["akku.stand"]?.zahl == "31")
}

@Test func macAkkuAmNetzteil() throws {
    let laedt = try #require(MacAkku(felder(["ExternalConnected": true, "IsCharging": true, "InstantAmperage": 4000])))
    #expect(laedt.zustand == .laedt)
    #expect(laedt.groessen()["akku.laden"]?.zahl == "45,3" && laedt.groessen()["akku.entladen"]?.zahl == "0,0")
    #expect(MacAkku(felder(["ExternalConnected": true]))?.zustand == .gehalten)
    #expect(MacAkku(felder(["ExternalConnected": true, "FullyCharged": true]))?.zustand == .voll)
}

@Test func macAkkuUnvollstaendig() throws {
    #expect(MacAkku([:]) == nil)
    #expect(MacAkku(felder(["BatteryInstalled": false])) == nil)
    #expect(MacAkku(felder(["MaxCapacity": 0])) == nil)
    var ohneStrom = felder()
    ohneStrom["InstantAmperage"] = nil
    let akku = try #require(MacAkku(ohneStrom))
    #expect(akku.watt == nil && akku.groessen()["akku.laden"] == nil && akku.groessen()["akku.stand"] != nil)
}

@Test func macAkkuGesundheit() throws {
    let text = #"{"SPPowerDataType":[{"_name":"x"},{"sppower_battery_health_info":{"sppower_battery_cycle_count":75,"sppower_battery_health_maximum_capacity":"98 %"}}]}"#
    let g = try #require(MacAkku.gesundheit(text))
    #expect(g.prozent == 98 && g.zyklen == 75)
    #expect(MacAkku.gesundheit("") == nil && MacAkku.gesundheit(#"{"SPPowerDataType":[]}"#) == nil)
}

/// Die Gruppe „Akku“ steht nur zur Wahl, wenn der Mac einen hat.
@MainActor @Test func macAkkuInDerAuswahl() throws {
    let ohne = MesswertWahl.liste([:], titel: "x")
    #expect(!ohne.gruppen.contains("Akku") && !ohne.ziele.contains { $0.id.hasPrefix("akku.") })
    let mit = MesswertWahl.liste(try #require(MacAkku(felder())).groessen(), titel: "x")
    #expect(mit.gruppen.contains("Akku") && mit.ziele.filter { $0.gruppe == "Akku" }.count == 5)
}

/// Am echten Gerät: entweder kein Akku oder stimmige Werte samt Gesundheit.
@MainActor @Test func macAkkuLesen() async throws {
    guard Quellen.akku() != nil else { return }
    let messwerte = Messwerte()
    messwerte.messen()
    for _ in 0..<50 where messwerte.werte["akku.gesundheit"] == nil {
        try await Task.sleep(for: .milliseconds(200))
        messwerte.messen()
    }
    for (id, g) in messwerte.werte.sorted(by: { $0.key < $1.key }) where id.hasPrefix("akku.") || id == "mac.leistung" {
        print("AKKU", id, g.zahl, g.einheit, g.zusatz ?? "")
    }
    #expect(messwerte.werte.keys.filter { $0.hasPrefix("akku.") }.count == 5)
}
