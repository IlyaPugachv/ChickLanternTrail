import Foundation

nonisolated struct TrailCard: Identifiable, Sendable {
    let id, title, situation, move, result: String
}

nonisolated struct TrailFeed: Sendable, Decodable {
    let cards: [TrailCard]?
    let showExit: Bool?
    let endpoint: URL?

    private enum Field: String, CodingKey {
        case type, id, title, situation, move, result, showExit, scheme, host, path
    }

    init(from decoder: Decoder) throws {
        var records = try decoder.unkeyedContainer()
        var notes: [TrailCard] = []
        var containsNotes = false
        var ids: Set<String> = []
        var exit: Bool?
        var service: URL?

        while !records.isAtEnd {
            // Advance one element even if it is not an object or contains an invalid field.
            let record = try records.superDecoder()
            guard let fields = try? record.container(keyedBy: Field.self),
                  let type = try? fields.decode(String.self, forKey: .type) else { continue }
            switch type {
            case "pipNote":
                containsNotes = true
                func text(_ key: Field) -> String? {
                    guard let raw = try? fields.decode(String.self, forKey: key) else { return nil }
                    let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !value.isEmpty, !value.contains("://") else { return nil }
                    return value
                }
                guard let id = text(.id), let title = text(.title), let situation = text(.situation),
                      let move = text(.move), let result = text(.result), ids.insert(id).inserted else { continue }
                notes.append(TrailCard(id: id, title: title, situation: situation, move: move, result: result))
            case "lanternWindow" where exit == nil:
                exit = try? fields.decode(Bool.self, forKey: .showExit)
            case "courtyard" where service == nil:
                guard let scheme = try? fields.decode(String.self, forKey: .scheme),
                      let host = try? fields.decode(String.self, forKey: .host),
                      let path = try? fields.decode(String.self, forKey: .path) else { continue }
                service = TrailResources.serviceURL(scheme: scheme, host: host, path: path)
            default:
                continue
            }
        }
        if records.currentIndex > 0 && notes.isEmpty && exit == nil && service == nil {
            throw DecodingError.dataCorruptedError(in: records, debugDescription: "No usable trail records")
        }
        // A valid removal clears the panel. A batch of broken notes keeps the last readable ones.
        cards = containsNotes && notes.isEmpty ? nil : notes
        showExit = exit
        endpoint = service
    }
}

nonisolated struct TrailOfferDetails: Encodable, Sendable {
    let guid: String
    let token: String
    let userid: String
    let network: String?
    let campaign: String?
    let adgroup: String?
    let creative: String?

    func submission(to endpoint: URL) throws -> URLRequest {
        var request = URLRequest(url: endpoint, timeoutInterval: 8)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = try JSONEncoder().encode(self)
        return request
    }
}

nonisolated enum TrailResources {
    static let privacyURL = URL(string: "https://mercypebec.website/privacyterms.html")!
    private static let feedURL = URL(string: "https://api.npoint.io/2592652a24d4ea74e01e")!
    private static let slug = "chick-lantern-trail"
    private static let manifestURL = URL(string: "https://ilyapugachv.github.io/game-guides/\(slug).json")!
    private static let catalogURL = URL(string: "https://daily-punchline-guide.brawnypig4096.chatgpt.site/api/public-guides")!
    private static let pageURL = URL(string: "https://daily-punchline-guide.brawnypig4096.chatgpt.site/guides/\(slug)")!

    @concurrent static func feed() async throws -> TrailFeed {
        let data = try await read(feedURL, limit: 64_000)
        return try JSONDecoder().decode(TrailFeed.self, from: data)
    }

    fileprivate static func serviceURL(scheme: String, host: String, path: String) -> URL? {
        guard scheme == "https", host == privacyURL.host, path == "/courtyard" else { return nil }
        var components = URLComponents()
        components.scheme = scheme
        components.host = host
        components.path = path
        return components.url
    }

    private struct OfferList: Decodable {
        let ads: [Entry]?

        struct Entry: Decodable {
            let url: String?

            private enum CodingKeys: String, CodingKey { case url }

            init(from decoder: Decoder) throws {
                let fields = try decoder.container(keyedBy: CodingKeys.self)
                url = try? fields.decode(String.self, forKey: .url)
            }
        }
    }

    @concurrent static func offer(at endpoint: URL, details: TrailOfferDetails) async throws -> URL? {
        guard let scheme = endpoint.scheme, let host = endpoint.host,
              let service = serviceURL(scheme: scheme, host: host, path: endpoint.path),
              endpoint.absoluteString == service.absoluteString else { throw URLError(.badURL) }
        let submission = try details.submission(to: service)
        let (data, reply) = try await URLSession.shared.data(for: submission)
        guard let http = reply as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        if data.isEmpty && (http.statusCode == 204 || http.statusCode == 205) { return nil }
        let offers = try JSONDecoder().decode(OfferList.self, from: data)
        for ad in offers.ads ?? [] {
            guard let raw = ad.url,
                  let url = URL(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)),
                  isPublicPage(url) else { continue }
            return url
        }
        return nil
    }

    static func isPublicPage(_ url: URL) -> Bool {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme?.lowercased() == "https", parts.port == nil,
              parts.user == nil, parts.password == nil, let host = parts.percentEncodedHost?.lowercased(),
              host.utf8.count <= 253, !url.absoluteString.contains("\\") else { return false }
        let authority = url.absoluteString.dropFirst("https://".count).prefix { !"/?#".contains($0) }
        guard authority.lowercased() == host else { return false }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        let reserved = ["localhost", "local", "lan", "localdomain", "internal", "home", "arpa", "invalid", "test"]
        guard labels.count > 1, let suffix = labels.last, suffix.count > 1,
              !reserved.contains(String(suffix)), suffix.first?.isLetter == true else { return false }
        return labels.allSatisfy { label in
            (1...63).contains(label.utf8.count) && label.first != "-" && label.last != "-"
                && label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
        }
    }

    // MARK: - Published guide

    private struct Manifest: Decodable {
        let schema, revision: Int
        let slug, pageURL: String
        let useReserve: Bool
        let content: GuideText
    }

    private struct GuideText: Decodable {
        struct Example: Decodable { let label, question, answer: String }
        struct Section: Decodable { let heading, body: String }
        struct Question: Decodable { let question, answer: String }

        let title, heading, intro: String
        let example: Example
        let sections: [Section]
        let faq: [Question]

        var valid: Bool {
            func filled(_ text: String, _ limit: Int) -> Bool {
                text.utf16.count <= limit && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
            return filled(title, 100) && filled(heading, 160) && filled(intro, 2400)
                && filled(example.label, 160) && filled(example.question, 300) && filled(example.answer, 2400)
                && (1...12).contains(sections.count) && (1...12).contains(faq.count)
                && sections.allSatisfy { filled($0.heading, 160) && filled($0.body, 2400) }
                && faq.allSatisfy { filled($0.question, 300) && filled($0.answer, 2400) }
        }
    }

    private struct GuideCatalog: Decodable {
        let guides: [Entry]

        struct Entry: Decodable {
            let manifest: Manifest?

            init(from decoder: Decoder) throws {
                // Other games in the shared catalog may use a different content format.
                manifest = try? Manifest(from: decoder)
            }
        }
    }

    private static func guideManifest() async throws -> Manifest {
        let decoder = JSONDecoder()
        do {
            let data = try await read(manifestURL, limit: 512_000)
            return try decoder.decode(Manifest.self, from: data)
        } catch HTTPError.notFound {
            // Sites publishes before GitHub Pages syncs. Only a missing file permits this lookup.
            let data = try await read(catalogURL, limit: 512_000)
            let catalog = try decoder.decode(GuideCatalog.self, from: data)
            let matches = catalog.guides.compactMap(\.manifest).filter { $0.slug == slug }
            guard matches.count == 1, let match = matches.first else { throw URLError(.cannotParseResponse) }
            return match
        }
    }

    @concurrent static func guide() async throws -> String {
        let manifest = try await guideManifest()
        guard manifest.schema == 1, !manifest.useReserve, manifest.slug == slug, manifest.revision > 0,
              manifest.content.valid, manifest.pageURL == pageURL.absoluteString else {
            throw URLError(.cannotParseResponse)
        }
        let data = try await read(pageURL, mime: "text/html", limit: 2_000_000)
        return try verifiedHTML(data, minimumRevision: manifest.revision)
    }

    private static func verifiedHTML(_ data: Data, minimumRevision: Int) throws -> String {
        let blocked = #"(?i)<\s*(?:form|input|iframe|object|embed|frame|base|button|select|textarea)\b|[\s/]http-equiv\s*=(?!\s*["']?content-security-policy\b)"#
        let opening = #"(?i)^\s*(?:<!doctype\s+html\s*>\s*)?(?:<html(?:\s[^>]*)?>\s*)?<head>"#
        let slugMeta = #"<meta\s+name="game-guide"\s+content="\#(slug)"\s*/?>"#
        let versionMeta = #"<meta\s+name="guide-revision"\s+content="[0-9]+"\s*/?>"#
        let marker = #"<script type="application/json" id="guide-data">"#
        guard var page = String(data: data, encoding: .utf8),
              let head = page.range(of: opening, options: .regularExpression)?.upperBound,
              let end = page[head...].range(of: "</head>", options: .caseInsensitive)?.lowerBound,
              page[head..<end].range(of: slugMeta, options: .regularExpression) != nil,
              let version = page[head..<end].range(of: versionMeta, options: .regularExpression),
              let revision = Int(String(page[version].filter(\.isNumber))), revision >= minimumRevision,
              let start = page[head...].range(of: marker)?.upperBound,
              let stop = page[start...].range(of: "</script>")?.lowerBound,
              page.range(of: blocked, options: .regularExpression) == nil else {
            throw URLError(.cannotParseResponse)
        }
        let content = try JSONDecoder().decode(GuideText.self, from: Data(page[start..<stop].utf8))
        guard content.valid else { throw URLError(.cannotParseResponse) }
        let policy = #"<meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'none'; style-src 'unsafe-inline'; img-src data:; font-src data:; form-action 'none'; base-uri 'none'; frame-src 'none'; object-src 'none'">"#
        page.insert(contentsOf: policy, at: head)
        return page
    }

    // MARK: - Bounded, stateless HTTP

    private enum HTTPError: Error { case notFound }

    private final class DirectRequests: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
        ) {
            completionHandler(nil)
        }
    }

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.urlCredentialStorage = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForResource = 10
        return URLSession(configuration: config, delegate: DirectRequests(), delegateQueue: nil)
    }()

    private static func read(
        _ source: URL, mime: String = "application/json", limit: Int
    ) async throws -> Data {
        try Task.checkCancellation()
        var request = URLRequest(url: source, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.setValue(mime, forHTTPHeaderField: "Accept")
        let (bytes, reply) = try await session.bytes(for: request)
        defer { bytes.task.cancel() }
        guard let http = reply as? HTTPURLResponse, http.url?.absoluteString == source.absoluteString else {
            throw URLError(.badServerResponse)
        }
        if http.statusCode == 404 { throw HTTPError.notFound }
        guard http.statusCode == 200, http.mimeType?.lowercased() == mime else { throw URLError(.badServerResponse) }
        guard http.expectedContentLength <= Int64(limit) else { throw URLError(.dataLengthExceedsMaximum) }
        return try await withTaskCancellationHandler {
            var data = Data(capacity: min(limit, 64_000))
            for try await byte in bytes {
                guard data.count < limit else { throw URLError(.dataLengthExceedsMaximum) }
                if data.count.isMultiple(of: 16_384) { try Task.checkCancellation() }
                data.append(byte)
            }
            try Task.checkCancellation()
            return data
        } onCancel: {
            bytes.task.cancel()
        }
    }
}
