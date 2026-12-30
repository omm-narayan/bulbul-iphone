// The Bulbul app on the iPhone: it only sets the keyboard up. The work happens in Keyboard/.
import AVFAudio
import SwiftUI

@main struct BulbulApp: App {
    var body: some Scene { WindowGroup { Setup() } }
}

struct Setup: View {
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL
    @State private var access = Keychain.read()
    @State private var mic = AVAudioApplication.shared.recordPermission
    @State private var keyboard = Setup.added
    @State private var note = ""
    @State private var busy = false
    @State private var text = ""
    @FocusState private var typing: Bool

    private static let help = "In Settings tap Keyboards, switch on Bulbul, then Allow Full Access. Typing works without it; speaking needs it, to send your voice to Bulbul's server. The keyboard listens only after you tap its microphone."
    private static var added: Bool { (UserDefaults.standard.array(forKey: "AppleKeyboards") as? [String] ?? []).contains { $0.hasPrefix((Bundle.main.bundleIdentifier ?? "") + ".keyboard") } }

    var body: some View {
        NavigationStack {
            Form {
                if access == nil { SignUp { access = $0; note = "" } }
                Section {
                    if access != nil { row("Signed in", true) { EmptyView() } }
                    row("Microphone", mic == .granted) {
                        if mic == .undetermined { Button("Allow") { AVAudioApplication.requestRecordPermission { _ in Task { @MainActor in look() } } } } else if mic == .denied { Button("Settings", action: settings) }
                    }
                    row("Bulbul keyboard", keyboard) { Button("Settings", action: settings) }
                } footer: {
                    Text(note.isEmpty ? Self.help : note)
                }
                Section { NavigationLink { MyWords() } label: { Label("Dictionary", systemImage: "character.book.closed") } } footer: { Text("Names and words Bulbul should spell your way.") }
                Section("Try it") {
                    TextField("Tap here, hold 🌐 and choose Bulbul", text: $text, axis: .vertical).lineLimit(5...10).focused($typing)
                }
                if access != nil { Account { access = nil } }
            }
            .navigationTitle("Bulbul")
            .toolbar { if typing { Button("Done") { typing = false } } }
            .scrollDismissesKeyboard(.interactively)
        }
        .tint(Color(red: 0.84, green: 0.10, blue: 0.22))
        .onChange(of: phase) {
            look()
            // awake behind the others it would keep the keyboard, and the next app shows an empty place instead
            if phase != .active { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
        }
    }

    private func row(_ name: String, _ ok: Bool, @ViewBuilder _ act: () -> some View) -> some View {
        HStack {
            Label(name, systemImage: ok ? "checkmark.circle.fill" : "circle").accessibilityValue(ok ? "done" : "to do")
            Spacer()
            act().buttonStyle(.borderless)
        }
    }
    private func look() { mic = AVAudioApplication.shared.recordPermission; keyboard = Self.added }
    private func settings() { if let u = URL(string: UIApplication.openSettingsURLString) { openURL(u) } }

}
