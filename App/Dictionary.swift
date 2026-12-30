import SwiftUI

/// The person's own words: names and terms that Bulbul spells their way.
struct MyWords: View {
    @State private var words = Words.read()
    @State private var new = ""
    @State private var note = ""
    @FocusState private var typing: Bool

    var body: some View {
        List {
            Section {
                HStack {
                    TextField("Add a name or word", text: $new).focused($typing).autocorrectionDisabled().textInputAutocapitalization(.words).submitLabel(.done).onSubmit(add)
                    Button("Add", action: add).disabled(Words.tidy(new).isEmpty)
                }
            } footer: { Text(note.isEmpty ? "Names, companies and terms Bulbul gets wrong. Write them as they should appear." : note) }
            if !words.isEmpty {
                Section("\(words.count) of \(Words.most)") {
                    ForEach(words, id: \.self) { Text($0) }.onDelete { i in var w = words; w.remove(atOffsets: i); keep(w) }
                }
            }
        }
        .navigationTitle("Dictionary").navigationBarTitleDisplayMode(.inline)
        .toolbar { if !words.isEmpty { EditButton() } }
    }

    private func add() {
        let w = Words.tidy(new)
        guard !w.isEmpty else { return }
        guard words.count < Words.most || words.contains(where: { $0.lowercased() == w.lowercased() }) else { note = "The dictionary is full. Remove a word first."; return }
        if keep([w] + words.filter { $0.lowercased() != w.lowercased() }) { new = ""; typing = true }
    }
    @discardableResult private func keep(_ w: [String]) -> Bool {
        guard Words.save(w) else { note = "iOS did not store the word"; return false }
        words = w; note = ""
        return true
    }
}
