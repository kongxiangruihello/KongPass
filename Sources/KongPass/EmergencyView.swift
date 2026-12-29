import SwiftUI
import VaultCore

private enum RescueMode:String,CaseIterable {
    case backup = "制作应急备份"
    case drill = "恢复演练"
    case restore = "从备份新建"
    case touch = "指纹恢复"
    var external:Bool { self == .drill || self == .restore }
    var creating:Bool { self == .restore || self == .touch }
}

struct EmergencyView:View {
    @ObservedObject var s:Store
    @Environment(\.dismiss) private var dismiss
    @State private var mode:RescueMode = .drill
    @State private var source:URL?
    @State private var secret = ""
    @State private var code = ""
    @State private var verify = ""
    @State private var hidden = false
    @State private var name = ""
    @State private var next = ""
    @State private var again = ""
    @State private var working = false
    @State private var notice = ""
    @State private var touchAvailable = false
    @State private var byTouch = false
    private var modes:[RescueMode] {
        RescueMode.allCases.filter { value in
            if value == .backup { return s.box != nil }
            if value == .touch { return touchAvailable }
            return true
        }
    }
    private var valid:Bool {
        if mode.external && (source == nil || secret.isEmpty) { return false }
        if mode == .backup {
            return hidden && !code.isEmpty && code == verify && (byTouch || !secret.isEmpty)
        }
        if mode.creating {
            return !name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty &&
                next.count >= 12 && next.utf8.elementsEqual(again.utf8) && (mode == .touch || next != secret)
        }
        return true
    }
    private func clear() {
        source = nil; secret = ""; code = ""; verify = ""; hidden = false
        name = ""; next = ""; again = ""; byTouch = false; notice = ""
    }
    private func pick() {
        let p = NSOpenPanel()
        p.message = "选择加密备份或保存前快照。不会写入所选文件。"
        p.directoryURL = s.slot.folder
        let token = s.generation
        if p.runModal() == .OK, token == s.generation {
            source = p.url; secret = ""; notice = ""
        }
    }
    private func perform() {
        s.tick()
        guard valid, !working, !s.busy, !s.syncing, !s.updating, !s.presenting else { return }
        let token = s.generation, operation = mode
        var output:URL?
        if operation == .backup {
            let p = NSSavePanel()
            p.nameFieldStringValue = "KongPass-Emergency-" + String(UUID().uuidString.prefix(8)) + ".kongpass"
            p.message = "请使用新文件名，保存在同步目录以外。恢复码请另存。"
            guard p.runModal() == .OK, let destination = p.url, s.generation == token else { return }
            output = destination
        }
        let file = operation.external ? source : s.file
        guard let file else { return }
        let auth = secret, useTouch = operation == .touch || (operation == .backup && byTouch)
        let password = operation == .backup ? code : next
        let current = s.box != nil && operation == .drill ? s.items : nil
        let expected = operation.external ? nil : s.snapshot
        let slotName = name
        secret = ""; next = ""; again = ""; verify = ""; notice = ""
        working = true
        Task {
            defer { working = false }
            do {
                let result = try await Task.detached(priority:.userInitiated) { () -> (EmergencyCopy?,RecoveryDrill?) in
                    let data = try Disk.read(file)
                    if let expected, data != expected { throw Failure.changed }
                    let salt = try Box.getSalt(data)
                    let key = try useTouch ? Finger.unlock(salt,in:file.deletingLastPathComponent()) : Box.derive(auth,salt:salt)
                    if operation == .drill {
                        let drill = try RecoveryDrill(snapshot:data,authenticatedBy:key,current:current)
                        guard try Disk.read(file) == data else { throw Failure.changed }
                        return (nil,drill)
                    }
                    let copy = try EmergencyCopy(snapshot:data,authenticatedBy:key,password:password)
                    guard try Disk.read(file) == data else { throw Failure.changed }
                    return (copy,nil)
                }.value
                s.tick()
                guard token == s.generation, !s.presenting, !s.updating, !s.syncing, !s.busy else { return }
                if let drill = result.1 {
                    notice = "演练通过 · 已解密、在内存中重建并读回 \(drill.count) 项，含 \(drill.attachments) 个附件。未写入任何保险箱。"
                    if let diff = drill.comparison {
                        notice += "\n仅备份有 \(diff.missing) 项，当前库独有 \(diff.added) 项，同一项目内容不同 \(diff.changed.count) 项。"
                    }
                } else if let copy = result.0 {
                    if let output {
                        try copy.save(to:output)
                        clear()
                        notice = "应急备份已写入并核对，共 \(copy.count) 项。请切换到「恢复演练」并用手抄的恢复码验证。"
                    } else {
                        let slot = try copy.createVault(slotName)
                        dismiss()
                        s.select(slot)
                        s.gateNotice = "已创建独立保险箱，共 \(copy.count) 项。请用新主密码解锁。原库仍保留。"
                    }
                }
            } catch {
                guard token == s.generation else { return }
                notice = "操作未完成。请确认验证方式、文件、密码及磁盘权限。新库名称须唯一，最多 32 字。原保险箱未被替换。"
            }
        }
    }
    @ViewBuilder private var backup:some View {
        Text("应急备份只包含制作时的项目和附件。以后新增或修改的内容需重新备份。每份备份都有独立恢复码，旧备份仍可由旧码打开。")
        if code.isEmpty {
            Button("生成随机恢复码") {
                do { code = try EmergencyCopy.makeCode(); notice = "" }
                catch { notice = "未生成恢复码，请重试。" }
            }
        } else if !hidden {
            Text(verbatim:code).font(.system(size:16,weight:.semibold,design:.monospaced)).foregroundStyle(Ink.jade)
            Text("请离线抄下全部十组字符和连字符，与文件分开保管。不要截图或发给任何人。")
            Button("已抄好，隐藏并核对") { hidden = true }
        } else {
            SecureField("重新输入完整恢复码（含连字符）",text:$verify)
            if !verify.isEmpty && verify != code { Text("恢复码与生成值不一致。").foregroundStyle(.orange) }
            Button("放弃本次恢复码") { clear() }
            if touchAvailable { Toggle("重新使用 Touch ID 验证",isOn:$byTouch) }
            if !byTouch { SecureField("当前保险箱主密码",text:$secret) }
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            DeskTitle(title:"主密码恢复与演练",symbol:"key.fill")
            Text("KongPass 无法显示原主密码。恢复会建立独立的新库，保留原库。没有可用指纹或可解密备份时，无法恢复已锁定的数据。")
            Picker("恢复方式",selection:$mode) {
                ForEach(modes,id:\.self) { m in Text(m.rawValue).tag(m) }
            }.pickerStyle(.segmented).labelsHidden().disabled(working)
            VStack(alignment:.leading,spacing:12) {
                if mode == .backup { backup }
                if mode.external {
                    HStack {
                        Button("选择备份…",action:pick)
                        Text(verbatim:source?.lastPathComponent ?? "支持普通加密备份和应急备份").lineLimit(1).truncationMode(.middle)
                    }
                    SecureField("备份原主密码，或这份应急备份对应的恢复码",text:$secret)
                    if mode == .drill { Text("只在内存中模拟还原。解锁后演练还可对比当前库。").foregroundStyle(.secondary) }
                }
                if mode == .touch { Text("将重新验证本机已绑定的 Touch ID，读取「\(s.slot.name)」磁盘上的最新内容。") }
                if mode.creating {
                    TextField("新保险箱名称（锁定时可见）",text:$name)
                    SecureField("设置新主密码，至少 12 个字符",text:$next)
                    SecureField("确认新主密码",text:$again)
                    Text("新库不继承同步、指纹设置、重要标记、历史快照或回收站。请核对内容并重新备份。").foregroundStyle(.secondary)
                }
            }.textFieldStyle(.roundedBorder).padding(15).paperPanel().disabled(working)
            if !notice.isEmpty { Text(notice).fixedSize(horizontal:false,vertical:true) }
            HStack {
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction).disabled(working)
                Spacer()
                if working { ProgressView().controlSize(.small) }
                Button(mode == .backup ? "保存应急备份…" : mode == .drill ? "开始演练" : "验证并创建新库",action:perform)
                    .buttonStyle(.borderedProminent).disabled(!valid || working)
            }
        }.padding(22).frame(width:610).background(Ink.page).interactiveDismissDisabled(working)
        .onAppear {
            if let handle = try? FileHandle(forReadingFrom:s.file) {
                defer { try? handle.close() }
                if let data = try? handle.read(upToCount:52), let salt = try? Box.getSalt(data) {
                    touchAvailable = DeviceRule.read(salt,in:s.slot.folder).allows() && Finger.enabled(salt,in:s.slot.folder)
                }
            }
            mode = s.box != nil ? .backup : touchAvailable ? .touch : .restore
        }
        .onChange(of:mode) { clear() }
        .onDisappear { clear() }
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.didResignActiveNotification)) { _ in
            if !hidden && !code.isEmpty { clear(); notice = "离开应用后已清除未确认的恢复码，请重新生成。" }
        }
    }
}
