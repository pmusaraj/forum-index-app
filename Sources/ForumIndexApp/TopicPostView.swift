import ForumIndexCore
import SwiftUI

struct TopicPostView: View {
    let post: MarkdownPost
    let baseURL: URL
#if os(macOS)
    @ScaledMetric(relativeTo: .body) private var metadataFontSize = 15.0
#endif

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let username = post.username {
                HStack(spacing: 8) {
                    CachedRemoteImage(url: post.avatarURL, pixelSize: 84) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        Image(systemName: "person.crop.circle.fill")
                            .resizable()
                            .foregroundStyle(.tertiary)
                    }
                    .frame(width: 28, height: 28)
                    .clipShape(Circle())
                    .accessibilityHidden(true)
                    Text("@\(username)")
#if os(macOS)
                        .font(.system(size: metadataFontSize, weight: .semibold))
#else
                        .font(.subheadline.weight(.semibold))
#endif
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    if let date = post.publishedAt {
#if os(macOS)
                        PostRelativeDateView(date: date, font: .system(size: metadataFontSize))
#else
                        PostRelativeDateView(date: date, font: .caption)
#endif
                    }
                }
                .accessibilityIdentifier("post-author-\(post.id)")
            }
            TopicMarkdownContent(segments: post.segments, baseURL: baseURL)
        }
    }
}

private struct PostRelativeDateView: View {
    let date: Date
    let font: Font

    var body: some View {
        let now = Date.now
        let age = now.timeIntervalSince(date)
        Group {
            if age >= 86_400 {
                Text(PostRelativeDate.label(for: date, now: now))
            } else {
                let interval: TimeInterval = age < 3_600 ? 60 : 3_600
                let alignedStart = Date(timeIntervalSince1970: floor(now.timeIntervalSince1970 / 60) * 60)
                TimelineView(.periodic(from: alignedStart, by: interval)) { context in
                    Text(PostRelativeDate.label(for: date, now: context.date))
                }
            }
        }
        .font(font)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityLabel(date.formatted(date: .complete, time: .shortened))
    }
}
