import ForumIndexCore
import SwiftUI

struct MarkdownTopicPreview: View {
    let topic: Topic
    let url: URL
    @Bindable var preloader: WebPagePreloader
    var safeAreaInsets = EdgeInsets()
    var isSelectedTopic = true
    @State private var hasBeenSelected = false
    var onPageChange: (URL, String) -> Void = { _, _ in }
    var savedBookmark: Bookmark? = nil
    var onReadPost: (MarkdownPost, Date?) -> Void = { _, _ in }
    var onResume: (TopicResumeClient.Target) -> Void = { _ in }
    var isFocusedReader = false
    var focusBackTitle: String? = nil
    var toggleFocusMode: (() -> Void)? = nil
    @State private var skipResume = false
    @State private var pages: [MarkdownPreviewPage] = []
    @State private var usesWebView = false
    @State private var fullPageURL: URL?
    @State private var loadID = UUID()
    @Environment(\.openURL) private var openURL

    private var currentURL: URL { pages.last?.url ?? url }
    private var currentTitle: String { title(for: pages.last) }
    private var backAction: (() -> Void)? {
        guard pages.count > 1 else { return nil }
        return { goBack() }
    }

    var body: some View {
        VStack(spacing: 0) {
            TopicForumHeader(forum: topic.forum, isFullPageReady: preloader.isReady,
                             usesWebView: usesWebView, toggleView: toggleView,
                             goBack: backAction, safeAreaInsets: safeAreaInsets,
                             focusBackTitle: focusBackTitle,
                             onExitFocus: (isFocusedReader && pages.count <= 1) ? toggleFocusMode : nil,
                             isFocusedReader: isFocusedReader,
                             toggleFocusMode: toggleFocusMode)
            ZStack {
                // Keep a bounded window of recent articles mounted so Back restores their reader and scroll position.
                let mountedStartIndex = max(0, pages.count - 3)
                ForEach(Array(pages.enumerated()), id: \.element.id) { index, page in
                    if index >= mountedStartIndex, let reader = page.reader, isSelectedTopic || hasBeenSelected {
                        TopicArticleView(
                            title: title(for: page),
                            publishedAt: page.url == url ? topic.publishedAt : nil,
                            replyCount: page.url == url ? topic.replyCount : nil,
                            externalSignals: page.url == url ? topic.externalSignals : [],
                            reader: reader, url: page.url,
                            safeAreaInsets: safeAreaInsets,
                            isActive: isSelectedTopic && page.id == pages.last?.id && !usesWebView,
                            onReadPost: { post, date in
                                if page.url == url { onReadPost(post, date) }
                            },
                            onBeginning: startAtBeginning
                        )
                        .environment(\.openURL, OpenURLAction(handler: openMarkdownLink))
                        .opacity(page.id == pages.last?.id && !usesWebView ? 1 : 0)
                        .allowsHitTesting(page.id == pages.last?.id && !usesWebView)
                        .accessibilityHidden(page.id != pages.last?.id || usesWebView)
                    }
                }
                if (pages.last?.reader == nil || (!isSelectedTopic && !hasBeenSelected)) && !usesWebView {
                    Group {
                        if let error = pages.last?.error {
                            ContentUnavailableView {
                                Label("Couldn’t load the preview", systemImage: "exclamationmark.circle")
                            } description: {
                                Text(error)
                            } actions: {
                                Button("Retry") { loadID = UUID() }
                                if savedBookmark != nil { Button("Back to top", systemImage: "arrow.up.to.line", action: startAtBeginning) }
                                Button("View full page", action: showFullTopic)
                            }
                        } else {
                            ProgressView("Loading topic…")
                                .accessibilityIdentifier("topic-loading")
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                if usesWebView && (isSelectedTopic || preloader.currentURL != nil) {
                    fullPage
                }
            }
        }
        .background(Color("BrandBackground"), ignoresSafeAreaEdges: [])
        .task(id: "\(loadID)-\(isSelectedTopic)") { await load() }
        .onChange(of: isSelectedTopic, initial: true) { _, selected in
            if selected {
                hasBeenSelected = true
                if usesWebView { preloader.preload(fullPageURL ?? currentURL) }
            }
        }
        .onChange(of: currentURL) { notifyPageChange() }
        .onChange(of: currentTitle) { notifyPageChange() }
    }

    private var fullPage: some View {
        ZStack {
            PreloadedWebView(webView: preloader.webView, contentInsets: EdgeInsets(
                top: 0, leading: safeAreaInsets.leading, bottom: 0, trailing: safeAreaInsets.trailing
            ))
                .accessibilityIdentifier("topic-html-preview")
                .opacity(preloader.isReady ? 1 : 0)
                .allowsHitTesting(preloader.isReady)
                .accessibilityHidden(!preloader.isReady)
            if !preloader.isReady {
                if preloader.loadError != nil {
                    ContentUnavailableView {
                        Label("Couldn’t load this topic", systemImage: "exclamationmark.circle")
                    } actions: {
                        Button("Retry") { preloader.retry() }
                    }
                } else {
                    ProgressView("Loading topic…")
                }
            }
        }
    }

    private func startAtBeginning() {
        skipResume = true
        usesWebView = false
        pages = [MarkdownPreviewPage(url: currentURL)]
        loadID = UUID()
    }

    private func toggleView() {
        if usesWebView {
            usesWebView = false
            if pages.last?.reader == nil { startAtBeginning() }
        } else {
            showFullTopic()
        }
    }

    private func showFullTopic() {
        showPage(currentURL)
    }

    private func openMarkdownLink(_ destination: URL) -> OpenURLAction.Result {
        guard let destination = WebNavigationPolicy.acceptedURL(
            URL(string: destination.relativeString, relativeTo: currentURL)?.absoluteURL
        ) else { return .discarded }
        if WebNavigationPolicy.externalURL(destination, relativeTo: currentURL) != nil {
            openURL(destination)
        } else {
            guard destination != currentURL else { return .handled }
            pages.append(MarkdownPreviewPage(url: destination))
            usesWebView = false
            loadID = UUID()
        }
        return .handled
    }

    private func showPage(_ destination: URL) {
        usesWebView = true
        fullPageURL = destination
        if isSelectedTopic {
            preloader.preload(destination)
            if preloader.loadError != nil { preloader.retry() }
        }
    }

    private func goBack() {
        guard pages.count > 1 else { return }
        pages.removeLast()
        usesWebView = false
        loadID = UUID()
    }

    private func title(for page: MarkdownPreviewPage?) -> String {
        guard let page, page.url != url else { return topic.title }
        return page.reader?.title ?? "Linked page"
    }

    private func notifyPageChange() {
        onPageChange(currentURL, currentTitle)
    }

    private static func fetchResumeJSON(_ url: URL) async throws -> Data {
#if DEBUG
        if ProcessInfo.processInfo.environment["FORUM_INDEX_UI_TESTING"] == "1",
           let json = ProcessInfo.processInfo.environment["FORUM_INDEX_UI_TEST_RESUME_JSON"],
           let pages = try? JSONDecoder().decode([String: String].self, from: Data(json.utf8)),
           let response = pages[url.absoluteString] {
            return Data(response.utf8)
        }
#endif
        return try await TopicResumeClient.fetchJSON(url)
    }

    private static func fetchPage(_ url: URL) async throws -> String {
#if DEBUG
        if ProcessInfo.processInfo.environment["FORUM_INDEX_UI_TESTING"] == "1",
           let json = ProcessInfo.processInfo.environment["FORUM_INDEX_UI_TEST_MARKDOWN_PAGES"],
           let pages = try? JSONDecoder().decode([String: String].self, from: Data(json.utf8)),
           let markdown = pages[url.absoluteString] {
            return markdown
        }
#endif
        return try await TopicMarkdownClient().fetch(url: url)
    }

    private static func fetchInitialPage(_ url: URL) async throws -> String {
#if DEBUG
        if ProcessInfo.processInfo.environment["FORUM_INDEX_UI_TESTING"] == "1",
           let fixture = ProcessInfo.processInfo.environment["FORUM_INDEX_UI_TEST_MARKDOWN"] {
            return fixture
        }
#endif
        return try await fetchPage(url)
    }

    private func load() async {
        if pages.isEmpty { pages.append(MarkdownPreviewPage(url: url)) }
        guard let page = pages.last else { return }
        if page.reader != nil { return }
        pages[pages.count - 1].error = nil
        do {
            if page.url == url, let savedBookmark, savedBookmark.hasUnreadReplies, !skipResume {
                guard isSelectedTopic else { return }
                let client = TopicResumeClient(fetch: Self.fetchResumeJSON)
                let target = try await client.target(for: savedBookmark)
                if topic.usesConvertedMarkdown {
                    try Task.checkCancellation()
                    guard pages.last?.id == page.id else { return }
                    showPage(TopicResumeClient.originalURL(for: target, topicURL: url))
                    return
                }
                let markdown = try await Self.fetchPage(target.pageURL)
                try Task.checkCancellation()
                guard pages.last?.id == page.id else { return }
                let document = try await MarkdownTopicDocument.parse(markdown: markdown, baseURL: target.pageURL)
                try Task.checkCancellation()
                guard pages.last?.id == page.id else { return }
                let reader = MarkdownTopicReader(url: target.pageURL, document: document, fetch: Self.fetchPage)
                if let number = target.postNumber {
                    guard let firstUnread = reader.posts.first(where: { $0.postNumber == number }) else {
                        throw URLError(.resourceUnavailable)
                    }
                    reader.initialPostID = firstUnread.id
                    reader.firstUnreadPostNumber = firstUnread.postNumber
                }
                reader.readThrough = target.readThrough
                reader.latestReplyAt = target.latestReplyAt
                pages[pages.count - 1].reader = reader
                onResume(target)
                return
            }
            let readerURL = page.url == url ? (topic.readerMarkdownURL ?? page.url) : page.url
            let fetch: @Sendable (URL) async throws -> String = page.url == url ? Self.fetchInitialPage : Self.fetchPage
            let document = try await TopicDocumentCache.shared.load(url: readerURL, fetch: fetch)
            try Task.checkCancellation()
            guard pages.last?.id == page.id else { return }
            pages[pages.count - 1].reader = MarkdownTopicReader(url: readerURL, document: document, fetch: Self.fetchPage)
        } catch {
            // Dismissing a preview must not start a background web navigation.
            guard !Task.isCancelled, pages.last?.id == page.id else { return }
            pages[pages.count - 1].error = error.localizedDescription
            if page.url == url && (savedBookmark?.hasUnreadReplies != true || skipResume) { showFullTopic() }
        }
    }
}
