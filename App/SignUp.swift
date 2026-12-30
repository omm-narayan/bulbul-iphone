// Sign in with a WhatsApp number and a code.
import SwiftUI

private enum Home {
    static let server = "https://claimjune.com/app"
    static let privacy = URL(string: "https://claimjune.com/privacy")!
    static func ask(_ what: String, _ d: [String: String], _ a: Access? = nil) async throws -> [String: Any] {
        try await Net.call("/access/" + what, a ?? Access(server: server), body: JSONSerialization.data(withJSONObject: d))
    }
}

struct SignUp: View {
    let done: (Access) -> Void
    @Environment(\.scenePhase) private var phase
    @AppStorage("request") private var request = ""  // kept: the person leaves for WhatsApp, and iOS may close the app meanwhile
    @State private var name = ""
    @State private var phone = ""
    @State private var code = ""
    @State private var note = ""
    @State private var agreed = false
    @State private var sent = false
    @State private var busy = false

    var body: some View {
        Section {
            if request.isEmpty {
                TextField("Name", text: $name).textContentType(.name)
                TextField("WhatsApp number", text: $phone).keyboardType(.phonePad).textContentType(.telephoneNumber)
                Toggle("When I tap the microphone, send my voice to Bulbul's server to be written down", isOn: $agreed)
                Button("Send code") { work { request = try await Home.ask("request", ["name": name, "phone": phone])["id"] as? String ?? ""; sent = false } }
                    .disabled(busy || !agreed || name.isEmpty || phone.filter(\.isNumber).count < 10)
            } else {
                TextField("6-digit code", text: $code).keyboardType(.numberPad).textContentType(.oneTimeCode)
                Button("Continue") { work(confirm) }.disabled(busy || code.count != 6)
                Button("Use another number") { start() }.disabled(busy)
            }
        } header: { Text("Sign in") } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text(!note.isEmpty ? note : request.isEmpty ? "You get a code on WhatsApp." : sent ? "The code is on WhatsApp. It works for 15 minutes." : "Sending your code…")
                Link("Privacy policy", destination: Home.privacy)
            }
        }
        .task(id: request + "\(phase)") { await wait() }
    }

    private func work(_ f: @escaping () async throws -> Void) {
        busy = true; note = ""
        Task { do { try await f() } catch { if [404, 410].contains((error as? Problem)?.code) { start() }; note = Self.big(error.localizedDescription) }; busy = false }
    }
    private static func big(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }
    private func start() { request = ""; code = ""; sent = false }

    private func confirm() async throws {
        let d = try await Home.ask("confirm", ["id": request, "code": code, "device": "iphone"])
        guard let k = d["key"] as? String, let a = Access(Home.server + "#" + k) else { throw Problem(errorDescription: "The server gave no key") }
        try keep(a); start()
    }
    private func keep(_ a: Access) throws {
        guard Keychain.save(a) else { throw Problem(errorDescription: "iOS did not store the key") }
        done(a)
    }

    /// Asks every 2 s whether the code went out, while the app is in front.
    private func wait() async {
        guard phase == .active else { return }
        while !request.isEmpty, !sent, !Task.isCancelled {
            do {
                switch try await Home.ask("status", ["id": request])["state"] as? String {
                case "code": sent = true
                case "refused", "replaced": start(); note = "The code could not be sent. Check that this number is on WhatsApp, then try again."
                default: break
                }
            } catch let e as Problem where e.code == 404 { start(); note = Self.big(e.localizedDescription) } catch {}
            try? await Task.sleep(for: .seconds(2))
        }
    }
}

struct Account: View {
    let gone: () -> Void

    var body: some View {
        Section {
            Link("Privacy policy", destination: Home.privacy)
            Button("Sign out") { _ = Keychain.save(nil); gone() }
        } header: { Text("Account") }
    }
}
