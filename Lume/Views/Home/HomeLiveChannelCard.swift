import SwiftUI

/// Compact landscape tiles keep channels distinct from movie/series posters.
struct HomeLiveChannelCard: View {
    let stream: LiveStream
    let epg: ChannelEPG?
    let now: Date

    #if os(tvOS)
        static let width: CGFloat = 300
        static let height: CGFloat = 210
        static let rowHeight: CGFloat = height + 56
        static let nameFont: Font = .system(size: 20, weight: .semibold)
        static let programmeFont: Font = .system(size: 20, weight: .medium)
        static let timeFont: Font = .system(size: 16)
    #else
        static let width: CGFloat = 220
        static let height: CGFloat = 190
        static let rowHeight: CGFloat = height + 16
        static let nameFont: Font = .system(size: 15, weight: .semibold)
        static let programmeFont: Font = .system(size: 15, weight: .medium)
        static let timeFont: Font = .system(size: 12)
    #endif

    private var programme: HomeLiveProgramme? {
        [epg?.current, epg?.next].compactMap(\.self).compactMap {
            HomeLiveProgramme(title: $0.title, start: $0.start, end: $0.end, now: now)
        }.first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 14) {
                CachedAsyncImage(url: URL(string: stream.streamIcon ?? ""), maxPixelSize: 80) { phase in
                    if case let .success(image) = phase {
                        image.resizable().scaledToFit().padding(6)
                    } else {
                        Image(systemName: "antenna.radiowaves.left.and.right")
                            .font(.title2).foregroundStyle(.secondary)
                    }
                }
                .frame(width: 68, height: 56)
                .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))

                Text(stream.name)
                    .font(Self.nameFont).lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if let programme {
                Text(programme.title)
                    .font(Self.programmeFont)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Spacer(minLength: 0)
                HStack(spacing: 4) {
                    Text(programme.start, style: .time)
                    Text("–")
                    Text(programme.end, style: .time)
                    Spacer(minLength: 0)
                    Text("Live")
                }
                .font(Self.timeFont).foregroundStyle(.secondary)
                ProgressView(value: programme.progress(at: now))
                    .progressViewStyle(.linear)
                    .tint(.blue).accessibilityLabel(programme.title)
            } else {
                Text("No EPG data")
                    .font(Self.programmeFont).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Text("Live").font(Self.timeFont).foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(width: Self.width, height: Self.height, alignment: .topLeading)
        .background {
            LinearGradient(colors: [Color(white: 0.25), Color(white: 0.12)], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(.white.opacity(0.1), lineWidth: 1) }
        .contentShape(RoundedRectangle(cornerRadius: 16))
    }
}
