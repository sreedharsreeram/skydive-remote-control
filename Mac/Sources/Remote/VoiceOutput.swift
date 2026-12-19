import AudioToolbox
import CoreAudio
import Foundation

/// The user selects BlackHole as input. Only this playback queue goes to its output.
final class VoiceOutput {
    struct Failure: Error {
        let message: String
        init(_ message: String) { self.message = message }
    }

    private static func string(_ id: AudioDeviceID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout.size(ofValue: value))
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }

    static func inputDevice() throws -> (id: AudioDeviceID, uid: String) {
        var device = AudioDeviceID(0)
        var size = UInt32(MemoryLayout.size(ofValue: device))
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil,
                                         &size, &device) == noErr,
              string(device, kAudioObjectPropertyName) == "BlackHole 2ch",
              let uid = string(device, kAudioDevicePropertyDeviceUID), uid.hasPrefix("BlackHole2ch") else {
            throw Failure("Set Mac System Settings → Sound → Input to BlackHole 2ch, then reopen Skydive.")
        }
        return (device, uid)
    }

    // AudioQueueStop waits for its callbacks, so they cannot run on the
    // caller's queue. Keep only the reusable buffers in callback-owned state.
    private final class Pool: @unchecked Sendable {
        private let lock = NSLock()
        private var storage: [AudioQueueBufferRef] = []
        func put(_ buffer: AudioQueueBufferRef) { lock.withLock { storage.append(buffer) } }
        func take() -> AudioQueueBufferRef? { lock.withLock { storage.popLast() } }
    }
    private var queue: AudioQueueRef?
    private let pool = Pool()
    private var count = 0
    private var started = false
    private let uid: String

    init() throws {
        uid = try Self.inputDevice().uid
        var format = AudioStreamBasicDescription(mSampleRate: 16_000, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked,
            mBytesPerPacket: 2, mFramesPerPacket: 1, mBytesPerFrame: 2, mChannelsPerFrame: 1,
            mBitsPerChannel: 16, mReserved: 0)
        var handle: AudioQueueRef?
        let callbacks = DispatchQueue(label: "SkydiveRemote.audio")
        let result = AudioQueueNewOutputWithDispatchQueue(&handle, &format, 0, callbacks) { [pool] _, buffer in
            pool.put(buffer)
        }
        guard result == noErr, let handle else { throw Failure("Couldn’t open the audio queue.") }
        queue = handle
        var target = uid as CFString
        let status = withUnsafePointer(to: &target) {
            AudioQueueSetProperty(handle, kAudioQueueProperty_CurrentDevice, $0,
                                  UInt32(MemoryLayout<CFString>.size))
        }
        guard status == noErr, pinned(handle) else { throw Failure("Couldn’t route audio to BlackHole 2ch.") }
        for _ in 0..<10 {
            var buffer: AudioQueueBufferRef?
            guard AudioQueueAllocateBuffer(handle, 640, &buffer) == noErr, let buffer else {
                throw Failure("Couldn’t allocate audio buffers.")
            }
            pool.put(buffer)
        }
    }

    private func pinned(_ queue: AudioQueueRef) -> Bool {
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout.size(ofValue: value))
        guard AudioQueueGetProperty(queue, kAudioQueueProperty_CurrentDevice, &value, &size) == noErr,
              let value else { return false }
        return value.takeRetainedValue() as String == uid
    }

    func enqueue(_ data: Data) throws {
        guard data.count == 640, let queue, let buffer = pool.take(), pinned(queue) else {
            throw Failure("Audio route changed or audio fell behind. Hold again.")
        }
        data.copyBytes(to: buffer.pointee.mAudioData.assumingMemoryBound(to: UInt8.self), count: data.count)
        buffer.pointee.mAudioDataByteSize = UInt32(data.count)
        guard AudioQueueEnqueueBuffer(queue, buffer, 0, nil) == noErr else {
            throw Failure("Audio queue failed.")
        }
        count += 1
        if !started && count >= 2 {
            guard AudioQueueStart(queue, nil) == noErr else { throw Failure("BlackHole playback failed.") }
            started = true
        }
    }

    deinit {
        if let queue {
            AudioQueueStop(queue, true)
            AudioQueueDispose(queue, true)
        }
    }
}
