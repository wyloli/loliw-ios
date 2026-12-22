import Foundation
import SwiftUI

/// 单个会话的对话状态：拉历史、流式接收、断连后恢复后台任务
@MainActor
final class ChatModel: ObservableObject {
    @Published var messages: [ChatMessage] = []
    @Published var streaming = ""
    @Published var reasoning = ""
    @Published var isStreaming = false
    @Published var errorText: String?
    @Published var title: String

    let id: Int
    var model: String

    init(id: Int, model: String, title: String = "新对话") {
        self.id = id
        self.model = model
        self.title = title
    }

    // MARK: - 历史

    func load() async {
        do {
            let r = try await APIClient.shared.messages(conversationId: id)
            messages = r.messages
            if let t = r.running, t.isRunning { await resume(t) }
        } catch {
            errorText = (error as? APIError)?.message ?? "历史加载失败"
        }
    }

    /// 服务端已转后台任务：轮询 task_status 直到结束
    func resume(_ task: GenTask) async {
        isStreaming = true
        var current = task
        while current.isRunning {
            streaming = current.content ?? ""
            reasoning = current.reasoning ?? ""
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard let next = try? await APIClient.shared.taskStatus(task.id) else { break }
            current = next
        }
        streaming = ""
        reasoning = ""
        isStreaming = false
        if let r = try? await APIClient.shared.messages(conversationId: id) { messages = r.messages }
        await AppState.shared.refreshMe()
    }

    // MARK: - 发送

    func send(_ text: String) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isStreaming else { return }
        errorText = nil
        streaming = ""
        reasoning = ""
        isStreaming = true
        messages.append(ChatMessage(id: -Int.random(in: 100_000...999_999), role: "user", content: trimmed))

        var pendingBilling: Billing?
        var handedOff = false
        do {
            let stream = APIClient.shared.sse(action: "chat", body: [
                "message": trimmed,
                "conversation_id": id,
                "model": model,
            ])
            for try await frame in stream {
                if let e = frame.errorMessage { throw APIError(e) }
                if let c = frame.contentDelta { streaming += c }
                if let r = frame.reasoningDelta { reasoning += r }
                if let b = frame.billing { pendingBilling = b }
                if let t = frame.task, t.isRunning {
                    // 转为后台生成：停掉流读取，改轮询
                    handedOff = true
                    streaming = ""
                    await resume(t)
                    break
                }
            }
        } catch {
            errorText = (error as? APIError)?.message ?? "生成中断，后台可能仍在生成"
        }

        if handedOff { return }

        if let b = pendingBilling { AppState.shared.updateBalance(b.diamonds) }
        streaming = ""
        reasoning = ""
        isStreaming = false
        if let r = try? await APIClient.shared.messages(conversationId: id) { messages = r.messages }
    }
}
