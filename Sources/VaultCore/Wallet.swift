import Foundation

public enum WalletTemplate:String,CaseIterable {
    case nationalID = "居民身份证", passport = "护照", driver = "驾驶证"
    case debit = "借记卡", credit = "信用卡"

    public var kind:Kind { self == .debit || self == .credit ? .card : .identity }
    public var symbol:String {
        switch self {
        case .nationalID:return "person.text.rectangle"
        case .passport:return "globe.asia.australia"
        case .driver:return "car.fill"
        case .debit,.credit:return "creditcard.fill"
        }
    }
    public func make() -> Item {
        var item = (kind == .card ? AssetProfile.bank : .document).make()
        item.name = rawValue
        var type = Extra(kind == .card ? "卡片类型" : "证件类型",false)
        type.value = rawValue
        var fields = [Extra("证件号码"),Extra("姓名"),type,Extra("签发机关",false),Extra("签发日期",false)]
        switch self {
        case .nationalID:fields += [Extra("住址")]
        case .passport:fields += [Extra("英文姓"),Extra("英文名"),Extra("签发地",false),Extra("出生地")]
        case .driver:fields += [Extra("准驾车型",false),Extra("初次领证日期"),Extra("档案编号")]
        case .debit,.credit:fields = [Extra("卡号"),Extra("持卡人"),type,Extra("发卡银行",false),Extra("开户网点"),Extra("预留手机")]
        }
        item.info.fields = fields
        return item
    }
}

extension Item {
    public var inWallet:Bool { info.type == .identity || info.type == .card }
    public var walletTemplate:WalletTemplate? {
        guard inWallet else { return nil }
        let label = info.type == .card ? "卡片类型" : "证件类型"
        guard let field = info.fields.first(where:{ $0.preset && !$0.secret && $0.label == label }),
              let template = WalletTemplate(rawValue:field.value), template.kind == info.type else { return nil }
        return template
    }
    public var walletTitle:String { walletTemplate?.rawValue ?? info.type.title }
    public func walletMatches(_ query:String) -> Bool {
        guard inWallet else { return false }
        let tokens = [name,walletTitle,info.type.title,category]
        return query.split(whereSeparator:{ $0.isWhitespace }).allSatisfy { word in
            tokens.contains { $0.localizedStandardContains(String(word)) }
        }
    }
    public func walletDays(at now:Date, calendar:Calendar = .current) -> Int? {
        guard inWallet, let date = info.expiresOn else { return nil }
        return calendar.dateComponents([.day],from:calendar.startOfDay(for:now),to:calendar.startOfDay(for:date)).day
    }
    public func walletDue(at now:Date) -> Bool {
        guard inWallet, let start = alertStart else { return false }
        return start <= now
    }
    public static func walletList(_ items:[Item],query:String) -> [Item] {
        items.filter { $0.walletMatches(query) }.sorted {
            let a = $0.info.expiresOn ?? Date.distantFuture
            let b = $1.info.expiresOn ?? Date.distantFuture
            return a == b ? $0.name.localizedStandardCompare($1.name) == .orderedAscending : a < b
        }
    }
}
