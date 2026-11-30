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

    private func setupMainMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        main.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About GlobalEQ", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide GlobalEQ", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit GlobalEQ", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu

        let editItem = NSMenuItem()
        main.addItem(editItem)
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit

        let winItem = NSMenuItem()
        main.addItem(winItem)
        let win = NSMenu(title: "Window")
        win.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        win.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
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
        menu.addItem(withTitle: "Open Equalizer", action: #selector(showEQ), keyEquivalent: "").target = self
        menu.addItem(withTitle: "App Volume…", action: #selector(showMixer), keyEquivalent: "").target = self
        let toggle = menu.addItem(withTitle: "Enable Equalizer", action: #selector(toggleEQ), keyEquivalent: "")
        toggle.target = self
        toggle.state = model.enabled ? .on : .off
        menu.addItem(.separator())

        let presetItem = menu.addItem(withTitle: "Preset: \(model.presetName)", action: nil, keyEquivalent: "")
        let sub = NSMenu()
        for p in BuiltInPresets.all + model.customPresets {
            let i = sub.addItem(withTitle: p.name, action: #selector(applyPreset(_:)), keyEquivalent: "")
            i.target = self
            i.representedObject = p.name
            i.state = p.name == model.presetName ? .on : .off
        }
        presetItem.submenu = sub
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit GlobalEQ", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    }

    @objc private func toggleEQ() { model.enabled.toggle() }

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
