import Foundation

extension Item {
    public var isPerson: Bool { info.type == .memo && info.person == true }

    public static func person() -> Item {
        var item = Item(kind: .memo)
        item.info.person = true
        let groups = [
            ("联系方式", ["手机", "电子邮箱", "住址"]),
            ("证件", ["身份证号", "护照号码", "驾驶证有效期"]),
            ("工作与教育", ["工作单位", "工号", "学位证书编号", "教师资格证号"])
        ]
        item.info.fields = groups.flatMap { group, labels in
            labels.map { label in
                var field = Extra(label)
                field.personGroup = group
                return field
            }
        }
        return item
    }

    public var personGroups: [String] {
        var seen = Set<String>()
        return info.fields.map(\.groupTitle).filter { seen.insert($0).inserted }
    }
}

extension Extra {
    public var groupTitle: String {
        let trimmed = personGroup?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? "其他资料" : trimmed
    }
}
