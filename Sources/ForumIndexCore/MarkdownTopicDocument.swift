import Foundation

/// Interprets Discourse's generated envelope, leaving each post's Markdown intact.
public struct MarkdownTopicDocument: Equatable, Sendable {
    public let title: String?
    public let summary: String?
    public let summarySegments: [MarkdownOnebox]
    public let startsTopic: Bool
    public let hasNextPage: Bool
    public let posts: [MarkdownPost]
    public let nextPageURL: URL?
    public let previousPageURL: URL?
    public let pageNumber: Int

    public static func parse(markdown: String, baseURL: URL, postIDOffset: Int = 0) async throws -> Self {
        let task = Task.detached(priority: Task.currentPriority) {
            try Task.checkCancellation()
            return Self(markdown: markdown, baseURL: baseURL, postIDOffset: postIDOffset)
        }
        return try await withTaskCancellationHandler {
            let document = try await task.value
            try Task.checkCancellation()
            return document
        } onCancel: {
            task.cancel()
        }
    }

    public init(markdown: String, baseURL: URL? = nil, postIDOffset: Int = 0) {
        let lines = markdown.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        let hasEnvelope = lines.first?.hasPrefix("# ") == true
            && lines.dropFirst().first(where: { !$0.isEmpty })?.hasPrefix("**URL:**") == true
        title = hasEnvelope ? lines.first.map { String($0.dropFirst(2)) } : nil
        let envelope = hasEnvelope ? Array(lines.dropFirst().prefix {
            $0.isEmpty || Self.envelopeFields.contains(where: $0.hasPrefix)
        }) : []
        let startsTopic = hasEnvelope
            && !envelope.contains(where: { $0.hasPrefix("**Showing post:**") })
            && !envelope.contains(where: {
                $0.hasPrefix("**Page:**") && Self.capture(Self.pageRegex, in: $0) != "1"
            })
        var summary: String?
        var posts: [MarkdownPost] = []
        var nextPageURL: URL?
        var previousPageURL: URL?
        var footer: [Int: String] = [:]
        // Only consume navigation at the end of a generated topic document.
        if hasEnvelope {
            for index in lines.indices.reversed() {
                if lines[index].trimmingCharacters(in: .whitespaces).isEmpty { continue }
                guard Self.capture(Self.footerNavRegex, in: lines[index]) != nil else { break }
                footer[index] = lines[index]
            }
        }
        var body: [String] = []
        var metadata: (username: String?, avatarURL: URL?, date: Date?, number: Int?)?
        var index = 0
        var fence: (character: Character, count: Int)?

        func appendPost(beforeMetadata: Bool) {
            var content = body.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            // Discourse inserts a thematic break between posts.
            if beforeMetadata, metadata != nil, content.hasSuffix("\n\n---") {
                content.removeLast(5)
            }
            if metadata == nil, posts.isEmpty {
                content = Self.removingTopicEnvelope(content)
                // Only recognize the generated summary before the first real author row.
                // A matching heading inside a post or ordinary Markdown remains untouched.
                let heading = "## AI-generated summary"
                if startsTopic, beforeMetadata,
                   content.components(separatedBy: "\n").first == heading {
                    let value = String(content.dropFirst(heading.count))
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if !value.isEmpty { summary = value }
                    return
                }
            }
            guard metadata != nil || !content.isEmpty else { return }
            posts.append(MarkdownPost(
                id: metadata?.number ?? -(postIDOffset + posts.count + 1), username: metadata?.username, avatarURL: metadata?.avatarURL,
                publishedAt: metadata?.date, markdown: content, postNumber: metadata?.number
            ))
        }

        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if let character = trimmed.first, character == "`" || character == "~" {
                let count = trimmed.prefix(while: { $0 == character }).count
                if let current = fence {
                    if character == current.character, count >= current.count,
                       trimmed.dropFirst(count).trimmingCharacters(in: .whitespaces).isEmpty {
                        fence = nil
                    }
                } else if count >= 3 {
                    fence = (character, count)
                }
                body.append(line)
                index += 1
                continue
            }
            if fence == nil, let navigation = footer[index] {
                if let destination = Self.capture(Self.nextPageRegex, in: navigation) {
                    nextPageURL = WebNavigationPolicy.acceptedURL(URL(string: destination, relativeTo: baseURL)?.absoluteURL)
                }
                if let destination = Self.capture(Self.previousPageRegex, in: navigation) {
                    previousPageURL = WebNavigationPolicy.acceptedURL(URL(string: destination, relativeTo: baseURL)?.absoluteURL)
                }
                index += 1
                continue
            }
            if fence == nil, hasEnvelope, let legacy = Self.legacyMarkdownMetadata(line) {
                appendPost(beforeMetadata: true)
                body = []
                metadata = (legacy.username, nil, legacy.date, legacy.number)
                index += 1
            } else if fence == nil,
               ["<div class=\"post-metadata\">", "<div class='post-metadata'>"].contains(line),
               let end = lines[(index + 1)...].firstIndex(of: "</div>"),
               let authorLine = lines[(index + 1)..<end].first(where: {
                   $0.hasPrefix("### Author:") || $0.hasPrefix("**Author:**")
               }) {
                appendPost(beforeMetadata: true)
                body = []
                let dateLine = lines[(index + 1)..<end].first(where: {
                    $0.hasPrefix("#### Post date:") || $0.hasPrefix("**Post date:**")
                }) ?? ""
                let username = Self.capture(Self.authorUsernameRegex, in: authorLine)?
                    .replacingOccurrences(of: #"\_"#, with: "_")
                let avatar = Self.capture(Self.authorAvatarRegex, in: authorLine)
                let timestamp = Self.capture(Self.postTimestampRegex, in: dateLine)
                let permalink = Self.capture(Self.postPermalinkRegex, in: dateLine)
                let number = permalink.flatMap { URL(string: $0, relativeTo: baseURL) }.flatMap {
                    Self.capture(Self.postNumberRegex, in: $0.path).flatMap(Int.init)
                }
                metadata = (username, WebNavigationPolicy.acceptedURL(avatar.flatMap(URL.init(string:))), timestamp.flatMap(ISO8601DateParsing.parse), number)
                index = end + 1
            } else {
                body.append(line)
                index += 1
            }
        }
        appendPost(beforeMetadata: false)
        self.summary = summary
        self.summarySegments = summary.map { MarkdownOnebox.segments(in: $0) } ?? []
        self.startsTopic = startsTopic && !footer.values.contains(where: { $0.hasPrefix("[Previous page]") })
        self.hasNextPage = footer.values.contains(where: { $0.hasPrefix("[Next page]") })
        self.posts = posts
        self.nextPageURL = nextPageURL
        self.previousPageURL = previousPageURL
        self.pageNumber = envelope.compactMap { Self.capture(Self.pageRegex, in: $0).flatMap(Int.init) }.first ?? 1
    }

    private static let pageRegex = try! NSRegularExpression(pattern: #"^\*\*Page:\*\* ([0-9]+)"#)
    private static let footerNavRegex = try! NSRegularExpression(pattern: #"^\[(?:Next|Previous) page\]\(([^\s)]+)\)$"#)
    private static let nextPageRegex = try! NSRegularExpression(pattern: #"^\[Next page\]\(([^\s)]+)\)$"#)
    private static let previousPageRegex = try! NSRegularExpression(pattern: #"^\[Previous page\]\(([^\s)]+)\)$"#)
    private static let legacyPostRegex = try! NSRegularExpression(pattern: #"^## Post ([0-9]+) by @([^\s]+) — ([0-9]{4}-[^\s]+)$"#)
    private static let authorUsernameRegex = try! NSRegularExpression(pattern: #"\[@((?:\\.|[^\]])+)\]\("#)
    private static let authorAvatarRegex = try! NSRegularExpression(pattern: #"!\[[^\]]*\]\(([^\s)]+)\)"#)
    private static let postTimestampRegex = try! NSRegularExpression(pattern: #""([0-9]{4}-[^"\s]+)""#)
    private static let postPermalinkRegex = try! NSRegularExpression(pattern: #"\]\(([^\s)]+)"#)
    private static let postNumberRegex = try! NSRegularExpression(pattern: #"/t/(?:[^/]+/)?[0-9]+/([0-9]+)/?$"#)

    private static let envelopeFields = ["**URL:**", "**Category:**", "**Tags:**", "**Created:**", "**Posts:**", "**Posts on this page:**", "**Page:**", "**Showing post:**"]

    private static func removingTopicEnvelope(_ input: String) -> String {
        var lines = input.components(separatedBy: "\n")
        // Only remove the known generated envelope, not arbitrary headings in a post.
        guard lines.first?.hasPrefix("# ") == true,
              lines.dropFirst().first(where: { !$0.isEmpty })?.hasPrefix("**URL:**") == true else { return input }
        lines.removeFirst()
        while let line = lines.first, line.isEmpty || envelopeFields.contains(where: { line.hasPrefix($0) }) {
            lines.removeFirst()
        }
        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Legacy markdown plugins emit a heading instead of a post-metadata div.
    private static func legacyMarkdownMetadata(_ line: String) -> (username: String, date: Date, number: Int?)? {
        guard line.hasPrefix("## Post ") else { return nil }
        let range = NSRange(line.startIndex..., in: line)
        guard let match = legacyPostRegex.firstMatch(in: line, range: range),
              let numberRange = Range(match.range(at: 1), in: line),
              let usernameRange = Range(match.range(at: 2), in: line),
              let timestampRange = Range(match.range(at: 3), in: line),
              let date = ISO8601DateParsing.parse(String(line[timestampRange])) else { return nil }
        let username = String(line[usernameRange]).replacingOccurrences(of: #"\_"#, with: "_")
        return (username, date, Int(line[numberRange]))
    }

    private static func capture(_ regex: NSRegularExpression, in input: String, group: Int = 1) -> String? {
        let range = NSRange(input.startIndex..., in: input)
        guard let match = regex.firstMatch(in: input, range: range),
              let captureRange = Range(match.range(at: group), in: input) else { return nil }
        return String(input[captureRange])
    }
}
