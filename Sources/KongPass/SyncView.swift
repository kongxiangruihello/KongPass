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
    @State private var confirming = false
    @State private var success = false
    var previous: Connection? { s.connection }
    var changes: [Difference] { plan?.merge.differences ?? [] }
    var unresolved: Int { changes.filter { $0.conflict && choices[$0.id] == nil }.count }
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
                    notice = "本机已同步，请等待云盘完成传输。"
                    success = true
                } else {
                    plan = result
                    if quick { notice = "本次需要先核对差异，尚未写入。" }
                }
            }
            catch { notice = (error as? SyncIssue)?.errorDescription ?? "无法核对同步文件。请检查连接和本机文件。" }
            working = false
        }
    }
    func commit() {
        guard let plan else { return }
        if s.reviewUnavailable { notice = s.removalWarning; return }
        if let resolved = try? plan.merge.resolve(choices), !s.review.permits(s.items,replacingWith:resolved) {
            notice = s.removalWarning
            return
        }
        working = true
        Task {
            do {
                try await s.commitSync(plan,choices:choices)
                notice = "本机与同步文件已写入并核对。请等待云盘传输完成，再到另一台 Mac 手动同步。"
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
                Image(systemName:"arrow.triangle.2.circlepath.circle.fill").font(.largeTitle).foregroundStyle(.teal)
                VStack(alignment:.leading) {
                    Text("两台 Mac · 文件夹同步").font(Ink.heading)
                    if let previous, previous.enabled {
                        Text("上次本机同步：" + previous.date.formatted()).foregroundStyle(.secondary)
                    } else { Text("默认关闭 · 确认后才写入文件夹").foregroundStyle(.secondary) }
                }
                Spacer()
                SyncHistory(entries:previous?.history ?? [])
                if previous?.enabled == true && !success {
                    Button("停用同步") {
                        s.disableSync()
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
                if plan.recovering {
                    Text("发现上次写入中断。已核对本机发布文件，重新比较本机与另一台当前内容。单边项目默认保留，请重新选择冲突处理方式。").foregroundStyle(.orange)
                }
                Text(plan.initial ? "首次发布：完整加密库将写入所选文件夹。" : plan.peer == nil ? "尚未收到另一台 Mac 的文件。仅更新本机的加密副本。" : "差异共 \(changes.count) 项，待决定 \(unresolved) 项。可逐项更改取舍。")
                    .font(.headline)
                if !changes.isEmpty && plan.peer != nil {
                    HStack {
                        let count = changes.filter { $0.conflict }.count
                        if count > 0 {
                            Toggle("仅显示冲突",isOn:$conflictsOnly)
                            ProgressView(value:Double(count-unresolved),total:Double(count)).frame(width:112)
                            Text("已处理 \(count-unresolved) / \(count)").monospacedDigit()
                        }
                        Spacer()
                        Text("确认时应用全部差异").font(.caption).foregroundStyle(.secondary)
                    }
                    SyncSummary(differences:changes)
                    List(conflictsOnly ? changes.filter { $0.conflict } : changes) { diff in
                        SyncRow(diff:diff,choices:$choices)
                    }.frame(height:200).disabled(working)
                } else {
                    Text(plan.peer == nil ? "共 \(s.items.count) 个项目，包含附件和密码历史。请在第二台 Mac 的锁定页选择「从加密备份恢复」。" : "两台 Mac 的项目内容相同，可确认并更新同步记录。")
                }
            } else if !success && (previous?.enabled != true || previous?.folder.path != folder?.path) {
                VStack(alignment:.leading,spacing:9) {
                    Text("1. 第一台 Mac 选择空文件夹，预览后确认。")
                    Text("2. 第二台 Mac 首次使用时，先从该文件夹中的 .kongpass 文件恢复，再选择同一文件夹。恢复将替换本机库，请先备份。")
                    Text("3. 每次等云盘传输完成再预览。两台 Mac 轮流同步，直至没有差异。")
                }.padding().background(Color.secondary.opacity(0.07),in:RoundedRectangle(cornerRadius:12))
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
        .padding(20).frame(width:690).background(Ink.page)
        .interactiveDismissDisabled(working)
        .onAppear { if let previous, previous.enabled { folder = previous.folder } }
        .alert("写入加密同步文件？",isPresented:$confirming) {
            Button("取消",role:.cancel) {}
            Button("同步",action:commit)
        } message: {
            let outgoing = changes.filter { (choices[$0.id] ?? $0.suggestion) == .local && $0.local == nil }.count
            let deletes = changes.filter { (choices[$0.id] ?? $0.suggestion) == .remote && $0.remote == nil }.count
            Text("本机将移除 \(deletes) 项，向同步文件传递删除 \(outgoing) 项。确认前请核对目录与选择。")
        }
    }
}

private struct SyncRow: View {
    let diff: Difference
    @Binding var choices: [UUID:Decision]
    func label(_ i: Item?) -> String {
        guard let i else { return "无此项" }
        return i.login.isEmpty ? i.name : i.name + " · " + i.login
    }
    var body: some View {
        HStack {
            VStack(alignment:.leading,spacing:3) {
                if diff.conflict {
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
                    Text(diff.addsItem ? "单边新增" : "删除与保留").font(.caption).foregroundStyle(diff.addsItem ? Ink.jade : Color.orange)
                }
            }.lineLimit(1)
            Spacer()
            Picker("保留",selection:Binding<Decision?>(get:{ choices[diff.id] ?? (diff.conflict ? nil : diff.suggestion) },
                set:{ choices[diff.id] = $0 })) {
                if diff.conflict { Text("请选择").tag(nil as Decision?) }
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
