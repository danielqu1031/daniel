import Foundation

struct Favorite: Codable, Identifiable, Equatable {
    let id: String
    var title: String
    var summary = ""
    var categories: [String] = []
    var author = ""
    var note = ""
    var reminderText = ""
    var due: Date?
    var sources: [String]?
    var importedAt: Date?
    var firstCollectionAt: Date?
    var collectionDate: Date? {
        guard excludedOwnCollection != true, (sources ?? ["收藏"]).contains("收藏") else { return nil }
        return firstCollectionAt ?? importedAt
    }
    func addedToCollection(on day: Date, calendar: Calendar = .current) -> Bool {
        collectionDate.map { calendar.isDate($0, inSameDayAs: day) } ?? false
    }
    var transcript: String?
    var corrected: String?
    var excludedOwnCollection: Bool?
    var manualCategories: Bool?
    var shortTitle: String?
    var primaryCategory: String?
    var taskHint: String?
    var knowledgeMember: Bool?
    var category: String { primaryCategory ?? Catalog.suggest(self) }
    var displayTitle: String { Titles.display(self) }
    var inKnowledgeBase: Bool { knowledgeMember ?? !note.isEmpty }
    var isExample: Bool { id.hasPrefix("example-") }
    var matchesText: String { ([title, displayTitle, category, summary, author, note, reminderText, transcript ?? "", corrected ?? ""] + categories).joined(separator: " ") }
}

enum Shelf {
    static func organize(_ items: [Favorite]) -> [Favorite] {
        items.map { original in
            guard original.primaryCategory == nil else { return original }
            var item = original
            let manual = original.manualCategories == true ? original.categories.first(where: { Catalog.path($0) != Catalog.pending }) : nil
            item.primaryCategory = manual ?? Catalog.suggest(original)
            return item
        }
    }

    static func workID(_ link: String) -> String? {
        guard let url = URL(string:link), url.host == "www.douyin.com",
              url.path.range(of:#"^/(?:video|note)/[0-9]+/?$"#,options:.regularExpression) != nil else { return nil }
        return url.lastPathComponent
    }
    static func excludePrevious(_ ownIDs: Set<String>, in list: inout [Favorite]) {
        for i in list.indices where (list[i].sources ?? ["收藏"]).contains("收藏") {
            if let id = workID(list[i].id), ownIDs.contains(id) { list[i].excludedOwnCollection = true }
        }
    }

    static func merge(_ rows: [WebWork], source: String, ownIDs: Set<String> = [], into list: inout [Favorite]) -> Int {
        var index = Dictionary(list.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        var added = 0
        for row in rows {
            guard let url = URL(string: row.url), url.scheme == "https", url.host == "www.douyin.com",
                  url.path.range(of: #"^/(video|note)/[0-9]+$"#, options: .regularExpression) != nil else { continue }
            let key = "https://www.douyin.com" + url.path
            if source == "收藏", ownIDs.contains(url.lastPathComponent) { continue }
            if let position = index[key] {
                var sources = list[position].sources ?? ["收藏"]
                if !sources.contains(source) {
                    sources.append(source)
                    if source == "收藏" { list[position].firstCollectionAt = Date() }
                }
                list[position].sources = sources
                if list[position].title == key && !row.title.isEmpty {
                    list[position].title = row.title
                    if list[position].manualCategories != true { list[position].primaryCategory = Catalog.suggest(list[position]) }
                }
            } else {
                index[key] = list.count
                list.append(Favorite(id: key, title: row.title.isEmpty ? key : row.title,
                                     sources: [source], importedAt: Date(), manualCategories: false))
                added += 1
            }
        }
        return added
    }

    static func load(_ database: URL, seed: URL) throws -> [Favorite] {
        let file = FileManager.default.fileExists(atPath: database.path) ? database : seed
        return try JSONDecoder().decode([Favorite].self, from: Data(contentsOf: file))
    }
    static func save(_ items: [Favorite], to database: URL) throws {
        try FileManager.default.createDirectory(at: database.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(items).write(to: database, options: .atomic)
    }
    static func importLines(_ text: String, ownIDs: Set<String> = [], into list: inout [Favorite]) -> (added: Int, duplicates: Int, invalid: Int, excluded: Int) {
        let detector = try! NSRegularExpression(pattern: #"https?://[A-Za-z0-9.-]+/[A-Za-z0-9_/?=%&.\-]+"#)
        var known = Set(list.map(\.id))
        var added = 0, duplicates = 0, invalid = 0, excluded = 0
        for line in text.split(whereSeparator: \.isNewline).map(String.init) {
            guard let match = detector.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
                  let range = Range(match.range, in: line), let url = URL(string: String(line[range])),
                  let host = url.host?.lowercased(), host == "douyin.com" || host.hasSuffix(".douyin.com") else { invalid += 1; continue }
            let parts = url.pathComponents
            let key: String
            if parts.count >= 3, ["video","note"].contains(parts[1]), parts[2].allSatisfy(\.isNumber) {
                key = "https://www.douyin.com/" + parts[1] + "/" + parts[2]
            } else if host == "v.douyin.com", parts.count >= 2 {
                key = "https://v.douyin.com/" + parts[1] + "/"
            } else { invalid += 1; continue }
            if let id = workID(key), ownIDs.contains(id) { excluded += 1; continue }
            guard known.insert(key).inserted else { duplicates += 1; continue }
            let title = line.replacingCharacters(in: range, with: "").trimmingCharacters(in: .whitespaces)
            list.append(Favorite(id: key, title: title.isEmpty ? key : title, sources: ["收藏"], importedAt: Date(), manualCategories: false))
            added += 1
        }
        return (added, duplicates, invalid, excluded)
    }
}

struct WebWork: Decodable { let url: String; let title: String }
