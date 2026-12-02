import Foundation

enum Archive {
    // The caller supplies a fresh folder. Never overwrite an existing vault.
    static func write(_ items: [Favorite], into folder: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: false)
        do {
            var topics: [String:[String]] = [:], days: [String:[String]] = [:]
            let day = DateFormatter()
            day.locale = Locale(identifier: "en_US_POSIX"); day.dateFormat = "yyyy-MM-dd"
            for (index, item) in items.enumerated() {
                let path = "条目/\(index + 1).md"
                let name = item.displayTitle.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "]", with: "\\]")
                let entry = "- [\(name)](../\(path))"
                topics[Catalog.path(item.category), default: []].append(entry)
                if let date = item.importedAt { days[day.string(from: date), default: []].append(entry) }
                var parts = ["# " + item.title, (item.sources ?? ["收藏"]).joined(separator: "、")]
                if !item.isExample { parts.append(item.id) }
                for (heading, body) in [("用途",Catalog.path(item.category)),("提要",item.summary),("机器原稿",item.transcript ?? ""),("人工校对稿",item.corrected ?? ""),("我的知识笔记",item.note)] where !body.isEmpty {
                    parts.append("## " + heading + "\n\n" + body)
                }
                try write(parts.joined(separator: "\n\n"), path, folder)
            }
            let overview = topics.keys.sorted().map { "## \($0)\n\n" + topics[$0]!.joined(separator: "\n").replacingOccurrences(of:"(../条目/", with:"(条目/") }
            try write((["# 收藏总览"] + overview).joined(separator:"\n\n"), "总览.md", folder)
            for (date, entries) in days { try write("# " + date + " 新入库\n\n" + entries.joined(separator:"\n"), "每日新增/" + date + ".md", folder) }
        } catch { try? fm.removeItem(at: folder); throw error }
    }
    private static func write(_ text: String, _ path: String, _ root: URL) throws {
        let url = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories:true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }
}
