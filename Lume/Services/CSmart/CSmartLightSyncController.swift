#if os(tvOS)
    import Foundation
    import Observation

    @Observable
    final class CSmartLightSyncController {
        static let shared = CSmartLightSyncController()
        private(set) var isRunning = false
        private(set) var errorMessage: String?
        @ObservationIgnored private weak var frameSource: (any HueFrameSource)?
        @ObservationIgnored private var session: CSmartLightSession?
        @ObservationIgnored private var task: Task<Void, Never>?
        @ObservationIgnored private var reduceMotion = false
        @ObservationIgnored private let defaults = UserDefaults.standard

        func setSource(_ source: (any HueFrameSource)?) {
            frameSource = source
            if source != nil { startIfEligible(reduceMotion: reduceMotion) }
        }

        func startIfEligible(reduceMotion: Bool) {
            self.reduceMotion = reduceMotion
            guard !LumeApp.isTestOrPreviewHost, PremiumManager.shared.isPremium,
                  frameSource != nil,
                  defaults.bool(forKey: CSmartLightSettings.enabledKey), session == nil,
                  let connection = CSmartLightCredentialStore().load(),
                  let client = try? CSmartLightClient(connection: connection)
            else { return }
            let id = defaults.integer(forKey: CSmartLightSettings.deviceKey)
            guard id > 0 else { return }
            errorMessage = nil
            let sampler = CSmartLightFrameSampler()
            let next = CSmartLightSession(client: client, deviceID: id, defaults: defaults) { [weak self] in
                guard let self, let source = frameSource else { return nil }
                let level = HueIntensity(rawValue: defaults.string(forKey: CSmartLightSettings.intensityKey) ?? "moderate") ?? .moderate
                return await sampler.sample(source.latestFrame(), intensity: level, reduceMotion: self.reduceMotion)
            }
            session = next
            let previous = task
            task = Task {
                await previous?.value
                do {
                    try await next.run { self.isRunning = true }
                } catch {
                    errorMessage = (error as? CSmartLightError ?? .requestFailed).localizedDescription
                }
                isRunning = false
                if session === next { session = nil }
            }
        }

        /// Do not cancel an HTTP request: restoration must follow its response.
        @discardableResult
        func stop() -> Task<Void, Never>? {
            session?.stop()
            session = nil
            return task
        }

        func setReduceMotion(_ value: Bool) {
            reduceMotion = value
        }

        @discardableResult
        func restoreLeftoverSnapshot() -> Task<Void, Never>? {
            guard !LumeApp.isTestOrPreviewHost, session == nil,
                  defaults.data(forKey: CSmartLightSettings.recoveryKey) != nil,
                  let connection = CSmartLightCredentialStore().load(),
                  let client = try? CSmartLightClient(connection: connection)
            else { return task }
            let previous = task
            task = Task {
                await previous?.value
                do {
                    try await CSmartLightSession.restore(client: client, defaults: defaults)
                } catch {
                    errorMessage = (error as? CSmartLightError ?? .requestFailed).localizedDescription
                }
            }
            return task
        }
    }
#endif
