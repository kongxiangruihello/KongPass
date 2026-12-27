import SwiftUI
import VaultCore
import UniformTypeIdentifiers

struct AuditDashboard: View {
    let audit: Audit
    let filter: (String) -> Void
    let security: () -> Void
    @State private var status = ""
    @Environment(\.colorScheme) private var scheme
    private func export() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = "KongPass-安全报告.txt"
        panel.message = "只导出汇总数字和说明。请使用新文件名，报告保存为明文。"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try Disk.checkedCopy(Data(audit.report().utf8),to:url)
            status = "汇总报告已导出"
        } catch { status = "请使用新文件名，并检查目录权限。" }
    }
    private func row(_ title: String, _ key: String, _ count: Int, _ symbol: String, _ color: Color) -> some View {
        Button { filter(key) } label: {
            HStack(spacing:10) {
                Image(systemName:symbol).foregroundStyle(count > 0 ? color : Color.secondary).frame(width:18)
                Text(title)
                Spacer()
                GeometryReader { proxy in
                    let ratio = CGFloat(count) / CGFloat(max(1,audit.total))
                    ZStack(alignment:.leading) {
                        Capsule().fill(Color.secondary.opacity(0.14))
                        Capsule().fill(color.gradient).frame(width:proxy.size.width * min(ratio,1))
                    }
                }.frame(minWidth:28,idealWidth:86,maxWidth:180,minHeight:7,maxHeight:7).accessibilityHidden(true)
                Text(String(count)).monospacedDigit().bold()
                Image(systemName:"chevron.right").font(.caption).foregroundStyle(.secondary)
            }.padding(.horizontal,14).padding(.vertical,9).contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(count == 0)
    }
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Label("安全中心",systemImage:"shield.lefthalf.filled").font(Ink.heading).foregroundStyle(Ink.type)
                Spacer()
                Button("导出报告…",action:export)
            }
            if !status.isEmpty { Text(status).font(.caption) }
            HStack(spacing:18) {
                ZStack {
                    Circle().stroke(.white.opacity(0.18),lineWidth:8)
                    Circle().trim(from:0,to:CGFloat(audit.score ?? 0)/100)
                        .stroke(Ink.gold.gradient,style:StrokeStyle(lineWidth:8,lineCap:.round))
                        .rotationEffect(.degrees(-90))
                    Text(audit.score.map { String($0) } ?? "—").font(.system(size:26,weight:.bold,design:.serif))
                }.frame(width:78,height:78)
                VStack(alignment:.leading,spacing:6) {
                    Text("密码检查得分").font(Ink.heading).foregroundStyle(Ink.gold)
                    Text("通过 \(audit.passed) / \(audit.total) 个登录账户").monospacedDigit()
                    Text("按未命中弱密码和库内重复密码的账户占比计算。忽略提醒不加分。")
                        .font(.caption).foregroundStyle(.white.opacity(0.9)).fixedSize(horizontal:false,vertical:true)
                }
            }.frame(maxWidth:.infinity,alignment:.leading).padding(16)
                .foregroundStyle(.white).background(Ink.cover,in:RoundedRectangle(cornerRadius:14))
            Button(action:security) {
                HStack {
                    Label("智能密码安全中心",systemImage:"chart.xyaxis.line")
                    Spacer()
                    Text("\(audit.total - audit.passed) 个弱密码或复用账户").font(.caption)
                    Image(systemName:"chevron.right")
                }.padding(12).paperPanel(10).contentShape(Rectangle())
            }.buttonStyle(DeskButton())
            Text("各项占登录账户总数的比例 · 同一账户可计入多项").font(.caption).foregroundStyle(.secondary)
            VStack(spacing:0) {
                row("待检查账户","risk",audit.flagged.count,"checkmark.shield",.orange)
                Divider()
                ForEach(Finding.allCases.filter { $0 != .missingOTP },id:\.rawValue) { finding in
                    row(finding.title,finding.rawValue,audit.ids(finding).count,finding.symbol,.orange)
                }
                Divider()
                row("已记录验证码","configured",audit.configured.count,"number.square.fill",Ink.jade)
                row("未记录验证码","missingOTP",audit.ids(.missingOTP).count,"number.square",.indigo)
                row("密码日期未知","unknown",audit.unknown.count,"calendar.badge.questionmark",.indigo)
                row("已忽略提醒的账户","ignored",audit.ignored.count,"bell.slash",.secondary)
            }.padding(.vertical,4).paperPanel()
            Text("点击分类查看账户，在详情中处理或恢复提醒。验证码统计仅反映 KongPass 记录。网址默认只检查格式。")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}
