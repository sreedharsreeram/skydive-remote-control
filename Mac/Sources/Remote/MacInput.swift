import CoreAudio
import Foundation

/// The setup window only changes the system input in response to a menu choice.
struct MacInput: Identifiable, Equatable {
    let id: AudioDeviceID
    let name: String
    let uid: String
    var isLoopback: Bool { name == "BlackHole 2ch" && uid.hasPrefix("BlackHole2ch") }

    private static let system = AudioObjectID(kAudioObjectSystemObject)
    private static var inputAddress: AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }

    static var currentID: AudioDeviceID? {
        var address = inputAddress
        var device = AudioDeviceID(0)
        var size = UInt32(MemoryLayout.size(ofValue: device))
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &device) == noErr else { return nil }
        return device
    }

    static var available: [MacInput] {
        var address = inputAddress
        address.mSelector = kAudioHardwarePropertyDevices
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var devices = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.stride)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &devices) == noErr else { return [] }
        address.mSelector = kAudioDevicePropertyStreams
        address.mScope = kAudioDevicePropertyScopeInput
        return devices.compactMap { id in
            var bytes: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(id, &address, 0, nil, &bytes) == noErr, bytes > 0,
                  let name = VoiceOutput.string(id, kAudioObjectPropertyName),
                  let uid = VoiceOutput.string(id, kAudioDevicePropertyDeviceUID) else { return nil }
            return MacInput(id: id, name: name, uid: uid)
        }
    }

    func select() -> Bool {
        guard Self.available.contains(self) else { return false }
        var address = Self.inputAddress
        var newID = id
        return AudioObjectSetPropertyData(Self.system, &address, 0, nil,
            UInt32(MemoryLayout.size(ofValue: newID)), &newID) == noErr
    }
}
