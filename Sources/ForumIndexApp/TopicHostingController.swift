#if os(iOS)
import SwiftUI
import UIKit

struct TopicHostingRootView<Content: View>: View {
    let content: Content
    let onHeaderStyleChange: (Bool?) -> Void

    var body: some View {
        content.onPreferenceChange(WebHeaderStylePreference.self, perform: onHeaderStyleChange)
    }
}

final class TopicHostingController<Content: View>: UIHostingController<TopicHostingRootView<Content>> {
    private(set) var usesLightStatusBar: Bool?
    var onHeaderStyleChange: (() -> Void)?

    init(content: Content) {
        super.init(rootView: TopicHostingRootView(content: content, onHeaderStyleChange: { _ in }))
        updateContent(content)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func updateContent(_ content: Content) {
        rootView = TopicHostingRootView(content: content) { [weak self] light in
            Task { @MainActor [weak self] in
                guard let self, self.usesLightStatusBar != light else { return }
                self.usesLightStatusBar = light
                self.onHeaderStyleChange?()
            }
        }
    }
}
#endif
