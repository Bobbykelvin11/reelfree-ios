import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import ReelFreeCore

// Live smoke test: `swift run reelfree-probe [archive-id ...]`
// Searches, parses metadata, then range-fetches the first bytes of the best stream and checks for an MP4 "ftyp" header.

func rangeProbe(_ url: URL) async -> String {
    var req = URLRequest(url: url)
    req.setValue("bytes=0-65535", forHTTPHeaderField: "Range")
    req.setValue(Net.userAgent, forHTTPHeaderField: "User-Agent")
    do {
        let (d, code) = try await Net.once(req)
        let ftyp = d.count > 12 && String(data: d[4..<8], encoding: .ascii) == "ftyp"
        // Some files have free/wide/mdat first; accept if 'moov' or 'ftyp' shows up in the first 64 KB.
        let moov = d.range(of: Data("moov".utf8)) != nil
        return "HTTP \(code), \(d.count) bytes, ftyp=\(ftyp), moov-in-head=\(moov)"
    } catch { return "ERROR \(error)" }
}

@main
struct Probe {
    static func main() async {
        let client = CatalogClient()
        var ok = 0, fail = 0
        func check(_ cond: Bool, _ msg: String) { if cond { ok += 1; print("  ✓ \(msg)") } else { fail += 1; print("  ✗ \(msg)") } }

        print("== Home rows")
        for row in Archive.homeRows {
            do {
                let t = try await client.archiveRow(row, count: 8)
                print("\(row.title): \(t.count) titles, e.g. \(t.prefix(3).map { "\($0.title) (\($0.year.map(String.init) ?? "?"))" }.joined(separator: "; "))")
                check(!t.isEmpty, "row \(row.id) has titles")
            } catch { check(false, "row \(row.id) failed: \(error)") }
        }

        print("== Search")
        for q in CommandLine.arguments.dropFirst().filter({ !$0.hasPrefix("id:") }).isEmpty ? ["dracula", "charlie chaplin", "night of the living", "popeye", "nosferatu"] : [] {
            do {
                let t = try await client.archiveSearch(q, count: 10)
                print("\"\(q)\": \(t.count) -> \(t.prefix(4).map { $0.title }.joined(separator: "; "))")
                check(!t.isEmpty, "search '\(q)'")
            } catch { check(false, "search \(q) failed: \(error)") }
        }

        print("== Details + streaming")
        var ids = CommandLine.arguments.dropFirst().filter { $0.hasPrefix("id:") }.map { String($0.dropFirst(3)) }
        if ids.isEmpty {
            ids = ["house_on_haunted_hill_ipod", "his_girl_friday", "BloodyPitOfHorror", "Sita_Sings_the_Blues", "ElephantsDream",
                   "Popeye_forPresident", "Detour", "ThePhantomoftheOpera", "GreenAcresCompleteSeries", "NightOfTheLivingDead"]
            if let t = try? await client.archiveRow(Archive.homeRows[0], count: 3) { ids += t.map { $0.id } }
        }
        for id in ids {
            do {
                let d = try await client.archiveDetail(id: id)
                let ep = d.episodes.first
                print("\(id): '\(d.title.title)' year=\(d.title.year.map(String.init) ?? "-") runtime=\(d.title.runtimeMinutes.map(String.init) ?? "-")m episodes=\(d.episodes.count) subs=\(ep?.subtitles.count ?? 0) license=\(d.licenseName ?? "-")")
                guard let e = ep else { check(false, "\(id) has playable episode"); continue }
                let order = StreamPicker.ordered(e.streams, preference: .auto)
                print("   streams: \(order.map { $0.detailLabel }.joined(separator: " | "))")
                let r = await rangeProbe(order[0].url)
                print("   range: \(r)")
                check(r.contains("HTTP 206") || r.contains("HTTP 200"), "\(id) first stream reachable")
                check(r.contains("ftyp=true") || r.contains("moov-in-head=true"), "\(id) looks like MP4")
                if let sub = e.subtitles.first, let cues = try? await client.subtitles(sub) { print("   subtitles '\(sub.label)': \(cues.count) cues, first: \(cues.first?.text.prefix(40) ?? "")") }
            } catch { check(false, "\(id) detail failed: \(error)") }
        }

        print("== NASA")
        do {
            let t = try await client.nasaSearch("apollo 11", count: 6)
            print("NASA: \(t.count) -> \(t.prefix(3).map { $0.title }.joined(separator: "; "))")
            check(!t.isEmpty, "nasa search")
            for title in t.prefix(3) {
                let d = try await client.nasaDetail(title)
                if let e = d.episodes.first {
                    let order = StreamPicker.ordered(e.streams, preference: .auto)
                    let r = await rangeProbe(order[0].url)
                    print("   \(title.title.prefix(40)): \(order.map { $0.label }.joined(separator: ", ")) -> \(r)")
                    check(r.contains("HTTP 206") || r.contains("HTTP 200"), "nasa stream reachable")
                } else { print("   \(title.title.prefix(40)): no mp4") }
            }
        } catch { check(false, "nasa failed: \(error)") }

        print("== Posters / synopsis (Wikipedia, no key)")
        for (t, y) in [("His Girl Friday", 1940), ("Detour", 1945), ("Sita Sings the Blues", 2008), ("Bloody Pit of Horror", 1965)] {
            let title = Title(source: .archive, id: "x", title: t, year: y)
            let e = await client.enrichment(for: title, tmdbKey: nil)
            print("\(t): poster=\(e?.posterURL != nil) overview=\(e?.overview?.prefix(50) ?? "nil")")
            check(e != nil, "wikipedia match for \(t)")
        }
        print("\nPROBE RESULT: \(ok) passed, \(fail) failed")
        exit(fail == 0 ? 0 : 1)
    }
}
