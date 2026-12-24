import Foundation

/// A picture on NASA's or Wikimedia Commons' site: free to use, and never smaller than 4K.
struct OnlineWallpaper: Identifiable, Equatable {
    enum Source: String, CaseIterable { case nasa, commons }
    enum Problem: Error { case busy, unreadable }

    static let smallest = CGSize(width: 3840, height: 2160), largestFile = 100_000_000

    let id: String
    let title: String
    let credit: String
    let page: URL
    let preview: URL
    let file: URL
    let size: CGSize
    let bytes: Int?

    /// Twice as wide as high or more: for one picture across several displays.
    static func isWide(_ size: CGSize) -> Bool { size.height > 0 && size.width / size.height >= 2 }

    private static func isGood(_ width: Int, _ height: Int, _ bytes: Int?) -> Bool {
        width >= Int(smallest.width) && height >= Int(smallest.height) && width >= height && bytes ?? 0 <= largestFile
    }

    // MARK: Asking

    struct Topic: Identifiable, Equatable {
        /// The English word, because that is what the sites search for.
        let name: String
        /// The word in the user's language.
        let title: String
        /// What Wikimedia Commons calls its best pictures of it. NASA searches for the name.
        var category: String?
        var id: String { name }
    }

    static func topics(_ source: Source) -> [Topic] {
        switch source {
        case .nasa: [("Nebula", String(localized: "Nebula")), ("Galaxy", String(localized: "Galaxy")), ("Earth", String(localized: "Earth")), ("Moon", String(localized: "Moon")), ("Mars", String(localized: "Mars")), ("Saturn", String(localized: "Saturn")), ("Aurora", String(localized: "Aurora"))].map { Topic(name: $0.0, title: $0.1) }
        case .commons: [("Landscapes", String(localized: "Landscapes"), "landscapes"), ("Mountains", String(localized: "Mountains"), "mountains"), ("Cities", String(localized: "Cities"), "cityscapes"), ("Skylines", String(localized: "Skylines"), "skylines"), ("Twilight", String(localized: "Twilight"), "twilights"), ("Sunrises", String(localized: "Sunrises"), "sunrises"), ("Sunsets", String(localized: "Sunsets"), "sunsets"),
                        ("Lakes", String(localized: "Lakes"), "lakes"), ("Beaches", String(localized: "Beaches"), "beaches"), ("Waterfalls", String(localized: "Waterfalls"), "waterfalls"), ("Forests", String(localized: "Forests"), "forests"), ("Clouds", String(localized: "Clouds"), "clouds"), ("Fog", String(localized: "Fog"), "fog"), ("Reflections", String(localized: "Reflections"), "reflections"), ("Flowers", String(localized: "Flowers"), "flowers"),
                        ("Nebulae", String(localized: "Nebulae"), "nebulae in the Milky Way")].map { Topic(name: $0.0, title: $0.1, category: "Category:Featured pictures of " + $0.2) }
        }
    }

    /// The only places this feature connects to.
    static func isAllowed(_ url: URL) -> Bool {
        url.scheme == "https" && ["images-api.nasa.gov", "images-assets.nasa.gov", "commons.wikimedia.org", "upload.wikimedia.org", "thumb.wikimedia.org"].contains(url.host ?? "")
    }

    /// `after` is where the last answer ended.
    static func address(_ source: Source, search: String, after: String? = nil, isWide: Bool) -> URL? {
        var address: URLComponents?
        switch source {
        case .nasa:
            address = URLComponents(string: "https://images-api.nasa.gov/search")
            address?.queryItems = [.init(name: "q", value: search), .init(name: "media_type", value: "image"), .init(name: "page_size", value: "100"), .init(name: "page", value: after ?? "1")]
        case .commons:
            // Words that mean something to the search are taken as plain words. The pictures are ones that its users voted the best.
            let words = search.split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
            let size = isWide ? "filew:>7679 fileh:2160,3840" : "filew:>3839 fileh:>2159"
            address = URLComponents(string: "https://commons.wikimedia.org/w/api.php")
            address?.queryItems = [
                .init(name: "action", value: "query"), .init(name: "format", value: "json"), .init(name: "formatversion", value: "2"),
                .init(name: "prop", value: "imageinfo"), .init(name: "iiprop", value: "url|size|mime|extmetadata"), .init(name: "iiurlwidth", value: "500"),
                .init(name: "iiextmetadatafilter", value: "LicenseShortName|Artist")
            ]
            // A topic is a list that is there already, which is much less work for the site than a search.
            if let category = topics(source).first(where: { $0.name.lowercased() == search.lowercased() })?.category {
                address?.queryItems? += [.init(name: "generator", value: "categorymembers"), .init(name: "gcmtitle", value: category), .init(name: "gcmtype", value: "file"), .init(name: "gcmlimit", value: "50"),
                                         .init(name: "gcmsort", value: "timestamp"), .init(name: "gcmdir", value: "desc")]
                if let after { address?.queryItems?.append(.init(name: "gcmcontinue", value: after)) }
            } else {
                address?.queryItems? += [.init(name: "generator", value: "search"), .init(name: "gsrnamespace", value: "6"), .init(name: "gsrlimit", value: "50"), .init(name: "gsroffset", value: after ?? "0"),
                                         .init(name: "gsrsearch", value: "\(words) incategory:\"Featured pictures on Wikimedia Commons\" filemime:jpeg \(size)")]
            }
        }
        // Left as it is by URLComponents, and read as a space by servers.
        let query = address?.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        address?.percentEncodedQuery = query
        return address?.url
    }

    // MARK: Reading

    /// The good ones of an answer, and where the next one starts. Nil at the end.
    static func read(_ data: Data, from source: Source) throws -> (found: [OnlineWallpaper], next: String?) {
        switch source {
        case .nasa: try nasa(data)
        case .commons: try commons(data)
        }
    }

    private struct NASA: Decodable {
        struct Collection: Decodable { let items: [Item]; let links: [Next]? }
        struct Next: Decodable { let rel: String?; let href: String? }
        struct Item: Decodable { let data: [Facts]; let links: [Link]? }
        struct Facts: Decodable { let nasa_id: String; let title: String?; let center: String?; let photographer: String?; let secondary_creator: String? }
        struct Link: Decodable { let href: String; let width: Int?; let height: Int?; let size: Int? }
        let collection: Collection
    }

    private static func nasa(_ data: Data) throws -> ([OnlineWallpaper], String?) {
        guard let answer = try? JSONDecoder().decode(NASA.self, from: data) else { throw Problem.unreadable }
        let found = answer.collection.items.compactMap { item -> OnlineWallpaper? in
            guard let facts = item.data.first, let links = item.links,
                  let page = URL(string: "https://images.nasa.gov/details/" + (facts.nasa_id.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")) else { return nil }
            func ending(_ link: NASA.Link) -> String { (link.href as NSString).pathExtension.lowercased() }
            let good = links.filter { isGood($0.width ?? 0, $0.height ?? 0, $0.size) && Wallpaper.isPicture("a." + ending($0)) }
            // A TIFF is many times larger, and looks the same.
            let best = good.max { ($0.width ?? 0, ending($0).hasPrefix("tif") ? 0 : 1) < ($1.width ?? 0, ending($1).hasPrefix("tif") ? 0 : 1) }
            let small = links.filter { ($0.width ?? 0) >= 400 && !ending($0).hasPrefix("tif") }.min { ($0.width ?? 0) < ($1.width ?? 0) }
            guard let best, let file = web(best.href), let small, let preview = web(small.href) else { return nil }
            let maker = plain(facts.photographer ?? facts.secondary_creator ?? ""), credit = maker.isEmpty ? "NASA" : maker.localizedCaseInsensitiveContains("NASA") ? maker : "NASA, " + maker
            return OnlineWallpaper(id: facts.nasa_id, title: plain(facts.title ?? facts.nasa_id), credit: credit, page: page, preview: preview, file: file,
                                   size: CGSize(width: best.width ?? 0, height: best.height ?? 0), bytes: best.size)
        }
        let next = answer.collection.links?.first { $0.rel == "next" }?.href.flatMap { URLComponents(string: $0)?.queryItems?.first { $0.name == "page" }?.value }
        return (found, next)
    }

    private struct Commons: Decodable {
        struct Query: Decodable { let pages: [Page] }
        struct Page: Decodable { let title: String; let index: Int?; let imageinfo: [Info]? }
        struct Info: Decodable { let url: String; let thumburl: String?; let descriptionurl: String; let width: Int; let height: Int; let size: Int?; let extmetadata: [String: Value]? }
        struct Value: Decodable {
            let value: String?
            init(from decoder: Decoder) throws { value = try? decoder.container(keyedBy: CodingKeys.self).decode(String.self, forKey: .value) }
            enum CodingKeys: CodingKey { case value }
        }
        struct Failure: Decodable { let code: String }
        struct Continue: Decodable { let gsroffset: Int?; let gcmcontinue: String? }
        let query: Query?
        let error: Failure?
        let `continue`: Continue?
    }

    private static func commons(_ data: Data) throws -> ([OnlineWallpaper], String?) {
        guard let answer = try? JSONDecoder().decode(Commons.self, from: data) else { throw Problem.unreadable }
        if let code = answer.error?.code { throw code.contains("busy") || code.contains("ratelimit") || code == "maxlag" ? Problem.busy : Problem.unreadable }
        let found = (answer.query?.pages ?? []).sorted { $0.index ?? 0 < $1.index ?? 0 }.compactMap { one -> OnlineWallpaper? in
            guard let info = one.imageinfo?.first, isGood(info.width, info.height, info.size), Wallpaper.isPicture(one.title), let file = web(info.url), let preview = web(info.thumburl ?? ""), let page = URL(string: info.descriptionurl), page.scheme == "https" else { return nil }
            let name = one.title.split(separator: ":", maxSplits: 1).last.map(String.init) ?? one.title
            let credit = [info.extmetadata?["Artist"]?.value, info.extmetadata?["LicenseShortName"]?.value].compactMap { $0.map(plain) }.filter { !$0.isEmpty }.joined(separator: ", ")
            return OnlineWallpaper(id: one.title, title: (name as NSString).deletingPathExtension, credit: credit, page: page, preview: preview, file: file,
                                   size: CGSize(width: info.width, height: info.height), bytes: info.size)
        }
        return (found, answer.continue?.gcmcontinue ?? answer.continue?.gsroffset.map(String.init))
    }

    /// Only from the known places, and without the part that counts visitors.
    private static func web(_ text: String) -> URL? {
        guard var address = URLComponents(string: text) ?? text.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed).flatMap({ URLComponents(string: $0) }) else { return nil }
        if address.scheme == "http" { address.scheme = "https" }
        address.query = nil
        return address.url.flatMap { isAllowed($0) ? $0 : nil }
    }

    /// Text without its web page code.
    static func plain(_ html: String) -> String {
        var text = html.replacingOccurrences(of: "<[^>]*>", with: "", options: .regularExpression)
        for (code, sign) in [("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&#039;", "'"), ("&nbsp;", " "), ("&#160;", " "), ("&amp;", "&")] { text = text.replacingOccurrences(of: code, with: sign) }
        text = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return text.count > 80 ? text.prefix(80) + "…" : text
    }

    // MARK: Saving

    /// Safe as a file name, and the same each time so that nothing is downloaded twice.
    var fileName: String {
        let ending = file.pathExtension.lowercased(), number = id.hasPrefix("File:") ? "" : " " + id
        let name = (title.prefix(70) + number).map { $0.isLetter || $0.isNumber || " -_,()'".contains($0) ? $0 : " " }
        let clean = String(name).split(separator: " ").joined(separator: " ")
        return (clean.isEmpty ? "Wallpaper" : String(clean.prefix(110))) + "." + (ending.isEmpty ? "jpg" : ending)
    }
}
