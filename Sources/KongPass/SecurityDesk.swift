import SwiftUI
import Charts
import VaultCore

private enum Measure:String,CaseIterable {
    case score = "得分", affected = "密码风险", weak = "弱密码", reuse = "重复密码", codes = "验证码异常", sites = "网址异常"
    func value(_ p:SecuritySample) -> Int {
        switch self {
        case .score: return p.passwordScore ?? 0
        case .affected: return p.affected
        case .weak: return p.weak
        case .reuse: return p.reused
        case .codes: return p.invalidCodes
        case .sites: return p.sites
        }
    }
}

private struct RiskPlot:View {
    let samples:[SecuritySample]
    @State private var measure = Measure.score
    @State private var length = 30
    @State private var selected:String?
    private func comparison(_ a:SecuritySample,_ b:SecuritySample) -> String {
        let delta = measure.value(b) - measure.value(a)
        let change = delta == 0 ? "持平" : delta > 0 ? "增加 \(delta)" : "减少 \(-delta)"
        return "与 \(a.day) 相比\(change) · 登录账户总数 \(a.total) → \(b.total)"
    }
    var body:some View {
        let points = Array(samples.suffix(length)).filter { measure != .score || $0.total > 0 }
        VStack(alignment:.leading,spacing:9) {
            HStack {
                Picker("指标",selection:$measure) {
                    ForEach(Measure.allCases,id:\.self) { m in Text(m.rawValue).tag(m) }
                }.labelsHidden().pickerStyle(.segmented)
                Picker("样本",selection:$length) {
                    ForEach([7,30,90],id:\.self) { n in Text("最近 \(n) 次").tag(n) }
                }.labelsHidden().frame(width:118)
            }
            if let latest = points.last, let first = points.first {
                let point = points.first { $0.day == selected } ?? latest
                HStack {
                    Text(measure == .score ? "\(point.day)　\(measure.value(point)) 分" : "\(point.day)　\(measure.value(point)) / \(point.total) 个账户").monospacedDigit().bold()
                    Spacer()
                    if point.id != first.id { Text(comparison(first,point)).font(.caption).foregroundStyle(.secondary) }
                }
                if points.count > 1 {
                    Chart(points) { p in
                        BarMark(x:.value("记录日期",p.day),y:.value(measure == .score ? "分数" : "账户数",measure.value(p)))
                            .foregroundStyle(p.id == point.id ? Ink.brass : Ink.jade)
                    }
                    .chartYScale(domain:0...(measure == .score ? 100 : max(1,points.map { measure.value($0) }.max() ?? 1)))
                    .chartXAxis(.hidden).chartXSelection(value:$selected).frame(height:100)
                    HStack { Text(first.day); Spacer(); Text("拖动图表核对日期"); Spacer(); Text(latest.day) }
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("已记录首个样本。在另一天解锁后即可比较。").foregroundStyle(.secondary)
                }
            } else { Text("暂无可比较的样本，空库不计算得分。").foregroundStyle(.secondary) }
            Text("仅显示有记录的日期。密码风险为弱密码或重复密码账户的去重数，含已忽略项。增删账户也会改变数量。")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
        }.onChange(of:length) { selected = nil }
    }
}

struct SecurityDesk:View {
    @ObservedObject var s:Store
    @Environment(\.dismiss) private var dismiss
    @State private var includeMuted = false
    @State private var scope = RiskScope.all
    @State private var showTrend = false
    @State private var query = ""
    @State private var priorityOnly = false
    @State private var clear = false
    @State private var tasks:[SecurityTask]?
    private struct Key:Equatable {
        let revision:UUID
        let muted:Bool
        let important:Set<UUID>
    }
    private var history:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Label("本机风险趋势",systemImage:"chart.bar.fill").font(Ink.heading)
                Spacer()
                Toggle("记录每日汇总",isOn:Binding(get:{ s.review.history != nil },set:{ enabled in
                    if enabled { s.setHistory(true) } else { clear = true }
                })).toggleStyle(.switch).disabled(s.busy || s.syncing || s.updating || s.reviewUnavailable)
            }
            if let samples = s.review.history { RiskPlot(samples:samples) }
            else {
                Text("开启后，每个解锁使用日保留一份最新汇总，最多 90 份。仅在本机加密保存日期和数量，不记录用户名、网址或密码，不同步。")
                    .foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            }
        }.padding(15).paperPanel()
    }
    @ViewBuilder private func row(_ entry:SecurityTask) -> some View {
        if let item = s.catalog.item(entry.id) {
            Button {
                s.tick()
                guard s.box != nil, s.catalog.item(entry.id) != nil else { return }
                s.requested = entry.id
                dismiss()
            } label: {
                HStack(spacing:12) {
                    SiteBadge(item:item,side:36)
                    VStack(alignment:.leading,spacing:5) {
                        HStack {
                            if entry.urgent { Text("优先").font(.caption.bold()).foregroundStyle(Ink.brass) }
                            if entry.important { Image(systemName:"shield.fill").foregroundStyle(Ink.brass).accessibilityLabel("重要账户") }
                            Text(verbatim:item.name).bold()
                            Text(verbatim:item.login).foregroundStyle(.secondary)
                        }.lineLimit(1)
                        Text(entry.issues.map(\.title).joined(separator:" · ") + (entry.muted ? " · 含已忽略项" : ""))
                            .font(.callout.weight(.medium)).foregroundStyle(Ink.brass)
                        if entry.issues.contains(.weak), let reason = Audit.reason(item) {
                            Text(reason).font(.caption).foregroundStyle(.secondary)
                        }
                        Text(entry.advice).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                    }
                    Spacer()
                    Image(systemName:"chevron.right").foregroundStyle(.secondary)
                }.padding(12).paperPanel(10).contentShape(Rectangle())
            }.buttonStyle(DeskButton())
        }
    }
    private func checklist(_ round:SecurityRound) -> some View {
        VStack(alignment:.leading,spacing:9) {
            Picker("筛选",selection:$scope) {
                ForEach(RiskScope.allCases.filter { round.initial > 0 || ($0 != .new && $0 != .remaining) },id:\.self) { key in
                    Text(key.rawValue).tag(key)
                }
            }.pickerStyle(.segmented).labelsHidden()
            HStack {
                TextField("搜索账户名或用户名",text:$query)
                Toggle("仅重要账户",isOn:$priorityOnly)
                Toggle("包含已忽略项",isOn:$includeMuted)
            }
            Text("重要账户的密码问题及同时命中弱密码和复用的账户优先。点击整行查看详情。")
                .font(.caption).foregroundStyle(.secondary)
            if let tasks {
                let list = tasks.filter { entry in
                    guard (!priorityOnly || entry.important), scope.matches(entry,round:round) else { return false }
                    guard !query.isEmpty else { return true }
                    guard let item = s.catalog.item(entry.id) else { return false }
                    return item.name.localizedStandardContains(query) || item.login.localizedStandardContains(query)
                }
                Text("当前筛选 · \(list.count) 个账户").font(.caption.bold()).foregroundStyle(Ink.jade)
                if list.isEmpty { Text("当前条件下没有待处理项。").padding() }
                LazyVStack(spacing:7) { ForEach(list) { entry in row(entry) } }
            } else { ProgressView("正在整理…") }
        }
    }
    var body:some View {
        let key = Key(revision:s.catalog.revision,muted:includeMuted,important:s.review.important)
        let round = SecurityRound(s.catalog,baseline:s.review.securityBaseline)
        VStack(alignment:.leading,spacing:12) {
            DeskTitle(title:"智能密码安全中心",symbol:"shield.lefthalf.filled")
            if s.reviewUnavailable { Text(s.removalWarning).foregroundStyle(.orange) }
            Picker("视图",selection:$showTrend) {
                Text("风险与整改").tag(false)
                Text("得分与趋势").tag(true)
            }.pickerStyle(.segmented).labelsHidden()
            ScrollView {
                VStack(alignment:.leading,spacing:13) {
                    if showTrend { history }
                    else {
                        RoundSummary(s:s,round:round,scope:$scope,includeMuted:$includeMuted)
                        checklist(round)
                    }
                }.padding(2)
            }
            HStack {
                Text("仅检查当前保险箱 · 未查询外部泄露记录").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("完成") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }.padding(20).frame(width:750,height:625).background(Ink.page).tint(Ink.jade)
        .task(id:key) {
            tasks = nil
            let audit = s.audit, token = s.generation
            let list = await Task.detached(priority:.userInitiated) {
                SecurityTask.ranked(audit,important:key.important,includeMuted:key.muted)
            }.value
            if !Task.isCancelled && token == s.generation { tasks = list }
        }
        .alert("关闭并清除本机趋势记录？",isPresented:$clear) {
            Button("取消",role:.cancel) {}
            Button("关闭并清除",role:.destructive) { s.setHistory(false) }
        } message: { Text("不会删除账户、重要标记或本轮复核进度。") }
    }
}
