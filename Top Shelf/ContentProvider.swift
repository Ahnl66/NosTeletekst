import CryptoKit
import Foundation
import TVServices

final class ContentProvider: TVTopShelfContentProvider {
    private static let endpoint = URL(string: "https://teletekst-data.nos.nl/json/101")!
    private static let pageURL = URL(string: "nos-teletekst://page/101")!
    private static let cacheKey = "page101ImageRevision"
    private static let variants: [(scale: Int, traits: TVTopShelfItem.ImageTraits)] = [
        (1, .screenScale1x), (2, .screenScale2x)
    ]

    @MainActor
    override func loadTopShelfContent() async -> (any TVTopShelfContent)? {
        let cache = URL.cachesDirectory.appending(path: "TopShelf101", directoryHint: .isDirectory)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForResource = 2
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }

        // A fresh install has no fallback yet. Give a transient failure one quick retry.
        for attempt in 0..<2 {
            if let fresh = try? await refresh(in: cache, using: session) {
                return fresh
            }
            if let revision = UserDefaults.standard.string(forKey: Self.cacheKey),
               let cached = content(in: cache.appending(path: revision, directoryHint: .isDirectory)) {
                return cached
            }
            if attempt == 0 { try? await Task.sleep(for: .milliseconds(200)) }
            if Task.isCancelled { break }
        }
        return nil
    }

    @MainActor
    private func refresh(in cache: URL, using session: URLSession) async throws -> TVTopShelfInsetContent? {
        let (data, response) = try await session.data(from: Self.endpoint)
        try Task.checkCancellation()
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }

        let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let revision = "wide-\(hash)"
        let directory = cache.appending(path: revision, directoryHint: .isDirectory)
        if let existing = content(in: directory) {
            UserDefaults.standard.set(revision, forKey: Self.cacheKey)
            return existing
        }
        guard let grid = try NOSPage.grid(from: data) else { return nil }

        let files = FileManager.default
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        for (scale, _) in Self.variants {
            let imageURL = directory.appending(path: "page-101-\(scale)x.png")
            try autoreleasepool {
                let image = PanelImage.png(for: grid, size: TVTopShelfInsetContent.imageSize, scale: scale)
                try image.write(to: imageURL, options: .atomic)
            }
        }

        guard let fresh = content(in: directory) else { return nil }
        UserDefaults.standard.set(revision, forKey: Self.cacheKey)
        if let entries = try? files.contentsOfDirectory(at: cache, includingPropertiesForKeys: nil) {
            for entry in entries where entry.lastPathComponent != revision {
                try? files.removeItem(at: entry)
            }
        }
        return fresh
    }

    private func content(in directory: URL) -> TVTopShelfInsetContent? {
        let item = TVTopShelfItem(identifier: "page-101")
        for (scale, traits) in Self.variants {
            let file = directory.appending(path: "page-101-\(scale)x.png")
            // HeadBoard cannot open files in the extension's private cache on Apple TV.
            guard let image = try? Data(contentsOf: file),
                  !image.isEmpty,
                  let imageURL = URL(string: "data:image/png;base64,\(image.base64EncodedString())")
            else { return nil }
            item.setImageURL(imageURL, for: traits)
        }
        item.title = "NOS Teletekst 101"
        item.displayAction = TVTopShelfAction(url: Self.pageURL)
        return TVTopShelfInsetContent(items: [item])
    }
}
