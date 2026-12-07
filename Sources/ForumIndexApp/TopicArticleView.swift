import ForumIndexCore
import SwiftUI

struct TopicArticleView: View {
    let title: String
    let publishedAt: Date?
    let replyCount: Int?
    let externalSignals: [ExternalSignal]
    @Bindable var reader: MarkdownTopicReader
    let url: URL
    var safeAreaInsets = EdgeInsets()
    let isActive: Bool
    var onReadPost: (MarkdownPost, Date?) -> Void = { _, _ in }
    var onBeginning: () -> Void = {}
    @State private var didPosition = false
    @State private var hasScrolled = false
    @State private var isNearStart = false
    @State private var isScrollIdle = true
    @State private var showsStickyTitle = false
    @State private var scrollTracker = ArticleScrollTracker()
    @State private var prependAnchor: Int?
    @State private var isRestoringPrevious = false
    @State private var previousRetry = 0
    @State private var attemptedPreviousRetry = 0
    @State private var showsSummary = false
    @State private var isNearEnd = false
    @State private var retryCount = 0
    @State private var attemptedRetry = 0
    @State private var selectedImage: TopicImage?
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.readerTypography) private var typography
#if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.iPadCommandBridge) private var iPadCommandBridge
    @State private var scrollRegistrationID = UUID()
#endif
    @State private var scrollPosition = ScrollPosition()
#if os(macOS)
    @ScaledMetric(relativeTo: .body) private var metadataFontSize = 15.0
#endif

    var body: some View {
        VStack(spacing: 0) {
            if reader.previousPageURL != nil || reader.initialPostID != nil {
                HStack {
                    Spacer()
                    Button("Back to top", systemImage: "arrow.up.to.line", action: onBeginning)
                        .font(.subheadline)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 8)
                }
            }
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        VStack(alignment: .leading, spacing: 12) {
                            TopicTitleElement(title: title)
                                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { scrollTracker.titleHeight = $0 }
                            ViewThatFits(in: .horizontal) {
                                HStack(spacing: 12) {
                                    TopicAuthorByline(
                                        post: reader.startsTopic ? reader.posts.first : nil,
                                        publishedAt: publishedAt ?? (reader.startsTopic ? reader.posts.first?.publishedAt : nil)
                                    )
                                    Spacer(minLength: 8)
                                    summaryButton
                                }
                                VStack(alignment: .leading, spacing: 4) {
                                    TopicAuthorByline(
                                        post: reader.startsTopic ? reader.posts.first : nil,
                                        publishedAt: publishedAt ?? (reader.startsTopic ? reader.posts.first?.publishedAt : nil)
                                    )
                                    summaryButton.frame(maxWidth: .infinity, alignment: .trailing)
                                }
                            }
#if os(macOS)
                            .font(.system(size: metadataFontSize))
#else
                            .font(.caption)
#endif
                            .foregroundStyle(.secondary)
                            .accessibilityElement(children: .contain)
                            .accessibilityIdentifier("topic-preview-details")
                            if !externalSignals.isEmpty {
                                ExternalSignalLinks(signals: externalSignals)
                            }
                        }
                        if showsSummary, let summary = reader.summary {
                            VStack(alignment: .leading, spacing: 16) {
                                Text("AI-generated summary")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .accessibilityAddTraits(.isHeader)
                                TopicMarkdownContent(
                                    segments: reader.summarySegments.isEmpty
                                        ? MarkdownOnebox.segments(in: summary)
                                        : reader.summarySegments,
                                    baseURL: url
                                )
                            }
                            .padding(16)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color("BrandSurface"), in: RoundedRectangle(cornerRadius: 12))
                            .accessibilityIdentifier("topic-ai-summary")
                        }
                        if reader.previousPageURL != nil {
                            HStack {
                                if reader.isLoadingPrevious { ProgressView() }
                                Button(reader.loadPreviousError == nil ? "Load earlier replies" : "Retry earlier replies") {
                                    previousRetry += 1
                                }
                            }
                            .accessibilityIdentifier("topic-earlier-replies")
                        }
                        ForEach(reader.posts) { post in
                            VStack(alignment: .leading, spacing: 16) {
                                if post.postNumber == reader.firstUnreadPostNumber, reader.firstUnreadPostNumber != nil {
                                    Text("New replies since last read".uppercased())
#if os(macOS)
                                        .font(.system(size: metadataFontSize))
#else
                                        .font(.subheadline)
#endif
                                        .tracking(2)
                                        .foregroundStyle(.secondary)
                                        .multilineTextAlignment(.center)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 12)
                                        .accessibilityAddTraits(.isHeader)
                                        .accessibilityLabel("New replies since last read")
                                        .accessibilityIdentifier("topic-first-unread")
                                        .accessibilityValue("Post \(post.postNumber ?? 0)")
                                }
                                if reader.startsTopic, post.id == reader.posts.first?.id {
                                    TopicMarkdownContent(segments: post.segments, baseURL: url)
                                    if let count = reader.replyCount ?? replyCount, count > 0 {
                                        VStack(alignment: .leading, spacing: 12) {
                                            Divider()
                                            Text("\(count) \(count == 1 ? "reply" : "replies")")
                                                .font(.subheadline)
                                                .foregroundStyle(.secondary)
                                                .accessibilityAddTraits(.isHeader)
                                                .accessibilityIdentifier("topic-replies-heading")
                                        }
                                        .padding(.top, 8)
                                    }
                                } else {
#if os(macOS)
                                    Divider()
#else
                                    Divider().overlay(Color("BrandSurface"))
#endif
                                    TopicPostView(post: post, baseURL: url)
                                }
                                TopicReadMarker(post: post, isActive: isActive && didPosition && !reader.isLoadingPrevious) {
                                    recordRead($0)
                                }
                            }
                            .id(post.id)
                            .onGeometryChange(for: CGRect.self) { geometry in
                                geometry.frame(in: .scrollView(axis: .vertical))
                            } action: { frame in
                                guard isActive, reader.previousPageURL != nil else { return }
                                if frame.maxY > 0 && frame.minY < scrollTracker.pageGeometry.viewportHeight {
                                    scrollTracker.visiblePostFrames[post.id] = frame
                                } else {
                                    scrollTracker.visiblePostFrames.removeValue(forKey: post.id)
                                }
                            }
                            .onDisappear {
                                scrollTracker.visiblePostFrames.removeValue(forKey: post.id)
                            }
                        }
                        if reader.isLoadingMore {
                            ProgressView("Loading more replies…")
                                .frame(maxWidth: .infinity)
                                .accessibilityIdentifier("topic-loading-more")
                        } else if let error = reader.loadMoreError {
                            VStack(spacing: 8) {
                                Text(error).foregroundStyle(.secondary)
                                Button("Retry") { retryCount += 1 }
                            }
                            .frame(maxWidth: .infinity)
                        }
                        if reader.hasCompleteTopic {
                            TopicReaderFooter(title: title, replyCount: reader.replyCount ?? replyCount,
                                              participantCount: reader.participantCount, url: url)
                        }
                    }
                    .textual.inlineStyle(
                        .gitHub
                            .code(.monospaced, .fontScale(0.85), .backgroundColor(Color("BrandSurface")))
                            .link(.foregroundColor(.accentColor))
                    )
                    .textual.blockQuoteStyle(TopicBlockQuoteStyle())
                    .textual.thematicBreakStyle(TopicThematicBreakStyle())
                    .textual.tableStyle(TopicTableStyle())
                    .textual.tableCellStyle(TopicTableCellStyle())
                    .modifier(ReaderTypographyModifier())
                    .textual.structuredTextStyle(.gitHub)
                    .textual.imageAttachmentLoader(BoundedImageAttachmentLoader(relativeTo: url))
                    .textual.textSelection(.enabled)
                    .environment(\.openURL, OpenURLAction { destination in
                        if let image = TopicImage(link: destination) {
                            selectedImage = image
                        } else {
                            openURL(destination)
                        }
                        return .handled
                    })
                    .frame(maxWidth: 720, alignment: .leading)
                    .padding(.leading, safeAreaInsets.leading + typography.inset)
                    .padding(.trailing, safeAreaInsets.trailing + typography.inset)
                    .padding(.top, 20)
                    .padding(.bottom, 20)
#if os(macOS)
                    // Keep the last link above the floating share, bookmark, and dismiss controls.
                    .padding(.bottom, safeAreaInsets.bottom + 110)
#else
                    .padding(.bottom, safeAreaInsets.bottom + (horizontalSizeClass == .regular ? 96 : 0))
#endif
                    .frame(maxWidth: .infinity)
                }
                .scrollPosition($scrollPosition)
                .task {
                    if let id = reader.initialPostID { proxy.scrollTo(id, anchor: .top) }
                    didPosition = true
                }
                .onChange(of: reader.posts.first?.id) { _, _ in
                    if let anchor = prependAnchor {
                        // Restore the existing reply after inserting content above it.
                        proxy.scrollTo(anchor, anchor: .top)
                        prependAnchor = nil
                    }
                }
                .onScrollGeometryChange(for: Bool.self) { geometry in
                    geometry.visibleRect.minY < 150
                } action: { _, nearStart in isNearStart = nearStart }
#if os(macOS)
                .background(MacMarkdownPageKeys(isActive: isActive, scroll: scrollPage))
                .focusedSceneValue(\.markdownScroll, isActive ? MacMarkdownScrollAction(scroll: scrollPage) : nil)
#else
                .onChange(of: isActive, initial: true) { _, active in
                    if active {
                        iPadCommandBridge?.registerMarkdownScroll(id: scrollRegistrationID, scroll: scrollPage)
                    } else {
                        iPadCommandBridge?.unregisterMarkdownScroll(id: scrollRegistrationID)
                    }
                }
                .onDisappear {
                    iPadCommandBridge?.unregisterMarkdownScroll(id: scrollRegistrationID)
                }
#endif
                .onScrollGeometryChange(for: Bool.self) { geometry in
                    TopicPagination.isNearEnd(
                        contentHeight: geometry.contentSize.height,
                        visibleBottom: geometry.visibleRect.maxY,
                        viewportHeight: geometry.containerSize.height
                    )
                } action: { _, nearEnd in
                    isNearEnd = nearEnd
                }
                .onScrollPhaseChange { _, phase in
                    scrollTracker.scrollPhase = phase
                    if phase == .interacting, !hasScrolled {
                        hasScrolled = true
                    }
                    let idle = phase == .idle
                    if isScrollIdle != idle {
                        isScrollIdle = idle
                    }
                }
                .onScrollGeometryChange(for: TitleScrollGeometry.self) { geometry in
                    TitleScrollGeometry(offset: geometry.visibleRect.minY,
                                        contentHeight: geometry.contentSize.height,
                                        viewportHeight: geometry.containerSize.height)
                } action: { _, geometry in
                    guard isActive else { return }
                    scrollTracker.pageGeometry = geometry
                    scrollTracker.titleVisibility.update(
                        offset: geometry.offset, titleBottom: scrollTracker.titleHeight + 12,
                        contentHeight: geometry.contentHeight, viewportHeight: geometry.viewportHeight,
                        isScrolling: scrollTracker.scrollPhase == .interacting || scrollTracker.scrollPhase == .decelerating
                    )
                    let nextVisible = scrollTracker.titleVisibility.isVisible
                    if showsStickyTitle != nextVisible {
                        showsStickyTitle = nextVisible
                    }
                }
                .accessibilityIdentifier("topic-markdown-preview")
                .overlay(alignment: .top) {
                    if isActive && showsStickyTitle {
                        TopicTitleElement(title: title, isCompact: true)
                            .frame(maxWidth: 720, alignment: .leading)
                            .padding(.leading, safeAreaInsets.leading + typography.inset)
                            .padding(.trailing, safeAreaInsets.trailing + typography.inset)
                            .padding(.vertical, 12)
                            .frame(maxWidth: .infinity)
                            .background(Color("BrandBackground"))
                            .overlay(alignment: .bottom) { Divider() }
                            .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                    }
                }
                .clipped()
                .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: showsStickyTitle)
                .onChange(of: isActive) { _, _ in
                    scrollTracker.titleVisibility = TopicTitleVisibility()
                    if showsStickyTitle {
                        showsStickyTitle = false
                    }
                }
                .task(id: TopicPaginationRequest(url: isActive && didPosition && isNearEnd ? reader.nextPageURL : nil, retry: retryCount)) {
                    guard isActive, didPosition, isNearEnd else { return }
                    let retrying = retryCount != attemptedRetry
                    if !hasScrolled && !retrying {
                        // Allow initial StructuredText layout to settle before auto-loading page 2.
                        try? await Task.sleep(for: .milliseconds(100))
                        guard !Task.isCancelled, isActive, isNearEnd else { return }
                    }
                    attemptedRetry = retryCount
                    await reader.loadNextPage(retrying: retrying)
                }
                .task(id: TopicPaginationRequest(
                    url: isActive && didPosition && isScrollIdle && (hasScrolled && isNearStart || previousRetry > 0)
                        ? reader.previousPageURL : nil,
                    retry: previousRetry
                )) {
                    guard isActive, didPosition, isScrollIdle, !isRestoringPrevious,
                          hasScrolled && isNearStart || previousRetry != attemptedPreviousRetry else { return }
                    isRestoringPrevious = true
                    defer { isRestoringPrevious = false }
                    let retrying = previousRetry != attemptedPreviousRetry
                    attemptedPreviousRetry = previousRetry
                    let anchor = scrollTracker.visiblePostFrames.min { $0.value.minY < $1.value.minY }
                    let restoration = anchor?.key ?? reader.posts.first?.id
                    let previousFirstID = reader.posts.first?.id
                    prependAnchor = restoration
                    await reader.loadPreviousPage(retrying: retrying)
                    if reader.loadPreviousError != nil || reader.posts.first?.id == previousFirstID {
                        prependAnchor = nil
                    }
                    // The posts-change handler restores the anchor after SwiftUI sees
                    // the new rows. A task yield can precede that update when parsing is async.
                }
            }
        }
        .background(Color("BrandBackground"), ignoresSafeAreaEdges: [])
#if os(macOS)
        .sheet(item: $selectedImage) { TopicImageLightbox(image: $0) }
#else
        .fullScreenCover(item: $selectedImage) { TopicImageLightbox(image: $0) }
#endif
    }

    private func recordRead(_ post: MarkdownPost) {
        guard isActive, didPosition, !reader.isLoadingPrevious else { return }
        if let number = post.postNumber {
            guard number > reader.readThrough else { return }
            reader.readThrough = number
        }
        var date = post.publishedAt
        if reader.nextPageURL == nil, post.id == reader.posts.last?.id, let latest = reader.latestReplyAt {
            date = max(date ?? .distantPast, latest)
        }
        onReadPost(post, date)
    }

    @ViewBuilder
    private var summaryButton: some View {
        if reader.summary != nil {
            Button {
                showsSummary.toggle()
            } label: {
                Text(showsSummary ? "Hide AI summary" : "AI summary")
                    .fixedSize()
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.accentColor)
            .accessibilityValue(showsSummary ? "Expanded" : "Collapsed")
            .accessibilityIdentifier("topic-summary-toggle")
        }
    }

    private func scrollPage(_ direction: Int) {
        guard isActive else { return }
        let pageGeometry = scrollTracker.pageGeometry
        let distance = max(0, pageGeometry.viewportHeight - 60)
        let maximum = max(0, pageGeometry.contentHeight - pageGeometry.viewportHeight)
        let target = min(maximum, max(0, pageGeometry.offset + CGFloat(direction) * distance))
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
            scrollPosition.scrollTo(y: target)
        }
    }
}

private final class ArticleScrollTracker {
    var titleVisibility = TopicTitleVisibility()
    var pageGeometry = TitleScrollGeometry(offset: 0, contentHeight: 0, viewportHeight: 0)
    var titleHeight: CGFloat = 0
    var scrollPhase: ScrollPhase = .idle
    var visiblePostFrames: [Int: CGRect] = [:]
}

private struct TitleScrollGeometry: Equatable {
    let offset: CGFloat
    let contentHeight: CGFloat
    let viewportHeight: CGFloat
}
