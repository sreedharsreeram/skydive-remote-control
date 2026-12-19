import CoreAudio
import Foundation

// Core Audio can report an output device in the device list even when the
// process is only playing sound. Require active input as well as the route.
enum MicRoute: Equatable {
    case idle, blackHole, other

    static func read(pid: pid_t) throws -> MicRoute {
        let input = try VoiceOutput.inputDevice().id
        var pid = pid
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyTranslatePIDToProcessObject,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var process = AudioObjectID(0)
        var size = UInt32(MemoryLayout.size(ofValue: process))
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address,
            UInt32(MemoryLayout.size(ofValue: pid)), &pid, &size, &process) == noErr else {
            throw VoiceOutput.Failure("Couldn’t check Skydive’s audio process.")
        }
        guard process != kAudioObjectUnknown else { return .idle }
        address.mSelector = kAudioProcessPropertyIsRunningInput
        var active: UInt32 = 0
        guard AudioObjectGetPropertyData(process, &address, 0, nil, &size, &active) == noErr else {
            throw VoiceOutput.Failure("Couldn’t check Skydive’s microphone.")
        }
        guard active != 0 else { return .idle }
        address.mSelector = kAudioProcessPropertyDevices
        address.mScope = kAudioObjectPropertyScopeInput
        var device = AudioDeviceID(0)
        guard AudioObjectGetPropertyDataSize(process, &address, 0, nil, &size) == noErr,
              size == MemoryLayout.size(ofValue: device),
              AudioObjectGetPropertyData(process, &address, 0, nil, &size, &device) == noErr,
              device == input else { return .other }
        return .blackHole
    }
}

@MainActor
protocol VoiceTarget {
    func route() throws -> MicRoute
    func startListening() async throws
    func muteIfListening() -> Bool
}

/// One session owns only the microphone transition that it initiated.
@MainActor
final class VoiceListener {
    let target: any VoiceTarget
    private var ownsMic = false
    private var stopped = false

    init(_ target: any VoiceTarget) { self.target = target }

    func prepare() async throws {
        let route = try target.route()
        guard route != .other else { throw VoiceOutput.Failure("Skydive is using a different input. Reopen it with BlackHole 2ch selected.") }
        guard route != .blackHole else { return }
        try Task.checkCancellation()
        guard !stopped else { throw CancellationError() }
        try await target.startListening()
        ownsMic = true
        // A button press can precede the actual input stream by several seconds.
        let deadline = ContinuousClock.now + .seconds(6)
        while ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(25))
            guard !stopped else { throw CancellationError() }
            switch try target.route() {
            case .blackHole: return
            case .other: throw VoiceOutput.Failure("Skydive opened a different input. Check BlackHole 2ch.")
            case .idle: continue
            }
        }
        throw VoiceOutput.Failure("Skydive didn’t start listening. Check its microphone permission and any prompts on the Mac.")
    }

    func check() throws {
        guard !stopped, try target.route() == .blackHole else {
            throw VoiceOutput.Failure("Skydive stopped listening on BlackHole. Tap again.")
        }
    }

    func stop() -> Bool {
        stopped = true
        guard ownsMic else { return true }
        ownsMic = false
        return target.muteIfListening()
    }
}
