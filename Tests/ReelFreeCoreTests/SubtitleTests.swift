import XCTest
@testable import ReelFreeCore

final class SubtitleTests: XCTestCase {
    func testArchiveAutoCaptionStyleTimes() {
        let srt = "1\n00:00:17,42 --> 00:00:22,61\nThis December in The Year of Our Lord\nsixteen hundred forty eight\n\n2\n00:00:22,62 --> 00:00:28,37\npower vested in us\n"
        let cues = SubtitleParser.parse(srt)
        XCTAssertEqual(cues.count, 2)
        XCTAssertEqual(cues[0].start, 17.42, accuracy: 0.001)
        XCTAssertEqual(cues[0].end, 22.61, accuracy: 0.001)
        XCTAssertEqual(cues[0].text, "This December in The Year of Our Lord\nsixteen hundred forty eight")
    }

    func testStandardSRTAndCRLFAndTags() {
        let srt = "\u{FEFF}1\r\n00:01:02,500 --> 00:01:04,000\r\n<i>Hello</i> &amp; goodbye\r\n\r\n2\r\n01:00:00,000 --> 01:00:01,000\r\n{\\an8}Top\r\n"
        let cues = SubtitleParser.parse(srt)
        XCTAssertEqual(cues.count, 2)
        XCTAssertEqual(cues[0].start, 62.5, accuracy: 0.001)
        XCTAssertEqual(cues[0].text, "Hello & goodbye")
        XCTAssertEqual(cues[1].start, 3600, accuracy: 0.001)
        XCTAssertEqual(cues[1].text, "Top")
    }

    func testWebVTT() {
        let vtt = "WEBVTT\n\nNOTE comment\n\nintro\n00:05.000 --> 00:07.250 align:start position:0%\n<v Speaker>Welcome</v>\n\n00:01:00.000 --> 00:01:02.000\nSecond"
        let cues = SubtitleParser.parse(vtt)
        XCTAssertEqual(cues.count, 2)
        XCTAssertEqual(cues[0].start, 5, accuracy: 0.001)
        XCTAssertEqual(cues[0].end, 7.25, accuracy: 0.001)
        XCTAssertEqual(cues[0].text, "Welcome")
        XCTAssertEqual(cues[1].start, 60, accuracy: 0.001)
    }

    func testCueLookup() {
        let cues = [Cue(start: 1, end: 3, text: "a"), Cue(start: 5, end: 8, text: "b"), Cue(start: 7, end: 10, text: "c")]
        XCTAssertNil(SubtitleParser.cue(at: 0.5, in: cues))
        XCTAssertEqual(SubtitleParser.cue(at: 2, in: cues)?.text, "a")
        XCTAssertNil(SubtitleParser.cue(at: 4, in: cues))
        XCTAssertEqual(SubtitleParser.cue(at: 6, in: cues)?.text, "b")
        XCTAssertEqual(SubtitleParser.cue(at: 9, in: cues)?.text, "c")
        XCTAssertNil(SubtitleParser.cue(at: 11, in: cues))
        XCTAssertNil(SubtitleParser.cue(at: 1, in: []))
    }

    func testGarbageIsIgnored() {
        XCTAssertTrue(SubtitleParser.parse("not a subtitle file\n\nat all").isEmpty)
    }
}
