import SwiftUI

/// 对话 Tab：直接进入聊天界面（自动续接最近会话或新建），历史记录收在抽屉里
struct ConversationListView: View {
    @EnvironmentObject var state: AppState
    @State private var currentConv: Conversation?
    @State private var loading = true
    @State private var showHistory = false
    @State private var chatKey = 0
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            Group {
                if loading {
                    ProgressView("准备对话…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let conv = currentConv {
                    ChatView(conversationId: conv.id,
                             model: conv.model ?? state.defaultChat,
                             title: conv.displayTitle)
                        .id(chatKey)
                } else {
                    emptyState
                }
            }
            .navigationTitle("对话")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    HStack(spacing: 14) {
                        Button { showHistory = true } label: {
                            Image(systemName: "clock.arrow.circlepath")
                        }
                        Button { newConversation() } label: {
                            Image(systemName: "square.and.pencil")
                        }
                    }
                }
            }
            .sheet(isPresented: $showHistory) {
                HistorySheet(currentId: currentConv?.id) { conv in
                    currentConv = conv
                    chatKey += 1
                } onCreate: {
                    newConversation()
                }
            }
            .task { await bootstrap() }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "bubble.left")
                .font(.system(size: 42))
                .foregroundStyle(.tertiary)
            Text(errorText ?? "还没有对话")
                .font(.footnote).foregroundStyle(.secondary)
            Button("开始新对话") { newConversation() }
                .buttonStyle(GradientButtonStyle())
                .padding(.horizontal, 40)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - 数据

    /// 直接续接最近一个会话；没有就建一个新的
    private func bootstrap() async {
        loading = true
        defer { loading = false }
        do {
            let items = try await APIClient.shared.conversations(mode: "chat")
            currentConv = items.first
        } catch {
            errorText = (error as? APIError)?.message ?? "加载失败"
        }
    }

    private func newConversation() {
        Task {
            do {
                let id = try await APIClient.shared.createConversation(mode: "chat", title: "新对话")
                guard id > 0 else { return }
                currentConv = Conversation(id: id, title: "新对话", mode: "chat",
                                           model: state.defaultChat,
                                           createdAt: Int(Date().timeIntervalSince1970),
                                           updatedAt: Int(Date().timeIntervalSince1970))
                chatKey += 1
                showHistory = false
            } catch {
                errorText = (error as? APIError)?.message ?? "创建失败"
            }
        }
    }
}

// MARK: - 历史会话抽屉

struct HistorySheet: View {
    let currentId: Int?
    var onSelect: (Conversation) -> Void
    var onCreate: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var items: [Conversation] = []
    @State private var loading = true

    var body: some View {
        NavigationStack {
            Group {
                if loading {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if items.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.system(size: 38)).foregroundStyle(.tertiary)
                        Text("还没有历史对话").font(.footnote).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List {
                        ForEach(items) { conv in
                            Button {
                                dismiss()
                                onSelect(conv)
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(conv.displayTitle).lineLimit(1)
                                            .foregroundStyle(.primary)
                                        HStack(spacing: 8) {
                                            Text(conv.timeText).font(.caption2).foregroundStyle(.tertiary)
                                            if let m = conv.model, !m.isEmpty {
                                                Text(AppConfig.modelLabel(m, from: AppState.shared.site?.chatModels))
                                                    .font(.caption2).foregroundStyle(.quaternary)
                                                    .lineLimit(1)
                                            }
                                        }
                                    }
                                    Spacer()
                                    if conv.id == currentId {
                                        Image(systemName: "checkmark")
                                            .font(.caption).foregroundStyle(Color.brandPrimary)
                                    }
                                }
                            }
                        }
                        .onDelete(perform: delete)
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .navigationTitle("历史对话")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        dismiss()
                        onCreate()
                    } label: {
                        Image(systemName: "square.and.pencil")
                    }
                }
            }
            .task {
                items = (try? await APIClient.shared.conversations(mode: "chat")) ?? []
                loading = false
            }
        }
        .presentationDragIndicator(.visible)
    }

    private func delete(at offsets: IndexSet) {
        let ids = offsets.map { items[$0].id }
        items.remove(atOffsets: offsets)
        Task {
            for id in ids { try? await APIClient.shared.deleteConversation(id) }
        }
    }
}
