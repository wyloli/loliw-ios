import Foundation
import SwiftUI

/// 全局状态：站点配置 + 登录态
@MainActor
final class AppState: ObservableObject {
    static let shared = AppState()

    @Published var site: SiteInfo?
    @Published var user: UserProfile?
    @Published var loggedIn = false
    @Published var booting = true
    @Published var lastError: String?

    private init() {}

    var chatOptions: [ModelOption] { ModelMap.options(from: site?.chatModels) }
    var imageOptions: [ModelOption] { ModelMap.options(from: site?.imageModels) }

    var defaultChat: String { site?.defaultChat ?? chatOptions.first?.selection ?? "" }
    var defaultImage: String { site?.defaultImage ?? imageOptions.first?.selection ?? "" }

    // MARK: - 启动

    func bootstrap() async {
        booting = true
        defer { booting = false }
        do {
            let info = try await APIClient.shared.site()
            site = info
            user = info.user
            loggedIn = info.user != nil && APIClient.hasSession
        } catch {
            lastError = (error as? APIError)?.message ?? "\(error.localizedDescription)"
            loggedIn = false
        }
    }

    func refreshSite() async {
        guard let info = try? await APIClient.shared.site() else { return }
        site = info
        if let u = info.user { user = u }
    }

    func refreshMe() async {
        guard APIClient.hasSession else { return }
        user = try? await APIClient.shared.me()
    }

    // MARK: - 登录 / 注册

    func login(username: String, password: String) async -> Bool {
        do {
            let profile = try await APIClient.shared.login(username: username, password: password)
            user = profile
            loggedIn = true
            await refreshSite()
            await refreshMe()
            return true
        } catch {
            lastError = (error as? APIError)?.message ?? "登录失败"
            return false
        }
    }

    func register(username: String, password: String, email: String, invite: String) async -> Bool {
        do {
            try await APIClient.shared.register(username: username, password: password,
                                               email: email, inviteCode: invite)
            return true
        } catch {
            lastError = (error as? APIError)?.message ?? "注册失败"
            return false
        }
    }

    func logout() async {
        try? await APIClient.shared.logout()
        APIClient.sessionToken = nil
        user = nil
        loggedIn = false
    }

    func updateBalance(_ diamonds: Double?) {
        guard let diamonds = diamonds, var u = user else { return }
        var dict = dict(from: u)
        dict["diamonds"] = diamonds
        user = decode(UserProfile.self, from: dict) ?? u
    }

    // MARK: - 小工具：局部更新 Codable 字段

    private func dict<T: Encodable>(from value: T) -> [String: Any] {
        guard let data = try? JSONEncoder().encode(value),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        return obj
    }

    private func decode<T: Decodable>(_ type: T.Type, from dict: [String: Any]) -> T? {
        guard JSONSerialization.isValidJSONObject(dict),
              let data = try? JSONSerialization.data(withJSONObject: dict) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }
}
