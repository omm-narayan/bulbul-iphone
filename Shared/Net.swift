import Foundation
import Security

struct Problem: LocalizedError { let errorDescription: String?; var code = 0 }

/// The key, in the keychain group that the app and its keyboard share (the only group in Bulbul.entitlements, so it need not be named here).
enum Keychain {
    static let base: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: "Bulbul", kSecAttrAccount: "access"]
    static func read() -> Access? {
        var out: AnyObject?
        SecItemCopyMatching(base.merging([kSecReturnData: true]) { $1 } as CFDictionary, &out)
        return (out as? Data).flatMap { String(data: $0, encoding: .utf8) }.flatMap(Access.init)
    }
    static func save(_ a: Access?) -> Bool {
        SecItemDelete(base as CFDictionary)
        guard let a else { return true }
        return SecItemAdd(base.merging([kSecValueData: Data(a.text.utf8), kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]) { $1 } as CFDictionary, nil) == errSecSuccess
    }
}

/// The person's own words, in the same keychain group: the app writes them, the keyboard sends them along with the sound.
enum Words {
    static let most = 60  // the server takes 60 words of 40 letters
    private static let item = Keychain.base.merging([kSecAttrAccount: "words"]) { $1 }
    static func tidy(_ s: String) -> String { String(s.replacingOccurrences(of: ",", with: " ").split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(40)).trimmingCharacters(in: .whitespaces) }
    static func read() -> [String] {
        var out: AnyObject?
        SecItemCopyMatching(item.merging([kSecReturnData: true]) { $1 } as CFDictionary, &out)
        return (out as? Data).flatMap { String(data: $0, encoding: .utf8) }?.split(separator: "\n").map(String.init) ?? []
    }
    static func save(_ w: [String]) -> Bool {
        let d = Data(w.joined(separator: "\n").utf8), s = SecItemUpdate(item as CFDictionary, [kSecValueData: d] as CFDictionary)
        return s == errSecSuccess || s == errSecItemNotFound && SecItemAdd(item.merging([kSecValueData: d, kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]) { $1 } as CFDictionary, nil) == errSecSuccess
    }
    static var header: String { read().joined(separator: ",").addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "" }
}

enum Net {
    private static let session: URLSession = { let c = URLSessionConfiguration.ephemeral; c.timeoutIntervalForRequest = 40; return URLSession(configuration: c) }()

    static func call(_ path: String, _ a: Access, body: Data? = nil, words: String = "", wait: Double = 40) async throws -> [String: Any] {
        guard let url = URL(string: a.server + path) else { throw Problem(errorDescription: "No server address") }
        var r = URLRequest(url: url)
        r.timeoutInterval = wait
        r.httpMethod = body == nil ? "GET" : "POST"
        r.setValue("Bearer " + a.key, forHTTPHeaderField: "Authorization")
        if !words.isEmpty { r.setValue(words, forHTTPHeaderField: "Bulbul-Words") }
        let answer: (Data, URLResponse)
        do {
            if let body { answer = try await session.upload(for: r, from: body) } else { answer = try await session.data(for: r) }
        } catch { throw Problem(errorDescription: "Cannot reach Bulbul. Check the internet.") }
        let code = (answer.1 as? HTTPURLResponse)?.statusCode ?? 0
        let d = (try? JSONSerialization.jsonObject(with: answer.0)) as? [String: Any] ?? [:]
        guard code == 200 else {
            throw Problem(errorDescription: code == 401 ? "You are signed out. Open the Bulbul app." : d["error"] as? String ?? "Bulbul is not available right now (\(code))", code: code)
        }
        return d
    }

    /// "Text to Ramesh, no no, text to Rahul" -> what was meant. Any trouble, or 4 seconds without an answer: the text as it was heard.
    static func clean(_ text: String, _ a: Access) async -> String {
        guard !text.isEmpty else { return text }
        let new = try? await call("/clean", a, body: Data(text.utf8), wait: 4)["text"] as? String
        return new.flatMap { $0.isEmpty ? nil : $0 } ?? text
    }

    static func write(_ sound: [Int16], _ a: Access) async throws -> String {
        let wav = Sound.wav(sound)
        let words = Words.header
        do { return try await call("/transcribe", a, body: wav, words: words)["text"] as? String ?? "" } catch let e as Problem where e.code == 503 || e.code == 0 {
            try await Task.sleep(nanoseconds: 400_000_000)  // once more: a long dictation must not be lost to one bad moment
            return try await call("/transcribe", a, body: wav, words: words)["text"] as? String ?? ""
        }
    }
}
