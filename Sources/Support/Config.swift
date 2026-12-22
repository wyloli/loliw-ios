import Foundation

/// 服务端地址与站内资源解析
enum AppConfig {
    private static let baseKey = "customBaseURL"

    /// 站点根地址（不含末尾斜杠），可在「我的」页面改成自己的部署地址
    static var baseURL: URL {
        let saved = UserDefaults.standard.string(forKey: baseKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let raw = saved.isEmpty ? "https://ai.loliw.cn" : saved
        let fixed = raw.hasSuffix("/") ? String(raw.dropLast()) : raw
        return URL(string: fixed) ?? URL(string: "https://ai.loliw.cn")!
    }

    static func setBaseURL(_ value: String) {
        UserDefaults.standard.set(value.trimmingCharacters(in: .whitespacesAndNewlines), forKey: baseKey)
    }

    /// 后端统一入口：api.php
    static var apiURL: URL { baseURL.appendingPathComponent("api.php") }

    /// 把后端返回的站内相对路径（/uploads/x.png、logo.png）解析成可访问地址
    static func resolveAsset(_ raw: String?) -> URL? {
        guard let input = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !input.isEmpty else { return nil }
        if input.hasPrefix("http://") || input.hasPrefix("https://") { return URL(string: input) }
        if input.hasPrefix("//") { return URL(string: "https:" + input) }
        if input.hasPrefix("/") { return URL(string: baseURL.absoluteString + input) }
        return URL(string: baseURL.absoluteString + "/" + input)
    }

    /// 模型选择值 "providerId|modelId" 中的展示名兜底
    static func modelLabel(_ selection: String, from map: [String: String]?) -> String {
        if let name = map?[selection] { return name }
        if let pair = selection.split(separator: "|").dropFirst().first { return String(pair) }
        return selection
    }
}
