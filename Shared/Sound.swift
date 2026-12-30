// 16 kHz mono sound.
import Foundation

enum Sound {
    static let rate = 16000

    /// The web page is asked for 16 kHz, but WebKit may answer in the microphone's own rate: each new sample is the mean of the old ones it covers.
    static func to16k(_ x: [Int16], from: Double) -> [Int16] {
        guard from > Double(rate), !x.isEmpty else { return x }
        let step = from / Double(rate)
        return (0..<Int(Double(x.count) / step)).map { i in
            let a = Int(Double(i) * step), b = min(x.count, max(a + 1, Int(Double(i + 1) * step)))
            return Int16(x[a..<b].reduce(0) { $0 + Int($1) } / (b - a))
        }
    }

    static func loud<S: Collection>(_ x: S) -> Double where S.Element == Int16 {
        x.isEmpty ? 0 : sqrt(x.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(x.count)) / 32768
    }

    /// How loud and how sharp each 20 ms is, for the ribbon.
    static func levels(_ part: [Int16], _ ear: inout Ear) -> [(loud: Double, sharp: Double)] {
        stride(from: 0, to: part.count, by: 320).map { i in
            let x = part[i..<min(i + 320, part.count)]
            let turns = zip(x, x.dropFirst()).reduce(0) { $0 + (($1.0 < 0) != ($1.1 < 0) ? 1 : 0) }  // many for "s", few for "aa"
            return (ear.level(20 * log10(loud(x) + 1e-6)), min(1, Double(turns) / Double(x.count) * 4))
        }
    }

    static func spoken(_ s: [Int16]) -> Bool { stride(from: 0, to: s.count, by: 320).contains { loud(s[$0..<min($0 + 320, s.count)]) > 0.004 } }

    static func wav(_ s: [Int16]) -> Data {
        var d = Data()
        func n<T: FixedWidthInteger>(_ x: T) { withUnsafeBytes(of: x.littleEndian) { d.append(contentsOf: $0) } }
        d.append(Data("RIFF".utf8)); n(UInt32(36 + s.count * 2)); d.append(Data("WAVEfmt ".utf8))
        n(UInt32(16)); n(UInt16(1)); n(UInt16(1)); n(UInt32(rate)); n(UInt32(rate * 2)); n(UInt16(2)); n(UInt16(16))
        d.append(Data("data".utf8)); n(UInt32(s.count * 2)); s.withUnsafeBytes { d.append(contentsOf: $0) }
        return d
    }
}

/// A phone's raw microphone is far quieter than a Mac's, and everybody holds it differently: the ribbon goes by the loudest and the
/// quietest it heard lately (in dB), not by fixed numbers.
struct Ear {
    private var top = -36.0, floor = -62.0
    mutating func level(_ db: Double) -> Double {
        top += db > top ? (db - top) * 0.5 : -0.02  // a loud word counts at once and is forgotten slowly: 1 dB a second
        floor += db < floor ? (max(db, -80) - floor) * 0.2 : 0.12
        floor = min(floor, top - 22)  // in a silent room the noise does not grow into a voice
        top = max(top, -52)
        return min(1, max(0, (db - floor - 7) / (top - floor - 7)))
    }
}

/// A long recording is handed over in pieces at the speaker's pauses, so most of it is written before the last tap.
struct Pieces {
    private(set) var rest = [Int16](), quiet = 0, top = 0.0

    mutating func add(_ part: [Int16]) -> [Int16]? {
        rest += part
        let l = Sound.loud(part)
        top = max(l, top * 0.998)
        quiet = l < min(0.008, top * 0.15) ? quiet + part.count : 0
        guard rest.count > 10 * Sound.rate, quiet > Sound.rate * 45 / 100 else { return nil }  // a real pause, not a gap inside a sentence
        let keep = Sound.rate / 5, piece = Array(rest.dropLast(keep))
        rest = Array(rest.suffix(keep)); quiet = 0
        return piece
    }
}

/// Where to send the voice, and this person's own key: address, #, key.
struct Access: Equatable {
    let server: String, key: String

    init?(_ s: String) {
        let p = s.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "#", maxSplits: 1).map(String.init)
        guard p.count == 2, let u = URL(string: p[0]), u.scheme == "https", u.host != nil, p[1].hasPrefix("bulbul_"), !p[1].contains(where: \.isWhitespace) else { return nil }
        server = p[0].hasSuffix("/") ? String(p[0].dropLast()) : p[0]; key = p[1]
    }
    var text: String { server + "#" + key }

    /// Signing in: the server, and no key yet.
    init(server s: String) { server = s; key = "" }
}
