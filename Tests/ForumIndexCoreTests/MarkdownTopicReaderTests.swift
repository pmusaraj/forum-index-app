import Foundation
import XCTest
@testable import ForumIndexCore

@MainActor
final class MarkdownTopicReaderTests: XCTestCase {
    private let url = URL(string: "https://example.com/t/topic/123")!

    func testConverterPaginationUsesReaderOriginAndPreservesUpstreamPostNumbers() async throws {
        let source = URL(string: "https://reader.example/api/topics/123/markdown")!
        let next = URL(string: "https://reader.example/api/topics/123/markdown?page=2")!
        let first = Self.document(Self.post("alice", "First")) + "\n\n[Next page](?page=2)"
        let reader = MarkdownTopicReader(url: source, markdown: first) { requested in
            XCTAssertEqual(requested, next)
            XCTAssertEqual(try TopicMarkdownClient.request(for: requested).value(forHTTPHeaderField: "Accept"), "text/markdown")
            return Self.document("<div class=\"post-metadata\">\n**Author:** [@bob](https://example.com/u/bob)\n**Post date:** [Date](https://example.com/t/topic/123/73 \"1970-01-01T00:08:01Z\")\n</div>\n\nReply")
        }
        XCTAssertEqual(reader.nextPageURL, next)
        XCTAssertNil(TopicPagination.nextURL(next, for: url, after: 1))
        await reader.loadNextPage()
        XCTAssertEqual(reader.posts.last?.postNumber, 73)
        XCTAssertEqual(reader.posts.count, 2)
        XCTAssertNil(reader.nextPageURL)
    }

    func testSummarySurvivesPaginationAndTotalsExcludeIt() async {
        let summary = "## AI-generated summary\n\nAn overview.\n\n"
        let first = Self.document(summary + Self.post("alice", "First"))
            + "\n\n[Next page](https://example.com/t/topic/123.md?page=2)"
        let reader = MarkdownTopicReader(url: url, markdown: first) { _ in
            Self.document(Self.post("bob", "Second") + "\n\n---\n\n" + Self.post("Alice", "Third"))
        }
        XCTAssertFalse(reader.hasCompleteTopic)
        XCTAssertNil(reader.participantCount)
        await reader.loadNextPage()
        XCTAssertEqual(reader.summary, "An overview.")
        XCTAssertTrue(reader.hasCompleteTopic)
        XCTAssertEqual(reader.replyCount, 2)
        XCTAssertEqual(reader.participantCount, 2)
    }

    func testUnknownAuthorsAndPartialDocumentsDoNotProduceMisleadingTotals() {
        let unknown = MarkdownTopicReader(url: url, markdown: Self.document("Body"))
        XCTAssertTrue(unknown.hasCompleteTopic)
        XCTAssertNil(unknown.participantCount)
        XCTAssertNil(unknown.replyCount)
        let single = MarkdownTopicReader(url: url, markdown: Self.document(Self.post("alice", "First")))
        XCTAssertEqual(single.replyCount, 0)
        XCTAssertEqual(single.participantCount, 1)
        let partial = MarkdownTopicReader(url: url, markdown: Self.document(Self.post("alice", "First"))
            .replacingOccurrences(of: "**Page:** 1", with: "**Showing post:** 7"))
        XCTAssertFalse(partial.hasCompleteTopic)
        XCTAssertNil(partial.participantCount)
    }

    private nonisolated static func post(_ name: String, _ body: String) -> String {
        "<div class=\"post-metadata\">\n**Author:** [@\(name)](https://example.com/u/\(name))\n</div>\n\n\(body)"
    }

    func testAppendsPagesWithStableUniqueIDsAndStopsAtLastPage() async {
        let reader = MarkdownTopicReader(url: url, markdown: page("First", next: 2)) { _ in
            Self.document("Second")
        }
        let original = reader.posts[0]
        await reader.loadNextPage()
        XCTAssertEqual(reader.posts.map(\.markdown), ["First", "Second"])
        XCTAssertEqual(reader.posts[0], original)
        XCTAssertEqual(reader.posts.map(\.id), [-1, -2])
        XCTAssertNil(reader.nextPageURL)
        XCTAssertFalse(reader.isLoadingMore)
        await reader.loadNextPage()
        XCTAssertEqual(reader.posts.count, 2)
    }

    func testConcurrentEarlierAndLaterPagesKeepDistinctFallbackIDs() async {
        let middle = Self.document("Middle").replacingOccurrences(of: "**Page:** 1", with: "**Page:** 2")
            + "\n\n[Previous page](?page=1)\n\n[Next page](?page=3)"
        let reader = MarkdownTopicReader(url: url, markdown: middle) { requested in
            let number = TopicPagination.pageNumber(requested)!
            await Task.yield()
            return Self.document(number == 1 ? "Earlier" : "Later")
                .replacingOccurrences(of: "**Page:** 1", with: "**Page:** \(number)")
        }
        async let earlier: Void = reader.loadPreviousPage()
        async let later: Void = reader.loadNextPage()
        _ = await (earlier, later)
        XCTAssertEqual(reader.posts.map(\.markdown), ["Earlier", "Middle", "Later"])
        XCTAssertEqual(Set(reader.posts.map(\.id)).count, 3)
        XCTAssertNil(reader.previousPageURL)
        XCTAssertNil(reader.nextPageURL)
    }

    func testConcurrentRequestsAreCoalescedAndFailureRequiresRetry() async {
        let fetcher = ControlledMarkdownPages()
        let reader = MarkdownTopicReader(url: url, markdown: page("First", next: 2)) { url in
            try await fetcher.fetch(url)
        }
        let request = Task { await reader.loadNextPage() }
        await fetcher.waitForRequest()
        await reader.loadNextPage()
        let requestCount = await fetcher.count
        XCTAssertEqual(requestCount, 1)
        await fetcher.complete(.failure(URLError(.notConnectedToInternet)))
        await request.value
        XCTAssertEqual(reader.posts.map(\.markdown), ["First"])
        XCTAssertNotNil(reader.loadMoreError)
        XCTAssertFalse(reader.hasCompleteTopic)
        await reader.loadNextPage()
        let countAfterFailure = await fetcher.count
        XCTAssertEqual(countAfterFailure, 1)
        let retry = Task { await reader.loadNextPage(retrying: true) }
        await fetcher.waitForRequest()
        await fetcher.complete(.success(Self.document("Second")))
        await retry.value
        XCTAssertEqual(reader.posts.count, 2)
        XCTAssertNil(reader.loadMoreError)
    }

    func testCancelledRequestDoesNotAppendOrLoseNextPage() async {
        let fetcher = ControlledMarkdownPages()
        let reader = MarkdownTopicReader(url: url, markdown: page("First", next: 2)) { url in
            try await fetcher.fetch(url)
        }
        let request = Task { await reader.loadNextPage() }
        await fetcher.waitForRequest()
        request.cancel()
        await fetcher.complete(.success(Self.document("Second")))
        await request.value
        XCTAssertEqual(reader.posts.count, 1)
        XCTAssertNotNil(reader.nextPageURL)
        XCTAssertNil(reader.loadMoreError)
        XCTAssertFalse(reader.isLoadingMore)
    }

    func testRepeatedNextLinkEndsPagination() async {
        let reader = MarkdownTopicReader(url: url, markdown: page("First", next: 2)) { _ in
            Self.document("Second") + "\n\n[Next page](https://example.com/t/topic/123.md?page=2)"
        }
        await reader.loadNextPage()
        XCTAssertEqual(reader.posts.count, 2)
        XCTAssertNil(reader.nextPageURL)
        XCTAssertFalse(reader.hasCompleteTopic)
    }

    func testFooterNavigationIsRemovedAndRelativeNextURLIsResolved() {
        let markdown = Self.document("Body") + "\n\n[Previous page](/t/topic/123.md?page=1)\n\n[Next page](/t/topic/123.md?page=3)"
        let document = MarkdownTopicDocument(markdown: markdown, baseURL: url)
        XCTAssertEqual(document.posts.first?.markdown, "Body")
        XCTAssertEqual(document.nextPageURL?.absoluteString, "https://example.com/t/topic/123.md?page=3")
    }

    func testNavigationInsideCodeOrOrdinaryPostsIsPreserved() {
        let example = "```\n[Next page](https://example.com/t/topic/123.md?page=2)\n```"
        let document = MarkdownTopicDocument(markdown: Self.document(example), baseURL: url)
        XCTAssertNil(document.nextPageURL)
        XCTAssertEqual(document.posts.first?.markdown, example)
        let ordinary = MarkdownTopicDocument(markdown: "[Next page](https://example.com/t/topic/123.md?page=2)", baseURL: url)
        XCTAssertNil(ordinary.nextPageURL)
    }

    func testOnlyForwardPagesOfTheSameTopicAreFollowed() {
        for candidate in ["https://other.com/t/topic/123.md?page=2", "https://example.com/t/other/456.md?page=2",
                          "https://example.com/t/topic/123.md?page=1", "http://example.com/t/topic/123.md?page=2"] {
            XCTAssertNil(TopicPagination.nextURL(URL(string: candidate), for: url, after: 1))
        }
    }

    func testLoadThresholdIsOneViewportFromTheEnd() {
        XCTAssertFalse(TopicPagination.isNearEnd(contentHeight: 3000, visibleBottom: 1499, viewportHeight: 750))
        XCTAssertFalse(TopicPagination.isNearEnd(contentHeight: 3000, visibleBottom: 2249, viewportHeight: 750))
        XCTAssertTrue(TopicPagination.isNearEnd(contentHeight: 3000, visibleBottom: 2250, viewportHeight: 750))
        XCTAssertTrue(TopicPagination.isNearEnd(contentHeight: 500, visibleBottom: 750, viewportHeight: 750))
        XCTAssertFalse(TopicPagination.isNearEnd(contentHeight: 0, visibleBottom: 0, viewportHeight: 0))
    }

    func testCachedTotalsUpdateAcrossPaginationAndLoadingStates() async {
        let fetcher = ControlledMarkdownPages()
        let first = Self.document(Self.post("alice", "First"))
            + "\n\n[Next page](https://example.com/t/topic/123.md?page=2)"
        let reader = MarkdownTopicReader(url: url, markdown: first) { url in
            try await fetcher.fetch(url)
        }
        XCTAssertNil(reader.participantCount)
        XCTAssertNil(reader.replyCount)

        let nextTask = Task { await reader.loadNextPage() }
        await fetcher.waitForRequest()
        XCTAssertTrue(reader.isLoadingMore)
        XCTAssertNil(reader.participantCount)
        XCTAssertNil(reader.replyCount)

        await fetcher.complete(.success(
            Self.document(Self.post("bob", "Second") + "\n\n---\n\n" + Self.post("Alice", "Third"))
                .replacingOccurrences(of: "**Page:** 1", with: "**Page:** 2")
        ))
        await nextTask.value

        XCTAssertEqual(reader.participantCount, 2)
        XCTAssertEqual(reader.replyCount, 2)
        XCTAssertEqual(reader.posts.map(\.segments.count), [1, 1, 1])
    }

    private func page(_ body: String, next: Int) -> String {
        Self.document(body) + "\n\n[Next page](https://example.com/t/topic/123.md?page=\(next))"
    }

    private nonisolated static func document(_ body: String) -> String {
        "# Topic\n\n**URL:** https://example.com/t/topic/123\n**Page:** 1\n\n\(body)"
    }
}

private actor ControlledMarkdownPages {
    private var pending: CheckedContinuation<String, any Error>?
    private(set) var count = 0

    func fetch(_ url: URL) async throws -> String {
        count += 1
        return try await withCheckedThrowingContinuation { pending = $0 }
    }

    func waitForRequest() async {
        while pending == nil { await Task.yield() }
    }

    func complete(_ result: Result<String, any Error>) {
        pending?.resume(with: result)
        pending = nil
    }
}
