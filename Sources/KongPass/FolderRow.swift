import SwiftUI

struct FolderRow: View {
    @ObservedObject var s: Store
    let name: String
    let rename: () -> Void
    @State private var target = false
    @AppStorage private var icon: Int
    @AppStorage private var palette: Int
    static let icons = ["folder","house","briefcase","books.vertical","graduationcap","globe","heart","creditcard"]
    private let labels = ["文件夹","家庭","工作","书籍","教育","网络","个人","财务"]
    static let colors: [Color] = [.teal,.blue,.indigo,.purple,.pink,.orange,.green,.secondary]
    private let names = ["青","蓝","靛","紫","粉","橙","绿","灰"]

    init(s:Store,name:String,rename:@escaping () -> Void) {
        self.s = s
        self.name = name
        self.rename = rename
        let key = s.styleKey(name)
        _icon = AppStorage(wrappedValue:0,key + ".icon")
        _palette = AppStorage(wrappedValue:0,key + ".color")
    }
    var body: some View {
        let icons = Self.icons, colors = Self.colors
        let tint = colors[colors.indices.contains(palette) ? palette : 0]
        let count = s.catalog.counts["c:" + name,default:0]
        Label { Text(verbatim:name).lineLimit(1) } icon: {
            Image(systemName:icons[icons.indices.contains(icon) ? icon : 0]).font(.system(size:12,weight:.semibold))
                .foregroundStyle(tint).frame(width:22,height:22).background(tint.opacity(0.12),in:RoundedRectangle(cornerRadius:6))
        }
        .frame(maxWidth:.infinity,alignment:.leading).padding(.vertical,3)
        .background(target ? tint.opacity(0.22) : Color.clear,in:RoundedRectangle(cornerRadius:6))
        .contentShape(Rectangle()).badge(count)
        .dropDestination(for:String.self) { values,_ in
            s.moveDragged(values,to:name)
        } isTargeted: { target = $0 }
        .help("拖入项目更改分类，右键设置图标与颜色")
        .contextMenu {
            Menu("分类图标") {
                ForEach(icons.indices,id:\.self) { n in
                    Button(labels[n],systemImage:icons[n]) { icon = n }
                }
            }
            Menu("分类颜色") {
                ForEach(colors.indices,id:\.self) { n in
                    Button { palette = n } label: {
                        Label { Text(names[n]) } icon: { Image(systemName:"circle.fill").foregroundStyle(colors[n]) }
                    }
                }
            }
            Button("恢复默认外观") { palette = 0; icon = 0 }
            Divider()
            Button("批量更改分类…",action:rename).disabled(count == 0)
        }
    }
}

struct FolderChip: View {
    let name:String
    @AppStorage private var icon:Int
    @AppStorage private var palette:Int
    init(name:String,key:String) {
        self.name = name
        _icon = AppStorage(wrappedValue:0,key + ".icon")
        _palette = AppStorage(wrappedValue:0,key + ".color")
    }
    var body: some View {
        let icons = FolderRow.icons, colors = FolderRow.colors
        let tint = colors[colors.indices.contains(palette) ? palette : 0]
        HStack(spacing:4) {
            Image(systemName:icons[icons.indices.contains(icon) ? icon : 0]).foregroundStyle(tint)
            Text(verbatim:name).lineLimit(1)
        }.padding(.horizontal,8).padding(.vertical,4).background(tint.opacity(0.13),in:Capsule())
    }
}
