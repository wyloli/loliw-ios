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

    /// 最后一条用户消息内容（供失败后一键重试）
    private(set) var lastUserText: String?
    private var lastImageData: Data?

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

    /// 服务端已转后台任务：轮询 task_status 直到结束（错误要显式报出来）
    func resume(_ task: GenTask) async {
        isStreaming = true
        var current = task
        var rounds = 0
        while current.isRunning && rounds < 600 {
            streaming = current.content ?? ""
            reasoning = current.reasoning ?? ""
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard let next = try? await APIClient.shared.taskStatus(task.id) else { break }
            current = next
            rounds += 1
        }
        streaming = ""
        reasoning = ""
        isStreaming = false

        // 关键修复：任务以 error 收尾时，把错误显示出来而不是静默吞掉
        if current.status == "error" {
            let msg = (current.error ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            errorText = msg.isEmpty ? "生成失败：模型没有返回内容，请重试" : msg
        } else if current.status == "done" {
            errorText = nil
        }

        if let r = try? await APIClient.shared.messages(conversationId: id) {
            messages = r.messages
            // 兜底：正常结束但没有任何回复，也给出提示
            if errorText == nil, let last = messages.last, last.isUser {
                errorText = "模型没有返回回复，请重试或更换模型"
            }
        }
        await AppState.shared.refreshMe()
    }

    // MARK: - 发送

    func send(_ text: String, imageData: Data? = nil) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty || imageData != nil, !isStreaming else { return }
        errorText = nil
        streaming = ""
        reasoning = ""
        isStreaming = true
        lastUserText = trimmed
        lastImageData = imageData
        // 带图消息先在本地占位显示（缩略图由图片消息渲染时再加载）
        messages.append(ChatMessage(id: -Int.random(in: 100_000...999_999), role: "user", content: trimmed))

        var pendingBilling: Billing?
        var handedOff = false
        do {
            var body: [String: Any] = [
                "message": trimmed,
                "conversation_id": id,
                "model": model,
            ]
            // v2.3 官方协议：先上传图片拿到站内 URL，再随消息发送
            if let d = imageData {
                let dataUrl = "data:image/jpeg;base64," + d.base64EncodedString()
                body["image_url"] = try await APIClient.shared.chatImageUpload(dataUrl: dataUrl)
            }
            let stream = APIClient.shared.sse(action: "chat", body: body)
            for try await frame in stream {
                if let e = frame.errorMessage { throw APIError(e) }
                if let c = frame.contentDelta { streaming += c }
                if let r = frame.reasoningDelta { reasoning += r }
                if let b = frame.billing { pendingBilling = b }
                if let t = frame.task {
                    // 转为后台生成：停掉流读取，改轮询（无论状态，统一交给 resume 处理收尾）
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
        if let r = try? await APIClient.shared.messages(conversationId: id) {
            messages = r.messages
            if errorText == nil, let last = messages.last, last.isUser {
                errorText = "模型没有返回回复，请重试或更换模型"
            }
        }
    }

    /// 失败重试：重发最后一条用户消息
    func retry() async {
        guard let text = lastUserText else { return }
        await send(text, imageData: lastImageData)
    }
}
