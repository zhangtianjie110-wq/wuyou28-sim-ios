import SwiftUI

struct InputRow: View {
    let icon: String
    let placeholder: String
    @Binding var text: String
    var secret = false
    @State private var reveal = false
    var body: some View {
        HStack(spacing: 12) {
            Icon(icon, 19).foregroundStyle(Theme.muted)
            Group {
                if secret && !reveal { SecureField(placeholder, text: $text) } else { TextField(placeholder, text: $text) }
            }
            .font(.system(size: 15)).textInputAutocapitalization(.never).autocorrectionDisabled()
            if secret {
                Button { reveal.toggle() } label: { Icon(reveal ? "ic-eye-off" : "ic-eye", 19).foregroundStyle(Theme.muted) }.buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 20).frame(height: 54)
        .background(Theme.white.opacity(0.85), in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.line, lineWidth: 1))
    }
}

struct LoginView: View {
    @EnvironmentObject private var model: Model
    @State private var name = ""
    @State private var password = ""
    @State private var again = ""
    @State private var newName = ""
    @State private var newPassword = ""
    @State private var remember = true

    var body: some View {
        VStack {
            Spacer()
            VStack(spacing: 16) {
                Image("Logo").resizable().frame(width: model.registering ? 76 : 92, height: model.registering ? 76 : 92)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .shadow(color: .black.opacity(0.18), radius: 10, y: 8)
                Text(model.registering ? "注册账号" : "无忧28").font(.system(size: model.registering ? 23 : 28, weight: .bold))
                    .padding(.bottom, 6)
                if model.registering { registerForm } else { loginForm }
            }
            .padding(.horizontal, 18).padding(.top, 34).padding(.bottom, 26)
            .card(44)
            Spacer()
        }
        .padding(.horizontal, 16)
    }

    @ViewBuilder private var loginForm: some View {
        InputRow(icon: "ic-user", placeholder: "请输入账号", text: $name)
        InputRow(icon: "ic-lock", placeholder: "请输入密码", text: $password, secret: true)
        HStack {
            Button { remember.toggle() } label: {
                HStack(spacing: 7) {
                    Image(systemName: remember ? "checkmark.square.fill" : "square").foregroundStyle(remember ? Theme.blue : Theme.muted)
                    Text("记住登录状态（7天）").font(.system(size: 13))
                }
            }.buttonStyle(.plain)
            Spacer()
            Button { model.show("离线版无法找回密码，请勿卸载以免丢失数据") } label: {
                Text("忘记密码？").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.blue)
            }.buttonStyle(.plain)
        }
        .padding(.horizontal, 6)
        BigButton(title: "登录", busy: model.signingIn ? "登录中…" : nil) { Task { await model.login(name, password, remember: remember) } }
        Button { withAnimation { model.registering = true } } label: {
            Text("免费注册").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.blue)
        }.buttonStyle(.plain)
    }

    @ViewBuilder private var registerForm: some View {
        InputRow(icon: "ic-user", placeholder: "请设置账号", text: $newName)
        InputRow(icon: "ic-lock", placeholder: "请设置密码", text: $newPassword, secret: true)
        InputRow(icon: "ic-lock", placeholder: "请再次输入密码", text: $again, secret: true)
        BigButton(title: "注册", busy: model.signingIn ? "注册中…" : nil) { Task { await model.register(newName, newPassword, again) } }
        HStack(spacing: 4) {
            Text("已有账号？").font(.system(size: 13)).foregroundStyle(Theme.muted)
            Button { withAnimation { model.registering = false } } label: {
                Text("去登录").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.blue)
            }.buttonStyle(.plain)
        }
    }
}
