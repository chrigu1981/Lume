import Foundation

/// Exactly one command can be in flight. The frame is sampled after the previous
/// response, so a slow group never accumulates old colours. Stop waits for the
/// outstanding request before restoring; it never races restoration against it.
@MainActor
final class CSmartLightSession {
    private let client: any CSmartLightControlling
    private let deviceID: Int
    private let defaults: UserDefaults
    private let sample: () async -> CSmartLightCommand?
    private let sleep: () async -> Void
    private var ending = false

    init(
        client: any CSmartLightControlling, deviceID: Int, defaults: UserDefaults,
        sample: @escaping () async -> CSmartLightCommand?,
        sleep: @escaping () async -> Void = { try? await Task.sleep(for: .milliseconds(250)) }
    ) {
        self.client = client
        self.deviceID = deviceID
        self.defaults = defaults
        self.sample = sample
        self.sleep = sleep
    }

    func stop() {
        ending = true
    }

    static func restore(client: any CSmartLightControlling, defaults: UserDefaults) async throws {
        guard let data = defaults.data(forKey: CSmartLightSettings.recoveryKey) else { return }
        let recovery = try JSONDecoder().decode(CSmartLightRecovery.self, from: data)
        guard recovery.address == client.address else { throw CSmartLightError.missingState }
        try await client.apply(recovery.command, to: recovery.deviceID)
        defaults.removeObject(forKey: CSmartLightSettings.recoveryKey)
    }

    func run(didStart: () -> Void) async throws {
        try await Self.restore(client: client, defaults: defaults)
        guard !ending else { return }
        let device = try await client.device(deviceID)
        guard device.id == deviceID, device.supportsSync else { throw CSmartLightError.invalidDevice }
        guard let restore = device.restoreCommand else { throw CSmartLightError.missingState }
        guard !ending else { return }
        let recovery = CSmartLightRecovery(address: client.address, deviceID: deviceID, command: restore)
        try defaults.set(JSONEncoder().encode(recovery), forKey: CSmartLightSettings.recoveryKey)
        var failure: Error?
        do {
            didStart()
            var previous: CSmartLightCommand?
            while !ending {
                let command = await sample()
                guard !ending else { break }
                if let command, command != previous {
                    try await client.apply(command, to: deviceID)
                    previous = command
                }
                if !ending { await sleep() }
            }
        } catch { failure = error }
        // Keep recovery data if the restore fails, including after a network
        // failure. The next session/launch must restore before taking a snapshot.
        try await Self.restore(client: client, defaults: defaults)
        if let failure { throw failure }
    }
}
