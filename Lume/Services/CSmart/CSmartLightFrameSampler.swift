import Foundation

/// The existing Hue frame taps also feed CSmart; only the output transport and
/// rate differ. All colour work stays off the main actor.
final nonisolated class CSmartLightFrameSampler: @unchecked Sendable {
    private let queue = DispatchQueue(label: "lume.csmart.sampler", qos: .userInitiated)
    private let downscaler = HueFrameDownscaler()
    private var smoother = HueColorSmoother(configuration: .init(timeConstant: 0.35, reduceMotion: false))

    func sample(_ sample: HueFrameSample, intensity: HueIntensity, reduceMotion: Bool) async -> CSmartLightCommand? {
        await withCheckedContinuation { continuation in
            queue.async { [self] in
                guard case let .frame(frame) = sample, let parameters = intensity.parameters else {
                    continuation.resume(returning: nil)
                    return
                }
                let grid: HueFrameGrid? = switch frame {
                case let .grid(value): value
                case let .pixelBuffer(buffer): downscaler.grid(from: buffer)
                }
                guard let grid else { continuation.resume(returning: nil); return }
                let color = grid.average(of: HueChannelLayout.activePicture(in: grid))
                smoother.configuration.timeConstant = parameters.smoothingTimeConstant
                smoother.configuration.reduceMotion = reduceMotion
                let colors = smoother.update(.init(channels: [color], frameLuma: grid.meanLuma), at: ProcessInfo.processInfo.systemUptime)
                guard let smoothed = colors.first else { continuation.resume(returning: nil); return }
                let output = parameters.apply(to: smoothed)
                continuation.resume(returning: .rgb(red: output.red, green: output.green, blue: output.blue))
            }
        }
    }
}
