import SwiftUI
import VaultCore

extension Kind {
    var tint: Color {
        switch self {
        case .login: return Ink.jade
        case .identity: return Ink.type
        case .card: return .blue
        case .license: return .purple
        case .memo: return Ink.brass
        }
    }
    func badge(_ side: CGFloat) -> some View {
        LibraryTile(symbol:symbol,side:side)
    }
}

private struct ValueRow: View {
    @ObservedObject var store: Store
    let label: String
    let value: String
    var secret = false
    @State private var revealed = false
    @State private var large = false
    var body: some View {
        HStack(spacing:12) {
            VStack(alignment:.leading,spacing:6) {
                Text(verbatim:label).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Text(verbatim: secret && !revealed ? "••••••••••••" : value)
                    .font(.system(.body, design:secret ? .monospaced : .default))
                    .fixedSize(horizontal:false,vertical:true)
            }
            Spacer()
            if secret {
                Button("大字显示",systemImage:"textformat.size.larger") { large = true }.help("大字显示 15 秒")
                    .popover(isPresented:$large) { LargeSecret(value:value) }
                Button(revealed ? "隐藏" : "显示",systemImage:revealed ? "eye.slash" : "eye") { revealed.toggle() }
                    .help(revealed ? "隐藏" : "显示 15 秒")
            }
            Button("复制" + label, systemImage:"doc.on.doc") { store.copy(value) }.help("复制" + label)
        }.labelStyle(.iconOnly).buttonStyle(.borderless).padding(.horizontal,16).padding(.vertical,13).background(Ink.paper)
        .task(id:revealed) {
            if revealed {
                try? await Task.sleep(for:.seconds(15))
                if !Task.isCancelled { revealed = false }
            }
        }
        .onChange(of:value) { revealed = false }
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.didResignActiveNotification)) { _ in revealed = false }
    }
}

struct Detail: View {
    @ObservedObject var s: Store
    let item: Item
    let edit: () -> Void
    let favorite: () -> Void
    let delete: () -> Void
    var kind: Kind { item.info.type }
    private var copyActions: some View {
        HStack(spacing:10) {
            Text("复制").font(.caption).foregroundStyle(.secondary)
            if !item.login.isEmpty {
                Button("用户名",systemImage:"person") { s.copy(item.login); s.recordCopy(item.id) }
            }
            if !item.password.isEmpty {
                Button("密码",systemImage:"key") { s.copy(item.password); s.recordCopy(item.id) }
            }
            if let code = OTP(item.info.seed ?? "") {
                Button("验证码",systemImage:"timer") { s.copyCode(code); s.recordCopy(item.id) }
            }
        }.buttonStyle(.bordered).tint(kind.tint).controlSize(.small)
    }
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:13) {
                RecordHeading(s:s,item:item,edit:edit,favorite:favorite)
                if !item.login.isEmpty || !item.password.isEmpty || OTP(item.info.seed ?? "") != nil {
                    ViewThatFits(in:.horizontal) {
                        copyActions.fixedSize(horizontal:true,vertical:false)
                        copyActions.labelStyle(.iconOnly)
                    }.frame(maxWidth:.infinity,alignment:.leading).padding(10).paperPanel(11)
                }
                VStack(spacing:1) {
                    if !item.login.isEmpty { ValueRow(store:s,label:"用户名",value:item.login) }
                    if !item.password.isEmpty { ValueRow(store:s,label:"密码",value:item.password,secret:true) }
                    if !item.site.isEmpty { ValueRow(store:s,label:"网站",value:item.site) }
                    ForEach(item.info.otherSites ?? [],id:\.self) { site in
                        ValueRow(store:s,label:"关联网站",value:site)
                    }
                    if kind == .memo && !item.note.isEmpty { ValueRow(store:s,label:item.isPerson ? "备注" : "笔记正文",value:item.note,secret:true) }
                    if !item.isPerson {
                        ForEach(item.info.fields) { f in
                            if !f.value.isEmpty { ValueRow(store:s,label:f.label,value:f.value,secret:f.secret) }
                        }
                    }
                }.background(Ink.rule).clipShape(RoundedRectangle(cornerRadius:14))
                .overlay(RoundedRectangle(cornerRadius:14).strokeBorder(Ink.rule).allowsHitTesting(false))
                if item.isPerson { PersonDetails(store:s,item:item) }
                if let code = OTP(item.info.seed ?? "") {
                    TimelineView(.periodic(from:.now,by:1)) { time in
                        VStack(alignment:.leading,spacing:8) {
                            HStack {
                                Text("动态验证码").font(.headline)
                                Spacer()
                                Text("\(code.remaining(time.date)) 秒").foregroundStyle(.secondary)
                            }
                            HStack {
                                Text(code.code(time.date)).font(.title.monospacedDigit()).tracking(4)
                                Spacer()
                                Button("复制验证码") { s.copyCode(code) }
                            }
                            ProgressView(value:Double(code.remaining(time.date)),total:Double(code.period))
                        }.padding().paperPanel()
                    }
                }
                if let date = item.info.modifiedAt ?? item.info.addedAt {
                    Text((item.info.modifiedAt == nil ? "添加于 " : "修改于 ") + date.formatted(date:.abbreviated,time:.shortened))
                        .font(.caption).foregroundStyle(.secondary)
                }
                if item.isSubscription { RenewalSummary(s:s,item:item,edit:edit) }
                else if kind.hasDeadline { DocumentSummary(s:s,item:item,edit:edit) }
                if kind == .login {
                    ImportantControl(s:s,item:item)
                    AccountStatus(s:s,item:item,edit:edit)
                }
                if s.catalog.duplicates.contains(item.id) { MergePanel(s:s,item:item) }
                Issues(s:s,item:item,edit:edit)
                if !item.info.tags.isEmpty {
                    LazyVGrid(columns:[GridItem(.adaptive(minimum:88),alignment:.leading)],alignment:.leading) {
                        ForEach(item.info.tags,id:\.self) { tag in
                            Text(verbatim:tag).font(.callout.weight(.medium)).foregroundStyle(accent(tag))
                                .padding(.horizontal,10).padding(.vertical,5).background(accent(tag).opacity(0.12),in:Capsule())
                        }
                    }
                }
                FileList(s:s,files:item.info.files ?? [])
                if let old = item.info.history, !old.isEmpty {
                    DisclosureGroup("密码历史（\(old.count)）") {
                        ForEach(old) { h in
                            PasswordComparison(item:item,former:h)
                            ValueRow(store:s,label:"替换于 " + h.replaced.formatted(),value:h.password,secret:true)
                        }
                    }
                }
                if kind != .memo && !item.note.isEmpty {
                    VStack(alignment:.leading,spacing:7) {
                        Label("备注",systemImage:"note.text").font(.headline).foregroundStyle(Ink.type)
                        Text(verbatim:item.note).fixedSize(horizontal:false,vertical:true)
                    }.frame(maxWidth:.infinity,alignment:.leading).padding(14).paperPanel()
                }
                Divider()
                if !item.isPerson { PatternButton(s:s,item:item) }
                Button("移入回收站…",role:.destructive,action:delete).buttonStyle(.borderless)
            }.frame(maxWidth:760,alignment:.leading).padding(15).frame(maxWidth:.infinity)
        }.background(Ink.page)
    }
}

struct Editor: View {
    @EnvironmentObject var s: Store
    @Environment(\.dismiss) var dismiss
    @State var item: Item
    let categories: [String]
    var webSave:WebSave? = nil
    @State private var accepted = false
    let save: (Item) -> Void
    @State private var generator = false
    @State private var tags = ""
    @State private var aliases = ""
    var kind: Kind { item.info.type }
    @ViewBuilder private var loginFields: some View {
        if let webSave {
            Label(webSave.original == nil ? "确认新建账户" : "核对密码更新",systemImage:"checkmark.shield")
                .foregroundStyle(Ink.jade).bold()
            LabeledContent("请求网站",value:webSave.site.origin)
            if let old = webSave.original {
                LabeledContent("原账户",value:old.name + " · " + old.login)
                LabeledContent("用户名",value:item.login == old.login ? "未变更" : old.login + " → " + item.login)
                LabeledContent("密码",value:item.password.isEmpty ? "待录入" : webSave.changed(item) ? "已变更" : "与原记录相同")
            }
            if webSave.generated {
                Text("密码草稿尚未保存。请复制到网站，确认成功后返回保存。取消或锁定会丢弃草稿。").foregroundStyle(.orange)
                Button("复制新密码并返回网站") {
                    s.tick()
                    guard s.box != nil, webSave.changed(item), webSave.site.accepts(item) else { return }
                    s.copy(item.password)
                    if s.clip != nil { NSApp.hide(nil) }
                }.disabled(!webSave.changed(item) || !webSave.site.accepts(item))
            }
            if let issue = webSave.issue(item,current:s.catalog.item(item.id)) {
                Text(issue).font(.callout).foregroundStyle(.orange)
            }
            Toggle("已核对账户并确认网站接受此密码",isOn:$accepted)
                .onChange(of:item.password) { accepted = false }
                .onChange(of:item.login) { accepted = false }
                .onChange(of:item.site) { accepted = false }
                .onChange(of:aliases) { accepted = false }
        }
        TextField("用户名",text:$item.login)
        SecureField("密码",text:$item.password)
        StrengthMeter(password:item.password,login:item.login)
        if item.usedBefore(item.password) {
            Label("此密码曾出现在该账户的历史记录中。",systemImage:"arrow.counterclockwise").foregroundStyle(.orange)
        }
        HStack {
            Button("密码生成器…",systemImage:"key.fill") { generator = true }
            Button("复制当前密码",systemImage:"doc.on.doc") { s.copy(item.password) }.disabled(item.password.isEmpty)
        }
        if !s.notice.isEmpty { Text(s.notice).foregroundStyle(.teal) }
        if let site = Site(item.site,saved:true), !item.login.isEmpty,
           s.items.contains(where:{ $0.id != item.id && $0.login == item.login && site.accepts($0) }) {
            Label("此网站已有同名账户，请核对是否应更新原记录。",systemImage:"person.2").foregroundStyle(.orange)
        }
    }
    var body: some View {
        VStack(spacing:0) {
            HStack {
                kind.badge(36)
                VStack(alignment:.leading,spacing:4) {
                    Text((s.catalog.item(item.id) == nil ? "新建" : "编辑") + item.assetTitle)
                        .font(.system(.title3,design:.serif).weight(.semibold))
                    Label(s.slot.name,systemImage:"lock.fill").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                Toggle("收藏",isOn:$item.star).toggleStyle(.button)
            }.vaultHeading(kind.tint).padding(.horizontal,16).padding(.top,12)
            Form {
                Section {
                    if !item.isPerson && item.info.profile == nil { ProfileUpgrade(item:$item) }
                    TextField(item.isPerson ? "姓名" : "名称",text:$item.name)
                    if kind == .login {
                        loginFields
                    }
                    if kind == .login || kind == .license { TextField("网站",text:$item.site) }
                    if kind == .login {
                        TextField("关联网站",text:$aliases,prompt:Text("可选，每行一个 HTTPS 网站"),axis:.vertical).lineLimit(1...5)
                        if !aliases.isEmpty {
                            if let sites = try? Site.additional(aliases,primary:item.site) {
                                Text("下列网站也可填写此密码，适用于该来源的所有路径。请仅添加可信网站。\n" + sites.joined(separator:"\n")).font(.caption).foregroundStyle(.orange)
                            } else { Text("请检查主网站及关联网址，最多 12 个 HTTPS 来源。").foregroundStyle(.red) }
                        }
                    }
                    if kind == .login && Site(item.site,saved:true) != nil { IconPicker(item:$item) }
                    if item.isPerson {
                        Text("每位成员单独保存。同名时，可在下方“整理”中设置不同分类来区分。").font(.caption).foregroundStyle(.secondary)
                        TextField("备注（可选，详情中默认隐藏）",text:$item.note,axis:.vertical).lineLimit(3...12).autocorrectionDisabled()
                    } else if kind == .memo {
                        TextField(item.assetFamily == .device ? "设备备注（可选）" : "笔记正文",text:$item.note,axis:.vertical).lineLimit(6...16).autocorrectionDisabled()
                    }
                    ForEach($item.info.fields) { $field in
                        if field.preset && !item.isPerson {
                            if field.secret { SecureField(field.label,text:$field.value) }
                            else { TextField(field.label,text:$field.value) }
                        }
                    }
                }
                if item.isPerson { PersonFields(item:$item) }
                if item.isSubscription { BillingEditor(item:$item) }
                if kind.hasDeadline { DeadlineEditor(item:$item) }
                if kind == .login {
                    Section("密码复核提醒") {
                        Toggle("到期时在 KongPass 内提醒",isOn:Binding(get:{ item.info.reviewOn != nil },set:{ enabled in
                            item.info.reviewOn = enabled ? Calendar.current.date(byAdding:.day,value:30,to:Calendar.current.startOfDay(for:Date())) : nil
                        }))
                        if item.info.reviewOn != nil {
                            DatePicker("复核日期",selection:Binding(get:{ item.info.reviewOn ?? Date() },set:{ item.info.reviewOn = Calendar.current.startOfDay(for:$0) }),displayedComponents:.date)
                            Text("一次性提醒。修改密码后可在此关闭或重新设定。").font(.caption)
                        }
                    }
                    Section("动态验证码 · TOTP") {
                        SecureField("Base32 密钥或 otpauth 链接",text:Binding(get:{ item.info.seed ?? "" },set:{ item.info.seed = $0.isEmpty ? nil : $0 }))
                        if item.info.seed != nil {
                            Button("移除动态验证码",role:.destructive) { item.info.seed = nil }
                        }
                    }
                    if let history = item.info.history, !history.isEmpty {
                        Button("保存时清除已有密码历史（\(history.count) 条）",role:.destructive) { item.info.history = nil }
                    }
                }
                Section("自定义字段") {
                    ForEach($item.info.fields) { $field in
                        if !field.preset {
                            VStack(alignment:.leading) {
                                HStack {
                                    TextField("字段名称",text:$field.label)
                                    Toggle("隐藏内容",isOn:$field.secret)
                                    Button("移除",systemImage:"minus.circle") {
                                        let id = field.id
                                        item.info.fields.removeAll { $0.id == id }
                                    }.labelStyle(.iconOnly).buttonStyle(.borderless)
                                }
                                if item.isPerson {
                                    TextField("分组（如会员卡）",text:Binding(
                                        get:{ field.personGroup ?? "" },set:{ field.personGroup = $0 }))
                                }
                                if field.secret { SecureField("内容",text:$field.value) }
                                else { TextField("内容",text:$field.value) }
                            }
                        }
                    }
                    Button("添加字段",systemImage:"plus.circle") { item.info.fields.append(Extra()) }
                }
                FileEditor(item:$item)
                Section("整理") {
                    HStack {
                        TextField("自定义序号",text:Binding(get:{ item.info.sortRank.map(String.init) ?? "" },set:{ raw in
                            if raw.isEmpty { item.info.sortRank = nil }
                            else if let n = Int(raw), (1...99999).contains(n) { item.info.sortRank = n }
                        }),prompt:Text("1 至 99999"))
                        Button("清除") { item.info.sortRank = nil }.disabled(item.info.sortRank == nil)
                    }
                    Text("选择自定义顺序后，小号在前，空白排在同组最后。").font(.caption).foregroundStyle(.secondary)
                    HStack {
                        TextField("分类",text:$item.category)
                        Menu("选择") {
                            ForEach(categories,id:\.self) { c in Button(c) { item.category = c } }
                        }.fixedSize()
                    }
                    TextField("标签",text:$tags,prompt:Text("用逗号分隔，如 教学，科研"))
                    if kind != .memo { TextField("备注",text:$item.note,axis:.vertical).lineLimit(2...7) }
                }
            }.formStyle(.grouped)
            if !s.error.isEmpty { Text(s.error).foregroundStyle(.red) }
            HStack {
                Button("取消") { s.error = ""; dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                if let missing = item.missing { Text(missing).font(.caption).foregroundStyle(.secondary) }
                Button("保存") {
                    item.name = item.name.trimmingCharacters(in:.whitespacesAndNewlines)
                    item.category = item.category.trimmingCharacters(in:.whitespacesAndNewlines)
                    if item.category.isEmpty { item.category = "个人" }
                    if kind == .login {
                        guard let sites = try? Site.additional(aliases,primary:item.site) else { return }
                        item.info.otherSites = sites.isEmpty ? nil : sites
                    }
                    item.info.tags = Item.tags(from:tags)
                    s.error = ""
                    if let webSave {
                        s.tick()
                        guard accepted, s.box != nil else { return }
                        if let issue = webSave.issue(item,current:s.catalog.item(item.id)) {
                            s.error = issue
                            return
                        }
                    }
                    save(item)
                }.keyboardShortcut(.defaultAction).disabled((webSave != nil && (!accepted || item.password.isEmpty || webSave?.issue(item,current:s.catalog.item(item.id)) != nil)) || item.missing != nil || (kind == .login && (try? Site.additional(aliases,primary:item.site)) == nil))
            }.padding()
        }.frame(width:540,height:590).savingVault(s.saving)
        .sheet(isPresented:$generator) { Generator(s:s,use:{ item.password = $0 }) }
        .onAppear { tags = item.info.tags.joined(separator:"，"); aliases = (item.info.otherSites ?? []).joined(separator:"\n") }
    }
}

private extension View {
    func vaultHeading(_ tint:Color) -> some View {
        padding(16).background(LinearGradient(colors:[tint.opacity(0.10),Ink.paper],startPoint:.topLeading,endPoint:.bottomTrailing),in:RoundedRectangle(cornerRadius:16)).paperPanel(16)
            .overlay(alignment:.leading) {
                Capsule().fill(tint).frame(width:3,height:38).allowsHitTesting(false)
            }
    }
}

private struct PersonDetails: View {
    @ObservedObject var store: Store
    let item: Item

    var body: some View {
        ForEach(item.personGroups, id: \.self) { group in
            let fields = item.info.fields.filter { $0.groupTitle == group && !$0.value.isEmpty }
            if !fields.isEmpty {
                VStack(alignment: .leading, spacing: 7) {
                    Text(verbatim: group).font(.headline).foregroundStyle(Ink.jade)
                    VStack(spacing: 1) {
                        ForEach(fields) { field in
                            ValueRow(store: store, label: field.label, value: field.value, secret: field.secret)
                        }
                    }.background(Ink.rule).clipShape(RoundedRectangle(cornerRadius: 12))
                }
            }
        }
    }
}

private struct PersonFields: View {
    @Binding var item: Item

    var body: some View {
        ForEach(item.personGroups, id: \.self) { group in
            if item.info.fields.contains(where: { $0.preset && $0.groupTitle == group }) {
                Section(group) {
                    ForEach($item.info.fields) { $field in
                        if field.preset && field.groupTitle == group {
                            HStack {
                                if field.secret { SecureField(field.label, text: $field.value) }
                                else { TextField(field.label, text: $field.value) }
                                Toggle("隐藏", isOn: $field.secret)
                                    .toggleStyle(.checkbox).help("启用后在详情中遮挡，搜索时忽略内容")
                            }
                        }
                    }
                }
            }
        }
    }
}

extension View {
    func savingVault(_ active:Bool) -> some View {
        disabled(active).interactiveDismissDisabled(active).overlay {
            if active {
                ProgressView("正在保存并核对…")
                    .padding(18).background(.regularMaterial,in:RoundedRectangle(cornerRadius:14))
            }
        }
    }
}
