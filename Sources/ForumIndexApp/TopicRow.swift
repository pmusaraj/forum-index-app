import ForumIndexCore
import SwiftUI

struct TopicRow: View {
    let topic: Topic
    let isOpened: Bool
    let isHighlighted: Bool
    let action: () -> Void
#if os(macOS)
    @ScaledMetric(relativeTo: .headline) private var titleFontSize = 15.0
    private let metadataFont = Font.system(size: 13)
#else
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @ScaledMetric(relativeTo: .headline) private var titleFontSize = 18.0
    @ScaledMetric(relativeTo: .headline) private var regularTitleFontSize = 16.0
    private let metadataFont = Font.footnote

    private var effectiveTitleFontSize: CGFloat {
        horizontalSizeClass == .regular ? regularTitleFontSize : titleFontSize
    }
#endif

    var body: some View {
        let presentSignals = ExternalSignal.Source.allCases.filter { source in
            topic.externalSignals.contains { $0.source == source }
        }
        let forumDisplayName = ForumPresentation.displayName(topic.forum.name)
        let replyText = "\(topic.replyCount) \(topic.replyCount == 1 ? "reply" : "replies")"
        let label = ([topic.title, forumDisplayName, replyText] + presentSignals.map { "Discussed on \($0.name)" })
            .joined(separator: ", ")

        Button(action: action) {
            HStack(spacing: 16) {
                ForumIcon(forum: topic.forum)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 7) {
                    Text(topic.title)
#if os(macOS)
                        .font(.system(size: titleFontSize, weight: .semibold))
#else
                        .font(.system(size: effectiveTitleFontSize, weight: .semibold))
#endif
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 4) {
                        Text(forumDisplayName)
                            .lineLimit(1)
                        HStack(spacing: 3) {
                            Image(systemName: "bubble.left")
                            Text("\(topic.replyCount)")
                        }
                        .fixedSize()
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(replyText)
                        ForEach(presentSignals, id: \.self) { source in
                            ExternalSignalIcon(source: source)
                                .padding(.leading, 4)
                        }
                    }
                    .font(metadataFont)
                    .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(topic.presentableURL == nil)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("topic-\(topic.forum.id)-\(topic.id)")
        .accessibilityLabel(label)
        .accessibilityValue(isOpened ? "Opened" : "Not opened")
        .accessibilityAddTraits(isHighlighted ? .isSelected : [])
        .accessibilityHint(topic.presentableURL == nil ? "No web page is available" : "Opens the topic preview")
        .opacity(isOpened ? 0.75 : 1)
    }
}
