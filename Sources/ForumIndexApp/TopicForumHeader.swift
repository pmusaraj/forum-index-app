import ForumIndexCore
import SwiftUI

struct TopicForumHeader: View {
    let forum: ForumSummary
    let isFullPageReady: Bool
    let usesWebView: Bool
    let toggleView: () -> Void
    var goBack: (() -> Void)? = nil
    var safeAreaInsets = EdgeInsets()
    var focusBackTitle: String? = nil
    var onExitFocus: (() -> Void)? = nil
    var isFocusedReader = false
    var toggleFocusMode: (() -> Void)? = nil
    @State private var showsOverview = false
#if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
#endif

    var body: some View {
        HStack(spacing: 10) {
            if let goBack {
                Button("Previous topic", systemImage: "chevron.left", action: goBack)
                    .labelStyle(.iconOnly)
                    .frame(minWidth: 44, minHeight: 44)
                    .accessibilityIdentifier("topic-header-back")
            } else if let onExitFocus {
                Button(action: onExitFocus) {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                            .font(.body.weight(.semibold))
                        Text(focusBackTitle ?? "Topics")
                            .font(.subheadline.weight(.medium))
                            .lineLimit(1)
                    }
                    .foregroundStyle(Color.accentColor)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("ipad-focus-back")
                .accessibilityLabel("Back to \(focusBackTitle ?? "Topics")")
            }
            Button { showsOverview = true } label: {
                HStack(spacing: 10) {
                    CachedRemoteImage(url: forum.iconURL, pixelSize: 60) { image in
                        image.resizable().scaledToFit()
                    } placeholder: {
                        Image(systemName: "globe").foregroundStyle(.secondary)
                    }
                    .frame(width: 20, height: 20)
                    .clipShape(RoundedRectangle(cornerRadius: 5))
                    .accessibilityHidden(true)
                    Text(ForumPresentation.displayName(forum.name))
                        .font(.footnote.weight(.semibold))
                        .lineLimit(1)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Shows site information")
            .accessibilityIdentifier("topic-header-forum-overview")
            .popover(isPresented: $showsOverview, arrowEdge: .top) {
                ForumOverview(forumID: forum.id)
                    .id(forum.id)
                    .presentationCompactAdaptation(.popover)
            }
            Spacer(minLength: 0)
            if let toggleFocusMode {
                Button(
                    isFocusedReader ? "Exit full screen reader" : "Expand reader",
                    systemImage: isFocusedReader ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                    action: toggleFocusMode
                )
                .labelStyle(.iconOnly)
                .font(.body.weight(.medium))
                .foregroundStyle(.secondary)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
                .accessibilityIdentifier("topic-header-focus-toggle")
                .accessibilityValue(isFocusedReader ? "Full screen" : "Split view")
            }
            Button(usesWebView ? "Show Markdown preview" : "View full topic",
                   systemImage: usesWebView ? "doc.text" : "safari", action: toggleView)
                .labelStyle(.iconOnly)
                .font(.title3)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
                .accessibilityIdentifier("topic-header-full-html")
                .accessibilityValue(usesWebView ? "Full page" : (isFullPageReady ? "Ready" : "Loads on request"))
        }
        .padding(.leading, safeAreaInsets.leading + 20)
        .padding(.trailing, safeAreaInsets.trailing + 20)
        .padding(.top, safeAreaInsets.top)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color("BrandSurface"), ignoresSafeAreaEdges: [])
#if os(macOS)
        .overlay(alignment: .bottom) { Divider() }
#else
        .overlay(alignment: .bottom) {
            if horizontalSizeClass == .regular {
                Divider()
            } else {
                Divider().overlay(Color("BrandSurface"))
            }
        }
#endif
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("topic-forum-header")
    }
}
