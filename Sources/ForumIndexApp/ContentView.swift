import ForumIndexCore
import Foundation
import SwiftUI
#if os(iOS)
import UIKit
#endif

private let deviceNameOverrideKey = DeviceIdentity.overrideKey

private func subjectDisplayName(_ destination: ReaderDestination) -> String {
    if case let .discovered(feed) = destination { return feed.name }
    let name = switch destination.slug.lowercased() {
    case "technology": "Tech"
    case "web-dev": "Web Development"
    default: destination.parentName
    }
    return ForumPresentation.displayName(name)
}

private enum SheetRoute: Identifiable {
    case web(Bookmark, topic: Topic)
    case about(TopicAboutRoute)
    case bookmarks
    case signals
    case keyboardShortcuts

    var id: String {
        switch self {
        case .web: "web"
        case .about: "about"
        case .bookmarks: "bookmarks"
        case .signals: "signals"
        case .keyboardShortcuts: "keyboard-shortcuts"
        }
    }
}

struct ContentView: View {
    @AppStorage(AppAppearance.defaultsKey) private var appearance: AppAppearance = .auto
    @Environment(\.readerTypography) private var typography
    @State private var webHeaderUsesLightStatusBar: Bool?
#if os(iOS)
    @State private var systemColorScheme: ColorScheme?
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
#endif
    @Environment(\.colorScheme) private var colorScheme

    private var readerColorScheme: ColorScheme {
#if os(iOS)
        appearance.colorScheme ?? systemColorScheme ?? colorScheme
#else
        appearance.colorScheme ?? colorScheme
#endif
    }

    @Environment(\.scenePhase) private var scenePhase
    @Bindable var model: ReaderSceneModel
    @State private var activation = TopicActivationState()
    @State private var sheetRoute: SheetRoute?
    @State private var pendingAboutTopic: TopicAboutRoute?
    @State private var showingSubjectPicker = false
    @State private var reportError: String?
    @State private var pageID: String?
    @State private var pageSelectionTask: Task<Void, Never>?
    @State private var detailPath: [TopicDetailRoute] = []
    @State private var detailSession: TopicDetailSession?
    @State private var detailDestinationID: String?
    @State private var feedScrollMemory = FeedScrollMemory()
    @State private var highlightedTopicID: TopicPresentationID?
    @State private var showingStarred = false
    @State private var selectedBookmark: Bookmark?
    @State private var detailPreloader = WebPagePreloader()

#if os(macOS)
    @State private var showingMacSidebar = true
#else
    @State private var isWideSidebarVisible = true
    @State private var isOverlaySidebarPresented = false
    @State private var isFocusedReader = false
    @State private var iPadCommandBridge = IPadReaderCommandBridge()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
#endif

    private var usesRegularSplitLayout: Bool {
#if os(iOS)
        horizontalSizeClass == .regular
#else
        false
#endif
    }

    @ViewBuilder
    private var platformContent: some View {
#if os(macOS)
        macReader
#else
        if usesRegularSplitLayout {
            iPadReader
        } else {
            navigationContent
        }
#endif
    }

    private var navigationContent: some View {
        NavigationStack(path: $detailPath) {
            Group {
                switch model.store.taxonomyState {
                case .initialLoading:
                    ProgressView("Loading topics…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                case .emptyTaxonomy:
                    FeedUnavailableView(
                        title: "No topics yet",
                        message: "There are no active topic areas for this week.",
                        retryTitle: "Refresh",
                        action: { await model.store.refreshTaxonomy() }
                    )
                case let .failed(message):
                    FeedUnavailableView(
                        title: "Couldn’t load topics",
                        message: message,
                        retryTitle: "Try Again",
                        action: { await model.store.retryTaxonomy() }
                    )
                case .loaded, .refreshing:
                    GeometryReader { proxy in
                        reader
                            .frame(width: proxy.size.width, height: proxy.size.height)
                            .clipped()
                    }
                }
            }
            .background(Color("BrandBackground").ignoresSafeArea())
#if os(iOS)
            .navigationTitle("Topics")
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: TopicDetailRoute.self) { _ in
                if let session = detailSession {
                    GeometryReader { geometry in
                        TopicPager(count: session.topics.count, selectedIndex: session.currentIndex, onSelect: detailDidSelect,
                                   onHeaderStyleChange: { webHeaderUsesLightStatusBar = $0 }) { index in
                            TopicDetailPage(topic: session.topics[index], isSelected: index == session.currentIndex, signals: model.signalStore,
                                            bookmarks: model.bookmarks, safeAreaInsets: geometry.safeAreaInsets,
                                            goBack: { detailPath = [] })
                                .environment(\.colorScheme, readerColorScheme)
                                .environment(\.readerTypography, typography)
                        }
                        .ignoresSafeArea(.container)
                    }
                    .onDisappear { webHeaderUsesLightStatusBar = nil }
                    .toolbar(.hidden, for: .navigationBar)
                }
            }
#else
            .navigationTitle("Forum Index")
            .toolbar {
                ToolbarItem {
                    bookmarksButton
                }
                ToolbarItem {
                    signalSettingsButton
                }
                ToolbarItem {
                    Button {
                        Task { await model.store.refreshFeed() }
                    } label: {
                        Label("Refresh topics", systemImage: "arrow.clockwise")
                    }
                    .keyboardShortcut("r", modifiers: .command)
                    .disabled(model.store.selectedDestination == nil || model.store.feedState.kind == .refreshing)
                    .help("Refresh the current topic list")
                }
            }
#endif
        }
    }

    var body: some View {
        platformContent
#if os(iOS)
        // Website contrast controls system chrome only. Native content follows the chosen appearance.
        .environment(\.colorScheme, readerColorScheme)
        .background(SystemAppearanceObserver(colorScheme: $systemColorScheme))
        .preferredColorScheme(
            (detailPath.isEmpty && !isFocusedReader) ? appearance.colorScheme
                : (webHeaderUsesLightStatusBar.map { $0 ? .dark : .light } ?? appearance.colorScheme)
        )
        .onChange(of: horizontalSizeClass) { _, sizeClass in
            if sizeClass == .regular {
                if !detailPath.isEmpty, let session = detailSession {
                    selectedBookmark = bookmark(for: session.currentTopic)
                    highlightedTopicID = session.currentID
                    detailPath = []
                    activation.dismissPresentation()
                }
            } else {
                isFocusedReader = false
                isOverlaySidebarPresented = false
                showingStarred = false
                if let id = model.store.selectedDestination?.id {
                    pageID = id
                }
            }
        }
#else
        .preferredColorScheme(appearance.colorScheme)
#endif
        .task {
#if DEBUG
            if ProcessInfo.processInfo.environment["FORUM_INDEX_UI_TEST_RESET_APPEARANCE"] == "1" {
                appearance = .auto
            }
            if ProcessInfo.processInfo.environment["FORUM_INDEX_UI_TEST_RESET_BOOKMARKS"] == "1" {
                model.bookmarks.reset()
            }
            if let fixture = ProcessInfo.processInfo.environment["FORUM_INDEX_UI_TEST_BOOKMARKS"] {
                model.bookmarks.reload(from: Data(fixture.utf8))
            }
            if ProcessInfo.processInfo.environment["FORUM_INDEX_UI_TEST_RESET_SUBJECTS"] == "1" {
                model.subjectStore.reset()
                pageID = nil
            }
            if ProcessInfo.processInfo.environment["FORUM_INDEX_UI_TEST_RESET_OPENED_TOPICS"] == "1" {
                model.openedTopics.reset()
            }
            if ProcessInfo.processInfo.environment["FORUM_INDEX_UI_TEST_RESET_DEVICE_NAME"] == "1" {
                UserDefaults.standard.removeObject(forKey: deviceNameOverrideKey)
            }
            if ProcessInfo.processInfo.environment["FORUM_INDEX_UI_TEST_OPEN_SETTINGS"] == "1" {
                sheetRoute = .signals
            }
#endif
            await model.launchOnce()
        }
        .task(id: "\(scenePhase)-\(model.bookmarks.bookmarkIDsSignature)") {
            guard scenePhase == .active else { return }
            while !Task.isCancelled {
                await model.bookmarks.refreshReplies()
                do { try await Task.sleep(for: .seconds(Bookmark.replyCheckInterval)) } catch { return }
            }
        }
        .task(id: model.signalStore.forYouEligible) {
            await model.store.setForYouEligible(model.signalStore.forYouEligible)
            model.subjectStore.introduceForYouIfNeeded(forYouEligible: model.signalStore.forYouEligible)
        }
        .onChange(of: model.store.parentDestinations.filter(\.isDiscovered).map(\.id), initial: true) { _, ids in
            model.subjectStore.introduceDiscoveredFeeds(ids, available: model.store.parentDestinations)
        }
        .task(id: subjectPreloadID) {
            await model.store.preloadNextSubject(in: visibleParentDestinations)
        }
        .onChange(of: detailPath) { _, path in
            if path.isEmpty, let session = detailSession {
                highlightedTopicID = session.currentID
                activation.dismissPresentation()
            }
        }
        .onChange(of: selectedBookmark?.id) { _, id in
            if id == nil {
                detailPreloader.clear()
            }
        }
        .onChange(of: model.store.selectedDestination?.id, initial: true) { _, destinationID in
            let wasPresentingWebPage = activation.presentedURL != nil
            activation.destinationDidChange(to: destinationID)
            if wasPresentingWebPage, activation.presentedURL == nil {
                sheetRoute = nil
            }
            model.preloader.clear()
        }
        .sheet(item: $sheetRoute, onDismiss: {
            activation.dismissPresentation()
            model.preloader.clear()
            if let route = pendingAboutTopic {
                pendingAboutTopic = nil
                activate(route.topic, in: route.topics, destination: route.destination)
            }
        }) { route in
            switch route {
            case let .about(about):
                TopicAboutSheet(topic: about.topic) {
                    pendingAboutTopic = about
                    sheetRoute = nil
                }
            case let .web(bookmark, topic):
                GeometryReader { geometry in
                    WebPageSheet(
                        preloader: model.preloader,
                        signals: model.signalStore,
                        bookmark: bookmark,
                        topic: topic,
                        bookmarks: model.bookmarks,
                        safeAreaInsets: geometry.safeAreaInsets
                    )
                    .ignoresSafeArea(.container)
                }
            case .keyboardShortcuts:
                MacKeyboardShortcutsView()
            case .bookmarks:
                BookmarksSheet(signals: model.signalStore, bookmarks: model.bookmarks)
            case .signals:
                SignalEnrollmentView(
                    colorScheme: readerColorScheme,
                    statsCache: model.statsCache,
                    signals: model.signalStore
                )
#if os(iOS)
                    .presentationDetents([.fraction(0.9)])
                    .presentationDragIndicator(.visible)
                    .presentationBackground(.thickMaterial)
#endif
            }
        }
#if os(iOS)
        .popover(isPresented: Binding(
            get: { !usesRegularSplitLayout && showingSubjectPicker },
            set: { showingSubjectPicker = $0 }
        )) {
            subjectPicker
                // NavigationStack has no intrinsic size when presented in an iPad popover.
                .frame(width: horizontalSizeClass == .regular ? 380 : nil,
                       height: horizontalSizeClass == .regular ? 620 : nil)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
#endif
        .alert("Report failed", isPresented: Binding(
            get: { reportError != nil },
            set: { if !$0 { reportError = nil } }
        )) {
            Button("OK") { reportError = nil }
        } message: {
            Text(reportError ?? "")
        }
    }

    @ViewBuilder
    private var reader: some View {
        Group {
#if os(iOS)
            VStack(spacing: 0) {
                taxonomyHeader
                SubjectPager(destinations: pagerParentDestinations, selection: $pageID) { destination in
                    feedContent(for: destination)
                }
                .onChange(of: pageID) { _, destinationID in
                    pageSelectionTask?.cancel()
                    guard let destinationID,
                          destinationID != model.store.selectedDestination?.id,
                          let destination = model.store.parentDestinations.first(where: { $0.id == destinationID }) else { return }
                    pageSelectionTask = Task { @MainActor in
                        guard !Task.isCancelled, pageID == destinationID else { return }
                        await model.store.selectDestination(destination)
                    }
                }
                .onChange(of: pagerParentDestinations.map(\.id), initial: true) { _, destinationIDs in
                    guard let firstID = destinationIDs.first else { return }
                    let selectedID = model.store.selectedDestination?.id
                    let targetID = pageID == nil
                        ? firstID
                        : selectedID.flatMap { destinationIDs.contains($0) ? $0 : nil } ?? firstID
                    if pageID != targetID {
                        pageID = targetID
                    }
                }
            }
#else
            readerPage
#endif
        }
        .overlay(alignment: .topTrailing) {
            if model.store.taxonomyState == .refreshing || model.store.feedState.kind == .refreshing {
                ProgressView()
                    .controlSize(.small)
                    .padding(10)
                    .background(.regularMaterial, in: Capsule())
                    .padding()
                    .accessibilityLabel("Refreshing topics")
            }
        }
        .contentShape(Rectangle())
    }

    private var readerPage: some View {
        VStack(spacing: 0) {
            taxonomyHeader
            if let destination = model.store.selectedDestination {
                feedContent(for: destination)
            }
        }
        .onChange(of: visibleParentDestinations.map(\.id), initial: true) { oldIDs, newIDs in
            guard let firstID = newIDs.first,
                  oldIDs.isEmpty || model.store.selectedDestination.map({ !newIDs.contains($0.id) }) != false,
                  let destination = visibleParentDestinations.first(where: { $0.id == firstID }) else { return }
            select(destination)
        }
    }

    private var visibleParentDestinations: [ReaderDestination] {
        model.subjectStore.visibleDestinations(
            in: model.store.parentDestinations,
            forYouEligible: model.store.forYouEligible
        )
    }

    private var pagerParentDestinations: [ReaderDestination] {
        visibleParentDestinations
    }

    private var subjectPreloadID: String {
        ([model.store.selectedDestination?.id ?? "none"] + visibleParentDestinations.map(\.id))
            .joined(separator: "|")
    }

    private var taxonomyHeader: some View {
        VStack(alignment: .leading, spacing: 8) {
#if os(iOS)
            HStack {
                ForumIndexLogo()
                .accessibilityIdentifier("reader-title")
                Spacer()
                bookmarksButton
                signalSettingsButton
            }
#endif
            ScrollViewReader { proxy in
                let destinations = pagerParentDestinations
                chipRow(destinations) { destination in
                    model.store.selectedDestination?.id == destination.id
                } action: { destination in
                    select(destination)
                }
                .onChange(of: model.store.selectedDestination?.id, initial: true) { _, destinationID in
                    guard let destinationID,
                          let index = destinations.firstIndex(where: { $0.id == destinationID }) else { return }
                    withAnimation(.easeOut(duration: 0.2)) {
                        proxy.scrollTo(destinationID, anchor: index >= 3 ? .center : nil)
                    }
                }
            }
        }
        .padding(.horizontal)
        .padding(.top, 10)
        .padding(.bottom, 8)
    }

    private func chipRow(
        _ destinations: [ReaderDestination],
        selected: @escaping (ReaderDestination) -> Bool,
        action: @escaping (ReaderDestination) -> Void
    ) -> some View {
        HStack(spacing: 4) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 24) {
                    ForEach(destinations) { destination in
                        let isSelected = selected(destination)
                        let chipLabel = subjectDisplayName(destination)
                        Button {
                            action(destination)
                        } label: {
                            Text(chipLabel)
                                .font(.subheadline.weight(isSelected ? .semibold : .regular))
                                .lineLimit(1)
                                .foregroundStyle(Color.primary)
                                .padding(.vertical, 7)
                                .overlay(alignment: .bottom) {
                                    if isSelected {
                                        Capsule()
                                            .fill(Color.accentColor)
                                            .frame(height: 3)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                        .id(destination.id)
                        .accessibilityLabel(chipLabel)
                        .accessibilityValue(isSelected ? "Selected" : "Not selected")
                        .accessibilityHint("Shows topics in this category")
                    }
                }
            }

            Button { showingSubjectPicker = true } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.primary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Customize subjects and feeds")
            .accessibilityHint("Choose and reorder subjects and feeds")
        }
    }

    private var subjectPicker: some View {
        SubjectPickerView(
            destinations: model.store.parentDestinations,
            selectedIDs: Binding(
                get: { visibleParentDestinations.map(\.id) },
                set: { ids in
                    if let fallback = model.subjectStore.applySelection(
                        ids,
                        available: model.store.parentDestinations,
                        forYouEligible: model.store.forYouEligible,
                        selectedID: model.store.selectedDestination?.id
                    ) {
                        select(fallback)
                    }
                }
            ),
            displayName: subjectDisplayName
        )
    }

    private func feedContent(for destination: ReaderDestination) -> some View {
        FeedColumnView(
            destination: destination,
            store: model.store,
            bookmarks: model.bookmarks,
            openedTopics: model.openedTopics,
            feedScrollMemory: feedScrollMemory,
            highlightedTopicID: highlightedTopicID,
            detailSession: detailSession,
            detailDestinationID: detailDestinationID,
            isDetailEmpty: detailPath.isEmpty,
            usesRegularSplitLayout: usesRegularSplitLayout,
            onActivate: activate,
            onAbout: { sheetRoute = .about($0) },
            onToggleBookmark: toggleStar,
            onReport: report
        )
    }

    private func select(_ destination: ReaderDestination) {
#if os(iOS)
        if usesRegularSplitLayout {
            showingStarred = false
            selectedBookmark = nil
            detailSession = nil
            detailDestinationID = nil
            highlightedTopicID = nil
            isFocusedReader = false
            isOverlaySidebarPresented = false
            pageID = destination.id
            Task { await model.store.selectDestination(destination) }
        } else {
            pageID = destination.id
        }
#else
        showingStarred = false
        selectedBookmark = nil
        highlightedTopicID = nil
        Task { await model.store.selectDestination(destination) }
#endif
    }

    private func activate(_ topic: Topic, in topics: [Topic], destination: ReaderDestination) {
#if os(macOS)
        guard let bookmark = bookmark(for: topic) else { return }
        highlightedTopicID = topic.presentationID
        selectedBookmark = bookmark
        markOpened(topic)
#else
        if usesRegularSplitLayout {
            guard let bookmark = bookmark(for: topic) else { return }
            markOpened(topic)
            detailSession = TopicDetailSession(topics: topics, selectedID: topic.presentationID)
            detailDestinationID = destination.id
            highlightedTopicID = topic.presentationID
            selectedBookmark = bookmark
            return
        }
        let action = activation.activate(url: topic.presentableURL)
        switch action {
        case .none:
            model.preloader.clear()
        case .present:
            markOpened(topic)
            guard let session = TopicDetailSession(topics: topics, selectedID: topic.presentationID) else { return }
            detailSession = session
            detailDestinationID = destination.id
            highlightedTopicID = nil
            detailPath = [.topics]
        }
#endif
    }

    private func detailDidSelect(_ index: Int) {
        guard let session = detailSession else { return }
        session.select(index: index)
        highlightedTopicID = session.currentID
        markOpened(session.currentTopic)
    }

    private func markOpened(_ topic: Topic) {
        model.openedTopics.markOpened("\(topic.forum.id):\(topic.id)")
        Task { await model.signalStore.reportAction(topicID: topic.id, action: "read", active: true) }
    }

    private func bookmark(for topic: Topic) -> Bookmark? {
        guard let url = topic.presentableURL else { return nil }
        return Bookmark(title: topic.title, url: url, forumName: topic.forum.name, topicID: topic.id, topic: topic)
    }

    private func toggleStar(for topic: Topic) {
        guard let bookmark = bookmark(for: topic) else { return }
        let active = model.bookmarks.toggle(bookmark)
        Task { await model.signalStore.reportAction(topicID: topic.id, action: "starred", active: active) }
    }

    private func report(topicID: Int, action: String) {
        guard model.signalStore.isEnrolled else {
            sheetRoute = .signals
            return
        }
        Task {
            reportError = await model.signalStore.reportAction(topicID: topicID, action: action, active: true)
        }
    }

    private var bookmarksButton: some View {
        Button { sheetRoute = .bookmarks } label: {
            BookmarkIcon(hasUnreadReplies: model.bookmarks.hasUnreadReplies)
        }
        .frame(width: 44, height: 44)
        .accessibilityLabel("Show bookmarks")
        .accessibilityValue(model.bookmarks.hasUnreadReplies ? "New replies" : "No new replies")
    }

    private var signalSettingsButton: some View {
        Button { sheetRoute = .signals } label: {
            Image(systemName: "gearshape")
        }
        .frame(width: 44, height: 44)
        .accessibilityLabel("Settings")
        .accessibilityIdentifier("settings-button")
    }
}

#if os(macOS)
private extension ContentView {
    var macReader: some View {
        // AppKit hosts each pane separately, so each pane must ignore the title-bar
        // safe area. Applying ignoresSafeArea only to the split view leaves a gap.
        HSplitView {
            if showingMacSidebar {
                MacReaderSidebar(
                    destinations: visibleParentDestinations,
                    selectedID: showingStarred ? nil : model.store.selectedDestination?.id,
                    showingStarred: showingStarred,
                    hasUnreadBookmarks: model.bookmarks.hasUnreadReplies,
                    displayName: subjectDisplayName,
                    select: select,
                    showingSubjectPicker: $showingSubjectPicker,
                    showStarred: {
                        showingStarred = true
                        selectedBookmark = nil
                        highlightedTopicID = nil
                    },
                    showSettings: { sheetRoute = .signals },
                    subjectPicker: { subjectPicker.frame(width: 380, height: 620) }
                )
                .frame(minWidth: 170, idealWidth: 210, maxWidth: 280, maxHeight: .infinity)
                .background(Color("SidebarBackground"))
                .ignoresSafeArea(.container, edges: .top)
            }
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Button(showingMacSidebar ? "Hide Sidebar" : "Show Sidebar", systemImage: "sidebar.left") {
                        showingMacSidebar.toggle()
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .help("Toggle Sidebar (Control-Command-S)")
                    Group {
                        if showingStarred {
                            Label("Bookmarks", systemImage: "bookmark")
                        } else {
                            Text(model.store.selectedDestination.map(subjectDisplayName) ?? "Topics")
                        }
                    }
                        .font(.headline)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .gesture(WindowDragGesture())
                    if !showingStarred {
                        if model.store.feedState.kind == .refreshing {
                            ProgressView()
                                .controlSize(.small)
                                .frame(width: 16, height: 16)
                                .accessibilityLabel("Refreshing topics")
                        } else {
                            Button {
                                Task { await model.store.refreshFeed() }
                            } label: {
                                Label("Refresh Topics", systemImage: "arrow.clockwise")
                            }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.borderless)
                            .disabled(model.store.selectedDestination == nil)
                            .help("Refresh Topics (⌘R)")
                            .accessibilityIdentifier("mac-refresh-topics")
                        }
                    }
                }
                .padding(.leading, showingMacSidebar ? 16 : 92)
                .padding(.trailing, 16)
                .padding(.vertical, 10)
                Divider()
                Group {
                    if showingStarred {
                        MacBookmarksList(
                            bookmarks: model.bookmarks,
                            selectedBookmarkID: selectedBookmark?.id,
                            onSelect: openMacBookmark,
                            onDelete: removeMacBookmark
                        )
                    } else {
                        switch model.store.taxonomyState {
                        case .initialLoading:
                            ProgressView("Loading subjects…")
                        case .emptyTaxonomy:
                            FeedUnavailableView(
                                title: "No subjects yet",
                                message: "No topic areas are available.",
                                retryTitle: "Refresh",
                                action: { await model.store.refreshTaxonomy() }
                            )
                        case let .failed(message):
                            FeedUnavailableView(
                                title: "Couldn’t load subjects",
                                message: message,
                                retryTitle: "Try Again",
                                action: { await model.store.retryTaxonomy() }
                            )
                        case .loaded, .refreshing:
                            if let destination = model.store.selectedDestination {
                                feedContent(for: destination)
                                    .id(destination.id)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color("BrandBackground"))
            }
            .frame(minWidth: 330, idealWidth: 400, maxWidth: 530, maxHeight: .infinity)
            .background(Color("BrandBackground"))
            .ignoresSafeArea(.container, edges: .top)

            // Overlay content does not affect the split pane's preferred size.
            // Keep the same pane identity and sizing when selecting or dismissing a topic.
            Color("BrandBackground")
                .overlay {
                    if let selectedBookmark {
                        MacTopicDetailView(
                            bookmark: selectedBookmark,
                            preloader: detailPreloader,
                            signals: model.signalStore,
                            bookmarks: model.bookmarks
                        ) {
                            self.selectedBookmark = nil
                            highlightedTopicID = nil
                        }
                    } else {
                        ContentUnavailableView("Select a Topic", systemImage: "text.bubble",
                                               description: Text("Choose a conversation to start reading."))
                    }
                }
                .frame(minWidth: 420, idealWidth: 660, maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea(.container, edges: .top)
        }
        .toolbar(.visible, for: .windowToolbar)
        .toolbarBackground(.hidden, for: .windowToolbar)
        .ignoresSafeArea(.container, edges: .top)
        .focusedSceneValue(\.readerNavigation, sheetRoute == nil && !showingSubjectPicker
            ? MacReaderNavigationActions(
                moveTopic: moveMacTopic, moveSubject: moveMacSubject,
                refresh: { Task { await model.store.refreshFeed() } },
                canRefresh: !showingStarred && model.store.selectedDestination != nil && model.store.feedState.kind != .refreshing,
                showShortcuts: { sheetRoute = .keyboardShortcuts },
                toggleSidebar: { showingMacSidebar.toggle() },
                showSettings: { sheetRoute = .signals }
            )
            : nil)
        .onChange(of: visibleParentDestinations.map(\.id), initial: true) { oldIDs, ids in
            guard !showingStarred, let first = visibleParentDestinations.first,
                  oldIDs.isEmpty || model.store.selectedDestination.map({ !ids.contains($0.id) }) ?? true else { return }
            select(first)
        }
        .onDisappear {
            detailPreloader.clear()
        }
    }

    func moveMacTopic(_ offset: Int) {
        if showingStarred {
            let bookmarks = model.bookmarks.bookmarks
            guard !bookmarks.isEmpty else { return }
            let current = bookmarks.firstIndex { $0.id == selectedBookmark?.id }
            let next = current.map { min(max($0 + offset, 0), bookmarks.count - 1) } ?? 0
            guard current != next else { return }
            openMacBookmark(bookmarks[next])
        } else {
            guard let destination = model.store.selectedDestination else { return }
            let topics = model.store.feedState(for: destination).rows.filter { $0.presentableURL != nil }
            guard !topics.isEmpty else { return }
            let current = topics.firstIndex { $0.presentableURL == selectedBookmark?.url }
            let next = current.map { min(max($0 + offset, 0), topics.count - 1) } ?? 0
            guard current != next else { return }
            activate(topics[next], in: topics, destination: destination)
        }
    }

    func moveMacSubject(_ offset: Int) {
        let subjects = visibleParentDestinations
        guard !subjects.isEmpty else { return }
        let current = showingStarred ? nil : subjects.firstIndex { $0.id == model.store.selectedDestination?.id }
        let next = current.map { min(max($0 + offset, 0), subjects.count - 1) } ?? 0
        guard current != next else { return }
        select(subjects[next])
    }

    func openMacBookmark(_ bookmark: Bookmark) {
        selectedBookmark = bookmark
        model.bookmarks.markOpened(bookmark)
        if let topicID = bookmark.topicID {
            Task { await model.signalStore.reportAction(topicID: topicID, action: "read", active: true) }
        }
    }

    func removeMacBookmark(_ bookmark: Bookmark) {
        if selectedBookmark?.id == bookmark.id {
            selectedBookmark = nil
        }
        _ = model.bookmarks.toggle(bookmark)
        if let topicID = bookmark.topicID {
            Task { await model.signalStore.reportAction(topicID: topicID, action: "starred", active: false) }
        }
    }
}
#endif

#if os(iOS)
private struct IPadCommandState: Equatable {
    let isEnabled: Bool
    let canRefresh: Bool
    let isStarred: Bool
    let canStar: Bool
    let canToggleFocus: Bool
    let isFocusedReader: Bool
    let isWideLayout: Bool
}

private extension ContentView {
    var iPadReader: some View {
        GeometryReader { geometry in
            iPadReaderLayout(size: geometry.size, safeAreaInsets: geometry.safeAreaInsets)
                .ignoresSafeArea(.container)
        }
    }

    func iPadReaderLayout(size: CGSize, safeAreaInsets: EdgeInsets) -> some View {
        let isWideLayout = size.width >= 1080
        let commandState = IPadCommandState(
            isEnabled: sheetRoute == nil && !showingSubjectPicker,
            canRefresh: !showingStarred && model.store.selectedDestination != nil && model.store.feedState.kind != .refreshing,
            isStarred: selectedBookmark.map { model.bookmarks.contains(url: $0.url) } ?? false,
            canStar: selectedBookmark != nil,
            canToggleFocus: selectedBookmark != nil,
            isFocusedReader: isFocusedReader,
            isWideLayout: isWideLayout
        )
        return ZStack(alignment: .leading) {
            if isFocusedReader {
                focusedIPadReader(size: size, safeAreaInsets: safeAreaInsets)
            } else {
                iPadSplitColumns(size: size, safeAreaInsets: safeAreaInsets, isWideLayout: isWideLayout)

                if !isWideLayout && isOverlaySidebarPresented {
                    Color.black.opacity(0.24)
                        .ignoresSafeArea()
                        .onTapGesture { setOverlaySidebar(false) }

                    iPadSidebar(safeAreaInsets: safeAreaInsets)
                        .frame(width: 264)
                        .frame(maxHeight: .infinity)
                        .shadow(color: .black.opacity(0.18), radius: 24, x: 6, y: 0)
                        .transition(.move(edge: .leading))
                }
            }
        }
        .onChange(of: isWideLayout) { _, wide in
            if wide && isOverlaySidebarPresented {
                isOverlaySidebarPresented = false
            }
        }
        .onChange(of: selectedBookmark?.id) { _, id in
            if id == nil && isFocusedReader {
                isFocusedReader = false
            }
        }
        .onChange(of: visibleParentDestinations.map(\.id), initial: true) { oldIDs, ids in
            guard !showingStarred, let first = visibleParentDestinations.first,
                  oldIDs.isEmpty || model.store.selectedDestination.map({ !ids.contains($0.id) }) ?? true else { return }
            select(first)
        }
        .environment(\.iPadCommandBridge, iPadCommandBridge)
        .focusedSceneValue(\.iPadCommandBridge, iPadCommandBridge)
        .onChange(of: commandState, initial: true) { _, state in
            syncIPadCommandBridge(state)
        }
        .onDisappear {
            iPadCommandBridge.isEnabled = false
            detailPreloader.clear()
        }
    }

    func syncIPadCommandBridge(_ state: IPadCommandState) {
        if iPadCommandBridge.isEnabled != state.isEnabled {
            iPadCommandBridge.isEnabled = state.isEnabled
        }
        if iPadCommandBridge.canRefresh != state.canRefresh {
            iPadCommandBridge.canRefresh = state.canRefresh
        }
        if iPadCommandBridge.isStarred != state.isStarred {
            iPadCommandBridge.isStarred = state.isStarred
        }
        if iPadCommandBridge.canStar != state.canStar {
            iPadCommandBridge.canStar = state.canStar
        }
        if iPadCommandBridge.canToggleFocus != state.canToggleFocus {
            iPadCommandBridge.canToggleFocus = state.canToggleFocus
        }
        if iPadCommandBridge.isFocusedReader != state.isFocusedReader {
            iPadCommandBridge.isFocusedReader = state.isFocusedReader
        }
        iPadCommandBridge.onMoveTopic = moveIPadTopic
        iPadCommandBridge.onMoveSubject = moveIPadSubject
        iPadCommandBridge.onRefresh = { Task { await model.store.refreshFeed() } }
        iPadCommandBridge.onShowShortcuts = { sheetRoute = .keyboardShortcuts }
        iPadCommandBridge.onToggleSidebar = { toggleIPadSidebar(isWide: state.isWideLayout) }
        iPadCommandBridge.onShowSettings = { sheetRoute = .signals }
        iPadCommandBridge.onToggleFocusMode = { toggleIPadFocusMode() }
        iPadCommandBridge.onToggleBookmark = toggleIPadSelectedBookmark
    }

    func iPadFeedWidth(for width: CGFloat, isWideLayout: Bool) -> CGFloat {
        if isWideLayout && isWideSidebarVisible {
            return width >= 1280 ? 365 : 330
        }
        if isWideLayout {
            return 380
        }
        return min(340, max(285, floor(width * 0.34)))
    }

    func iPadSplitColumns(size: CGSize, safeAreaInsets: EdgeInsets, isWideLayout: Bool) -> some View {
        let sidebarWidth: CGFloat = size.width >= 1280 ? 232 : 216
        let feedWidth = iPadFeedWidth(for: size.width, isWideLayout: isWideLayout)
        return HStack(spacing: 0) {
            if isWideLayout && isWideSidebarVisible {
                iPadSidebar(safeAreaInsets: safeAreaInsets)
                    .frame(width: sidebarWidth)
                    .frame(maxHeight: .infinity)
                Divider()
            }

            iPadFeedColumn(safeAreaInsets: safeAreaInsets, isWideLayout: isWideLayout)
                .frame(width: feedWidth)
                .frame(maxHeight: .infinity)
                .background(Color("BrandBackground"))

            Divider()

            iPadDetailColumn(safeAreaInsets: safeAreaInsets)
        }
    }

    func iPadFeedColumn(safeAreaInsets: EdgeInsets, isWideLayout: Bool) -> some View {
        let showsSidebarToggle = !isWideLayout || !isWideSidebarVisible
        return VStack(spacing: 0) {
            HStack(spacing: 8) {
                if showsSidebarToggle {
                    Button("Show Sidebar", systemImage: "sidebar.left") {
                        toggleIPadSidebar(isWide: isWideLayout)
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
                    .accessibilityIdentifier("ipad-sidebar-toggle")
                }
                Group {
                    if showingStarred {
                        Label("Bookmarks", systemImage: "bookmark")
                    } else {
                        Text(model.store.selectedDestination.map(subjectDisplayName) ?? "Topics")
                    }
                }
                .font(.headline)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)

                if !showingStarred {
                    if model.store.feedState.kind == .refreshing {
                        ProgressView()
                            .controlSize(.small)
                            .frame(width: 44, height: 44)
                            .accessibilityLabel("Refreshing topics")
                    } else {
                        Button {
                            Task { await model.store.refreshFeed() }
                        } label: {
                            Label("Refresh Topics", systemImage: "arrow.clockwise")
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                        .disabled(model.store.selectedDestination == nil)
                        .accessibilityIdentifier("ipad-refresh-topics")
                    }
                }
            }
            .frame(height: 44)
            .padding(.leading, showsSidebarToggle ? 8 : 16)
            .padding(.trailing, 8)
            .padding(.top, safeAreaInsets.top)

            Divider()

            iPadFeedBody(safeAreaBottom: safeAreaInsets.bottom)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color("BrandBackground"))
        }
    }

    @ViewBuilder
    func iPadFeedBody(safeAreaBottom: CGFloat) -> some View {
        if showingStarred {
            IPadBookmarksList(
                bookmarks: model.bookmarks,
                selectedBookmarkID: selectedBookmark?.id,
                safeAreaBottom: safeAreaBottom,
                onSelect: openIPadBookmark,
                onDelete: removeIPadBookmark
            )
        } else {
            switch model.store.taxonomyState {
            case .initialLoading:
                ProgressView("Loading subjects…")
            case .emptyTaxonomy:
                FeedUnavailableView(
                    title: "No subjects yet",
                    message: "There are no active topic areas for this week.",
                    retryTitle: "Refresh",
                    action: { await model.store.refreshTaxonomy() }
                )
            case let .failed(message):
                FeedUnavailableView(
                    title: "Couldn’t load subjects",
                    message: message,
                    retryTitle: "Try Again",
                    action: { await model.store.retryTaxonomy() }
                )
            case .loaded, .refreshing:
                if let destination = model.store.selectedDestination {
                    feedContent(for: destination)
                        .id(destination.id)
                }
            }
        }
    }

    func iPadDetailColumn(safeAreaInsets: EdgeInsets) -> some View {
        Color("BrandBackground")
            .overlay {
                if let selectedBookmark {
                    IPadTopicDetailView(
                        bookmark: selectedBookmark,
                        preloader: detailPreloader,
                        signals: model.signalStore,
                        bookmarks: model.bookmarks,
                        safeAreaInsets: EdgeInsets(
                            top: safeAreaInsets.top,
                            leading: 0,
                            bottom: safeAreaInsets.bottom,
                            trailing: safeAreaInsets.trailing
                        ),
                        isFocusedReader: false,
                        focusBackTitle: iPadFocusBackTitle,
                        toggleFocusMode: toggleIPadFocusMode,
                        dismiss: dismissIPadTopic
                    )
                } else {
                    ContentUnavailableView(
                        "Select a Topic",
                        systemImage: "text.bubble",
                        description: Text("Choose a conversation to start reading.")
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    func focusedIPadReader(size: CGSize, safeAreaInsets: EdgeInsets) -> some View {
        if !showingStarred, let session = detailSession {
            TopicPager(
                count: session.topics.count,
                selectedIndex: session.currentIndex,
                onSelect: iPadDetailDidSelect,
                onHeaderStyleChange: { webHeaderUsesLightStatusBar = $0 }
            ) { index in
                TopicDetailPage(
                    topic: session.topics[index],
                    isSelected: index == session.currentIndex,
                    signals: model.signalStore,
                    bookmarks: model.bookmarks,
                    safeAreaInsets: safeAreaInsets,
                    goBack: dismissIPadTopic,
                    isFocusedReader: true,
                    focusBackTitle: iPadFocusBackTitle,
                    toggleFocusMode: toggleIPadFocusMode,
                    onPreviousTopic: (size.width >= 840 && index > 0) ? { moveIPadTopic(-1) } : nil,
                    onNextTopic: (size.width >= 840 && index < session.topics.count - 1) ? { moveIPadTopic(1) } : nil
                )
                .environment(\.colorScheme, readerColorScheme)
                .environment(\.readerTypography, typography)
                .environment(\.iPadCommandBridge, iPadCommandBridge)
            }
            .id(ObjectIdentifier(session))
            .onDisappear { webHeaderUsesLightStatusBar = nil }
        } else if let selectedBookmark {
            IPadTopicDetailView(
                bookmark: selectedBookmark,
                preloader: detailPreloader,
                signals: model.signalStore,
                bookmarks: model.bookmarks,
                safeAreaInsets: safeAreaInsets,
                isFocusedReader: true,
                focusBackTitle: iPadFocusBackTitle,
                toggleFocusMode: toggleIPadFocusMode,
                dismiss: dismissIPadTopic
            )
            .onDisappear { webHeaderUsesLightStatusBar = nil }
        }
    }

    func iPadSidebar(safeAreaInsets: EdgeInsets) -> some View {
        IPadReaderSidebar(
            destinations: visibleParentDestinations,
            selectedID: showingStarred ? nil : model.store.selectedDestination?.id,
            showingStarred: showingStarred,
            hasUnreadBookmarks: model.bookmarks.hasUnreadReplies,
            safeAreaInsets: safeAreaInsets,
            displayName: subjectDisplayName,
            select: select,
            hideSidebar: {
                if isOverlaySidebarPresented {
                    setOverlaySidebar(false)
                } else {
                    setWideSidebar(false)
                }
            },
            showingSubjectPicker: $showingSubjectPicker,
            showStarred: {
                showingStarred = true
                selectedBookmark = nil
                detailSession = nil
                detailDestinationID = nil
                highlightedTopicID = nil
                isFocusedReader = false
                setOverlaySidebar(false)
            },
            showSettings: {
                setOverlaySidebar(false)
                sheetRoute = .signals
            },
            subjectPicker: { subjectPicker }
        )
    }

    var iPadFocusBackTitle: String {
        if showingStarred { return "Bookmarks" }
        return model.store.selectedDestination.map(subjectDisplayName) ?? "Topics"
    }

    func toggleIPadFocusMode() {
        let next = !isFocusedReader
        if next && !showingStarred {
            detailPreloader.clear()
        }
        if reduceMotion {
            isFocusedReader = next
        } else {
            withAnimation(.easeInOut(duration: 0.22)) {
                isFocusedReader = next
            }
        }
    }

    func dismissIPadTopic() {
        isFocusedReader = false
        selectedBookmark = nil
        detailSession = nil
        detailDestinationID = nil
        highlightedTopicID = nil
    }

    func toggleIPadSidebar(isWide: Bool) {
        if isWide {
            setWideSidebar(!isWideSidebarVisible)
        } else {
            setOverlaySidebar(!isOverlaySidebarPresented)
        }
    }

    func setWideSidebar(_ visible: Bool) {
        if reduceMotion {
            isWideSidebarVisible = visible
        } else {
            withAnimation(.easeInOut(duration: 0.2)) {
                isWideSidebarVisible = visible
            }
        }
    }

    func setOverlaySidebar(_ visible: Bool) {
        if reduceMotion {
            isOverlaySidebarPresented = visible
        } else {
            withAnimation(.easeInOut(duration: 0.22)) {
                isOverlaySidebarPresented = visible
            }
        }
    }

    func iPadDetailDidSelect(_ index: Int) {
        guard let session = detailSession else { return }
        session.select(index: index)
        selectedBookmark = bookmark(for: session.currentTopic)
        highlightedTopicID = session.currentID
        if let destinationID = detailDestinationID {
            feedScrollMemory.offsets.removeValue(forKey: destinationID)
        }
        markOpened(session.currentTopic)
    }

    func moveIPadTopic(_ offset: Int) {
        if isFocusedReader, !showingStarred, let session = detailSession {
            let next = min(max(session.currentIndex + offset, 0), session.topics.count - 1)
            guard next != session.currentIndex else { return }
            iPadDetailDidSelect(next)
            return
        }
        if showingStarred {
            let bookmarks = model.bookmarks.bookmarks
            guard !bookmarks.isEmpty else { return }
            let current = bookmarks.firstIndex { $0.id == selectedBookmark?.id }
            let next = current.map { min(max($0 + offset, 0), bookmarks.count - 1) } ?? 0
            guard current != next else { return }
            openIPadBookmark(bookmarks[next])
        } else {
            guard let destination = model.store.selectedDestination else { return }
            let topics = model.store.feedState(for: destination).rows.filter { $0.presentableURL != nil }
            guard !topics.isEmpty else { return }
            let current = topics.firstIndex { $0.presentableURL == selectedBookmark?.url }
            let next = current.map { min(max($0 + offset, 0), topics.count - 1) } ?? 0
            guard current != next else { return }
            activate(topics[next], in: topics, destination: destination)
        }
    }

    func moveIPadSubject(_ offset: Int) {
        let subjects = visibleParentDestinations
        guard !subjects.isEmpty else { return }
        let current = showingStarred ? nil : subjects.firstIndex { $0.id == model.store.selectedDestination?.id }
        let next = current.map { min(max($0 + offset, 0), subjects.count - 1) } ?? 0
        guard current != next else { return }
        select(subjects[next])
    }

    func openIPadBookmark(_ bookmark: Bookmark) {
        selectedBookmark = bookmark
        model.bookmarks.markOpened(bookmark)
        if let topicID = bookmark.topicID {
            Task { await model.signalStore.reportAction(topicID: topicID, action: "read", active: true) }
        }
    }

    func removeIPadBookmark(_ bookmark: Bookmark) {
        if selectedBookmark?.id == bookmark.id {
            selectedBookmark = nil
            isFocusedReader = false
        }
        _ = model.bookmarks.toggle(bookmark)
        if let topicID = bookmark.topicID {
            Task { await model.signalStore.reportAction(topicID: topicID, action: "starred", active: false) }
        }
    }

    func toggleIPadSelectedBookmark() {
        guard let bookmark = selectedBookmark else { return }
        let active = model.bookmarks.toggle(bookmark)
        if let topicID = bookmark.topicID {
            Task { await model.signalStore.reportAction(topicID: topicID, action: "starred", active: active) }
        }
    }
}
#endif
