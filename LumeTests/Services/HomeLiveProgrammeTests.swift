import Foundation
import SwiftData
import Testing
#if canImport(HomeProgrammeCore)
    @testable import HomeProgrammeCore
#else
    @testable import Lume
#endif

struct HomeLiveProgrammeTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func `current programme uses start inclusive end exclusive`() {
        let end = start.addingTimeInterval(3600)
        #expect(HomeLiveProgramme(title: "News", start: start, end: end, now: start) != nil)
        #expect(HomeLiveProgramme(title: "News", start: start, end: end, now: start.addingTimeInterval(-1)) == nil)
        #expect(HomeLiveProgramme(title: "News", start: start, end: end, now: end) == nil)
        #expect(HomeLiveProgramme(title: "Invalid", start: end, end: start, now: start) == nil)
    }

    @Test func `progress is bounded`() throws {
        let value = try #require(HomeLiveProgramme(title: "News", start: start, end: start.addingTimeInterval(3600), now: start))
        #expect(value.progress(at: start.addingTimeInterval(1800)) == 0.5)
        #expect(value.progress(at: start.addingTimeInterval(-20)) == 0)
        #expect(value.progress(at: start.addingTimeInterval(4000)) == 1)
    }

    @Test func `refresh uses nearest future boundary and stays bounded`() {
        #expect(HomeLiveProgramme.refreshInterval(boundaries: [], now: start) == 60)
        #expect(HomeLiveProgramme.refreshInterval(boundaries: [start.addingTimeInterval(15), start.addingTimeInterval(40)], now: start) == 15)
        #expect(HomeLiveProgramme.refreshInterval(boundaries: [start.addingTimeInterval(-1), start.addingTimeInterval(3600)], now: start) == 60)
        #expect(HomeLiveProgramme.refreshInterval(boundaries: [start.addingTimeInterval(0.1)], now: start) == 1)
    }

    @Test @MainActor func `guide lookup rolls over and does not leak other channels`() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("lume-home-epg-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let schema = Schema([EPGListing.self])
        let configuration = ModelConfiguration(schema: schema, url: folder.appendingPathComponent("guide.store"), cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [configuration])
        let context = ModelContext(container)
        for (id, channel, offset, title) in [("one", "news", 0, "Morning"), ("two", "news", 3600, "Midday"), ("other", "sport", 0, "Match")] {
            context.insert(EPGListing(
                id: id,
                channelId: channel,
                title: title,
                listingDescription: "",
                start: start.addingTimeInterval(Double(offset)),
                end: start.addingTimeInterval(Double(offset + 3600))
            ))
        }
        try context.save()
        let before = await Task.detached { ChannelEPGLoader.load(container: container, channelIds: ["news"], now: start.addingTimeInterval(3599)) }.value
        #expect(before.keys.sorted() == ["news"])
        #expect(before["news"]?.current?.title == "Morning")
        #expect(before["news"]?.next?.title == "Midday")
        let after = await Task.detached { ChannelEPGLoader.load(container: container, channelIds: ["news"], now: start.addingTimeInterval(3600)) }.value
        #expect(after["news"]?.current?.title == "Midday")
        #expect(after["news"]?.next == nil)
        let missing = await Task.detached { ChannelEPGLoader.load(container: container, channelIds: ["missing"], now: start) }.value
        #expect(missing.isEmpty)
    }
}
