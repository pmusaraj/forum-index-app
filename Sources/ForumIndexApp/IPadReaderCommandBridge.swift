#if os(iOS)
import Observation
import SwiftUI

/// Stable reference-type command bridge for iPadOS hardware keyboard shortcuts.
/// Keeping a single identity in FocusedValues prevents iOS 26 UIKitPlatformViewHost
/// trait/focus update feedback loops while Swift Observation updates menu state.
@MainActor
@Observable
final class IPadReaderCommandBridge: Equatable {
    var isEnabled = false
    var canRefresh = false
    var isStarred = false
    var canStar = false
    var canScrollMarkdown = false
    var canToggleFocus = false
    var isFocusedReader = false

    @ObservationIgnored var onMoveTopic: ((Int) -> Void)?
    @ObservationIgnored var onMoveSubject: ((Int) -> Void)?
    @ObservationIgnored var onRefresh: (() -> Void)?
    @ObservationIgnored var onShowShortcuts: (() -> Void)?
    @ObservationIgnored var onToggleSidebar: (() -> Void)?
    @ObservationIgnored var onShowSettings: (() -> Void)?
    @ObservationIgnored var onToggleFocusMode: (() -> Void)?
    @ObservationIgnored var onToggleBookmark: (() -> Void)?
    @ObservationIgnored private var activeMarkdownScrollID: UUID?
    @ObservationIgnored private var activeMarkdownScroll: ((Int) -> Void)?

    nonisolated static func == (lhs: IPadReaderCommandBridge, rhs: IPadReaderCommandBridge) -> Bool {
        lhs === rhs
    }

    func registerMarkdownScroll(id: UUID, scroll: @escaping (Int) -> Void) {
        activeMarkdownScrollID = id
        activeMarkdownScroll = scroll
        if !canScrollMarkdown { canScrollMarkdown = true }
    }

    func unregisterMarkdownScroll(id: UUID) {
        guard activeMarkdownScrollID == id else { return }
        activeMarkdownScrollID = nil
        activeMarkdownScroll = nil
        if canScrollMarkdown { canScrollMarkdown = false }
    }

    func scrollMarkdown(_ direction: Int) {
        activeMarkdownScroll?(direction)
    }
}

private struct IPadReaderCommandBridgeKey: FocusedValueKey {
    typealias Value = IPadReaderCommandBridge
}

extension FocusedValues {
    var iPadCommandBridge: IPadReaderCommandBridge? {
        get { self[IPadReaderCommandBridgeKey.self] }
        set { self[IPadReaderCommandBridgeKey.self] = newValue }
    }
}

extension EnvironmentValues {
    @Entry var iPadCommandBridge: IPadReaderCommandBridge? = nil
}
#endif
