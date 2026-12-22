import SwiftUI
import PhotosUI

struct ChatView: View {
    let conversationId: Int
    let initialModel: String
    let titleText: String

    @EnvironmentObject var state: AppState
    @StateObject private var model: ChatModel
    @State private var draft = ""
    @State private var showReasoning = false
    @State private var pickedItem: PhotosPickerItem?
    @State private var pendingImage: UIImage?

    init(conversationId: Int, model: String, title: String) {
        self.conversationId = conversationId
        self.initialModel = model
        self.titleText = title
        _model = StateObject(wrappedValue: ChatModel(id: conversationId, model: model, title: title))
    }

    var body: some View {
        VStack(spacing: 0) {
            messageList
            if model.isStreaming { statusBar }
            inputBar
        }
        .background(Theme.lightBackground(for: state.site))
        .navigationTitle(model.title)
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load() }
    }

    private var modelMenu: some View {
        Menu {
            Section("对话模型") {
                ForEach(state.chatOptions) { opt in
                    Button {
                        model.model = opt.selection
                    } label: {
                        if opt.selection == model.model {
                            Label(opt.label, systemImage: "checkmark")
                        } else {
                            Text(opt.label)
                        }
                    }
                }
            }
            Section {
                Button("刷新历史") { Task { await model.load() } }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "wand.and.stars")
                    .font(.system(size: 18))
                Text(AppConfig.modelLabel(model.model, from: state.site?.chatModels))
                    .font(.caption2.weight(.medium))
                    .lineLimit(1)
                    .frame(maxWidth: 92)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .bold))
            }
            .foregroundStyle(Color.brandSecondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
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
                            Text("🌸")
                                .font(.system(size: 44))
                            Text("说点什么开始对话吧～")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.top, 120)
                    }
                    ForEach(model.messages) { msg in
                        MessageBubble(message: msg,
                                      userAvatarURL: AppConfig.resolveAsset(state.user?.avatar),
                                      aiLogoURL: AppConfig.resolveAsset(state.site?.siteLogo))
                            .id(msg.id)
                    }
                    if model.isStreaming {
                        streamingBubble.id("streaming")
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

    private var streamingBubble: some View {
        HStack(alignment: .top, spacing: 8) {
            aiAvatar
            VStack(alignment: .leading, spacing: 8) {
                if !model.reasoning.isEmpty {
                    DisclosureGroup("思考过程", isExpanded: $showReasoning) {
                        Text(model.reasoning)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 4)
                    }
                    .font(.caption)
                    .padding(8)
                    .background(Color(.tertiarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                if model.streaming.isEmpty {
                    TypingIndicator()
                } else {
                    Text(model.streaming).textSelection(.enabled)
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
            Text("正在生成…").font(.caption).foregroundStyle(.secondary)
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

            if let img = pendingImage {
                HStack {
                    Image(uiImage: img)
                        .resizable().scaledToFill()
                        .frame(width: 56, height: 56)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .overlay(alignment: .topTrailing) {
                            Button { pendingImage = nil } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 18))
                                    .foregroundStyle(.white, .black.opacity(0.6))
                            }
                            .buttonStyle(PressableStyle(scale: 0.85))
                        }
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.top, 8)
            }

            HStack(alignment: .bottom, spacing: 10) {
                // 相册选图
                PhotosPicker(selection: $pickedItem, matching: .images) {
                    Image(systemName: "photo.on.rectangle.angled")
                        .font(.system(size: 22))
                        .foregroundStyle(Color.brandSecondary)
                        .frame(width: 36, height: 40)
                }
                .buttonStyle(PressableStyle(scale: 0.86))
                .disabled(model.isStreaming)
                .onChange(of: pickedItem) { item in
                    guard let item else { return }
                    Task {
                        if let data = try? await item.loadTransferable(type: Data.self),
                           let img = UIImage(data: data) {
                            pendingImage = img.downscaled(maxSide: 1280)
                        }
                        pickedItem = nil
                    }
                }

                // 模型选择（在图片按钮旁边）
                modelMenu

                TextField("发消息…", text: $draft, axis: .vertical)
                    .lineLimit(1...6)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(
                        Color(.secondarySystemBackground),
                        in: RoundedRectangle(cornerRadius: 20)
                    )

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
            Button {
                model.errorText = nil
                Task { await model.retry() }
            } label: {
                Text("重试")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Color.brandGradient, in: Capsule())
                    .foregroundStyle(.white)
            }
            .buttonStyle(PressableStyle(scale: 0.9))
            Button { model.errorText = nil } label: {
                Image(systemName: "xmark.circle.fill")
            }
            .buttonStyle(PressableStyle(scale: 0.85))
            .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    private var aiAvatar: some View {
        AvatarView(url: AppConfig.resolveAsset(state.site?.siteLogo), fallback: "🌸")
    }

    private var canSend: Bool {
        !model.isStreaming &&
        (!draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || pendingImage != nil)
    }

    private func send() {
        let text = draft
        let img = pendingImage?.jpegData(compressionQuality: 0.72)
        draft = ""
        pendingImage = nil
        Task { await model.send(text, imageData: img) }
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy) {
        withAnimation(.easeOut(duration: 0.18)) { proxy.scrollTo("bottom", anchor: .bottom) }
    }
}

// MARK: - 头像

struct AvatarView: View {
    let url: URL?
    var fallback: String = "🌸"
    var size: CGFloat = 28

    var body: some View {
        CachedAsyncImage(url: url, scale: 2) { image in
            image.resizable().scaledToFill()
        } placeholder: {
            Text(fallback).font(.system(size: size * 0.5))
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(.white.opacity(0.4), lineWidth: 1))
        .shadow(color: .black.opacity(0.08), radius: 2, y: 1)
    }
}

// MARK: - 打字中动画

struct TypingIndicator: View {
    var compact = false
    @State private var phase = 0

    var body: some View {
        HStack(spacing: compact ? 3 : 5) {
            ForEach(0..<3, id: \.self) { i in
                Circle()
                    .fill(Color.brandSecondary.opacity(0.8))
                    .frame(width: compact ? 5 : 7, height: compact ? 5 : 7)
                    .offset(y: phase == i ? -4 : 0)
            }
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 350_000_000)
                withAnimation(.easeInOut(duration: 0.3)) { phase = (phase + 1) % 3 }
            }
        }
    }
}

// MARK: - 气泡

struct MessageBubble: View {
    let message: ChatMessage
    var userAvatarURL: URL?
    var aiLogoURL: URL?
    @State private var viewerImage: URL?

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            if message.isUser { Spacer(minLength: 48) }
            if !message.isUser {
                AvatarView(url: aiLogoURL, fallback: "🌸")
            }
            VStack(alignment: message.isUser ? .trailing : .leading, spacing: 6) {
                if let img = AppConfig.resolveAsset(message.imageUrl) {
                    Button { viewerImage = img } label: {
                        CachedAsyncImage(url: img) { image in
                            image.resizable().scaledToFit()
                        } placeholder: {
                            RoundedRectangle(cornerRadius: 12)
                                .fill(Color.brandSecondary.opacity(0.12))
                                .frame(width: 200, height: 140)
                                .overlay(ProgressView())
                        }
                        .frame(maxWidth: 240)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(PressableStyle(scale: 0.97))
                }
                if let text = rendered {
                    text
                }
                if !metaText.isEmpty {
                    Text(metaText)
                        .font(.caption2)
                        .foregroundStyle(.quaternary)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(bubbleBackground)
            .clipShape(RoundedRectangle(cornerRadius: 18))
            if !message.isUser { Spacer(minLength: 48) }
            if message.isUser {
                AvatarView(url: userAvatarURL, fallback: "🙂")
            }
        }
        .fullScreenCover(item: $viewerImage) { url in
            ImageFullScreenViewer(url: url)
        }
    }

    @ViewBuilder private var bubbleBackground: some View {
        if message.isUser {
            RoundedRectangle(cornerRadius: 18)
                .fill(Color.brandGradient.opacity(0.85))
        } else {
            RoundedRectangle(cornerRadius: 18)
                .fill(Color(.secondarySystemBackground))
        }
    }

    private var rendered: Text? {
        guard let raw = message.content, !raw.isEmpty else { return nil }
        if let attr = try? AttributedString(
            markdown: raw,
            options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        ) {
            return Text(attr)
        }
        return Text(raw)
    }

    private var metaText: String {
        var bits: [String] = []
        if let ms = message.elapsedMs, ms > 0 { bits.append("\(ms / 1000)s") }
        if let t = message.tokens, t > 0 { bits.append("\(t) tok") }
        // 模型名只显示在助手消息上，用户气泡保持干净
        if !message.isUser, let m = message.model, !m.isEmpty { bits.append(m) }
        return bits.joined(separator: " · ")
    }
}

extension UIImage {
    /// 等比缩小到最长边 maxSide，用于上传前压缩
    func downscaled(maxSide: CGFloat) -> UIImage {
        let scale = min(1, maxSide / max(size.width, size.height))
        if scale >= 1 { return self }
        let newSize = CGSize(width: size.width * scale, height: size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: newSize)
        return renderer.image { _ in draw(in: CGRect(origin: .zero, size: newSize)) }
    }
}

extension URL: Identifiable {
    public var id: String { absoluteString }
}
