import ForumIndexCore
import SwiftUI

struct WebActionButtonStyle: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, macOS 26.0, *) {
            content.buttonStyle(.glass)
        } else {
            content.buttonStyle(.bordered)
        }
    }
}

struct WebPageSheet: View {
    @Bindable var preloader: WebPagePreloader
    @Bindable var signals: SignalStore
    let bookmark: Bookmark
    let topic: Topic?
    let bookmarks: BookmarkStore
    var safeAreaInsets = EdgeInsets()
    var dismissAction: (() -> Void)? = nil
    var isSelected = true
    var isFocusedReader = false
    var focusBackTitle: String? = nil
    var toggleFocusMode: (() -> Void)? = nil
    var onPreviousTopic: (() -> Void)? = nil
    var onNextTopic: (() -> Void)? = nil
    @State private var linkedBookmark: Bookmark?
    @State private var externalURLOwner = UUID()
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    private var isBookmarked: Bool {
        bookmarks.contains(id: currentBookmark.id)
    }

    private var currentBookmark: Bookmark { linkedBookmark ?? bookmark }

    var body: some View {
        ZStack {
            if let topic, topic.usesMarkdownReader {
                MarkdownTopicPreview(
                    topic: topic,
                    url: bookmark.url,
                    preloader: preloader,
                    safeAreaInsets: safeAreaInsets,
                    isSelectedTopic: isSelected,
                    onPageChange: updateDisplayedPage,
                    savedBookmark: bookmarks.bookmark(for: bookmark.url),
                    onReadPost: { post, date in
                        bookmarks.recordProgress(url: bookmark.url, postNumber: post.postNumber, date: date)
                    },
                    onResume: { target in
                        bookmarks.recordProgress(
                            url: bookmark.url,
                            postNumber: target.readThrough,
                            date: target.postNumber == nil ? target.latestReplyAt : nil
                        )
                        bookmarks.recordActivity(url: bookmark.url, date: target.latestReplyAt)
                    },
                    isFocusedReader: isFocusedReader,
                    focusBackTitle: focusBackTitle,
                    toggleFocusMode: toggleFocusMode
                )
                .id(bookmark.url)
            } else if isSelected || preloader.currentURL != nil {
                PreloadedWebView(webView: preloader.webView, contentInsets: safeAreaInsets,
                                 headerColor: preloader.headerColor)
                    .preference(key: WebHeaderStylePreference.self, value: preloader.headerUsesLightStatusBar)
                    .opacity(preloader.isReady ? 1 : 0)
                    .allowsHitTesting(preloader.isReady)
                    .accessibilityHidden(!preloader.isReady)

                if !preloader.isReady {
                    loadingContent
                }
            } else {
                loadingContent
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.background)
        .overlay(alignment: .top) {
            if let toggleFocusMode, topic?.usesMarkdownReader != true {
                HStack {
                    if isFocusedReader {
                        Button(action: toggleFocusMode) {
                            Label(focusBackTitle ?? "Topics", systemImage: "chevron.left")
                                .font(.subheadline.weight(.medium))
                        }
                        .modifier(WebActionButtonStyle())
                        .buttonBorderShape(.capsule)
                        .controlSize(.regular)
                        .accessibilityIdentifier("ipad-focus-back")
                        .accessibilityLabel("Back to \(focusBackTitle ?? "Topics")")
                    }
                    Spacer()
                    Button(
                        isFocusedReader ? "Exit full screen reader" : "Expand reader",
                        systemImage: isFocusedReader ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                        action: toggleFocusMode
                    )
                    .labelStyle(.iconOnly)
                    .modifier(WebActionButtonStyle())
                    .buttonBorderShape(.circle)
                    .controlSize(.large)
                    .accessibilityIdentifier("topic-header-focus-toggle")
                    .accessibilityValue(isFocusedReader ? "Full screen" : "Split view")
                }
                .padding(.top, safeAreaInsets.top + 10)
                .padding(.leading, safeAreaInsets.leading + 14)
                .padding(.trailing, safeAreaInsets.trailing + 14)
            }
        }
        .overlay(alignment: .leading) {
            if let onPreviousTopic {
                Button(action: onPreviousTopic) {
                    Image(systemName: "chevron.left")
                }
                .accessibilityLabel("Previous topic")
                .modifier(WebActionButtonStyle())
                .buttonBorderShape(.circle)
                .controlSize(.large)
                .padding(.leading, safeAreaInsets.leading + 18)
                .accessibilityIdentifier("ipad-focus-previous")
            }
        }
        .overlay(alignment: .trailing) {
            if let onNextTopic {
                Button(action: onNextTopic) {
                    Image(systemName: "chevron.right")
                }
                .accessibilityLabel("Next topic")
                .modifier(WebActionButtonStyle())
                .buttonBorderShape(.circle)
                .controlSize(.large)
                .padding(.trailing, safeAreaInsets.trailing + 18)
                .accessibilityIdentifier("ipad-focus-next")
            }
        }
        .overlay(alignment: .bottomTrailing) {
            TopicPreviewActions(
                url: currentBookmark.url, isBookmarked: isBookmarked,
                toggleBookmark: toggleBookmark, dismiss: { if let dismissAction { dismissAction() } else { dismiss() } }
            )
            .padding(.trailing, safeAreaInsets.trailing + 14)
            .padding(.bottom, safeAreaInsets.bottom + 40)
        }
        .presentationDragIndicator(.hidden)
        .task(id: "\(bookmark.url)-\(isSelected)") {
            guard isSelected else { return }
            bookmarks.markOpened(bookmark)
        }
        .onChange(of: bookmark.url) { linkedBookmark = nil }
        .onAppear {
            preloader.setOpenExternalURL({ url in openURL(url) }, owner: externalURLOwner)
        }
        .onDisappear {
            preloader.clearOpenExternalURL(owner: externalURLOwner)
        }
#if os(macOS)
        .frame(minWidth: 420, minHeight: 480)
        .focusedSceneValue(\.topicStar, isSelected ? MacTopicStarAction(isStarred: isBookmarked, toggle: toggleBookmark) : nil)
#endif
    }

    private func toggleBookmark() {
        let current = currentBookmark
        let active = bookmarks.toggle(current)
        if let topicID = current.topicID {
            Task { await signals.reportAction(topicID: topicID, action: "starred", active: active) }
        }
    }

    private func updateDisplayedPage(url: URL, title: String) {
        linkedBookmark = url == bookmark.url ? nil
            : Bookmark(title: title, url: url, forumName: bookmark.forumName)
    }

    @ViewBuilder
    private var loadingContent: some View {
        if let error = preloader.loadError {
            VStack(spacing: 14) {
                Image(systemName: "exclamationmark.circle")
                    .font(.title2)
                Text("Couldn’t load this topic")
                    .font(.headline)
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                Button("Retry") { preloader.retry() }
            }
            .padding(32)
        } else {
            ProgressView("Loading topic…")
                .accessibilityIdentifier("topic-loading")
        }
    }
}
