import AppKit
import Combine
import SwiftUI

/// Plain AppKit lifecycle: main window + menu bar item, fully under our control.
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    static private(set) var shared: AppDelegate!
    private(set) var model: EQModel!
    private var window: NSWindow?
    private var statusItem: NSStatusItem?
    private var cancellables = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppDelegate.shared = self
        NSApp.setActivationPolicy(.regular)
        model = EQModel()
        setupMainMenu()
        setupStatusItem()
        showMainWindow()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showMainWindow()
        return false
    }

    /// Keep processing audio in the background after the window is closed.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    // MARK: Window

    @objc func showMainWindow() { showMainWindow(tab: nil) }
    @objc func showEQ() { showMainWindow(tab: 0) }
    @objc func showMixer() { showMainWindow(tab: 1) }

    func showMainWindow(tab: Int?) {
        if let tab { UserDefaults.standard.set(tab, forKey: "selectedTab") }
        if window == nil {
            let host = NSHostingController(rootView: ContentView().environmentObject(model))
            host.sizingOptions = [.preferredContentSize]
            let w = NSWindow(contentViewController: host)
            w.title = "GlobalEQ"
            w.styleMask = [.titled, .closable, .miniaturizable]
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: Menus

    /// Called when the UI language changes: menus are rebuilt with the new strings.
    func languageDidChange() {
        setupMainMenu()
    }

    private func setupMainMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        main.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: T("About GlobalEQ"), action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: T("Hide GlobalEQ"), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: T("Quit GlobalEQ"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu

        let editItem = NSMenuItem()
        main.addItem(editItem)
        let edit = NSMenu(title: T("Edit"))
        edit.addItem(withTitle: T("Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: T("Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: T("Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: T("Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit

        let winItem = NSMenuItem()
        main.addItem(winItem)
        let win = NSMenu(title: T("Window"))
        win.addItem(withTitle: T("Close"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        win.addItem(withTitle: T("Minimize"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        winItem.submenu = win
        NSApp.mainMenu = main
    }

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item
        model.$enabled
            .receive(on: RunLoop.main)
            .sink { [weak self] on in
                self?.statusItem?.button?.image = NSImage(systemSymbolName: on ? "slider.vertical.3" : "speaker.wave.2",
                                                          accessibilityDescription: "GlobalEQ")
            }
            .store(in: &cancellables)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.addItem(withTitle: T("Open Equalizer"), action: #selector(showEQ), keyEquivalent: "").target = self
        menu.addItem(withTitle: T("App Volume…"), action: #selector(showMixer), keyEquivalent: "").target = self
        let toggle = menu.addItem(withTitle: T("Enable Equalizer"), action: #selector(toggleEQ), keyEquivalent: "")
        toggle.target = self
        toggle.state = model.enabled ? .on : .off
        menu.addItem(.separator())

        let presetItem = menu.addItem(withTitle: T("Preset: %@", model.presetDisplayName), action: nil, keyEquivalent: "")
        let sub = NSMenu()
        for p in BuiltInPresets.all + model.customPresets {
            let isCustom = model.customPresets.contains(p)
            let i = sub.addItem(withTitle: isCustom ? p.name : T(p.name), action: #selector(applyPreset(_:)), keyEquivalent: "")
            i.target = self
            i.representedObject = p.name
            i.state = p.name == model.presetName ? .on : .off
        }
        presetItem.submenu = sub

        let langItem = menu.addItem(withTitle: T("Language"), action: nil, keyEquivalent: "")
        let langMenu = NSMenu()
        for lang in AppLanguage.allCases {
            let i = langMenu.addItem(withTitle: lang.displayName, action: #selector(setLanguage(_:)), keyEquivalent: "")
            i.target = self
            i.representedObject = lang.rawValue
            i.state = L10n.language == lang ? .on : .off
        }
        langItem.submenu = langMenu
        menu.addItem(.separator())
        menu.addItem(withTitle: T("Quit GlobalEQ"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    }

    @objc private func toggleEQ() { model.enabled.toggle() }

    @objc private func setLanguage(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let lang = AppLanguage(rawValue: raw) else { return }
        L10n.language = lang
        languageDidChange()
    }

    @objc private func applyPreset(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String,
              let p = (BuiltInPresets.all + model.customPresets).first(where: { $0.name == name }) else { return }
        model.apply(p)
    }
}

@main
enum GlobalEQMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
