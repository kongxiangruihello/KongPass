import SwiftUI
import VaultCore

struct StrengthMeter: View {
    let password: String
    var login = ""
    var body: some View {
        let report = StrengthReport(password,login:login)
        let color: Color = [.secondary,.red,.orange,.blue,.teal][report.level]
        VStack(alignment:.leading,spacing:6) {
            HStack(spacing:5) {
                ForEach(0..<4,id:\.self) { n in
                    Capsule().fill(n < report.level ? color : Color.secondary.opacity(0.2)).frame(height:4)
                }
            }
            HStack {
                Text(["强度估计","较弱","一般","较好","较强"][report.level]).bold().foregroundStyle(color)
                Text("\(password.count) 位 · \(report.classCount) 类").monospacedDigit()
                Text(report.hint).foregroundStyle(.secondary)
                Spacer()
            }.font(.caption)
        }
    }
}

struct Generator: View {
    @ObservedObject var s: Store
    var use: ((String) -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var recipe = PasswordRecipe()
    @State private var value = PasswordRecipe().generate()
    @State private var reveal = false
    private func refresh() { value = recipe.generate(); reveal = false }
    var body: some View {
        VStack(alignment:.leading,spacing:18) {
            HStack {
                Label("密码生成器",systemImage:"key.fill").font(Ink.heading).foregroundStyle(Ink.type)
                Spacer()
                Text("\(value.count) 位").font(.headline.monospacedDigit()).foregroundStyle(.secondary)
            }
            VStack(spacing:14) {
                HStack {
                    Text(verbatim:reveal ? value : String(repeating:"•",count:value.count))
                        .font(.system(.body,design:.monospaced)).lineLimit(3).fixedSize(horizontal:false,vertical:true)
                        .frame(maxWidth:.infinity,minHeight:48,alignment:.leading)
                    Button(reveal ? "隐藏" : "显示",systemImage:reveal ? "eye.slash" : "eye") {
                        reveal.toggle()
                    }.labelStyle(.iconOnly)
                }
                StrengthMeter(password:value)
            }.padding(16).background(Color.teal.opacity(0.09),in:RoundedRectangle(cornerRadius:14))
            Picker("生成方式",selection:$recipe.readable) {
                Text("随机字符").tag(false)
                Text("易读音节").tag(true)
            }.pickerStyle(.segmented)
            if recipe.readable {
                Stepper("音节组数 · \(recipe.blocks)",value:$recipe.blocks,in:6...10)
                Picker("分隔符",selection:$recipe.separator) {
                    Text("短横线").tag("-")
                    Text("下划线").tag("_")
                    Text("句点").tag(".")
                    Text("空格").tag(" ")
                }.pickerStyle(.segmented)
                Text("每组五个随机字母。请先确认网站允许相应长度和分隔符。").font(.caption)
            } else {
            HStack {
                Slider(value:Binding(get:{ Double(recipe.length) },set:{ recipe.length = Int($0) }),in:12...64,step:1)
                    .accessibilityLabel("密码长度")
                Stepper("长度",value:$recipe.length,in:12...64).labelsHidden()
            }
            HStack(spacing:18) {
                Text("小写字母").foregroundStyle(.secondary)
                Toggle("大写字母",isOn:$recipe.capitals)
                Toggle("数字",isOn:$recipe.digits)
                Toggle("符号",isOn:$recipe.symbols)
            }
            if recipe.symbols {
                TextField("允许的符号",text:$recipe.allowed)
                if !recipe.valid { Text("请输入 1 至 32 个英文标点符号。").foregroundStyle(.orange) }
            }
            }
            Text("调整选项会重新生成。强度只按本地规则估计。复制后 \(s.clearSeconds) 秒自动清除，生成结果不会自动保存。")
                .font(.callout).foregroundStyle(.secondary)
            HStack {
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("重新生成",systemImage:"arrow.clockwise",action:refresh).keyboardShortcut("r")
                Button("复制") { s.copy(value); if s.error.isEmpty { dismiss() } }.disabled(!recipe.valid || value.isEmpty)
                if let use {
                    Button("填入编辑框") { s.tick(); if s.box != nil { use(value); dismiss() } }.buttonStyle(.borderedProminent).disabled(!recipe.valid || value.isEmpty)
                }
            }
            if !s.error.isEmpty { Text(s.error).foregroundStyle(.red) }
        }.padding(24).frame(width:490)
        .task(id:reveal) {
            guard reveal else { return }
            try? await Task.sleep(for:.seconds(15))
            if !Task.isCancelled { reveal = false }
        }
        .onChange(of:recipe) { _,_ in refresh() }
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.didResignActiveNotification)) { _ in reveal = false }
        .onDisappear { value = "" }
    }
}
