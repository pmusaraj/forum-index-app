import ForumIndexCore
import Foundation
import Observation

@MainActor
@Observable
final class BookmarkStore {
    private let defaults: UserDefaults
    private let bookmarksKey = "bookmarks"
    private let refreshAtKey = "bookmarkReplyRefreshAt"

    private(set) var bookmarks: [Bookmark] = []
    private(set) var bookmarkedURLs: Set<URL> = []
    private(set) var hasUnreadReplies = false
    private(set) var bookmarkIDsSignature = ""

    @ObservationIgnored private var bookmarksByURL: [URL: Bookmark] = [:]
    @ObservationIgnored private var bookmarksByID: [String: Bookmark] = [:]
    @ObservationIgnored private var lastEncodedData = Data()
    @ObservationIgnored private var isWritingDefaults = false
    @ObservationIgnored private var defaultsObservation: DefaultsObservation?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let data = defaults.data(forKey: bookmarksKey) ?? Data()
        let (loaded, didMigrate) = Bookmark.loadWithMigrationStatus(from: data)
        apply(loaded, rawData: didMigrate ? nil : data, persist: didMigrate)
        defaultsObservation = DefaultsObservation(defaults: defaults) { [weak self] in
            self?.syncFromDefaultsIfNeeded()
        }
    }

    func bookmark(for url: URL) -> Bookmark? {
        bookmarksByURL[url]
    }

    func contains(url: URL) -> Bool {
        bookmarkedURLs.contains(url)
    }

    func contains(id: String) -> Bool {
        bookmarksByID[id] != nil
    }

    func reset() {
        isWritingDefaults = true
        defaults.removeObject(forKey: bookmarksKey)
        isWritingDefaults = false
        apply([], rawData: Data(), persist: false)
    }

    func reload(from data: Data) {
        let loaded = Bookmark.load(from: data)
        apply(loaded, persist: true)
    }

    @discardableResult
    func toggle(_ bookmark: Bookmark) -> Bool {
        var updated = bookmarks
        let addedNow: Bool
        if let index = updated.firstIndex(where: { $0.id == bookmark.id }) {
            updated.remove(at: index)
            addedNow = false
        } else {
            var added = bookmark
            let now = Date.now
            added.addedAt = now
            added.lastReadAt = now
            added.latestReplyAt = nil
            updated.insert(added, at: 0)
            addedNow = true
        }
        apply(updated, persist: true)
        return addedNow
    }

    @discardableResult
    func remove(at offsets: IndexSet) -> [Int] {
        var updated = bookmarks
        let deletedTopicIDs = offsets.compactMap { updated[$0].topicID }
        updated.remove(atOffsets: offsets)
        apply(updated, persist: true)
        return deletedTopicIDs
    }

    func markOpened(_ bookmark: Bookmark) {
        guard bookmark.topic?.usesMarkdownReader != true else { return }
        markRead(url: bookmark.url)
    }

    func markRead(url: URL, at date: Date = .now) {
        guard let index = bookmarks.firstIndex(where: { $0.url == url }) else { return }
        var updated = bookmarks
        updated[index].lastReadAt = date
        apply(updated, persist: true)
    }

    func recordProgress(url: URL, postNumber: Int?, date: Date?) {
        guard let index = bookmarks.firstIndex(where: { $0.url == url }) else { return }
        var item = bookmarks[index]
        var changed = false
        let baseline = item.lastReadAt ?? item.addedAt ?? .distantPast
        let canAdvanceCursor = item.lastReadPostNumber != nil || date == nil || date.map { $0 > baseline } == true
        if let postNumber, canAdvanceCursor, postNumber > (item.lastReadPostNumber ?? 0) {
            item.lastReadPostNumber = postNumber
            changed = true
        }
        if let date, date > (item.lastReadAt ?? item.addedAt ?? .distantPast) {
            item.lastReadAt = date
            changed = true
        }
        guard changed else { return }
        var updated = bookmarks
        updated[index] = item
        apply(updated, persist: true)
    }

    func recordActivity(url: URL, date: Date?) {
        guard let index = bookmarks.firstIndex(where: { $0.url == url }),
              let date,
              date > (bookmarks[index].latestReplyAt ?? .distantPast) else { return }
        var updated = bookmarks
        updated[index].latestReplyAt = date
        apply(updated, persist: true)
    }

    func refreshReplies() async {
        let now = Date.now.timeIntervalSince1970
        let lastRefresh = defaults.double(forKey: refreshAtKey)
        // Persist the cooldown across foreground transitions, windows, and app launches.
        guard now < lastRefresh || now - lastRefresh >= Bookmark.replyCheckInterval else { return }
        let candidates = bookmarks
            .prefix(Bookmark.replyCheckLimit)
            .filter { !$0.hasUnreadReplies && BookmarkReplyClient.endpoint(for: $0.url) != nil }
        guard !candidates.isEmpty, !Task.isCancelled else { return }
        defaults.set(now, forKey: refreshAtKey)

        let client = BookmarkReplyClient()
        let updates: [(id: String, latest: Date)] = await withTaskGroup(of: (String, Date?).self) { group in
            var iterator = candidates.makeIterator()
            let maxConcurrent = 4
            for _ in 0..<maxConcurrent {
                guard let candidate = iterator.next() else { break }
                group.addTask {
                    let latest = try? await client.latestReply(for: candidate.url)
                    return (candidate.id, latest)
                }
            }
            var collected: [(String, Date)] = []
            while let (id, latest) = await group.next() {
                if let latest {
                    collected.append((id, latest))
                }
                if !Task.isCancelled, let next = iterator.next() {
                    group.addTask {
                        let nextLatest = try? await client.latestReply(for: next.url)
                        return (next.id, nextLatest)
                    }
                }
            }
            return collected
        }
        guard !Task.isCancelled, !updates.isEmpty else { return }
        var updated = bookmarks
        var changed = false
        for (id, latest) in updates {
            guard let index = updated.firstIndex(where: { $0.id == id }) else { continue }
            if latest > (updated[index].latestReplyAt ?? .distantPast) {
                updated[index].latestReplyAt = latest
                changed = true
            }
        }
        if changed {
            apply(updated, persist: true)
        }
    }

    private func syncFromDefaultsIfNeeded() {
        guard !isWritingDefaults else { return }
        let data = defaults.data(forKey: bookmarksKey) ?? Data()
        guard data != lastEncodedData else { return }
        let loaded = Bookmark.load(from: data)
        apply(loaded, rawData: data, persist: false)
    }

    private func apply(_ updated: [Bookmark], rawData: Data? = nil, persist: Bool) {
        bookmarks = updated
        bookmarkedURLs = Set(updated.map(\.url))
        hasUnreadReplies = updated.contains { $0.hasUnreadReplies }
        bookmarkIDsSignature = updated.map(\.id).joined(separator: "|")
        bookmarksByURL = Dictionary(updated.map { ($0.url, $0) }, uniquingKeysWith: { first, _ in first })
        bookmarksByID = Dictionary(updated.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        if persist {
            let encoded = Bookmark.data(for: updated)
            lastEncodedData = encoded
            isWritingDefaults = true
            defaults.set(encoded, forKey: bookmarksKey)
            isWritingDefaults = false
        } else if let rawData {
            lastEncodedData = rawData
        }
    }
}
