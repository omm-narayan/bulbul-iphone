import Foundation

/// How the dictated text is written: only capitals and signs change, never the words.
enum Style: String, CaseIterable {
    case formal = "Formal", casual = "Casual", veryCasual = "Very casual", excited = "Excited"

    var example: String { apply("Hey, are you free for lunch? Let's meet at 12.") }

    func apply(_ s: String) -> String {
        switch self {
        case .formal: return s
        case .casual, .veryCasual:
            var t = s.replacingOccurrences(of: ", ", with: " ")
            if t.hasSuffix("."), !t.hasSuffix("..") { t.removeLast() }
            // "Kal" and "I" become small; GitHub, AC and URLs stay as they are
            return self == .casual ? t : t.split(separator: " ", omittingEmptySubsequences: false).map { w in let l = w.filter(\.isLetter); return l.dropFirst().contains(where: \.isUppercase) ? String(w) : w.lowercased() }.joined(separator: " ")
        case .excited: return s.replacingOccurrences(of: #"(?<![.\s])(?<!\b(?:Dr|Mr|Mrs|Ms|Prof|St))\.(?=\s+\p{Lu}|\s*$)"#, with: "!", options: .regularExpression)
        }
    }
}

/// What was dictated with this keyboard. It is counted and kept on the phone only.
struct Tally: Codable, Equatable {
    var words = 0, seconds = 0.0, days = 0, last = 0

    mutating func add(_ text: String, seconds s: Double, day: Int) {
        words += text.split(whereSeparator: \.isWhitespace).count; seconds += s
        if day != last { days = day == last + 1 ? days + 1 : 1; last = day }
    }
    func streak(_ day: Int) -> Int { day - last > 1 ? 0 : days }
    var speed: Int { seconds < 1 ? 0 : Int((Double(words) / seconds * 60).rounded()) }

    static func day(_ d: Date = Date()) -> Int { Int((d.timeIntervalSince1970 + Double(TimeZone.current.secondsFromGMT(for: d))) / 86400) }

    /// The three cards of the menu: a big line and a small one. Every number is counted, none is made up.
    func cards(_ today: Int) -> [(big: String, small: String)] {
        let n = streak(today), pages = words / 300, talks = words / 9000  // a page of a book; an hour of talking
        return [
            (words.formatted(.number.locale(Locale(identifier: "en_IN"))) + (words == 1 ? " word" : " words"), words == 0 ? "Tap the microphone and speak. Your words are counted here." : talks > 0 ? "dictated so far. That is \(talks == 1 ? "a whole podcast episode" : "\(talks) podcast episodes")." : pages > 0 ? "dictated so far. That is \(pages == 1 ? "a page" : "\(pages) pages") of a book." : "dictated so far."),
            ("\(n) \(n == 1 ? "day" : "days")", n < 2 ? "Speak every day to build a streak." : n < 7 ? "in a row. Going strong." : n < 30 ? "in a row. Going strong into week \(n / 7 + 1)." : "in a row. Going strong into month \(n / 30 + 1)."),
            ("\(speed) words a minute", speed == 0 ? "Your speaking speed shows here." : speed > 36 ? "Your speed. That is \((Double(speed) / 36).formatted(.number.precision(.fractionLength(1)))) times as fast as people type on a phone." : "Your speed. People type about 36 on a phone."),  // 36.2: Palin et al. 2019, 37,000 people
        ]
    }
}
