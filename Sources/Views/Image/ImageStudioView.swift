import SwiftUI

/// 生图页：创建任务 -> SSE 实时进度 -> 断连自动转轮询
struct ImageStudioView: View {
    @EnvironmentObject var state: AppState
    @StateObject private var runner = ImageTaskRunner()

    @State private var prompt = ""
    @State private var count = 1
    @State private var size = "1024x1024"
    @State private var modelSel = ""
    @State private var promptExtend = true
    @State private var showTasks = false
    @State private var viewerIndex: Int?

    private let sizes: [(String, String, String)] = [
        ("1024x1024", "方形", "square"),
        ("1024x1536", "竖版", "rectangle.portrait"),
        ("1536x1024", "横版", "rectangle.landscape"),
        ("768x1024", "手机壁纸", "rectangle.portrait"),
        ("1024x768", "风景", "rectangle.landscape"),
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    // 提示词卡片
                    VStack(alignment: .leading, spacing: 10) {
                        Label("描述你想生成的画面", systemImage: "paintbrush.pointed.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.brandSecondary)

                        TextField("例：星空下的少女，动漫风格，樱花飘落…",
                                  text: $prompt, axis: .vertical)
                            .lineLimit(4...9)
                            .padding(12)
                            .background(Color(.secondarySystemBackground),
                                        in: RoundedRectangle(cornerRadius: 14))

                        Toggle("提示词智能扩写", isOn: $promptExtend)
                            .font(.footnote)
                    }
                    .padding(16)
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 20))

                    // 尺寸选择（胶囊芯片）
                    VStack(alignment: .leading, spacing: 10) {
                        Text("画面比例").font(.subheadline.weight(.semibold))
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(sizes, id: \.0) { item in
                                    Button {
                                        size = item.0
                                    } label: {
                                        VStack(spacing: 4) {
                                            Image(systemName: item.2)
                                                .font(.system(size: 16))
                                            Text(item.1).font(.caption2)
                                            Text(item.0).font(.caption2).opacity(0.6)
                                        }
                                        .padding(.horizontal, 14).padding(.vertical, 8)
                                        .background(
                                            RoundedRectangle(cornerRadius: 14)
                                                .fill(size == item.0 ? AnyShapeStyle(Color.brandGradient) : AnyShapeStyle(Color(.secondarySystemBackground)))
                                        )
                                        .foregroundStyle(size == item.0 ? .white : .primary)
                                    }
                                    .buttonStyle(PressableStyle(scale: 0.92))
                                }
                            }
                        }
                    }
                    .padding(16)
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 20))

                    // 模型与数量
                    VStack(spacing: 12) {
                        Picker("模型", selection: $modelSel) {
                            Text("默认模型").tag("")
                            ForEach(state.imageOptions) { opt in
                                Text(opt.label).tag(opt.selection)
                            }
                        }
                        .font(.footnote)

                        HStack(spacing: 10) {
                            ForEach(1...max(1, min(4, state.site?.imageMaxCount ?? 4)), id: \.self) { n in
                                Button {
                                    count = n
                                } label: {
                                    Text("\(n)")
                                        .font(.subheadline.weight(.semibold))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 8)
                                        .background(
                                            RoundedRectangle(cornerRadius: 10)
                                                .fill(count == n ? AnyShapeStyle(Color.brandGradient) : AnyShapeStyle(Color(.tertiarySystemBackground)))
                                        )
                                        .foregroundStyle(count == n ? .white : .primary)
                                }
                                .buttonStyle(PressableStyle(scale: 0.9))
                            }
                        }
                        Text("生成 \(count) 张 · 预计消耗 \(String(format: "%.2f", Double((state.site?.imageCost ?? 0) * count))) 钻石 · 余额 \(state.user?.diamondText ?? "-")")
                            .font(.caption2).foregroundStyle(.secondary)

                        Button(action: start) {
                            HStack {
                                if runner.busy { ProgressView().tint(.white) }
                                Text(runner.busy ? "生成中…" : "✨ 开始生成")
                                    .fontWeight(.semibold)
                            }
                        }
                        .buttonStyle(GradientButtonStyle(disabled: runner.busy))
                        .disabled(runner.busy || prompt.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    .padding(16)
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 20))

                    // 生成进度
                    if let task = runner.task, task.isPending {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                ProgressView().controlSize(.small)
                                Text(task.status == "waiting" ? "排队等待中…" : "正在生成…")
                                    .font(.subheadline.weight(.medium))
                                Spacer()
                                Text(task.progressText)
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(Color.brandSecondary)
                            }
                            ProgressView(value: Double(task.doneCount ?? 0),
                                         total: Double(max(1, task.total ?? 1)))
                                .tint(Color.brandGradient)
                            Text("关闭页面或断网不影响生成，服务端会继续跑完")
                                .font(.caption2).foregroundStyle(.tertiary)
                        }
                        .padding(14)
                        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
                    }

                    // 结果
                    if let task = runner.task {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("本次任务 \(task.progressText)")
                                    .font(.subheadline.weight(.semibold))
                                if task.isPending { ProgressView().controlSize(.small) }
                                Spacer()
                                Text(task.status ?? "")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            ForEach(Array((task.images ?? []).enumerated()), id: \.element.id) { i, img in
                                GeneratedImageView(url: AppConfig.resolveAsset(img.imageUrl)) {
                                    viewerIndex = i
                                } onRegenerate: {
                                    regenerate()
                                }
                            }
                        }
                        .padding(16)
                        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 20))
                    }

                    if let err = runner.errorText {
                        Text(err)
                            .font(.footnote).foregroundStyle(.orange)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
                    }

                    Button {
                        showTasks = true
                    } label: {
                        Label("查看我的生图任务", systemImage: "clock.arrow.circlepath")
                            .font(.footnote.weight(.medium))
                    }
                    .buttonStyle(PressableStyle(scale: 0.95))

                    Text("关闭页面或断网不影响生成，服务端会继续跑完，回来在「我的任务」里看结果。")
                        .font(.caption2).foregroundStyle(.tertiary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(16)
            }
            .background(Theme.lightBackground(for: state.site))
            .navigationTitle("生图")
            .task {
                if modelSel.isEmpty {
                    promptExtend = state.site?.promptExtend ?? true
                }
            }
            .sheet(isPresented: $showTasks) { ImageTaskListView(runner: runner) }
            .fullScreenCover(isPresented: Binding(
                get: { viewerIndex != nil },
                set: { if !$0 { viewerIndex = nil } }
            )) {
                if let idx = viewerIndex, let task = runner.task {
                    ImagePagerViewer(
                        items: (task.images ?? []).compactMap { img in
                            guard let url = AppConfig.resolveAsset(img.imageUrl) else { return nil }
                            return ImagePagerViewer.Item(id: "task-\(img.id)", url: url,
                                                         caption: task.prompt,
                                                         meta: "\(task.model ?? "") · \(task.size ?? "")")
                        },
                        index: Binding(get: { min(idx, max(0, (task.images ?? []).count - 1)) },
                                       set: { viewerIndex = $0 })
                    )
                }
            }
            .onDisappear { runner.pause() }
        }
    }

    private func start() {
        let sel = modelSel.isEmpty ? state.defaultImage : modelSel
        guard !sel.isEmpty else { runner.errorText = "还没有可用的生图模型，请先在后台配置"; return }
        Task {
            await runner.create(conversationId: 0, prompt: prompt, count: count,
                                size: size, model: sel, promptExtend: promptExtend)
            await state.refreshMe()
        }
    }

    /// 用当前参数重新生成一轮
    private func regenerate() {
        let sel = modelSel.isEmpty ? state.defaultImage : modelSel
        Task {
            await runner.create(conversationId: 0, prompt: prompt, count: count,
                                size: size, model: sel, promptExtend: promptExtend)
            await state.refreshMe()
        }
    }
}

/// 单张生成结果：点击放大 + 再次生成 + 可保存到相册
struct GeneratedImageView: View {
    let url: URL?
    var onTap: (() -> Void)? = nil
    var onRegenerate: (() -> Void)? = nil
    @State private var saved = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button(action: { onTap?() }) {
                CachedAsyncImage(url: url) { image in
                    image.resizable().scaledToFit()
                } placeholder: {
                    RoundedRectangle(cornerRadius: 14)
                        .fill(Color.brandSecondary.opacity(0.10))
                        .frame(maxWidth: .infinity, minHeight: 180)
                        .overlay(ProgressView())
                }
            }
            .buttonStyle(PressableStyle(scale: 0.98))
            HStack {
                Spacer()
                if let onRegenerate {
                    Button {
                        onRegenerate()
                    } label: {
                        Label("再次生成", systemImage: "arrow.2.squarepath")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                Button {
                    saveToPhotos()
                } label: {
                    Label(saved ? "已保存" : "存相册", systemImage: saved ? "checkmark.circle" : "square.and.arrow.down")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
    }

    private func saveToPhotos() {
        guard let url = url else { return }
        Task {
            if let img = await ImageCache.shared.image(for: url) {
                UIImageWriteToSavedPhotosAlbum(img, nil, nil, nil)
                saved = true
            }
        }
    }
}

@MainActor
final class ImageTaskRunner: ObservableObject {
    @Published var task: ImageTask?
    @Published var busy = false
    @Published var errorText: String?

    private var streamTask: Task<Void, Never>?

    func create(conversationId: Int, prompt: String, count: Int, size: String,
                model: String, promptExtend: Bool) async {
        busy = true
        errorText = nil
        do {
            let t = try await APIClient.shared.createImageTask(
                conversationId: conversationId, prompt: prompt, count: count,
                size: size, model: model, promptExtend: promptExtend)
            task = t
            await run(t.id)
        } catch {
            errorText = (error as? APIError)?.message ?? "创建任务失败"
            busy = false
        }
    }

    /// 消费 image_task_run 的 SSE 进度；busy / 中断则退回轮询
    func run(_ id: Int) async {
        busy = true
        errorText = nil
        streamTask?.cancel()
        streamTask = nil
        var needPoll = false
        do {
            for try await frame in APIClient.shared.imageTaskRun(id) {
                if let e = frame.errorMessage { errorText = e; break }
                if let t = frame.imageTask { task = t }
                if let d = frame.diamonds { AppState.shared.updateBalance(d) }
                if frame.event == "busy" { needPoll = true; break }
                if frame.event == "done" { needPoll = false; break }
            }
        } catch {
            errorText = (error as? APIError)?.message
            needPoll = true
        }
        if needPoll { await poll(id) }
        busy = false
    }

    func poll(_ id: Int) async {
        for _ in 0..<120 {
            guard let t = try? await APIClient.shared.imageTaskStatus(id) else { break }
            task = t
            if !t.isPending { break }
            try? await Task.sleep(nanoseconds: 2_000_000_000)
        }
    }

    func pause() {
        streamTask?.cancel()
        streamTask = nil
    }
}

struct ImageTaskListView: View {
    @ObservedObject var runner: ImageTaskRunner
    @State private var items: [ImageTask] = []

    var body: some View {
        NavigationStack {
            Group {
                if items.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "photo.stack").font(.system(size: 38)).foregroundStyle(.tertiary)
                        Text("还没有生图任务").font(.footnote).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List(items) { t in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(t.progressText).fontWeight(.semibold)
                                Text(t.status ?? "").font(.caption).foregroundStyle(.secondary)
                                Spacer()
                                Text(Conversation.dateFormatter
                                    .string(from: Date(timeIntervalSince1970: TimeInterval(t.createdAt ?? 0))))
                                    .font(.caption2).foregroundStyle(.tertiary)
                            }
                            Text(t.prompt ?? "").font(.caption).lineLimit(2)
                            LazyHGrid(rows: [GridItem(.flexible())], spacing: 6) {
                                ForEach(t.images ?? []) { img in
                                    CachedAsyncImage(url: AppConfig.resolveAsset(img.imageUrl)) { im in
                                        im.resizable().scaledToFill()
                                    } placeholder: { Color.gray.opacity(0.15) }
                                    .frame(width: 72, height: 72)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                                }
                            }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { Task { await runner.run(t.id) } }
                    }
                }
            }
            .navigationTitle("我的生图任务")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarLeading) {
                    Button { Task { await load() } } label: { Image(systemName: "arrow.clockwise") }
                }
            }
            .task { await load() }
            .onAppear { Task { await load() } }
            .refreshable { await load() }
        }
    }

    @Environment(\.dismiss) private var dismiss

    private func load() async {
        items = (try? await APIClient.shared.imageTasks()) ?? []
    }
}
