import SwiftUI

/// 酒馆角色扮演对话：流式回复、滑动重生、重新生成、消息管理
struct RPChatView: View {
    let conversationId: Int
    var onExit: (() -> Void)?

    @EnvironmentObject var state: AppState
    @StateObject private var model: RPChatModel
    @State private var showImageGen = false
    @State private var imageGenMessageId = 0

    init(conversationId: Int, onExit: (() -> Void)? = nil) {
        self.conversationId = conversationId
        self.onExit = onExit
        _model = StateObject(wrappedValue: RPChatModel(id: conversationId))
    }

    var body: some View {
        VStack(spacing: 0) {
            messageList
            if model.isStreaming { statusBar }
            imageGenCard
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
        .sheet(isPresented: $showImageGen) {
            RPImageGenSheet(messageId: imageGenMessageId) { promptModel, imageModel, styleText, styleLabel in
                Task { await model.startImageGen(messageId: imageGenMessageId,
                                                 promptModel: promptModel,
                                                 imageModel: imageModel,
                                                 styleText: styleText,
                                                 styleLabel: styleLabel) }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: RPChatModel.swipeNotification)) { note in
            if let info = note.userInfo,
               let messageId = info["messageId"] as? Int,
               let index = info["index"] as? Int {
                Task { await model.swipe(messageId: messageId, index: index) }
            }
        }
    }

    // MARK: - 酒馆生图进度卡

    @ViewBuilder private var imageGenCard: some View {
        if model.imageGenActive || model.imageGenPhase == .error {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    if model.imageGenPhase == .error {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text(model.imageGenError ?? "生图失败")
                            .font(.subheadline)
                    } else {
                        ProgressView().controlSize(.small)
                        Text(model.imageGenPhase == .prompt
                             ? "正在调用「\(model.imageGenPromptModelName)」生成提示词…"
                             : "正在调用「\(model.imageGenImageModelName)」绘制插图…")
                            .font(.subheadline.weight(.medium))
                        Spacer()
                        Button("取消") { model.cancelImageGen() }
                            .font(.caption)
                            .buttonStyle(PressableStyle(scale: 0.92))
                    }
                }
                if !model.imageGenStyleName.isEmpty {
                    Text("🎨 风格：\(model.imageGenStyleName)")
                        .font(.caption)
                        .foregroundStyle(Color.brandPrimary)
                }
                if model.imageGenPhase == .image {
                    ProgressView()
                        .progressViewStyle(.linear)
                        .tint(Color.brandGradient)
                }
            }
            .padding(12)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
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
                .blur(radius: 6)
                .overlay(Color.black.opacity(0.38))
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
                                        onRegenerate: { Task { await model.regenerate(msg) } },
                                        onIllustrate: {
                                            imageGenMessageId = msg.id
                                            showImageGen = true
                                        })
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
                // 🎨 一键生图（按当前剧情自动写提示词并绘图）
                Button {
                    imageGenMessageId = 0
                    showImageGen = true
                } label: {
                    Image(systemName: "paintbrush.pointed.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(Color.brandPrimary)
                        .frame(width: 34, height: 40)
                }
                .buttonStyle(PressableStyle(scale: 0.86))
                .disabled(model.isStreaming || model.imageGenActive)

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
    var onIllustrate: (() -> Void)?
    @State private var viewerImage: URL?

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            if message.isUser { Spacer(minLength: 44) }
            if !message.isUser {
                AvatarView(url: characterAvatarURL, fallback: "🎭")
            }
            VStack(alignment: .leading, spacing: 6) {
                if let imgURL = message.imageURL {
                    Button { viewerImage = imgURL } label: {
                        CachedAsyncImage(url: imgURL) { image in
                            image.resizable().scaledToFit()
                        } placeholder: {
                            RoundedRectangle(cornerRadius: 12)
                                .fill(Color.brandSecondary.opacity(0.12))
                                .frame(width: 220, height: 150)
                                .overlay(ProgressView())
                        }
                        .frame(maxWidth: 250)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(PressableStyle(scale: 0.97))
                }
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
                        onIllustrate?()
                    } label: {
                        Label("🎨 按此剧情配图", systemImage: "paintbrush.pointed")
                    }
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

    // MARK: - 酒馆生图（v2.3 官方协议）

    enum RPImageGenPhase { case idle, prompt, image, error }

    @Published var imageGenActive = false
    @Published var imageGenPhase: RPImageGenPhase = .idle
    @Published var imageGenPromptModelName = ""
    @Published var imageGenImageModelName = ""
    @Published var imageGenStyleName = ""
    @Published var imageGenError: String?
    private var imageGenTaskId = 0
    private var imageGenSeq = 0
    private var imageGenStreamTask: Task<Void, Never>?

    /// 一键生图：服务端按剧情自动写提示词 → 建生图任务 → 盯进度 → 图片写入剧情线
    func startImageGen(messageId: Int, promptModel: String, imageModel: String,
                       styleText: String = "", styleLabel: String = "") async {
        guard !imageGenActive else { return }
        imageGenSeq += 1
        let seq = imageGenSeq
        imageGenTaskId = 0
        imageGenActive = true
        imageGenPhase = .prompt
        imageGenError = nil
        imageGenPromptModelName = AppConfig.modelLabel(promptModel, from: AppState.shared.site?.chatModels)
        imageGenImageModelName = AppConfig.modelLabel(imageModel, from: AppState.shared.site?.imageModels)
        imageGenStyleName = styleLabel
        do {
            let r = try await APIClient.shared.rpImageGenerate(
                conversationId: id, messageId: messageId,
                promptModel: promptModel, imageModel: imageModel,
                style: styleText)
            guard seq == imageGenSeq else { return }
            imageGenPhase = .image
            imageGenTaskId = r.task?.id ?? 0
            if let d = r.diamonds { AppState.shared.updateBalance(d) }
            await watchImageTask(r.task?.id ?? 0, seq: seq)
        } catch {
            guard seq == imageGenSeq else { return }
            imageGenPhase = .error
            imageGenError = (error as? APIError)?.message ?? "生图失败"
        }
    }

    /// 通过 image_task_run SSE 盯任务进度；中断转轮询
    private func watchImageTask(_ taskId: Int, seq: Int) async {
        guard taskId > 0 else {
            imageGenPhase = .error
            imageGenError = "任务创建异常"
            imageGenActive = false
            return
        }
        var needPoll = false
        do {
            for try await frame in APIClient.shared.imageTaskRun(taskId) {
                guard seq == imageGenSeq else { return }
                if let e = frame.errorMessage {
                    imageGenPhase = .error
                    imageGenError = e
                    imageGenActive = false
                    return
                }
                if frame.event == "item_done", let img = frame.imageItem, let url = img.imageUrl {
                    // 插图先以临时消息贴进剧情线
                    if !messages.contains(where: { $0.imageUrl == url }) {
                        messages.append(RPMessage(id: -Int.random(in: 100_000...999_999),
                                                  role: "assistant", content: "",
                                                  imageUrl: url, model: imageGenImageModelName,
                                                  createdAt: Int(Date().timeIntervalSince1970)))
                    }
                }
                if frame.event == "busy" { needPoll = true; break }
                if frame.event == "done" || frame.imageTask?.status == "done" { needPoll = false; break }
                if frame.imageTask?.status == "error" || frame.imageTask?.status == "partial" {
                    imageGenPhase = .error
                    imageGenError = frame.imageTask?.error ?? "生图失败，请重试"
                    imageGenActive = false
                    return
                }
            }
        } catch {
            needPoll = true
        }
        guard seq == imageGenSeq else { return }
        if needPoll {
            // 断连兜底：轮询直到结束
            for _ in 0..<120 {
                guard let t = try? await APIClient.shared.imageTaskStatus(taskId) else { break }
                if t.status == "done" { needPoll = false; break }
                if t.status == "error" || t.status == "partial" {
                    imageGenPhase = .error
                    imageGenError = t.error ?? "生图失败，请重试"
                    imageGenActive = false
                    return
                }
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
        guard seq == imageGenSeq else { return }
        if imageGenPhase == .image {
            imageGenActive = false
            imageGenPhase = .idle
            await reloadMessages()
        }
    }

    func cancelImageGen() {
        imageGenSeq += 1
        imageGenActive = false
        imageGenPhase = .idle
        imageGenError = nil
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

// MARK: - 酒馆生图风格（与 Web 端 imageStyles 对齐）

struct RPImageStyle: Identifiable {
    let key: String
    let label: String
    let prompt: String
    var id: String { key }
}

let rpImageStyles: [RPImageStyle] = [
    RPImageStyle(key: "", label: "不指定", prompt: ""),
    RPImageStyle(key: "realistic", label: "写实", prompt: "写实摄影风格，真实人物比例与皮肤质感，自然光影，浅景深，高清细节"),
    RPImageStyle(key: "anime", label: "动漫", prompt: "日式动画风格，干净线条，鲜明色彩，赛璐璐上色，动画截图质感"),
    RPImageStyle(key: "2d", label: "二次元", prompt: "二次元插画风格，精致五官，大眼睛，柔和渐变上色，萌系唯美"),
    RPImageStyle(key: "jp_illust", label: "日系插画", prompt: "日系轻小说插画风，细腻笔触，柔和光效，唯美氛围"),
    RPImageStyle(key: "guofeng", label: "国风古韵", prompt: "中国传统国风，工笔重彩，含蓄雅致，古典服饰与意境"),
    RPImageStyle(key: "ink", label: "水墨丹青", prompt: "中国水墨写意风格，墨色晕染，留白构图，淡雅宣纸质感"),
    RPImageStyle(key: "cyberpunk", label: "赛博朋克", prompt: "赛博朋克风格，霓虹灯，雨后街巷，高科技低生活，冷暖对比光"),
    RPImageStyle(key: "steampunk", label: "蒸汽朋克", prompt: "蒸汽朋克风格，黄铜机械，齿轮管道，复古工业质感"),
    RPImageStyle(key: "fantasy", label: "奇幻魔法", prompt: "奇幻魔法风格，发光符文，神秘生物，绚烂魔法光效"),
    RPImageStyle(key: "scifi", label: "科幻未来", prompt: "科幻未来风格，太空舱与全息界面，冷色调金属质感，宏大世界观"),
    RPImageStyle(key: "oil", label: "油画质感", prompt: "古典油画质感，厚涂笔触，丰富色彩层次，画布肌理"),
    RPImageStyle(key: "watercolor", label: "水彩手绘", prompt: "水彩手绘风，通透色彩，柔和晕染，纸张纹理"),
    RPImageStyle(key: "pixel", label: "像素艺术", prompt: "像素艺术风格，8-bit 与 16-bit 点阵，复古游戏画面"),
    RPImageStyle(key: "3d", label: "3D 渲染", prompt: "3D 渲染风格，柔和全局光照，精细材质，立体层次感"),
    RPImageStyle(key: "pixar", label: "皮克斯动画", prompt: "皮克斯 3D 动画风格，圆润造型，夸张表情，温暖明亮光影"),
    RPImageStyle(key: "cinematic", label: "电影质感", prompt: "电影画面质感，宽银幕构图，戏剧性布光，景深与胶片颗粒"),
    RPImageStyle(key: "gothic", label: "暗黑哥特", prompt: "暗黑哥特风格，深邃阴影，华丽暗色服饰，神秘压抑氛围"),
    RPImageStyle(key: "healing", label: "清新治愈", prompt: "清新治愈系，柔和马卡龙色调，明亮通透，温暖日常氛围"),
    RPImageStyle(key: "film", label: "复古胶片", prompt: "复古胶片摄影，轻微颗粒与漏光，怀旧色调，柔焦"),
    RPImageStyle(key: "makoto", label: "新海诚光影", prompt: "新海诚动画电影风格，极致天空云层与光斑，细腻青春氛围"),
    RPImageStyle(key: "concept", label: "厚涂概念图", prompt: "数字厚涂概念艺术，强烈光影对比，细节丰富，游戏原画质感"),
]

// MARK: - 酒馆生图模型与风格选择弹窗

struct RPImageGenSheet: View {
    let messageId: Int
    var onStart: (String, String, String, String) -> Void  // promptModel, imageModel, styleText, styleLabel

    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var promptModel = ""
    @State private var imageModel = ""
    @State private var styleKey = ""
    @State private var customStyle = ""

    private var styleText: String {
        var parts: [String] = []
        let picked = rpImageStyles.first { $0.key == styleKey }
        if let p = picked, !p.prompt.isEmpty { parts.append(p.prompt) }
        let extra = customStyle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !extra.isEmpty { parts.append(extra) }
        return parts.joined(separator: "；")
    }

    private var styleLabel: String {
        var parts: [String] = []
        let picked = rpImageStyles.first { $0.key == styleKey }
        if let p = picked, !p.key.isEmpty { parts.append(p.label) }
        let extra = customStyle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !extra.isEmpty { parts.append(extra) }
        return parts.joined(separator: " + ")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("先由「提示词模型」根据当前剧情自动撰写画面描述，再交给「生图模型」绘制插图并写入故事线。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Section("模型选择") {
                    Picker("提示词模型", selection: $promptModel) {
                        ForEach(state.chatOptions) { opt in
                            Text(opt.label).tag(opt.selection)
                        }
                    }
                    Picker("生图模型", selection: $imageModel) {
                        ForEach(state.imageOptions) { opt in
                            Text(opt.label).tag(opt.selection)
                        }
                    }
                }
                Section {
                    Text("生图风格（点选后自动加入提示词）")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 8)], spacing: 8) {
                        ForEach(rpImageStyles) { s in
                            Button {
                                styleKey = s.key
                            } label: {
                                Text(s.label)
                                    .font(.caption)
                                    .lineLimit(1)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 7)
                                    .frame(maxWidth: .infinity)
                                    .background(
                                        Capsule().fill(styleKey == s.key
                                                       ? AnyShapeStyle(Color.brandGradient)
                                                       : AnyShapeStyle(Color(.tertiarySystemFill)))
                                    )
                                    .foregroundStyle(styleKey == s.key ? .white : Color.primary)
                            }
                            .buttonStyle(PressableStyle(scale: 0.94))
                        }
                    }
                }
                Section {
                    TextField("自定义风格补充（可选，可与上方风格叠加）", text: $customStyle, axis: .vertical)
                        .lineLimit(1...4)
                }
                Section {
                    HStack {
                        Text("费用")
                        Spacer()
                        Text("提示词按 Token 计费 · 生图 \(state.site?.imageCost ?? 10) 钻石 / 张")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    HStack {
                        Text("当前余额")
                        Spacer()
                        Text(state.user?.diamondText ?? "-")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                if state.chatOptions.isEmpty || state.imageOptions.isEmpty {
                    Section {
                        Text("当前会员等级暂无可用的模型，请联系管理员或升级会员。")
                            .font(.footnote)
                            .foregroundStyle(.orange)
                    }
                }
            }
            .navigationTitle(messageId > 0 ? "按剧情配图" : "剧情生图")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("开始生图") {
                        dismiss()
                        onStart(promptModel, imageModel, styleText, styleLabel)
                    }
                    .disabled(promptModel.isEmpty || imageModel.isEmpty)
                }
            }
            .onAppear {
                if promptModel.isEmpty { promptModel = state.defaultChat }
                if imageModel.isEmpty { imageModel = state.defaultImage }
            }
        }
        .presentationDragIndicator(.visible)
    }
}
