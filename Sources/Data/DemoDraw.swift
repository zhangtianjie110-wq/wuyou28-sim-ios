#if DEBUG
import Foundation

/// 检查开奖动画用的假服务器（启动参数 -demo-draw，不联网）：走和真实开奖一样的取数流程，几十秒里连开三期。
/// 第一期过点 4 秒后出结果；第二期一过点就有结果；第三期等结果时断一下网
enum DemoDraw {
    static let on = ProcessInfo.processInfo.arguments.contains("-demo-draw")
    static let folder: URL = {
        let url = URL.temporaryDirectory.appending(path: "demo-" + UUID().uuidString)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()
    private static let start = Date()
    private static let due = [12.0, 32, 52, 200], result = [16.0, 32, 58, 200]
    private static let base = 3000
    private static let all: [[Int]] = (0..<base + 10).map { i in
        [7, 13, 29].map { Int(UInt32(truncatingIfNeeded: (i + 5) &* $0 &* 2_654_435_761) >> 13) % 10 }
    }

    static let transport: @Sendable (URLRequest) async throws -> Data = { request in
        if request.url?.path == "/api/public/draw-times" { return try await times(request) }
        let now = Date().timeIntervalSince(start)
        if (54..<56).contains(now) { throw URLError(.timedOut) }
        let after = Int(query(request, "after")) ?? 0
        let last = base + result.filter { $0 <= now }.count
        let next = due[last - base]
        let recent = (0..<100).map { ["issue": last - $0, "minutes": 600 - $0 * 3, "digits": all[last - $0 - 1]] as [String: Any] }
        return try JSONSerialization.data(withJSONObject: [
            "after": after, "last": last, "recent": recent, "seconds": max(0, Int((next - now).rounded(.up))),
            "sums": Data(all[after..<last].map { UInt8($0.reduce(0, +)) }).base64EncodedString()])
    }

    /// 开奖时间：每期往前推 3 分半
    static let times: @Sendable (URLRequest) async throws -> Data = { request in
        guard request.url?.path == "/api/public/draw-times" else { throw URLError(.badURL) }
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = TimeZone(identifier: "Asia/Shanghai")
        format.dateFormat = "yyyy-MM-dd HH:mm:ss"
        let items = query(request, "issues").split(separator: ",").compactMap { Int($0) }.map {
            ["issue": $0, "time": format.string(from: Date(timeIntervalSince1970: 1_797_900_000 + Double($0) * 210))] as [String: Any]
        }
        return try JSONSerialization.data(withJSONObject: ["items": items])
    }

    private static func query(_ request: URLRequest, _ name: String) -> String {
        URLComponents(url: request.url!, resolvingAgainstBaseURL: true)?.queryItems?.first { $0.name == name }?.value ?? ""
    }
}
#endif
