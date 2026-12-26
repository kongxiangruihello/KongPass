import SwiftUI
import VaultCore

struct Connection: Codable {
    let folder: URL
    let device: UUID
    let peer: UUID?
    let date: Date
    let digest: Data
    var enabled: Bool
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
    func preview() {
        guard let folder else { return }
        working = true
        conflictsOnly = false
        plan = nil
        choices = [:]
        notice = ""
        Task {
            do { plan = try await s.previewSync(folder) }
            catch { notice = (error as? SyncIssue)?.errorDescription ?? "无法读取文件夹。请确认文件已在本机下载完成。" }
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
                    Text("两台 Mac 手动同步").font(.title2.bold())
                    if let previous, previous.enabled {
                        Text("上次本机同步：" + previous.date.formatted()).foregroundStyle(.secondary)
                    } else { Text("默认关闭 · 确认后才写入文件夹").foregroundStyle(.secondary) }
                }
                Spacer()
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
            if let plan {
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
                    List(conflictsOnly ? changes.filter { $0.conflict } : changes) { diff in
                        SyncRow(diff:diff,choices:$choices)
                    }.frame(height:230)
                } else {
                    Text(plan.peer == nil ? "共 \(s.items.count) 个项目，包含附件和密码历史。请在第二台 Mac 的锁定页选择「从加密备份恢复」。" : "两台 Mac 的项目内容相同，可确认并更新同步记录。")
                }
            } else if !success {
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
                    Button("预览差异",action:preview).disabled(folder == nil || working)
                    Button("确认同步…") { confirming = true }
                        .buttonStyle(.borderedProminent).disabled(plan == nil || unresolved > 0 || working)
                }
            }
        }
        .padding(24).frame(width:620)
        .interactiveDismissDisabled(working)
        .onAppear { if let previous, previous.enabled { folder = previous.folder } }
        .alert("写入加密同步文件？",isPresented:$confirming) {
            Button("取消",role:.cancel) {}
            Button("同步",action:commit)
        } message: {
            let deletes = changes.filter { (choices[$0.id] ?? $0.suggestion) == .remote && $0.remote == nil }.count
            Text("本机将移除 \(deletes) 项。所选文件夹会保存合并后的完整加密保险箱。请确认目录和选择无误。")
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
                Text("本机：" + label(diff.local))
                Text("另一台：" + label(diff.remote))
                if let a = diff.local, let b = diff.remote {
                    Text("差异 · " + VersionDiff.fields(a,b)).font(.caption).foregroundStyle(.secondary).lineLimit(3)
                } else {
                    Text("删除与保留").font(.caption).foregroundStyle(.orange)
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
