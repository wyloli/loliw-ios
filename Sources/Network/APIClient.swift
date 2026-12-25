import Foundation

/// 后端统一走 Cookie 会话（HttpOnly 的 sns_session）。
/// 这里关闭 URLSession 自动 cookie，改为手动注入 + Keychain 持久化，
/// 保证 App 重启后登录态仍在，且不会被沙箱 cookie 清理影响。
final class APIClient {
    static let shared = APIClient()

    static let cookieName = "sns_session"
    private static let cookieKey = "sns_session"

    let session: URLSession
    private let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        return d
    }()
    private let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.keyEncodingStrategy = .convertToSnakeCase
        return e
    }()

    private init() {
        let cfg = URLSessionConfiguration.default
        cfg.httpShouldSetCookies = false          // 手动管 cookie
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.urlCache = nil
        cfg.httpAdditionalHeaders = ["Accept": "application/json"]
        cfg.timeoutIntervalForRequest = 60
        cfg.timeoutIntervalForResource = 600
        session = URLSession(configuration: cfg)
    }

    // MARK: - 会话状态

    static var sessionToken: String? {
        get { KeychainStore.read(cookieKey) }
        set {
            if let v = newValue, !v.isEmpty { KeychainStore.save(v, for: cookieKey) }
            else { KeychainStore.delete(cookieKey) }
        }
    }

    static var hasSession: Bool { !(sessionToken ?? "").isEmpty }

    // MARK: - 请求构造

    func makeRequest(query: [String: String], method: String, body: [String: Any]?) -> URLRequest {
        var items: [URLQueryItem] = []
        for (k, v) in query where !v.isEmpty { items.append(URLQueryItem(name: k, value: v)) }

        var comps = URLComponents(url: AppConfig.apiURL, resolvingAgainstBaseURL: false)
        comps?.queryItems = items

        var req = URLRequest(url: comps?.url ?? AppConfig.apiURL)
        req.httpMethod = method
        if let token = APIClient.sessionToken {
            req.setValue("\(APIClient.cookieName)=\(token)", forHTTPHeaderField: "Cookie")
        }
        if let body = body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        }
        return req
    }

    /// 从响应的 Set-Cookie 中挑出会话 token 存进 Keychain
    func captureCookie(from response: URLResponse?) {
        guard let http = response as? HTTPURLResponse,
              let raw = http.value(forHTTPHeaderField: "Set-Cookie") else { return }
        for part in raw.components(separatedBy: ", ") {
            let pair = part.components(separatedBy: ";").first ?? ""
            let kv = pair.components(separatedBy: "=")
            guard kv.count >= 2, kv[0].trimmingCharacters(in: .whitespaces) == APIClient.cookieName else { continue }
            let value = kv[1].trimmingCharacters(in: .whitespaces)
            if value.isEmpty { APIClient.sessionToken = nil }
            else { APIClient.sessionToken = value }
            return
        }
    }

    // MARK: - 一元请求

    private struct Meta: Decodable { var ok: Bool?; var error: String? }

    func call<T: Decodable>(_ action: String,
                           method: String = "GET",
                           query: [String: String] = [:],
                           body: [String: Any]? = nil,
                           as type: T.Type) async throws -> T {
        var q = query
        q["action"] = action
        let req = makeRequest(query: q, method: method, body: body)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: req)
        } catch {
            throw APIError("网络不可用，请检查网络后重试")
        }
        captureCookie(from: response)

        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard let decoded = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw APIError("服务返回异常 (HTTP \(status))", status: status)
        }
        if let meta = try? decoder.decode(Meta.self, from: data), meta.ok == false {
            throw APIError((decoded["error"] as? String) ?? "请求失败", status: status)
        }
        if status >= 400 {
            throw APIError((decoded["error"] as? String) ?? "请求失败 (HTTP \(status))", status: status)
        }
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw APIError("数据解析失败：\(T.self)", status: status)
        }
    }

    /// 只关心成功/失败的接口
    func callVoid(_ action: String, method: String = "POST", body: [String: Any]? = nil) async throws {
        struct VoidResult: Decodable { var ok: Bool?; var error: String? }
        _ = try await call(action, method: method, body: body, as: VoidResult.self)
    }

    // MARK: - 业务快捷方法

    func site() async throws -> SiteInfo { try await call("site", method: "GET", as: SiteInfo.self) }

    func login(username: String, password: String) async throws -> UserProfile? {
        struct R: Decodable { var ok: Bool?; var user: UserProfile? }
        let r = try await call("login", method: "POST",
                              body: ["username": username, "password": password], as: R.self)
        return r.user
    }

    func register(username: String, password: String, email: String, inviteCode: String) async throws {
        try await callVoid("register", body: [
            "username": username, "password": password,
            "email": email, "invite_code": inviteCode,
        ])
    }

    func logout() async throws {
        try await callVoid("logout")
        APIClient.sessionToken = nil
    }

    func me() async throws -> UserProfile? {
        struct R: Decodable { var ok: Bool?; var user: UserProfile? }
        return try await call("me", method: "GET", as: R.self).user
    }

    func saveNickname(_ nickname: String) async throws {
        try await callVoid("nickname_save", body: ["nickname": nickname])
    }

    func changePassword(old: String, new: String) async throws {
        try await callVoid("change_password", body: ["old": old, "new": new])
    }

    func redeemCard(_ code: String) async throws {
        struct R: Decodable { var ok: Bool?; var error: String?; var diamonds: Double?; var message: String? }
        _ = try await call("redeem_card", method: "POST", body: ["code": code], as: R.self)
    }

    func conversations(mode: String = "") async throws -> [Conversation] {
        struct R: Decodable { var ok: Bool?; var data: [Conversation]? }
        return try await call("conversations", method: "GET", query: ["mode": mode], as: R.self).data ?? []
    }

    func createConversation(mode: String = "chat", title: String = "新对话") async throws -> Int {
        struct R: Decodable { var ok: Bool?; var id: Int? }
        return try await call("conversation_create", method: "POST",
                             body: ["mode": mode, "title": title], as: R.self).id ?? 0
    }

    func deleteConversation(_ id: Int) async throws {
        try await callVoid("conversation_delete", body: ["id": id])
    }

    func renameConversation(_ id: Int, title: String) async throws {
        try await callVoid("conversation_rename", body: ["id": id, "title": title])
    }

    func messages(conversationId: Int) async throws -> (messages: [ChatMessage], running: GenTask?) {
        struct R: Decodable { var ok: Bool?; var data: [ChatMessage]?; var task: GenTask? }
        let r = try await call("messages", method: "GET",
                              query: ["id": String(conversationId)], as: R.self)
        return (r.data ?? [], r.task)
    }

    func taskStatus(_ id: Int) async throws -> GenTask? {
        struct R: Decodable { var ok: Bool?; var task: GenTask? }
        return try await call("task_status", method: "GET", query: ["id": String(id)], as: R.self).task
    }

    func createImageTask(conversationId: Int, prompt: String, count: Int,
                        size: String, model: String, promptExtend: Bool) async throws -> ImageTask {
        struct R: Decodable { var ok: Bool?; var task: ImageTask?; var diamonds: Double? }
        let r = try await call("image_task_create", method: "POST", body: [
            "conversation_id": conversationId,
            "prompt": prompt,
            "count": count,
            "size": size,
            "model": model,
            "prompt_extend": promptExtend ? "1" : "0",
        ], as: R.self)
        guard let t = r.task else { throw APIError("创建生图任务失败") }
        return t
    }

    func imageTaskStatus(_ id: Int) async throws -> ImageTask? {
        struct R: Decodable { var ok: Bool?; var task: ImageTask?; var diamonds: Double? }
        return try await call("image_task_status", method: "GET",
                             query: ["id": String(id)], as: R.self).task
    }

    func imageTasks() async throws -> [ImageTask] {
        struct R: Decodable { var ok: Bool?; var data: [ImageTask]? }
        return try await call("image_tasks", method: "GET", as: R.self).data ?? []
    }

    func gallery() async throws -> [GalleryItem] {
        struct R: Decodable { var ok: Bool?; var data: [GalleryItem]? }
        return try await call("gallery", method: "GET", as: R.self).data ?? []
    }

    func galleryDelete(_ id: Int) async throws {
        try await callVoid("gallery_delete", body: ["id": id])
    }

    func galleryDeleteMany(_ ids: [Int]) async throws {
        try await callVoid("gallery_delete", body: ["ids": ids])
    }

    /// 生图任务的实时进度流（id 挂在 query 上，与前端 imageTaskRun 对齐）
    func imageTaskRun(_ id: Int) -> AsyncThrowingStream<SSEFrame, Error> {
        sse(action: "image_task_run", query: ["id": String(id)], body: [:])
    }

    // MARK: - 角色酒馆

    func rpCharacters() async throws -> [RPCharacter] {
        struct R: Decodable { var ok: Bool?; var data: [RPCharacter]? }
        return try await call("rp_characters", method: "GET", as: R.self).data ?? []
    }

    func rpConversations(characterId: Int = 0) async throws -> [RPConversation] {
        struct R: Decodable { var ok: Bool?; var data: [RPConversation]? }
        let q = characterId > 0 ? ["character_id": String(characterId)] : [:]
        return try await call("rp_conversations", method: "GET", query: q, as: R.self).data ?? []
    }

    func rpCreateConversation(characterId: Int, model: String, greetingIndex: Int = 0) async throws -> Int {
        struct R: Decodable { var ok: Bool?; var id: Int?; var error: String? }
        return try await call("rp_conversation_create", method: "POST", body: [
            "character_id": characterId,
            "model": model,
            "greeting_index": greetingIndex,
        ], as: R.self).id ?? 0
    }

    func rpDeleteConversation(_ id: Int) async throws {
        try await callVoid("rp_conversation_delete", body: ["id": id])
    }

    func rpSession(_ id: Int) async throws -> RPSession {
        try await call("rp_session", method: "GET", query: ["id": String(id)], as: RPSession.self)
    }

    func rpDeleteMessage(_ id: Int) async throws {
        try await callVoid("rp_message_delete", body: ["id": id])
    }

    func rpSwipe(messageId: Int, index: Int) async throws {
        try await callVoid("rp_swipe", body: ["id": messageId, "index": index])
    }

    func rpPersona() async throws -> RPPersona? {
        struct R: Decodable { var ok: Bool?; var persona: RPPersona? }
        return try await call("rp_persona_get", method: "GET", as: R.self).persona
    }

    func rpSavePersona(name: String, description: String) async throws {
        try await callVoid("rp_persona_save", body: ["name": name, "description": description])
    }

    /// 导入酒馆角色卡（PNG / JSON），dataUrl 形如 data:application/json;base64,xxx
    func rpImportCard(filename: String, dataUrl: String) async throws {
        struct R: Decodable { var ok: Bool?; var error: String?; var character: RPCharacter? }
        _ = try await call("rp_character_import", method: "POST",
                          body: ["filename": filename, "data": dataUrl], as: R.self)
    }

    /// 保存角色卡编辑（仅自己的角色）
    func rpCharacterSave(_ char: RPCharacter) async throws {
        try await callVoid("rp_character_save", body: [
            "id": char.id,
            "name": char.name ?? "",
            "description": char.description ?? "",
            "personality": char.personality ?? "",
            "scenario": char.scenario ?? "",
            "first_mes": char.firstMes ?? "",
            "tags": (char.tags ?? []).joined(separator: ","),
        ])
    }

    /// 删除角色卡（仅自己的角色）
    func rpCharacterDelete(_ id: Int) async throws {
        try await callVoid("rp_character_delete", body: ["id": id])
    }

    /// 酒馆流式对话（SSE，事件与 chat 相同）
    func rpChat(conversationId: Int, message: String, model: String) -> AsyncThrowingStream<SSEFrame, Error> {
        sse(action: "rp_chat", body: [
            "conversation_id": conversationId,
            "message": message,
            "model": model,
        ])
    }

    /// 酒馆重新生成指定角色回复（SSE）
    func rpRegenerate(messageId: Int, model: String) -> AsyncThrowingStream<SSEFrame, Error> {
        sse(action: "rp_regenerate", body: ["message_id": messageId, "model": model])
    }

    // MARK: - 对话发图（v2.3 官方协议：先上传拿 URL，再随消息发送）

    func chatImageUpload(dataUrl: String) async throws -> String {
        struct R: Decodable { var ok: Bool?; var imageUrl: String?; var error: String? }
        let r = try await call("chat_image_upload", method: "POST",
                              body: ["data": dataUrl], as: R.self)
        guard let url = r.imageUrl, !url.isEmpty else { throw APIError("图片上传失败") }
        return url
    }

    // MARK: - 酒馆生图（服务端按剧情自动写提示词并建任务）

    struct RPImageGenerateResult: Decodable {
        var ok: Bool?
        var task: ImageTask?
        var prompt: String?
        var diamonds: Double?
    }

    func rpImageGenerate(conversationId: Int, messageId: Int,
                         promptModel: String, imageModel: String,
                         style: String = "") async throws -> RPImageGenerateResult {
        var body: [String: Any] = [
            "conversation_id": conversationId,
            "message_id": messageId,
            "model": promptModel,
            "image_model": imageModel,
        ]
        if !style.isEmpty { body["style"] = style }
        return try await call("rp_image_generate", method: "POST", body: body,
                              as: RPImageGenerateResult.self)
    }
}
