import SwiftUI

struct InputRow: View {
    let icon: String
    let placeholder: String
    @Binding var text: String
    var secret = false
    var content: UITextContentType?      // 让系统从钥匙串里自动填账号密码
    var submit: SubmitLabel = .done
    @State private var reveal = false
    var body: some View {
        HStack(spacing: 12) {
            Icon(icon, 19).foregroundStyle(Theme.muted)
            Group {
                if secret && !reveal { SecureField(placeholder, text: $text) } else { TextField(placeholder, text: $text) }
            }
            .font(.system(size: 15)).textInputAutocapitalization(.never).autocorrectionDisabled()
            .textContentType(content).submitLabel(submit)
            if secret {
                Button { reveal.toggle() } label: { Icon(reveal ? "ic-eye-off" : "ic-eye", 19).foregroundStyle(Theme.muted).contentShape(Rectangle().inset(by: -12)) }
                    .buttonStyle(.plain).accessibilityLabel(reveal ? "隐藏密码" : "显示密码")
            }
        }
        .padding(.horizontal, 20).frame(height: 54)
        .background(Theme.white.opacity(0.85), in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.line, lineWidth: 1))
    }
}

/// 用网页版（wuyoujnd28.com）的账号密码登录，收藏两边同步
struct LoginView: View {
    @Environment(Model.self) private var model
    @State private var name = ""
    @State private var password = ""
    @State private var remember = true
    @FocusState private var field: Field?
    private enum Field { case name, password }

    var body: some View {
        VStack {
            Spacer()
            VStack(spacing: 16) {
                Image("Logo").resizable().frame(width: 92, height: 92)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .shadow(color: .black.opacity(0.18), radius: 10, y: 8)
                Text("无忧28").font(.system(size: 28, weight: .bold))
                    .padding(.bottom, 6)
                InputRow(icon: "ic-user", placeholder: "请输入账号", text: $name, content: .username, submit: .next)
                    .focused($field, equals: .name).onSubmit { field = .password }
                InputRow(icon: "ic-lock", placeholder: "请输入密码", text: $password, secret: true, content: .password, submit: .go)
                    .focused($field, equals: .password).onSubmit { signIn() }
                HStack {
                    Button { remember.toggle() } label: {
                        HStack(spacing: 7) {
                            Image(systemName: remember ? "checkmark.square.fill" : "square").foregroundStyle(remember ? Theme.blue : Theme.muted)
                            Text("记住登录状态（7天）").font(.system(size: 13))
                        }
                    }.buttonStyle(.plain)
                    Spacer()
                }
                .padding(.horizontal, 6)
                BigButton(title: "登录", busy: model.signingIn ? "登录中…" : nil) { signIn() }
            }
            .padding(.horizontal, 18).padding(.top, 34).padding(.bottom, 26)
            .card(44)
            Spacer()
        }
        .padding(.horizontal, 16)
        // 点输入框外面收起键盘
        .background(Color.clear.contentShape(Rectangle()).onTapGesture { field = nil })
    }

    private func signIn() {
        field = nil
        Task { await model.login(name, password, remember: remember) }
    }
}
