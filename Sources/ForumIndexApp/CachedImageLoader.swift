import CoreGraphics
import Foundation
import ImageIO

enum CachedImageOutcome: Sendable {
    case staticImage(CGImage)
    case animated
}

private final class CachedCGImageEntry: NSObject {
    let cgImage: CGImage

    init(_ cgImage: CGImage) {
        self.cgImage = cgImage
    }
}

private final class ImageMemoryCache: @unchecked Sendable {
    private let cache: NSCache<NSString, CachedCGImageEntry> = {
        let cache = NSCache<NSString, CachedCGImageEntry>()
        cache.totalCostLimit = 32 * 1024 * 1024
        cache.countLimit = 250
        return cache
    }()

    func image(forKey key: String) -> CGImage? {
        cache.object(forKey: key as NSString)?.cgImage
    }

    func store(_ image: CGImage, forKey key: String) {
        let cost = max(1, image.bytesPerRow * image.height)
        cache.setObject(CachedCGImageEntry(image), forKey: key as NSString, cost: cost)
    }
}

actor CachedImageLoader {
    static let shared = CachedImageLoader()

    private let memoryCache = ImageMemoryCache()
    private let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.urlCache = .shared
        configuration.requestCachePolicy = .returnCacheDataElseLoad
        configuration.timeoutIntervalForRequest = 15
        configuration.httpAdditionalHeaders = ["Accept": "image/*"]
        return URLSession(configuration: configuration)
    }()
    private var ongoingTasks: [String: Task<CachedImageOutcome?, Never>] = [:]

    nonisolated func cachedImage(for url: URL, maxPixelSize: Int) -> CGImage? {
        memoryCache.image(forKey: Self.cacheKey(url: url, maxPixelSize: maxPixelSize))
    }

    func image(for url: URL, maxPixelSize: Int) async -> CGImage? {
        let key = Self.cacheKey(url: url, maxPixelSize: maxPixelSize)
        if let cached = memoryCache.image(forKey: key) {
            return cached
        }
        guard case let .staticImage(cgImage)? = await loadOutcome(
            for: url,
            maxPixelSize: maxPixelSize,
            allowAnimatedFallback: false
        ) else {
            return nil
        }
        return cgImage
    }

    func attachmentImage(for url: URL, maxPixelSize: Int = 1_440) async -> CachedImageOutcome? {
        let key = Self.cacheKey(url: url, maxPixelSize: maxPixelSize)
        if let cached = memoryCache.image(forKey: key) {
            return .staticImage(cached)
        }
        return await loadOutcome(for: url, maxPixelSize: maxPixelSize, allowAnimatedFallback: true)
    }

    private func loadOutcome(
        for url: URL,
        maxPixelSize: Int,
        allowAnimatedFallback: Bool
    ) async -> CachedImageOutcome? {
        let key = Self.cacheKey(url: url, maxPixelSize: maxPixelSize)
        if let cached = memoryCache.image(forKey: key) {
            return .staticImage(cached)
        }
        if let existing = ongoingTasks[key] {
            return await existing.value
        }

        let session = self.session
        let memoryCache = self.memoryCache
        let task = Task<CachedImageOutcome?, Never> {
            await Self.fetchAndDecode(
                url: url,
                maxPixelSize: maxPixelSize,
                key: key,
                session: session,
                memoryCache: memoryCache,
                allowAnimatedFallback: allowAnimatedFallback
            )
        }
        ongoingTasks[key] = task
        let outcome = await task.value
        ongoingTasks.removeValue(forKey: key)
        return outcome
    }

    private nonisolated static func cacheKey(url: URL, maxPixelSize: Int) -> String {
        "\(url.absoluteString)#\(maxPixelSize)"
    }

    private nonisolated static func fetchAndDecode(
        url: URL,
        maxPixelSize: Int,
        key: String,
        session: URLSession,
        memoryCache: ImageMemoryCache,
        allowAnimatedFallback: Bool
    ) async -> CachedImageOutcome? {
        do {
            let (data, response) = try await session.data(from: url)
            try Task.checkCancellation()
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                return nil
            }
            guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
                return nil
            }
            if allowAnimatedFallback, isAnimated(source) {
                return .animated
            }
            guard let cgImage = downsample(source: source, maxPixelSize: maxPixelSize) else {
                return nil
            }
            memoryCache.store(cgImage, forKey: key)
            return .staticImage(cgImage)
        } catch {
            return nil
        }
    }

    private nonisolated static func isAnimated(_ source: CGImageSource) -> Bool {
        guard CGImageSourceGetCount(source) > 1,
              let properties = CGImageSourceCopyProperties(source, nil) as NSDictionary? else {
            return false
        }
        return properties[kCGImagePropertyGIFDictionary] != nil
            || properties[kCGImagePropertyPNGDictionary] != nil
            || properties[kCGImagePropertyWebPDictionary] != nil
            || properties[kCGImagePropertyHEICSDictionary] != nil
    }

    private nonisolated static func downsample(source: CGImageSource, maxPixelSize: Int) -> CGImage? {
        guard CGImageSourceGetCount(source) > 0 else { return nil }
        var effectiveMax = maxPixelSize
        if let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as NSDictionary?,
           let width = props[kCGImagePropertyPixelWidth] as? Int,
           let height = props[kCGImagePropertyPixelHeight] as? Int {
            let sourceMax = max(width, height)
            if sourceMax > 0 {
                effectiveMax = min(maxPixelSize, sourceMax)
            }
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(1, effectiveMax)
        ]
        if let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
            return thumbnail
        }
        let fallbackOptions: [CFString: Any] = [kCGImageSourceShouldCacheImmediately: true]
        return CGImageSourceCreateImageAtIndex(source, 0, fallbackOptions as CFDictionary)
    }
}
