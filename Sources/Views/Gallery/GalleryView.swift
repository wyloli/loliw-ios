import SwiftUI

/// 画廊：缓存网格 + 翻页查看 + 单张/批量删除 + 再次生成
struct GalleryView: View {
    @EnvironmentObject var state: AppState
    @State private var items: [GalleryItem] = []
    @State private var loading = false
    @State private var errorText: String?
    @State private var viewerIndex: Int?
    @State private var deletingId: Int?

    // 多选模式
    @State private var selectionMode = false
    @State private var selected: Set<Int> = []
    @State private var batchDeleting = false
    @State private var showBatchConfirm = false

    // 再次生成
    @State private var regenNotice: String?
    @State private var regenWorking = false

    private let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    var body: some View {
        NavigationStack {
            Group {
                if loading && items.isEmpty {
                    ProgressView("加载画廊…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if items.isEmpty {
                    VStack(spacing: 12) {
                        Text("🖼️").font(.system(size: 44))
                        Text("还没有生成记录")
                            .font(.footnote).foregroundStyle(.secondary)
                        if let e = errorText {
                            Text(e).font(.caption).foregroundStyle(.orange)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 10) {
                            ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                                GalleryCard(item: item, deleting: deletingId == item.id,
                                            selectionMode: selectionMode,
                                            isSelected: selected.contains(item.id))
                                    .onTapGesture { tapCard(item) }
                                    .contextMenu {
                                        Button {
                                            selectionMode = true
                                            selected.insert(item.id)
                                        } label: {
                                            Label("多选删除", systemImage: "checkmark.circle")
                                        }
                                        Button(role: .destructive) {
                                            delete(item)
                                        } label: {
                                            Label("删除", systemImage: "trash")
                                        }
                                    }
                            }
                        }
                        .padding(12)
                    }
                }
            }
            .background(Theme.lightBackground(for: state.site))
            .navigationTitle("画廊")
            .toolbar {
                if !items.isEmpty {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button {
                            selectionMode.toggle()
                            selected.removeAll()
                        } label: {
                            Text(selectionMode ? "取消" : "选择")
                        }
                    }
                }
            }
            .safeAreaInset(edge: .bottom) { batchBar }
            .refreshable { await load() }
            .task { await load() }
            .onAppear { Task { await load() } }
            .fullScreenCover(isPresented: Binding(
                get: { viewerIndex != nil },
                set: { if !$0 { viewerIndex = nil } }
            )) {
                if let idx = viewerIndex {
                    ImagePagerViewer(
                        items: items.map { item in
                            ImagePagerViewer.Item(
                                id: "gallery-\(item.id)",
                                url: AppConfig.resolveAsset(item.imageUrl) ?? URL(string: "about:blank")!,
                                caption: item.prompt,
                                meta: "\(item.model ?? "") · \(dateText(item))",
                                onDelete: { delete(item) },
                                onRegenerate: { regenerate(item) })
                        },
                        index: Binding(get: { min(idx, max(0, items.count - 1)) },
                                       set: { viewerIndex = $0 })
                    )
                }
            }
            .confirmationDialog("确定删除选中的 \(selected.count) 张图片？",
                                isPresented: $showBatchConfirm,
                                titleVisibility: .visible) {
                Button("删除 \(selected.count) 张", role: .destructive) { batchDelete() }
                Button("取消", role: .cancel) {}
            }
            .alert(regenNotice ?? "", isPresented: Binding(
                get: { regenNotice != nil },
                set: { if !$0 { regenNotice = nil } }
            )) {
                Button("好的", role: .cancel) {}
            }
        }
    }

    // MARK: - 批量操作栏

    @ViewBuilder private var batchBar: some View {
        if selectionMode {
            HStack(spacing: 14) {
                Button {
                    if selected.count == items.count {
                        selected.removeAll()
                    } else {
                        selected = Set(items.map { $0.id })
                    }
                } label: {
                    Label(selected.count == items.count ? "全不选" : "全选",
                          systemImage: selected.count == items.count ? "circle" : "checkmark.circle.fill")
                        .font(.footnote.weight(.medium))
                }
                .buttonStyle(PressableStyle(scale: 0.92))

                Spacer()

                Text("已选 \(selected.count) 张")
                    .font(.footnote).foregroundStyle(.secondary)

                Button(role: .destructive) {
                    guard !selected.isEmpty else { return }
                    showBatchConfirm = true
                } label: {
                    Label("删除", systemImage: "trash")
                        .font(.footnote.weight(.semibold))
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(Color.red.opacity(0.12), in: Capsule())
                }
                .buttonStyle(PressableStyle(scale: 0.92))
                .disabled(selected.isEmpty || batchDeleting)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.thinMaterial)
        }
    }

    // MARK: - 交互

    private func tapCard(_ item: GalleryItem) {
        if selectionMode {
            if selected.contains(item.id) { selected.remove(item.id) }
            else { selected.insert(item.id) }
        } else if let idx = items.firstIndex(where: { $0.id == item.id }) {
            viewerIndex = idx
        }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            items = try await APIClient.shared.gallery()
            errorText = nil
        } catch {
            errorText = (error as? APIError)?.message ?? "加载失败"
        }
    }

    private func delete(_ item: GalleryItem) {
        deletingId = item.id
        Task {
            try? await APIClient.shared.galleryDelete(item.id)
            items.removeAll { $0.id == item.id }
            selected.remove(item.id)
            deletingId = nil
        }
    }

    private func batchDelete() {
        batchDeleting = true
        let ids = Array(selected)
        Task {
            try? await APIClient.shared.galleryDeleteMany(ids)
            items.removeAll { ids.contains($0.id) }
            selected.removeAll()
            batchDeleting = false
            selectionMode = false
        }
    }

    /// 用原提示词重新生成一张
    private func regenerate(_ item: GalleryItem) {
        guard !regenWorking else { return }
        regenWorking = true
        Task {
            defer { regenWorking = false }
            do {
                _ = try await APIClient.shared.createImageTask(
                    conversationId: 0,
                    prompt: item.prompt ?? "",
                    count: 1,
                    size: "1024x1024",
                    model: state.defaultImage,
                    promptExtend: state.site?.promptExtend ?? true)
                regenNotice = "已加入生成队列，完成后可在画廊查看"
            } catch {
                regenNotice = (error as? APIError)?.message ?? "创建任务失败"
            }
        }
    }

    private func dateText(_ item: GalleryItem) -> String {
        Conversation.dateFormatter.string(from: Date(timeIntervalSince1970: TimeInterval(item.createdAt ?? 0)))
    }
}

// MARK: - 卡片

struct GalleryCard: View {
    let item: GalleryItem
    var deleting: Bool = false
    var selectionMode: Bool = false
    var isSelected: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            CachedAsyncImage(url: AppConfig.resolveAsset(item.imageUrl)) { img in
                // GeometryReader 强制锁定尺寸，横版/竖版图都不会溢出格子
                GeometryReader { geo in
                    img.resizable().scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                }
            } placeholder: {
                ZStack {
                    RoundedRectangle(cornerRadius: 14)
                        .fill(Color.brandSecondary.opacity(0.10))
                    ProgressView()
                }
                .frame(height: 150)
            }
            .frame(height: 150)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(alignment: .topTrailing) {
                if deleting || batchBusy {
                    ProgressView().padding(8)
                } else if selectionMode {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 22))
                        .foregroundStyle(isSelected ? Color.brandPrimary : .white)
                        .shadow(color: .black.opacity(0.4), radius: 2)
                        .padding(8)
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(isSelected ? Color.brandPrimary : .clear, lineWidth: 2.5)
            )

            Text(item.prompt ?? "")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
    }

    private var batchBusy: Bool { false }
}

// MARK: - 大图查看

struct GalleryViewer: View {
    let item: GalleryItem
    var onDelete: (GalleryItem) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var showPrompt = true

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            CachedAsyncImage(url: AppConfig.resolveAsset(item.imageUrl)) { image in
                image.resizable().scaledToFit()
            } placeholder: {
                ProgressView().tint(.white)
            }

            VStack {
                Spacer()
                if showPrompt {
                    VStack(spacing: 8) {
                        Text(item.prompt ?? "")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.9))
                            .frame(maxWidth: .infinity, alignment: .leading)
                        HStack {
                            Text("\(item.model ?? "") · \(dateText)")
                                .font(.caption2)
                                .foregroundStyle(.white.opacity(0.5))
                            Spacer()
                            Button {
                                delete()
                            } label: {
                                Label("删除", systemImage: "trash")
                                    .font(.caption)
                                    .foregroundStyle(.white)
                            }
                            .buttonStyle(PressableStyle(scale: 0.9))
                        }
                    }
                    .padding(14)
                    .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 16))
                    .padding(16)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
        .overlay(alignment: .topTrailing) {
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .buttonStyle(PressableStyle(scale: 0.88))
            .padding(.trailing, 16)
            .padding(.top, 60)
        }
        .onTapGesture { withAnimation { showPrompt.toggle() } }
    }

    private var dateText: String {
        Conversation.dateFormatter.string(from: Date(timeIntervalSince1970: TimeInterval(item.createdAt ?? 0)))
    }

    private func delete() {
        Task {
            try? await APIClient.shared.galleryDelete(item.id)
            onDelete(item)
            dismiss()
        }
    }
}
