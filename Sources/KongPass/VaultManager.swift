import SwiftUI
import VaultCore

struct VaultManager:View {
    @ObservedObject var s:Store
    @Environment(\.dismiss) private var dismiss
    @State private var rows = [VaultSlot]()
    @State private var archived = false
    @State private var query = ""
    @State private var title = ""
    @State private var editing:VaultSlot?
    @State private var naming = false
    @State private var candidate:VaultSlot?
    @State private var problem = ""
    private func refresh() {
        rows = archived ? VaultSlot.list().filter(\.archived) : VaultSlot.available()
    }
    private func change(_ work:() throws -> Void) {
        s.tick()
        guard !s.busy, !s.syncing, !s.updating else { return }
        problem = ""
        do { try work() }
        catch { problem = "操作未完成。请检查名称是否重复、超过 32 字，或文件是否已变化。" }
        refresh()
    }
    private func open(_ slot:VaultSlot) {
        dismiss()
        if slot.id != s.slot.id { s.select(slot) }
    }
    private func row(_ slot:VaultSlot) -> some View {
        let current = slot.id == s.slot.id
        let size = try? slot.file.resourceValues(forKeys:[.fileSizeKey,.contentModificationDateKey])
        return HStack(spacing:12) {
            Image(systemName:archived ? "archivebox" : current && s.box != nil ? "lock.open.fill" : "lock.fill")
                .foregroundStyle(Ink.jade).frame(width:36,height:36).background(Ink.rail,in:RoundedRectangle(cornerRadius:10))
            VStack(alignment:.leading,spacing:4) {
                HStack {
                    Text(verbatim:slot.name).font(.headline).lineLimit(1)
                    if current { Text("当前").foregroundStyle(Ink.jade) }
                    if slot.pinned { Image(systemName:"pin.fill").foregroundStyle(Ink.brass) }
                }
                if let length = size?.fileSize, let stamp = size?.contentModificationDate {
                    Text(ByteCountFormatter.string(fromByteCount:Int64(length),countStyle:.file) + " · " + stamp.formatted())
                        .font(.caption).foregroundStyle(.secondary)
                } else { Text(slot.exists ? "无法读取文件信息" : "尚未初始化").font(.caption) }
            }
            Spacer()
            if archived {
                Button("取消归档") { change { try slot.setArchived(false) } }
            } else {
                Button(current ? "当前库" : "切换") { open(slot) }.disabled(current)
            }
            Menu {
                Button("重命名…") { editing = slot; title = slot.name; naming = true }
                Button(slot.pinned ? "取消置顶" : "置顶") { change { try slot.setPinned(!slot.pinned) } }
                Button("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting([slot.folder]) }
                if !archived && slot.id != "personal" {
                    Button("归档…") { candidate = slot }.disabled(current)
                }
            } label: { Image(systemName:"ellipsis.circle") }.menuStyle(.borderlessButton).fixedSize()
        }.padding(12).paperPanel()
    }
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            DeskTitle(title:"保险箱管理",symbol:"tray.2")
            HStack {
                Picker("范围",selection:$archived) {
                    Text("使用中").tag(false)
                    Text("已归档").tag(true)
                }.labelsHidden().pickerStyle(.segmented).frame(width:180)
                TextField("搜索保险箱名称",text:$query).textFieldStyle(.roundedBorder)
                Button("新建…") { editing = nil; title = ""; naming = true }
            }
            let matches = rows.filter { query.isEmpty || $0.name.localizedStandardContains(query) }
            ScrollView {
                LazyVStack(spacing:8) {
                    ForEach(matches) { slot in row(slot) }
                    if matches.isEmpty { Text("没有符合条件的保险箱").padding() }
                }
            }
            if !problem.isEmpty { Text(problem).foregroundStyle(.orange) }
            Text("切换或新建会锁定当前库。归档只隐藏本机入口，保留文件和备份。请先切换到其他库再归档，默认库不可归档。名称在锁定时可见。")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            HStack { Spacer(); Button("完成") { dismiss() }.keyboardShortcut(.cancelAction) }
        }.padding(20).frame(width:635,height:460).background(Ink.page)
        .onAppear { refresh() }
        .onChange(of:archived) { query = ""; refresh() }
        .alert(editing == nil ? "新建保险箱" : "重命名保险箱",isPresented:$naming) {
            TextField("名称",text:$title)
            Button("取消",role:.cancel) {}
            Button(editing == nil ? "创建并切换" : "保存") {
                change {
                    if let editing { try s.renameSlot(editing,to:title) }
                    else { open(try VaultSlot.create(title)) }
                }
            }
        } message: { Text("名称在锁定页可见，请勿填写敏感内容。") }
        .alert("归档这个保险箱？",isPresented:Binding(get:{candidate != nil},set:{if !$0 { candidate = nil }}),presenting:candidate) { slot in
            Button("取消",role:.cancel) {}
            Button("归档") { change { try slot.setArchived(true) } }
        } message: { slot in Text(slot.name + " 将从切换、浏览器填充及批量转移候选中隐藏。可随时取消归档。") }
    }
}
