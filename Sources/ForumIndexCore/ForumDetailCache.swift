import Foundation

public actor ForumDetailCache {
    public static let shared = ForumDetailCache()

    private struct Entry {
        let detail: ForumDetail
        let expires: Date
    }

    private struct Pending {
        let id = UUID()
        let task: Task<ForumDetail, Error>
    }

    private let capacity: Int
    private let lifetime: TimeInterval
    private var entries: [Int: Entry] = [:]
    private var recency: [Int] = []
    private var pending: [Int: Pending] = [:]

    public init(capacity: Int = 64, lifetime: TimeInterval = 10 * 60) {
        self.capacity = max(1, capacity)
        self.lifetime = lifetime
    }

    public func load(
        id: Int,
        fetch: @escaping @Sendable (Int) async throws -> ForumDetail = {
            try await URLSessionForumIndexAPIClient().fetchForum(id: $0)
        }
    ) async throws -> ForumDetail {
        try Task.checkCancellation()
        let now = Date.now
        if let entry = entries[id], entry.expires > now {
            touch(id)
            return entry.detail
        }
        entries[id] = nil
        recency.removeAll { $0 == id }

        let request: Pending
        if let existing = pending[id] {
            request = existing
        } else {
            let newRequest = Pending(task: Task {
                try await fetch(id)
            })
            pending[id] = newRequest
            request = newRequest
        }

        do {
            let detail = try await request.task.value
            if pending[id]?.id == request.id {
                pending[id] = nil
                entries[id] = Entry(detail: detail, expires: Date.now.addingTimeInterval(lifetime))
                touch(id)
                while entries.count > capacity {
                    let evicted = recency.removeFirst()
                    entries[evicted] = nil
                }
            }
            try Task.checkCancellation()
            return detail
        } catch {
            if pending[id]?.id == request.id {
                pending[id] = nil
            }
            throw error
        }
    }

    private func touch(_ id: Int) {
        recency.removeAll { $0 == id }
        recency.append(id)
    }
}
