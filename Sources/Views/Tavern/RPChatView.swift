import SwiftUI

/// 酒馆角色扮演对话：流式回复、滑动重生、重新生成、消息管理
struct RPChatView: View {
    let conversationId: Int
    var onExit: (() -> Void)?

    @EnvironmentObject var state: AppState
    @StateObject private var model: RPChatModel

    init(conversationId: Int, onExit: (() -> Void)? = nil) {
        self.conversationId = conversationId
        self.onExit = onExit
        _model = StateObject(wrappedValue: RPChatModel(id: conversationId))
    }

    var body: some View {
        VStack(spacing: 0) {
            messageList
            if model.isStreaming { statusBar }
            inputBar
        }
        .background(rpBackground)
        .navigationTitle(model.characterName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                AvatarView(url: model.characterAvatarURL, fallback: "🎭", size: 30)
            }
        }
        .task { await model.load() }
        .onReceive(NotificationCenter.default.publisher(for: RPChatModel.swipeNotification)) { note in
            if let info = note.userInfo,
               let messageId = info["messageId"] as? Int,
               let index = info["index"] as? Int {
                Task { await model.swipe(messageId: messageId, index: index) }
            }
        }
    }

    /// 酒馆对话背景：角色卡的图模糊压暗，没有角色图时用站点统一背景
    private var rpBackground: some View {
        Group {
            if let url = model.characterAvatarURL {
                CachedAsyncImage(url: url) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    Theme.lightBackground(for: state.site)
                }
                .blur(radius: 18)
                .overlay(Color.black.opacity(0.52))
                .ignoresSafeArea()
                .clipped()
            } else {
                Theme.lightBackground(for: state.site)
            }
        }
    }

    private var moreMenu: some View {
        Menu {
            Section("对话模型") {
                ForEach(state.chatOptions) { opt in
                    Button {
                        model.modelSelection = opt.selection
                    } label: {
                        if opt.selection == model.modelSelection {
                            Label(opt.label, systemImage: "checkmark")
                        } else {
                            Text(opt.label)
                        }
                    }
                }
            }
            Section {
                Button {
                    Task { await model.regenerateLast() }
                } label: {
                    Label("重新生成回复", systemImage: "arrow.clockwise")
                }
                .disabled(model.isStreaming || model.lastAssistantId == nil)
                Button("刷新") { Task { await model.load() } }
            }
            if let worldtree = model.worldtreeName {
                Section {
                    Text("🌐 世界书：\(worldtree)").font(.caption)
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "wand.and.stars")
                    .font(.system(size: 17))
                Text(AppConfig.modelLabel(model.modelSelection, from: state.site?.chatModels))
                    .font(.caption2.weight(.medium))
                    .lineLimit(1)
                    .frame(maxWidth: 84)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .bold))
            }
            .foregroundStyle(Color.brandSecondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color(.secondarySystemBackground), in: Capsule())
        }
    }

    // MARK: - 消息列表

    private var messageList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 16) {
                    if model.messages.isEmpty && !model.isStreaming {
                        VStack(spacing: 12) {
                            Text("🎬").font(.system(size: 44))
                            Text("故事即将开始…")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        .padding(.top, 120)
                    }
                    ForEach(model.messages) { msg in
                        RPMessageBubble(message: msg,
                                        characterAvatarURL: model.characterAvatarURL,
                                        personaName: model.personaName,
                                        onDelete: { Task { await model.delete(msg) } },
                                        onRegenerate: { Task { await model.regenerate(msg) } })
                            .id(msg.id)
                            .transition(.opacity.combined(with: .move(edge: .bottom)))
                    }
                    if model.isStreaming {
                        rpStreamingBubble().id("streaming")
                    }
                    Color.clear.frame(height: 6).id("bottom")
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: model.messages.count) { _ in scrollToBottom(proxy) }
            .onChange(of: model.streaming) { _ in scrollToBottom(proxy) }
            .hideKeyboardOnTap()
        }
    }

    private func rpStreamingBubble(_ text: String? = nil) -> some View {
        HStack(alignment: .top, spacing: 8) {
            AvatarView(url: model.characterAvatarURL, fallback: "🎭")
            VStack(alignment: .leading, spacing: 8) {
                if !model.reasoning.isEmpty {
                    Text(model.reasoning)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(8)
                        .background(Color(.tertiarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
                }
                if text == nil && model.streaming.isEmpty {
                    TypingIndicator()
                } else {
                    Text(text ?? model.streaming).textSelection(.enabled)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 18))
            Spacer(minLength: 40)
        }
    }

    private var statusBar: some View {
        HStack {
            TypingIndicator(compact: true)
            Text("角色正在演绎…").font(.caption).foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(.thinMaterial)
    }

    // MARK: - 输入栏

    private var inputBar: some View {
        VStack(spacing: 0) {
            if let e = model.errorText { errorBanner(e) }
            HStack(alignment: .bottom, spacing: 10) {
                // 模型选择 + 重新生成（在输入框旁边）
                moreMenu

                TextField("扮演 \(model.personaDisplay) 说…", text: $model.draft, axis: .vertical)
                    .lineLimit(1...6)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 20))

                Button(action: send) {
                    Image(systemName: "paperplane.fill")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 40)
                        .background(
                            Circle().fill(canSend ? AnyShapeStyle(Color.brandGradient) : AnyShapeStyle(Color.gray.opacity(0.35)))
                        )
                }
                .buttonStyle(PressableStyle(scale: 0.88))
                .disabled(!canSend)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
        .background(.thinMaterial)
    }

    private func errorBanner(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            Text(text).font(.caption).foregroundStyle(.secondary)
            Spacer()
            Button { model.errorText = nil } label: {
                Image(systemName: "xmark.circle.fill")
            }
            .buttonStyle(PressableStyle(scale: 0.85))
            .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    private var canSend: Bool {
        !model.isStreaming && !model.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func send() {
        let text = model.draft
        model.draft = ""
        Task { await model.send(text) }
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy) {
        withAnimation(.easeOut(duration: 0.18)) { proxy.scrollTo("bottom", anchor: .bottom) }
    }
}

// MARK: - 气泡（含滑动重生）

struct RPMessageBubble: View {
    let message: RPMessage
    var characterAvatarURL: URL?
    var personaName: String
    var onDelete: (() -> Void)?
    var onRegenerate: (() -> Void)?
    @State private var viewerImage: URL?

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            if message.isUser { Spacer(minLength: 44) }
            if !message.isUser {
                AvatarView(url: characterAvatarURL, fallback: "🎭")
            }
            VStack(alignment: .leading, spacing: 6) {
                rendered
                if !message.isUser && message.swipeCount > 1 {
                    swipeRow
                }
                if !metaText.isEmpty {
                    Text(metaText).font(.caption2).foregroundStyle(.quaternary)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(bubbleBackground)
            .clipShape(RoundedRectangle(cornerRadius: 18))
            .contextMenu {
                if !message.isUser {
                    Button {
                        onRegenerate?()
                    } label: {
                        Label("重新生成", systemImage: "arrow.clockwise")
                    }
                }
                Button(role: .destructive) {
                    onDelete?()
                } label: {
                    Label("删除这条消息", systemImage: "trash")
                }
            }
            if !message.isUser { Spacer(minLength: 44) }
            if message.isUser {
                VStack(spacing: 2) {
                    Image(systemName: "person.crop.circle.fill")
                        .font(.system(size: 24))
                        .foregroundStyle(Color.brandPrimary.opacity(0.9))
                    Text(personaName.isEmpty ? "我" : personaName)
                        .font(.system(size: 8))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    /// 滑动重生：◀ 1/3 ▶
    private var swipeRow: some View {
        HStack(spacing: 10) {
            Button {
                swipe(-1)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 12, weight: .semibold))
                    .padding(6)
                    .background(Color(.tertiarySystemBackground), in: Circle())
            }
            .buttonStyle(PressableStyle(scale: 0.82))

            Text("\(message.swipeIndex ?? 0) / \(message.swipeCount)")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(Color.brandSecondary)

            Button {
                swipe(1)
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .padding(6)
                    .background(Color(.tertiarySystemBackground), in: Circle())
            }
            .buttonStyle(PressableStyle(scale: 0.82))
        }
    }

    private func swipe(_ delta: Int) {
        let current = message.swipeIndex ?? 0
        let next = max(0, min(message.swipeCount - 1, current + delta))
        guard next != current else { return }
        NotificationCenter.default.post(name: RPChatModel.swipeNotification,
                                        object: nil,
                                        userInfo: ["messageId": message.id, "index": next])
    }

    @ViewBuilder private var rendered: some View {
        let raw = message.content ?? ""
        if let attr = try? AttributedString(
            markdown: raw,
            options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        ) {
            Text(attr).textSelection(.enabled)
        } else {
            Text(raw).textSelection(.enabled)
        }
    }

    @ViewBuilder private var bubbleBackground: some View {
        if message.isUser {
            RoundedRectangle(cornerRadius: 18).fill(Color.brandGradient.opacity(0.85))
        } else {
            RoundedRectangle(cornerRadius: 18).fill(Color(.secondarySystemBackground))
        }
    }

    private var metaText: String {
        var bits: [String] = []
        if let ms = message.elapsedMs, ms > 0 { bits.append("\(ms / 1000)s") }
        if let t = message.tokens, t > 0 { bits.append("\(t) tok") }
        return bits.joined(separator: " · ")
    }
}

// MARK: - 状态模型

@MainActor
final class RPChatModel: ObservableObject {
    static let swipeNotification = Notification.Name("RPChatModel.swipe")

    @Published var messages: [RPMessage] = []
    @Published var streaming = ""
    @Published var reasoning = ""
    @Published var isStreaming = false
    @Published var errorText: String?
    @Published var draft = ""
    @Published var modelSelection = ""

    private(set) var characterName = "角色扮演"
    private(set) var characterAvatarURL: URL?
    private(set) var personaName = ""
    private(set) var worldtreeName: String?
    private(set) var lastAssistantId: Int?
    private(set) var lastUserText: String?

    let id: Int

    init(id: Int) {
        self.id = id
    }

    var personaDisplay: String { personaName.isEmpty ? "你自己" : personaName }

    func load() async {
        do {
            let session = try await APIClient.shared.rpSession(id)
            messages = session.messages ?? []
            characterName = session.character?.name ?? characterName
            characterAvatarURL = session.character?.avatarURL
            personaName = session.persona?.name ?? ""
            worldtreeName = session.worldtree?.name
            if modelSelection.isEmpty {
                modelSelection = session.conversation?.model ?? AppState.shared.defaultChat
            }
            if let t = session.task, t.isRunning { await resume(t) }
            lastAssistantId = messages.last(where: { !$0.isUser })?.id
        } catch {
            errorText = (error as? APIError)?.message ?? "会话加载失败"
        }
    }

    /// 滑动重生：切换到该消息的另一个候选回复
    func swipe(messageId: Int, index: Int) async {
        do {
            try await APIClient.shared.rpSwipe(messageId: messageId, index: index)
            if let i = messages.firstIndex(where: { $0.id == messageId }) {
                let msg = messages[i]
                let swipes = msg.swipes ?? [msg.content ?? ""]
                if index < swipes.count {
                    messages[i] = RPMessage(id: msg.id, role: msg.role, content: swipes[index],
                                            model: msg.model, swipes: msg.swipes,
                                            swipeIndex: index, elapsedMs: msg.elapsedMs,
                                            tokens: msg.tokens, createdAt: msg.createdAt)
                }
            }
        } catch {
            errorText = (error as? APIError)?.message ?? "切换失败"
        }
    }

    /// 删除消息
    func delete(_ msg: RPMessage) async {
        do {
            try await APIClient.shared.rpDeleteMessage(msg.id)
            messages.removeAll { $0.id == msg.id }
        } catch {
            errorText = (error as? APIError)?.message ?? "删除失败"
        }
    }

    /// 重新生成指定角色的回复
    func regenerate(_ msg: RPMessage) async {
        guard !isStreaming, !msg.isUser else { return }
        errorText = nil
        streaming = ""
        reasoning = ""
        isStreaming = true
        await runStream(APIClient.shared.rpRegenerate(messageId: msg.id, model: modelSelection))
    }

    func send(_ text: String) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isStreaming else { return }
        errorText = nil
        streaming = ""
        reasoning = ""
        isStreaming = true
        lastUserText = trimmed
        messages.append(RPMessage(id: -Int.random(in: 100_000...999_999), role: "user", content: trimmed))
        await runStream(APIClient.shared.rpChat(conversationId: id, message: trimmed, model: modelSelection))
    }

    func regenerateLast() async {
        guard !isStreaming, let mid = lastAssistantId else { return }
        errorText = nil
        streaming = ""
        reasoning = ""
        isStreaming = true
        await runStream(APIClient.shared.rpRegenerate(messageId: mid, model: modelSelection))
    }

    /// 消费 SSE 流；收到 task 帧转轮询
    private func runStream(_ stream: AsyncThrowingStream<SSEFrame, Error>) async {
        var handedOff = false
        do {
            for try await frame in stream {
                if let e = frame.errorMessage { throw APIError(e) }
                if let c = frame.contentDelta { streaming += c }
                if let r = frame.reasoningDelta { reasoning += r }
                if let t = frame.task {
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
        streaming = ""
        reasoning = ""
        isStreaming = false
        await reloadMessages()
    }

    /// 后台任务轮询（错误显式报出）
    private func resume(_ task: GenTask) async {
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
        if current.status == "error" {
            let msg = (current.error ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            errorText = msg.isEmpty ? "生成失败：模型没有返回内容，请重试" : msg
        }
        await reloadMessages()
    }

    private func reloadMessages() async {
        if let session = try? await APIClient.shared.rpSession(id) {
            messages = session.messages ?? []
            personaName = session.persona?.name ?? personaName
            lastAssistantId = messages.last(where: { !$0.isUser })?.id
        }
        await AppState.shared.refreshMe()
    }
}
