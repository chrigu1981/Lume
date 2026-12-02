import Foundation
import Testing
#if canImport(CSmartLightSyncCore)
    @testable import CSmartLightSyncCore
#else
    @testable import Lume
#endif

@Suite(.timeLimit(.minutes(1)))
@MainActor
struct CSmartLightSyncTests {
    private func defaults() -> UserDefaults {
        UserDefaults(suiteName: "lume.csmart.tests.\(UUID().uuidString)") ?? .standard
    }

    @Test func `address validation`() throws {
        #expect(try CSmartLightConnection.normalizedAddress(" https://home.example/csmart/ ").absoluteString == "https://home.example/csmart")
        #expect(try CSmartLightConnection.normalizedAddress("http://192.168.1.10:8181").host == "192.168.1.10")
        for input in [
            "http://example.com",
            "http://192.x.168.1.1",
            "https://user:secret@example.com",
            "https://example.com?token=secret",
            "file:///tmp/x",
            "https://example.com#token"
        ] {
            #expect(throws: CSmartLightError.self) { try CSmartLightConnection.normalizedAddress(input) }
        }
    }

    @Test func `separates brightness from chromaticity`() {
        let value = CSmartLightCommand.rgb(red: 0.2, green: 0.1, blue: 0)
        #expect(value.brightness == 20)
        #expect(value.colors == [255, 128, 0])
        #expect(CSmartLightCommand.rgb(red: .nan, green: -.infinity, blue: 2).colors == [0, 0, 255])
    }

    @Test func `restores off without turning on`() throws {
        var device = FakeCSmartLightClient.light
        device.status = 0
        device.brightness = nil
        device.rgbColorsString = nil
        #expect(try #require(device.restoreCommand) == CSmartLightCommand(status: 0))
        device.status = nil
        #expect(device.restoreCommand == nil)
    }

    @Test func `refuses locked and non zigbee devices`() {
        var device = FakeCSmartLightClient.light
        #expect(device.supportsSync)
        device.locked = 1
        #expect(!device.supportsSync)
        device.locked = 0
        device.serviceType = "tuya"
        #expect(!device.supportsSync)
    }

    @Test func `stop waits for inflight write then restores`() async throws {
        let client = FakeCSmartLightClient()
        let store = defaults()
        let command = CSmartLightCommand.rgb(red: 0, green: 0, blue: 0.4)
        var release: CheckedContinuation<Void, Never>?
        var samples = 0
        client.onApply = { index in
            if index == 1 { await withCheckedContinuation { release = $0 } }
        }
        let session = CSmartLightSession(client: client, deviceID: 305, defaults: store, sample: {
            samples += 1
            return command
        }, sleep: {})
        let task = Task { try await session.run {} }
        for _ in 0 ..< 500 where release == nil {
            try await Task.sleep(for: .milliseconds(1))
        }
        let continuation = try #require(release)
        session.stop()
        #expect(client.commands == [command])
        #expect(store.data(forKey: CSmartLightSettings.recoveryKey) != nil)
        continuation.resume()
        try await task.value
        #expect(samples == 1)
        #expect(client.commands == [command, FakeCSmartLightClient.light.restoreCommand])
        #expect(store.data(forKey: CSmartLightSettings.recoveryKey) == nil)
    }

    @Test func `unchanged frames are not sent again`() async throws {
        let client = FakeCSmartLightClient()
        let command = CSmartLightCommand.rgb(red: 0.4, green: 0, blue: 0)
        var samples = 0
        var session: CSmartLightSession?
        session = CSmartLightSession(client: client, deviceID: 305, defaults: defaults(), sample: {
            samples += 1
            if samples == 4 { session?.stop() }
            return command
        }, sleep: {})
        try await session?.run {}
        #expect(client.commands.count == 2) // One colour, then restoration.
        #expect(samples == 4)
    }

    @Test func `failed write stops and restores`() async throws {
        let client = FakeCSmartLightClient()
        client.failures = [1]
        let store = defaults()
        let session = CSmartLightSession(client: client, deviceID: 305, defaults: store, sample: {
            .rgb(red: 0.5, green: 0, blue: 0)
        }, sleep: {})
        await #expect(throws: CSmartLightError.self) { try await session.run {} }
        #expect(client.commands.count == 2)
        #expect(client.commands.last == FakeCSmartLightClient.light.restoreCommand)
        #expect(store.data(forKey: CSmartLightSettings.recoveryKey) == nil)
    }

    @Test func `failed restore is kept for next launch`() async throws {
        let client = FakeCSmartLightClient()
        client.failures = [1, 2]
        let store = defaults()
        let session = CSmartLightSession(client: client, deviceID: 305, defaults: store, sample: {
            .rgb(red: 0.5, green: 0, blue: 0)
        }, sleep: {})
        await #expect(throws: CSmartLightError.self) { try await session.run {} }
        #expect(store.data(forKey: CSmartLightSettings.recoveryKey) != nil)
        client.failures = []
        try await CSmartLightSession.restore(client: client, defaults: store)
        #expect(store.data(forKey: CSmartLightSettings.recoveryKey) == nil)
    }

    @Test func `recovery cannot be applied to another server`() async throws {
        let client = FakeCSmartLightClient()
        let store = defaults()
        let value = CSmartLightRecovery(address: "https://different.example", deviceID: 305, command: .init(status: 0))
        try store.set(JSONEncoder().encode(value), forKey: CSmartLightSettings.recoveryKey)
        await #expect(throws: CSmartLightError.self) { try await CSmartLightSession.restore(client: client, defaults: store) }
        #expect(client.commands.isEmpty)
        #expect(store.data(forKey: CSmartLightSettings.recoveryKey) != nil)
    }

    @Test func `missing group state never changes light`() async throws {
        let client = FakeCSmartLightClient()
        client.deviceValue.status = nil
        let session = CSmartLightSession(client: client, deviceID: 305, defaults: defaults(), sample: {
            .rgb(red: 1, green: 0, blue: 0)
        }, sleep: {})
        await #expect(throws: CSmartLightError.self) { try await session.run {} }
        #expect(client.commands.isEmpty)
    }

    @Test func `samples newest colour only after previous response`() async throws {
        let client = FakeCSmartLightClient()
        var current = CSmartLightCommand.rgb(red: 0.5, green: 0, blue: 0)
        let latest = CSmartLightCommand.rgb(red: 0, green: 0, blue: 0.5)
        var session: CSmartLightSession?
        client.onApply = { index in
            if index == 1 { current = latest }
            if index == 2 { session?.stop() }
        }
        session = CSmartLightSession(client: client, deviceID: 305, defaults: defaults(), sample: { current }, sleep: {})
        try await session?.run {}
        #expect(client.commands.prefix(2) == [.rgb(red: 0.5, green: 0, blue: 0), latest])
    }

    @Test func `stop before start never touches light`() async throws {
        let client = FakeCSmartLightClient()
        let session = CSmartLightSession(client: client, deviceID: 305, defaults: defaults(), sample: { nil })
        session.stop()
        try await session.run {}
        #expect(client.commands.isEmpty)
    }

    @Test func `http control uses header and combined payload`() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [CSmartLightTestURLProtocol.self]
        let client = try CSmartLightClient(connection: .init(address: "https://csmart.test/api", token: "test-token"), configuration: configuration)
        let command = CSmartLightCommand.rgb(red: 0.4, green: 0.2, blue: 0)
        try await client.apply(command, to: 305)
        #expect(CSmartLightTestURLProtocol.lastRequest?.url?.absoluteString == "https://csmart.test/api/devices/305/control")
        #expect(CSmartLightTestURLProtocol.lastRequest?.httpMethod == "POST")
        #expect(CSmartLightTestURLProtocol.lastRequest?.value(forHTTPHeaderField: "TempAuthorization") == "test-token")
        #expect(CSmartLightTestURLProtocol.lastBody.flatMap { try? JSONDecoder().decode(CSmartLightCommand.self, from: $0) } == command)
    }
}

private final nonisolated class CSmartLightTestURLProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    private nonisolated(unsafe) static var captured: URLRequest?
    private nonisolated(unsafe) static var body: Data?
    static var lastRequest: URLRequest? {
        lock.withLock { captured }
    }

    static var lastBody: Data? {
        lock.withLock { body }
    }

    override static func canInit(with _: URLRequest) -> Bool {
        true
    }

    override static func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        var data = request.httpBody
        if data == nil, let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            var result = Data()
            var buffer = [UInt8](repeating: 0, count: 1024)
            while stream.hasBytesAvailable {
                let count = stream.read(&buffer, maxLength: buffer.count)
                if count <= 0 { break }
                result.append(contentsOf: buffer.prefix(count))
            }
            data = result
        }
        Self.lock.withLock { Self.captured = request; Self.body = data }
        guard let url = request.url, let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil) else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data("{\"id\":305}".utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@MainActor
private final class FakeCSmartLightClient: CSmartLightControlling {
    static let light = CSmartLightDevice(
        id: 305, name: "Hue Gruppe", room: "Wohnzimmer", serviceType: "zigbee2mqtt",
        characteristicString: "color,dim,lightbulb,colorTemperature", status: 1,
        brightness: 70, rgbColorsString: "255,160,80", online: true
    )
    var address = "https://csmart.test"
    var deviceValue = light
    var commands: [CSmartLightCommand] = []
    var failures: Set<Int> = []
    var onApply: ((Int) async -> Void)?
    func device(_: Int) async throws -> CSmartLightDevice {
        deviceValue
    }

    func apply(_ command: CSmartLightCommand, to _: Int) async throws {
        commands.append(command)
        let index = commands.count
        await onApply?(index)
        if failures.contains(index) { throw CSmartLightError.requestFailed }
    }
}
