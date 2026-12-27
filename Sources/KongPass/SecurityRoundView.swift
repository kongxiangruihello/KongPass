import SwiftUI
import VaultCore

enum RiskScope:String,CaseIterable {
    case all = "全部", urgent = "优先处理", weak = "弱密码", reused = "重复密码", age = "满一年", remaining = "本轮待办", new = "本轮新增"

    func matches(_ task:SecurityTask,round:SecurityRound) -> Bool {
        switch self {
        case .all:return true
        case .urgent:return task.urgent
        case .weak:return task.issues.contains(.weak)
        case .reused:return task.issues.contains(.reuse)
        case .age:return task.issues.contains(.age)
        case .remaining:return round.remaining.contains(task.id) && task.priority <= 2
        case .new:return round.added.contains(task.id) && task.priority <= 2
        }
    }
}

struct RoundSummary:View {
    @ObservedObject var s:Store
    let round:SecurityRound
    @Binding var scope:RiskScope
    @Binding var includeMuted:Bool
    @State private var ending = false
    @State private var problem = false

    private func change(_ start:Bool) {
        s.tick()
        guard s.box != nil else { return }
        var plan = s.review
        plan.securityBaseline = start ? SecurityRound(s.catalog,baseline:nil).risks : nil
        guard s.updateReview(plan) else { problem = true; return }
        includeMuted = start
        scope = start ? .remaining : .all
    }
    private func tile(_ label:String,_ count:Int,_ key:RiskScope) -> some View {
        Button {
            scope = key
            includeMuted = true
        } label: {
            VStack(alignment:.leading,spacing:4) {
                Text(label).font(.caption)
                Text(String(count)).font(.title2.bold()).monospacedDigit()
            }.padding(9).frame(maxWidth:.infinity,alignment:.leading)
                .background(.white.opacity(scope == key ? 0.22 : 0.08),in:RoundedRectangle(cornerRadius:10))
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
    var body:some View {
        let audit = s.audit
        VStack(alignment:.leading,spacing:10) {
            HStack(spacing:16) {
                VStack(alignment:.leading,spacing:2) {
                    Text("密码检查得分").font(.caption).foregroundStyle(Ink.gold)
                    Text(audit.score.map { String($0) } ?? "—").font(.system(size:36,weight:.bold,design:.rounded))
                    Text("通过 \(audit.passed) / \(audit.total)").font(.caption)
                }
                tile("弱密码",audit.ids(.weak,includingIgnored:true).count,.weak)
                tile("重复密码",audit.ids(.reuse,includingIgnored:true).count,.reused)
                tile("满一年未更新",audit.ids(.age,includingIgnored:true).count,.age)
            }
            Text("得分为未命中弱密码或重复密码的登录账户占比。各项含已忽略提醒，满一年仅提示复核。")
                .font(.caption).fixedSize(horizontal:false,vertical:true)
        }.padding(15).foregroundStyle(.white).background(Ink.cover,in:RoundedRectangle(cornerRadius:14))
        VStack(alignment:.leading,spacing:8) {
            HStack {
                Text("密码整改").font(Ink.heading)
                Spacer()
                if round.initial > 0 {
                    Text("已通过 \(round.resolved) / \(round.initial)").bold().monospacedDigit()
                    Button("结束本轮…") { ending = true }
                } else {
                    Text("涉及 \(round.risks.count) 个账户").foregroundStyle(.secondary)
                    Button("开始本轮") { change(true) }.disabled(round.risks.isEmpty)
                }
            }
            if round.initial > 0 {
                ProgressView(value:Double(round.resolved),total:Double(round.initial))
                HStack {
                    Button("本轮待办 \(round.remaining.count)") { scope = .remaining; includeMuted = true }
                    Button("本轮新增 \(round.added.count)") { scope = .new; includeMuted = true }
                    Text("已移出 \(round.missing) 个，不计通过").font(.caption).foregroundStyle(.secondary)
                }
            } else {
                Text("以当前弱密码和重复密码账户为起点，按账户去重。仅在本机加密保存本轮账户编号。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }.padding(13).paperPanel()
        .disabled(s.busy || s.updating || s.syncing || s.reviewUnavailable)
        .alert("结束本轮密码整改？",isPresented:$ending) {
            Button("取消",role:.cancel) {}
            Button("结束本轮",role:.destructive) { change(false) }
        } message: { Text("清除本轮进度，保留账户、每日趋势和账户检查里的复核计划。") }
        .alert("本轮设置未能保存，请稍后重试。",isPresented:$problem) { Button("好") {} }
    }
}
