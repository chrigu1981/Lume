import Foundation

@MainActor
protocol CSmartLightControlling {
    var address: String { get }
    func device(_ id: Int) async throws -> CSmartLightDevice
    func apply(_ command: CSmartLightCommand, to id: Int) async throws
}

/// Header authentication keeps the token out of URLs and diagnostic exports.
/// Redirects are refused so a server cannot forward credentials to another host.
final nonisolated class CSmartLightClient: @unchecked Sendable {
    let connection: CSmartLightConnection
    private let baseURL: URL
    private let session: URLSession

    init(connection: CSmartLightConnection, configuration: URLSessionConfiguration = .ephemeral) throws {
        baseURL = try CSmartLightConnection.normalizedAddress(connection.address)
        self.connection = connection
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        session = URLSession(configuration: configuration, delegate: CSmartLightRedirectPolicy(), delegateQueue: nil)
    }

    deinit { session.invalidateAndCancel() }

    func devices() async throws -> [CSmartLightDevice] {
        try await request("devices", method: "GET", body: nil, as: [CSmartLightDevice].self)
    }

    func device(_ id: Int) async throws -> CSmartLightDevice {
        try await request("devices/\(id)", method: "GET", body: nil, as: CSmartLightDevice.self)
    }

    func apply(_ command: CSmartLightCommand, to id: Int) async throws {
        let _: CSmartLightDevice = try await request(
            "devices/\(id)/control", method: "POST", body: JSONEncoder().encode(command), as: CSmartLightDevice.self
        )
    }

    func login(username: String, password: String) async throws -> String {
        struct Credentials: Encodable { var username: String; var password: String }
        struct User: Decodable { var token: String? }
        let user = try await request(
            "user/login", method: "POST",
            body: JSONEncoder().encode(Credentials(username: username.trimmingCharacters(in: .whitespaces), password: password)),
            as: User.self
        )
        guard let token = user.token, !token.isEmpty else { throw CSmartLightError.unauthorized }
        return token
    }

    private func request<T: Decodable>(_ path: String, method: String, body: Data?, as type: T.Type) async throws -> T {
        var request = URLRequest(url: baseURL.appendingPathComponent(path))
        request.httpMethod = method
        request.httpBody = body
        request.timeoutInterval = 8
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !connection.token.isEmpty { request.setValue(connection.token, forHTTPHeaderField: "TempAuthorization") }
        do {
            let (data, response) = try await session.data(for: request)
            guard let response = response as? HTTPURLResponse else { throw CSmartLightError.requestFailed }
            if response.statusCode == 401 || response.statusCode == 403 { throw CSmartLightError.unauthorized }
            guard (200 ..< 300).contains(response.statusCode) else { throw CSmartLightError.requestFailed }
            return try JSONDecoder().decode(type, from: data)
        } catch let error as CSmartLightError {
            throw error
        } catch {
            throw CSmartLightError.requestFailed
        }
    }
}

private final nonisolated class CSmartLightRedirectPolicy: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _: URLSession, task _: URLSessionTask,
        willPerformHTTPRedirection _: HTTPURLResponse, newRequest _: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

extension CSmartLightClient: CSmartLightControlling {
    var address: String {
        connection.address
    }
}
