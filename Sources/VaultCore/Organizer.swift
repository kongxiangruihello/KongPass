import Foundation

public enum OrganizeScope:String,CaseIterable {
    case all = "全部", imported = "导入账户", suggested = "有建议", duplicates = "重复", incomplete = "缺信息", idle = "久未使用", unknown = "使用未知"
}

public struct OrganizeRow:Identifiable {
    public let id:UUID
    public let name,login,host,category:String
    public let titleHint,categoryHint:String?
    public let duplicate:Bool
    public let gaps:[String]
    public let lastUsed:Date?
    public let idle:Bool
    public var suggested:Bool { titleHint != nil || categoryHint != nil }
    public var pending:Bool { duplicate || !gaps.isEmpty || suggested || category == "导入账户" }
    public func included(_ scope:OrganizeScope) -> Bool {
        switch scope {
        case .all:return true
        case .imported:return category == "导入账户"
        case .suggested:return suggested
        case .duplicates:return duplicate
        case .incomplete:return !gaps.isEmpty
        case .idle:return idle
        case .unknown:return lastUsed == nil
        }
    }
    public func matches(_ search:String) -> Bool {
        search.split(whereSeparator:{ $0.isWhitespace }).allSatisfy { word in
            [name,login,host,category].contains { $0.localizedStandardContains(String(word)) }
        }
    }
}

public struct OrganizeReport {
    public let rows:[OrganizeRow]
    public let revision:UUID
    private static let defaults:Set<String> = ["","个人","导入账户"]
    private static func label(_ host:String) -> (String?,String?) {
        let rules:[(String,String,String)] = [
            ("shisu.edu.cn","上海外国语大学","教学科研"),("fudan.edu.cn","复旦大学","教学科研"),
            ("cnki.net","中国知网","教学科研"),("jstor.org","JSTOR","教学科研"),
            ("zotero.org","Zotero","教学科研"),("orcid.org","ORCID","教学科研"),
            ("mail.google.com","Gmail","电子邮箱"),("outlook.live.com","Outlook","电子邮箱"),
            ("mail.qq.com","QQ 邮箱","电子邮箱"),("mail.163.com","网易邮箱","电子邮箱"),
            ("github.com","GitHub","开发工具"),("gitlab.com","GitLab","开发工具"),
            ("ankiweb.net","AnkiWeb","学习工具"),("simplenote.com","Simplenote","学习工具"),
            ("weibo.com","微博","社交媒体"),("douban.com","豆瓣","社交媒体"),
            ("apple.com","Apple","数字服务"),("icloud.com","iCloud","数字服务")]
        for (suffix,title,category) in rules where host == suffix || host.hasSuffix("." + suffix) {
            return (title,category)
        }
        if host.hasSuffix(".edu.cn") || host.hasSuffix(".edu") || host.hasSuffix(".ac.cn") { return (nil,"教学科研") }
        return (nil,nil)
    }
    public init(_ catalog:Catalog,plan:ReviewPlan,now:Date = Date()) {
        revision = catalog.revision
        let logins = catalog.items.filter { $0.info.type == .login }
        var categories = [String:Set<String>]()
        let sites = logins.map { Site($0.site,saved:true) }
        for (i,item) in logins.enumerated() where !Self.defaults.contains(item.category) {
            if let origin = sites[i]?.origin { categories[origin,default:[]].insert(item.category) }
        }
        var result = [OrganizeRow]()
        for (index,item) in logins.enumerated() {
            let site = sites[index]
            let host = site.flatMap { URL(string:$0.origin)?.host } ?? ""
            let name = item.name.trimmingCharacters(in:.whitespacesAndNewlines)
            let urlTitle = name.isEmpty || (!host.isEmpty && (name.lowercased() == host || name == item.site || name == site?.origin))
            let (brand,kind) = Self.label(host)
            var title:String?
            if urlTitle && !host.isEmpty {
                let proposal = brand.map { $0 + " · " + host } ?? host
                if proposal != name { title = proposal }
            }
            var category:String?
            if let site, Self.defaults.contains(item.category) {
                let prior = categories[site.origin] ?? []
                if prior.count <= 1 { category = prior.first ?? kind }
            }
            var gaps = [String]()
            if name.isEmpty { gaps.append("缺名称") }
            if site == nil { gaps.append(item.site.isEmpty ? "缺网址" : "网址待核对") }
            if item.login.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty { gaps.append("缺用户名") }
            if item.password.isEmpty { gaps.append("缺密码") }
            let visit = plan.track ? plan.visits[item.id].flatMap { $0 <= now ? $0 : nil } : nil
            let idle = visit.map { now.timeIntervalSince($0) >= Double(plan.idleDays)*86400 } ?? false
            result.append(OrganizeRow(id:item.id,name:item.name,login:item.login,host:host,category:item.category,
                titleHint:title,categoryHint:category,duplicate:catalog.duplicates.contains(item.id),gaps:gaps,lastUsed:visit,idle:idle))
        }
        rows = result
    }
}

public enum OrganizeEdit:String,CaseIterable {
    case suggest = "应用建议", name = "仅建议名称", group = "仅建议分类", category = "指定分类", tag = "添加标签", remove = "移除标签", star = "收藏", unstar = "取消收藏"
    public var hasInput:Bool { self == .category || self == .tag || self == .remove }
}

public struct OrganizePreview:Identifiable {
    public let id = UUID()
    public let revision:UUID
    public let operation:OrganizeEdit
    public struct Change:Identifiable {
        public let id:UUID
        public let title,summary:String
    }
    public let changes:[Change]
    private let next:[Item]
    public init(_ catalog:Catalog,report:OrganizeReport,ids:Set<UUID>,edit:OrganizeEdit,value:String = "") throws {
        guard catalog.revision == report.revision, !ids.isEmpty else { throw Failure.changed }
        let picked = report.rows.filter { ids.contains($0.id) }
        guard picked.count == ids.count else { throw Failure.changed }
        let old = catalog.items
        var result = old
        switch edit {
        case .suggest,.name,.group:
            for row in picked {
                guard let n = catalog.byID[row.id] else { throw Failure.changed }
                if edit != .group, let title = row.titleHint { result[n].name = title }
                if edit != .name, let category = row.categoryHint { result[n].category = category }
            }
        case .category:result = try BulkEdit.category(value).apply(old,ids:ids)
        case .tag,.remove:result = try BulkEdit.tag(value,remove:edit == .remove).apply(old,ids:ids)
        case .star,.unstar:result = try BulkEdit.favorite(edit == .star).apply(old,ids:ids)
        }
        var diffs = [Change]()
        for n in old.indices where ids.contains(old[n].id) {
            let a = old[n], b = result[n]
            var lines = [String]()
            if a.name != b.name { lines.append("名称  \(a.name) → \(b.name)") }
            if a.category != b.category { lines.append("分类  \(a.category) → \(b.category)") }
            if a.info.tags != b.info.tags { lines.append("标签  \(a.info.tags.joined(separator:"、")) → \(b.info.tags.joined(separator:"、"))") }
            if a.star != b.star { lines.append(b.star ? "加入收藏" : "取消收藏") }
            if !lines.isEmpty { diffs.append(Change(id:a.id,title:a.name + " · " + a.login,summary:lines.joined(separator:"\n"))) }
        }
        next = result
        revision = catalog.revision
        changes = diffs
        operation = edit
    }
    public func applying(to catalog:Catalog) throws -> [Item] {
        guard revision == catalog.revision, !changes.isEmpty else { throw Failure.changed }
        return next
    }
}
