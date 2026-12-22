import SwiftUI

/// 画廊：缓存网格 + 大图查看 + 删除
struct GalleryView: View {
    @EnvironmentObject var state: AppState
    @State private var items: [GalleryItem] = []
    @State private var loading = false
    @State private var errorText: String?
    @State private var viewerIndex: Int?
    @State private var deletingId: Int?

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
                                GalleryCard(item: item, deleting: deletingId == item.id)
                                    .onTapGesture { viewerIndex = i }
                                    .contextMenu {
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
            .refreshable { await load() }
            .task { if items.isEmpty { await load() } }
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
                                onDelete: { delete(item) })
                        },
                        index: Binding(get: { min(idx, max(0, items.count - 1)) },
                                       set: { viewerIndex = $0 })
                    )
                }
            }
        }
    }

    private func dateText(_ item: GalleryItem) -> String {
        Conversation.dateFormatter.string(from: Date(timeIntervalSince1970: TimeInterval(item.createdAt ?? 0)))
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
            deletingId = nil
        }
    }
}

// MARK: - 卡片

struct GalleryCard: View {
    let item: GalleryItem
    var deleting: Bool = false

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
                if deleting {
                    ProgressView().padding(8)
                }
            }

            Text(item.prompt ?? "")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
    }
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
