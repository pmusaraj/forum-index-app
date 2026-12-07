import SwiftUI

@main
struct ForumIndexApp: App {
    init() {
        URLCache.shared = URLCache(
            memoryCapacity: 32 * 1024 * 1024,
            diskCapacity: 128 * 1024 * 1024
        )
    }

    var body: some Scene {
        WindowGroup {
            ReaderSceneRoot()
#if os(macOS)
                .frame(minWidth: 900, minHeight: 560)
                .ignoresSafeArea(.container, edges: .top)
#endif
        }
#if os(macOS)
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1270, height: 800)
#endif
        .commands { MacReaderCommands() }
    }
}

private struct ReaderSceneRoot: View {
    @State private var model = ReaderSceneModel()
    @AppStorage(ReaderTypography.defaultsKey) private var typography: ReaderTypography = .compact

    var body: some View {
        ContentView(model: model)
            .environment(\.readerTypography, typography)
#if DEBUG
            .task {
                if ProcessInfo.processInfo.environment["FORUM_INDEX_UI_TESTING"] == "1",
                   ProcessInfo.processInfo.environment["FORUM_INDEX_UI_TEST_RESET_TYPOGRAPHY"] == "1" {
                    UserDefaults.standard.removeObject(forKey: ReaderTypography.defaultsKey)
                }
            }
#endif
#if DEBUG && os(macOS)
            .onAppear {
                guard ProcessInfo.processInfo.environment["FORUM_INDEX_UI_TESTING"] == "1" else { return }
                if ProcessInfo.processInfo.environment["FORUM_INDEX_UI_TEST_TYPOGRAPHY_CAPTURE"] == "1",
                   let window = NSApp.windows.first {
                    // Match the viewport across all four typography comparison captures.
                    window.setContentSize(NSSize(width: 1408, height: 1100))
                    window.center()
                } else if ProcessInfo.processInfo.environment["FORUM_INDEX_UI_TEST_MAC_APPSTORE_CAPTURE"] == "1" {
                    if let mode = UserDefaults.standard.string(forKey: AppAppearance.defaultsKey) {
                        NSApp.appearance = switch mode {
                        case "dark": NSAppearance(named: .darkAqua)
                        case "light": NSAppearance(named: .aqua)
                        default: nil
                        }
                    }
                    if let window = NSApp.windows.first(where: { $0.canBecomeMain }) ?? NSApp.windows.first {
                        // 1440x900 pt captures at 2880x1800 px on 2x Retina (App Store APP_DESKTOP 16:10).
                        // Pin to top-left of primary display so XCTest stays in bounds and popovers flip inside the window.
                        let size = NSSize(width: 1440, height: 900)
                        let primaryFrame = (NSScreen.screens.first(where: { $0.frame.origin == .zero }) ?? NSScreen.screens.first)?.visibleFrame
                        let origin = primaryFrame.map {
                            NSPoint(x: $0.minX, y: max($0.minY, $0.maxY - size.height))
                        } ?? .zero
                        window.setFrame(NSRect(origin: origin, size: size), display: true)
                    }
                }
            }
#endif
    }
}
