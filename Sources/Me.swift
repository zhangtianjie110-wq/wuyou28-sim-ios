import SwiftUI

/// 向日葵头像，和网页版同一张
struct Avatar: View {
    var size: CGFloat = 34
    var body: some View {
        Image("Avatar").resizable().scaledToFill()
            .frame(width: size, height: size)
            .clipShape(Circle())
            .overlay(Circle().strokeBorder(.white, lineWidth: size > 50 ? 3 : 2))
    }
}

/// 个人中心（网页版「我的」）：头像、昵称、账号、收藏数、注册天数、改昵称、改密码、退出登录
struct MeView: View {
    @Environment(Model.self) private var model
    @State private var leaving = false

    var body: some View {
        VStack(spacing: 0) {
            BackBar(title: "我的", back: { model.go(tab: .home) }) { EmptyView() }
            ScrollView {
                VStack(spacing: 16) {
                    HStack(spacing: 16) {
                        Avatar(size: 68)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(model.displayName).scaledFont(22, .heavy).lineLimit(1).minimumScaleFactor(0.7)
                            Text("账号 " + model.accountName).scaledFont(13).foregroundStyle(Theme.muted).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(20).card(30)
                    HStack(spacing: 12) {
                        Button {
                            model.condSearching = false
                            model.condFav = true
                            model.go(tab: .cond)
                        } label: { stat("\(model.starred.count)", "个", "收藏") }
                            .buttonStyle(PressStyle())
                        stat(model.registeredDays.map(String.init) ?? "…", "天", "已注册")
                    }
                    Text("账号安全").scaledFont(13, .bold).foregroundStyle(Theme.muted)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 14).padding(.bottom, -6)
                    VStack(spacing: 0) {
                        row("昵称", model.displayName) { model.open(.nickname) }
                        Theme.line.frame(height: 1).padding(.horizontal, 18)
                        row("登录密码", "修改") { model.open(.password) }
                    }
                    .card(26)
                    Button { leaving = true } label: {
                        Text("退出登录").scaledFont(16, .bold).foregroundStyle(Color(0xe5362c, 0xff7a72))
                            .frame(maxWidth: .infinity).frame(height: 54).card(27)
                    }
                    .buttonStyle(PressStyle()).padding(.top, 8)
                }
                .padding(16)
            }
            .scrollIndicators(.hidden)
        }
        .confirmationDialog("确定退出登录？", isPresented: $leaving, titleVisibility: .visible) {
            Button("退出", role: .destructive) { model.logout() }
        } message: { Text("收藏和筛选存在账号上，重新登录后都还在") }
        .task { await model.loadAccount() }
    }

    private func stat(_ value: String, _ unit: String, _ name: String) -> some View {
        VStack(spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value).scaledFont(26, .bold).monospacedDigit().foregroundStyle(Theme.blue)
                Text(unit).scaledFont(12).foregroundStyle(Theme.muted)
            }
            Text(name).scaledFont(12).foregroundStyle(Theme.muted)
        }
        .frame(maxWidth: .infinity).frame(height: 82).card(26)
        .accessibilityElement(children: .combine)
    }

    private func row(_ title: String, _ value: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(title).scaledFont(15, .semibold)
                Spacer()
                Text(value).scaledFont(14).foregroundStyle(Theme.muted).lineLimit(1)
                Image(systemName: "chevron.right").scaledFont(12, .semibold).foregroundStyle(Theme.muted)
            }
            .padding(.horizontal, 18).frame(height: 54).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

/// 改昵称
struct NicknamePanel: View {
    @Environment(Model.self) private var model
    @State var name: String
    @State private var error = ""
    @State private var busy = false
    @FocusState private var typing: Bool

    var body: some View {
        BottomPanel(title: "修改昵称") {
            InputRow(icon: "ic-user", placeholder: "最多 8 个字", text: $name, submit: .done)
                .focused($typing).onSubmit { save() }
            PanelError(text: error)
            BigButton(title: "确定", height: 50, busy: busy ? "保存中…" : nil) { save() }
        }
        .task { typing = true }
    }

    private func save() {
        let value = name.trimmingCharacters(in: .whitespaces)
        if value.isEmpty { error = "请输入昵称"; return }
        if value.count > 8 { error = "昵称最多 8 个字，现在是 \(value.count) 个"; return }
        guard !busy else { return }
        busy = true
        Task {
            error = await model.saveNickname(value) ?? ""
            busy = false
        }
    }
}

/// 改密码。改完所有设备上的登录都会失效，要用新密码重新登录
struct PasswordPanel: View {
    @Environment(Model.self) private var model
    @State private var current = ""
    @State private var fresh = ""
    @State private var again = ""
    @State private var error = ""
    @State private var busy = false
    @FocusState private var field: Int?

    var body: some View {
        BottomPanel(title: "修改密码") {
            InputRow(icon: "ic-lock", placeholder: "当前密码", text: $current, secret: true, content: .password, submit: .next)
                .focused($field, equals: 0).onSubmit { field = 1 }
            InputRow(icon: "ic-lock", placeholder: "新密码（10～64 个字符）", text: $fresh, secret: true, content: .newPassword, submit: .next)
                .focused($field, equals: 1).onSubmit { field = 2 }
            InputRow(icon: "ic-lock", placeholder: "再输一次新密码", text: $again, secret: true, content: .newPassword, submit: .done)
                .focused($field, equals: 2).onSubmit { save() }
            PanelError(text: error)
            BigButton(title: "确定", height: 50, busy: busy ? "保存中…" : nil) { save() }
        }
        .task { field = 0 }
    }

    private func save() {
        error = current.isEmpty ? "请输入当前密码"
            : !(10...64).contains(fresh.unicodeScalars.count) ? "新密码需要 10～64 个字符"
            : fresh != fresh.trimmingCharacters(in: .whitespaces) ? "密码不能以空格开头或结尾"
            : fresh != again ? "两次输入的新密码不一致" : ""
        guard error.isEmpty, !busy else { return }
        busy = true
        Task {
            error = await model.changePassword(current, fresh) ?? ""
            busy = false
        }
    }
}

private struct PanelError: View {
    let text: String
    var body: some View {
        if !text.isEmpty {
            Text(text).scaledFont(13, .semibold).foregroundStyle(Color(0xe5362c, 0xff7a72))
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 6)
        }
    }
}
