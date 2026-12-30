// The Bulbul keyboard: letters, and a microphone in the corner. Tap it, speak, tap again (or hold it while you speak), and the
// text is typed where the cursor is, without leaving the app.
import AVFAudio
import Combine
import SwiftUI
import UIKit

final class KeyboardController: UIInputViewController {
    private lazy var bird = Bird(self)
    private let letters = Letters(), mic = UIButton(type: .custom), left = UIButton(type: .system), drop = UIButton(type: .system), menu = UIButton(type: .custom)
    private var desk: UIViewController?, lead = NSLayoutConstraint()
    private var silk = UIView(), watch = Set<AnyCancellable>(), pressed: Double?, tall = NSLayoutConstraint(), spaceAt = Date.distantPast
    private var before = "", rule = Typing.Capitals.sentences, looking: Timer?, typedAt = Date.distantPast
    private let row = UIStackView(), suggest = Suggest(Bundle.main.url(forResource: "words", withExtension: "txt"), mine: UserDefaults.standard.dictionary(forKey: "mine") as? [String: Int] ?? [:])
    private var offers = [Suggest.Offer](), asked = 0, helping = true, soft = false, swiped: String?  // soft: the last space came with a suggestion; swiped: the word that was just swiped

    override func viewDidLoad() {
        super.viewDidLoad()
        let h = UIHostingController(rootView: Bar(bird: bird))
        view.backgroundColor = Paint.touchable
        silk = h.view; silk.backgroundColor = Paint.touchable; silk.alpha = 0
        addChild(h); h.didMove(toParent: self)
        letters.type = { [weak self] in self?.type($0) }
        letters.delete = { [weak self] in self?.erase(word: $0) }
        letters.swipe = { [weak self] in self?.swipe($0, $1) }
        letters.move = { [weak self] in self?.textDocumentProxy.adjustTextPosition(byCharacterOffset: $0) }
        mic.layer.cornerRadius = 19; mic.setPreferredSymbolConfiguration(.init(pointSize: 18, weight: .semibold), forImageIn: .normal)
        mic.tintColor = Paint.cheek
        mic.addTarget(self, action: #selector(micDown(_:_:)), for: .touchDown)
        mic.addTarget(self, action: #selector(micUp(_:_:)), for: [.touchUpInside, .touchUpOutside, .touchCancel])
        left.titleLabel?.font = .preferredFont(forTextStyle: .subheadline); left.titleLabel?.numberOfLines = 2; left.contentHorizontalAlignment = .leading
        left.addTarget(self, action: #selector(leftTap), for: .touchUpInside)
        drop.setImage(UIImage(systemName: "xmark"), for: .normal); drop.accessibilityLabel = "Discard"; drop.tintColor = .label
        drop.addTarget(self, action: #selector(dropTap), for: .touchUpInside)
        menu.tintColor = .label; menu.setPreferredSymbolConfiguration(.init(pointSize: 18, weight: .regular), forImageIn: .normal)
        menu.addTarget(self, action: #selector(menuTap), for: .touchUpInside)
        row.distribution = .fillEqually
        for i in 0..<3 {
            let b = UIButton(type: .custom, primaryAction: nil)
            b.tag = i; b.titleLabel?.font = .systemFont(ofSize: 17); b.titleLabel?.lineBreakMode = .byTruncatingMiddle
            b.setTitleColor(.label, for: .normal); b.setTitleColor(.secondaryLabel, for: .highlighted)
            b.addTarget(self, action: #selector(offerTap), for: .touchUpInside)
            if i > 0 {
                let line = UIView(frame: CGRect(x: 0, y: 9, width: 1, height: 22)); line.backgroundColor = .separator; b.addSubview(line)
            }
            row.addArrangedSubview(b)
        }
        silk.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(silkTap)))
        for v in [left, drop, row, menu, mic, silk, letters] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(v) }
        tall = view.heightAnchor.constraint(equalToConstant: 268)
        tall.priority = .init(999)
        lead = left.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 14)
        NSLayoutConstraint.activate([
            tall,
            menu.centerYAnchor.constraint(equalTo: mic.centerYAnchor), menu.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 4), menu.widthAnchor.constraint(equalToConstant: 42), menu.heightAnchor.constraint(equalToConstant: 42),
            mic.topAnchor.constraint(equalTo: view.topAnchor, constant: 6), mic.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -8), mic.widthAnchor.constraint(equalToConstant: 58), mic.heightAnchor.constraint(equalToConstant: 38),
            drop.centerYAnchor.constraint(equalTo: mic.centerYAnchor), drop.trailingAnchor.constraint(equalTo: mic.leadingAnchor, constant: -4), drop.widthAnchor.constraint(equalToConstant: 40), drop.heightAnchor.constraint(equalToConstant: 40),
            left.centerYAnchor.constraint(equalTo: mic.centerYAnchor), lead, left.trailingAnchor.constraint(equalTo: drop.leadingAnchor), left.heightAnchor.constraint(equalToConstant: 40),
            row.centerYAnchor.constraint(equalTo: mic.centerYAnchor), row.leadingAnchor.constraint(equalTo: menu.trailingAnchor), row.trailingAnchor.constraint(equalTo: mic.leadingAnchor, constant: -4), row.heightAnchor.constraint(equalToConstant: 40),
        ] + [letters, silk].flatMap { [$0.topAnchor.constraint(equalTo: view.topAnchor, constant: 48), $0.leadingAnchor.constraint(equalTo: view.leadingAnchor), $0.trailingAnchor.constraint(equalTo: view.trailingAnchor), $0.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -4)] })
        bird.$state.removeDuplicates().receive(on: DispatchQueue.main).sink { [weak self] in self?.turn(to: $0) }.store(in: &watch)
        bird.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] in self?.dress() }.store(in: &watch)
        dress()
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        if (letters.globe != nil) != needsInputModeSwitchKey { letters.globe = needsInputModeSwitchKey ? { [weak self] in self?.advanceToNextInputMode() } : nil }  // iOS may know it only now
        let h = (view.window?.windowScene?.effectiveGeometry.interfaceOrientation.isLandscape ?? false) ? 204.0 : 268  // lying down, the phone has little room above the keys
        if tall.constant != h { tall.constant = h }
    }
    override func viewDidAppear(_ a: Bool) { super.viewDidAppear(a); bird.appear(); look(fresh: true)
        // iOS holds touches at the edge of the screen back for a moment, in case they become a swipe: Q, A and P came late.
        view.window?.gestureRecognizers?.forEach { $0.delaysTouchesBegan = false }
    }
    override func viewWillDisappear(_ a: Bool) { letters.finish(); letters.release(); bird.disappear(); UserDefaults.standard.set(suggest.learned(), forKey: "mine"); super.viewWillDisappear(a) }
    override func textDidChange(_ t: UITextInput?) { super.textDidChange(t); lookSoon() }
    override func selectionDidChange(_ t: UITextInput?) { super.selectionDidChange(t); lookSoon() }

    /// Asking the other app for its text makes the keyboard wait for the answer, so it is asked only once the fingers rest.
    /// Until then the keyboard goes by `before`, what it typed itself.
    private func lookSoon() {
        looking?.invalidate()
        looking = .scheduledTimer(withTimeInterval: Date().timeIntervalSince(typedAt) < 0.5 ? 0.6 : 0.1, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }
    }

    // MARK: the microphone in the corner

    /// A tap leaves it on until the next tap; held down, it ends when it is let go. The second tap of a quick double tap does not end it.
    /// The finger's own times (UIEvent): opening the recorder can hold the keyboard up, and a short tap must not look like a long one.
    @objc private func micDown(_: UIButton, _ e: UIEvent) {
        letters.finish()
        if bird.state == .listening { if bird.since > 0.45 { bird.finish() }; return }
        bird.start()
        pressed = bird.state == .listening ? e.timestamp : nil
    }
    @objc private func micUp(_: UIButton, _ e: UIEvent) {
        defer { pressed = nil }
        if let p = pressed, e.timestamp - p > 0.45, bird.state == .listening { bird.finish() }
    }
    @objc private func silkTap() { if bird.state == .listening, bird.since > 0.45 { bird.finish() } }
    @objc private func leftTap() { bird.state != .idle ? bird.cancel() : bird.kept.isEmpty ? () : bird.putKept() }
    @objc private func dropTap() { bird.dropKept() }

    /// The letters sink away and the voice bar opens in their place, and back.
    private func turn(to s: Silk.State) {
        let on = s != .idle
        if on, desk != nil { menuTap() }
        letters.isUserInteractionEnabled = !on
        if on { letters.release() }
        let calm = UIAccessibility.isReduceMotionEnabled
        UIView.animate(withDuration: 0.42, delay: 0, usingSpringWithDamping: 0.86, initialSpringVelocity: 0, options: [.beginFromCurrentState, .allowUserInteraction]) { [self] in
            letters.alpha = on ? 0 : 1
            letters.transform = on && !calm ? CGAffineTransform(translationX: 0, y: 34).scaledBy(x: 0.96, y: 0.96) : .identity
            silk.alpha = on ? 1 : 0
            silk.transform = on || calm ? .identity : CGAffineTransform(scaleX: 0.7, y: 0.7)
        }
        letters.accessibilityElementsHidden = on
        if !on { look() }
    }

    private func dress() {
        let s = bird.state, kept = s == .idle && !bird.kept.isEmpty
        mic.setImage(UIImage(systemName: s == .listening ? "checkmark" : "mic.fill"), for: .normal)
        mic.accessibilityLabel = s == .listening ? "Finish and type" : "Speak"
        mic.backgroundColor = Paint.crimson; mic.isEnabled = s != .writing; mic.alpha = s == .writing ? 0.4 : 1
        UIView.performWithoutAnimation {
            left.setTitle(s != .idle ? "Cancel" : desk != nil ? "" : kept ? "Insert: " + bird.kept : bird.note, for: .normal)
            left.layoutIfNeeded()
        }
        left.tintColor = s == .idle && !kept ? .secondaryLabel : .label
        left.isUserInteractionEnabled = s != .idle || kept
        left.titleLabel?.lineBreakMode = .byTruncatingTail
        drop.isHidden = !kept || desk != nil; left.isHidden = desk != nil
        menu.isHidden = s != .idle; lead.constant = menu.isHidden ? 14 : 48
        menu.setImage(UIImage(systemName: desk == nil ? "line.3.horizontal" : "xmark"), for: .normal); menu.accessibilityLabel = desk == nil ? "Menu" : "Close"
        showOffers()
    }

    /// The three lines open the menu in the place of the letters; the cross brings the letters back.
    @objc private func menuTap() {
        if let d = desk {
            d.willMove(toParent: nil); d.view.removeFromSuperview(); d.removeFromParent(); desk = nil
        } else {
            letters.finish()
            let d = UIHostingController(rootView: Desk(tally: bird.tally, style: bird.style, pick: { [weak self] in self?.bird.style = $0 }))
            d.view.backgroundColor = .clear; d.view.frame = view.bounds; d.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            addChild(d); view.insertSubview(d.view, at: 0); d.didMove(toParent: self); desk = d
        }
        letters.isHidden = desk != nil
        dress()
    }

    // MARK: the words above the keys

    private func showOffers() {
        row.isHidden = bird.state != .idle || !bird.kept.isEmpty || !bird.note.isEmpty || !helping || desk != nil
        guard !row.isHidden else { return }
        for case let b as UIButton in row.arrangedSubviews {
            let o = b.tag < offers.count ? offers[b.tag] : nil, s = o.map { $0.asTyped ? "“\($0.word)”" : $0.word } ?? ""
            if b.title(for: .normal) != s { b.setTitle(s, for: .normal); b.accessibilityLabel = o?.word; b.isEnabled = o != nil }
        }
    }

    /// The other readings of the path are offered above the keys; one tap swaps the word.
    private func swipe(_ path: [SIMD2<Double>], _ keys: [Character: SIMD2<Double>]) {
        let all = suggest.swiped(path, keys: keys, after: before).map { letters.shift == .locked ? $0.uppercased() : letters.shift == .on ? $0.prefix(1).uppercased() + $0.dropFirst() : $0 }
        guard let w = all.first else { return }
        guard helping else { textDocumentProxy.insertText(w); before += w; return typed() }  // an address has no spaces, and is nobody's word
        let s = gap + w + " "
        textDocumentProxy.insertText(s); before += s
        soft = true; spaceAt = .distantPast; swiped = w; asked += 1
        offers = all.dropFirst().prefix(3).map { Suggest.Offer(word: $0, asTyped: false) }
        typed(); showOffers()
    }

    /// A whole word after a letter or a sign needs a space first.
    private var gap: String { before.last.map { $0.isWhitespace || "(\"@#/-".contains($0) } ?? true ? "" : " " }

    private func ask() {
        guard swiped == nil, helping else { return }
        asked += 1
        let mine = asked
        suggest.offers(before, capital: letters.shift != .off) { [weak self] o in DispatchQueue.main.async { if let self, self.asked == mine { self.offers = o; self.showOffers() } } }
    }

    @objc private func offerTap(_ b: UIButton) {
        letters.finish()
        guard b.tag < offers.count else { return }
        let o = offers[b.tag], now = swiped.map { $0 + " " } ?? Suggest.split(before).now
        swiped = nil
        for _ in now { textDocumentProxy.deleteBackward(); _ = before.popLast() }
        let s = (now.isEmpty ? gap : "") + o.word + " "
        textDocumentProxy.insertText(s); before += s
        for _ in 0..<(o.asTyped ? 3 : 1) { suggest.learn(o.word) }  // tapping one's own spelling says: this is a word
        UIDevice.current.playInputClick()
        soft = true; spaceAt = .distantPast
        typed()
    }

    // MARK: typing

    private func type(_ s: String) {
        if let w = swiped { swiped = nil; suggest.learn(w) }
        if soft {
            soft = false
            if s == " " { spaceAt = Date(); return ask() }  // it is there already
            if ".,?!:;)".contains(s), before.last == " " { textDocumentProxy.deleteBackward(); before.removeLast() }
        }
        if helping, let c = s.first, !c.isLetter, c != "'" {
            let w = Suggest.split(before)
            if !w.now.isEmpty { suggest.learn(w.last == "." ? w.now.lowercased() : w.now) }
        }
        if s == " ", Date().timeIntervalSince(spaceAt) < 0.6, Typing.fullStop(before) {
            textDocumentProxy.deleteBackward(); textDocumentProxy.insertText(". ")
            before.removeLast(); before += ". "; spaceAt = .distantPast
        } else {
            textDocumentProxy.insertText(s)
            before += s; spaceAt = s == " " ? Date() : .distantPast
        }
        typed()
    }

    private func erase(word: Bool) {
        soft = false
        if before.isEmpty { before = textDocumentProxy.documentContextBeforeInput ?? "" }  // an app tells only the last part of a long text
        if let w = swiped, before.hasSuffix(w + " ") { swiped = nil; for _ in 0...w.count { textDocumentProxy.deleteBackward(); _ = before.popLast() }; typed(); return }  // a wrong swipe goes with one tap
        swiped = nil
        let tail = before.reversed().prefix { $0.isWhitespace }.count, n = tail + before.dropLast(tail).reversed().prefix { !$0.isWhitespace }.count
        for _ in 0..<(word ? max(1, n) : 1) { textDocumentProxy.deleteBackward(); _ = before.popLast() }
        typed()
    }

    private func typed() {
        typedAt = Date()
        bird.typed()
        letters.capital(Typing.capital(after: before, rule))
        ask(); lookSoon()
    }

    /// What the text box asks for: capitals, dark keys, the word on the return key, numbers first.
    private func look(fresh: Bool = false) {
        looking?.invalidate()
        let p = textDocumentProxy  // not its keyboardAppearance: after a change of app iOS leaves "dark" there, and the letters were white on white
        let now = p.documentContextBeforeInput ?? ""
        if now.isEmpty != before.isEmpty || !(now.hasSuffix(before) || before.hasSuffix(now)) { soft = false; swiped = nil; offers = [] }  // somebody else changed the text, or the cursor moved
        before = now
        rule = switch p.autocapitalizationType ?? .sentences { case .none: .none; case .words: .words; case .allCharacters: .all; default: .sentences }
        letters.capital(Typing.capital(after: before, rule))
        letters.enter = switch p.returnKeyType ?? .default { case .search, .google, .yahoo: ("magnifyingglass", "Search", true); case .send: ("arrow.up", "Send", true); case .go, .join, .route, .continue: ("arrow.right", "Go", true); case .done: ("checkmark", "Done", true); case .next: ("arrow.right.to.line", "Next", false); default: ("return", "Return", false) }
        if before.last != " " { soft = false; swiped = nil }
        let kind = p.keyboardType ?? .default
        helping = p.autocorrectionType != .no && ![.emailAddress, .URL, .numberPad, .decimalPad, .phonePad, .asciiCapableNumberPad].contains(kind)  // names, passwords and addresses are nobody's words
        ask(); showOffers()
        if fresh { letters.page = [.numberPad, .decimalPad, .numbersAndPunctuation, .asciiCapableNumberPad].contains(p.keyboardType ?? .default) ? .numbers : .letters }
    }
}

/// The voice bar, drawn only while it is there.
struct Bar: View {
    @ObservedObject var bird: Bird
    var body: some View {
        VStack(spacing: 14) {
            Ribbon(wave: bird.wave)
            .frame(height: 116)
            Text(bird.state == .listening ? "Tap to finish, or let go if you are holding" : bird.state == .writing ? "Writing" : " ").font(.footnote).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .accessibilityElement()
        .accessibilityLabel(bird.state == .writing ? "Bulbul is writing" : "Bulbul is listening")
    }
}

@MainActor final class Bird: ObservableObject {
    @Published var state = Silk.State.idle {
        didSet {
            silk.state = state; wave.on = true
            if state == .idle { DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { if self.state == .idle { self.wave.on = false } } }
        }
    }
    var since: Double { Date().timeIntervalSince(started) }
    @Published var note = ""
    @Published var kept = Bird.unsent  // written, but the text box was gone by then
    let silk = Silk()
    lazy var wave = Wave(silk)  // draws nothing while the letters are there
    var style = Style(rawValue: UserDefaults.standard.string(forKey: "style") ?? "") ?? .formal { didSet { UserDefaults.standard.set(style.rawValue, forKey: "style") } }
    private(set) var tally: Tally {  // read each time: the keyboard before this one may still be writing
        get { UserDefaults.standard.data(forKey: "tally").flatMap { try? JSONDecoder().decode(Tally.self, from: $0) } ?? Tally() }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: "tally") }
    }

    private static weak var shown: Bird?
    private static var unsent = ""  // outlives one keyboard: iOS makes a new one for the next text box
    private unowned let board: KeyboardController
    private var capture: Capture?, access: Access?
    private var ear = Ear(), pieces = Pieces(), waiting = [Task<String, Error>](), spoke = 0.0, turn = 0, heard = false, finishing = false, visible = false
    private var place: UUID?, started = Date(), lastSound = Date(), watch: Timer?, ready: Timer?

    init(_ b: KeyboardController) { board = b }

    func appear() {
        visible = true; Self.shown = self; kept = Self.unsent
        guard board.hasFullAccess else { note = "To speak: Settings > Bulbul > Keyboards > Allow Full Access"; return }
        find()
        if access == nil { note = "Open the Bulbul app and sign in" } else if AVAudioApplication.shared.recordPermission != .granted { note = "Open the Bulbul app and allow the microphone" } else { note = "" }
        prepareSoon()
    }

    /// The recorder is ready before the mic is tapped, but it takes a while to make: never in the middle of a word.
    private func find() { access = Keychain.read() }
    private func prepareSoon() {
        ready?.invalidate()
        guard capture == nil else { return }
        ready = .scheduledTimer(withTimeInterval: 0.8, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.prepare() } }
    }
    private func prepare() {
        ready?.invalidate()
        guard capture == nil, visible else { return }
        capture = Capture(in: board.view); capture?.on = { [weak self] in self?.hear($0) }
    }

    /// The keyboard goes away: the microphone closes at once and an unfinished dictation is dropped. What is being written is kept.
    func disappear() {
        visible = false; ready?.invalidate()
        if state == .listening { cancel() }
        capture?.close(); capture = nil
    }

    func start() {
        guard state == .idle else { return }
        appear(); if note.isEmpty { prepare() }
        guard note.isEmpty, let access, let capture else { return }
        turn += 1; pieces = Pieces(); waiting = []; heard = false; finishing = false
        place = board.textDocumentProxy.documentIdentifier
        started = Date(); lastSound = started
        state = .listening
        Task { _ = try? await Net.call("/me", access) }  // opens the connection while the person speaks
        capture.start()
        watch?.invalidate()
        watch = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }
    }

    /// A phone call or an alarm can take the microphone: what was said until then is written. Nobody forgets it open for hours either.
    private func look() {
        guard state == .listening else { return }
        if Date().timeIntervalSince(lastSound) > 5 { heard ? finish() : fail("The microphone did not start. Is another app using it?") } else if Date().timeIntervalSince(started) > 600 { finish() }
    }

    private func hear(_ e: Capture.Event) {
        guard state == .listening || finishing else { return }
        switch e {
        case .started: lastSound = Date(); UIImpactFeedbackGenerator(style: .medium).impactOccurred()  // now it hears
        case .sound(let x):
            heard = true; lastSound = Date()
            silk.hear(Sound.levels(x, &ear))
            if let p = pieces.add(x), Sound.spoken(p) { send(p) }
        case .stopped: finishing ? write() : finish()
        case .failed where heard: finishing ? write() : finish()  // what was said until then is written
        case .failed(let why):
            fail(why == "NotAllowedError" ? "iOS did not give the microphone (\(why)). Open the Bulbul app and allow it." : why == "NoRecorder" ? "Lockdown Mode blocks recording in a keyboard" : "The microphone did not start (\(why))")
        }
    }

    private func send(_ x: [Int16]) { if let access { waiting.append(Task { try await Net.write(x, access) }) } }

    func cancel() {
        turn += 1; finishing = false
        watch?.invalidate(); capture?.stop(); waiting.forEach { $0.cancel() }; waiting = []
        state = .idle
    }
    private func fail(_ s: String) { cancel(); note = s }

    func finish() {
        guard !finishing else { return }
        finishing = true; spoke = Date().timeIntervalSince(started)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        watch?.invalidate(); capture?.stop()
        state = .writing
        let mine = turn
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { if self.turn == mine, self.finishing { self.write() } }  // the page did not answer
    }

    private func write() {
        finishing = false
        let rest = pieces.rest, mine = turn
        if Sound.spoken(rest) { send(rest) }
        guard !waiting.isEmpty else { state = .idle; note = "I did not hear anything"; return }
        let all = waiting
        Task {
            var said = [String](), failed: Error?
            for t in all { do { said.append(try await t.value) } catch { failed = error } }
            guard mine == turn else { return }
            let heard = said.filter { !$0.isEmpty }.joined(separator: " "), text = if let access { await Net.clean(heard, access) } else { heard }
            guard mine == turn else { return }  // cancelled meanwhile
            if !text.isEmpty { tally.add(text, seconds: spoke, day: Tally.day()); put(style.apply(text)) }
            state = .idle
            if let failed { note = failed.localizedDescription } else if text.isEmpty { note = "I did not hear any words" }
        }
    }

    private func put(_ text: String) {
        guard visible, board.textDocumentProxy.documentIdentifier == place else { Self.unsent = text; kept = text; Self.shown?.kept = text; return }
        type(text)
    }
    private func type(_ text: String) {
        let before = board.textDocumentProxy.documentContextBeforeInput?.last
        board.textDocumentProxy.insertText((before.map { !$0.isWhitespace } ?? false ? " " : "") + text + " ")
    }
    func putKept() { type(kept); dropKept() }
    func dropKept() { Self.unsent = ""; kept = "" }

    func typed() { if !note.isEmpty { note = "" }; if access != nil, capture == nil { prepareSoon() } }  // an old message goes when somebody types on
}
