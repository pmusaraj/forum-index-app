import SwiftUI

#if os(macOS)
struct MacReaderCommands: Commands {
    @FocusedValue(\.readerNavigation) private var navigation
    @FocusedValue(\.markdownScroll) private var markdownScroll
    @FocusedValue(\.topicStar) private var topicStar

    var body: some Commands {
        CommandMenu("Navigate") {
            Button("Previous Topic") { navigation?.moveTopic(-1) }
                .keyboardShortcut(.upArrow, modifiers: [])
                .disabled(navigation == nil)
            Button("Next Topic") { navigation?.moveTopic(1) }
                .keyboardShortcut(.downArrow, modifiers: [])
                .disabled(navigation == nil)
            Divider()
            Button("Scroll Down a Page") { markdownScroll?.scroll(1) }
                .keyboardShortcut(.space, modifiers: [])
                .disabled(navigation == nil || markdownScroll == nil)
            Button("Scroll Up a Page") { markdownScroll?.scroll(-1) }
                .keyboardShortcut(.space, modifiers: .shift)
                .disabled(navigation == nil || markdownScroll == nil)
            Divider()
            Button("Previous Subject") { navigation?.moveSubject(-1) }
                .keyboardShortcut(.upArrow, modifiers: .command)
                .disabled(navigation == nil)
            Button("Next Subject") { navigation?.moveSubject(1) }
                .keyboardShortcut(.downArrow, modifiers: .command)
                .disabled(navigation == nil)
            Divider()
            Button(topicStar?.isStarred == true ? "Remove Bookmark" : "Bookmark Topic") { topicStar?.toggle() }
                .keyboardShortcut("b", modifiers: [])
                .disabled(navigation == nil || topicStar == nil)
            Divider()
            Button("Toggle Sidebar") { navigation?.toggleSidebar() }
                .keyboardShortcut("s", modifiers: [.control, .command])
                .disabled(navigation == nil)
            Button("Refresh Topics") { navigation?.refresh() }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(navigation?.canRefresh != true)
        }
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") { navigation?.showSettings() }
                .keyboardShortcut(",", modifiers: .command)
                .disabled(navigation == nil)
        }
        CommandGroup(replacing: .help) {
            Button("Keyboard Shortcuts") { navigation?.showShortcuts() }
                .keyboardShortcut("?", modifiers: [])
                .disabled(navigation == nil)
        }
    }
}
#else
struct MacReaderCommands: Commands {
    @FocusedValue(\.iPadCommandBridge) private var bridge

    var body: some Commands {
        CommandMenu("Navigate") {
            Button("Previous Topic") { bridge?.onMoveTopic?(-1) }
                .keyboardShortcut(.upArrow, modifiers: [])
                .disabled(bridge?.isEnabled != true)
            Button("Next Topic") { bridge?.onMoveTopic?(1) }
                .keyboardShortcut(.downArrow, modifiers: [])
                .disabled(bridge?.isEnabled != true)
            Divider()
            Button("Scroll Down a Page") { bridge?.scrollMarkdown(1) }
                .keyboardShortcut(.space, modifiers: [])
                .disabled(bridge?.isEnabled != true || bridge?.canScrollMarkdown != true)
            Button("Scroll Up a Page") { bridge?.scrollMarkdown(-1) }
                .keyboardShortcut(.space, modifiers: .shift)
                .disabled(bridge?.isEnabled != true || bridge?.canScrollMarkdown != true)
            Divider()
            Button("Previous Subject") { bridge?.onMoveSubject?(-1) }
                .keyboardShortcut(.upArrow, modifiers: .command)
                .disabled(bridge?.isEnabled != true)
            Button("Next Subject") { bridge?.onMoveSubject?(1) }
                .keyboardShortcut(.downArrow, modifiers: .command)
                .disabled(bridge?.isEnabled != true)
            Divider()
            Button(bridge?.isStarred == true ? "Remove Bookmark" : "Bookmark Topic") { bridge?.onToggleBookmark?() }
                .keyboardShortcut("b", modifiers: [])
                .disabled(bridge?.isEnabled != true || bridge?.canStar != true)
            Divider()
            Button("Toggle Sidebar") { bridge?.onToggleSidebar?() }
                .keyboardShortcut("s", modifiers: [.control, .command])
                .disabled(bridge?.isEnabled != true)
            Button(bridge?.isFocusedReader == true ? "Exit Full Screen Reader" : "Expand Reader") {
                bridge?.onToggleFocusMode?()
            }
            .keyboardShortcut("f", modifiers: [.control, .command])
            .disabled(bridge?.isEnabled != true || bridge?.canToggleFocus != true)
            Button("Refresh Topics") { bridge?.onRefresh?() }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(bridge?.isEnabled != true || bridge?.canRefresh != true)
            Divider()
            Button("Settings…") { bridge?.onShowSettings?() }
                .keyboardShortcut(",", modifiers: .command)
                .disabled(bridge?.isEnabled != true)
        }
        CommandGroup(replacing: .help) {
            Button("Keyboard Shortcuts") { bridge?.onShowShortcuts?() }
                .keyboardShortcut("?", modifiers: [])
                .disabled(bridge?.isEnabled != true)
        }
    }
}
#endif
