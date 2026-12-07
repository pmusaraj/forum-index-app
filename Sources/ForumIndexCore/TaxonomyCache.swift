import Foundation

public actor LaunchTaxonomyCache {
    private struct InFlightRequest {
        let generation: UInt64
        let task: Task<NavigationEnvelope, Error>
    }

    private struct Waiter {
        let generation: UInt64
        let continuation: CheckedContinuation<NavigationEnvelope, any Error>
    }

    private let apiClient: any APIClientProtocol
    private let storageURL: URL?
    private let cacheMaxAge: TimeInterval
    private let onCoalescedLoad: (@Sendable () async -> Void)?
    private let onRequestCompletion: (@Sendable (UInt64) async -> Void)?
    private var cachedTaxonomy: NavigationEnvelope?
    public private(set) var servedDiskCache = false
    private var inFlight: InFlightRequest?
    private var waiters: [UUID: Waiter] = [:]
    private var nextGeneration: UInt64 = 0

    public init(
        apiClient: any APIClientProtocol,
        storageURL: URL? = nil,
        cacheMaxAge: TimeInterval = 7 * 24 * 60 * 60
    ) {
        self.apiClient = apiClient
        self.storageURL = storageURL
        self.cacheMaxAge = cacheMaxAge
        onCoalescedLoad = nil
        onRequestCompletion = nil
    }

    init(
        apiClient: any APIClientProtocol,
        onCoalescedLoad: @escaping @Sendable () async -> Void,
        onRequestCompletion: (@Sendable (UInt64) async -> Void)? = nil
    ) {
        self.apiClient = apiClient
        storageURL = nil
        cacheMaxAge = 7 * 24 * 60 * 60
        self.onCoalescedLoad = onCoalescedLoad
        self.onRequestCompletion = onRequestCompletion
    }

    public func load() async throws -> NavigationEnvelope {
        try Task.checkCancellation()
        if let cachedTaxonomy { return cachedTaxonomy }
        if let disk = loadFromDisk() {
            cachedTaxonomy = disk
            servedDiskCache = true
            return disk
        }
        return try await fetchCoalescing()
    }

    public func refresh() async throws -> NavigationEnvelope {
        try Task.checkCancellation()
        return try await startFetch()
    }

    public func clear() {
        cachedTaxonomy = nil
        servedDiskCache = false
        if let storageURL {
            try? FileManager.default.removeItem(at: storageURL)
        }
        guard let request = inFlight else { return }

        inFlight = nil
        request.task.cancel()
        resumeWaiters(for: request.generation, with: .failure(CancellationError()))
    }

    private func fetchCoalescing() async throws -> NavigationEnvelope {
        if let inFlight {
            return try await awaitResult(of: inFlight, notifyCoalesced: true)
        }

        return try await startFetch()
    }

    private func startFetch() async throws -> NavigationEnvelope {
        inFlight?.task.cancel()
        let apiClient = self.apiClient
        let task = Task { try await apiClient.fetchTaxonomy() }
        nextGeneration &+= 1
        let request = InFlightRequest(generation: nextGeneration, task: task)
        inFlight = request

        Task { [weak self] in
            let result = await task.result
            await self?.complete(result, generation: request.generation)
        }
        return try await awaitResult(of: request)
    }

    private func awaitResult(
        of request: InFlightRequest,
        notifyCoalesced: Bool = false
    ) async throws -> NavigationEnvelope {
        try Task.checkCancellation()
        let waiterID = UUID()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                waiters[waiterID] = Waiter(generation: request.generation, continuation: continuation)
                if notifyCoalesced {
                    Task { await onCoalescedLoad?() }
                }
                if Task.isCancelled {
                    cancelWaiter(waiterID)
                }
            }
        } onCancel: {
            Task { await self.cancelWaiter(waiterID) }
        }
    }

    private func cancelWaiter(_ waiterID: UUID) {
        waiters.removeValue(forKey: waiterID)?.continuation.resume(throwing: CancellationError())
    }

    private func complete(
        _ result: Result<NavigationEnvelope, any Error>,
        generation: UInt64
    ) async {
        if inFlight?.generation == generation {
            if case let .success(taxonomy) = result {
                cachedTaxonomy = taxonomy
                servedDiskCache = false
                saveToDisk(taxonomy)
            }
            inFlight = nil
        }
        resumeWaiters(for: generation, with: result)
        await onRequestCompletion?(generation)
    }

    private func loadFromDisk() -> NavigationEnvelope? {
        guard let storageURL,
              let attributes = try? FileManager.default.attributesOfItem(atPath: storageURL.path),
              let modifiedAt = attributes[.modificationDate] as? Date,
              Date.now.timeIntervalSince(modifiedAt) < cacheMaxAge,
              let data = try? Data(contentsOf: storageURL),
              let envelope = try? JSONDecoder().decode(NavigationEnvelope.self, from: data) else {
            return nil
        }
        return envelope
    }

    private func saveToDisk(_ envelope: NavigationEnvelope) {
        guard let storageURL else { return }
        let directory = storageURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(envelope) else { return }
        try? data.write(to: storageURL, options: .atomic)
    }

    private func resumeWaiters(
        for generation: UInt64,
        with result: Result<NavigationEnvelope, any Error>
    ) {
        let matchingWaiters = waiters.filter { $0.value.generation == generation }
        matchingWaiters.keys.forEach { waiters.removeValue(forKey: $0) }
        matchingWaiters.values.forEach { $0.continuation.resume(with: result) }
    }
}

public enum TaxonomyFilter {
    public static func launchEligible(_ envelope: NavigationEnvelope, minimumTopicCount: Int = 10) -> NavigationEnvelope {
        NavigationEnvelope(
            window: envelope.window,
            subjectAreas: envelope.subjectAreas.compactMap { area in
                guard area.topicCount >= minimumTopicCount else { return nil }
                return SubjectArea(
                    id: area.id,
                    name: area.name,
                    slug: area.slug,
                    topicCount: area.topicCount,
                    subjects: area.subjects.filter { $0.topicCount >= minimumTopicCount },
                    description: area.description,
                    position: area.position,
                    secondary: area.secondary
                )
            }
        )
    }
}

public enum ExcerptNormalizer {
    private static let blockTagRegex = try! NSRegularExpression(pattern: #"(?i)</?(?:p|div|br|li|ul|ol|h[1-6]|blockquote)[^>]*>"#)
    private static let htmlTagRegex = try! NSRegularExpression(pattern: #"<[^>]*>"#)
    private static let whitespaceRegex = try! NSRegularExpression(pattern: #"\s+"#)
    private static let entityRegex = try! NSRegularExpression(pattern: #"&(?:#([0-9]+)|#[xX]([0-9A-Fa-f]+)|([A-Za-z]+));"#)
    private static let namedEntities: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " "
    ]

    public static func plainText(_ html: String?) -> String? {
        guard var text = html, !text.isEmpty else { return nil }

        text = replace(blockTagRegex, in: text, with: " ")
        text = replace(htmlTagRegex, in: text, with: "")
        text = decodeEntities(in: text)
        text = replace(whitespaceRegex, in: text, with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    private static func replace(_ regex: NSRegularExpression, in string: String, with template: String) -> String {
        regex.stringByReplacingMatches(in: string, range: NSRange(string.startIndex..., in: string), withTemplate: template)
    }

    private static func decodeEntities(in string: String) -> String {
        let matches = entityRegex.matches(in: string, range: NSRange(string.startIndex..., in: string))
        guard !matches.isEmpty else { return string }
        var result = string
        for match in matches.reversed() {
            guard let range = Range(match.range, in: result) else { continue }
            let replacement: String?
            if match.range(at: 1).location != NSNotFound,
               let digitRange = Range(match.range(at: 1), in: result),
               let scalar = UInt32(result[digitRange]).flatMap(UnicodeScalar.init) {
                replacement = String(Character(scalar))
            } else if match.range(at: 2).location != NSNotFound,
                      let hexRange = Range(match.range(at: 2), in: result),
                      let scalar = UInt32(result[hexRange], radix: 16).flatMap(UnicodeScalar.init) {
                replacement = String(Character(scalar))
            } else if match.range(at: 3).location != NSNotFound,
                      let nameRange = Range(match.range(at: 3), in: result) {
                replacement = namedEntities[String(result[nameRange]).lowercased()]
            } else {
                replacement = nil
            }
            if let replacement { result.replaceSubrange(range, with: replacement) }
        }
        return result
    }
}
