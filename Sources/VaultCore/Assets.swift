import Foundation

public enum AssetFamily:String,CaseIterable {
    case bank = "银行卡", document = "身份证件", software = "软件授权", subscription = "订阅服务"
    case mail = "电子邮箱", academic = "教学科研", note = "安全笔记", device = "网络设备"
    public var key:String { "asset:" + rawValue }
    public var symbol:String {
        switch self {
        case .bank: return "creditcard"
        case .document: return "person.text.rectangle"
        case .software: return "app.badge"
        case .subscription: return "calendar.badge.clock"
        case .mail: return "envelope"
        case .academic: return "graduationcap"
        case .note: return "note.text"
        case .device: return "wifi"
        }
    }
    public var profiles:[AssetProfile] { AssetProfile.allCases.filter { $0.family == self } }
}

public enum AssetProfile:String,Codable,CaseIterable {
    case bank, document, software, subscription, mail, campus, database, journal, research, note, wifi, router, nas
    public var family:AssetFamily {
        switch self {
        case .bank:return .bank
        case .document:return .document
        case .software:return .software
        case .subscription:return .subscription
        case .mail:return .mail
        case .campus,.database,.journal,.research:return .academic
        case .note:return .note
        case .wifi,.router,.nas:return .device
        }
    }
    public var title:String {
        switch self {
        case .campus:return "学校统一认证"
        case .database:return "学术数据库"
        case .journal:return "期刊投稿"
        case .research:return "科研项目管理"
        case .wifi:return "Wi-Fi"
        case .router:return "路由器"
        case .nas:return "NAS"
        default:return family.rawValue
        }
    }
    public var kind:Kind {
        switch family {
        case .bank:return .card
        case .document:return .identity
        case .software,.subscription:return .license
        case .device,.note:return .memo
        case .academic,.mail:return .login
        }
    }
    public var fields:[Extra] {
        switch self {
        case .bank:return kind.template + [Extra("卡片类型",false),Extra("开户网点",false),Extra("预留手机")]
        case .document:return kind.template + [Extra("签发日期",false),Extra("签发地",false),Extra("档案编号")]
        case .software:return kind.template + [Extra("授权设备数",false),Extra("已用设备",false),Extra("订单编号")]
        case .subscription:return [Extra("订阅账号"),Extra("套餐",false),Extra("扣费方式"),Extra("管理入口",false)]
        case .mail:return [Extra("邮箱服务商",false),Extra("恢复邮箱"),Extra("恢复手机"),Extra("应用专用密码"),Extra("备用恢复码")]
        case .campus:return [Extra("学校",false),Extra("院系",false),Extra("工号或学号"),Extra("绑定邮箱"),Extra("备用恢复码")]
        case .database:return [Extra("数据库名称",false),Extra("授权机构",false),Extra("访问方式",false),Extra("校外访问入口",false),Extra("读者证号")]
        case .journal:return [Extra("期刊名称",false),Extra("出版机构",false),Extra("稿件编号"),Extra("作者标识 ORCID"),Extra("通讯邮箱")]
        case .research:return [Extra("管理机构",false),Extra("项目类别",false),Extra("项目编号"),Extra("依托单位",false),Extra("申报邮箱")]
        case .note:return [Extra("资料来源",false),Extra("保管位置"),Extra("索引编号")]
        case .wifi:return [Extra("网络名称 SSID",false),Extra("无线密码"),Extra("加密方式",false),Extra("使用地点")]
        case .router,.nas:return [Extra("管理地址"),Extra("管理员账户"),Extra("管理密码"),Extra("品牌型号",false),Extra("设备序列号"),Extra("恢复密钥")]
        }
    }
    public func make() -> Item {
        var item = Item(kind:kind)
        item.info.profile = self
        item.info.fields = fields
        item.category = family.rawValue
        if self == .subscription { item.info.billing = Billing() }
        return item
    }
}

public struct Billing:Codable,Equatable {
    public static let currencies = ["CNY","USD","EUR","GBP","JPY","HKD","CAD","AUD","SGD","TWD"]
    public var amount = ""
    public var currency = "CNY"
    public var months = 1
    public var automatic = false
    public var active = true
    public var anchor:Int?
    public init() {}
    public var price:Decimal? {
        guard !amount.isEmpty, amount.utf8.count <= 13,
              amount.range(of:#"^[0-9]{1,10}(\.[0-9]{1,2})?$"#,options:.regularExpression)?.upperBound == amount.endIndex
        else { return nil }
        return Decimal(string:amount,locale:Locale(identifier:"en_US_POSIX"))
    }
    public var valid:Bool {
        Self.currencies.contains(currency) && [1,3,6,12].contains(months) && (amount.isEmpty || price != nil)
    }
    public var cycle:String {
        switch months {
        case 1:return "每月"
        case 3:return "每季"
        case 6:return "每半年"
        default:return "每年"
        }
    }
    public var description:String { cycle + " · " + (amount.isEmpty ? "未填金额" : currency + " " + amount) }
    public static func annualTotals(_ items:[Item]) -> [String:Decimal] {
        var sums = [String:Decimal]()
        for item in items where item.info.profile == .subscription {
            guard let bill = item.info.billing, bill.active, bill.valid, let price = bill.price else { continue }
            sums[bill.currency,default:0] += price * Decimal(12 / bill.months)
        }
        return sums
    }
}

extension Item {
    public var assetFamily:AssetFamily? {
        if let profile = info.profile { return profile.family }
        switch info.type {
        case .card:return .bank
        case .identity:return .document
        case .license:return .software
        case .memo:return .note
        case .login:return nil
        }
    }
    public var assetTitle:String { isPerson ? "个人档案" : (info.profile?.title ?? info.type.title) }
    public var primaryTypeKey:String {
        if isSubscription { return "subscription" }
        if assetFamily == .device { return "device" }
        return info.type.rawValue
    }
    public var isSubscription:Bool { info.profile == .subscription }
    public mutating func advanceRenewal(calendar:Calendar = Calendar(identifier:.gregorian)) throws {
        guard isSubscription, var bill = info.billing, bill.valid, bill.active,
              let due = info.expiresOn, let start = calendar.dateInterval(of:.month,for:due)?.start,
              let next = calendar.date(byAdding:.month,value:bill.months,to:start),
              let range = calendar.range(of:.day,in:.month,for:next) else { throw Failure.invalid }
        let day = bill.anchor ?? calendar.component(.day,from:due)
        guard (1...31).contains(day),
              let result = calendar.date(byAdding:.day,value:min(day,range.count)-1,to:next) else { throw Failure.invalid }
        bill.anchor = day
        info.billing = bill
        info.expiresOn = result
    }
}

extension Item {
    public mutating func applyProfile(_ profile:AssetProfile) {
        guard info.profile == nil, info.type == profile.kind, profile != .subscription else { return }
        info.profile = profile
        let existing = Set(info.fields.map(\.label))
        info.fields += profile.fields.filter { !existing.contains($0.label) }
    }
}
