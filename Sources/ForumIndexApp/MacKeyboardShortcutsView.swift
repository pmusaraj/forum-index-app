import SwiftUI

struct MacKeyboardShortcutsView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Reading") {
                    shortcut("Previous topic", keys: "↑")
                    shortcut("Next topic", keys: "↓")
                    shortcut("Bookmark or remove bookmark", keys: "B")
                    shortcut("Previous subject", keys: "⌘ ↑")
                    shortcut("Next subject", keys: "⌘ ↓")
                    shortcut("Scroll Markdown down a page", keys: "Space")
                    shortcut("Scroll Markdown up a page", keys: "⇧ Space")
#if os(iOS)
                    shortcut("Expand or exit full screen reader", keys: "⌃ ⌘ F")
#endif
                    Text("If no topic is selected, either arrow selects the first topic.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Section("App") {
                    shortcut("Toggle sidebar", keys: "⌃ ⌘ S")
                    shortcut("Refresh topics", keys: "⌘ R")
                    shortcut("Settings", keys: "⌘ ,")
                    shortcut("Keyboard shortcuts", keys: "?")
                    shortcut("Close this sheet", keys: "Esc")
                }
#if os(macOS)
                Section("Windows") {
                    shortcut("New window", keys: "⌘ N")
                    shortcut("Close window", keys: "⌘ W")
                    shortcut("Quit Forum Index", keys: "⌘ Q")
                }
#endif
            }
            .formStyle(.grouped)
            .navigationTitle("Keyboard Shortcuts")
#if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
#endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .keyboardShortcut(.cancelAction)
                }
            }
        }
#if os(macOS)
        .frame(width: 460, height: 600)
#endif
    }

    private func shortcut(_ title: String, keys: String) -> some View {
        LabeledContent(title) {
            Text(keys)
                .font(.system(.body, design: .monospaced))
                .foregroundStyle(.secondary)
        }
    }
}
