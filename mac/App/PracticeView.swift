import SwiftUI

struct PracticeView: View {
    @EnvironmentObject private var model: Model
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            if let word = model.session.current { WordView(word: word).padding(.horizontal, 48) }
            Spacer(minLength: 0)
            if !model.isZen {
                Text(model.hintText == "" ? " " : model.hintText).font(.system(size: 13)).foregroundColor(theme.sub)
                StatusView().padding(.top, 34).padding(.bottom, 30)
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct WordView: View {
    @EnvironmentObject private var model: Model
    @Environment(\.theme) private var theme
    let word: Word

    private var isLong: Bool { model.isArticle || word.name.count > 42 }
    private var size: CGFloat { (isLong ? 28 : word.name.count > 24 ? 40 : 60) * CGFloat(model.value("size", 100)) / 100 }
    private var design: Font.Design {
        switch model.value("font", "mono") { case "serif": return .serif; case "sans": return .default; default: return .monospaced }
    }

    /// Neighbours that look the same share one run, which keeps long lines quick to lay out.
    private var letters: AttributedString {
        enum Look { case typed, open, faint, wrong, next }
        func look(_ i: Int, _ c: Character) -> Look {
            let position = model.session.position
            if model.isWrong && (i == position || model.session.restartWord && i < position) { return .wrong }
            if i < position { return .typed }
            if model.isArticle { return i == position ? .next : .faint }
            return c == " " ? .faint : .open
        }
        var result = AttributedString(), run = "", current = Look.open
        func close() {
            if run.isEmpty { return }
            var part = AttributedString(run)
            switch current {
            case .typed: part.foregroundColor = model.isArticle ? theme.text : theme.accent
            case .open: part.foregroundColor = theme.text
            case .faint: part.foregroundColor = theme.sub
            case .wrong: part.foregroundColor = theme.wrong
            case .next: part.foregroundColor = theme.sub; part.backgroundColor = theme.accent.opacity(0.22)
            }
            result += part; run = ""
        }
        for (i, c) in model.session.letters.enumerated() {
            let l = look(i, c)
            if l != current { close(); current = l }
            if i >= model.session.position && !model.isPeeking && model.hiding.hides(c) { run += "_" }
            else if c == " " && !model.isArticle { run += "·" }
            else { run.append(c) }
        }
        close()
        return result
    }

    /// The word stands out in its sentence. In dictation it is left out, or the sentence would give it away.
    private var example: AttributedString {
        let s = word.exampleEn, form = word.exampleForm == "" ? word.name : word.exampleForm
        guard let r = s.range(of: form, options: .caseInsensitive) else { return AttributedString(model.isExampleHidden ? "" : s) }
        var middle = AttributedString(model.isExampleHidden ? String(repeating: "_", count: form.count) : String(s[r]))
        middle.font = Font.system(size: 15, weight: .semibold)
        return AttributedString(String(s[..<r.lowerBound])) + middle + AttributedString(String(s[r.upperBound...]))
    }

    var body: some View {
        VStack(spacing: 0) {
            Text(letters)
                .font(.system(size: size, design: design))
                .lineSpacing(size * 0.25)
                .multilineTextAlignment(isLong ? .leading : .center)
                .fixedSize(horizontal: false, vertical: true)
                .modifier(Shake(animatableData: CGFloat(model.shakes)))
                .animation(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : .linear(duration: 0.2), value: model.shakes)
                .accessibilityLabel(Text(model.hiding == .none ? word.name : model.isListening ? "听写" : "默写"))
            if !model.isArticle && !model.isZen {
                Button(action: model.sayAgain) {
                    HStack(spacing: 8) {
                        if model.value("phonetic", true) && !model.isSecret && model.phonetic != "" { Text(model.phonetic).font(.system(size: 16)) }
                        Image(systemName: "speaker.wave.2").font(.system(size: 13))
                    }.foregroundColor(theme.sub).padding(8).contentShape(Rectangle())
                }.buttonStyle(.plain).help("再听一遍  ⌘J").padding(.top, 8)
            }
            if model.isTransShown {
                Text(word.trans.joined(separator: word.trans.count > 3 ? "　" : "\n"))
                    .font(.system(size: model.isArticle ? 16 : 19)).lineSpacing(6).foregroundColor(theme.text).multilineTextAlignment(.center).padding(.top, model.isArticle || model.isZen ? 20 : 10)
                    .opacity(model.isSecret ? 0 : 1).accessibilityHidden(model.isSecret)
            }
            if word.exampleEn != "" && !model.isZen && model.value("example", true) {
                VStack(spacing: 6) {
                    Text(example).font(.system(size: 15)).foregroundColor(theme.text)
                    Text(word.exampleZh + (word.exampleSource == "" ? "" : "　Tatoeba #" + word.exampleSource)).font(.system(size: 13)).foregroundColor(theme.sub)
                }.multilineTextAlignment(.center).padding(.top, 26).opacity(model.isSecret ? 0 : 1).accessibilityHidden(model.isSecret)
            }
        }.frame(maxWidth: 860)
    }
}

private struct Shake: GeometryEffect {
    var animatableData: CGFloat
    func effectValue(size: CGSize) -> ProjectionTransform {
        let t = animatableData - animatableData.rounded(.down)
        return ProjectionTransform(CGAffineTransform(translationX: 6 * (1 - t) * sin(t * .pi * 4), y: 0))
    }
}

private struct StatusView: View {
    @EnvironmentObject private var model: Model
    @Environment(\.theme) private var theme

    var body: some View {
        let s = model.session, total = max(1, s.words.count), seconds = s.activeMs / 1000
        VStack(spacing: 12) {
            ZStack(alignment: .leading) {
                Capsule().fill(theme.line)
                Capsule().fill(theme.accent).frame(width: 280 * CGFloat(min(s.index, total)) / CGFloat(total))
            }.frame(width: 280, height: 3)
            HStack(spacing: 26) {
                Text("\(min(s.index + 1, total)) / \(total)")
                Text("\(Int(s.wpm.rounded())) WPM")
                Text("\(Int(s.accuracy * 100))%")
                Text(String(format: "%02d:%02d", seconds / 60, seconds % 60))
            }.font(.system(size: 13).monospacedDigit()).foregroundColor(theme.sub)
        }
    }
}

struct ResultView: View {
    @EnvironmentObject private var model: Model
    @Environment(\.theme) private var theme

    private func number(_ value: String, _ name: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.system(size: 30, weight: .semibold, design: .rounded)).foregroundColor(theme.accent)
            Text(name).font(.system(size: 12)).foregroundColor(theme.sub)
        }.frame(width: 130)
    }

    var body: some View {
        let s = model.session, seconds = s.activeMs / 1000
        VStack(spacing: 0) {
            Text(model.isArticle ? "打完了" : model.isReview && !model.hasNext ? "今天的复习做完了" : model.missed.isEmpty ? "全对" : "完成").font(.system(size: 34, weight: .semibold)).foregroundColor(theme.text)
            Text(model.title + "  " + model.subtitle).font(.system(size: 14)).foregroundColor(theme.sub).padding(.top, 6)
            HStack(spacing: 0) {
                number("\(Int(s.wpm.rounded()))", "WPM"); number("\(Int(s.accuracy * 100))%", "正确率"); number(String(format: "%d:%02d", seconds / 60, seconds % 60), "用时")
            }.padding(.top, 28)
            if !model.isArticle && !model.missed.isEmpty {
                Text("打错过，已记入错题本").font(.system(size: 12)).foregroundColor(theme.sub).padding(.top, 30)
                Text(model.missed.joined(separator: "　")).font(.system(size: 16)).foregroundColor(theme.text).multilineTextAlignment(.center).padding(.top, 8)
            }
            HStack(spacing: 18) {
                if !model.isReview { Button("再来一遍") { model.again() }.buttonStyle(.plain).foregroundColor(theme.text) }
                if !model.isArticle && model.hiding == .none {
                    Button("默写一遍") { model.again(.all) }.buttonStyle(.plain).foregroundColor(theme.text)
                    Button("听写一遍") { model.again(.listen) }.buttonStyle(.plain).foregroundColor(theme.text)
                }
                Button(model.hasNext ? "继续  ↩" : model.isReview ? "回到词库练习  ↩" : "选词库  ↩") { model.goOn() }.buttonStyle(MainButton())
            }.font(.system(size: 14)).padding(.top, 36)
        }.padding(24).frame(maxWidth: 640).frame(maxWidth: .infinity, maxHeight: .infinity).background(theme.back)
    }
}

/// The soft light behind the zen mode, which breathes, and the bar that the mouse brings up.
struct ZenBackground: View {
    @Environment(\.theme) private var theme
    @State private var isWide = false
    var body: some View {
        GeometryReader { g in
            RadialGradient(colors: [theme.bg2, theme.bg], center: .init(x: 0.5, y: 0.42), startRadius: 0, endRadius: max(g.size.width, g.size.height) * 0.6)
                .scaleEffect(isWide ? 1.5 : 1.0)
        }
        .clipped().ignoresSafeArea()
        .onAppear {
            if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { return }
            withAnimation(.easeInOut(duration: 7).repeatForever(autoreverses: true)) { isWide = true }
        }
    }
}

struct ZenBar: View {
    @EnvironmentObject private var model: Model
    @Environment(\.theme) private var theme
    @State private var isShown = true
    @State private var hiding: DispatchWorkItem?

    private func show() {
        isShown = true; hiding?.cancel()
        let item = DispatchWorkItem { isShown = false }
        hiding = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: item)
    }

    var body: some View {
        VStack {
            Spacer()
            HStack(spacing: 6) {
                ForEach(Model.ambients, id: \.0) { a in
                    Chip(title: a.1, isOn: model.value("ambient", "") == a.0) { model.set("ambient", a.0); model.sounds.ambient(a.0, volume: model.volume("ambientVolume", 40)) }
                }
                Text("Esc 退出").font(.system(size: 13)).foregroundColor(theme.sub).padding(.leading, 10)
            }.padding(.bottom, 28).opacity(isShown ? 1 : 0).allowsHitTesting(isShown).animation(.easeOut(duration: 0.3), value: isShown)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
        .onContinuousHover { phase in if case .active = phase { show() } }
        .onAppear(perform: show).onDisappear { hiding?.cancel() }
    }
}
