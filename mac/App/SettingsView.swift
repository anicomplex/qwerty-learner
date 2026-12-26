import SwiftUI

/// The sheet on the right. Every choice applies at once.
struct SettingsView: View {
    @EnvironmentObject private var model: Model
    @Environment(\.theme) private var theme
    private static let keySounds = ["Default", "Alpacas", "Buckling Spring", "Cherry MX Blacks", "Cherry MX Blues", "Cherry MX Browns", "Gateron Black Inks", "Gateron Red Inks", "Holy Pandas", "Kailh Box Navies", "NovelKeys Creams", "SKCM Blue Alps", "Topre", "Turquoise Tealios"]

    /// Only for the picture of the glass theme: a little of a blue desktop.
    private static let desktop = LinearGradient(colors: [Color(.sRGB, red: 0.86, green: 0.91, blue: 0.98, opacity: 1), Color(.sRGB, red: 0.96, green: 0.89, blue: 0.95, opacity: 1)], startPoint: .topLeading, endPoint: .bottomTrailing)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                sound
                practice
                about
            }.frame(maxWidth: .infinity, alignment: .leading).padding(22)
        }.foregroundColor(theme.text).tint(theme.accent).background(theme.surface)
    }

    @ViewBuilder private var sound: some View {
        head("主题", isFirst: true)
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
            swatch("auto", "跟随系统", [Theme.find("paper", isSystemDark: false), Theme.find("ink", isSystemDark: false)])
            swatch("mica", "云母", [Theme.find("mica", isSystemDark: false)]).help("背景透出一点窗口后面的颜色，深浅跟随系统。")
            ForEach(Theme.all) { t in swatch(t.id, t.name, [t]) }
        }
        head("按键音")
        chips([("", "关")] + SettingsView.keySounds.map { ($0, $0 == "Default" ? "默认" : $0) }, "keySound", "Default") { model.sounds.play($0, volume: model.volume("keyVolume", 60)) }
        volume("keyVolume", 60) { model.sounds.play(model.value("keySound", "Default"), volume: model.volume("keyVolume", 60)) }
        head("对错提示音")
        toggle("播放提示音", "hint", true)
        volume("hintVolume", 40) { model.sounds.play("_right", volume: model.volume("hintVolume", 40)) }
        head("发音")
        toggle("自动朗读单词", "say", true)
        chips([("us", "美音"), ("uk", "英音")], "accent", "us") { _ in model.sayAgain() }
        volume("sayVolume", 90) { model.sayAgain() }
        head("禅意环境音")
        chips(Model.ambients, "ambient", "") { model.sounds.ambient($0, volume: model.volume("ambientVolume", 40)) }
        volume("ambientVolume", 40) { model.sounds.ambient(model.value("ambient", ""), volume: model.volume("ambientVolume", 40)) }
    }

    @ViewBuilder private var practice: some View {
        head("练习")
        label("看不看得见单词")
        chips([("0", "跟打"), ("1", "默写"), ("2", "默写元音"), ("3", "默写辅音"), ("4", "听写")], "hide", "0") { if $0 != "0" && $0 != "4" { model.set("lastHide", $0) } }
        label("每个词打几遍，下一章生效")
        chips([("1", "1"), ("2", "2"), ("3", "3"), ("5", "5")], "repeat", "1")
        toggle("打错后整词重打", "restart", true)
        toggle("不区分大小写", "ignoreCase", true)
        toggle("打过的词排进每日复习", "plan", true)
        toggle("章内乱序，下一章生效", "shuffle", false)
        head("显示")
        chips([("mono", "等宽"), ("serif", "衬线"), ("sans", "无衬线")], "font", "mono")
        label("字号")
        chips([("80", "小"), ("100", "中"), ("125", "大"), ("150", "特大")], "size", "100")
        toggle("音标", "phonetic", true)
        toggle("释义", "trans", true)
        toggle("例句", "example", true)
    }

    @ViewBuilder private var about: some View {
        head("快捷键")
        ForEach([("偷看答案", "按住 Tab"), ("再听一遍", "⌘J"), ("默写开关", "⌘D"), ("听写开关", "⌘T"), ("每日复习", "⌘R"), ("收进生词本", "⌘S"), ("上一个、下一个词", "⌘← ⌘→"), ("禅意模式", "⌘↩"), ("词库", "⌘L"), ("返回", "Esc")], id: \.0) { k in
            HStack { Text(k.0); Spacer(); Text(k.1).foregroundColor(theme.sub) }.font(.system(size: 13))
        }
        head("关于")
        Text("轻敲 2.1。词库、例句和按键音来自开源项目 Qwerty Learner，带编号的例句来自 Tatoeba（CC BY 2.0 FR）。“菌译”词条选自 anicomplex/Junyi，限非商业使用。其余按 GPL-3.0 发布。只在下载单词发音时访问 dict.youdao.com。").font(.system(size: 12)).foregroundColor(theme.sub)
        Button("打开数据文件夹") { NSWorkspace.shared.open(model.store.folder) }.buttonStyle(.plain).font(.system(size: 13)).foregroundColor(theme.accent)
    }

    private func head(_ text: String, isFirst: Bool = false) -> some View { Text(text).font(.system(size: 14, weight: .semibold)).padding(.top, isFirst ? 0 : 18) }
    private func label(_ text: String) -> some View { Text(text).font(.system(size: 13)).foregroundColor(theme.sub) }

    private func chips(_ choices: [(String, String)], _ key: String, _ fallback: String, then: @escaping (String) -> Void = { _ in }) -> some View {
        Flow { ForEach(choices, id: \.0) { c in Chip(title: c.1, isOn: model.value(key, fallback) == c.0) { model.set(key, c.0); then(c.0) } } }
    }

    private func toggle(_ text: String, _ key: String, _ fallback: Bool) -> some View {
        Toggle(isOn: Binding(get: { model.value(key, fallback) }, set: { model.set(key, $0) })) { Text(text).font(.system(size: 13)).frame(maxWidth: .infinity, alignment: .leading) }.toggleStyle(.switch).controlSize(.small)
    }

    private func volume(_ key: String, _ fallback: Int, preview: @escaping () -> Void) -> some View { VolumeRow(key: key, fallback: fallback, preview: preview) }

    private func swatch(_ id: String, _ name: String, _ themes: [Theme]) -> some View {
        let isOn = model.value("theme", "auto") == id, shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        return Button { model.set("theme", id) } label: {
            VStack(spacing: 4) {
                HStack(spacing: 0) {
                    ForEach(themes) { t in Text("Aa").font(.system(size: 14, weight: .semibold)).foregroundColor(t.accent).frame(maxWidth: .infinity, maxHeight: .infinity).background(t.isGlass ? AnyShapeStyle(SettingsView.desktop) : AnyShapeStyle(t.bg)) }
                }.frame(height: 42).clipShape(shape).overlay(shape.strokeBorder(isOn ? theme.accent : theme.line, lineWidth: isOn ? 2 : 1))
                Text(name).font(.system(size: 11)).foregroundColor(isOn ? theme.accent : theme.sub)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

/// Keeps the value once the hand lets go, not for every step on the way.
private struct VolumeRow: View {
    @EnvironmentObject private var model: Model
    @Environment(\.theme) private var theme
    let key: String
    let fallback: Int
    let preview: () -> Void
    @State private var moving: Double?
    var body: some View {
        let shown = moving ?? Double(model.value(key, fallback))
        HStack(spacing: 8) {
            Image(systemName: "speaker.wave.2").font(.system(size: 12)).foregroundColor(theme.sub)
            Slider(value: Binding(get: { shown }, set: { moving = $0 }), in: 0...100) { isEditing in
                if !isEditing, let v = moving { model.set(key, Int(v)); moving = nil; preview() }
            }.controlSize(.small)
            Text("\(Int(shown))%").font(.system(size: 12).monospacedDigit()).foregroundColor(theme.sub).frame(width: 38, alignment: .trailing)
        }
    }
}
