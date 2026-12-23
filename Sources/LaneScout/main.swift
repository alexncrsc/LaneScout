import AppKit
import ServiceManagement
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let model = AppModel()
    private var panel: ScoutPanel!
    private var status: NSStatusItem!
    private var settings: NSWindow?
    private var loginItem: NSMenuItem!

    func applicationDidFinishLaunching(_ notification: Notification) {
        panel = ScoutPanel(rootView: ScoutView(model: model,
            openSettings: { [weak self] in self?.showSettings() },
            close: { [weak self] in self?.panel.orderOut(nil) }))
        model.onVisibility = { [weak self] visible in
            if visible { self?.panel.orderFrontRegardless() } else { self?.panel.orderOut(nil) }
        }
        buildMenus()

        let args = CommandLine.arguments
        enableLoginOnce()
        if args.contains("--demo") || args.contains("--demo-all") {
            model.startDemo(laneless: args.contains("--demo-all"))
        } else if !model.hasKey {
            showSettings()
        }
        if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count { snapshot(to: args[i + 1]) }
        Task { await model.run() }
    }

    private func buildMenus() {
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status.button?.image = NSImage(systemSymbolName: "scope", accessibilityDescription: "LaneScout")
        let menu = NSMenu()
        menu.addItem(item("Show window", #selector(showPanel)))
        menu.addItem(item("Move window to top", #selector(moveToTop)))
        loginItem = item("Start at login", #selector(toggleLogin))
        menu.addItem(loginItem)
        menu.delegate = self
        menu.addItem(item("Turn demo on or off", #selector(toggleDemo)))
        menu.addItem(item("Settings…", #selector(showSettings), ","))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit LaneScout", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        status.menu = menu

        // Necesar pentru Cmd+V în câmpul cheii.
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let main = NSMenu()
        main.addItem(NSMenuItem())
        let holder = NSMenuItem()
        holder.submenu = edit
        main.addItem(holder)
        NSApp.mainMenu = main
    }

    private func item(_ title: String, _ action: Selector, _ key: String = "") -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        i.target = self
        return i
    }

    @objc private func showPanel() { if model.lineup != nil { panel.orderFrontRegardless() } else { NSSound.beep() } }
    @objc private func moveToTop() { panel.moveToTop() }

    // MARK: Pornire automată

    /// Activată o singură dată, doar pentru copia instalată; apoi decide utilizatorul din meniu.
    private func enableLoginOnce() {
        let done = "loginItemConfigured"
        guard Bundle.main.bundlePath.hasPrefix("/Applications/"),
              !UserDefaults.standard.bool(forKey: done) else { return }
        do {
            try SMAppService.mainApp.register()
            UserDefaults.standard.set(true, forKey: done)
        } catch { NSLog("LaneScout login item: \(error.localizedDescription)") }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }

    @objc private func toggleLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled { try service.unregister() } else { try service.register() }
        } catch { NSLog("LaneScout login item: \(error.localizedDescription)") }
        if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
    }

    @objc private func toggleDemo() { model.toggleDemo() }

    @objc private func showSettings() {
        if settings == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(model: model)))
            w.title = "LaneScout Settings"
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.center()
            settings = w
        }
        NSApp.activate()
        settings?.makeKeyAndOrderFront(nil)
    }

    /// Pentru verificare: salvează doar propria fereastră ca PNG, apoi închide aplicația.
    private func snapshot(to path: String) {
        Task {
            let args = CommandLine.arguments
            let delay = args.firstIndex(of: "--delay").flatMap { $0 + 1 < args.count ? Double(args[$0 + 1]) : nil }
            try? await Task.sleep(for: .seconds(delay ?? 6))
            print("visible=\(panel.isVisible) frame=\(panel.frame) screen=\(NSScreen.main?.visibleFrame ?? .zero) login=\(SMAppService.mainApp.status.rawValue)")
            if CommandLine.arguments.contains("--expand") {
                model.expand()
                try? await Task.sleep(for: .seconds(6))
            }
            if args.contains("--settings") { showSettings(); try? await Task.sleep(for: .seconds(1)) }
            let window: NSWindow = args.contains("--settings") ? settings ?? panel : panel
            if let view = window.contentView, window.isVisible,
               let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                view.cacheDisplay(in: view.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            }
            NSApp.terminate(nil)
        }
    }
}

// Salvează cheia citită din stdin: `LaneScout --set-key < fisier`
if CommandLine.arguments.contains("--set-key") {
    let key = (readLine() ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    let saved = !key.isEmpty && KeychainStore.save(key)
    print(saved ? "Key saved." : "Couldn't save the key.")
    exit(saved ? 0 : 1)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
