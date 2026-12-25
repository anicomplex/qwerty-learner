import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    let model: Model = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Qingqiao")
        do { return Model(pack: try Pack(Resources.data("words.pack")), store: Store(base), sounds: Audio(folder: base.appendingPathComponent("发音"))) }
        catch { fatalError("words.pack: \(error)") }
    }()
    private var monitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] e in (self?.handle(e) ?? false) ? nil : e }
        model.onZen = { isZen in
            guard let w = NSApp.mainWindow ?? NSApp.windows.first(where: { $0.isVisible }) else { return }
            if w.styleMask.contains(.fullScreen) != isZen { w.toggleFullScreen(nil) }
        }
        // The green button and the menu bar also leave the full screen.
        _ = NotificationCenter.default.addObserver(forName: NSWindow.willExitFullScreenNotification, object: nil, queue: .main) { [model] _ in
            guard model.isZen else { return }
            let onZen = model.onZen
            model.onZen = { _ in }; model.toggleZen(); model.onZen = onZen
        }
        _ = NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [model] _ in model.peek(false) }
    }

    func applicationWillTerminate(_ notification: Notification) { model.save() }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    /// True when the key is used up. It comes here before the input method, so typing works with a Chinese one switched on.
    private func handle(_ e: NSEvent) -> Bool {
        let tab: UInt16 = 48, escape: UInt16 = 53, enter: [UInt16] = [36, 76], left: UInt16 = 123, right: UInt16 = 124
        if e.type == .keyUp { if e.keyCode == tab { model.peek(false) }; return false }
        // An open menu or panel keeps its keys.
        guard let window = e.window, window == NSApp.mainWindow, window.attachedSheet == nil else { return false }
        let flags = e.modifierFlags.intersection([.command, .control, .option])
        if e.keyCode == escape && flags.isEmpty {
            // While a word is being composed, Esc belongs to the input method.
            if let t = window.firstResponder as? NSTextView, t.hasMarkedText() { return false }
            return model.escape()
        }
        if model.isResultShown && model.page == nil && !model.isSettingsOpen {
            if enter.contains(e.keyCode) && flags.isEmpty { if !e.isARepeat { model.goOn() }; return true }
            return flags.isEmpty
        }
        if model.isCovered { return false }
        if flags == .command && (e.keyCode == left || e.keyCode == right) { model.move(e.keyCode == right ? 1 : -1); return true }
        if flags.contains(.command) || flags.contains(.control) { return false }
        if e.keyCode == tab { model.peek(true); return true }
        for c in e.characters ?? "" where !c.unicodeScalars.contains(where: { (0xf700...0xf8ff).contains($0.value) }) { model.type(c) }
        NSCursor.setHiddenUntilMouseMoves(true)
        return true
    }
}

@main struct QingqiaoApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("轻敲", id: "main") { RootView().environmentObject(delegate.model) }
            .defaultSize(width: 1000, height: 680)
            #if TB_C
            .windowToolbarStyle(.unified(showsTitle: true))
            #else
            .windowToolbarStyle(.unified(showsTitle: false))
            #endif
            .commands { Menus(model: delegate.model) }
    }
}

struct Menus: Commands {
    @ObservedObject var model: Model
    var body: some Commands {
        CommandGroup(replacing: .appSettings) { Button("设置…") { model.isSettingsOpen.toggle() }.keyboardShortcut(",") }
        CommandGroup(replacing: .help) {}
        CommandMenu("练习") {
            Button("词库") { model.show(.gallery) }.keyboardShortcut("l")
            Button("错题、生词和统计") { model.show(.notes) }.keyboardShortcut("b")
            Divider()
            Button("再听一遍") { model.sayAgain() }.keyboardShortcut("j")
            Button(model.hiding == .none ? "开始默写" : "结束默写") { model.toggleDictation() }.keyboardShortcut("d")
            Button(model.isStarred ? "移出生词本" : "收进生词本") { model.toggleStar() }.keyboardShortcut("s")
            Divider()
            Button(model.isZen ? "离开禅意模式" : "禅意模式") { model.toggleZen() }.keyboardShortcut(.return)
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var model: Model
    @Environment(\.colorScheme) private var scheme

    private var theme: Theme { Theme.find(model.value("theme", "auto"), isSystemDark: scheme == .dark) }

    /// Buttons, sliders and the title bar follow the theme too.
    private func applyAppearance() {
        let id = model.value("theme", "auto")
        NSApp.appearance = id == "auto" ? nil : NSAppearance(named: Theme.find(id, isSystemDark: false).isDark ? .darkAqua : .aqua)
    }

    var body: some View {
        let theme = self.theme
        ZStack {
            theme.bg.ignoresSafeArea()
            if model.isZen { ZenBackground().transition(.opacity) }
            PracticeView()
            if model.isZen { ZenBar() }
            if model.isResultShown { ResultView().transition(.opacity) }
            if model.page == .gallery { GalleryView().transition(.opacity) }
            if model.page == .notes { NotesView().transition(.opacity) }
            if model.isSettingsOpen {
                Color.black.opacity(theme.isDark ? 0.4 : 0.16).ignoresSafeArea().onTapGesture { model.isSettingsOpen = false }
                HStack(spacing: 0) { Spacer(); SettingsView().padding(.top, 1).frame(width: 370) }.transition(.move(edge: .trailing))
            }
        }
        .animation(.easeOut(duration: 0.18), value: model.page)
        .animation(.easeOut(duration: 0.18), value: model.isSettingsOpen)
        .animation(.easeOut(duration: 0.18), value: model.isResultShown)
        .animation(.easeOut(duration: 0.6), value: model.isZen)
        .environment(\.theme, theme)
        .frame(minWidth: 760, minHeight: 500)
        #if TB_C
        .navigationTitle("")
        #endif
        .toolbar { tools }
        .toolbar(model.isZen ? .hidden : .automatic, for: .windowToolbar)
        .toolbarBackground(.hidden, for: .windowToolbar)
        .onAppear(perform: applyAppearance)
        .onChange(of: model.value("theme", "auto")) { _ in applyAppearance() }
    }

    @ToolbarContentBuilder private var tools: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            if model.page != nil {
                Button { model.page = nil } label: { Label("返回", systemImage: "chevron.left") }.help("返回  Esc")
            } else {
                Button { model.show(.gallery) } label: {
                    HStack(spacing: 6) { Text(model.title).fontWeight(.semibold); Text(model.subtitle).foregroundColor(.secondary); Image(systemName: "chevron.down").imageScale(.small) }.lineLimit(1).padding(.horizontal, 6)
                }.help("换词库或章节  ⌘L")
            }
        }
        #if TB_A
        ToolbarItem(placement: .automatic) { Spacer() }
        #elseif TB_B
        if #available(macOS 26.0, *) { ToolbarSpacer(.flexible) }
        #endif
        ToolbarItemGroup(placement: .primaryAction) {
            if model.page == nil && !model.isArticle && !model.isResultShown {
                Button(action: model.toggleDictation) { Label("默写", systemImage: model.hiding == .none ? "eye" : "eye.slash") }.help("默写  ⌘D")
                Button(action: model.toggleStar) { Label("生词", systemImage: model.isStarred ? "star.fill" : "star") }.help("收进生词本  ⌘S")
            }
            if model.page == nil {
                Button { model.show(.notes) } label: { Label("记录", systemImage: "book.closed") }.help("错题、生词和统计  ⌘B")
                Button { model.isSettingsOpen.toggle() } label: { Label("设置", systemImage: "slider.horizontal.3") }.help("主题、声音和设置  ⌘,")
                Button(action: model.toggleZen) { Label("禅意", systemImage: "leaf") }.help("禅意模式  ⌘↩")
            }
        }
    }
}
