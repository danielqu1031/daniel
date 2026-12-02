import Foundation
import CryptoKit

enum KnowledgeFile {
    static func save(_ item: Favorite, to folder: URL) throws -> URL {
        guard item.excludedOwnCollection != true, !item.isExample else {
            throw CocoaError(.fileWriteNoPermission)
        }
        let key = SHA256.hash(data: Data(item.id.utf8)).map { String(format: "%02x", $0) }.joined()
        let path = folder.appendingPathComponent("抖音收藏-" + (Shelf.workID(item.id) ?? String(key.prefix(20))) + ".md")
        let start = "<!-- 收藏家 " + key + " "
        let end = "<!-- 收藏家正文结束 " + key + " -->"
        var sections = ["# " + item.displayTitle, "分类：" + Catalog.path(item.category)]
        for (label, text) in [("适用任务", item.taskHint ?? ""), ("方法与个人备注", item.note),
                              ("内容提要", item.summary), ("原作说明", item.title),
                              ("校对逐字稿", item.corrected ?? ""), ("机器逐字稿", item.transcript ?? "")] where !text.isEmpty {
            sections.append("## " + label + "\n\n" + text)
        }
        sections.append("来源：" + item.id)
        let body = "\n" + sections.joined(separator: "\n\n") + "\n"
        func checksum(_ text: String) -> String {
            SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
        }
        let block = start + checksum(body) + " -->" + body + end
        if !FileManager.default.fileExists(atPath: path.path) {
            try Data((block + "\n\n## 补充笔记\n\n").utf8).write(to: path, options: .withoutOverwriting)
        } else {
            let previous = try String(contentsOf: path, encoding: .utf8)
            guard let first = previous.range(of: start),
                  let headerEnd = previous.range(of: " -->", range:first.upperBound..<previous.endIndex),
                  let last = previous.range(of: end, range:headerEnd.upperBound..<previous.endIndex),
                  previous[first.upperBound..<headerEnd.lowerBound] == checksum(String(previous[headerEnd.upperBound..<last.lowerBound])) else {
                throw NSError(domain:"Knowledge",code:1,userInfo:[NSLocalizedDescriptionKey:"同名文件或同步正文已在外部改动。请先把改动移到「补充笔记」，或给现有文件改名，再同步。"])
            }
            try previous.replacingCharacters(in: first.lowerBound..<last.upperBound, with: block)
                .write(to: path, atomically:true, encoding:.utf8)
        }
        return path
    }
}

