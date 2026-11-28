import XCTest
@testable import ReelFreeCore

final class NASATests: XCTestCase {
    func testSearchAndCollection() throws {
        let titles = NASA.parseSearch(fixture("nasa_search.json"))
        XCTAssertGreaterThanOrEqual(titles.count, 2)
        let first = try XCTUnwrap(titles.first)
        XCTAssertEqual(first.source, .nasa)
        XCTAssertTrue(first.title.contains("Apollo 11"))
        XCTAssertEqual(first.thumbURL?.scheme, "https")
        XCTAssertTrue(first.ref?.hasSuffix("collection.json") == true)
        XCTAssertEqual(first.runtimeMinutes, 48)

        var t = first
        t.id = "KSC-19690716-MH-NAS01-0001-Apollo_11_Breakfast_C7Exit_Convoy_WhiteRmHatchClosing_Launch-HM_0083"
        let d = NASA.parseCollection(fixture("nasa_collection.json"), title: t)
        let ep = try XCTUnwrap(d.episodes.first)
        XCTAssertTrue(ep.streams.allSatisfy { $0.url.scheme == "https" && $0.url.pathExtension == "mp4" })
        XCTAssertEqual(ep.streams.first?.label, "Original")
        XCTAssertGreaterThanOrEqual(ep.streams.count, 3)
        XCTAssertEqual(ep.subtitles.count, 1)
        XCTAssertTrue(ep.subtitles[0].url.absoluteString.hasSuffix(".vtt"))
    }

    func testEmptyCollectionIsNotPlayable() {
        let t = Title(source: .nasa, id: "x", title: "x")
        XCTAssertFalse(NASA.parseCollection(Data("[]".utf8), title: t).isPlayable)
    }
}

final class EnrichmentTests: XCTestCase {
    func testWikipediaMatch() throws {
        let e = try XCTUnwrap(Wikipedia.parse(fixture("wikipedia_detour.json"), title: "Detour", year: 1945))
        XCTAssertNotNil(e.posterURL)
        XCTAssertTrue(e.overview?.contains("film noir") == true)
        XCTAssertEqual(e.sourceName, "Wikipedia")
    }

    func testWikipediaRejectsWrongTitle() {
        XCTAssertNil(Wikipedia.parse(fixture("wikipedia_detour.json"), title: "A Completely Different Movie", year: 1945))
    }

    func testTMDBParse() throws {
        let json = #"{"results":[{"media_type":"person","name":"Detour"},{"media_type":"movie","id":28,"title":"Detour","poster_path":"/abc.jpg","overview":"A noir.","vote_average":7.1}]}"#
        let e = try XCTUnwrap(TMDB.parse(Data(json.utf8), title: "Detour", year: 1945))
        XCTAssertEqual(e.posterURL?.absoluteString, "https://image.tmdb.org/t/p/w500/abc.jpg")
        XCTAssertEqual(e.pageURL?.absoluteString, "https://www.themoviedb.org/movie/28")
        XCTAssertEqual(e.rating, 7.1)
        XCTAssertNil(TMDB.parse(Data(json.utf8), title: "Other", year: nil))
    }
}

final class JellyfinTests: XCTestCase {
    let base = URL(string: "http://192.168.1.5:8096")!
    var session: JellyfinSession { JellyfinSession(baseURL: base, token: "TOK", userID: "U1", userName: "me", deviceID: "DEV") }

    func testNormalizeServer() {
        XCTAssertEqual(Jellyfin.normalizeServer("192.168.1.5:8096/")?.absoluteString, "http://192.168.1.5:8096")
        XCTAssertEqual(Jellyfin.normalizeServer("https://jf.example.com")?.absoluteString, "https://jf.example.com")
        XCTAssertNil(Jellyfin.normalizeServer("   "))
    }

    func testAuthParsingAndRequest() throws {
        let json = #"{"AccessToken":"abc","User":{"Id":"u9","Name":"Bobby"},"ServerId":"s"}"#
        let s = try XCTUnwrap(Jellyfin.parseAuth(Data(json.utf8), base: base, deviceID: "DEV"))
        XCTAssertEqual(s.token, "abc"); XCTAssertEqual(s.userID, "u9")
        let req = Jellyfin.authRequest(base: base, user: "a", password: "b", deviceID: "DEV")
        XCTAssertEqual(req.url?.path, "/Users/AuthenticateByName")
        XCTAssertEqual(req.httpMethod, "POST")
        XCTAssertTrue(req.value(forHTTPHeaderField: "X-Emby-Authorization")?.contains("Client=\"ReelFree\"") == true)
        XCTAssertNil(Jellyfin.parseAuth(Data("{}".utf8), base: base, deviceID: "DEV"))
    }

    func testItemsAndMovieDetail() throws {
        let items = #"{"Items":[{"Id":"m1","Name":"Home Movie","Type":"Movie","ProductionYear":2019,"RunTimeTicks":54000000000,"Genres":["Drama"],"Overview":"Hi","ImageTags":{"Primary":"t1"}},{"Id":"s1","Name":"My Show","Type":"Series"}]}"#
        let titles = Jellyfin.parseItems(Data(items.utf8), session: session)
        XCTAssertEqual(titles.count, 2)
        XCTAssertEqual(titles[0].runtimeMinutes, 90)
        XCTAssertEqual(titles[0].ref, "Movie")
        XCTAssertTrue(titles[0].thumbURL?.absoluteString.contains("/Items/m1/Images/Primary") == true)

        let movie = #"{"Id":"m1","Name":"Home Movie","Type":"Movie","RunTimeTicks":54000000000,"MediaSources":[{"Container":"mov,mp4,m4a","Size":1234}]}"#
        let d = try XCTUnwrap(Jellyfin.detail(movie: Data(movie.utf8), session: session))
        let streams = d.episodes[0].streams
        XCTAssertEqual(streams.count, 2)
        XCTAssertTrue(streams[0].url.absoluteString.contains("/Videos/m1/stream?static=true"))
        XCTAssertTrue(streams[1].isHLS)
        XCTAssertTrue(streams[1].url.absoluteString.contains("master.m3u8"))
        XCTAssertEqual(d.episodes[0].durationSeconds, 5400)

        let mkv = Jellyfin.streams(for: "m2", container: "matroska,webm", session: session)
        XCTAssertEqual(mkv.count, 1, "mkv has no direct stream, only the transcoded HLS one")
        XCTAssertTrue(mkv[0].isHLS)
    }

    func testSeriesEpisodesSorted() {
        let eps = #"{"Items":[{"Id":"e3","Name":"Three","ParentIndexNumber":1,"IndexNumber":3},{"Id":"e1","Name":"One","ParentIndexNumber":1,"IndexNumber":1},{"Id":"e21","Name":"Next","ParentIndexNumber":2,"IndexNumber":1}]}"#
        let series = Title(source: .jellyfin, id: "s1", title: "My Show", ref: "Series")
        let d = Jellyfin.detail(series: series, episodes: Data(eps.utf8), session: session)
        XCTAssertEqual(d.episodes.map { $0.id }, ["e1", "e3", "e21"])
        XCTAssertEqual(d.episodes[0].section, "Season 1")
        XCTAssertEqual(d.episodes[0].title, "E1 · One")
    }
}

final class FreeServicesTests: XCTestCase {
    func testSearchLinks() {
        let tubi = FreeServices.all.first { $0.id == "tubi" }!
        XCTAssertEqual(tubi.searchURL("night of the living dead")?.absoluteString, "https://tubitv.com/search/night%20of%20the%20living%20dead")
        let yt = FreeServices.all.first { $0.id == "ytmovies" }!
        XCTAssertEqual(yt.searchURL("Dracula")?.absoluteString, "https://www.youtube.com/results?search_query=Dracula+full+movie+free")
        let jw = FreeServices.all.first { $0.id == "justwatch" }!
        XCTAssertEqual(jw.searchURL("a & b")?.absoluteString, "https://www.justwatch.com/us/search?q=a%20%26%20b")
        for s in FreeServices.all { XCTAssertNotNil(s.searchURL("test")); XCTAssertNotNil(s.home) }
    }

    func testNoPiracyHosts() {
        let banned = ["vidsrc", "movie-web", "fmovies", "123movies", "yts", "1337x", "piratebay", "real-debrid", "soap2day", "putlocker"]
        var urls = FreeServices.all.map { $0.searchTemplate + $0.homeURL }
        urls += FreeServices.youtubeChannels.map { $0.url } + FreeServices.others.map { $0.url }
        XCTAssertEqual(FreeServices.youtubeChannels.count, Set(FreeServices.youtubeChannels.map { $0.id }).count)
        for u in urls { for b in banned { XCTAssertFalse(u.lowercased().contains(b), "\(u) contains \(b)") } }
    }
}
