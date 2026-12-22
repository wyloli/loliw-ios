import SwiftUI

struct ProfileView: View {
    @EnvironmentObject var state: AppState
    @State private var showNickname = false
    @State private var showPassword = false
    @State private var showRedeem = false
    @State private var showServer = false
    @State private var tapCount = 0
    @State private var notice: String?
    @State private var cacheSizeText: String = "计算中…"
    @State private var showClearCacheConfirm = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 14) {
                        AsyncImage(url: AppConfig.resolveAsset(state.user?.avatar)) { img in
                            img.resizable().scaledToFill()
                        } placeholder: {
                            Image(systemName: "person.circle.fill")
                                .resizable().foregroundStyle(.secondary)
                        }
                        .frame(width: 58, height: 58)
                        .clipShape(Circle())

                        VStack(alignment: .leading, spacing: 4) {
                            Text(state.user?.displayName ?? "未登录").font(.headline)
                            HStack(spacing: 6) {
                                Text(state.site?.membershipLabel ?? membershipText)
                                    .font(.caption2)
                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(Color.accentColor.opacity(0.15))
                                    .clipShape(Capsule())
                                if state.user?.isAdmin == true {
                                    Text("管理员").font(.caption2).foregroundStyle(.orange)
                                }
                            }
                        }
                        Spacer()
                    }
                }

                Section("账户") {
                    HStack {
                        Text("钻石余额")
                        Spacer()
                        Text(state.user?.diamondText ?? "-").foregroundStyle(.secondary)
                    }
                    HStack {
                        Text("用户名")
                        Spacer()
                        Text(state.user?.username ?? "-").foregroundStyle(.secondary)
                    }
                    HStack {
                        Text("邮箱")
                        Spacer()
                        Text(state.user?.email?.isEmpty == false ? state.user!.email! : "未设置")
                            .foregroundStyle(.secondary)
                    }
                    Button("修改昵称") { showNickname = true }
                    Button("修改密码") { showPassword = true }
                    Button("兑换卡密充值") { showRedeem = true }
                }

                Section("站点") {
                    HStack {
                        Text("对话单价")
                        Spacer()
                        Text("\(state.site?.chatPrice ?? 0) 钻石 / 1K token")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    HStack {
                        Text("生图单价")
                        Spacer()
                        Text("\(state.site?.imageCost ?? 0) 钻石 / 张")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Button("重新拉取站点配置") { Task { await state.refreshSite() } }
                }

                Section {
                    HStack {
                        Text("图片缓存")
                        Spacer()
                        Text(cacheSizeText).foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    Button(role: .destructive) {
                        showClearCacheConfirm = true
                    } label: {
                        Text("清理图片缓存")
                    }
                    .disabled(cacheSizeText == "计算中…")
                } header: {
                    Text("储存空间")
                } footer: {
                    Text("缓存用于离线浏览已看过的图片，清理后重新进入页面会重新下载。")
                }

                if let notice = notice {
                    Section {
                        Text(notice).font(.footnote).foregroundStyle(.green)
                    }
                }

                Section {
                    Button("退出登录", role: .destructive) {
                        Task { await state.logout() }
                    }
                }

                Section {
                    Text(state.site?.footerText ?? "Powered by 萝莉AI")
                        .font(.caption2).foregroundStyle(.tertiary)
                        .onTapGesture {
                            tapCount += 1
                            if tapCount >= 5 { tapCount = 0; showServer = true }
                        }
                } footer: {
                    Text("原生版 · 对话 / 生图 / 画廊 / 角色酒馆")
                        .font(.caption2)
                }
            }
            .navigationTitle("我的")
            .task {
                await state.refreshMe()
                refreshCacheSize()
            }
            .confirmationDialog("确定清理全部图片缓存？",
                                isPresented: $showClearCacheConfirm,
                                titleVisibility: .visible) {
                Button("清理缓存", role: .destructive) {
                    ImageCache.shared.clearAll()
                    refreshCacheSize()
                    notice = "缓存已清理"
                }
                Button("取消", role: .cancel) {}
            }
            .sheet(isPresented: $showNickname) {
                NicknameSheet { msg in notice = msg }
            }
            .sheet(isPresented: $showPassword) {
                PasswordSheet { msg in notice = msg }
            }
            .sheet(isPresented: $showRedeem) {
                RedeemSheet { msg in notice = msg }
            }
            .sheet(isPresented: $showServer) { ServerSwitchView() }
        }
    }

    private var membershipText: String {
        switch state.user?.membership {
        case "svip": return "SVIP"
        case "vip": return "VIP"
        default: return "普通用户"
        }
    }

    private func refreshCacheSize() {
        let bytes = ImageCache.shared.diskUsageBytes()
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        cacheSizeText = formatter.string(fromByteCount: bytes)
    }
}

// MARK: - 弹窗

struct NicknameSheet: View {
    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var value = ""
    @State private var error: String?
    var onDone: (String) -> Void

    var body: some View {
        NavigationStack {
            Form {
                TextField("新昵称", text: $value)
                if let error = error { Text(error).font(.caption).foregroundStyle(.red) }
            }
            .navigationTitle("修改昵称")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        error = nil
                        Task {
                            do {
                                try await APIClient.shared.saveNickname(value)
                                await state.refreshMe()
                                onDone("昵称已更新")
                                dismiss()
                            } catch {
                                self.error = (error as? APIError)?.message ?? "保存失败"
                            }
                        }
                    }
                }
            }
            .onAppear { value = state.user?.nickname ?? "" }
        }
    }
}

struct PasswordSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var oldPass = ""
    @State private var newPass = ""
    @State private var error: String?
    var onDone: (String) -> Void

    var body: some View {
        NavigationStack {
            Form {
                SecureField("原密码", text: $oldPass)
                SecureField("新密码（至少 6 位）", text: $newPass)
                if let error = error { Text(error).font(.caption).foregroundStyle(.red) }
            }
            .navigationTitle("修改密码")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        error = nil
                        Task {
                            do {
                                try await APIClient.shared.changePassword(old: oldPass, new: newPass)
                                onDone("密码已修改")
                                dismiss()
                            } catch {
                                self.error = (error as? APIError)?.message ?? "修改失败"
                            }
                        }
                    }
                }
            }
        }
    }
}

struct RedeemSheet: View {
    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var code = ""
    @State private var error: String?
    var onDone: (String) -> Void

    var body: some View {
        NavigationStack {
            Form {
                TextField("卡密", text: $code)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.characters)
                if let error = error { Text(error).font(.caption).foregroundStyle(.red) }
            }
            .navigationTitle("兑换卡密")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("兑换") {
                        error = nil
                        Task {
                            do {
                                try await APIClient.shared.redeemCard(code)
                                await state.refreshMe()
                                onDone("兑换成功")
                                dismiss()
                            } catch {
                                self.error = (error as? APIError)?.message ?? "兑换失败"
                            }
                        }
                    }
                }
            }
        }
    }
}
