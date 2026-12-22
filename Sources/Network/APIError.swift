import Foundation

/// 统一错误：直接把后端 {ok:false,error:"..."} 里的中文提示抛给界面
struct APIError: LocalizedError {
    let message: String
    let status: Int?

    init(_ message: String, status: Int? = nil) {
        self.message = message.isEmpty ? "请求失败" : message
        self.status = status
    }

    var errorDescription: String? { message }

    var isUnauthorized: Bool { status == 401 }
}
