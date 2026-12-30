import SwiftUI

/// Behind the three lines: the way Bulbul writes and what was dictated so far. The cross (KeyboardController) closes it.
struct Desk: View {
    let tally: Tally
    @State var style: Style
    let pick: (Style) -> Void
    @State private var choosing = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button { withAnimation(.snappy) { choosing.toggle() } } label: {
                    HStack(spacing: 5) { Text(style.rawValue); Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold)).rotationEffect(.degrees(choosing ? 180 : 0)) }
                        .font(.system(size: 16, weight: .medium)).padding(.horizontal, 14).frame(height: 36).background(Color(Paint.key), in: Capsule())
                }.accessibilityLabel("Style: " + style.rawValue)
                Spacer(minLength: 0)
            }
            .padding(.leading, 48).padding(.trailing, 72).frame(height: 50)
            if choosing { styles } else { cards }
        }
        .buttonStyle(.plain).foregroundStyle(.primary)
    }

    private var styles: some View {
        LazyVGrid(columns: [GridItem(spacing: 8), GridItem()], spacing: 8) {
            ForEach(Style.allCases, id: \.self) { s in
                Button { style = s; pick(s); withAnimation(.snappy) { choosing = false } } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(s.rawValue).font(.system(size: 16, weight: .semibold))
                        Text(s.example).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(3).minimumScaleFactor(0.8)
                    }
                    .padding(10).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .background(Color(Paint.key), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .overlay { if s == style { RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Color(Paint.crimson), lineWidth: 2) } }
                }.frame(maxHeight: 100).accessibilityLabel(s.rawValue).accessibilityAddTraits(s == style ? .isSelected : [])
            }
        }
        .padding(.horizontal, 8).frame(maxHeight: .infinity)
    }

    private var cards: some View {
        TabView {
            ForEach(Array(tally.cards(Tally.day()).enumerated()), id: \.offset) { _, c in
                VStack(spacing: 6) {
                    Text(c.big).font(.system(size: 34, weight: .bold, design: .rounded)).minimumScaleFactor(0.6).lineLimit(1)
                    Text(c.small).font(.system(size: 16)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                .padding(.horizontal, 28).padding(.bottom, 24).frame(maxWidth: .infinity, maxHeight: .infinity).background(Color(Paint.touchable)).contentShape(Rectangle()).accessibilityElement(children: .combine)
            }
        }
        .tabViewStyle(.page).indexViewStyle(.page(backgroundDisplayMode: .always))
    }
}
