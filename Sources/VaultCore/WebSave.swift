import Foundation

/// Kept only while the native editor is open. No draft data goes to the page.
public struct WebSave {
    public let site:Site
    public let original:Item?
    public let generated:Bool
    public init(site:Site,original:Item?,generated:Bool) {
        self.site = site
        self.original = original
        self.generated = generated
    }
    public func changed(_ draft:Item) -> Bool {
        guard !draft.password.isEmpty else { return false }
        guard let original else { return true }
        return !draft.password.utf8.elementsEqual(original.password.utf8)
    }
    public func issue(_ draft:Item,current:Item?) -> String? {
        guard draft.info.type == .login, site.accepts(draft) else { return "请保留请求网站，或取消后从主窗口编辑。" }
        guard Merge.equal(current,original) else { return "原记录已变动，请取消并重新选择账户。" }
        if let original {
            guard original.id == draft.id, site.accepts(original) else { return "请重新选择匹配的原账户。" }
            guard changed(draft) else { return "请输入与原记录不同的新密码。" }
        }
        return nil
    }
}
