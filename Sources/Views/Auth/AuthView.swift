import SwiftUI

/// 登录 / 注册：服务端背景图 + 二次元玻璃卡片
struct AuthView: View {
    @EnvironmentObject var state: AppState
    @State private var isRegister = false
    @State private var username = ""
    @State private var password = ""
    @State private var password2 = ""
    @State private var email = ""
    @State private var invite = ""
    @State private var working = false

    var body: some View {
        ZStack {
            Theme.background(for: state.site)
            ScrollView {
                VStack(spacing: 20) {
                    header

                    VStack(spacing: 14) {
                        Picker("", selection: $isRegister) {
                            Text("登录").tag(false)
                            if state.site?.registerEnabled != false { Text("注册").tag(true) }
                        }
                        .pickerStyle(.segmented)
                        .padding(.bottom, 4)

                        field("用户名", systemImage: "person.fill", text: $username)
                        passField("密码", text: $password)

                        if isRegister {
                            passField("确认密码", text: $password2)
                            field("邮箱（选填）", systemImage: "envelope.fill", text: $email)
                            field("邀请码", systemImage: "ticket.fill", text: $invite)
                        }
                    }
                    .padding(20)
                    .glassCard()

                    Button(action: submit) {
                        HStack {
                            if working { ProgressView().tint(.white) }
                            Text(working ? "请稍候" : (isRegister ? "注册并登录" : "进入萝莉 AI"))
                                .fontWeight(.semibold)
                        }
                        .padding(.horizontal, 4)
                    }
                    .buttonStyle(GradientButtonStyle(disabled: working))
                    .disabled(working)

                    if let err = state.lastError {
                        Text(err)
                            .font(.footnote)
                            .foregroundStyle(.pink)
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .glassCard(cornerRadius: 12, opacity: 0.10)
                    }

                    footNote
                }
                .padding(24)
            }
        }
    }

    private var header: some View {
        VStack(spacing: 12) {
            CachedAsyncImage(url: AppConfig.resolveAsset(state.site?.siteLogo), scale: 2) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                Image(systemName: "sparkles").resizable().scaledToFit()
                    .foregroundStyle(.white)
            }
            .frame(width: 76, height: 76)
            .clipShape(RoundedRectangle(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(.white.opacity(0.35), lineWidth: 1))
            .shadow(color: .brandPrimary.opacity(0.5), radius: 16, y: 6)

            Text(state.site?.siteName ?? "萝莉 AI")
                .font(.system(.largeTitle, design: .rounded).weight(.bold))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.3), radius: 6, y: 2)

            Text("智能对话 · AI 创作 · 角色扮演 · 一站式体验")
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.75))
        }
        .padding(.top, 36)
    }

    private var footNote: some View {
        Text(state.site?.footerText ?? "Powered by 萝莉AI")
            .font(.caption2)
            .foregroundStyle(.white.opacity(0.45))
            .padding(.bottom, 10)
    }

    /// 毛玻璃输入框
    private func field(_ title: String, systemImage: String, text: Binding<String>) -> some View {
        HStack(spacing: 10) {
            Image(systemName: systemImage)
                .foregroundStyle(.white.opacity(0.7))
                .frame(width: 22)
            TextField(title, text: text)
                .textFieldStyle(.plain)
                .foregroundStyle(.white)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.15), lineWidth: 0.8))
    }

    private func passField(_ title: String, text: Binding<String>) -> some View {
        field(title, systemImage: "lock.fill", text: text)
            .textContentType(.password)
    }

    private func submit() {
        working = true
        state.lastError = nil
        Task {
            defer { working = false }
            if isRegister {
                guard password.count >= 6 else { state.lastError = "密码至少 6 位"; return }
                guard password == password2 else { state.lastError = "两次密码不一致"; return }
                guard !invite.isEmpty else { state.lastError = "请输入邀请码"; return }
                let ok = await state.register(username: username, password: password,
                                             email: email, invite: invite.uppercased())
                guard ok else { return }
                _ = await state.login(username: username, password: password)
            } else {
                _ = await state.login(username: username, password: password)
            }
        }
    }
}

/// 切换后端地址：隐藏入口（在「我的」页连续点击版本号 5 次触发）
struct ServerSwitchView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var value = AppConfig.baseURL.absoluteString

    var body: some View {
        NavigationStack {
            Form {
                Section("后端服务地址") {
                    TextField("https://你的域名", text: $value)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                        .autocorrectionDisabled()
                }
                Section {
                    Text("修改后会重新拉取站点配置，并清空当前登录状态。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("服务器")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        AppConfig.setBaseURL(value)
                        APIClient.sessionToken = nil
                        dismiss()
                        Task { await state.bootstrap() }
                    }
                }
            }
        }
    }
}
