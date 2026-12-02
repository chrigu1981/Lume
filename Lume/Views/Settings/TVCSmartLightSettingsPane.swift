#if os(tvOS)
    import SwiftUI

    struct TVCSmartLightSettingsPane: View {
        @AppStorage(CSmartLightSettings.enabledKey) private var enabled = false
        @AppStorage(CSmartLightSettings.deviceKey) private var deviceID = 0
        @AppStorage(CSmartLightSettings.deviceNameKey) private var deviceName = ""
        @AppStorage(CSmartLightSettings.intensityKey) private var intensityRaw = "moderate"
        @State private var address = ""
        @State private var username = ""
        @State private var password = ""
        @State private var connected = false
        @State private var busy = false
        @State private var devices: [CSmartLightDevice] = []
        @State private var errorMessage: String?
        @State private var controller = CSmartLightSyncController.shared
        @State private var showsSensitivityNotice = false
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        private var intensity: HueIntensity {
            HueIntensity(rawValue: intensityRaw) ?? .moderate
        }

        var body: some View {
            VStack(alignment: .leading, spacing: 24) {
                TVSettingsSectionLabel("CSmart · Lichtsynchronisierung")
                TVOptionToggleRow(title: "Licht mit dem Bild synchronisieren", isOn: Binding(
                    get: { enabled }, set: setEnabled
                ))
                .disabled(!connected || deviceID == 0 || busy)

                TVOptionCycleRow(title: "Intensität", valueLabel: intensity.settingsTitle) {
                    let levels: [HueIntensity] = [.subtle, .moderate, .high, .intense]
                    intensityRaw = levels[((levels.firstIndex(of: intensity) ?? 1) + 1) % levels.count].rawValue
                }

                Text("Die gewählte Zigbee-Gruppe folgt der mittleren Bildfarbe. Bis zu vier Aktualisierungen pro Sekunde; alle Lampen der Gruppe zeigen dieselbe Farbe. " +
                    "Lume stellt beim Beenden den von CSmart gemeldeten Gruppenstatus wieder her. Unterschiedliche Ausgangsfarben einzelner Lampen werden dabei nicht gespeichert.")
                    .font(.system(size: 20)).foregroundStyle(.secondary)

                if connected {
                    connectedSection
                } else {
                    connectionSection
                }

                if controller.isRunning {
                    Text("CSmart-Synchronisierung aktiv").foregroundStyle(.secondary)
                }
                if let message = errorMessage ?? controller.errorMessage {
                    Text(verbatim: message).foregroundStyle(.red).font(.system(size: 20))
                }
                Text("Die Bildauswertung unterstützt AetherEngine, LumeEngine und KSPlayer. " +
                    "Mit AVPlayer, VLC oder beim Casting werden keine Bildfarben ausgegeben. Ohne Wiedergabe bleibt das Licht unverändert.")
                    .font(.system(size: 20)).foregroundStyle(.secondary)
            }
            .onAppear {
                if let connection = CSmartLightCredentialStore().load() {
                    address = connection.address
                    connected = true
                }
            }
            .hueSensitivityNotice(isPresented: $showsSensitivityNotice) { enableSync() }
        }

        private var connectionSection: some View {
            VStack(alignment: .leading, spacing: 16) {
                TVSettingsSectionLabel("Mit CSmart verbinden")
                TVSettingsField(title: "Serveradresse", placeholder: "https://csmart.example", text: $address, contentType: .URL)
                    .keyboardType(.URL)
                TVSettingsField(title: "Benutzername", placeholder: "Benutzername", text: $username, contentType: .username)
                TVSettingsField(title: "Passwort", placeholder: "Passwort", text: $password, isSecure: true, contentType: .password)
                TVSettingsActionRow("Anmelden und Gruppen laden", systemImage: "network", isBusy: busy) {
                    Task { await connect() }
                }
                .disabled(busy || address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || username.isEmpty || password.isEmpty)
                Text("Dein Passwort wird nur zur Anmeldung verwendet. Der Zugangstoken bleibt im Schlüsselbund dieses Apple TV.")
                    .font(.system(size: 20)).foregroundStyle(.secondary)
            }
            .disabled(busy)
        }

        private var connectedSection: some View {
            VStack(alignment: .leading, spacing: 12) {
                TVSettingsSectionLabel("Zigbee-Licht oder Gruppe")
                if !deviceName.isEmpty { Text(verbatim: deviceName).font(.system(size: 22)) }
                TVSettingsActionRow("Gruppen neu laden", systemImage: "arrow.clockwise", isBusy: busy) {
                    Task { await loadDevices() }
                }
                .disabled(busy || enabled)
                ForEach(devices) { device in
                    Button {
                        deviceID = device.id
                        deviceName = device.title
                    } label: {
                        HStack {
                            Text(verbatim: device.title)
                            Spacer()
                            if device.id == deviceID { Image(systemName: "checkmark") }
                        }
                    }
                    .buttonStyle(TVSettingsRowButtonStyle())
                    .disabled(enabled || busy)
                }
                TVSettingsActionRow("Verbindung entfernen", systemImage: "trash", isBusy: busy) {
                    Task { await disconnect() }
                }
                .disabled(busy)
            }
        }

        private func setEnabled(_ value: Bool) {
            if value {
                guard PremiumManager.shared.isPremium else { return }
                showsSensitivityNotice = true
            } else {
                enabled = false
                controller.stop()
            }
        }

        private func enableSync() {
            enabled = true
            controller.startIfEligible(reduceMotion: reduceMotion)
        }

        private func connect() async {
            busy = true
            errorMessage = nil
            defer { busy = false; password = "" }
            do {
                let url = try CSmartLightConnection.normalizedAddress(address)
                let anonymous = try CSmartLightClient(connection: .init(address: url.absoluteString, token: ""))
                let token = try await anonymous.login(username: username, password: password)
                let connection = CSmartLightConnection(address: url.absoluteString, token: token)
                let client = try CSmartLightClient(connection: connection)
                let lights = try await client.devices().filter(\.supportsSync)
                guard !lights.isEmpty else { throw CSmartLightError.invalidDevice }
                try CSmartLightCredentialStore().save(connection)
                connected = true
                address = url.absoluteString
                devices = lights.sorted { $0.title < $1.title }
                if let group = lights.first(where: { $0.name == "Hue Gruppe" && $0.room == "Wohnzimmer" }) {
                    deviceID = group.id
                    deviceName = group.title
                }
            } catch { errorMessage = (error as? CSmartLightError ?? .requestFailed).localizedDescription }
        }

        private func loadDevices() async {
            busy = true
            errorMessage = nil
            defer { busy = false }
            do {
                guard let connection = CSmartLightCredentialStore().load() else { throw CSmartLightError.unauthorized }
                devices = try await CSmartLightClient(connection: connection).devices()
                    .filter(\.supportsSync).sorted { $0.title < $1.title }
            } catch { errorMessage = (error as? CSmartLightError ?? .requestFailed).localizedDescription }
        }

        private func disconnect() async {
            busy = true
            enabled = false
            defer { busy = false }
            await controller.stop()?.value
            await controller.restoreLeftoverSnapshot()?.value
            guard UserDefaults.standard.data(forKey: CSmartLightSettings.recoveryKey) == nil else {
                errorMessage = "Der Gruppenstatus konnte noch nicht wiederhergestellt werden. Prüfe die Verbindung und versuche es erneut."
                return
            }
            CSmartLightCredentialStore().forget()
            deviceID = 0
            deviceName = ""
            devices = []
            connected = false
        }
    }
#endif
