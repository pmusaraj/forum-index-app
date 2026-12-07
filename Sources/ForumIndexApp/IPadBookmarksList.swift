#if os(iOS)
import ForumIndexCore
import SwiftUI

struct IPadBookmarksList: View {
    let bookmarks: BookmarkStore
    let selectedBookmarkID: String?
    let safeAreaBottom: CGFloat
    let onSelect: (Bookmark) -> Void
    let onDelete: (Bookmark) -> Void
    @ScaledMetric(relativeTo: .headline) private var titleFontSize = 15.0
    @ScaledMetric(relativeTo: .footnote) private var forumFontSize = 13.0

    var body: some View {
        let items = bookmarks.bookmarks
        Group {
            if items.isEmpty {
                ContentUnavailableView(
                    "No Bookmarks",
                    systemImage: "bookmark",
                    description: Text("Topics you bookmark will appear here.")
                )
            } else {
                ScrollViewReader { proxy in
                    List {
                        ForEach(items) { bookmark in
                            let selected = selectedBookmarkID == bookmark.id
                            Button {
                                onSelect(bookmark)
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack(spacing: 7) {
                                        Text(bookmark.title)
                                            .font(.system(size: titleFontSize, weight: .semibold))
                                            .foregroundStyle(.primary)
                                            .multilineTextAlignment(.leading)
                                        if bookmark.hasUnreadReplies {
                                            Circle()
                                                .fill(Color.accentColor)
                                                .frame(width: 6.5, height: 6.5)
                                                .accessibilityHidden(true)
                                        }
                                    }
                                    Text(ForumPresentation.displayName(bookmark.forumName))
                                        .font(.system(size: forumFontSize))
                                        .foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .id(bookmark.id)
                            .buttonStyle(.plain)
                            .listRowBackground(selected ? Color.accentColor.opacity(0.09) : Color.clear)
                            .listRowInsets(EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 16))
                            .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
                            .accessibilityIdentifier("bookmark-\(bookmark.id)")
                            .accessibilityValue(bookmark.hasUnreadReplies ? "New replies" : "Read")
                            .accessibilityAddTraits(selected ? .isSelected : [])
                            .contextMenu {
                                Button("Remove Bookmark", systemImage: "bookmark.slash") {
                                    onDelete(bookmark)
                                }
                            }
                        }
                        .onDelete { offsets in
                            for index in offsets {
                                onDelete(items[index])
                            }
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .background(Color("BrandBackground"), ignoresSafeAreaEdges: [])
                    .onChange(of: selectedBookmarkID) { _, id in
                        if let id { proxy.scrollTo(id) }
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            BookmarkTrackingNote()
                .padding(.bottom, safeAreaBottom)
                .background(.bar)
        }
        .background(Color("BrandBackground"), ignoresSafeAreaEdges: [])
    }
}
#endif
