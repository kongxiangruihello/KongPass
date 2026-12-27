import SwiftUI
import VaultCore

struct PasswordComparison: View {
    let item: Item
    let former: Former
    var body: some View {
        let same = item.password.utf8.elementsEqual(former.password.utf8)
        let old = StrengthReport(former.password,login:item.login)
        let current = StrengthReport(item.password,login:item.login)
        VStack(alignment:.leading,spacing:4) {
            Label(same ? "与当前密码相同" : "与当前密码不同",systemImage:same ? "exclamationmark.triangle" : "arrow.left.arrow.right")
                .foregroundStyle(same ? Color.orange : Color.secondary)
            Text("历史 → 当前　长度 \(former.password.count) → \(item.password.count)　强度 \(old.level)/4 → \(current.level)/4")
                .monospacedDigit()
        }.font(.caption).frame(maxWidth:.infinity,alignment:.leading).padding(.top,8)
    }
}

struct PatternButton: View {
    @ObservedObject var s: Store
    let item: Item
    @State private var name = ""
    @State private var showing = false
    @State private var failed = false
    var body: some View {
        Button("存为自定义模板…",systemImage:"square.on.square") {
            name = ""; failed = false; showing = true
        }.popover(isPresented:$showing) {
            VStack(alignment:.leading,spacing:12) {
                Text("新建模板").font(.headline)
                TextField("模板名称（最多 40 字）",text:$name)
                Text("仅保留类型、分类、标签、自定义字段名称和隐藏设置。模板加密保存在本机，不含字段值。")
                    .font(.callout).fixedSize(horizontal:false,vertical:true)
                if failed { Text("保存失败，请检查名称是否重复或模板是否已达 50 个。").foregroundStyle(.orange) }
                HStack {
                    Button("取消") { showing = false }
                    Spacer()
                    Button("保存模板") {
                        let template = ItemPattern(name:name,source:item)
                        if s.savePatterns(s.patterns + [template]) { showing = false; s.message("已添加到新建菜单") }
                        else { failed = true }
                    }.disabled(name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || name.count > 40)
                }
            }.padding(18).frame(width:330)
        }
    }
}

struct TemplateMenu: View {
    @ObservedObject var s: Store
    let create: (Item)->Void
    var body: some View {
        Menu("数字资产",systemImage:"square.grid.2x2") {
            ForEach(AssetFamily.allCases,id:\.self) { family in
                if family.profiles.count > 1 {
                    Menu(family.rawValue,systemImage:family.symbol) {
                        ForEach(family.profiles,id:\.self) { profile in
                            Button(profile.title) { create(profile.make()) }
                        }
                    }
                } else if let profile = family.profiles.first {
                    Button(profile.title,systemImage:family.symbol) { create(profile.make()) }
                }
            }
        }
        Divider()
        if !s.patterns.isEmpty {
            Menu("从模板新建") {
                ForEach(s.patterns) { pattern in
                    Button(pattern.name,systemImage:pattern.kind.symbol) { create(pattern.make()) }
                }
                Divider()
                Menu("移除模板（保留项目）") {
                    ForEach(s.patterns) { pattern in
                        Button(pattern.name,role:.destructive) {
                            if !s.savePatterns(s.patterns.filter { $0.id != pattern.id }) { s.message("未能移除模板") }
                        }
                    }
                }
            }
            Divider()
        }
    }
}

struct DeadlineEditor: View {
    @Binding var item: Item
    var body: some View {
        Section(item.isSubscription ? "续费提醒" : "到期提醒") {
            Toggle(item.isSubscription ? "设置下次续费日期" : "设置到期日期",isOn:Binding(get:{ item.info.expiresOn != nil },set:{ enabled in
                let today = Calendar.current.startOfDay(for:Date())
                if enabled && item.isSubscription {
                    item.info.expiresOn = today
                    try? item.advanceRenewal()
                } else {
                    item.info.expiresOn = enabled ? Calendar.current.date(byAdding:.day,value:90,to:today) : nil
                }
                item.info.advanceDays = enabled ? (item.isSubscription ? 7 : 30) : nil
                if !enabled { item.info.billing?.anchor = nil }
            }))
            if item.info.expiresOn != nil {
                DatePicker(item.isSubscription ? "下次续费" : "到期日",selection:Binding(get:{ item.info.expiresOn ?? Date() },set:{
                    item.info.expiresOn = Calendar.current.startOfDay(for:$0)
                    item.info.billing?.anchor = nil
                }),displayedComponents:.date)
                Picker("开始提醒",selection:Binding(get:{ item.info.advanceDays ?? 30 },set:{ item.info.advanceDays = $0 })) {
                    ForEach([0,7,30,60,90],id:\.self) { n in Text(n == 0 ? "当天" : "提前 \(n) 天").tag(n) }
                }
            }
            Text(item.isSubscription ? "仅在订阅启用且保险箱解锁后提醒。续费后请在详情中确认下一期。" : "原有有效期文字保留作参考。KongPass 只按这里选定的日期在解锁后提醒。").font(.caption)
        }
    }
}

struct DocumentSummary: View {
    @ObservedObject var s: Store
    let item: Item
    let edit: () -> Void
    var body: some View {
        let kind = item.info.type
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Label(kind.title,systemImage:kind.symbol).font(.headline).foregroundStyle(kind.tint)
                Spacer()
                if let first = item.info.fields.first, !first.value.isEmpty {
                    Button("复制" + first.label,systemImage:"doc.on.doc") { s.copy(first.value) }.controlSize(.small)
                }
            }
            ForEach(item.info.fields.filter { $0.preset && !$0.secret && !$0.value.isEmpty }.prefix(2)) { field in
                LabeledContent(field.label,value:field.value).lineLimit(1)
            }
            HStack {
                if let end = item.info.expiresOn {
                    let text = end <= Date() ? "已到期" : s.catalog.expiring.contains(item.id) ? "即将到期" : "到期日"
                    Label(text + " · " + end.formatted(date:.abbreviated,time:.omitted),systemImage:"calendar")
                        .foregroundStyle(s.catalog.expiring.contains(item.id) ? Color.orange : Color.secondary)
                } else { Text("未设置到期提醒").foregroundStyle(.secondary) }
                Spacer()
                Button("设置提醒…",action:edit).controlSize(.small)
            }
        }.padding(14).background(kind.tint.opacity(0.09),in:RoundedRectangle(cornerRadius:14))
    }
}
