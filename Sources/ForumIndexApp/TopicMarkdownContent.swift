import ForumIndexCore
import SwiftUI
import Textual

struct TopicMarkdownContent: View {
    let segments: [MarkdownOnebox]
    let baseURL: URL
    @Environment(\.readerTypography) private var typography
    @ScaledMetric(relativeTo: .body) private var bodyScale = 1.0

    init(segments: [MarkdownOnebox], baseURL: URL) {
        self.segments = segments
        self.baseURL = baseURL
    }

    init(markdown: String, baseURL: URL) {
        self.init(segments: MarkdownOnebox.segments(in: markdown), baseURL: baseURL)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(segments) { segment in
                if segment.isOnebox {
                    TopicOneboxView(markdown: segment.markdown, baseURL: baseURL)
                } else {
                    StructuredText(segment.markdown, parser: TopicImageMarkdownParser(baseURL: baseURL))
                }
            }
        }
        .font(.system(size: typography.bodySize * bodyScale))
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
