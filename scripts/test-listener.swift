import Foundation

@MainActor
private final class SimulatedMic: VoiceTarget {
    var input: MicRoute = .idle
    var starts = 0
    var mutes = 0
    var refused = false
    var muted = true

    func route() throws -> MicRoute { input }
    func startListening() async throws {
        if refused { throw VoiceOutput.Failure("Permission denied") }
        starts += 1
    }
    func muteIfListening() -> Bool {
        mutes += 1
        return muted
    }
}

@main
struct ListenerTests {
    @MainActor
    static func main() async throws {
        let active = SimulatedMic()
        active.input = .blackHole
        let existing = VoiceListener(active)
        try await existing.prepare()
        precondition(existing.stop() && active.starts == 0 && active.mutes == 0)

        let wrong = SimulatedMic()
        wrong.input = .other
        do {
            try await VoiceListener(wrong).prepare()
            fatalError("Allowed another input")
        } catch is VoiceOutput.Failure {}
        precondition(wrong.starts == 0)

        let blocked = SimulatedMic()
        blocked.refused = true
        let refused = VoiceListener(blocked)
        do {
            try await refused.prepare()
            fatalError("Ignored permission denial")
        } catch is VoiceOutput.Failure {}
        precondition(refused.stop() && blocked.mutes == 0)

        let mic = SimulatedMic()
        let session = VoiceListener(mic)
        let start = Task { try await session.prepare() }
        while mic.starts == 0 { await Task.yield() }
        try await Task.sleep(for: .milliseconds(140))
        mic.input = .blackHole
        try await start.value
        try session.check()
        mic.input = .idle
        do {
            try session.check()
            fatalError("Missed input loss")
        } catch is VoiceOutput.Failure {}
        precondition(session.stop() && session.stop() && mic.mutes == 1)

        let pending = SimulatedMic()
        let hold = VoiceListener(pending)
        let connecting = Task { try await hold.prepare() }
        while pending.starts == 0 { await Task.yield() }
        connecting.cancel()
        pending.muted = false
        precondition(!hold.stop() && pending.mutes == 1)
        do {
            try await connecting.value
            fatalError("Ready after disconnect")
        } catch is CancellationError {}
        print("Listener ownership, routing, refusal, input loss, cancellation and mute failure checks passed.")
    }
}
