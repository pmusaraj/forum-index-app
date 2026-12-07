import CoreGraphics
import SwiftUI

struct CachedRemoteImage<Content: View, Placeholder: View>: View {
    private struct RequestKey: Equatable {
        let url: URL?
        let pixelSize: Int
    }

    let url: URL?
    let pixelSize: Int
    @ViewBuilder let content: (Image) -> Content
    @ViewBuilder let placeholder: () -> Placeholder
    @State private var loadedCGImage: CGImage?
    @State private var loadedKey: RequestKey?

    var body: some View {
        let key = RequestKey(url: url, pixelSize: pixelSize)
        let cached = url.flatMap { CachedImageLoader.shared.cachedImage(for: $0, maxPixelSize: pixelSize) }
        let displayImage = cached ?? (loadedKey == key ? loadedCGImage : nil)
        Group {
            if let displayImage {
                content(Image(decorative: displayImage, scale: 1.0))
            } else {
                placeholder()
            }
        }
        .task(id: key) {
            guard let url else {
                loadedCGImage = nil
                loadedKey = nil
                return
            }
            if let existing = CachedImageLoader.shared.cachedImage(for: url, maxPixelSize: pixelSize) {
                loadedCGImage = existing
                loadedKey = key
                return
            }
            let fetched = await CachedImageLoader.shared.image(for: url, maxPixelSize: pixelSize)
            guard !Task.isCancelled else { return }
            loadedKey = key
            loadedCGImage = fetched
        }
    }
}
