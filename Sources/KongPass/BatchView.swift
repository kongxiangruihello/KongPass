import SwiftUI
import VaultCore

private enum Operation: String, CaseIterable {
    case category = "更改分类", add = "添加标签", remove = "移除标签", star = "收藏", unstar = "取消收藏"
    case copy = "复制到保险箱", move = "移动到保险箱", trash = "移入回收站"
    var transfer: Bool { self == .copy || self == .move }
    var input: Bool { self == .category || self == .add || self == .remove }
}

struct BatchView: View {
    @ObservedObject var s: Store
    let rows: [Item]
    let preselected: Set<UUID>
    @Environment(\.dismiss) private var dismiss
    @State private var choice = Operation.category
    @State private var ids = Set<UUID>()
    @State private var value = ""
    @State private var destination = ""
    @State private var password = ""
    @State private var problem = ""
    @State private var confirm = false
    @State private var working = false
    @State private var targets = [VaultSlot]()
    private var target: VaultSlot? { targets.first { $0.id == destination } }
    private var ready: Bool {
        if ids.isEmpty || s.busy || s.syncing || s.updating { return false }
        if choice.transfer { return target != nil && !password.isEmpty }
        if choice == .category { return !value.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty }
        return !choice.input || !Item.tags(from:value).isEmpty
    }
    private var summary: String {
        let source = "「\(s.slot.name)」的 \(ids.count) 项"
        if choice.transfer {
            let action = choice == .move ? "核对目标写入后从源库移除，删除会参与后续同步。" : "源库保留原件。"
            return source + "将写入「\(target?.name ?? "")」。每项都会生成独立副本，包括附件、密码历史和验证码密钥。已有同名账户也会保留。" + action
        }
        if choice == .trash { return source + "将移至本机回收站，下次同步可能传递删除。" }
        return source + "将执行「" + choice.rawValue + "」" + (choice.input ? " · " + value : "") + "。保存前自动备份。"
    }
    private func run() async {
        s.tick()
        guard ready, s.box != nil, !working else { return }
        working = true
        defer { working = false }
        problem = ""
        if (choice == .move || choice == .trash) && s.blocksRemoval(ids) {
            problem = s.removalWarning
            return
        }
        let picked = rows.filter { ids.contains($0.id) }
        let current = s.items
        let token = s.generation
        let source = s.slot
        var copied = false
        do {
            guard picked.count == ids.count, picked.allSatisfy({ s.catalog.item($0.id) == $0 }) else { throw Failure.changed }
            if choice.transfer {
                guard let target else { return }
                let pass = password
                password = ""
                let plan = try await Task.detached {
                    try TransferPlan(from:source,to:target,password:pass,items:picked)
                }.value
                s.tick()
                guard token == s.generation, s.box != nil, !s.syncing, !s.updating, !s.busy, s.items == current else { throw Failure.changed }
                if choice == .move && s.blocksRemoval(ids) { problem = s.removalWarning; return }
                try plan.commit()
                copied = true
                if choice == .copy { s.message("已复制 \(picked.count) 项到「\(target.name)」"); dismiss(); return }
            }
            let next: [Item]
            switch choice {
            case .trash, .move:
                guard let recovery = s.recovery else { throw Failure.changed }
                for item in picked { _ = try recovery.discard(item) }
                next = current.filter { !ids.contains($0.id) }
            case .category: next = try BulkEdit.category(value).apply(current,ids:ids)
            case .add,.remove: next = try BulkEdit.tag(value,remove:choice == .remove).apply(current,ids:ids)
            case .star,.unstar: next = try BulkEdit.favorite(choice == .star).apply(current,ids:ids)
            case .copy: return
            }
            let saved = choice == .move || choice == .trash ? s.save(next) : s.organize(next,label:choice.rawValue)
            guard saved else { s.error = ""; throw Failure.changed }
            if choice == .move || choice == .trash { s.clear() }
            s.message("\(choice.rawValue) · 已处理 \(picked.count) 项")
            dismiss()
        } catch {
            if copied {
                problem = "目标库已写入，源库未移除。请核对两库，勿重复移动。"
                ids.removeAll()
            } else {
                problem = choice.transfer ? "请检查目标库密码、容量和文件状态。源库未移除项目，请核对目标库后再试。" : "批量保存未完成。请检查磁盘空间及文件状态，回收站可能保留额外副本。"
            }
        }
    }
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Label("批量整理",systemImage:"checklist").font(.title2.bold())
                Spacer()
                Text("已选 \(ids.count) / \(rows.count)").monospacedDigit()
                Button("全选结果") { ids = Set(rows.map(\.id)) }
                Button("清空") { ids.removeAll() }
            }
            List(rows) { item in
                HStack {
                    Toggle(isOn:Binding(get:{ ids.contains(item.id) },set:{ yes in
                        if yes { ids.insert(item.id) } else { ids.remove(item.id) }
                    })) { Label(item.name,systemImage:item.info.type.symbol) }
                    Spacer()
                    Text(verbatim:item.login).foregroundStyle(.secondary)
                    Text(verbatim:item.category).frame(width:96,alignment:.trailing)
                }.lineLimit(1)
            }
            HStack {
                Picker("操作",selection:$choice) {
                    ForEach(Operation.allCases,id:\.self) { action in Text(action.rawValue).tag(action) }
                }.frame(width:190)
                if choice.input {
                    TextField(choice == .category ? "新分类名称" : "标签，可用逗号分隔",text:$value)
                } else if choice.transfer {
                    Picker("目标",selection:$destination) {
                        Text("选择保险箱").tag("")
                        ForEach(targets) { slot in Text(verbatim:slot.name).tag(slot.id) }
                    }
                }
            }
            if choice.transfer {
                if targets.isEmpty { Text("请先创建另一个本机保险箱。").foregroundStyle(.orange) }
                SecureField("目标保险箱主密码",text:$password)
            }
            if !problem.isEmpty { Text(problem).foregroundStyle(.red) }
            HStack {
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                if working { ProgressView().controlSize(.small) }
                Button("核对并执行…") { confirm = true }.buttonStyle(.borderedProminent).disabled(!ready)
            }
        }.padding(22).frame(width:660,height:510).disabled(working).interactiveDismissDisabled(working)
        .onAppear { ids = preselected.intersection(rows.map(\.id)); targets = VaultSlot.available().filter { $0.exists && $0.id != s.slot.id } }
        .onChange(of:destination) { _,_ in password = "" }
        .onChange(of:choice) { _,_ in password = ""; value = "" }
        .alert("确认\(choice.rawValue)？",isPresented:$confirm) {
            Button("取消",role:.cancel) {}
            Button("确认执行",role:choice == .move || choice == .trash ? .destructive : nil) { Task { await run() } }
        } message: { Text(summary) }
    }
}
