import Foundation

@main enum ModelCheck {
    static func main() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let example = Shelf.examples[1]
        precondition(example.matchesText.contains("炒出汁"))
        let work = WebWork(url:"https://www.douyin.com/video/123",title:"家常菜做法")
        var items: [Favorite] = []
        precondition(Shelf.merge([work,work],source:"收藏",into:&items) == 1)
        items[0].note = "我自己的做法"; items[0].due = Date()
        precondition(Shelf.merge([work],source:"喜欢",into:&items) == 0)
        precondition(items[0].sources == ["收藏","喜欢"] && items[0].category == "美食与做饭")
        precondition(items[0].note == "我自己的做法" && items[0].due != nil)
        let ownerIDs: Set<String> = ["123"]
        var checked = items
        Shelf.excludePrevious(ownerIDs, in:&checked)
        precondition(checked[0].excludedOwnCollection == true && checked[0].note == items[0].note)
        precondition(checked[0].sources == ["收藏","喜欢"])
        var fresh: [Favorite] = []
        let another = WebWork(url:"https://www.douyin.com/video/456",title:work.title)
        precondition(Shelf.merge([work,another],source:"收藏",ownIDs:ownerIDs,into:&fresh) == 1 && fresh[0].id == another.url)
        precondition(Shelf.importLines(work.url,ownIDs:ownerIDs,into:&fresh).excluded == 1)
        precondition(Shelf.merge([work],source:"喜欢",ownIDs:ownerIDs,into:&fresh) == 1)
        let today = Date()
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: today)!
        precondition(items[0].addedToCollection(on: today) && !items[0].addedToCollection(on: yesterday))
        precondition(!checked[0].addedToCollection(on: today))
        var liked = [Favorite(id: work.url, title: work.title, sources: ["喜欢"], importedAt: yesterday)]
        precondition(!liked[0].addedToCollection(on: yesterday))
        _ = Shelf.merge([work], source: "收藏", into: &liked)
        precondition(liked[0].addedToCollection(on: today))
        let firstDate = liked[0].collectionDate
        _ = Shelf.merge([work], source: "收藏", into: &liked)
        precondition(liked[0].collectionDate == firstDate)
        let legacy = Data(#"[{"id":"old","title":"旧收藏","summary":"","categories":[],"author":"","note":"保留","reminderText":""}]"#.utf8)
        let old = try JSONDecoder().decode([Favorite].self,from:legacy)
        precondition(old[0].note == "保留" && old[0].transcript == nil)
        precondition(old[0].inKnowledgeBase && !old[0].addedToCollection(on: today))
        var chosen = Favorite(id:"test",title:"红烧牛肉面速食试吃")
        let organized = Shelf.organize([chosen])
        precondition(organized[0].category == "美食与做饭" && !organized[0].inKnowledgeBase)
        precondition(Shelf.organize(organized) == organized)
        chosen.knowledgeMember = true
        let roundTrip = try JSONDecoder().decode(Favorite.self, from:JSONEncoder().encode(chosen))
        precondition(roundTrip.inKnowledgeBase && roundTrip.note.isEmpty)
        chosen.note = "保留心得"; chosen.knowledgeMember = false
        chosen.primaryCategory = Catalog.pending; chosen.manualCategories = true
        precondition(!chosen.inKnowledgeBase && Shelf.organize([chosen])[0] == chosen)
        try Archive.write(items + [example], into:folder)
        let md = try String(contentsOf:folder.appendingPathComponent("条目/2.md"),encoding:.utf8)
        precondition(md.contains("机器原稿") && md.contains("我的知识笔记"))
        let days = try FileManager.default.contentsOfDirectory(atPath:folder.appendingPathComponent("每日新增").path)
        precondition(days.count == 1)
        let matched = Titles.applyIndex("| 1 | [手动整理的短标题](https://www.douyin.com/video/123) |",to:&items)
        precondition(matched == 1 && items[0].displayTitle == "手动整理的短标题")
        precondition(Titles.applyIndex("| 1 | [覆盖](https://www.douyin.com/video/123) |",to:&items) == 0)
        var synced = items[0]
        synced.taskHint = "做饭时参考"
        let file = try KnowledgeFile.save(synced,to:folder)
        let existing = try String(contentsOf:file,encoding:.utf8)
        try (existing + "外部补充").write(to:file,atomically:true,encoding:.utf8)
        synced.note = "先炒番茄"
        let sameFile = try KnowledgeFile.save(synced,to:folder)
        let updated = try String(contentsOf:sameFile,encoding:.utf8)
        precondition(file == sameFile && updated.contains("先炒番茄") && updated.contains("外部补充") && updated.contains("做饭时参考"))
        try updated.replacingOccurrences(of:"先炒番茄",with:"手动改了正文").write(to:file,atomically:true,encoding:.utf8)
        precondition((try? KnowledgeFile.save(synced,to:folder)) == nil)
        synced.excludedOwnCollection = true
        precondition((try? KnowledgeFile.save(synced,to:folder)) == nil)
        print("通过：增量导入、跨来源去重、笔记与提醒保留、旧格式读取、逐字稿搜索、Markdown 导出。")
    }
}
