import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum BoardImage {
    public static let scheme = "timeline-image"
    private static let namePattern = #"[0-9a-f]{64}\.[a-z0-9]+"#
    private static let nameExpression = try! NSRegularExpression(pattern: "^" + namePattern + "$")
    private static let referenceExpression = try! NSRegularExpression(pattern: scheme + ":" + "(" + namePattern + #")(?![\w./%\\-])"#)

    public static func isValidName(_ name: String) -> Bool {
        let range = NSRange(name.startIndex..., in: name)
        return nameExpression.firstMatch(in: name, range: range)?.range == range
    }

    public static func markdown(for name: String) -> String { "![](" + scheme + ":" + name + ")" }

    @MainActor
    public static func importOriginals(_ loads: [() async throws -> Data], store: JournalStore, queue: ImageImportQueue,
                                       insert: @escaping @MainActor ([String]) async -> Void) {
        queue.start({
            var names: [String] = []
            var failure: Error? = loads.isEmpty ? CocoaError(.fileReadCorruptFile) : nil
            for load in loads {
                do { names.append(try await store.storeOriginalImage(try await load())) }
                catch { failure = error }
            }
            await insert(names)
            if let failure { throw failure }
            return names
        }, append: { _ in })
    }

    public static func pasteLoads(_ images: [String]) -> [() async throws -> Data] {
        images.map { encoded in
            { try await Task.detached {
                guard let data = Data(base64Encoded: encoded) else { throw CocoaError(.fileReadCorruptFile) }
                return data
            }.value }
        }
    }

    public static func names(in markdown: String) -> [String] {
        guard markdown.contains(scheme + ":") else { return [] }
        var seen = Set<String>()
        return referenceExpression.matches(in: markdown, range: NSRange(markdown.startIndex..., in: markdown)).compactMap { match in
            guard let range = Range(match.range(at: 1), in: markdown) else { return nil }
            let name = String(markdown[range])
            return seen.insert(name).inserted ? name : nil
        }
    }

    private static let previews: NSCache<NSURL, NSData> = {
        let cache = NSCache<NSURL, NSData>()
        cache.totalCostLimit = 16 * 1024 * 1024
        return cache
    }()

    public static func preview(_ url: URL) async -> String? {
        await Task.detached(priority: .userInitiated) {
            let key = url as NSURL
            if let cached = previews.object(forKey: key) { return "data:image/png;base64," + (cached as Data).base64EncodedString() }
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                      kCGImageSourceCreateThumbnailFromImageAlways: true,
                      kCGImageSourceCreateThumbnailWithTransform: true,
                      kCGImageSourceThumbnailMaxPixelSize: 1024
                  ] as CFDictionary) else { return nil }
            let data = NSMutableData()
            guard let encoder = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
            CGImageDestinationAddImage(encoder, thumbnail, nil)
            guard CGImageDestinationFinalize(encoder) else { return nil }
            previews.setObject(data, forKey: key, cost: data.length)
            return "data:image/png;base64," + (data as Data).base64EncodedString()
        }.value
    }
}

extension JournalDocument {
    var referencedImageNames: Set<String> {
        var names = Set(days.values.flatMap { $0.logs.flatMap(\.images) + $0.logDraftImages })
        for board in boards ?? [] { names.formUnion(BoardImage.names(in: board.markdown)) }
        for item in recentlyDeleted ?? [] { names.formUnion(item.imageNames) }
        for list in (boardHistory ?? [:]).values {
            for version in list { names.formUnion(BoardImage.names(in: version.markdown)) }
        }
        return names
    }
}
