#if os(macOS)
import ForumIndexCore
import SwiftUI

struct MacBookmarksList: View {
    let bookmarks: BookmarkStore
    let selectedBookmarkID: String?
    let onSelect: (Bookmark) -> Void
    let onDelete: (Bookmark) -> Void

    var body: some View {
        let items = bookmarks.bookmarks
        if items.isEmpty {
            ContentUnavailableView("No Bookmarks", systemImage: "bookmark",
                                   description: Text("Topics you bookmark will appear here."))
                .safeAreaInset(edge: .bottom, spacing: 0) { BookmarkTrackingNote() }
        } else {
            ScrollViewReader { proxy in
                List(items) { bookmark in
                    Button {
                        onSelect(bookmark)
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(bookmark.title).font(.system(size: 15, weight: .semibold))
                                if bookmark.hasUnreadReplies {
                                    Circle().fill(Color.accentColor).frame(width: 6, height: 6)
                                        .accessibilityHidden(true)
                                }
                            }
                            Text(ForumPresentation.displayName(bookmark.forumName))
                                .font(.system(size: 13)).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .padding(.vertical, 8)
                    }
                    .accessibilityValue(bookmark.hasUnreadReplies ? "New replies" : "Read")
                    .id(bookmark.id)
                    .accessibilityIdentifier("mac-bookmark-\(bookmark.id)")
                    .buttonStyle(.plain)
                    .listRowBackground(selectedBookmarkID == bookmark.id ? Color.accentColor.opacity(0.09) : Color.clear)
                    .accessibilityAddTraits(selectedBookmarkID == bookmark.id ? .isSelected : [])
                    .contextMenu {
                        Button("Remove Bookmark", systemImage: "bookmark.slash") {
                            onDelete(bookmark)
                        }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    BookmarkTrackingNote()
                }
                .onChange(of: selectedBookmarkID) { _, id in
                    if let id { proxy.scrollTo(id) }
                }
            }
        }
    }
}
#endif
