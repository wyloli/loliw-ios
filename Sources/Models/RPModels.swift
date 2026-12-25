import Foundation

// MARK: - 角色酒馆数据结构（后端 rp_* 接口）

/// 酒馆角色（rp_characters / rp_character_save）
struct RPCharacter: Codable, Identifiable {
    var id: Int
    var userId: Int?
    var name: String?
    var avatar: String?
    var description: String?
    var personality: String?
    var scenario: String?
    var firstMes: String?
    var alternateGreetings: [String]?
    var mesExample: String?
    var systemPrompt: String?
    var postHistoryInstructions: String?
    var creator: String?
    var tags: [String]?
    var sourceSpec: String?
    var worldtreeId: Int?
    var worldtreeName: String?
    var worldtreeNodes: Int?
    var createdAt: Int?
    var updatedAt: Int?

    var avatarURL: URL? { AppConfig.resolveAsset(avatar) }

    var tagText: String {
        (tags ?? []).prefix(4).joined(separator: " · ")
    }
}

/// 酒馆会话摘要（rp_conversations）
struct RPConversation: Codable, Identifiable {
    var id: Int
    var title: String?
    var characterId: Int?
    var model: String?
    var charName: String?
    var charAvatar: String?
    var generating: Int?
    var createdAt: Int?
    var updatedAt: Int?

    var avatarURL: URL? { AppConfig.resolveAsset(charAvatar) }
}

/// 酒馆消息（rp_session.messages，含滑动重生候选与生图插图）
struct RPMessage: Codable, Identifiable {
    var id: Int
    var role: String?
    var content: String?
    var imageUrl: String?
    var model: String?
    var swipes: [String]?
    var swipeIndex: Int?
    var elapsedMs: Int?
    var tokens: Int?
    var createdAt: Int?

    var isUser: Bool { role == "user" }
    var swipeCount: Int { max(1, swipes?.count ?? 1) }
    var imageURL: URL? { AppConfig.resolveAsset(imageUrl) }
}

/// 用户人设（rp_persona_get / rp_persona_save）
struct RPPersona: Codable {
    var name: String?
    var description: String?
}

/// 世界树摘要（rp_session.worldtree）
struct RPWorldtreeBrief: Codable {
    var id: Int?
    var name: String?
    var description: String?
    var nodes: Int?
}

/// 酒馆会话完整数据（rp_session）
struct RPSession: Codable {
    var ok: Bool?
    var conversation: RPConversationDetail?
    var character: RPCharacter?
    var worldtree: RPWorldtreeBrief?
    var messages: [RPMessage]?
    var persona: RPPersona?
    var task: GenTask?
}

struct RPConversationDetail: Codable {
    var id: Int
    var title: String?
    var characterId: Int?
    var model: String?
    var createdAt: Int?
    var updatedAt: Int?
}
