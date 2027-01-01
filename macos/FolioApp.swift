import Cocoa
import Foundation
import WebKit

@main
final class FolioAppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var window: NSWindow?
    private var webController: WebViewController?
    private var bridge: BridgeHandler?
    private var pendingOpenURLs: [URL] = []

    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let delegate = FolioAppDelegate()
        app.delegate = delegate
        app.run()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        if let bridge {
            bridge.openExternalFiles(urls)
        } else {
            pendingOpenURLs.append(contentsOf: urls)
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupMainMenu()

        guard let appRootURL = resolveAppRootURL() else {
            let alert = NSAlert()
            alert.messageText = "无法启动知页 Folio"
            alert.informativeText = "未找到前端资源目录（Resources/app）。请重新运行 ./build.sh 构建应用。"
            alert.runModal()
            NSApp.terminate(nil)
            return
        }

        let cliFile = CommandLine.arguments.dropFirst().first { !$0.hasPrefix("-") }
        let initialPath = pendingOpenURLs.first?.path ?? cliFile

        let bridge = BridgeHandler(initialPath: initialPath, resourcesURL: Bundle.main.resourceURL)
        self.bridge = bridge

        let dataStore: WKWebsiteDataStore?
        if let customDataDir = ProcessInfo.processInfo.environment["FOLIO_DATA_DIR"], !customDataDir.isEmpty {
            dataStore = WKWebsiteDataStore.nonPersistent()
        } else {
            dataStore = nil
        }

        let controller = WebViewController(
            appRootURL: appRootURL,
            bridge: bridge,
            websiteDataStore: dataStore
        )
        self.webController = controller

        let frame = initialWindowFrame()
        let window = NSWindow(
            contentRect: frame,
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "知页 Folio"
        window.minSize = NSSize(width: 850, height: 580)
        window.backgroundColor = NSColor(red: 0.129, green: 0.129, blue: 0.129, alpha: 1.0)
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = controller.webView
        window.appearance = NSAppearance(named: .darkAqua)
        self.window = window

        bridge.hostWindow = window
        bridge.onAppearanceChange = { [weak window] dark in
            window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        }

        controller.loadApp()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationWillTerminate(_ notification: Notification) {
        bridge?.cancelAllPending()
        webController?.teardown()
        bridge?.closeStore()
    }

    func windowWillClose(_ notification: Notification) {
        bridge?.cancelAllPending()
    }

    @objc private func openDocumentMenuAction(_ sender: Any?) {
        bridge?.triggerPickFromMenu()
    }

    private func resolveAppRootURL() -> URL? {
        if let res = Bundle.main.resourceURL?.appendingPathComponent("app"),
           FileManager.default.fileExists(atPath: res.appendingPathComponent("index.html").path)
        {
            return res
        }
        let fallback = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("dist/知页 Folio.app/Contents/Resources/app")
        if FileManager.default.fileExists(atPath: fallback.appendingPathComponent("index.html").path) {
            return fallback
        }
        return nil
    }

    private func initialWindowFrame() -> NSRect {
        guard let visible = NSScreen.main?.visibleFrame else {
            return NSRect(x: 120, y: 100, width: 1280, height: 820)
        }
        if visible.width <= 1540 || visible.height < 900 {
            return visible
        }
        let w = floor(visible.width * 0.88)
        let h = floor(visible.height * 0.90)
        let x = visible.origin.x + floor((visible.width - w) / 2.0)
        let y = visible.origin.y + floor((visible.height - h) / 2.0)
        return NSRect(x: x, y: y, width: w, height: h)
    }

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        // Application menu
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "关于 知页 Folio", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "隐藏 知页 Folio", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = appMenu.addItem(withTitle: "隐藏其他", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(withTitle: "全部显示", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "退出 知页 Folio", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)

        // File menu
        let fileItem = NSMenuItem()
        let fileMenu = NSMenu(title: "文件")
        let openItem = fileMenu.addItem(withTitle: "打开 PDF…", action: #selector(openDocumentMenuAction(_:)), keyEquivalent: "o")
        openItem.target = self
        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        fileItem.submenu = fileMenu
        mainMenu.addItem(fileItem)

        // Edit menu (required for Cmd+C/V/X/A/Z in WKWebView inputs and textareas)
        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = editMenu.addItem(withTitle: "重做", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu
        mainMenu.addItem(editItem)

        // Window menu
        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "窗口")
        windowMenu.addItem(withTitle: "最小化", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "缩放", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        windowMenu.addItem(.separator())
        windowMenu.addItem(withTitle: "前置全部窗口", action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")
        windowItem.submenu = windowMenu
        mainMenu.addItem(windowItem)

        NSApp.mainMenu = mainMenu
        NSApp.windowsMenu = windowMenu
    }
}
