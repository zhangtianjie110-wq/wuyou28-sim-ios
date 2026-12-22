import Foundation

/// 账号上的消息：服务器按账号的收藏和开奖历史生成，手机和网页看到的是同一份。
/// 系统消息服务器没有，只留在本机
struct RemoteMessages: Decodable {
    struct Item: Decodable {
        let id: String              // 「期号:收藏」，比如 3521766:03 15
        let issue: Int
        let key: String
        let time: String?           // 北京时间 2026-12-22 18:46:00
        let read: Bool
    }
    let items: [Item]
    let last: Int                   // 服务器已经算到哪一期
}

/// 还没告诉服务器的已读和删除：没网时排队，联网后再发
struct PendingInbox: Codable, Equatable {
    /// 一次发给服务器的一步：某些消息，或者某一期和以前的全部
    struct Step: Equatable {
        let delete: Bool
        let ids: [String]
        let through: Int
    }
    static let batch = 400          // 服务器一次最多收 500 条
    static let limit = 2000

    private(set) var read: [String] = []
    private(set) var delete: [String] = []
    private(set) var readThrough = 0
    private(set) var deleteThrough = 0

    static func issue(_ id: String) -> Int { Int(id.prefix { $0 != ":" }) ?? 0 }

    mutating func markRead(_ id: String) {
        if !read.contains(id) { read = Array((read + [id]).suffix(Self.limit)) }
    }
    mutating func markDeleted(_ id: String) {
        read.removeAll { $0 == id }
        if !delete.contains(id) { delete = Array((delete + [id]).suffix(Self.limit)) }
    }
    mutating func readAll(through issue: Int) {
        readThrough = max(readThrough, issue)
        read.removeAll { Self.issue($0) <= readThrough }
    }
    mutating func deleteAll(through issue: Int) {
        deleteThrough = max(deleteThrough, issue)
        delete.removeAll { Self.issue($0) <= deleteThrough }
        read.removeAll { Self.issue($0) <= deleteThrough }
    }

    func isDeleted(_ id: String) -> Bool { Self.issue(id) <= deleteThrough || delete.contains(id) }
    func isRead(_ id: String) -> Bool { Self.issue(id) <= readThrough || read.contains(id) }

    var next: Step? {
        if deleteThrough > 0 { return Step(delete: true, ids: [], through: deleteThrough) }
        if !delete.isEmpty { return Step(delete: true, ids: Array(delete.prefix(Self.batch)), through: 0) }
        if readThrough > 0 { return Step(delete: false, ids: [], through: readThrough) }
        if !read.isEmpty { return Step(delete: false, ids: Array(read.prefix(Self.batch)), through: 0) }
        return nil
    }

    /// 这一步发成功了。发的途中又新加的留着，下一步再发
    mutating func finish(_ step: Step) {
        let sent = Set(step.ids)
        if step.delete {
            delete.removeAll(where: sent.contains)
            if step.through == deleteThrough { deleteThrough = 0 }
        } else {
            read.removeAll(where: sent.contains)
            if step.through == readThrough { readThrough = 0 }
        }
    }
}

enum MessageBox {
    private static let beijing: DateFormatter = {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = TimeZone(identifier: "Asia/Shanghai")
        format.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return format
    }()

    /// 收藏的组合开出时的那条消息；key 不对返回 nil
    static func hit(issue: Int, key: String, date: Date = Date(), unread: Bool = true) -> Message? {
        let code: String, text: String
        if let tail = parseTail(key) {
            code = key
            text = "尾\(tail / 10) 接 尾\(tail % 10)"
        } else {
            let numbers = parseKey(key)
            guard (1...3).contains(numbers.count), numbers.allSatisfy({ (0...27).contains($0) }), joinKey(numbers) == key else { return nil }
            code = joinCode(numbers)
            text = numbers.map(String.init).joined(separator: " - ")
        }
        return Message(code: code, title: "\(code) 收藏开奖", detail: text + " · 第 \(issue) 期", date: date, unread: unread)
    }

    /// 用账号上的消息更新本机的：
    /// 收藏开奖以服务器为准（别的手机删掉的这里也没了），服务器还没算到的那几期和系统消息留着；
    /// 还没发出去的已读和删除以本机为准
    static func merge(_ local: [Message], _ remote: RemoteMessages, pending: PendingInbox, limit: Int) -> [Message] {
        var known: [String: Message] = [:]
        var result: [Message] = []
        for message in local {
            guard let id = message.hitID else { result.append(message); continue }
            if known[id] == nil { known[id] = message }
            if PendingInbox.issue(id) > remote.last { result.append(message) }
        }
        var seen = Set(result.compactMap(\.hitID))
        for item in remote.items {
            let id = "\(item.issue):\(item.key)"
            guard !pending.isDeleted(id), seen.insert(id).inserted else { continue }
            let old = known[id]
            let date = item.time.flatMap(beijing.date(from:)) ?? old?.date ?? Date()
            guard var message = hit(issue: item.issue, key: item.key, date: date, unread: !item.read && !pending.isRead(id)) else { continue }
            if let old { message.id = old.id }      // 编号不变，列表不会闪
            result.append(message)
        }
        // 新的在前；时间一样的保持原来的先后
        let sorted = result.enumerated().sorted { ($1.element.date, $0.offset) < ($0.element.date, $1.offset) }
        return Array(sorted.map(\.element).prefix(limit))
    }
}
