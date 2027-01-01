import AudioToolbox
import CoreAudio
import Observation
import SwiftUI

/// Ein Tongerät in einer Richtung. `lautstaerke == nil`: macOS kann sie nicht regeln (z. B. Monitore).
public struct Tongeraet: Equatable, Identifiable {
    public var geraet: AudioDeviceID
    public var ausgabe: Bool
    public var name: String
    public var lautstaerke: Double?
    public var stumm: Bool?
    public var standard: Bool
    public var id: String { "\(geraet)-\(ausgabe)" }
}

@MainActor @Observable
public final class Ton {
    public init() {}

    public private(set) var geraete: [Tongeraet] = []

    private static func adresse(_ s: AudioObjectPropertySelector, _ ausgabe: Bool? = nil) -> AudioObjectPropertyAddress {
        let bereich = ausgabe.map { $0 ? kAudioDevicePropertyScopeOutput : kAudioDevicePropertyScopeInput } ?? kAudioObjectPropertyScopeGlobal
        return AudioObjectPropertyAddress(mSelector: s, mScope: bereich, mElement: kAudioObjectPropertyElementMain)
    }

    private static func lesen<T>(_ objekt: AudioObjectID, _ adresse: AudioObjectPropertyAddress, _ leer: T) -> T? {
        var a = adresse, wert = leer, groesse = UInt32(MemoryLayout<T>.size)
        guard AudioObjectHasProperty(objekt, &a),
              withUnsafeMutablePointer(to: &wert, { AudioObjectGetPropertyData(objekt, &a, 0, nil, &groesse, $0) }) == noErr else { return nil }
        return wert
    }

    private static func regelbar(_ objekt: AudioObjectID, _ adresse: AudioObjectPropertyAddress) -> Bool {
        var a = adresse
        var ja: DarwinBoolean = false
        return AudioObjectHasProperty(objekt, &a) && AudioObjectIsPropertySettable(objekt, &a, &ja) == noErr && ja.boolValue
    }

    private static func schreiben<T>(_ objekt: AudioObjectID, _ adresse: AudioObjectPropertyAddress, _ wert: T) {
        var a = adresse, w = wert
        _ = withUnsafePointer(to: &w) { AudioObjectSetPropertyData(objekt, &a, 0, nil, UInt32(MemoryLayout<T>.size), $0) }
    }

    public func auffrischen() {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var a = Self.adresse(kAudioHardwarePropertyDevices), groesse: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &a, 0, nil, &groesse) == noErr else { return }
        var ids = [AudioDeviceID](repeating: 0, count: Int(groesse) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(system, &a, 0, nil, &groesse, &ids) == noErr else { return }
        let ausgabe = Self.lesen(system, Self.adresse(kAudioHardwarePropertyDefaultOutputDevice), AudioDeviceID(0))
        let eingabe = Self.lesen(system, Self.adresse(kAudioHardwarePropertyDefaultInputDevice), AudioDeviceID(0))
        var neu: [Tongeraet] = []
        for id in ids {
            var n = Self.adresse(kAudioObjectPropertyName), name: Unmanaged<CFString>?, g = UInt32(MemoryLayout<CFString?>.size)
            guard AudioObjectGetPropertyData(id, &n, 0, nil, &g, &name) == noErr, let text = name?.takeRetainedValue() as String? else { continue }
            for richtung in [true, false] {
                var s = Self.adresse(kAudioDevicePropertyStreams, richtung), z: UInt32 = 0
                guard AudioObjectGetPropertyDataSize(id, &s, 0, nil, &z) == noErr, z > 0 else { continue }
                let laut = Self.adresse(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, richtung)
                let stumm = Self.adresse(kAudioDevicePropertyMute, richtung)
                neu.append(Tongeraet(geraet: id, ausgabe: richtung, name: text,
                                     lautstaerke: Self.regelbar(id, laut) ? Self.lesen(id, laut, Float32(0)).map(Double.init) : nil,
                                     stumm: Self.regelbar(id, stumm) ? Self.lesen(id, stumm, UInt32(0)).map { $0 != 0 } : nil,
                                     standard: id == (richtung ? ausgabe : eingabe)))
            }
        }
        neu.sort { ($0.ausgabe ? 0 : 1, $0.name) < ($1.ausgabe ? 0 : 1, $1.name) }
        if neu != geraete { geraete = neu }
    }

    public func lautstaerke(_ g: Tongeraet, _ wert: Double) {
        guard !Sperre.aktiv else { return }
        Self.schreiben(g.geraet, Self.adresse(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, g.ausgabe), Float32(min(max(wert, 0), 1)))
        auffrischen()
    }

    public func stummschalten(_ g: Tongeraet) {
        guard !Sperre.aktiv else { return }
        guard let stumm = g.stumm else { return }
        Self.schreiben(g.geraet, Self.adresse(kAudioDevicePropertyMute, g.ausgabe), UInt32(stumm ? 0 : 1))
        auffrischen()
    }

    public func alsStandard(_ g: Tongeraet) {
        guard !Sperre.aktiv else { return }
        let s = g.ausgabe ? kAudioHardwarePropertyDefaultOutputDevice : kAudioHardwarePropertyDefaultInputDevice
        Self.schreiben(AudioObjectID(kAudioObjectSystemObject), Self.adresse(s), g.geraet)
        auffrischen()
    }
}

