import Foundation

/// 后台配置的全屏背景（图片 / 渐变 / 预设）
struct HomeBg: Codable {
    var type: String?
    var preset: String?
    var gradient: String?
    var image: String?
}

/// 站点配置（action=site）
struct SiteInfo: Codable {
    var ok: Bool?
    var siteName: String?
    var siteLogo: String?
    var footerText: String?
    var homeBg: HomeBg?
    var chatModels: [String: String]?
    var imageModels: [String: String]?
    var defaultChat: String?
    var defaultImage: String?
    var promptExtend: Bool?
    var imageCost: Int?
    var imageMaxCount: Int?
    var imageQueueDelay: Int?
    var chatPrice: Int?
    var registerEnabled: Bool?
    var membership: String?
    var membershipLabel: String?
    var user: UserProfile?
}

/// 用户资料（me / login / site 复用，字段并不总是齐全，全部可选）
struct UserProfile: Codable, Identifiable {
    var id: Int?
    var username: String?
    var nickname: String?
    var role: String?
    var membership: String?
    var email: String?
    var avatar: String?
    var diamonds: Double?
    var createdAt: Int?

    var displayName: String {
        let nick = nickname?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return nick.isEmpty ? (username ?? "我") : nick
    }

    var diamondText: String { String(format: "%.2f", diamonds ?? 0) }

    var isAdmin: Bool { role == "admin" }
}

/// 会话（action=conversations）
struct Conversation: Codable, Identifiable, Hashable {
    var id: Int
    var title: String?
    var mode: String?
    var model: String?
    var createdAt: Int?
    var updatedAt: Int?
    var generating: Int?

    var displayTitle: String {
        let t = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return t.isEmpty ? "新对话" : t
    }

    var timeText: String {
        Conversation.dateFormatter.string(
            from: Date(timeIntervalSince1970: TimeInterval(updatedAt ?? createdAt ?? 0)))
    }

    static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "MM-dd HH:mm"
        return f
    }()
}

/// 消息（action=messages）
struct ChatMessage: Codable, Identifiable {
    var id: Int
    var role: String?
    var content: String?
    var imageUrl: String?
    var model: String?
    var elapsedMs: Int?
    var tokens: Int?
    var createdAt: Int?

    var isUser: Bool { role == "user" }
}

/// 计费信息（SSE billing 事件）
struct Billing: Codable {
    var cost: Double?
    var rawCost: Double?
    var tokens: Int?
    var diamonds: Double?
    var price: Int?
    var elapsedMs: Int?
    var promptTokens: Int?
    var completionTokens: Int?
}

/// 后台生成任务（断连续传）
struct GenTask: Codable, Identifiable {
    var id: Int
    var scope: String?
    var conversationId: Int?
    var targetId: Int?
    var status: String?
    var content: String?
    var reasoning: String?
    var error: String?
    var result: TaskResult?
    var createdAt: Int?
    var updatedAt: Int?

    var isRunning: Bool { status == "running" }
}

struct TaskResult: Codable {
    var conversationId: Int?
    var title: String?
    var billing: Billing?
    var assistantMessage: ChatMessage?
}

/// 生图任务（image_task_*）
struct ImageTask: Codable, Identifiable {
    var id: Int
    var userId: Int?
    var username: String?
    var conversationId: Int?
    var prompt: String?
    var providerId: Int?
    var model: String?
    var size: String?
    var promptExtend: Int?
    var total: Int?
    var doneCount: Int?
    var failCount: Int?
    var status: String?
    var error: String?
    var unitCost: Int?
    var images: [ImageTaskImage]?
    var createdAt: Int?
    var updatedAt: Int?

    var isPending: Bool { status == "running" || status == "waiting" }
    var progressText: String { "\(doneCount ?? 0)/\(total ?? 0)" }
}

struct ImageTaskImage: Codable, Identifiable {
    var itemId: Int?
    var seq: Int?
    var imageId: Int?
    var imageUrl: String?

    var id: Int { itemId ?? seq ?? 0 }
}

/// 画廊（action=gallery）
struct GalleryItem: Codable, Identifiable {
    var id: Int
    var prompt: String?
    var imageUrl: String?
    var model: String?
    var createdAt: Int?
}

/// 模型选项
struct ModelOption: Identifiable, Hashable {
    var selection: String      // "providerId|modelId"
    var label: String
    var id: String { selection }
}

enum ModelMap {
    static func options(from map: [String: String]?) -> [ModelOption] {
        guard let map = map else { return [] }
        return map.keys.sorted().map { ModelOption(selection: $0, label: map[$0] ?? $0) }
    }
}
