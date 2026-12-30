import UIKit

/// All of Apple's emoji (emoji.txt), in Apple's groups, the last used ones first. Hold one for its skin tones.
final class Emojis: UIView, UICollectionViewDataSource, UICollectionViewDelegate {
    var type: (String) -> Void = { _ in }, delete: (_ word: Bool) -> Void = { _ in }, back: () -> Void = {}

    private static let groups: [(name: String, all: [Substring])] = {
        var out = [(name: String, all: [Substring])]()
        for l in (Bundle.main.url(forResource: "emoji", withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "").split(separator: "\n") {
            if l.hasPrefix("# ") { out.append((String(l.dropFirst(2)), [])) } else if !out.isEmpty { out[out.count - 1].all.append(l) }
        }
        return out
    }()
    /// Ready pictures (why: see emoji.swift). The file is not read into memory: iOS fetches the parts that are looked at.
    private static let pictures = Bundle.main.url(forResource: "emoji", withExtension: "bin").flatMap { try? Data(contentsOf: $0, options: .alwaysMapped) } ?? Data()
    private static let number: [Substring: Int] = Dictionary(groups.flatMap(\.all).enumerated().map { ($1.prefix { $0 != " " }, $0) }) { a, _ in a }
    static func picture(_ s: String) -> UIImage? {
        guard let i = number[Substring(s)], pictures.count > 4 * (i + 3) else { return nil }
        func at(_ n: Int) -> Int { pictures.withUnsafeBytes { Int(UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: 4 * (n + 1), as: UInt32.self))) } }
        let a = at(i), b = at(i + 1)
        return a < b && b <= pictures.count ? UIImage(data: pictures.subdata(in: a..<b), scale: 3) : nil
    }
    private static let icons = ["clock", "face.smiling", "pawprint", "fork.knife", "soccerball", "car", "lightbulb", "number", "flag"]
    private static var store: UserDefaults { .standard }

    private let recent = Emojis.store.stringArray(forKey: "recent") ?? [], layout = UICollectionViewFlowLayout(), bar = UIStackView()
    private lazy var grid = UICollectionView(frame: .zero, collectionViewLayout: layout)
    private var tones = Emojis.store.dictionary(forKey: "tones") as? [String: String] ?? [:], tabs = [UIButton](), again: Timer?, choice: UIView?

    override init(frame: CGRect) {
        super.init(frame: frame)
        layout.scrollDirection = .horizontal; layout.minimumInteritemSpacing = 0; layout.minimumLineSpacing = 0
        grid.backgroundColor = .clear; grid.showsHorizontalScrollIndicator = false; grid.dataSource = self; grid.delegate = self
        grid.register(Face.self, forCellWithReuseIdentifier: "face")
        grid.addGestureRecognizer(UILongPressGestureRecognizer(target: self, action: #selector(held)))
        addSubview(grid)
        func button(_ name: String, _ act: Selector, _ on: UIControl.Event = .touchDown) -> UIButton {
            let b = UIButton(type: .custom); b.accessibilityLabel = name; b.tintColor = .secondaryLabel; b.addTarget(self, action: act, for: on); bar.addArrangedSubview(b); return b
        }
        let abc = button("Letters", #selector(leave)); abc.setTitle("ABC", for: .normal); abc.setTitleColor(.label, for: .normal); abc.titleLabel?.font = .systemFont(ofSize: 16)
        abc.widthAnchor.constraint(equalToConstant: 50).isActive = true
        for (i, icon) in Self.icons.enumerated() {
            let b = button(i == 0 ? "Last used" : Self.groups.indices.contains(i - 1) ? Self.groups[i - 1].name : "", #selector(tab)); b.tag = i
            b.setImage(UIImage(systemName: icon, withConfiguration: UIImage.SymbolConfiguration(pointSize: 16)), for: .normal); tabs.append(b)
            if i > 0 { b.widthAnchor.constraint(equalTo: tabs[0].widthAnchor).isActive = true }
        }
        let x = button("Delete", #selector(deleteDown)); x.setImage(UIImage(systemName: "delete.left", withConfiguration: UIImage.SymbolConfiguration(pointSize: 18)), for: .normal); x.tintColor = .label
        x.addTarget(self, action: #selector(deleteUp), for: [.touchUpInside, .touchUpOutside, .touchCancel]); x.widthAnchor.constraint(equalToConstant: 50).isActive = true
        addSubview(bar)
        mark(recent.isEmpty ? 1 : 0)
    }
    required init?(coder _: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        let low = 42.0, g = CGRect(x: 0, y: 0, width: bounds.width, height: bounds.height - low)
        bar.frame = CGRect(x: 4, y: g.maxY, width: bounds.width - 8, height: low)
        guard grid.frame != g, g.height > 0 else { return }
        grid.frame = g
        layout.itemSize = CGSize(width: max(42, g.width / 9), height: g.height / max(1, (g.height / 40).rounded(.down)) - 0.01)
        layout.invalidateLayout()
    }
    override func removeFromSuperview() { again?.invalidate(); super.removeFromSuperview() }

    // MARK: the pictures

    private func line(_ p: IndexPath) -> Substring { p.section == 0 ? Substring(recent[p.item]) : Self.groups[p.section - 1].all[p.item] }
    private func face(_ p: IndexPath) -> String { let l = line(p), base = String(l.prefix { $0 != " " }); return p.section > 0 && l.count > base.count ? tones[base] ?? base : base }

    func numberOfSections(in _: UICollectionView) -> Int { Self.groups.count + 1 }
    func collectionView(_: UICollectionView, numberOfItemsInSection s: Int) -> Int { s == 0 ? recent.count : Self.groups[s - 1].all.count }
    func collectionView(_ c: UICollectionView, cellForItemAt p: IndexPath) -> UICollectionViewCell {
        let f = c.dequeueReusableCell(withReuseIdentifier: "face", for: p) as! Face
        f.show(face(p)); return f
    }
    func collectionView(_: UICollectionView, didSelectItemAt p: IndexPath) { if choice != nil { close() } else { put(face(p)) } }
    func scrollViewDidScroll(_: UIScrollView) {
        close()
        if let p = grid.indexPathForItem(at: CGPoint(x: grid.contentOffset.x + grid.bounds.width / 2, y: 10)) { mark(p.section) }
    }

    private func put(_ s: String) {
        type(s); UIDevice.current.playInputClick()
        let was = Self.store.stringArray(forKey: "recent") ?? []
        Self.store.set(Array(([s] + was.filter { $0 != s }).prefix(36)), forKey: "recent")
    }

    // MARK: the row below

    private func mark(_ s: Int) { for b in tabs { b.tintColor = b.tag == s ? Paint.crimson : .secondaryLabel; b.accessibilityTraits = b.tag == s ? [.button, .selected] : .button } }
    @objc private func tab(_ b: UIButton) {
        guard grid.numberOfSections > b.tag, grid.numberOfItems(inSection: b.tag) > 0 else { return }
        grid.scrollToItem(at: IndexPath(item: 0, section: b.tag), at: .left, animated: false); mark(b.tag)
    }
    @objc private func leave() { back() }
    @objc private func deleteDown() {
        UIDevice.current.playInputClick(); delete(false)
        var n = 0
        again?.invalidate()
        again = .scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { n += 1; if n > 4 { self?.delete(false) } } }
    }
    @objc private func deleteUp() { again?.invalidate() }

    // MARK: skin tones

    @objc private func held(_ g: UILongPressGestureRecognizer) {
        guard g.state == .began, let p = grid.indexPathForItem(at: g.location(in: grid)), p.section > 0, let cell = grid.cellForItem(at: p) else { return }
        let all = line(p).split(separator: " ").map(String.init)
        guard all.count > 1 else { return }
        close()
        let across = all.count > 6 ? 9 : all.count, w = min(44, (bounds.width - 16) / Double(across)), at = cell.convert(cell.bounds, to: self)
        let size = CGSize(width: w * Double(across), height: 44 * Double((all.count + across - 1) / across))
        let box = UIView(frame: CGRect(x: min(max(4, at.midX - size.width / 2), bounds.width - size.width - 4), y: at.minY > size.height ? at.minY - size.height : min(at.maxY, bounds.height - size.height), width: size.width, height: size.height))
        box.backgroundColor = Paint.raised; box.layer.cornerRadius = 11; box.layer.cornerCurve = .continuous
        box.layer.shadowOpacity = 0.25; box.layer.shadowRadius = 5; box.layer.shadowOffset = CGSize(width: 0, height: 2)
        for (i, s) in all.enumerated() {
            let b = UIButton(type: .custom, primaryAction: UIAction { [weak self] _ in
                guard let self else { return }
                self.tones[all[0]] = s; Self.store.set(self.tones, forKey: "tones")
                self.close(); self.grid.reloadItems(at: [p]); self.put(s)
            })
            b.setTitle(s, for: .normal); b.titleLabel?.font = .systemFont(ofSize: 30); b.accessibilityLabel = s
            b.frame = CGRect(x: Double(i % across) * w, y: Double(i / across) * 44, width: w, height: 44); box.addSubview(b)
        }
        addSubview(box); choice = box
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
    private func close() { choice?.removeFromSuperview(); choice = nil }
}

private final class Face: UICollectionViewCell {
    private let label = UILabel(), image = UIImageView()
    override init(frame: CGRect) {
        super.init(frame: frame)
        label.font = .systemFont(ofSize: 24); label.textAlignment = .center; label.adjustsFontSizeToFitWidth = true
        label.frame = contentView.bounds; label.autoresizingMask = [.flexibleWidth, .flexibleHeight]; contentView.addSubview(label)
        image.contentMode = .center; image.frame = contentView.bounds; image.autoresizingMask = label.autoresizingMask; contentView.addSubview(image)
        isAccessibilityElement = true; accessibilityTraits = .keyboardKey
    }
    required init?(coder _: NSCoder) { nil }
    override var isHighlighted: Bool { didSet { contentView.alpha = isHighlighted ? 0.4 : 1 } }
    func show(_ s: String) { image.image = Emojis.picture(s); label.text = image.image == nil ? s : nil; accessibilityLabel = s }
}
