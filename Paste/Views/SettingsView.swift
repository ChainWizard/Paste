import SwiftUI

struct SettingsView: View {
    @ObservedObject var state: AppState
    @State private var section = "通用"
    private let sections = [("通用", "slider.horizontal.3"), ("存储", "internaldrive"), ("隐私", "lock.shield"), ("外观", "circle.lefthalf.filled")]

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 5) {
                ForEach(sections, id: \.0) { title, icon in
                    Button { section = title } label: {
                        Label(title, systemImage: icon).frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10).background(section == title ? Color.primary.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 7))
                    }.buttonStyle(.plain)
                }
                Spacer()
            }.padding(12).frame(width: 138).background(.quaternary.opacity(0.25))
            Divider()
            VStack(alignment: .leading, spacing: 20) {
                Text(section).font(.title3.weight(.semibold))
                if section == "外观" {
                    Text("安静、清晰，跟随你的 Mac。").foregroundStyle(.secondary)
                    Picker("颜色模式", selection: $state.appearance) {
                        Text("跟随系统").tag("system")
                        Text("浅色").tag("light")
                        Text("深色").tag("dark")
                    }
                    Text("动态效果跟随系统辅助功能设置。").font(.footnote).foregroundStyle(.secondary)
                } else if section == "通用" {
                    Text("让 Paste 自然融入你的工作习惯。").foregroundStyle(.secondary)
                    Toggle("暂停记录", isOn: $state.isPaused)
                    LabeledContent("版本", value: "0.1.0")
                } else if section == "存储" {
                    Label("历史仅保存在本机", systemImage: "internaldrive")
                    Text("收藏内容不随普通历史过期。").foregroundStyle(.secondary)
                } else {
                    Label("本机剪贴板历史", systemImage: "lock.shield")
                    Text("Paste 不使用账号或跨设备同步。").foregroundStyle(.secondary)
                }
                Spacer()
            }.padding(28).frame(maxWidth: .infinity, alignment: .leading)
        }.frame(width: 640, height: 440)
    }
}
