#if os(macOS)
import ForumIndexCore
import SwiftUI

/// Renders one macOS detail selection using a pane-shared web preloader.
struct MacTopicDetailView: View {
    let bookmark: Bookmark
    @Bindable var preloader: WebPagePreloader
    @Bindable var signals: SignalStore
    let bookmarks: BookmarkStore
    let dismiss: () -> Void

    var body: some View {
        WebPageSheet(
            preloader: preloader,
            signals: signals,
            bookmark: bookmark,
            topic: bookmark.topic,
            bookmarks: bookmarks,
            dismissAction: dismiss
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
