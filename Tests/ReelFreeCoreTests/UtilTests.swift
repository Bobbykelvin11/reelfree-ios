import XCTest
@testable import ReelFreeCore

final class UtilTests: XCTestCase {
    func testRuntimeParsing() {
        XCTAssertEqual(Runtime.minutes(from: "1:31:44"), 92)
        XCTAssertEqual(Runtime.minutes(from: "01:14:43"), 75)
        XCTAssertEqual(Runtime.minutes(from: "59:07"), 59)
        XCTAssertEqual(Runtime.minutes(from: "108 min"), 108)
        XCTAssertEqual(Runtime.minutes(from: "89 min."), 89)
        XCTAssertEqual(Runtime.minutes(from: "42"), 42)
        XCTAssertEqual(Runtime.minutes(from: "1 hour 20 minutes"), 80)
        XCTAssertNil(Runtime.minutes(from: "unknown"))
        XCTAssertNil(Runtime.minutes(from: nil))
        XCTAssertEqual(Runtime.pretty(minutes: 125), "2h 5m")
        XCTAssertEqual(Runtime.pretty(minutes: 45), "45m")
        XCTAssertEqual(Runtime.clock(3725), "1:02:05")
        XCTAssertEqual(Runtime.clock(65), "1:05")
    }

    func testHTMLToPlain() {
        let s = TextUtil.plain(fromHTML: "<p>Frederick &amp; friends</p><br/>Visit <a href=\"x\">the house</a>.&nbsp;It&#39;s <b>scary</b>.")
        XCTAssertEqual(s, "Frederick & friends\n\nVisit the house. It's scary.")
    }

    func testNaturalSort() {
        let names = ["Ep 10", "Ep 2", "ep 1"].sorted(by: TextUtil.naturalLess)
        XCTAssertEqual(names, ["ep 1", "Ep 2", "Ep 10"])
    }

    func testContentFilter() {
        XCTAssertTrue(ContentFilter.isBlocked(title: "Sex Madness"))
        XCTAssertTrue(ContentFilter.isBlocked(title: "Diary of a Nudist"))
        XCTAssertTrue(ContentFilter.isBlocked(title: "Fun", subjects: ["Nudie Cutie"]))
        XCTAssertTrue(ContentFilter.isBlocked(title: "Fun", subjects: ["sexploitation"]))
        XCTAssertTrue(ContentFilter.isBlocked(title: "The Naked Witch"))
        XCTAssertTrue(ContentFilter.isBlocked(title: "Les Mille et Une Perversions de Felicia"))
        XCTAssertFalse(ContentFilter.isBlocked(title: "His Girl Friday", subjects: ["romance", "comedy"]))
        XCTAssertFalse(ContentFilter.isBlocked(title: "The Naked City", subjects: ["film noir"]))
        XCTAssertFalse(ContentFilter.isBlocked(title: "Essex Boys", subjects: ["crime"]))
        XCTAssertFalse(ContentFilter.isBlocked(title: "Adventures of Robin Hood", subjects: ["adventure"]))
    }

    func testByteSize() {
        XCTAssertEqual(ByteSize.pretty(843_645_455), "844 MB")
        XCTAssertEqual(ByteSize.pretty(4_428_753_160), "4.4 GB")
    }

    func testHTTPSUpgrade() {
        XCTAssertEqual(Net.https("http://images-assets.nasa.gov/a b.mp4")?.scheme, "https")
    }

    func testWatchProgress() {
        let t = Title(source: .archive, id: "a", title: "A")
        var p = WatchProgress(titleKey: t.key, episodeID: "a", title: t, episodeTitle: nil, position: 10, duration: 1000)
        XCTAssertFalse(p.isInProgress); XCTAssertEqual(p.resumePosition, 0)
        p.position = 500
        XCTAssertTrue(p.isInProgress); XCTAssertEqual(p.resumePosition, 497); XCTAssertEqual(p.fraction, 0.5, accuracy: 0.001)
        p.position = 980
        XCTAssertTrue(p.isFinished); XCTAssertFalse(p.isInProgress); XCTAssertEqual(p.resumePosition, 0)
        let data = try! JSONEncoder().encode(p)
        XCTAssertEqual(try! JSONDecoder().decode(WatchProgress.self, from: data).title.key, "archive:a")
    }

    func testFetcherErrorsSurface() async {
        let fail: Fetcher = { _ in (Data(), 503) }
        let client = CatalogClient(fetch: fail)
        do { _ = try await client.archiveSearch("dracula"); XCTFail("expected error") } catch { XCTAssertTrue("\(error)".contains("503") || (error as? NetError) != nil) }
    }

    func testCatalogClientWithFixtures() async throws {
        let fetch: Fetcher = { req in
            let u = req.url!.absoluteString
            if u.contains("advancedsearch") { return (fixture("ia_search_western.json"), 200) }
            if u.contains("/metadata/") { return (fixture("ia_house_on_haunted_hill.json"), 200) }
            return (Data(), 404)
        }
        let c = CatalogClient(fetch: fetch)
        let rows = try await c.archiveRow(Archive.homeRows[3])
        XCTAssertFalse(rows.isEmpty)
        let d = try await c.archiveDetail(id: "house_on_haunted_hill_ipod")
        XCTAssertTrue(d.isPlayable)
    }
}
