import Foundation

public struct MarkdownPost: Equatable, Identifiable, Sendable {
    public let id: Int
    public let username: String?
    public let avatarURL: URL?
    public let publishedAt: Date?
    public let markdown: String
    public var postNumber: Int? = nil
    public let segments: [MarkdownOnebox]

    public init(
        id: Int,
        username: String?,
        avatarURL: URL?,
        publishedAt: Date?,
        markdown: String,
        postNumber: Int? = nil,
        segments: [MarkdownOnebox]? = nil
    ) {
        self.id = id
        self.username = username
        self.avatarURL = avatarURL
        self.publishedAt = publishedAt
        self.markdown = markdown
        self.postNumber = postNumber
        self.segments = segments ?? MarkdownOnebox.segments(in: markdown)
    }
}
