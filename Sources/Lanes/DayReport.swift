import Foundation

/// A day's writing, gathered across the board.
///
/// The convention is a `#### MM/DD/YYYY` heading at the top of a day's
/// entry. A day's section of any note is everything under that heading up
/// to the next date heading — other headings inside are kept, since only
/// dates delimit days. The report is one markdown document: the date, then
/// each lane that has something for it, threads and the project's own areas
/// included, in board order.
enum DayReport {
    private static let headingPattern = try! NSRegularExpression(
        pattern: #"^####[ \t]+(\d{2})/(\d{2})/(\d{4})[ \t]*$"#, options: [.anchorsMatchLines])

    /// `#### 09/23/2026` for a date — the heading the user types.
    static func heading(for date: Date) -> String {
        "#### " + label(for: date)
    }

    static func label(for date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "MM/dd/yyyy"
        f.timeZone = .current
        return f.string(from: date)
    }

    /// `09/23/2026`, `2026-09-23` or `today` — what the sheet, the menu and
    /// the environment all speak.
    static func parse(_ raw: String) -> Date? {
        let s = raw.trimmingCharacters(in: .whitespaces)
        if s.lowercased() == "today" { return Date() }
        for format in ["MM/dd/yyyy", "yyyy-MM-dd"] {
            let f = DateFormatter()
            f.dateFormat = format
            f.timeZone = .current
            if let d = f.date(from: s) { return d }
        }
        return nil
    }

    /// The text under the date's heading, or nil when the note has no entry
    /// for that day. Trimmed of surrounding blank lines.
    static func section(for label: String, in text: String) -> String? {
        let ns = text as NSString
        let matches = headingPattern.matches(in: text, range: NSRange(location: 0, length: ns.length))
        guard let i = matches.firstIndex(where: { m in
            ns.substring(with: m.range).replacingOccurrences(of: "####", with: "")
                .trimmingCharacters(in: .whitespaces) == label
        }) else { return nil }
        let start = NSMaxRange(matches[i].range)
        let end = i + 1 < matches.count ? matches[i + 1].range.location : ns.length
        return ns.substring(with: NSRange(location: start, length: end - start))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Every date heading in a note, newest first as typed.
    static func dates(in text: String) -> [String] {
        let ns = text as NSString
        return headingPattern.matches(in: text, range: NSRange(location: 0, length: ns.length)).map {
            ns.substring(with: $0.range).replacingOccurrences(of: "####", with: "")
                .trimmingCharacters(in: .whitespaces)
        }
    }

    /// The report, or nil when nothing on the board carries the date.
    static func markdown(for label: String, lanes: [Lane]) -> String? {
        var parts: [String] = []
        for lane in lanes {
            var body: [String] = []
            if let s = section(for: label, in: lane.text), !s.isEmpty { body.append(s) }
            for thread in lane.threads {
                if let s = section(for: label, in: thread.text), !s.isEmpty {
                    body.append("### \(thread.title)\n\n\(s)")
                }
            }
            if lane.isSplit, let s = section(for: label, in: lane.belowText), !s.isEmpty {
                body.append(s)
            }
            guard !body.isEmpty else { continue }
            parts.append("## \(lane.title)\n\n" + body.joined(separator: "\n\n"))
        }
        guard !parts.isEmpty else { return nil }
        return "# \(label)\n\n" + parts.joined(separator: "\n\n") + "\n"
    }
}
