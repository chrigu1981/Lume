import Foundation

nonisolated enum CSmartLightError: Error, LocalizedError, Equatable {
    case invalidAddress, unauthorized, requestFailed, invalidDevice, missingState, saveFailed

    var errorDescription: String? {
        switch self {
        case .invalidAddress: "Verwende HTTPS oder eine lokale HTTP-Adresse ohne Zugangsdaten oder Abfrageparameter."
        case .unauthorized: "Die CSmart-Anmeldung ist fehlgeschlagen oder der Zugriff auf die Lichtgruppe fehlt."
        case .requestFailed: "CSmart konnte den Befehl nicht abschließen. Prüfe die Verbindung und die Lichtgruppe."
        case .invalidDevice: "Wähle eine erreichbare, entsperrte Zigbee-Lichtgruppe mit Farb- und Helligkeitssteuerung."
        case .missingState: "Der vorherige Gruppenstatus fehlt. Aktualisiere das Licht zuerst in CSmart."
        case .saveFailed: "Die CSmart-Verbindung konnte nicht sicher gespeichert werden."
        }
    }
}

nonisolated struct CSmartLightDevice: Codable, Identifiable, Equatable {
    var id: Int
    var name: String?
    var room: String?
    var serviceType: String?
    var characteristicString: String?
    var status: Int?
    var brightness: Int?
    var rgbColorsString: String?
    var colorTemperature: Int?
    var online: Bool?
    var enabled: Int?
    var locked: Int?

    var supportsSync: Bool {
        let features = Set((characteristicString ?? "").split(separator: ",").map(String.init))
        return serviceType == "zigbee2mqtt" && features.contains("color") && features.contains("dim")
            && online != false && enabled != 0 && locked != 1
    }

    var title: String {
        [name ?? "Light \(id)", room].compactMap(\.self).joined(separator: " · ")
    }

    var restoreCommand: CSmartLightCommand? {
        guard let status, status == 0 || status == 1 else { return nil }
        if status == 0 { return CSmartLightCommand(status: 0) }
        guard let brightness, (1 ... 100).contains(brightness) else { return nil }
        let colors = rgbColorsString?.split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
        if let colors, colors.count == 3, colors.allSatisfy({ (0 ... 255).contains($0) }) {
            return CSmartLightCommand(status: 1, brightness: brightness, colors: colors)
        }
        if let colorTemperature, (153 ... 454).contains(colorTemperature) {
            return CSmartLightCommand(status: 1, brightness: brightness, colorTemperature: colorTemperature)
        }
        return nil
    }
}

nonisolated struct CSmartLightCommand: Codable, Equatable {
    var status: Int = 1
    var brightness: Int?
    var colors: [Int]?
    var colorTemperature: Int?

    /// Zigbee's colour describes chromaticity; brightness is sent separately.
    static func rgb(red: Double, green: Double, blue: Double) -> Self {
        let components = [red, green, blue].map { $0.isFinite ? min(max($0, 0), 1) : 0 }
        let peak = components.max() ?? 0
        return Self(
            brightness: max(1, Int((peak * 100).rounded())),
            colors: components.map { peak > 0 ? Int(($0 / peak * 255).rounded()) : 0 }
        )
    }
}

nonisolated struct CSmartLightConnection: Codable, CustomStringConvertible, CustomDebugStringConvertible {
    var address: String
    var token: String

    var description: String {
        "CSmartLightConnection(redacted)"
    }

    var debugDescription: String {
        description
    }

    static func normalizedAddress(_ input: String) throws -> URL {
        guard var parts = URLComponents(string: input.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = parts.scheme?.lowercased(), let host = parts.host?.lowercased(),
              !host.isEmpty, parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil
        else { throw CSmartLightError.invalidAddress }
        let octets = host.split(separator: ".").compactMap { Int($0) }
        let privateIPv4 = host.split(separator: ".", omittingEmptySubsequences: false).count == 4
            && octets.count == 4 && octets.allSatisfy { (0 ... 255).contains($0) }
            && (octets[0] == 10 || octets[0] == 127 || (octets[0] == 192 && octets[1] == 168)
                || (octets[0] == 172 && (16 ... 31).contains(octets[1])) || (octets[0] == 169 && octets[1] == 254))
        let local = privateIPv4 || host == "localhost" || host.hasSuffix(".local")
            || host == "[::1]" || host == "::1"
        guard scheme == "https" || (scheme == "http" && local) else { throw CSmartLightError.invalidAddress }
        parts.path = parts.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if !parts.path.isEmpty { parts.path = "/" + parts.path }
        guard let url = parts.url else { throw CSmartLightError.invalidAddress }
        return url
    }
}

nonisolated struct CSmartLightRecovery: Codable {
    var address: String
    var deviceID: Int
    var command: CSmartLightCommand
}

nonisolated enum CSmartLightSettings {
    static let enabledKey = "player.csmart.enabled"
    static let intensityKey = "player.csmart.intensity"
    static let deviceKey = "csmart.light.device"
    static let deviceNameKey = "csmart.light.name"
    static let recoveryKey = "csmart.light.restore"
}
