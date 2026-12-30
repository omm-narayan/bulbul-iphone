import Foundation

/// The three words above the keys. words.txt (made by data_prep/suggest.py) knows how often a word is used and what follows it;
/// what the person types often is learned here, on the phone only. It works on its own queue: typing never waits for it.
///
final class Suggest: @unchecked Sendable {
    struct Offer: Equatable { let word: String, asTyped: Bool }

    private let queue = DispatchQueue(label: "suggest", qos: .userInitiated)
    private var words = [String](), low = [String](), often = [Double](), next = [Substring](), at = [String: Int]()
    private(set) var mine: [String: Int]

    init(_ file: URL?, mine: [String: Int]) {
        self.mine = mine
        queue.async { [self] in
            guard let file, let s = try? String(contentsOf: file, encoding: .utf8) else { return }
            for l in s.split(separator: "\n") {
                let p = l.split(separator: "\t", omittingEmptySubsequences: false)
                guard p.count == 3, let n = Double(p[1]) else { continue }
                at[p[0].lowercased()] = words.count
                words.append(String(p[0])); low.append(p[0].lowercased()); often.append(n / 1e7); next.append(p[2])
            }
        }
    }

    /// The word being typed, and the one before it: "." at the start of a sentence, "" when it is not a word.
    static func split(_ before: String) -> (last: String, now: String) {
        let now = String(before.reversed().prefix { $0.isLetter || $0 == "'" || $0 == "’" }.reversed()), rest = before.dropLast(now.count)
        guard let c = rest.last else { return (".", now) }
        guard c == " " else { return (c.isNewline ? "." : "", now) }
        let w = rest.reversed().drop { $0 == " " }
        guard let e = w.first, !".?!\n".contains(e) else { return (".", now) }
        return (String(w.prefix { $0.isLetter || $0 == "'" || $0 == "’" }.reversed()).lowercased(), now)
    }

    func offers(_ before: String, capital: Bool, then: @escaping @Sendable ([Offer]) -> Void) {
        queue.async { [self] in then(find(before, capital: capital)) }
    }

    /// A word was finished. After three times it is offered like any other.
    func learn(_ w: String) { queue.async { [self] in
        guard w.count > 1, w.count < 25 else { return }
        mine[w, default: 0] += 1
        if mine.count > 3000 { mine = mine.filter { $0.value > 1 } }
    } }
    func learned() -> [String: Int] { queue.sync { mine } }

    private func find(_ before: String, capital: Bool) -> [Offer] {
        let (last, typed) = Self.split(before), now = typed.lowercased().replacingOccurrences(of: "’", with: "'")
        var score = [String: Double]()
        for f in at[last].map({ next[$0] })?.split(separator: " ") ?? [] {
            let p = f.split(separator: ":")
            if p.count == 2, let n = Double(p[1]), p[0].lowercased().hasPrefix(now) { score[String(p[0])] = n / 1000 }
        }
        for (w, n) in mine where n > 2 && w.lowercased().hasPrefix(now) && !now.isEmpty { score[w, default: 0] += Double(min(n, 50)) * 2e-5 }
        if now.isEmpty {
            if score.count < 3 { for f in at["."].map({ next[$0] })?.split(separator: " ") ?? [] { if let w = f.split(separator: ":").first { score[String(w), default: 0] += 1e-6 } } }
        } else {
            var i = first(now)
            while i < low.count, low[i].hasPrefix(now) { score[words[i], default: 0] += often[i] * (low[i] == now ? 3 : 1); i += 1 }
            if now.count > 2, at[now] == nil { for (w, c) in near(now) { if let j = at[w] { score[words[j], default: 0] += often[j] * c } } }
        }
        let known = at[now] != nil || mine[typed, default: 0] > 2
        var seen = Set<String>(), out = [Offer]()
        if !now.isEmpty, !known { out.append(Offer(word: typed, asTyped: true)); seen.insert(now) }
        for (w, _) in score.sorted(by: { ($0.value, $1.key) > ($1.value, $0.key) }) where out.count < 3 && seen.insert(w.lowercased()).inserted {
            let all = typed.count > 1 && typed == typed.uppercased(), big = typed.isEmpty ? capital : typed.first!.isUppercase
            out.append(Offer(word: all ? w.uppercased() : big ? w.prefix(1).uppercased() + w.dropFirst() : w, asTyped: false))
        }
        return out
    }

    private func first(_ p: String) -> Int {
        var a = 0, b = low.count
        while a < b { let m = (a + b) / 2; if low[m] < p { a = m + 1 } else { b = m } }
        return a
    }

    // MARK: swiping: the finger is dragged from letter to letter and the word that fits its path best is typed

    /// `path` and `keys` (the middle of every letter) in key widths. The best word first.
    func swiped(_ path: [SIMD2<Double>], keys: [Character: SIMD2<Double>], after before: String) -> [String] { queue.sync {
        guard let a = path.first, let z = path.last, path.count > 1 else { return [] }
        let mark = Self.even(path), long = Self.length(path), starts = keys.filter { Self.far($0.value, a) < 1.3 }.keys, ends = Set(keys.filter { Self.far($0.value, z) < 1.3 }.keys)
        var follow = [String: Double](), best = [(w: String, s: Double)]()
        for f in at[Self.split(before).last].map({ next[$0] })?.split(separator: " ") ?? [] { let p = f.split(separator: ":"); if p.count == 2, let n = Double(p[1]) { follow[p[0].lowercased()] = n / 1000 } }
        func weigh(_ w: String, _ l: String, _ p: Double) {
            guard let e = l.utf8.last, ends.contains(Character(Unicode.Scalar(e))) else { return }
            var way = [SIMD2<Double>]()
            for c in l where c != "'" { guard let k = keys[c] else { return }; if way.last != k { way.append(k) } }
            let far = Self.length(way)
            guard way.count > 1, abs(far - long) < 1.5 + 0.3 * max(far, long) else { return }
            var d = 0.0
            for (x, y) in zip(mark, Self.even(way)) { let v = x - y; d += (v * v).sum() }
            best.append((w, -d / Double(Self.dots) * 10 + 0.7 * log(p + (follow[l] ?? 0))))  // weighed on simulated sloppy swipes
        }
        for c in starts { var i = first(String(c)); while i < low.count, low[i].first == c { if low[i].count > 1 { weigh(words[i], low[i], often[i]) }; i += 1 } }
        for (w, n) in mine where n > 2 { let l = w.lowercased(); if let c = l.first, starts.contains(c), at[l] == nil, l.allSatisfy({ $0.isASCII }) { weigh(w, l, Double(min(n, 50)) * 2e-5) } }
        return best.sorted { ($0.s, $1.w) > ($1.s, $0.w) }.prefix(4).map { b in mine.first { $0.value > 2 && $0.key.lowercased() == b.w.lowercased() }?.key ?? b.w }  // written as the person writes it
    } }

    private static let dots = 32
    private static func far(_ a: SIMD2<Double>, _ b: SIMD2<Double>) -> Double { let v = a - b; return (v * v).sum().squareRoot() }
    private static func length(_ p: [SIMD2<Double>]) -> Double { var n = 0.0; for i in p.indices.dropFirst() { n += far(p[i - 1], p[i]) }; return n }
    /// The same number of points, evenly spread, on every path: then two paths can be compared point by point.
    private static func even(_ p: [SIMD2<Double>]) -> [SIMD2<Double>] {
        let step = length(p) / Double(dots - 1)
        guard step > 0 else { return Array(repeating: p[0], count: dots) }
        var out = [p[0]], gone = 0.0
        out.reserveCapacity(dots)
        for i in p.indices.dropFirst() {
            let d = far(p[i - 1], p[i])
            while out.count < dots, gone + d >= Double(out.count) * step - 1e-9, d > 0 { out.append(p[i - 1] + (p[i] - p[i - 1]) * min(1, (Double(out.count) * step - gone) / d)) }
            gone += d
        }
        while out.count < dots { out.append(p[p.count - 1]) }
        return out
    }

    /// Words one slip of a finger away, and how likely the slip is.
    private static let beside: [Character: String] = { var d = [Character: String](); for r in ["qwertyuiop", "asdfghjkl", "zxcvbnm"] { let c = Array(r); for i in c.indices { d[c[i]] = String(c[max(0, i - 1)...min(c.count - 1, i + 1)]) } }; return d }()
    private func near(_ s: String) -> [String: Double] {
        let c = Array(s), abc = Array("abcdefghijklmnopqrstuvwxyz'")
        var out = [String: Double]()
        func add(_ x: [Character], _ p: Double) { let w = String(x); out[w] = max(out[w] ?? 0, p) }
        for i in 0...c.count {
            for l in abc { var x = c; x.insert(l, at: i); add(x, l == "'" ? 0.3 : 0.04) }
            guard i < c.count else { break }
            var x = c; x.remove(at: i); add(x, 0.04)
            for l in abc where l != c[i] { var x = c; x[i] = l; add(x, Self.beside[c[i]]?.contains(l) == true ? 0.1 : 0.015) }
            if i + 1 < c.count { var x = c; x.swapAt(i, i + 1); add(x, 0.1) }
        }
        return out
    }
}
