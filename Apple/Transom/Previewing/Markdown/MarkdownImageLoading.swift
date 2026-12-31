#if os(macOS)
import AppKit
import Synchronization
import TransomKit

/// An image that the runner read.
nonisolated enum ProjectImage {
    @concurrent
    static func state(
        of found: FileReading.Found, atMost most: Int
    ) async -> MarkdownImageAttachment.State {
        if found.kind == nil {
            return .failed(String(localized: "not an image"))
        }
        return await decoded(found.data, atMost: most)
    }

    /// `data` is anything at all, and only an image comes of it.
    @concurrent
    static func decoded(_ data: Data, atMost most: Int) async -> MarkdownImageAttachment.State {
        switch await PictureReading.decoded(data, atMost: most) {
        case let .shown(shown):
            return .shown(shown.image, shown.size)
        case let .failed(why):
            return .failed(why)
        default:
            break
        }
        guard let text = String(data: data, encoding: .utf8), text.contains("<svg") else {
            return .failed(String(localized: "not an image"))
        }
        switch await SVGDrawing.draw(DocumentText(text), scale: 2) {
        case let .drawn(drawn):
            return .shown(NSImage(cgImage: drawn.image, size: drawn.size), drawn.size)
        default:
            return .failed(String(localized: "can’t be drawn"))
        }
    }
}

/// An image on the internet.
nonisolated enum WebImage {
    @concurrent
    static func state(
        from url: URL, atMost most: Int, onlyFrom domains: ImageDomains?
    ) async -> MarkdownImageAttachment.State {
        // It keeps nothing, so that no server can tell one visit from another.
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpShouldSetCookies = false
        configuration.timeoutIntervalForRequest = 30
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }
        let redirects = ImageRedirects(onlyTo: domains)
        do {
            let (bytes, response) = try await session.bytes(from: url, delegate: redirects)
            if let host = redirects.refusedHost {
                return .notAsked(host)
            }
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                return .failed(String(localized: "couldn’t be loaded"))
            }
            var data = Data()
            for try await byte in bytes {
                data.append(byte)
                guard data.count <= most else {
                    return .failed(String(localized: "too large"))
                }
            }
            return await ProjectImage.decoded(data, atMost: most)
        } catch {
            return .failed(String(localized: "couldn’t be loaded"))
        }
    }
}

/// Follows a server that sends an image's request on to another one, unless that one isn't allowed.
nonisolated final class ImageRedirects: NSObject, URLSessionTaskDelegate {
    private let domains: ImageDomains?
    private let refused = Mutex<String?>(nil)

    /// Any server is allowed when there are no `domains`.
    init(onlyTo domains: ImageDomains?) {
        self.domains = domains
    }

    /// The server that it wasn't sent on to.
    var refusedHost: String? {
        refused.withLock { $0 }
    }

    // Swift 6.4's compiler crashes on the `async` form of this.
    func urlSession(
        _: URLSession, task _: URLSessionTask, willPerformHTTPRedirection _: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(next(request))
    }

    func next(_ request: URLRequest) -> URLRequest? {
        let host = request.url?.host()?.lowercased() ?? ""
        guard let domains, !domains.allows(host) else {
            return request
        }
        refused.withLock { $0 = host }
        return nil
    }
}
#endif
