import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import Textual
import UniformTypeIdentifiers

struct BoundedImageAttachment: Attachment {
    let cgImage: CGImage
    let text: String
    let size: CGSize

    var description: String { text }

    init(cgImage: CGImage, text: String) {
        self.cgImage = cgImage
        self.text = text
        self.size = CGSize(width: cgImage.width, height: cgImage.height)
    }

    var body: some View {
        Image(decorative: cgImage, scale: 1.0)
            .resizable()
    }

    func sizeThatFits(_ proposal: ProposedViewSize, in _: TextEnvironmentValues) -> CGSize {
        guard size.width > 0, size.height > 0 else { return .zero }
        guard let proposedWidth = proposal.width else { return size }
        let aspect = size.width / size.height
        let width = min(proposedWidth, size.width)
        return CGSize(width: width, height: width / aspect)
    }

    func pngData() -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            return nil
        }
        CGImageDestinationAddImage(destination, cgImage, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }
}

struct BoundedImageAttachmentLoader: AttachmentLoader {
    private let baseURL: URL?
    private let maxPixelSize: Int

    init(relativeTo baseURL: URL? = nil, maxPixelSize: Int = 1_440) {
        self.baseURL = baseURL
        self.maxPixelSize = maxPixelSize
    }

    func attachment(
        for url: URL,
        text: String,
        environment: ColorEnvironmentValues
    ) async throws -> AnyAttachment {
        let imageURL = URL(string: url.absoluteString, relativeTo: baseURL) ?? url
        if let outcome = await CachedImageLoader.shared.attachmentImage(for: imageURL, maxPixelSize: maxPixelSize) {
            switch outcome {
            case let .staticImage(cgImage):
                let boxed: (any Textual.Attachment)? = BoundedImageAttachment(cgImage: cgImage, text: text)
                return boxed.map(AnyAttachment.init)!
            case .animated:
                return try await loadFallback(for: url, text: text, environment: environment)
            }
        }
        return try await loadFallback(for: url, text: text, environment: environment)
    }

    private func loadFallback(
        for url: URL,
        text: String,
        environment: ColorEnvironmentValues
    ) async throws -> AnyAttachment {
        let loader: any AttachmentLoader = .image(relativeTo: baseURL)
        return try await openFallback(loader, url: url, text: text, environment: environment)
    }

    private func openFallback<Loader: AttachmentLoader>(
        _ loader: Loader,
        url: URL,
        text: String,
        environment: ColorEnvironmentValues
    ) async throws -> AnyAttachment {
        let loaded: (any Textual.Attachment)? = try await loader.attachment(for: url, text: text, environment: environment)
        return loaded.map(AnyAttachment.init)!
    }
}
