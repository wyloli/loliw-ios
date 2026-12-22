import SwiftUI

struct ChatView: View {
    let conversationId: Int
    let initialModel: String
    let titleText: String

    @EnvironmentObject var state: AppState
    @StateObject private var model: ChatModel
    @State private var draft = ""
    @State private var showReasoning = false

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
            Divider()
            inputBar
        }
        .background(Color(.systemBackground))
        .navigationTitle(model.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) { modelMenu }
        }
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
            Image(systemName: "wand.and.stars")
        }
    }

    // MARK: - 消息列表

    private var messageList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 14) {
                    if model.messages.isEmpty && !model.isStreaming {
                        VStack(spacing: 10) {
                            Image(systemName: "text.bubble")
                                .font(.system(size: 38)).foregroundStyle(.tertiary)
                            Text("说点什么开始对话").font(.footnote).foregroundStyle(.secondary)
                        }
                        .padding(.top, 120)
                    }
                    ForEach(model.messages) { msg in
                        MessageBubble(message: msg).id(msg.id)
                    }
                    if model.isStreaming {
                        streamingBubble.id("streaming")
                    }
                    Color.clear.frame(height: 6).id("bottom")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: model.messages.count) { _ in scrollToBottom(proxy) }
            .onChange(of: model.streaming) { _ in scrollToBottom(proxy) }
        }
    }

    private var streamingBubble: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !model.reasoning.isEmpty {
                DisclosureGroup("思考过程", isExpanded: $showReasoning) {
                    Text(model.reasoning)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 4)
                }
                .padding(8)
                .background(Color(.tertiarySystemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            if model.streaming.isEmpty {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("思考中…").font(.footnote).foregroundStyle(.secondary)
                }
            } else {
                Text(model.streaming).textSelection(.enabled)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private var statusBar: some View {
        HStack {
            ProgressView().controlSize(.small)
            Text("正在生成…").font(.caption).foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(Color(.secondarySystemBackground))
    }

    // MARK: - 输入栏

    private var inputBar: some View {
        VStack(spacing: 0) {
            if let e = model.errorText { errorBanner(e) }
            HStack(alignment: .bottom, spacing: 10) {
                TextField("发消息…", text: $draft, axis: .vertical)
                    .lineLimit(1...6)
                    .padding(10)
                    .background(Color(.secondarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 18))

                Button(action: send) {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 30))
                        .foregroundStyle(canSend ? Color.accentColor : Color.gray.opacity(0.4))
                }
                .disabled(!canSend)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .background(Color(.systemBackground))
    }

    private func errorBanner(_ text: String) -> some View {
        VStack(spacing: 0) {
            Divider()
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                Text(text).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button { model.errorText = nil } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
    }

    private var canSend: Bool {
        !model.isStreaming && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func send() {
        let text = draft
        draft = ""
        Task { await model.send(text) }
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy) {
        withAnimation(.easeOut(duration: 0.18)) { proxy.scrollTo("bottom", anchor: .bottom) }
    }
}

// MARK: - 气泡

struct MessageBubble: View {
    let message: ChatMessage

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            if message.isUser { Spacer(minLength: 56) }
            VStack(alignment: message.isUser ? .trailing : .leading, spacing: 6) {
                if let img = AppConfig.resolveAsset(message.imageUrl) {
                    AsyncImage(url: img) { image in
                        image.resizable().scaledToFit()
                    } placeholder: {
                        ProgressView().frame(height: 160).frame(maxWidth: 240)
                    }
                    .frame(maxWidth: 240)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                if let text = rendered {
                    text
                }
                metaRow
            }
            .padding(12)
            .background(message.isUser ? Color.accentColor.opacity(0.16) : Color(.secondarySystemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 14))
            if !message.isUser { Spacer(minLength: 56) }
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
        if let m = message.model, !m.isEmpty { bits.append(m) }
        return bits.joined(separator: " · ")
    }

    @ViewBuilder private var metaRow: some View {
        if !metaText.isEmpty {
            Text(metaText)
                .font(.caption2)
                .foregroundStyle(.quaternary)
        }
    }
}
