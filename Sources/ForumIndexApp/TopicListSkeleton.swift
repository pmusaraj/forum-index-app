import SwiftUI

struct TopicListSkeleton: View {
    let destinationID: String
#if os(iOS)
    @ScaledMetric(relativeTo: .headline) private var iconSize = 36.0
#else
    @ScaledMetric(relativeTo: .headline) private var iconSize = 44.0
#endif

    var body: some View {
        List(0..<20, id: \.self) { index in
            HStack(spacing: 16) {
                RoundedRectangle(cornerRadius: 10)
                    .frame(width: iconSize, height: iconSize)
                VStack(alignment: .leading, spacing: 7) {
                    RoundedRectangle(cornerRadius: 4)
                        .frame(height: 18)
                    if index.isMultiple(of: 2) {
                        RoundedRectangle(cornerRadius: 4)
                            .frame(maxWidth: 220)
                            .frame(height: 18)
                    }
                    RoundedRectangle(cornerRadius: 4)
                        .frame(maxWidth: 180)
                        .frame(height: 13)
                }
            }
            .foregroundStyle(Color.secondary.opacity(0.16))
            .listRowSeparator(.visible, edges: .bottom)
            .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
#if os(macOS)
            .alignmentGuide(.listRowSeparatorTrailing) { dimensions in dimensions.width }
#endif
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16))
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Color("BrandBackground"), ignoresSafeAreaEdges: [])
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading conversations")
        .accessibilityIdentifier("topic-list-skeleton-\(destinationID)")
    }
}
