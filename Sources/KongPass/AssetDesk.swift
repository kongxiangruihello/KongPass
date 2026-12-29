import SwiftUI
import VaultCore

struct AssetNavigation:View {
    let catalog:Catalog
    @AppStorage("showAssets44") private var expanded = true
    let cabinet:()->Void
    let wallet:()->Void
    let open:()->Void
    var body:some View {
        Section("数字资产",isExpanded:$expanded) {
            Button("私人加密文件柜…",systemImage:"archivebox.fill",action:cabinet).buttonStyle(.plain)
            Button("证件与卡包…",systemImage:"wallet.bifold",action:wallet).buttonStyle(.plain)
            Button("模板与订阅台账…",systemImage:"square.grid.2x2",action:open)
                .buttonStyle(.plain).keyboardShortcut("d",modifiers:[.command,.shift])
            Label("登录账户",systemImage:"key.fill").badge(catalog.counts["k:login",default:0]).tag("k:login")
            ForEach(AssetFamily.allCases,id:\.self) { family in
                Label(family.rawValue,systemImage:family.symbol)
                    .badge(catalog.counts[family.key,default:0]).tag(family.key)
            }
        }
    }
}

struct ProfileUpgrade:View {
    @Binding var item:Item
    var body:some View {
        Menu("补充资料模板") {
            ForEach(AssetProfile.allCases.filter { $0.kind == item.info.type && $0 != .subscription },id:\.self) { profile in
                Button(profile.title) { item.applyProfile(profile) }
            }
        }
    }
}

struct BillingEditor:View {
    @Binding var item:Item
    private var billing:Binding<Billing> {
        Binding(get:{ item.info.billing ?? Billing() },set:{ item.info.billing = $0 })
    }
    var body:some View {
        Section("订阅费用") {
            HStack {
                TextField("每期金额（可选）",text:billing.amount)
                Picker("币种",selection:billing.currency) {
                    ForEach(Billing.currencies,id:\.self) { Text($0).tag($0) }
                }.frame(width:145)
            }
            Picker("计费周期",selection:billing.months) {
                Text("月").tag(1)
                Text("季").tag(3)
                Text("半年").tag(6)
                Text("年").tag(12)
            }.pickerStyle(.segmented)
            Toggle("服务商自动扣费",isOn:billing.automatic)
            Toggle("订阅有效，计入台账及提醒",isOn:billing.active)
            Text("仅记录服务商的扣费方式。KongPass 不会付款、续订或取消服务。").font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct RenewalSummary:View {
    @ObservedObject var s:Store
    let item:Item
    let edit:()->Void
    @State private var confirm = false
    private var following:Item? {
        var copy = item
        do { try copy.advanceRenewal(); return copy } catch { return nil }
    }
    private func advance() async {
        s.tick()
        guard s.box != nil, let current = s.catalog.item(item.id), current == item,
              let next = following else { return }
        if await s.save(s.items.map { $0.id == item.id ? next : $0 }) { s.message("续费日期已推进一期") }
    }
    var body:some View {
        if let bill = item.info.billing {
            VStack(alignment:.leading,spacing:10) {
                Label(bill.description,systemImage:"calendar.badge.clock").font(Ink.heading)
                Text(!bill.active ? "已停用 · 不计入预计费用" : bill.automatic ? "服务商自动扣费" : "自行续费")
                if let due = item.info.expiresOn {
                    Text("下次续费 · " + due.formatted(date:.abbreviated,time:.omitted))
                        .foregroundStyle(s.catalog.expiring.contains(item.id) ? Ink.brass : Ink.type)
                }
                HStack {
                    Button("设置提醒…",action:edit)
                    if bill.active && item.info.expiresOn != nil {
                        Button("已续费…") { confirm = true }.disabled(s.busy || s.syncing)
                    }
                }
            }.padding(14).frame(maxWidth:.infinity,alignment:.leading).paperPanel()
            .alert("将续费日期推进一期？",isPresented:$confirm) {
                Button("确认") { s.performEdit { await advance() } }
                Button("取消",role:.cancel) {}
            } message: {
                if let date = following?.info.expiresOn {
                    Text("下次续费 " + date.formatted(date:.long,time:.omitted) + "。仅更新本机记录，不向服务商付款。")
                }
            }
        }
    }
}

struct AssetDesk:View {
    @ObservedObject var s:Store
    let initial:String?
    let create:(Item)->Void
    @State private var bills = false
    @Environment(\.dismiss) private var dismiss
    private var templates:some View {
        LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:10) {
            ForEach(AssetFamily.allCases,id:\.self) { family in
                VStack(alignment:.leading,spacing:9) {
                    HStack {
                        Label(family.rawValue,systemImage:family.symbol).font(Ink.heading).foregroundStyle(Ink.type)
                        Spacer()
                        Text("\(s.catalog.counts[family.key,default:0]) 项").foregroundStyle(.secondary)
                    }
                    ForEach(family.profiles,id:\.self) { profile in
                        Button { create(profile.make()) } label: {
                            HStack {
                                Text(profile.title == family.rawValue ? "新建" + profile.title : profile.title)
                                Spacer()
                                Image(systemName:"plus.circle")
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain).foregroundStyle(Ink.jade)
                    }
                    Spacer(minLength:0)
                }.padding(14).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading).paperPanel()
            }
        }
    }
    var body:some View {
        VStack(spacing:14) {
            DeskTitle(title:"数字资产",symbol:"square.grid.2x2")
            Picker("内容",selection:$bills) {
                Text("资料模板").tag(false)
                Text("订阅台账").tag(true)
            }.pickerStyle(.segmented).labelsHidden()
            ScrollView {
                if bills {
                    Ledger(s:s) { id in s.requested = id; dismiss() }
                } else { templates }
            }
            Divider()
            HStack {
                if bills { Button("新建订阅",systemImage:"plus") { create(AssetProfile.subscription.make()) } }
                else { Text("已有项目可在编辑时补充同类型模板。").foregroundStyle(.secondary) }
                Spacer()
                Button("完成") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }.padding(20).frame(width:630,height:540).savingVault(s.saving).background(Ink.page)
        .onAppear { bills = initial == AssetFamily.subscription.key }
    }
}

private struct Ledger:View {
    @ObservedObject var s:Store
    let open:(UUID)->Void
    @State private var dueOnly = false
    var body:some View {
        let rows = s.items.filter(\.isSubscription).sorted {
            ($0.info.expiresOn ?? .distantFuture) < ($1.info.expiresOn ?? .distantFuture)
        }
        let sums = Billing.annualTotals(rows)
        let unpriced = rows.filter { $0.info.billing?.active == true && $0.info.billing?.price == nil }.count
        let visible = rows.filter { !dueOnly || s.catalog.expiring.contains($0.id) }
        VStack(alignment:.leading,spacing:12) {
            VStack(alignment:.leading,spacing:8) {
                Text("有效订阅 · 年化费用估算").font(Ink.heading)
                ForEach(sums.keys.sorted(),id:\.self) { currency in
                    Text(currency + "  " + NSDecimalNumber(decimal:sums[currency] ?? 0).stringValue)
                        .font(.title2.monospacedDigit()).foregroundStyle(Ink.gold)
                }
                Text("按现有周期折算全年，不换汇。已停用和未填金额的项目不计入。未填金额 \(unpriced) 项。")
                    .font(.caption).fixedSize(horizontal:false,vertical:true)
            }.padding(16).frame(maxWidth:.infinity,alignment:.leading)
                .foregroundStyle(.white).background(Ink.cover,in:RoundedRectangle(cornerRadius:14))
            Toggle("仅显示已到提醒时间的订阅",isOn:$dueOnly)
            if visible.isEmpty { Text(dueOnly ? "暂无续费提醒" : "还没有订阅记录").foregroundStyle(.secondary) }
            LazyVStack(spacing:8) {
                ForEach(visible) { item in
                    Button { open(item.id) } label: {
                        HStack {
                            VStack(alignment:.leading,spacing:4) {
                                Text(verbatim:item.name).font(.headline).lineLimit(1)
                                Text(item.info.billing?.description ?? "未填写费用").foregroundStyle(.secondary)
                            }
                            Spacer()
                            if item.info.billing?.active == false { Text("已停用") }
                            else {
                                if item.info.billing?.automatic == true { Text("自动扣费").font(.caption) }
                                Text(item.info.expiresOn?.formatted(date:.abbreviated,time:.omitted) ?? "未设置日期")
                                    .foregroundStyle(s.catalog.expiring.contains(item.id) ? Ink.brass : Ink.type)
                            }
                            Image(systemName:"chevron.right")
                        }.padding(12).paperPanel(10)
                    }.buttonStyle(.plain)
                }
            }
        }
    }
}
