import SwiftUI
import UIKit

/// 图片磁盘缓存：内存 NSCache + 磁盘目录，URL 去重，自动清理
@MainActor
final class ImageCache {
    static let shared = ImageCache()

    private let memory = NSCache<NSString, UIImage>()
    private let dir: URL
    private let session: URLSession
    private var inflight: [URL: Task<UIImage?, Never>] = [:]

    private init() {
        memory.countLimit = 120
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        dir = caches.appendingPathComponent("image-cache", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let cfg = URLSessionConfiguration.default
        cfg.requestCachePolicy = .returnCacheDataElseLoad
        cfg.urlCache = URLCache(memoryCapacity: 16 * 1024 * 1024,
                                diskCapacity: 128 * 1024 * 1024,
                                diskPath: "image-url-cache")
        cfg.timeoutIntervalForRequest = 60
        session = URLSession(configuration: cfg)

        // 启动时清理超过 7 天未访问的文件，防止磁盘膨胀
        cleanupOldFiles()
    }

    private func fileURL(for url: URL) -> URL {
        let key = url.absoluteString
        var hasher = UInt64(14695981039346656037)
        for byte in key.utf8 {
            hasher ^= UInt64(byte)
            hasher = hasher &* 1099511628211
        }
        return dir.appendingPathComponent(String(hasher))
    }

    func image(for url: URL) async -> UIImage? {
        let key = url.absoluteString as NSString
        if let hit = memory.object(forKey: key) { return hit }

        let file = fileURL(for: url)
        if let data = try? Data(contentsOf: file), let img = UIImage(data: data) {
            memory.setObject(img, forKey: key)
            try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: file.path)
            return img
        }

        if let running = inflight[url] { return await running.value }
        let task = Task<UIImage?, Never> { [weak self] in
            guard let self else { return nil }
            defer { self.inflight[url] = nil }
            do {
                let (data, resp) = try await self.session.data(from: url)
                guard let http = resp as? HTTPURLResponse, http.statusCode == 200,
                      let img = UIImage(data: data) else { return nil }
                try? data.write(to: file, options: .atomic)
                self.memory.setObject(img, forKey: key)
                return img
            } catch {
                return nil
            }
        }
        inflight[url] = task
        return await task.value
    }

    private func cleanupOldFiles() {
        let cutoff = Date().addingTimeInterval(-7 * 24 * 3600)
        if let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey]) {
            for f in files {
                if let date = try? f.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                   date < cutoff {
                    try? FileManager.default.removeItem(at: f)
                }
            }
        }
    }

    // MARK: - 储存空间管理

    /// URLCache 的磁盘目录（与 init 中 diskPath 保持一致）
    private var urlCacheDir: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("image-url-cache", isDirectory: true)
    }

    /// 图片缓存占用的磁盘大小（字节）
    func diskUsageBytes() -> Int64 {
        func dirSize(_ dir: URL) -> Int64 {
            var total: Int64 = 0
            guard let files = try? FileManager.default.contentsOfDirectory(
                at: dir, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
            for f in files {
                total += Int64((try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            }
            return total
        }
        return dirSize(dir) + dirSize(urlCacheDir)
    }

    /// 清空全部图片缓存（内存 + 磁盘）
    func clearAll() {
        memory.removeAllObjects()
        try? FileManager.default.removeItem(at: dir)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        session.configuration.urlCache?.removeAllCachedResponses()
    }
}

/// 带磁盘缓存的 AsyncImage 替代品：全 App 内图片统一走这里（画廊/对话图/头像/背景）
/// 加载链路：内存 NSCache → 磁盘缓存 → URLCache → 去重下载，同 URL 并发请求只发一次网络
struct CachedAsyncImage: View {
    let url: URL?
    var scale: CGFloat = 1
    private let content: (Image) -> AnyView
    private let placeholder: () -> AnyView

    init(url: URL?, scale: CGFloat = 1,
         @ViewBuilder content: @escaping (Image) -> some View,
         @ViewBuilder placeholder: @escaping () -> some View) {
        self.url = url
        self.scale = scale
        self.content = { AnyView(content($0)) }
        self.placeholder = { AnyView(placeholder()) }
    }

    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                content(Image(uiImage: image))
            } else {
                placeholder()
                    .task(id: url) {
                        guard let url else { return }
                        image = await ImageCache.shared.image(for: url)
                    }
            }
        }
    }
}
