import Foundation

/// Stable presentation groups for the Apple TV home screen, in display order.
nonisolated enum HomeContentKind: String, CaseIterable, Identifiable {
    case live, series, movie

    var id: String {
        rawValue
    }

    var title: String {
        switch self {
        case .live: String(localized: "TV Channels")
        case .series: String(localized: "Series")
        case .movie: String(localized: "Movies")
        }
    }

    var systemImage: String {
        switch self {
        case .live: "antenna.radiowaves.left.and.right"
        case .series: "tv"
        case .movie: "film"
        }
    }
}

/// Only a programme actually on air may be presented as "now". This also
/// protects the card while its background lookup crosses a programme boundary.
nonisolated struct HomeLiveProgramme: Equatable {
    let title: String
    let start: Date
    let end: Date

    init?(title: String, start: Date, end: Date, now: Date) {
        guard end > start, start <= now, now < end else { return nil }
        self.title = title
        self.start = start
        self.end = end
    }

    func progress(at now: Date) -> Double {
        min(max(now.timeIntervalSince(start) / end.timeIntervalSince(start), 0), 1)
    }

    /// Reload at a programme boundary or after one minute, whichever comes
    /// first. A minimum delay avoids spinning on stale or malformed guide data.
    static func refreshInterval(boundaries: [Date], now: Date) -> TimeInterval {
        let next = boundaries.filter { $0 > now }.min()
        return min(60, max(1, next?.timeIntervalSince(now) ?? 60))
    }
}
