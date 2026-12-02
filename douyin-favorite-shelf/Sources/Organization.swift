import Foundation

enum Catalog {
    static let sections: [(name: String, children: [String])] = [
        ("工作", ["AI 新闻", "工具", "项目", "价值观", "内容创作", "商业与经营"]),
        ("学习", ["概念与原理", "技能教程", "学习方法", "书籍与课程"]),
        ("生活", ["美食与做饭", "健康与运动", "旅行与去处", "购物与家居", "兴趣与娱乐"])
    ]
    static let pending = "待分类"
    static func path(_ category: String) -> String {
        guard let parent = sections.first(where: { $0.children.contains(category) }) else { return pending }
        return parent.name + " / " + category
    }

    private static let rules: [(String, String)] = [
        ("美食与做饭", "食谱 菜谱 家常菜 试吃 好吃 红烧牛肉面 下饭菜 番茄鸡蛋 烘焙 做饭 餐厅 探店"),
        ("健康与运动", "健身 拉伸 跑步 健康 运动计划 营养 瑜伽"),
        ("旅行与去处", "旅行 徒步 自驾 路线攻略 周末散步 住宿 旅游"),
        ("购物与家居", "收纳 家居 装修 商品测评 选购 清洁 囤货 购物"),
        ("兴趣与娱乐", "影评 乐评 歌单 游戏实况 兴趣爱好 音乐节 追剧 电影推荐"),
        ("书籍与课程", "书单 书评 读书笔记 课程推荐 一本好书 推荐课程"),
        ("学习方法", "费曼学习法 学习方法 记忆法 复习计划 背单词 学习效率"),
        ("价值观", "价值观 信息差 认知差 客户信任 商业骗局 流量为王 做事原则 长期主义 被看见不等于"),
        ("概念与原理", "原理 概念 区别 是什么 背后的 底层逻辑 用户画像 为什么"),
        ("AI 新闻", "新模型 模型发布 发布会 release 新版本 大更新 这次更新 迭代了 首发 新功能 ai新闻"),
        ("项目", "开源项目 github 开源仓库 源码 部署 开源交易 项目分享 项目复盘"),
        ("工具", "软件 插件 工具 开源工具 助手 工作流 录屏 自动剪辑 自动化 skill 智能体 机器人"),
        ("内容创作", "拍摄 花字 拍视频 剪辑 选题 发作品 完播 起号 短视频运营 剪映 运镜 播放量 涨粉 口播 拍片"),
        ("商业与经营", "外贸 获客 变现 定价 电商 商业 销售 开店 赚钱 带货 成交 经营 营销 创业"),
        ("技能教程", "教程 学英语 零基础 从零 设置 技巧 教你 入门 git 和 github 学会 编程")
    ]
    static func suggest(_ item: Favorite) -> String {
        let caption = Titles.caption(item).lowercased()
        let lead = (item.shortTitle ?? "").lowercased() + " " + String(caption.prefix(85)).components(separatedBy: "#")[0]
        let source = lead + " " + String((caption + " " + item.summary + " " + (item.corrected ?? item.transcript ?? "")).prefix(1200))
        var best = (category: pending, score: 0)
        for (name, cues) in rules {
            let score = cues.split(separator: " ").reduce(0) { sum, cue in
                let word = String(cue)
                guard source.contains(word) else { return sum }
                return sum + (lead.contains(word) ? 5 : 1) + (word.count >= 4 && lead.contains(word) ? 3 : 0)
            }
            if score > best.score { best = (name, score) }
        }
        return best.category
    }
}

enum Titles {
    static func applyIndex(_ markdown: String, to items: inout [Favorite]) -> Int {
        // Only indexed table entries qualify; links in surrounding prose may use shorthand.
        let regex = try! NSRegularExpression(pattern: #"(?m)^\|\s*\d+\s*\|\s*\[([^\]\n]+)\]\((https://www\.douyin\.com/(?:video|note)/\d+)\)\s*\|"#)
        let source = markdown as NSString
        var titles: [String:String] = [:]
        for match in regex.matches(in:markdown,range:NSRange(location:0,length:source.length)) {
            titles[source.substring(with:match.range(at:2))] = source.substring(with:match.range(at:1))
        }
        var count = 0
        for i in items.indices where items[i].excludedOwnCollection != true && items[i].shortTitle == nil {
            if let title = titles[items[i].id] {
                items[i].shortTitle = title
                if items[i].manualCategories != true || items[i].primaryCategory == Catalog.pending { items[i].primaryCategory = Catalog.suggest(items[i]) }
                count += 1
            }
        }
        return count
    }

    static func caption(_ item: Favorite) -> String {
        var text = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if let colon = text.firstIndex(of: "：") {
            let prefix = String(text[..<colon])
            // Web thumbnails combine the author with a space-separated description or tags.
            if prefix == item.author || (prefix.count < 24 && !item.isExample &&
                (text.contains("#") || text.count > 55) && !prefix.contains("？")) {
                text = String(text[text.index(after: colon)...])
            }
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func display(_ item: Favorite) -> String {
        if let custom = item.shortTitle, !custom.isEmpty { return custom }
        let text = caption(item)
        if text == item.id || text.isEmpty { return "抖音作品 " + String(item.id.split(separator: "/").last ?? "").suffix(8) }
        let parts = text.components(separatedBy: "#")
        let tags = parts.dropFirst().compactMap { $0.split(whereSeparator: { $0.isWhitespace }).first.map(String.init) }
        var head = parts[0].trimmingCharacters(in: .whitespacesAndNewlines)
        if head.count < 5, !head.isEmpty, parts.count > 1, !parts[1].hasPrefix(" ") {
            head += parts[1].prefix(while: { !$0.isWhitespace })
        }
        head = head.replacingOccurrences(of: #"^(第\s*\d+\s*[集期]|【\d+期】)\s*"#, with: "", options: .regularExpression)
        let phrases = head.components(separatedBy: CharacterSet(charactersIn: "！？!?。\n｜")).filter { !$0.isEmpty }
        var title = phrases.first ?? ""
        if title.count < 5, phrases.count > 1 { title += " " + phrases[1] }
        if title.isEmpty || (title.contains("太好吃") || title.contains("要试试")), let tag = tags.first { title = tag }
        if title.count > 22, let cut = title.range(of: #"(?<=.{6})\s+(?=[\p{Han}])"#, options: .regularExpression) {
            title = String(title[..<cut.lowerBound])
        }
        title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty ? "未命名作品" : (title.count > 30 ? String(title.prefix(29)) + "…" : title)
    }
}
