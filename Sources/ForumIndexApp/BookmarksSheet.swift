import ForumIndexCore
import SwiftUI

struct BookmarksSheet: View {
    @Bindable var signals: SignalStore
    let bookmarks: BookmarkStore
    @Environment(\.dismiss) private var dismiss
    @State private var selectedBookmark: Bookmark?

    var body: some View {
        NavigationStack {
            Group {
                if bookmarks.bookmarks.isEmpty {
                    ContentUnavailableView(
                        "No Bookmarks",
                        systemImage: "bookmark",
                        description: Text("Topics you bookmark will appear here.")
                    )
                } else {
                    List {
                        ForEach(bookmarks.bookmarks) { bookmark in
                            Button {
                                bookmarks.markOpened(bookmark)
                                selectedBookmark = bookmark
                                if let topicID = bookmark.topicID {
                                    Task { await signals.reportAction(topicID: topicID, action: "read", active: true) }
                                }
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text(bookmark.title).foregroundStyle(.primary)
                                        if bookmark.hasUnreadReplies {
                                            Circle().fill(Color.accentColor).frame(width: 6, height: 6)
                                                .accessibilityHidden(true)
                                        }
                                    }
                                    Text(ForumPresentation.displayName(bookmark.forumName))
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityValue(bookmark.hasUnreadReplies ? "New replies" : "Read")
                            .accessibilityHint("Opens in the app reader")
                            .accessibilityIdentifier("bookmark-\(bookmark.id)")
                        }
                        .onDelete(perform: delete)
                    }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                BookmarkTrackingNote()
            }
            .navigationTitle("Bookmarks")
#if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
#endif
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Label("Bookmarks", systemImage: "bookmark")
                        .labelStyle(.titleAndIcon)
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
#if os(iOS)
        .fullScreenCover(item: $selectedBookmark) { bookmark in
            BookmarkReaderView(bookmark: bookmark, signals: signals, bookmarks: bookmarks)
        }
#else
        .sheet(item: $selectedBookmark) { bookmark in
            BookmarkReaderView(bookmark: bookmark, signals: signals, bookmarks: bookmarks)
        }
        .frame(minWidth: 420, minHeight: 480)
#endif
    }

    private func delete(at offsets: IndexSet) {
        let deletedTopicIDs = bookmarks.remove(at: offsets)
        for topicID in deletedTopicIDs {
            Task { await signals.reportAction(topicID: topicID, action: "starred", active: false) }
        }
    }
}
