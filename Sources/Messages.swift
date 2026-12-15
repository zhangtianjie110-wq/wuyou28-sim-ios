import SwiftUI

struct MessagesView: View {
    @EnvironmentObject private var model: Model
    @State private var kind = 0
    @State private var opened: UUID?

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
    }

    @ViewBuilder private func group(_ title: String, _ items: [Message]) -> some View {
        if !items.isEmpty {
            Text(title).font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.muted).padding(.leading, 14)
            ForEach(items) { row($0) }
        }
    }

    private func row(_ m: Message) -> some View {
        let open = opened == m.id
        return ZStack(alignment: .trailing) {
            if open {
                Button {
                    opened = nil
                    model.messages.removeAll { $0.id == m.id }
                    model.show("已删除")
                } label: {
                    VStack(spacing: 4) { Icon("ic-trash-2", 20); Text("删除").font(.system(size: 13, weight: .semibold)) }
                        .foregroundStyle(.white).frame(width: 80, height: 78)
                        .background(Color(0xe5484d, 0xe5484d), in: RoundedRectangle(cornerRadius: 30, style: .continuous))
                }.buttonStyle(.plain).zIndex(1)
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
            .onTapGesture {
                if opened != nil { withAnimation { opened = nil }; return }
                if let i = model.messages.firstIndex(where: { $0.id == m.id }) { model.messages[i].unread = false }
            }
            .simultaneousGesture(DragGesture(minimumDistance: 20, coordinateSpace: .global).onEnded { g in
                guard g.startLocation.x >= SwipeBack.edge, abs(g.translation.width) > abs(g.translation.height) else { return }
                withAnimation(.easeOut(duration: 0.25)) { opened = g.translation.width < -30 ? m.id : nil }
            })
            .offset(x: open ? -88 : 0)
        }
    }
}
