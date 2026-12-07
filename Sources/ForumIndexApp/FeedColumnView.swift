import ForumIndexCore
import SwiftUI

struct FeedColumnView: View {
    let destination: ReaderDestination
    let store: ReaderStore
    let bookmarks: BookmarkStore
    let openedTopics: OpenedTopicsStore
    let feedScrollMemory: FeedScrollMemory
    let highlightedTopicID: TopicPresentationID?
    let detailSession: TopicDetailSession?
    let detailDestinationID: String?
    let isDetailEmpty: Bool
    let usesRegularSplitLayout: Bool
    let onActivate: (Topic, [Topic], ReaderDestination) -> Void
    let onAbout: (TopicAboutRoute) -> Void
    let onToggleBookmark: (Topic) -> Void
    let onReport: (Int, String) -> Void

    var body: some View {
        switch store.feedState(for: destination) {
        case .initialLoading:
            TopicListSkeleton(destinationID: destination.id)
        case .empty:
            FeedUnavailableView(
                title: "No conversations",
                message: "No trending topics were found in this category.",
                retryTitle: "Refresh",
                action: { await store.refreshFeed(destination) }
            )
        case let .failed(rows, message) where rows.isEmpty:
            FeedUnavailableView(
                title: "Couldn’t load conversations",
                message: message,
                retryTitle: "Try Again",
                action: { await store.refreshFeed(destination) }
            )
        case let .failed(rows, message):
            topicList(rows, failureMessage: message)
        case let .loaded(rows), let .refreshing(rows):
            topicList(rows)
        }
    }

    @ViewBuilder
    private func topicList(_ topics: [Topic], failureMessage: String? = nil) -> some View {
        let firstPresentationID = topics.first?.presentationID
        let list = FeedScrollReader(destinationID: destination.id, memory: feedScrollMemory) { scrollProxy, restorer in
            List {
                if let failureMessage {
                    FeedFailureBanner(message: failureMessage) {
                        Task { await store.refreshFeed(destination) }
                    }
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                }
                ForEach(topics, id: \.presentationID) { topic in
                    let saved = topic.presentableURL.map { bookmarks.contains(url: $0) } ?? false
                    let isHighlighted = highlightedTopicID == topic.presentationID
                    TopicRow(
                        topic: topic,
                        isOpened: openedTopics.contains("\(topic.forum.id):\(topic.id)"),
                        isHighlighted: isHighlighted,
                        action: { onActivate(topic, topics, destination) }
                    )
                    .id(topic.presentationID)
#if os(iOS)
                    .background {
                        if topic.presentationID == firstPresentationID {
                            FeedScrollProbe(restorer: restorer)
                        }
                    }
#endif
                    .contextMenu {
                        Button("About", systemImage: "info.circle") {
                            onAbout(TopicAboutRoute(topic: topic, topics: topics, destination: destination))
                        }
                        .accessibilityIdentifier("topic-context-about")
                        if topic.presentableURL != nil {
                            Button { onToggleBookmark(topic) } label: {
                                Label(saved ? "Remove Bookmark" : "Bookmark", systemImage: saved ? "bookmark.fill" : "bookmark")
                            }
                            .accessibilityIdentifier("topic-context-star")
                        }
                        Menu("Report", systemImage: "exclamationmark.bubble") {
                            Button("Not interesting for me") { onReport(topic.id, "not_interesting") }
                                .accessibilityIdentifier("topic-report-not-interesting")
                            Button("Low quality") { onReport(topic.id, "low_quality") }
                                .accessibilityIdentifier("topic-report-low-quality")
                            Button("Inappropriate") { onReport(topic.id, "inappropriate") }
                                .accessibilityIdentifier("topic-report-inappropriate")
                            Button("Wrong subject") { onReport(topic.id, "wrong_subject") }
                                .accessibilityIdentifier("topic-report-wrong-subject")
                        }
                    }
                    .listRowSeparator(.visible, edges: .bottom)
                    .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
#if os(macOS)
                    .alignmentGuide(.listRowSeparatorTrailing) { dimensions in dimensions.width }
#endif
                    .listRowBackground(isHighlighted ? Color.accentColor.opacity(0.09) : Color.clear)
                    .listRowInsets(EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16))
                }
                if store.canLoadNextPage(for: destination) {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                        .task(id: store.loadedPage(for: destination)) {
                            await store.loadNextPage(for: destination)
                        }
                        .accessibilityLabel("Loading more conversations")
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Color("BrandBackground"), ignoresSafeAreaEdges: [])
#if os(macOS)
            .onChange(of: highlightedTopicID) { _, id in
                if let id { scrollProxy.scrollTo(id) }
            }
#else
            .onChange(of: highlightedTopicID) { _, id in
                if usesRegularSplitLayout, let id { scrollProxy.scrollTo(id) }
            }
#endif
            .onChange(of: detailSession?.currentID) { _, currentID in
                guard detailDestinationID == destination.id, let currentID,
                      detailSession?.hasPaged == true else { return }
                // Position the underlying list before an interactive Back transition reveals it.
                scrollProxy.scrollTo(currentID, anchor: .center)
            }
            .onAppear {
                guard isDetailEmpty, detailDestinationID == destination.id,
                      let session = detailSession, session.hasPaged else { return }
                scrollProxy.scrollTo(session.currentID, anchor: .center)
            }
            .onChange(of: isDetailEmpty) { _, returned in
                guard returned, detailDestinationID == destination.id,
                      let session = detailSession, session.hasPaged else { return }
                scrollProxy.scrollTo(session.currentID, anchor: .center)
            }
        }

#if os(iOS)
        list.refreshable { await store.refreshFeed(destination) }
#else
        list
#endif
    }
}

struct FeedUnavailableView: View {
    let title: String
    let message: String
    let retryTitle: String
    let action: @MainActor () async -> Void

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: "text.bubble")
        } description: {
            Text(message)
        } actions: {
            Button(retryTitle) { Task { await action() } }
        }
    }
}
