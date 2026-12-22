import SwiftUI

struct AuthView: View {
    @EnvironmentObject var state: AppState
    @State private var isRegister = false
    @State private var username = ""
    @State private var password = ""
    @State private var password2 = ""
    @State private var email = ""
    @State private var invite = ""
    @State private var showPass = false
    @State private var working = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    header

                    VStack(spacing: 12) {
                        Picker("", selection: $isRegister) {
                            Text("登录").tag(false)
                            if state.site?.registerEnabled != false { Text("注册").tag(true) }
                        }
                        .pickerStyle(.segmented)
                        .padding(.bottom, 4)

                        field("用户名", systemImage: "person", text: $username, upper: false)

                        SecureField("密码", text: $password)
                            .textFieldStyle(.plain)
                            .autocorrectionDisabled()

                        if isRegister {
                            SecureField("确认密码", text: $password2).textFieldStyle(.plain)
                            field("邮箱（选填）", systemImage: "envelope", text: $email)
                            field("邀请码", systemImage: "ticket", text: $invite, upper: true)
                        }
                    }
                    .padding(16)
                    .background(cardBackground)

                    Button(action: submit) {
                        HStack {
                            if working { ProgressView().tint(.white) }
                            Text(working ? "请稍候" : (isRegister ? "注册并登录" : "登 录"))
                                .fontWeight(.semibold)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                    }
                    .background(Color.accentColor)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .disabled(working)

                    if let err = state.lastError {
                        Text(err)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    footNote
                }
                .padding(20)
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { showServerSheet = true } label: { Image(systemName: "globe") }
                }
            }
            .sheet(isPresented: $showServerSheet) { ServerSwitchView() }
        }
    }

    @State private var showServerSheet = false

    private var header: some View {
        VStack(spacing: 10) {
            AsyncImage(url: AppConfig.resolveAsset(state.site?.siteLogo)) { image in
                image.resizable().scaledToFit()
            } placeholder: {
                Image(systemName: "sparkles").resizable().scaledToFit()
            }
            .frame(width: 68, height: 68)
            .clipShape(RoundedRectangle(cornerRadius: 16))

            Text(state.site?.siteName ?? "萝莉 AI")
                .font(.title2.bold())
            Text("智能对话 · AI 创作 · 一站式体验")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(.top, 24)
    }

    private var footNote: some View {
        VStack(spacing: 6) {
            Text(state.site?.footerText ?? "Powered by 萝莉AI")
                .font(.caption2).foregroundStyle(.tertiary)
            Text("服务地址：\(AppConfig.baseURL.host ?? AppConfig.baseURL.absoluteString)")
                .font(.caption2).foregroundStyle(.quaternary)
        }
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 14)
            .fill(Color(.secondarySystemGroupedBackground))
    }

    private func field(_ title: String, systemImage: String, text: Binding<String>, upper: Bool = false) -> some View {
        HStack(spacing: 8) {
            Image(systemName: systemImage).foregroundStyle(.secondary)
            TextField(title, text: text)
                .textFieldStyle(.plain)
                .autocorrectionDisabled()
                .textInputAutocapitalization(upper ? .characters : .never)
        }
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

/// 切换后端地址（测试自己的部署时用）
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
