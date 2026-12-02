import Foundation

extension Shelf {
    static var examples: [Favorite] {
        let now = Date()
        return [
            Favorite(id:"example-noodles", title:"红烧牛肉面试吃：适合囤在家里吗？", summary:"一条虚构的试吃记录。放进「生活 / 美食与做饭」，下次补货时再看。", categories:["想买的"],sources:["收藏"],importedAt:now),
            Favorite(id:"example-recipe", title:"周末做饭：番茄鸡蛋面", summary:"示例食谱。", categories:["想做的菜"],note:"下次只有一个锅时，先炒番茄，再加水煮面。",sources:["收藏"], importedAt:now,transcript:"我先把番茄炒出汁，再加水。水开以后煮面。"),
            Favorite(id:"example-walk", title:"周末散步：沿河走一小时", summary:"示例路线，出门前再看。", categories:["想去的地方"], sources:["喜欢"], importedAt:now)
        ]
    }
}
