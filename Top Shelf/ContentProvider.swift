import Foundation
import TVServices

final class ContentProvider: TVTopShelfContentProvider {
    @MainActor
    override func loadTopShelfContent() async -> (any TVTopShelfContent)? {
        let endpoint = URL(string: "https://teletekst-data.nos.nl/json/101")!
        let request = URLRequest(url: endpoint, timeoutInterval: 5)
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  let grid = try NOSPage.grid(from: data) else { return nil }

            let item = TVTopShelfItem(identifier: "page-101")
            item.title = "NOS Teletekst 101"
            let size = TVTopShelfInsetContent.imageSize
            let variants: [(Int, TVTopShelfItem.ImageTraits)] = [(1, .screenScale1x), (2, .screenScale2x)]
            for (scale, traits) in variants {
                // The Home Screen can load this image without opening the extension's cache.
                let imageURL = autoreleasepool {
                    let image = PanelImage.png(for: grid, size: size, scale: scale)
                    return URL(string: "data:image/png;base64,\(image.base64EncodedString())")
                }
                item.setImageURL(imageURL, for: traits)
            }
            item.displayAction = TVTopShelfAction(url: URL(string: "nos-teletekst://page/101")!)
            return TVTopShelfInsetContent(items: [item])
        } catch {
            return nil
        }
    }
}
