import ForumIndexCore
import SwiftUI

struct BookmarkReaderView: View {
    let bookmark: Bookmark
    @Bindable var signals: SignalStore
    let bookmarks: BookmarkStore
    @State private var preloader = WebPagePreloader()

    var body: some View {
        GeometryReader { geometry in
            WebPageSheet(
                preloader: preloader,
                signals: signals,
                bookmark: bookmark,
                topic: bookmark.topic,
                bookmarks: bookmarks,
                safeAreaInsets: geometry.safeAreaInsets
            )
            .ignoresSafeArea(.container)
        }
        .task {
            // Older bookmarks may not contain topic metadata; use the in-app web view.
            if bookmark.topic?.usesMarkdownReader != true {
                preloader.preload(bookmark.url)
            }
        }
        .onDisappear { preloader.clear() }
    }
}
