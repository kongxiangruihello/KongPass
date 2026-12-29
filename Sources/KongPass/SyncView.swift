import SwiftUI
import VaultCore

struct Connection: Codable {
    let folder: URL
    let device: UUID
    let peer: UUID?
    let date: Date
    let digest: Data
    var enabled: Bool
    var monitor:Bool?
    var automatic:Bool?
    var peerDigest:Data?
    var history:[String]?
    mutating func record(_ text:String) {
        history = Array(([Date().formatted() + " · " + text] + (history ?? [])).prefix(20))
    }
}

struct SyncView: View {
    @ObservedObject var s: Store
    @Environment(\.dismiss) private var dismiss
    @State private var folder: URL?
    @State private var plan: FolderSession?
    @State private var choices = [UUID:Decision]()
    @State private var working = false
    @State private var notice = ""
    @State private var conflictsOnly = false
    @State private var unresolvedOnly = false
    @State private var checkedAt:Date?
    private var recovery:Bool { plan?.reviewingRecovery == true }
    private var impact:SyncImpact { SyncImpact(changes,choices:choices,reviewAll:recovery) }
    private var required:Int { recovery ? changes.count : changes.filter { $0.conflict }.count }
    private var visible:[Difference] {
        if unresolvedOnly { return changes.filter { (recovery || $0.conflict) && choices[$0.id] == nil } }
        return conflictsOnly ? changes.filter { $0.conflict } : changes
    }
    @State private var confirming = false
    @State private var success = false
    var previous: Connection? { s.connection }
    var changes: [Difference] { plan?.merge.differences ?? [] }
    var unresolved: Int { impact.pending }
    func selectFolder() {
        let picker = NSOpenPanel()
        picker.canChooseDirectories = true
        picker.canChooseFiles = false
        picker.canCreateDirectories = true
        picker.message = "请选择两台 Mac 共用的专用文件夹。首次使用请新建空文件夹。"
        if picker.runModal() == .OK, let url = picker.url {
            folder = url
            plan = nil
            notice = ""
            choices = [:]
        }
    }
    func preview(quick:Bool = false) {
        guard let folder else { return }
        working = true
        conflictsOnly = false
        unresolvedOnly = false
        checkedAt = nil
        plan = nil
        choices = [:]
        notice = ""
        Task {
            do {
                let result = try await s.previewSync(folder)
                if quick && result.paired && !result.needsSync {
                    notice = "两份同步文件自上次核对后未变化。"
                } else if quick && !s.reviewUnavailable && result.allowsQuick(protected:s.review.important,automatic:false) {
                    try await s.commitSync(result,choices:[:],mode:"一键")
                    notice = s.syncHint.isEmpty ? "本机已同步，请等待云盘完成传输。" : s.syncHint
                    success = true
                } else {
                    checkedAt = Date()
                    plan = result
                    if quick { notice = "本次需要先核对差异，尚未写入。" }
                }
            }
            catch { notice = (error as? SyncIssue)?.errorDescription ?? "无法核对同步文件。请检查连接和本机文件。" }
            working = false
        }
    }
    func commit() {
        guard let plan, unresolved == 0, !working else { return }
        if s.reviewUnavailable { notice = s.removalWarning; return }
        if let resolved = try? plan.merge.resolve(choices), !s.review.permits(s.items,replacingWith:resolved) {
            notice = s.removalWarning
            return
        }
        working = true
        Task {
            do {
                try await s.commitSync(plan,choices:choices)
                notice = s.syncHint.isEmpty ? "本机与同步文件已写入并核对。请等待云盘传输完成，再到另一台 Mac 手动同步。" : s.syncHint
                success = true
            } catch { notice = (error as? SyncIssue)?.errorDescription ?? "请检查容量和文件权限后重新预览。" }
            self.plan = nil
            choices = [:]
            working = false
        }
    }
    var body: some View {
        VStack(alignment:.leading,spacing:15) {
            HStack {
                Image(systemName:"arrow.triangle.2.circlepath.circle.fill").font(.largeTitle).foregroundStyle(Ink.jade)
                VStack(alignment:.leading) {
                    Text(plan?.recovering == true ? "同步恢复中心" : "两台 Mac · 文件夹同步").font(Ink.heading)
                    if let previous, previous.enabled {
                        Text("上次本机同步：" + previous.date.formatted()).foregroundStyle(.secondary)
                    } else { Text("默认关闭 · 确认后才写入文件夹").foregroundStyle(.secondary) }
                }
                Spacer()
                SyncHistory(entries:previous?.history ?? [])
                if previous?.enabled == true && !success {
                    Button("停用同步") {
                        guard s.disableSync() else { notice = "未能停用同步，请核对连接设置。"; return }
                        folder = nil; plan = nil; choices = [:]
                        notice = "已停用。文件夹中的加密文件不会删除。"
                    }.disabled(working)
                }
            }
            if !success {
                HStack {
                    Button("选择文件夹…",action:selectFolder)
                    Text(verbatim:folder?.path ?? "可选择 iCloud Drive 或其他同步盘的专用文件夹")
                        .font(.callout).lineLimit(2).truncationMode(.middle).textSelection(.enabled)
                }.disabled(working)
            }
            if let previous, previous.enabled, previous.folder.standardizedFileURL.path == folder?.standardizedFileURL.path, plan == nil && !success {
                SyncOptions(s:s,connection:previous).disabled(working)
            }
            if let plan {
                SyncStatus(plan:plan,stamp:checkedAt)
                if plan.recovering {
                    InterruptedStatus(plan:plan)
                }
                Text(plan.initial ? "首次发布：完整加密库将写入所选文件夹。" : plan.peer == nil ? "尚未收到另一台 Mac 的文件。仅更新本机的加密副本。" : "差异共 \(changes.count) 项，待决定 \(unresolved) 项。可逐项更改取舍。")
                    .font(.headline)
                if !changes.isEmpty && plan.peer != nil {
                    HStack {
                        let count = required
                        if count > 0 {
                            Toggle("仅冲突",isOn:$conflictsOnly).disabled(unresolvedOnly)
                            Toggle("仅待决定",isOn:$unresolvedOnly)

                            ProgressView(value:Double(count-unresolved),total:Double(count)).frame(width:112)
                            Text("已处理 \(count-unresolved) / \(count)").monospacedDigit()
                        }
                        Spacer()
                        Button("重置取舍") { choices = [:] }.disabled(working || choices.isEmpty)
                    }
                    if !recovery { SyncSummary(differences:changes) }
                    Text(impact.summary).font(.caption).foregroundStyle(impact.removed + impact.outgoingDeletes > 0 ? Color.orange : Ink.type)
                    if unresolvedOnly && unresolved == 0 { Text("待决定项已处理，可取消筛选核对全部选择。").font(.caption) }
                    List(visible) { diff in
                        SyncRow(diff:diff,choices:$choices,recovery:recovery)
                    }.frame(minHeight:135,idealHeight:203,maxHeight:230).disabled(working)
                } else {
                    Text(plan.peer == nil ? "共 \(s.items.count) 个项目，包含附件和密码历史。请在第二台 Mac 的锁定页选择「从加密备份恢复」。" : "两台 Mac 的项目内容相同，可确认并更新同步记录。")
                }
            } else if !success && (previous?.enabled != true || previous?.folder.path != folder?.path) {
                VStack(alignment:.leading,spacing:9) {
                    Text("1. 第一台 Mac 选择空文件夹，预览后确认。")
                    Text("2. 第二台 Mac 首次使用时，先从该文件夹中的 .kongpass 文件恢复，再选择同一文件夹。恢复将替换本机库，请先备份。")
                    Text("3. 每次等云盘传输完成再预览。两台 Mac 轮流同步，直至没有差异。")
                }.padding().paperPanel(12)
            }
            if !notice.isEmpty { Text(notice).foregroundStyle(success ? Color.teal : Color.primary) }
            Text("仅同步同一保险箱的加密内容。不同步指纹、应用设置或主密码。每次写入前在本机保留加密备份。")
                .font(.callout).foregroundStyle(.secondary)
            HStack {
                Button(success ? "完成" : "关闭") { dismiss() }.keyboardShortcut(.cancelAction).disabled(working)
                Spacer()
                if working { ProgressView().controlSize(.small) }
                if !success {
                    if let previous, previous.enabled, plan == nil, previous.folder.path == folder?.path {
                        Button("一键同步") { preview(quick:true) }.buttonStyle(.borderedProminent).disabled(working)
                    }
                    Button("预览差异") { preview() }.disabled(folder == nil || working)
                    Button("确认同步…") { confirming = true }
                        .buttonStyle(.borderedProminent).disabled(plan == nil || unresolved > 0 || working)
                }
            }
        }
        .padding(18).frame(width:780).frame(maxHeight:680).background(Ink.page).tint(Ink.jade)
        .interactiveDismissDisabled(working)
        .onAppear {
            guard let previous, previous.enabled else { return }
            folder = previous.folder
            if let box = s.box, FolderSession.interrupted(folder:previous.folder,local:s.file,salt:box.salt) {
                preview()
            }
        }
        .alert("写入加密同步文件？",isPresented:$confirming) {
            Button("取消",role:.cancel) {}
            Button("同步",action:commit)
        } message: {
            Text(impact.summary + (impact.copies > 0 ? "\n两版都留时，对方版本保留原标识，本机版本另存为副本。请重新核对重要标记。" : "") + "\n确认前请核对目录与选择。云盘传输完成后再到另一台核对。")
        }
    }
}

private struct SyncStatus:View {
    let plan:FolderSession
    let stamp:Date?
    var body:some View {
        VStack(alignment:.leading,spacing:6) {
            HStack {
                Label(plan.localChanged ? "本机待发布" : "本机未变",systemImage:"desktopcomputer")
                Spacer()
                Label(plan.recovering ? "核对中断记录" : plan.initial ? "空目录" : "已读取同步目录",systemImage:"folder")
                Spacer()
                Label(plan.peer == nil ? "等待另一台" : !plan.paired ? "待确认配对" : plan.peerChanged ? "对方文件已变" : "对方文件未变",systemImage:"laptopcomputer")
            }.font(.callout.weight(.medium)).foregroundStyle(Ink.jade)
            Text("预览 " + (stamp?.formatted() ?? "") + " · 仅反映已下载的文件，无法确认另一台 Mac 的实时状态。")
                .font(.caption).foregroundStyle(.secondary)
        }.padding(10).paperPanel(10)
    }
}

private struct SyncRow: View {
    let diff: Difference
    @Binding var choices: [UUID:Decision]
    let recovery:Bool
    @State private var compare = false
    private var explicit:Bool { recovery || diff.conflict }
    func label(_ i: Item?) -> String {
        guard let i else { return "无此项" }
        return i.login.isEmpty ? i.name : i.name + " · " + i.login
    }
    var body: some View {
        HStack {
            VStack(alignment:.leading,spacing:3) {
                if explicit {
                    Label(choices[diff.id] == nil ? "待选择" : "已选择",systemImage:choices[diff.id] == nil ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .foregroundStyle(choices[diff.id] == nil ? Color.orange : Color.teal).font(.headline)
                } else { Text(diff.summary).font(.headline) }
                Text(verbatim:"本机：" + label(diff.local))
                Text(verbatim:"另一台：" + label(diff.remote))
                if let left = diff.local?.info.modifiedAt, let right = diff.remote?.info.modifiedAt {
                    Text("修改时间 · 本机 " + left.formatted() + " / 另一台 " + right.formatted()).font(.caption).foregroundStyle(.secondary)
                }
                if let a = diff.local, let b = diff.remote {
                    Text("差异 · " + VersionDiff.fields(a,b)).font(.caption).foregroundStyle(.secondary).lineLimit(3)
                } else {
                    Text(recovery ? "单边记录 · 请核对是否曾删除" : diff.addsItem ? "单边新增" : "删除与保留").font(.caption).foregroundStyle(diff.addsItem ? Ink.jade : Color.orange)
                }
            }.lineLimit(1)
            Spacer()
            Button("对照") { compare = true }
                .buttonStyle(.borderless)
                .popover(isPresented:$compare) { SyncComparison(diff:diff) }
            Picker("保留",selection:Binding<Decision?>(get:{ choices[diff.id] ?? (explicit ? nil : diff.suggestion) },
                set:{ choices[diff.id] = $0 })) {
                if explicit { Text("请选择").tag(nil as Decision?) }
                Text(diff.local == nil ? "按本机删除" : "本机").tag(Optional(Decision.local))
                Text(diff.remote == nil ? "按另一台删除" : "另一台").tag(Optional(Decision.remote))
                if diff.local != nil && diff.remote != nil { Text("两版都留").tag(Optional(Decision.both)) }
            }.labelsHidden().frame(width:142)
        }.padding(.vertical,5)
    }
}

private struct SyncOptions:View {
    @ObservedObject var s:Store
    let connection:Connection
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            Toggle("解锁时每分钟检查文件变化并在侧栏提醒",isOn:Binding(
                get:{ connection.monitor == true },
                set:{ s.configureChecks(monitor:$0,automatic:$0 && connection.automatic == true) }))
            Toggle("自动同步无冲突的新增项目",isOn:Binding(
                get:{ connection.automatic == true },
                set:{ s.configureChecks(monitor:true,automatic:$0) }))
                .disabled(connection.monitor != true || connection.peerDigest == nil)
            Text(connection.peerDigest == nil ? "首次配对或从旧版升级，请先在两台 Mac 上分别手动预览并确认同步。" : "一键同步还会应用单边修改。删除、冲突、重要账户差异和中断恢复均需人工核对。自动同步仅在解锁且没有打开操作面板时运行。")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
        }.padding(14).paperPanel()
    }
}

private struct SyncHistory:View {
    let entries:[String]
    @State private var show = false
    var body:some View {
        Button("同步历史") { show = true }
            .popover(isPresented:$show) {
                VStack(alignment:.leading,spacing:12) {
                    Text("本机最近 20 次同步记录").font(Ink.heading)
                    if entries.isEmpty { Text("暂无记录").foregroundStyle(.secondary) }
                    else {
                        ScrollView {
                            VStack(alignment:.leading,spacing:10) {
                                ForEach(entries.indices,id:\.self) { n in Text(entries[n]).monospacedDigit() }
                            }
                        }.frame(maxHeight:260)
                    }
                    Text("本机写入成功不表示云盘已传输完成。").font(.caption).foregroundStyle(.secondary)
                }.padding(18).frame(width:385)
            }
    }
}

private struct SyncSummary:View {
    let differences:[Difference]
    var body:some View {
        let additions = differences.filter(\.addsItem).count
        let removals = differences.filter(\.removesItem).count
        let conflicts = differences.filter(\.conflict).count
        let edits = differences.count - additions - removals - conflicts
        return HStack(spacing:20) {
            Text("新增 \(additions)")
            Text("修改 \(edits)")
            Text("删除 \(removals)").foregroundStyle(removals > 0 ? Color.orange : Color.secondary)
            Text("冲突 \(conflicts)").foregroundStyle(conflicts > 0 ? Color.orange : Color.secondary)
        }.monospacedDigit().font(.callout.weight(.medium))
    }
}

private struct InterruptedStatus:View {
    let plan:FolderSession
    var body:some View {
        VStack(alignment:.leading,spacing:5) {
            Label("检测到上次同步中断 · 已暂停自动合并",systemImage:"exclamationmark.triangle.fill")
                .foregroundStyle(.orange).font(.headline)
            HStack(spacing:22) {
                Text(plan.localMatchesAttempt ? "本机库与上次目标一致" : "本机库与上次目标不同")
                Text(plan.sharedMatchesAttempt ? "共享目录已写入上次目标" : "共享目录仍为写入前状态")
            }.font(.callout)
            Text(plan.peer == nil ? "尚未配对。请核对原同步目录后再提交。" :
                 "单边记录可能曾被删除。逐项选择保留或删除后再确认。需要找回旧版本时，关闭本页并打开「备份与恢复」。")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
        }.padding(10).frame(maxWidth:.infinity,alignment:.leading).paperPanel(10)
    }
}

private struct SyncComparison:View {
    let diff:Difference
    private func line(_ title:String,_ field:(Item)->String) -> some View {
        GridRow {
            Text(title).foregroundStyle(.secondary)
            Text(verbatim:diff.local.map(field) ?? "无此项").frame(width:162,alignment:.leading)
            Text(verbatim:diff.remote.map(field) ?? "无此项").frame(width:162,alignment:.leading)
        }.lineLimit(2)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            Text("两台 Mac 的记录对照").font(Ink.heading)
            Grid(alignment:.leading,horizontalSpacing:14,verticalSpacing:9) {
                GridRow { Text("项目"); Text("本机"); Text("另一台") }.font(.headline)
                line("名称") { $0.name }
                line("用户名") { $0.login.isEmpty ? "未填写" : $0.login }
                line("分类") { $0.category }
                line("修改时间") { $0.info.modifiedAt?.formatted() ?? "未记录" }
                line("附件") { String($0.info.files?.count ?? 0) + " 个" }
                line("自定义字段") { String($0.info.fields.count) + " 个" }
                line("密码历史") { String($0.info.history?.count ?? 0) + " 条" }
            }
            Divider()
            if let a = diff.local, let b = diff.remote {
                Text("差异字段 · " + VersionDiff.fields(a,b)).foregroundStyle(Ink.jade)
            } else {
                Text("选择没有此项的一方将删除记录。").foregroundStyle(.orange)
            }
            Text("密码、验证码密钥、备注及自定义字段值不在对照中显示。").font(.caption).foregroundStyle(.secondary)
        }.padding(18).frame(width:480)
    }
}
