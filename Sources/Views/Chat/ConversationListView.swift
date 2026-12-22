import SwiftUI

struct ConversationListView: View {
    @EnvironmentObject var state: AppState
    @State private var items: [Conversation] = []
    @State private var loading = false
    @State private var errorText: String?
    @State private var path: [Int] = []
    @State private var creating = false

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if loading && items.isEmpty {
                    ProgressView("加载会话…").frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if items.isEmpty {
                    emptyState
                } else {
                    List {
                        ForEach(items) { item in
                            NavigationLink(value: item.id) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(item.displayTitle).lineLimit(1)
                                    HStack(spacing: 8) {
                                        Text(item.timeText).font(.caption2).foregroundStyle(.tertiary)
                                        if (item.generating ?? 0) > 0 {
                                            Label("生成中", systemImage: "hammer")
                                                .font(.caption2).foregroundStyle(.orange)
                                        }
                                        if let m = item.model, !m.isEmpty {
                                            Text(AppConfig.modelLabel(m, from: state.site?.chatModels))
                                                .font(.caption2).foregroundStyle(.quaternary)
                                                .lineLimit(1)
                                        }
                                    }
                                }
                            }
                        }
                        .onDelete(perform: delete)
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .navigationTitle("对话")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        path = []
                        Task { await load() }
                    } label: { Image(systemName: "arrow.clockwise") }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(action: create) {
                        if creating { ProgressView() } else { Image(systemName: "square.and.pencil") }
                    }
                    .disabled(creating)
                }
            }
            .navigationDestination(for: Int.self) { id in
                let c = items.first(where: { $0.id == id })
                ChatView(conversationId: id,
                         model: c?.model ?? state.defaultChat,
                         title: c?.displayTitle ?? "对话")
            }
            .refreshable { await load() }
            .task { if items.isEmpty { await load() } }
            .overlay {
                if let e = errorText, !items.isEmpty {
                    VStack {
                        Text(e).font(.caption)
                            .padding(10)
                            .background(.thinMaterial, in: Capsule())
                        Spacer()
                    }
                    .padding(.top, 8)
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "bubble.left")
                .font(.system(size: 42))
                .foregroundStyle(.tertiary)
            Text("还没有对话").font(.headline)
            Text("点右上角开始新对话").font(.footnote).foregroundStyle(.secondary)
            Button("新建对话", action: create).buttonStyle(.borderedProminent)
            if let e = errorText {
                Text(e).font(.caption).foregroundStyle(.orange)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            items = try await APIClient.shared.conversations(mode: "chat")
            errorText = nil
        } catch {
            errorText = (error as? APIError)?.message ?? "加载失败"
        }
    }

    private func create() {
        creating = true
        Task {
            defer { creating = false }
            do {
                let id = try await APIClient.shared.createConversation(mode: "chat", title: "新对话")
                guard id > 0 else { errorText = "创建失败，请重试"; return }
                await load()
                path.append(id)
            } catch {
                errorText = (error as? APIError)?.message ?? "创建失败"
            }
        }
    }

    private func delete(at offsets: IndexSet) {
        let ids = offsets.map { items[$0].id }
        items.remove(atOffsets: offsets)
        Task {
            for id in ids { try? await APIClient.shared.deleteConversation(id) }
        }
    }
}
