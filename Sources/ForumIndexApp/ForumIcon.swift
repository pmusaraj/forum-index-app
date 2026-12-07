import ForumIndexCore
import SwiftUI

struct ForumIcon: View {
    let forum: ForumSummary
#if os(iOS)
    @ScaledMetric(relativeTo: .headline) private var iconSize = 36.0
#else
    @ScaledMetric(relativeTo: .headline) private var iconSize = 44.0
#endif

    var body: some View {
        let pixelSize = max(96, Int((iconSize * 3).rounded(.up)))
        CachedRemoteImage(url: ForumPresentation.iconURL(for: forum), pixelSize: pixelSize) { image in
            image.resizable().scaledToFit()
        } placeholder: {
            fallback
        }
        .frame(width: iconSize, height: iconSize)
        .clipShape(RoundedRectangle(cornerRadius: iconSize * 0.24))
    }

    private var fallback: some View {
        ZStack {
            RoundedRectangle(cornerRadius: iconSize * 0.24)
                .fill(Color.secondary.opacity(0.1))
            Image(systemName: "globe")
                .font(.system(size: iconSize * 0.55, weight: .medium))
                .foregroundStyle(.secondary)
        }
    }
}
