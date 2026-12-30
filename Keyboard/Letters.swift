import UIKit

extension UIInputView: @retroactive UIInputViewAudioFeedback { public var enableInputClicksWhenVisible: Bool { true } }  // iOS plays key clicks only when asked this way

/// The letters. One view takes all the touches, so two thumbs can overlap: a new touch types the key that is still held.
/// Words are offered above the keys (Suggest) but never changed by themselves.
final class Letters: UIView {
    enum Key: Equatable { case text(String), shift, delete, letters, numbers, symbols, emoji, globe, space, enter }
    enum Shift { case off, on, locked }

    var type: (String) -> Void = { _ in }, delete: (_ word: Bool) -> Void = { _ in }, move: (Int) -> Void = { _ in }
    var globe: (() -> Void)? { didSet { if (globe == nil) != (oldValue == nil) { built = .zero; setNeedsLayout() } } }
    var swipe: (_ path: [SIMD2<Double>], _ keys: [Character: SIMD2<Double>]) -> Void = { _, _ in }
    var enter: (icon: String, name: String, strong: Bool) = ("return", "Return", false) { didSet { if enter != oldValue { made.values.joined().filter { $0.key == .enter }.forEach(dress) } } }
    private(set) var shift = Shift.off { didSet { if shift != oldValue { dressLetters() } } }
    var page = Key.letters { didSet { if page != oldValue { turn() } } }

    private var made = [Int: [Cap]](), caps = [Cap](), built = CGSize.zero, held = [(touch: UITouch, cap: Cap, from: CGPoint)](), shiftAt = Date.distantPast, byHand = false
    private var again: Timer?, moving: (touch: UITouch, x: Double)?, bubble = Bubble(), emojis: Emojis?
    private var trail: (touch: UITouch, path: [CGPoint])?, ink = CAShapeLayer()

    private static let pages: [(Key, [String])] = [(.letters, ["qwertyuiop", "asdfghjkl", "zxcvbnm"]), (.numbers, ["1234567890", "-/:;()₹&@\"", ".,?!'"]), (.symbols, ["[]{}#%^*+=", "_\\|~<>$€£•", ".,?!'"])]

    override init(frame: CGRect) { super.init(frame: frame); isMultipleTouchEnabled = true; addSubview(bubble)
        backgroundColor = Paint.touchable
        ink.fillColor = nil; ink.strokeColor = Paint.crimson.withAlphaComponent(0.6).cgColor; ink.lineWidth = 6; ink.lineCap = .round; ink.lineJoin = .round; ink.zPosition = 1
        layer.addSublayer(ink)
    }
    required init?(coder _: NSCoder) { nil }

    override var editingInteractionConfiguration: UIEditingInteractionConfiguration { .none }  // or iOS takes fast fingers for its undo gesture and swallows the letters
    override func point(inside p: CGPoint, with _: UIEvent?) -> Bool { bounds.insetBy(dx: 0, dy: -4).contains(p) }

    override func layoutSubviews() { super.layoutSubviews(); if built != bounds.size { build() } }

    /// The three pages are made once and then only shown or hidden: turning one must not cost a frame.
    private func build() {
        guard bounds.width > 0, bounds.height > 0 else { return }
        release()
        made.values.joined().forEach { $0.removeFromSuperview() }
        built = bounds.size; made = [:]
        for (i, p) in Self.pages.enumerated() { made[i] = keys(p.0, p.1); made[i]?.forEach { $0.isHidden = true } }
        caps = []
        turn()
    }

    private func turn() {
        caps.forEach { $0.isHidden = true }
        caps = Self.pages.firstIndex { $0.0 == page }.flatMap { made[$0] } ?? []
        caps.forEach { $0.isHidden = false }
        emojis?.removeFromSuperview(); emojis = nil  // made anew each time: its pictures are too much memory to keep
        guard page == .emoji else { return }
        let e = Emojis(frame: bounds)
        e.type = { [weak self] in self?.type($0) }; e.delete = { [weak self] in self?.delete($0) }; e.back = { [weak self] in self?.page = .letters }
        e.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(e); emojis = e
    }

    private func dressLetters() { made[0]?.forEach { if case .text = $0.key { dress($0) } else if $0.key == .shift { dress($0) } } }

    private func keys(_ page: Key, _ rows: [String]) -> [Cap] {
        var caps = [Cap]()
        let side = 4.5, unit = (bounds.width - 2 * side) / 10, tall = bounds.height / 4
        func row(_ n: Int, _ x: Double, _ keys: [(Key, Double)]) {
            var x = x
            for (k, w) in keys { let c = Cap(k, CGRect(x: x, y: Double(n) * tall, width: w * unit, height: tall), apart: w == 1.5); caps.append(c); insertSubview(c, belowSubview: bubble); x += w * unit }
        }
        func text(_ s: String, _ w: Double = 1) -> [(Key, Double)] { s.map { (.text(String($0)), w) } }
        row(0, side, text(rows[0]))
        row(1, side + (10 - Double(rows[1].count)) / 2 * unit, text(rows[1]))
        row(2, side, [(page == .letters ? .shift : page == .numbers ? .symbols : .numbers, 1.5)] + text(rows[2], 7 / Double(rows[2].count)) + [(.delete, 1.5)])
        row(3, side, [(page == .letters ? .numbers : .letters, 1.25), (.emoji, 1.25)] + (globe == nil ? [] : [(.globe, 1.25)]) + [(.space, globe == nil ? 5 : 4), (.enter, globe == nil ? 2.5 : 2.25)])
        caps.forEach(dress)
        return caps
    }

    private func dress(_ c: Cap) {
        switch c.key {
        case .text(let s): c.show(shift == .off ? s : s.uppercased())
        case .shift: c.show(icon: shift == .locked ? "capslock.fill" : shift == .on ? "shift.fill" : "shift", name: "Shift")
        case .delete: c.show(icon: "delete.left", name: "Delete")
        case .letters: c.show("ABC", small: true, name: "Letters")
        case .numbers: c.show("123", small: true, name: "Numbers")
        case .symbols: c.show("#+=", small: true, name: "Symbols")
        case .emoji: c.show(icon: "face.smiling", name: "Emoji")
        case .globe: c.show(icon: "globe", name: "Next keyboard")
        case .space: c.show("space", small: true, name: "Space")
        case .enter: c.show(icon: enter.icon, name: enter.name, strong: enter.strong)
        }
        c.pressed = { [weak self, weak c] in guard let self, let c else { return }; self.down(c.key); self.up(c.key) }
    }

    /// After every change of the text. A locked shift stays, and so does one that was just tapped.
    func capital(_ yes: Bool) { if shift != .locked, !byHand { shift = yes ? .on : .off } }

    // MARK: what a key does: some when it goes down, the others when it is let go

    private func down(_ k: Key) {
        switch k {
        case .shift:
            let twice = Date().timeIntervalSince(shiftAt) < 0.35
            shiftAt = twice ? .distantPast : Date(); byHand = true
            shift = twice ? .locked : shift == .off ? .on : .off
        case .delete: delete(false)
        case .letters, .numbers, .symbols, .emoji: page = k
        default: break
        }
    }

    private func up(_ k: Key) {
        if k != .shift { byHand = false }
        switch k {
        case .text(let s): type(shift == .off ? s : s.uppercased()); if s == "'" { page = .letters }
        case .space: type(" "); page = .letters
        case .enter: type("\n"); page = .letters
        case .globe: globe?()
        default: break
        }
    }

    private func hold(_ c: Cap, _ t: UITouch) {
        again?.invalidate()
        if c.key == .delete {
            var n = 0
            again = .scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { n += 1; if n > 24 { if n % 3 == 0 { self?.delete(true) } } else if n > 4 { self?.delete(false) } } }  // waits, then letters, then whole words
        } else if c.key == .space {
            again = .scheduledTimer(withTimeInterval: 0.4, repeats: false) { [weak self] _ in MainActor.assumeIsolated {  // the space bar held: it moves the cursor
                guard let self else { return }
                self.moving = (t, t.location(in: self).x); UIImpactFeedbackGenerator(style: .light).impactOccurred()
                self.caps.forEach { $0.ghost = true }
            } }
        }
    }

    // MARK: touches

    private func cap(_ p: CGPoint) -> Cap? { caps.min { Self.far(p, $0.cell) < Self.far(p, $1.cell) } }  // the nearest key: there are no gaps to miss
    private static func far(_ p: CGPoint, _ r: CGRect) -> Double { hypot(max(r.minX - p.x, 0, p.x - r.maxX), max(r.minY - p.y, 0, p.y - r.maxY)) }

    override func touchesBegan(_ touches: Set<UITouch>, with _: UIEvent?) {
        for t in touches.sorted(by: { $0.timestamp < $1.timestamp }) {
            for h in held where moving == nil { end(h.touch) }
            guard moving == nil, let c = cap(t.location(in: self)) else { continue }
            let k = c.key
            down(k)
            if !c.isHidden { held.append((t, c, t.location(in: self))); light(c, true); hold(c, t) }  // hidden: it turned the page
            DispatchQueue.main.async { UIDevice.current.playInputClick() }  // the picture first, the sound may take its time
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with _: UIEvent?) {
        for t in touches {
            if trail?.touch === t { trail?.path.append(t.location(in: self)); draw(); continue }
            if trail == nil, page == .letters, held.count == 1, held[0].touch === t, case .text = held[0].cap.key, hypot(t.location(in: self).x - held[0].from.x, t.location(in: self).y - held[0].from.y) > 0.8 * held[0].cap.cell.width {
                trail = (t, [held[0].from, t.location(in: self)]); light(held[0].cap, false); draw(); continue  // too far for a tap: a swipe through the letters
            }
            if let m = moving, m.touch === t {
                let n = Int((t.location(in: self).x - m.x) / 9)
                if n != 0 { move(n); moving?.x += Double(n) * 9 }
            } else if let i = held.firstIndex(where: { $0.touch === t }), case .text = held[i].cap.key, Self.far(t.location(in: self), held[i].cap.cell) > 10, let c = cap(t.location(in: self)), c !== held[i].cap, case .text = c.key {
                light(held[i].cap, false); held[i].cap = c; light(c, true)
            }
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with _: UIEvent?) { touches.forEach(end) }
    /// iOS takes a touch away now and then in fast typing. The key was pressed, so it counts, unless the finger was swiping.
    override func touchesCancelled(_ touches: Set<UITouch>, with _: UIEvent?) {
        for t in touches {
            guard moving == nil, let h = held.first(where: { $0.touch === t }) else { if moving?.touch === t { release() }; continue }
            let p = t.location(in: self)
            if trail?.touch === t { trail = nil; draw(); held.removeAll { $0.touch === t } } else if hypot(p.x - h.from.x, p.y - h.from.y) < 25 { end(t) } else { held.removeAll { $0.touch === t }; light(h.cap, false); again?.invalidate() }
        }
    }
    /// Something else was tapped: the letter still under a finger comes first.
    func finish() { byHand = false; if moving == nil { held.map(\.touch).forEach(end) } }

    private func end(_ t: UITouch) {
        guard let i = held.firstIndex(where: { $0.touch === t }) else { return }
        let c = held.remove(at: i).cap
        if let w = trail, w.touch === t {
            trail = nil; again?.invalidate(); draw()
            let unit = c.cell.width
            var keys = [Character: SIMD2<Double>]()
            for k in caps { if case .text(let s) = k.key, let l = s.first { keys[l] = [k.cell.midX / unit, k.cell.midY / unit] } }
            byHand = false
            swipe(w.path.map { [$0.x / unit, $0.y / unit] }, keys); return
        }
        light(c, false); again?.invalidate()
        if moving != nil { moving = nil; caps.forEach { $0.ghost = false } } else { up(c.key) }
    }

    private func draw() {
        guard let p = trail?.path.suffix(40), let a = p.first else { ink.path = nil; return }
        let b = UIBezierPath(); b.move(to: a); p.dropFirst().forEach(b.addLine)
        CATransaction.begin(); CATransaction.setDisableActions(true); ink.path = b.cgPath; CATransaction.commit()
    }

    func release() {
        again?.invalidate(); moving = nil; trail = nil; byHand = false; draw()
        held.forEach { light($0.cap, false) }; held = []
        caps.forEach { $0.ghost = false }
    }

    private func light(_ c: Cap, _ on: Bool) {
        if case .text(let s) = c.key { on ? bubble.show(shift == .off ? s : s.uppercased(), over: c.frame, in: bounds.width) : bubble.leave() } else { c.lit = on }
    }
}

enum Paint {
    /// Nobody sees it, but without it iOS lets every tap between two keys fall through the keyboard: a see-through place gets no touches.
    static let touchable = UIColor(white: 0.5, alpha: 0.01)
    static let key = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 0.30) : .white }
    static let quiet = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 0.13) : UIColor(red: 0.67, green: 0.69, blue: 0.74, alpha: 0.55) }
    static let raised = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.42, alpha: 1) : .white }
    static let crimson = UIColor(red: 0.84, green: 0.10, blue: 0.22, alpha: 1), cheek = UIColor(red: 1, green: 0.96, blue: 0.92, alpha: 1)
}

final class Cap: UIView {
    let key: Letters.Key, cell: CGRect
    var pressed: () -> Void = {}
    private let label = UILabel(), icon = UIImageView()
    private var paint = Paint.key { didSet { backgroundColor = paint } }
    var lit = false { didSet { backgroundColor = lit ? Paint.quiet : paint } }
    var ghost = false { didSet { label.alpha = ghost ? 0 : 1; icon.alpha = ghost ? 0 : 1 } }

    init(_ k: Letters.Key, _ c: CGRect, apart: Bool) {
        key = k; cell = c
        var f = c.insetBy(dx: 3.1, dy: 5.5)
        if apart { f.size.width -= 7.5; if k == .delete { f.origin.x += 7.5 } }  // a gap between the letters and the keys beside them, as on Apple's
        super.init(frame: f)
        isUserInteractionEnabled = false
        layer.cornerRadius = 8.5; layer.cornerCurve = .continuous
        label.textAlignment = .center; label.frame = bounds; icon.frame = bounds; icon.contentMode = .center; icon.tintColor = .label
        icon.preferredSymbolConfiguration = .init(pointSize: 18, weight: .regular)
        addSubview(label); addSubview(icon)
        isAccessibilityElement = true; accessibilityTraits = .keyboardKey
    }
    required init?(coder _: NSCoder) { nil }

    func show(_ s: String, small: Bool = false, name: String? = nil) {
        if label.text == nil { label.font = .systemFont(ofSize: small ? 16 : 23); backgroundColor = paint }
        if label.text != s { label.text = s; accessibilityLabel = name ?? s }
    }
    func show(icon i: String, name: String, strong: Bool = false) {
        icon.image = UIImage(systemName: i); accessibilityLabel = name
        paint = strong ? Paint.crimson : Paint.key
        icon.tintColor = strong ? Paint.cheek : .label
    }
    override func accessibilityActivate() -> Bool { pressed(); return true }
}

/// The letter above the finger.
final class Bubble: UIView {
    private let label = UILabel()
    private var shown = 0
    init() {
        super.init(frame: .zero)
        isHidden = true; isUserInteractionEnabled = false; backgroundColor = Paint.raised
        layer.cornerRadius = 11; layer.cornerCurve = .continuous
        layer.shadowColor = UIColor.black.cgColor; layer.shadowOpacity = 0.25; layer.shadowRadius = 5; layer.shadowOffset = CGSize(width: 0, height: 2)
        label.textAlignment = .center; label.font = .systemFont(ofSize: 34); addSubview(label)
    }
    required init?(coder _: NSCoder) { nil }
    func show(_ s: String, over k: CGRect, in width: Double) {
        let w = max(52, k.width + 18)
        frame = CGRect(x: min(max(2, k.midX - w / 2), width - w - 2), y: k.minY - 56, width: w, height: 54)
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: 11).cgPath
        label.frame = bounds; label.text = s; isHidden = false; shown += 1
    }
    /// It stays a moment, or a quick tap would only flicker.
    func leave() {
        let n = shown
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { if self.shown == n { self.isHidden = true } }
    }
}
