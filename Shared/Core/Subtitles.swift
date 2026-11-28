import Foundation

public struct Cue: Hashable, Sendable {
    public var start: Double
    public var end: Double
    public var text: String
}

/// Tolerant SRT / WebVTT parser. The Archive's auto-captions use short fractions like "00:00:17,42".
public enum SubtitleParser {
    public static func parse(_ raw: String) -> [Cue] {
        let text = raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\u{FEFF}", with: "")
        let blocks = text.components(separatedBy: "\n\n")
        var cues: [Cue] = []
        for block in blocks {
            let lines = block.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            guard let ti = lines.firstIndex(where: { $0.contains("-->") }) else { continue }
            let parts = lines[ti].components(separatedBy: "-->")
            guard parts.count == 2, let s = time(parts[0]), let e = time(parts[1]) else { continue }
            let body = lines[(ti + 1)...].joined(separator: "\n")
            let clean = cleanCueText(body)
            if !clean.isEmpty { cues.append(Cue(start: s, end: max(e, s + 0.5), text: clean)) }
        }
        return cues.sorted { $0.start < $1.start }
    }

    /// "00:00:17,42" -> 17.42, "01:02.500" -> 62.5, cue settings after the time are ignored.
    static func time(_ raw: String) -> Double? {
        let first = raw.trimmingCharacters(in: .whitespaces).split(separator: " ").first.map(String.init) ?? ""
        let t = first.replacingOccurrences(of: ",", with: ".")
        let comps = t.split(separator: ":").map(String.init)
        guard comps.count == 2 || comps.count == 3 else { return nil }
        var total = 0.0
        for c in comps { guard let v = Double(c) else { return nil }; total = total * 60 + v }
        return total
    }

    static func cleanCueText(_ s: String) -> String {
        var t = s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: "\\{\\\\an?\\d\\}", with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&nbsp;", with: " ")
        return t.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    /// Binary search for the cue showing at `time` (cues sorted by start).
    public static func cue(at time: Double, in cues: [Cue]) -> Cue? {
        var lo = 0, hi = cues.count - 1, best = -1
        while lo <= hi {
            let mid = (lo + hi) / 2
            if cues[mid].start <= time { best = mid; lo = mid + 1 } else { hi = mid - 1 }
        }
        // Cues can overlap slightly; check a few before the best match.
        var i = best
        while i >= 0 && i > best - 4 {
            if time >= cues[i].start && time < cues[i].end { return cues[i] }
            i -= 1
        }
        return nil
    }
}
