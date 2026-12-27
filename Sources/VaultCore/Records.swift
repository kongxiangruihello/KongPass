import Foundation

public enum Kind: String, Codable, CaseIterable {
    case login, identity, card, license, memo
    public var title: String {
        switch self {
        case .login: return "登录账户"
        case .identity: return "身份证件"
        case .card: return "银行卡"
        case .license: return "软件授权"
        case .memo: return "安全笔记"
        }
    }
    public var symbol: String {
        switch self {
        case .login: return "key.fill"
        case .identity: return "person.text.rectangle.fill"
        case .card: return "creditcard.fill"
        case .license: return "app.badge.fill"
        case .memo: return "note.text"
        }
    }
    public var template: [Extra] {
        switch self {
        case .login, .memo: return []
        case .identity: return [Extra("证件号码"), Extra("姓名",false), Extra("证件类型",false), Extra("签发机关",false), Extra("有效期至",false)]
        case .card: return [Extra("卡号"), Extra("持卡人",false), Extra("发卡银行",false), Extra("有效期",false)]
        case .license: return [Extra("授权码"), Extra("注册邮箱",false), Extra("版本",false), Extra("授权期限",false), Extra("购买日期",false)]
        }
    }
}

public struct Extra: Codable, Equatable, Identifiable {
    public var id = UUID()
    public var label: String
    public var value = ""
    public var secret: Bool
    public var preset: Bool
    public var personGroup: String?
    public init(_ name: String = "", _ masked: Bool = true) {
        label = name
        secret = masked
        preset = !name.isEmpty
    }
}
public struct RecordData: Codable, Equatable {
    public var profile: AssetProfile?
    public var person: Bool?
    public var billing: Billing?
    public var sortRank: Int?
    public var pinned: Bool?
    public var expiresOn: Date?
    public var advanceDays: Int?
    public var reviewOn: Date?
    public var addedAt: Date?
    public var modifiedAt: Date?
    public var mutedChecks: [String]?
    public var passwordUpdated: Date?
    public var otherSites: [String]?
    public var files: [Attachment]?
    public var history: [Former]?
    public var seed: String?
    public var type: Kind
    public var tags: [String] = []
    public var fields: [Extra]
    public init(_ kind: Kind) {
        type = kind
        fields = kind.template
    }
}
extension Item {
    public init(kind: Kind) {
        self.init()
        data = RecordData(kind)
    }
    public var info: RecordData {
        get { data ?? RecordData(.login) }
        set { data = newValue }
    }
    public static func tags(from text: String) -> [String] {
        var seen = Set<String>()
        return text.components(separatedBy: CharacterSet(charactersIn:",，、;；\n"))
            .map { $0.trimmingCharacters(in:.whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    }
    public var missing: String? {
        func blank(_ v: String) -> Bool { v.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty }
        if let seed = info.seed, !seed.isEmpty, OTP(seed) == nil { return "请检查动态验证码密钥或链接" }
        if blank(name) { return isPerson ? "请填写姓名" : "请填写名称" }
        if info.fields.contains(where: { !$0.preset && (blank($0.label) || $0.value.isEmpty) }) { return "请补全或移除空白自定义字段" }
        if isPerson {
            return !blank(note) || info.fields.contains { !blank($0.value) } || !(info.files ?? []).isEmpty
                ? nil : "请填写备注、至少一项资料或添加附件"
        }
        if isSubscription { return info.billing?.valid == true ? nil : "请填写有效金额，最多两位小数" }
        if assetFamily == .device {
            return info.fields.contains { !blank($0.value) } || !blank(note) ? nil : "请填写设备资料"
        }
        if info.profile == .note && !(info.files ?? []).isEmpty { return nil }
        switch info.type {
        case .login: return password.isEmpty ? "请填写密码" : nil
        case .memo: return blank(note) ? "请填写笔记正文" : nil
        default: return blank(info.fields.first?.value ?? "") ? "请填写" + (info.fields.first?.label ?? "主要字段") : nil
        }
    }
    public func included(in filter: String?) -> Bool {
        guard let filter else { return true }
        if filter == "people" { return isPerson }
        if filter.hasPrefix("asset:") { return assetFamily?.key == filter }
        return filter == "*" || (filter == "+" && star) || filter == "c:" + category ||
            filter == "k:" + primaryTypeKey || info.tags.contains { "t:" + $0 == filter }
    }
}
