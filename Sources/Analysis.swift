import SwiftUI

struct AnalysisView: View {
    @Environment(Model.self) private var model
    let bottomSpace: CGFloat
    var body: some View {
        let s = model.analysisStats()
        ScrollView {
            VStack(spacing: 10) {
                PageTitle(title: "分析", icon: "ic-star", label: model.starred.contains(model.key) ? "取消收藏" : "收藏", action: { model.toggleStar() })
                    .overlay(alignment: .trailing) {
                        if model.starred.contains(model.key) {
                            Image(systemName: "star.fill").font(.system(size: 19)).foregroundStyle(Theme.blue)
                                .frame(width: 42, height: 42).padding(.trailing, 4)
                                .background(Circle().fill(Theme.white).padding(.trailing, 4))
                                .allowsHitTesting(false)
                        }
                    }
                segments
                picker
                chartCard(s)
                tiles(s)
                records(s)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, bottomSpace + 16)
        }
        .scrollIndicators(.hidden)
        // 和原型一样：往上滚时内容停在状态栏下面，不钻到时间和电量后面
        .clipShape(TopEdgeClip(overflow: 10))
        #if DEBUG
        .defaultScrollAnchor(Model.shotScene == "anarecs" ? .bottom : .top)
        #endif
    }

    /// 看尾数条件时多一个「尾数」；点一串/二串/三串回到号码
    private var segments: some View {
        let items = model.tail == nil ? ["一串", "二串", "三串"] : ["一串", "二串", "三串", "尾数"]
        return SegmentBar(items: items, selected: model.tail == nil ? model.segment - 1 : 3) { i in
            guard i < 3 else { return }
            model.tail = nil
            model.segment = i + 1
            model.slot = i
        }
    }

    private var picker: some View {
        HStack(spacing: 20) {
            if let tail = model.tail {
                // 尾数条件的号码在条件页「尾数」里换
                ForEach(Array([tail / 10, tail % 10].enumerated()), id: \.offset) { _, d in
                    Button {
                        model.condTail = true; model.condFav = false
                        model.condSearching = false
                        model.go(tab: .cond)
                    } label: {
                        Ball(text: "尾\(d)", hot: true, font: 22)
                    }.buttonStyle(PressStyle())
                }
            } else {
                ForEach(0..<model.segment, id: \.self) { i in
                    Button {
                        model.slot = i
                        model.open(.keypad)
                    } label: {
                        Ball(text: String(format: "%02d", model.numbers[i]), hot: true, font: 22)
                    }.buttonStyle(PressStyle())
                }
            }
        }
        .frame(maxWidth: .infinity).padding(.vertical, 18).card(30)
    }

    private func chartCard(_ s: Stats) -> some View {
        VStack(spacing: 8) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("当前遗漏").font(.system(size: 11.5)).foregroundStyle(Theme.muted)
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(String(s.current)).font(.system(size: 32, weight: .bold)).monospacedDigit()
                        Text("期").font(.system(size: 14, weight: .bold))
                    }.foregroundStyle(Theme.blue)
                }
                Spacer()
                Button { model.open(.count) } label: {
                    PillLabel(text: model.count == 0 ? "全部" : "最近 \(model.count) 次")
                }.buttonStyle(PressStyle())
            }
            GapChart(stats: s, shown: model.count == 0 ? s.gaps.count : model.count, odds: model.analysisOdds,
                     latest: model.latestIssue, timesLoaded: model.timesLoaded, time: model.drawTime,
                     needTime: { await model.waitForTime($0, near: $1) })
                .id("\(model.key)-\(model.count)")
                .frame(height: 200)
        }
        .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 10)
        .card(30)
    }

    private func tiles(_ s: Stats) -> some View {
        let items = [("出现次数", String(s.count)), ("赔率", model.tail == nil ? s.odds : "100"), ("最大间隔", String(s.maximum))]
        return HStack(spacing: 8) {
            ForEach(items.indices, id: \.self) { i in
                VStack(spacing: 2) {
                    Text(items[i].0).font(.system(size: 11)).foregroundStyle(Theme.muted)
                    Text(items[i].1).font(.system(size: 18, weight: .bold)).monospacedDigit()
                        .foregroundStyle(Theme.blue).lineLimit(1).minimumScaleFactor(0.5)
                }
                .padding(.horizontal, 4)
                .frame(maxWidth: .infinity).frame(height: 64)
                .card(22)
            }
        }
    }

    /// 出现记录：七列号码球，球里是百分比（间隔 ÷ 赔率），当前那颗右上角有标记；第几次点开详情看
    private func records(_ s: Stats) -> some View {
        let list = model.occurrences(s, limit: model.records)
        let issues = list.filter { $0.seq != nil }.map(\.issue)
        return VStack(spacing: 6) {
            HStack {
                Text("出现记录").font(.system(size: 16, weight: .bold))
                Spacer()
                Button { model.open(.records) } label: { PillLabel(text: "最近 \(model.records) 次") }
                    .buttonStyle(PressStyle())
            }
            .frame(height: 46)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 8) {
                ForEach(list) { o in
                    Button {
                        model.record = o
                        model.open(.record)
                    } label: {
                        RecordBall(occurrence: o).contentShape(Rectangle())
                    }
                        .buttonStyle(PressStyle())
                        .accessibilityIdentifier(o.seq.map { "record-\($0)" } ?? "record-current")
                }
            }
        }
        .padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 16)
        .card(30)
        // 先把这些期的开奖时间取好，点开就能看到
        .task(id: issues) { await model.loadTimes(issues) }
    }
}

/// 出现记录里的一颗球
struct RecordBall: View {
    let occurrence: Occurrence
    var body: some View {
        let current = occurrence.seq == nil
        TierBall(text: "\(occurrence.percent)%", size: 36, tier: Tier.of(occurrence.percent), font: 10.5)
            .padding(.top, 6)
            .frame(maxWidth: .infinity)
            .overlay(alignment: .topTrailing) {
                // 序号不在球上显示，点开弹窗里有；只给「当前」那颗加标记
                if current {
                    Text("当前")
                        .font(.system(size: 8, weight: .heavy))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 4).frame(minWidth: 20).frame(height: 13)
                        .background(Theme.blue, in: Capsule())
                        .shadow(color: .black.opacity(0.15), radius: 2, y: 1.5)
                        .offset(x: 2, y: 1)
                }
            }
            .accessibilityLabel(current ? "当前 \(occurrence.percent)%" : "第 \(occurrence.seq ?? 0) 次 \(occurrence.percent)%")
    }
}

/// 点开一条出现记录：序号、出现时间、内容、间隔、间隔 ÷ 赔率和下一期和值
struct RecordPanel: View {
    @Environment(Model.self) private var model
    let occurrence: Occurrence
    var body: some View {
        let o = occurrence
        BottomPanel(title: o.seq.map { "第 \($0) 次" } ?? "当前") {
            TierBall(text: "\(o.percent)%", size: 68, tier: Tier.of(o.percent), font: 17)
                .task(id: o.issue) { if o.seq != nil { await model.waitForTime(o.issue) } }
            VStack(spacing: 0) {
                row("序号", Text(o.seq.map(String.init) ?? "当前"))
                row("出现时间", Text(o.seq == nil ? "还没开出" : model.drawTime(o.issue) ?? "…"))
                row("内容", Text(content))
                row("间隔", Text("\(o.gap) 期"))
                row("间隔 ÷ 赔率", Text("\(o.percent)%").foregroundStyle(Tier.color(o.percent)))
                // 下一期只看和值，放在列表最后一行
                HStack {
                    Text("下一期和值").font(.system(size: 13.5)).foregroundStyle(Theme.muted)
                    Spacer()
                    next
                }
                .padding(.horizontal, 14).frame(height: 58)
            }
            .padding(.horizontal, 4).card(22)
        }
    }

    private var content: String {
        if let tail = model.tail { return "尾\(tail / 10) 尾\(tail % 10)" }
        return model.picked.map { String(format: "%02d", $0) }.joined(separator: " ")
    }

    @ViewBuilder private var next: some View {
        let issue = occurrence.issue + 1
        if occurrence.seq == nil || issue > model.latestIssue {
            Text("还没开奖").font(.system(size: 14, weight: .bold)).foregroundStyle(Theme.blue)
        } else if let sum = model.sum(at: issue) {
            Ball(text: String(format: "%02d", sum), size: 36, hot: true, font: 15)
        }
    }

    private func row(_ title: String, _ value: Text, last: Bool = false) -> some View {
        HStack {
            Text(title).font(.system(size: 13.5)).foregroundStyle(Theme.muted)
            Spacer()
            value.font(.system(size: 14, weight: .bold)).monospacedDigit()
        }
        .padding(.horizontal, 14).frame(height: 48)
        .overlay(alignment: .bottom) { if !last { Theme.line.frame(height: 1) } }
    }
}
