import Foundation

/// 一帧 SSE 解析结果
struct SSEFrame {
    var contentDelta: String?
    var reasoningDelta: String?
    var task: GenTask?
    var imageTask: ImageTask?
    var imageItem: ImageTaskImage?
    var billing: Billing?
    var errorMessage: String?
    var event: String?
    var diamonds: Double?
    var sawDone: Bool = false
}

/// 后端 SSE 协议：每帧若干行，`data: {json}` 或 `data: [DONE]`，空行结束一帧
enum SSEParser {
    static func parse(payload raw: String) -> SSEFrame? {
        let payload = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !payload.isEmpty else { return nil }
        if payload == "[DONE]" {
            var f = SSEFrame()
            f.sawDone = true
            return f
        }
        guard let data = payload.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }

        var f = SSEFrame()
        f.event = obj["event"] as? String
        if let d = obj["diamonds"] as? NSNumber { f.diamonds = d.doubleValue }
        if let e = obj["error"] as? String { f.errorMessage = e }
        if let b = obj["billing"] { f.billing = decode(Billing.self, b) }
        if let t = obj["task"] { f.task = decode(GenTask.self, t) }
        if f.event != nil, let t = obj["task"] { f.imageTask = decode(ImageTask.self, t) }
        // 酒馆生图 item_done 事件携带单张图片 {image: {image_url, ...}}
        if let img = obj["image"] { f.imageItem = decode(ImageTaskImage.self, img) }

        if let choices = obj["choices"] as? [[String: Any]],
           let delta = choices.first?["delta"] as? [String: Any] {
            if let c = delta["content"] as? String, !c.isEmpty { f.contentDelta = c }
            for key in ["reasoning", "reasoning_content", "thinking"] {
                if let r = delta[key] as? String, !r.isEmpty { f.reasoningDelta = r; break }
            }
        }
        return f
    }

    private static func decode<T: Decodable>(_ type: T.Type, _ any: Any) -> T? {
        guard JSONSerialization.isValidJSONObject(any),
              let data = try? JSONSerialization.data(withJSONObject: wrapIfRootArray(any)) else { return nil }
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        return try? d.decode(T.self, from: data)
    }

    private static func wrapIfRootArray(_ any: Any) -> Any { any }
}

extension APIClient {
    /// 发起 SSE 请求并逐帧产出。非 event-stream 响应会按后端 {error} 抛出 APIError。
    func sse(action: String, query: [String: String] = [:],
             body: [String: Any]?) -> AsyncThrowingStream<SSEFrame, Error> {
        AsyncThrowingStream { continuation in
            let task = Task { [self] in
                var q = ["action": action]
                for (k, v) in query where !v.isEmpty { q[k] = v }
                var req = makeRequest(query: q, method: "POST", body: body)
                req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
                do {
                    let (bytes, response) = try await session.bytes(for: req)
                    captureCookie(from: response)
                    let http = response as? HTTPURLResponse
                    let status = http?.statusCode ?? 0
                    let ctype = http?.value(forHTTPHeaderField: "Content-Type") ?? ""

                    if status != 200 || !ctype.contains("text/event-stream") {
                        var text = ""
                        for try await line in bytes.lines { text += line }
                        if let obj = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any],
                           let msg = obj["error"] as? String {
                            throw APIError(msg, status: status)
                        }
                        throw APIError("请求失败 (HTTP \(status))", status: status)
                    }

                    var datas: [String] = []
                    for try await line in bytes.lines {
                        if line.isEmpty {
                            for p in datas {
                                if let frame = SSEParser.parse(payload: p) { continuation.yield(frame) }
                            }
                            datas.removeAll(keepingCapacity: true)
                            continue
                        }
                        if line.hasPrefix("data:") {
                            datas.append(String(line.dropFirst(5)))
                        }
                    }
                    for p in datas {
                        if let frame = SSEParser.parse(payload: p) { continuation.yield(frame) }
                    }
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
