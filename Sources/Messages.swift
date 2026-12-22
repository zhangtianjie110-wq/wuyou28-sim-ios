import SwiftUI

struct MessagesView: View {
    @Environment(Model.self) private var model
    @State private var kind = 0
    @State private var opened: UUID?
    // 正在被手指拖着的那一条；手势结束或被滚动打断都会自动复位
    @GestureState(resetTransaction: Transaction(animation: .spring(duration: 0.3)))
    private var dragging: Drag?
    @State private var clearing = false
    private struct Drag { let id: UUID; let dx: CGFloat }

    var body: some View {
        let calendar = Calendar.current
        let groups = Dictionary(grouping: model.messages.lazy.filter {
            kind == 0 || (kind == 1) == ($0.code != nil)
        }) { message in
            if calendar.isDateInToday(message.date) { return 0 }
            return calendar.isDateInYesterday(message.date) ? 1 : 2
        }
        VStack(spacing: 0) {
            BackBar(title: "消息中心", back: { model.go(tab: .home) }) {
                Button {
                    opened = nil
                    if model.messages.contains(where: \.unread) {
                        var updated = model.messages
                        for index in updated.indices { updated[index].unread = false }
                        model.messages = updated
                    }
                    model.show("已全部标为已读")
                } label: {
                    Text("全部已读").font(.system(size: 13, weight: .bold)).foregroundStyle(groups.isEmpty ? Theme.muted : Theme.blue)
                }.buttonStyle(.plain)
            }
            SegmentBar(items: ["全部", "收藏开奖", "系统消息"], selected: kind) { opened = nil; kind = $0 }
                .padding(.horizontal, 16).padding(.top, 8)
            if groups.isEmpty {
                EmptyState(icon: "ic-bell", title: "暂时没有消息", sub: "开奖提醒和系统消息会显示在这里")
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        group("今天", groups[0] ?? [])
                        group("昨天", groups[1] ?? [])
                        group("更早", groups[2] ?? [])
                    }
                    .padding(16)
                }
                .scrollIndicators(.hidden)
            }
        }
        .confirmationDialog("清空全部消息？", isPresented: $clearing, titleVisibility: .visible) {
            Button("清空", role: .destructive) {
                opened = nil
                model.messages = []
                model.show("已清空")
            }
        } message: { Text("清空后不能恢复") }
    }

    @ViewBuilder private func group(_ title: String, _ items: [Message]) -> some View {
        if !items.isEmpty {
            Text(title).font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.muted).padding(.leading, 14)
            ForEach(items) { row($0) }
        }
    }

    /// 拖过头时像系统一样有阻尼
    private func rubber(_ x: CGFloat) -> CGFloat {
        if x > 0 { return x * 0.3 }
        if x < -88 { return -88 + (x + 88) * 0.3 }
        return x
    }

    private func row(_ m: Message) -> some View {
        let open = opened == m.id
        let base: CGFloat = open ? -88 : 0
        let live = dragging?.id == m.id ? rubber(base + (dragging?.dx ?? 0)) : base
        return ZStack(alignment: .trailing) {
            if open || live < 0 {
                Button {
                    opened = nil
                    model.messages.removeAll { $0.id == m.id }
                    model.show("已删除")
                } label: {
                    VStack(spacing: 4) { Icon("ic-trash-2", 20); Text("删除").font(.system(size: 13, weight: .semibold)) }
                        .foregroundStyle(.white).frame(width: 80, height: 78)
                        .background(Color(0xe5484d, 0xe5484d), in: RoundedRectangle(cornerRadius: 30, style: .continuous))
                }.buttonStyle(.plain).zIndex(1)
                .opacity(dragging?.id == m.id ? min(1, Double(-live / 88)) : 1)
            }
            HStack(spacing: 12) {
                if let code = m.code {
                    Ball(text: code, size: 44, hot: true, font: code.count > 4 ? 10 : 13)
                } else {
                    Icon("ic-bell", 20).frame(width: 44, height: 44).background(Theme.white, in: Circle())
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text(m.title).font(.system(size: 15, weight: .bold))
                    Text(m.detail).font(.system(size: 13)).foregroundStyle(Theme.muted).lineLimit(1)
                }
                Spacer(minLength: 6)
                VStack(alignment: .trailing, spacing: 10) {
                    Text(m.date, format: .dateTime.hour().minute()).font(.system(size: 11)).foregroundStyle(Theme.muted)
                    if m.unread { Circle().fill(Theme.blue).frame(width: 8, height: 8) }
                    else { Text("已查看").font(.system(size: 11)).foregroundStyle(Theme.muted) }
                }
            }
            .padding(.horizontal, 18).frame(height: 78).card(30)
            .contentShape(Rectangle())
            .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 30, style: .continuous))
            .contextMenu {
                if m.unread {
                    Button {
                        if let i = model.messages.firstIndex(where: { $0.id == m.id }) { model.messages[i].unread = false }
                    } label: { Label("标为已读", systemImage: "envelope.open") }
                }
                Button(role: .destructive) {
                    model.messages.removeAll { $0.id == m.id }
                    model.show("已删除")
                } label: { Label("删除", systemImage: "trash") }
                Button(role: .destructive) { clearing = true } label: { Label("清空全部消息", systemImage: "trash.slash") }
            }
            .onTapGesture {
                if opened != nil { withAnimation { opened = nil }; return }
                model.openMessage(m)
            }
            // 左滑删除：手指拖到哪，消息就跟到哪；松手按速度和位置决定弹开还是收回
            .simultaneousGesture(DragGesture(minimumDistance: 20, coordinateSpace: .global)
                .updating($dragging) { g, state, _ in
                    guard g.startLocation.x >= SwipeBack.edge else { return }
                    if state?.id != m.id {
                        guard abs(g.translation.width) > abs(g.translation.height) else { return }
                    }
                    state = Drag(id: m.id, dx: g.translation.width)
                }
                .onEnded { g in
                    guard g.startLocation.x >= SwipeBack.edge, abs(g.translation.width) > abs(g.translation.height) else { return }
                    let end = base + g.predictedEndTranslation.width
                    withAnimation(.spring(duration: 0.3)) { opened = end < -44 ? m.id : nil }
                })
            .offset(x: live)
        }
    }
}
