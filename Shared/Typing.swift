import Foundation

/// What a keyboard does by itself while somebody types.
enum Typing {
    enum Capitals { case none, words, sentences, all }

    /// The next letter is a capital: at the start, after a full stop and a space, on a new line.
    static func capital(after before: String?, _ rule: Capitals) -> Bool {
        let s = before ?? ""
        switch rule {
        case .none: return false
        case .all: return true
        case .words: return s.last?.isWhitespace ?? true
        case .sentences:
            guard let end = s.last else { return true }
            if end.isNewline { return true }
            guard end.isWhitespace else { return false }
            return s.last { !$0.isWhitespace || $0.isNewline }.map { ".!?।\n".contains($0) } ?? true
        }
    }

    /// Two spaces after a word are a full stop.
    static func fullStop(_ before: String?) -> Bool {
        guard let s = before, s.last == " ", let c = s.dropLast().last else { return false }
        return c.isLetter || c.isNumber || c == ")" || c == "\""
    }
}
