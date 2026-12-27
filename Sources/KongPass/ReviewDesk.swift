import SwiftUI
import VaultCore

struct ImportantControl: View {
    @ObservedObject var s:Store
    let item:Item
    @State private var confirming = false
    var body:some View {
        let active = s.review.important.contains(item.id)
        VStack(alignment:.leading,spacing:6) {
            HStack {
                Label(active ? "重要账户" : "本机防误删",systemImage:active ? "shield.fill" : "shield")
                    .foregroundStyle(active ? Ink.brass : Ink.type)
                Spacer()
                Button(active ? "取消保护…" : "设为重要") {
                    if active { confirming = true } else { s.markImportant(item.id) }
                }.disabled(s.reviewUnavailable || s.busy || s.syncing)
            }
            if active || s.reviewUnavailable {
                Text(s.reviewUnavailable ? s.removalWarning : "本机阻止删除和移出，仍允许编辑。换机或整库恢复后请重新核对。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }.padding(12).paperPanel()
        .alert("取消此账户的本机防误删保护？",isPresented:$confirming) {
            Button("取消保护",role:.destructive) { if active { s.markImportant(item.id) } }
            Button("保留",role:.cancel) {}
        }
    }
}

private enum DeskTab:String,CaseIterable {
    case tasks = "整改", reuse = "密码复用", sites = "同站", duplicates = "重复账户"
    case idle = "久未查看", priority = "重要", rules = "规则"
}

struct ReviewDesk:View {
    @ObservedObject var s:Store
    @Environment(\.dismiss) private var dismiss
    @State private var report:AccountReview?
    @State private var tab = DeskTab.tasks
    @State private var replacing = false
    @State private var resetting = false
    @State private var version = UUID()
    private func reload() {
        report = nil
        version = UUID()
    }
    private func begin(_ report:AccountReview) {
        var plan = s.review
        plan.baseline = Set(report.tasks)
        s.updateReview(plan)
    }
    private func reason(_ id:UUID,_ result:AccountReview) -> String {
        var labels = [String]()
        if result.weak.contains(id) { labels.append("弱密码或长度不足") }
        if result.shared.contains(id) { labels.append("复用") }
        if result.old.contains(id) { labels.append("到期复核") }
        return labels.joined(separator:" · ")
    }
    @ViewBuilder private func row(_ id:UUID,_ result:AccountReview) -> some View {
        if let item = s.catalog.item(id) {
            Button {
                s.requested = id
                dismiss()
            } label: {
                HStack(spacing:10) {
                    SiteBadge(item:item,side:32)
                    VStack(alignment:.leading,spacing:3) {
                        Text(verbatim:item.name).font(.headline)
                        Text(verbatim:item.login + " · " + item.category).foregroundStyle(.secondary)
                    }.lineLimit(1)
                    Spacer()
                    if s.review.important.contains(id) {
                        Image(systemName:"shield.fill").foregroundStyle(Ink.brass).accessibilityLabel("重要账户")
                    }
                    if tab == .idle, let date = s.review.visits[id] {
                        Text(date,style:.date).font(.caption)
                    } else {
                        Text(reason(id,result)).font(.caption).foregroundStyle(Ink.brass)
                    }
                    Image(systemName:"chevron.right").foregroundStyle(.secondary)
                }.padding(10).paperPanel(10).contentShape(Rectangle())
            }.buttonStyle(.plain)
        }
    }
    private func rows(_ ids:[UUID],_ result:AccountReview) -> some View {
        LazyVStack(spacing:6) {
            if ids.isEmpty { Text("暂无符合条件的账户").padding().foregroundStyle(.secondary) }
            ForEach(ids,id:\.self) { id in row(id,result) }
        }
    }
    private func grouped(_ groups:[AccountReview.Group],_ result:AccountReview) -> some View {
        LazyVStack(spacing:12) {
            if groups.isEmpty { Text("暂无符合条件的账户组").padding().foregroundStyle(.secondary) }
            ForEach(groups) { group in
                DisclosureGroup {
                    rows(group.members,result).padding(.top,6)
                } label: {
                    Text(verbatim:group.title + "  ·  " + String(group.members.count) + " 项").font(.headline)
                }.padding(12).paperPanel()
            }
        }
    }
    private func progress(_ result:AccountReview) -> some View {
        let total = s.review.baseline.count
        return VStack(alignment:.leading,spacing:10) {
            HStack {
                Text("当前待处理 \(result.tasks.count) 项").font(Ink.heading)
                Spacer()
                Button(total == 0 ? "开始本轮" : "重建本轮…") {
                    if total == 0 { begin(result) } else { replacing = true }
                }.disabled(result.tasks.isEmpty)
            }
            if total > 0 {
                ProgressView(value:Double(result.resolved),total:Double(total))
                Text("本轮已通过 \(result.resolved) / \(total) 项 · 已移出或缺失 \(result.absent) 项").monospacedDigit()
            }
            Text("重要账户优先。打开详情后请先在网站修改密码，再更新 KongPass。当前列表含新增风险及已忽略提醒。本轮只统计开始时的账户，缺失项不计通过。")
                .font(.callout).foregroundStyle(.secondary)
        }.padding(16).paperPanel()
        .alert("用当前待处理账户替换本轮清单？",isPresented:$replacing) {
            Button("重建") { begin(result) }
            Button("取消",role:.cancel) {}
        }
    }
    @ViewBuilder private func page(_ result:AccountReview) -> some View {
        switch tab {
        case .tasks:
            progress(result)
            rows(result.tasks,result)
        case .reuse:
            Text("每组账户的非空密码完全相同。请分别改为不同密码。").foregroundStyle(.secondary)
            grouped(result.reused,result)
        case .sites:
            Text("按主网站 HTTPS 来源归组。不同端口、子域名分别列出。").foregroundStyle(.secondary)
            grouped(result.sites,result)
        case .duplicates:
            Text("仅列出主网站和用户名相同的项目。点开拟保留的项目，在详情中核对后合并。").foregroundStyle(.secondary)
            grouped(result.duplicates,result)
        case .idle:
            Text(s.review.track ? "本机至少 \(s.review.idleDays) 天未查看。无有效记录的 \(result.unknown) 项未计入。" : "查看记录默认关闭，可在「规则」中启用。")
            Text("仅统计主应用中的查看与部分快速操作，不代表网站实际登录时间。").font(.caption).foregroundStyle(.secondary)
            rows(result.inactive,result)
        case .priority:
            Text("在登录账户详情中设为重要，可在本机防止误删。").foregroundStyle(.secondary)
            rows(result.protectedIDs,result)
        case .rules:
            ReviewRules(s:s) { reload() }
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            DeskTitle(title:"账户检查",symbol:"checklist")
            if s.reviewUnavailable {
                Text("无法读取本机检查设置，已暂停移除操作。重置会保留损坏副本并清空保护标记、规则和查看记录。")
                Button("重置本机设置…") { resetting = true }
                    .alert("重置后需重新标记重要账户",isPresented:$resetting) {
                        Button("重置",role:.destructive) { s.resetBadReview(); reload() }
                        Button("取消",role:.cancel) {}
                    }
                Spacer()
            } else {
                Picker("账户检查",selection:$tab) {
                    ForEach(DeskTab.allCases,id:\.self) { value in Text(value.rawValue).tag(value) }
                }.pickerStyle(.segmented).labelsHidden()
                if let report {
                    ScrollView {
                        VStack(alignment:.leading,spacing:12) { page(report) }
                            .frame(maxWidth:.infinity,alignment:.leading)
                    }.id(tab)
                } else {
                    ProgressView("正在本机检查…").frame(maxWidth:.infinity,maxHeight:.infinity)
                }
            }
            Divider()
            HStack {
                Text("仅本机 · 规则和记录加密保存，不随保险箱同步").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("完成") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }.padding(20).frame(width:690,height:510).background(Ink.page)
        .onChange(of:s.catalog.revision) { reload() }
        .task(id:version) {
            guard !s.reviewUnavailable else { return }
            let catalog = s.catalog, plan = s.review, generation = s.generation
            let result = await Task.detached(priority:.userInitiated) { AccountReview(catalog,plan:plan) }.value
            if !Task.isCancelled && generation == s.generation { report = result }
        }
    }
}

private struct ReviewRules:View {
    @ObservedObject var s:Store
    let saved:()->Void
    @State private var draft = ReviewPlan()
    @State private var confirm = false
    private func apply() {
        draft.history = s.review.history
        if !draft.track { draft.visits.removeAll() }
        if s.review.minimum != draft.minimum || s.review.ageDays != draft.ageDays { draft.baseline.removeAll() }
        if s.updateReview(draft) { saved() }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:16) {
            Stepper("整改清单最短密码长度 · \(draft.minimum) 位",value:$draft.minimum,in:15...40)
            Picker("密码复核周期",selection:$draft.ageDays) {
                ForEach([90,180,365,730],id:\.self) { Text("\($0) 天").tag($0) }
            }
            Text("只影响整改清单，不改变首页评分。没有密码日期的项目不按过期处理。修改长度或周期将清空本轮进度。").font(.callout).foregroundStyle(.secondary)
            Divider()
            Toggle("记录本机查看日期",isOn:$draft.track)
            Picker("久未查看",selection:$draft.idleDays) {
                ForEach([30,90,180,365],id:\.self) { Text("\($0) 天").tag($0) }
            }.disabled(!draft.track)
            Text("每天仅登记第一次查看。关闭并保存将清除本机查看记录。").font(.callout).foregroundStyle(.secondary)
            Button("保存规则") {
                if (!draft.track && !s.review.visits.isEmpty) || (!s.review.baseline.isEmpty &&
                    (s.review.minimum != draft.minimum || s.review.ageDays != draft.ageDays)) { confirm = true }
                else { apply() }
            }.buttonStyle(.borderedProminent).disabled(draft == s.review)
        }.padding(16).paperPanel().onAppear { draft = s.review }
        .alert("确认清除对应的记录或本轮进度？",isPresented:$confirm) {
            Button("保存",role:.destructive) { apply() }
            Button("取消",role:.cancel) {}
        }
    }
}
