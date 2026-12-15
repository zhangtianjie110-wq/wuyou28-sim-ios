import SwiftUI

/// 左右滑动的大卡片
struct Carousel<Card: View>: View {
    let count: Int
    @Binding var index: Int
    var inset: CGFloat = 46             // 卡片两边留多少
    @ViewBuilder var card: (Int) -> Card
    var tapCentered: ((Int) -> Void)?
    @State private var position: Int?
    @State private var flight: Task<Void, Never>?
    @State private var flying: Int?         // 正在跳往的那一张

    var body: some View {
        VStack(spacing: 8) {
            GeometryReader { geo in
                ScrollView(.horizontal) {
                    LazyHStack(spacing: inset * 2) {
                        ForEach(0..<count, id: \.self) { i in
                            card(i)
                                .frame(width: max(0, geo.size.width - inset * 2), height: max(0, geo.size.height - 12))
                                .card(40)
                                .onTapGesture { tapCentered?(i) }
                                .id(i)
                        }
                    }
                    .scrollTargetLayout()
                    .frame(height: geo.size.height)
                }
                .contentMargins(.horizontal, inset, for: .scrollContent)
                .scrollTargetBehavior(.viewAligned)
                .scrollPosition(id: $position, anchor: .center)
                .scrollIndicators(.hidden)
                .scrollClipDisabled()
                .onAppear { position = index }
                .onDisappear { cancelFlight() }
                .onScrollPhaseChange { _, phase in
                    if phase == .tracking || phase == .interacting { cancelFlight() }
                }
                .onChange(of: position) { _, value in
                    guard flying == nil, let value, value != index else { return }
                    index = value
                    UISelectionFeedbackGenerator().selectionChanged()
                }
                .onChange(of: index) { _, value in go(to: value) }
            }
            dots
        }
    }

    private func cancelFlight() {
        flight?.cancel()
        flight = nil
        flying = nil
    }

    private func go(to value: Int) {
        cancelFlight()
        guard position != value else { return }
        let from = position ?? 0
        if abs(from - value) <= 1 { withAnimation { position = value }; return }
        flying = value
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) { position = value > from ? value - 1 : value + 1 }
        flight = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(30))
            guard !Task.isCancelled, flying == value else { return }
            withAnimation(.easeOut(duration: 0.3)) { position = value }
            try? await Task.sleep(for: .milliseconds(400))
            if !Task.isCancelled, flying == value { flying = nil }
        }
    }

    private var dots: some View {
        let shown = min(count, 9)
        let first = max(0, min(index - 4, count - shown))
        return HStack(spacing: 6) {
            ForEach(first..<(first + shown), id: \.self) { i in
                Capsule().fill(i == index ? Theme.blue : Theme.muted.opacity(0.35))
                    .frame(width: i == index ? 18 : 6, height: 6)
                    .scaleEffect(max(0.4, 1 - Double(max(0, abs(i - index) - 1)) * 0.25))
            }
        }
        .frame(height: 8)
        .animation(.spring(duration: 0.3), value: index)
    }
}

struct HeroStyle {
    let ball: CGFloat, number: CGFloat, top: CGFloat, bottom: CGFloat, pill: CGFloat
}

struct HeroNumber: View {
    let title: String
    let label: String
    let value: Int
    let pills: [(String, String)]
    let style: HeroStyle
    var body: some View {
        VStack(spacing: 0) {
            Text(title).font(.system(size: 13)).foregroundStyle(Theme.muted)
            Ball(text: label, size: style.ball, hot: true, font: (style.ball * 0.42).rounded())
                .padding(.top, style.top).padding(.bottom, 4)
            Text("\(value)").font(.system(size: style.number, weight: .bold)).monospacedDigit()
                .foregroundStyle(Theme.blue).lineLimit(1).minimumScaleFactor(0.4)
            Text("期未出").font(.system(size: 13)).foregroundStyle(Theme.muted)
            HStack(spacing: 8) {
                ForEach(pills.indices, id: \.self) { i in
                    HStack(spacing: 4) {
                        Text(pills[i].0).font(.system(size: 13)).foregroundStyle(Theme.muted)
                        Text(pills[i].1).font(.system(size: 13, weight: .bold)).monospacedDigit()
                    }
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity).padding(.vertical, style.pill)
                    .background(Theme.white, in: Capsule())
                    .shadow(color: .black.opacity(0.07), radius: 5, y: 4)
                }
            }
            .padding(.top, style.bottom)
        }
        .padding(.horizontal, 22)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// 号码球加下面的遗漏数
struct NumberCell: View {
    let label: String
    let value: Int
    let hot: Bool
    let selected: Bool
    let size: CGFloat
    let ballFont: CGFloat
    let countFont: CGFloat
    var body: some View {
        VStack(spacing: 5) {
            Ball(text: label, size: size, hot: hot, font: ballFont)
            Text("\(value)").font(.system(size: countFont, weight: .bold)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.6)
                .foregroundStyle(selected ? Color.white : hot ? Theme.blue : Theme.ink)
                .padding(.horizontal, selected ? 8 : 0).padding(.vertical, selected ? 1 : 0)
                .background { if selected { Capsule().fill(Theme.blue).shadow(color: Theme.blue.opacity(0.3), radius: 5, y: 4) } }
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
    }
}
