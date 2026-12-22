import SwiftUI
import UIKit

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

    private let sizes = ["1024x1024", "1024x1536", "1536x1024", "768x1024", "1024x768"]

    var body: some View {
        NavigationStack {
            Form {
                Section("提示词") {
                    TextField("描述你想生成的画面…", text: $prompt, axis: .vertical)
                        .lineLimit(3...8)
                }

                Section("参数") {
                    Picker("模型", selection: $modelSel) {
                        Text("默认模型").tag("")
                        ForEach(state.imageOptions) { opt in
                            Text(opt.label).tag(opt.selection)
                        }
                    }
                    Picker("尺寸", selection: $size) {
                        ForEach(sizes, id: \.self) { Text($0).tag($0) }
                    }
                    Stepper(value: $count, in: 1...max(1, state.site?.imageMaxCount ?? 4)) {
                        Text("数量：\(count) 张")
                    }
                    Toggle("提示词智能扩写", isOn: $promptExtend)

                    HStack {
                        Text("预计消耗")
                        Spacer()
                        Text("\(String(format: "%.2f", Double((state.site?.imageCost ?? 0) * count))) 钻石")
                            .foregroundStyle(.secondary)
                    }
                    HStack {
                        Text("当前余额")
                        Spacer()
                        Text(state.user?.diamondText ?? "-")
                            .foregroundStyle(.secondary)
                    }
                }

                Section {
                    Button(action: start) {
                        HStack {
                            if runner.busy { ProgressView().tint(.white) }
                            Text(runner.busy ? "生成中…" : "开始生成").fontWeight(.semibold)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(runner.busy || prompt.trimmingCharacters(in: .whitespaces).isEmpty)

                    if let err = runner.errorText {
                        Text(err).font(.footnote).foregroundStyle(.orange)
                    }
                } footer: {
                    Text("关闭页面或断网不影响生成，服务端会继续跑完，回来在「我的任务」里看结果。")
                }

                if let task = runner.task {
                    Section("本次任务 \(task.progressText) · \(task.status ?? "")") {
                        ForEach(task.images ?? []) { img in
                            GeneratedImageView(url: AppConfig.resolveAsset(img.imageUrl))
                        }
                    }
                }

                Section {
                    Button("查看我的生图任务") { showTasks = true }
                }
            }
            .navigationTitle("生图")
            .task {
                if modelSel.isEmpty {
                    promptExtend = state.site?.promptExtend ?? true
                }
            }
            .sheet(isPresented: $showTasks) { ImageTaskListView(runner: runner) }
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
}

/// 单张生成结果：可保存到相册
struct GeneratedImageView: View {
    let url: URL?
    @State private var saved = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            AsyncImage(url: url) { image in
                image.resizable().scaledToFit()
            } placeholder: {
                ProgressView().frame(maxWidth: .infinity, minHeight: 180)
            }
            HStack {
                Spacer()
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
        URLSession.shared.dataTask(with: url) { data, _, _ in
            guard let data = data, let img = UIImage(data: data) else { return }
            DispatchQueue.main.async {
                UIImageWriteToSavedPhotosAlbum(img, nil, nil, nil)
                saved = true
            }
        }.resume()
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
                                    AsyncImage(url: AppConfig.resolveAsset(img.imageUrl)) { im in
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
            .refreshable { await load() }
        }
    }

    @Environment(\.dismiss) private var dismiss

    private func load() async {
        items = (try? await APIClient.shared.imageTasks()) ?? []
    }
}
