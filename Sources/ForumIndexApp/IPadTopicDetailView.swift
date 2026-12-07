#if os(iOS)
import ForumIndexCore
import SwiftUI

/// Renders one inline iPad selection using a pane-shared web preloader.
struct IPadTopicDetailView: View {
    let bookmark: Bookmark
    @Bindable var preloader: WebPagePreloader
    @Bindable var signals: SignalStore
    let bookmarks: BookmarkStore
    let safeAreaInsets: EdgeInsets
    let isFocusedReader: Bool
    let focusBackTitle: String?
    let toggleFocusMode: () -> Void
    let dismiss: () -> Void

    var body: some View {
        WebPageSheet(
            preloader: preloader,
            signals: signals,
            bookmark: bookmark,
            topic: bookmark.topic,
            bookmarks: bookmarks,
            safeAreaInsets: safeAreaInsets,
            dismissAction: dismiss,
            isSelected: true,
            isFocusedReader: isFocusedReader,
            focusBackTitle: focusBackTitle,
            toggleFocusMode: toggleFocusMode
        )
        .task(id: bookmark.id) {
            if bookmark.topic?.usesMarkdownReader == true {
                preloader.clear()
            } else {
                preloader.preload(bookmark.url)
            }
        }
    }
}
#endif
