import XCTest
@testable import ReelFreeCore

final class ArchiveTests: XCTestCase {
    func testSearchParsingFiltersAdultAndDuplicates() {
        let titles = Archive.parseSearch(fixture("ia_search_western.json"))
        XCTAssertFalse(titles.isEmpty)
        XCTAssertFalse(titles.contains { $0.id == "dr_sex" }, "explicit titles must be filtered")
        XCTAssertFalse(titles.contains { $0.id == "nudist_diary" })
        XCTAssertEqual(Set(titles.map { $0.id }).count, titles.count, "no duplicates")
        let mc = titles.first { $0.id == "mclintok_widescreen" }
        XCTAssertEqual(mc?.title, "McLintock!")
        XCTAssertEqual(mc?.year, 1963)
        XCTAssertEqual(mc?.runtimeMinutes, 127)
        XCTAssertEqual(mc?.thumbURL?.absoluteString, "https://archive.org/services/img/mclintok_widescreen")
        XCTAssertTrue(mc?.genres.contains("Comedy") == true || mc?.genres.contains("Western") == true)
    }

    func testMovieMetadataPicksMP4StreamsAndCaptions() throws {
        let d = try XCTUnwrap(Archive.parseMetadata(fixture("ia_house_on_haunted_hill.json"), id: "house_on_haunted_hill_ipod"))
        XCTAssertEqual(d.title.title, "House on Haunted Hill")
        XCTAssertEqual(d.title.year, 1959)
        XCTAssertEqual(d.title.runtimeMinutes, 75)
        XCTAssertEqual(d.licenseName, "Public domain")
        XCTAssertEqual(d.episodes.count, 1)
        let streams = d.episodes[0].streams
        XCTAssertTrue(streams.allSatisfy { $0.url.pathExtension == "mp4" }, "only AVPlayer-friendly MP4s")
        XCTAssertGreaterThanOrEqual(streams.count, 2)
        XCTAssertEqual(streams.first?.url.absoluteString, "https://archive.org/download/house_on_haunted_hill_ipod/house_on_haunted_hill.mp4")
        XCTAssertTrue(streams.last?.url.lastPathComponent.contains("512kb") == true)
        XCTAssertEqual(d.episodes[0].subtitles.count, 1)
        XCTAssertEqual(d.episodes[0].subtitles[0].label, "English (auto captions)")
        XCTAssertTrue(d.episodes[0].subtitles[0].url.absoluteString.hasSuffix("house_on_haunted_hill.asr.srt"))
        XCTAssertTrue(d.isPlayable)
        XCTAssertFalse(d.isSeries)
    }

    func testSameVideoInDifferentEncodesIsOneMovie() throws {
        let ed = try XCTUnwrap(Archive.parseMetadata(fixture("ia_elephants_dream.json"), id: "ElephantsDream"))
        XCTAssertEqual(ed.episodes.count, 1, "ed_1024 / ed_hd / _512kb are the same film")
        XCTAssertEqual(ed.licenseName, "Creative Commons (BY)")

        let notld = try XCTUnwrap(Archive.parseMetadata(fixture("ia_night_of_the_living_dead.json"), id: "Night.Of.The.Living.Dead_1080p"))
        XCTAssertEqual(notld.episodes.count, 1)
        XCTAssertGreaterThanOrEqual(notld.episodes[0].streams.count, 3)
        XCTAssertEqual(notld.episodes[0].streams, StreamPicker.sortBest(notld.episodes[0].streams), "streams are best-first")

        let sita = try XCTUnwrap(Archive.parseMetadata(fixture("ia_sita.json"), id: "Sita_Sings_the_Blues"))
        XCTAssertEqual(sita.episodes.count, 1, "extras and alternate cuts of the feature collapse into one movie")
        let heights = sita.episodes[0].streams.compactMap { $0.height }
        XCTAssertEqual(heights, heights.sorted(by: >))
        XCTAssertEqual(Set(heights).count, heights.count, "one stream per resolution")
        XCTAssertEqual(heights.first, 1080)
    }

    func testSeriesBecomesEpisodesInOrder() throws {
        let d = try XCTUnwrap(Archive.parseMetadata(fixture("ia_series_green_acres.json"), id: "GreenAcresCompleteSeries"))
        XCTAssertTrue(d.isSeries)
        XCTAssertGreaterThanOrEqual(d.episodes.count, 5)
        XCTAssertEqual(d.episodes.first?.section, "Green Acres Season 1")
        XCTAssertTrue(d.episodes[0].title.contains("001"))
        XCTAssertTrue(d.episodes[1].title.contains("002"))
        for e in d.episodes { XCTAssertTrue(e.streams.allSatisfy { $0.url.pathExtension == "mp4" }) }
        XCTAssertTrue(d.episodes[0].streams[0].url.absoluteString.contains("Green%20Acres%20Season%201/"))
    }

    func testDownloadURLEncoding() {
        let u = Archive.downloadURL(id: "abc", file: "Season 1/It's a Fish & Chips (1).mp4")
        XCTAssertEqual(u?.absoluteString, "https://archive.org/download/abc/Season%201/It%27s%20a%20Fish%20%26%20Chips%20%281%29.mp4")
    }

    func testSearchQueryAndURL() throws {
        let q = try XCTUnwrap(Archive.searchQuery("night of the Living (dead)"))
        XCTAssertTrue(q.contains("title:(night AND of AND the AND Living AND dead*)"), q)
        XCTAssertTrue(q.contains("licenseurl:*publicdomain*"), "only items marked public domain (or verified open movies)")
        XCTAssertFalse(q.contains("licenseurl:[* TO *]"))
        XCTAssertNil(Archive.searchQuery("  !!  "))
        let url = try XCTUnwrap(Archive.searchURL(query: q, rows: 5))
        XCTAssertTrue(url.absoluteString.hasPrefix("https://archive.org/advancedsearch.php?"))
        XCTAssertTrue(url.absoluteString.contains("rows=5"))
        XCTAssertTrue(url.absoluteString.contains("sort%5B%5D=downloads%20desc") || url.absoluteString.contains("sort[]=downloads%20desc"))
        XCTAssertFalse(Archive.homeRows.isEmpty)
        XCTAssertTrue(Archive.homeRows.allSatisfy { Archive.rowQuery($0.query).contains("format:(") })
    }

    func testLicenseGate() {
        XCTAssertTrue(Archive.isAcceptable(license: "http://creativecommons.org/licenses/publicdomain/", year: 1959, id: "x"))
        XCTAssertTrue(Archive.isAcceptable(license: "https://creativecommons.org/publicdomain/mark/1.0/", year: nil, id: "x"))
        XCTAssertFalse(Archive.isAcceptable(license: "https://creativecommons.org/licenses/by-nc-nd/4.0/", year: 1973, id: "the.-wicker.-man.-1973"),
                       "generic CC tags are not trusted: they are commonly put on ripped studio films")
        XCTAssertFalse(Archive.isAcceptable(license: "http://creativecommons.org/licenses/publicdomain/", year: 2025, id: "recent-rip"))
        XCTAssertFalse(Archive.isAcceptable(license: nil, year: 1950, id: "x"))
        XCTAssertTrue(Archive.isAcceptable(license: "http://creativecommons.org/licenses/by/3.0/", year: 2008, id: "Sintel"))
    }

    func testParseSearchDropsUntrustedLicenses() {
        let json = #"{"response":{"docs":[{"identifier":"a","title":"Good Old Film","year":"1950","licenseurl":"http://creativecommons.org/licenses/publicdomain/"},{"identifier":"b","title":"Fake CC Rip","year":"1973","licenseurl":"https://creativecommons.org/licenses/by-nc-nd/4.0/"},{"identifier":"c","title":"New Rip","year":"2025","licenseurl":"http://creativecommons.org/licenses/publicdomain/"},{"identifier":"d","title":"Les Mille Et Une Perversions","year":"1975","licenseurl":"http://creativecommons.org/licenses/publicdomain/"}]}}"#
        XCTAssertEqual(Archive.parseSearch(Data(json.utf8)).map { $0.id }, ["a"])
    }

    func testBlockedTitleHasNoDetail() {
        let json = #"{"metadata":{"title":"Naughty Nudist Camp","subject":["nudist"]},"files":[{"name":"a.mp4","format":"h.264","length":"100"}]}"#
        XCTAssertNil(Archive.parseMetadata(Data(json.utf8), id: "x"))
    }

    func testMetadataWithoutPlayableFilesIsNotPlayable() throws {
        let json = #"{"metadata":{"title":"Dark film","licenseurl":"http://creativecommons.org/licenses/publicdomain/"},"files":[{"name":"a.ogv","format":"Ogg Video"},{"name":"a.mkv","format":"Matroska"}]}"#
        let d = try XCTUnwrap(Archive.parseMetadata(Data(json.utf8), id: "x"))
        XCTAssertFalse(d.isPlayable)
        XCTAssertTrue(d.episodes.isEmpty)
    }

    func testEpisodeLikeNamesDetected() {
        XCTAssertTrue(Archive.looksLikeEpisodes(["movie part 1", "movie part 2"]))
        XCTAssertFalse(Archive.looksLikeEpisodes(["sita sings the blues", "sstb 2009 02"]))
    }
}

final class StreamPickerTests: XCTestCase {
    func mk(_ h: Int?, _ label: String, size: Int64 = 100) -> StreamOption {
        StreamOption(url: URL(string: "https://x.test/\(label)\(h ?? 0)-\(size).mp4")!, label: label, height: h, sizeBytes: size)
    }

    func testAutoPrefersUpTo720() {
        let s = [mk(1080, "1080p"), mk(720, "720p"), mk(480, "480p"), mk(240, "240p")]
        let o = StreamPicker.ordered(s, preference: .auto)
        XCTAssertEqual(o.map { $0.height }, [720, 480, 240, 1080])
    }

    func testCellularAndDataSaver() {
        let s = [mk(1080, "1080p"), mk(720, "720p"), mk(480, "480p"), mk(240, "240p")]
        XCTAssertEqual(StreamPicker.ordered(s, preference: .auto, onCellular: true).first?.height, 480)
        XCTAssertEqual(StreamPicker.ordered(s, preference: .dataSaver).first?.height, 240)
        XCTAssertEqual(StreamPicker.ordered(s, preference: .best).first?.height, 1080)
    }

    func testOnlyHighStreamsStillPlays() {
        let s = [mk(1080, "1080p")]
        XCTAssertEqual(StreamPicker.ordered(s, preference: .dataSaver).count, 1)
        let two = [mk(1080, "1080p"), mk(900, "900p")]
        XCTAssertEqual(StreamPicker.ordered(two, preference: .dataSaver).first?.height, 900, "smallest available when nothing fits the cap")
        XCTAssertTrue(StreamPicker.ordered([], preference: .auto).isEmpty)
    }

    func testDedupeSameResolution() {
        let s = [mk(360, "a", size: 10), mk(360, "b", size: 50), mk(240, "c")]
        let sorted = StreamPicker.sortBest(s)
        XCTAssertEqual(sorted.count, 2)
        XCTAssertEqual(sorted.first?.sizeBytes, 50)
    }
}
