//
//  AppDelegate.swift
//  Stats
//
//  Created by Serhiy Mytrovtsiy on 28.05.2019.
//  Copyright © 2019 Serhiy Mytrovtsiy. All rights reserved.
//

import Cocoa

import Kit
import UserNotifications

import CPU
import RAM
import Disk
import Net
import Battery
import Sensors
import GPU
import Bluetooth
import Clock

var modules: [Module] = [
    CPU(),
    GPU(),
    RAM(),
    Disk(),
    Sensors(),
    Network(),
    Battery(),
    Bluetooth(),
    Clock()
]

@main
class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    internal var settingsWindow: SettingsWindow?
    internal var setupWindow: SetupWindow?
    
    internal var menuBarItem: NSStatusItem? = nil
    internal var combinedView: CombinedView = CombinedView()
    internal var modulesMounted: Bool = false
    
    
    internal var clickInNotification: Bool = false
    
    internal var pauseState: Bool {
        Store.shared.bool(key: "pause", defaultValue: false)
    }
    
    private var startTS: Date?
    private var launchStart: Date?
    private var popupHotKeys: PopupHotKeys?
    
    static func main() {
        let launchStart = Date()
        let app = NSApplication.shared
        if let i = CommandLine.arguments.firstIndex(of: "--snapshot"), CommandLine.arguments.indices.contains(i + 1) {
            Snapshot.run(folder: CommandLine.arguments[i + 1], dark: !CommandLine.arguments.contains("--light"))
        }
        let delegate = AppDelegate()
        delegate.launchStart = launchStart
        app.delegate = delegate
        app.run()
    }
    
    func applicationDidFinishLaunching(_ aNotification: Notification) {
        let startingPoint = self.launchStart ?? Date()
        
        self.suppressStatusBarTilingConstraintUpdates()
        self.parseArguments()
        self.parseVersion()
        self.setup {
            modules.reversed().forEach{ $0.mount() }
            self.modulesMounted = true
            self.popupHotKeys = PopupHotKeys(modules: modules)
            self.showSettingsIfNoActiveWidgets()
        }
        self.defaultValues()
        self.icon()
        
        NotificationCenter.default.addObserver(self, selector: #selector(self.listenForAppPause), name: .pause, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(self.handleToggleSettings), name: .toggleSettings, object: nil)
        
        info("Stats started in \((startingPoint.timeIntervalSinceNow * -1).rounded(toPlaces: 4)) seconds")
        self.startTS = Date()
    }
    
    func applicationWillTerminate(_ aNotification: Notification) {
        self.popupHotKeys = nil
        modules.forEach{ $0.terminate() }
        DB.shared.flush()
    }
    
    func applicationDidUpdate(_ notification: Notification) {
        self.updateDockIcon()
    }
    
    internal func updateDockIcon() {
        let showDockIcon = Store.shared.bool(key: "dockIcon", defaultValue: false) && NSApp.windows.contains {
            $0.isMiniaturized || ($0.isVisible && $0.canBecomeMain)
        }
        let policy: NSApplication.ActivationPolicy = showDockIcon ? .regular : .accessory
        if NSApp.activationPolicy() != policy {
            NSApp.setActivationPolicy(policy)
        }
    }
    
    deinit {
        NotificationCenter.default.removeObserver(self)
    }
    
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if self.clickInNotification {
            self.clickInNotification = false
            return true
        }
        guard let startTS = self.startTS, Date().timeIntervalSince(startTS) > 2 else { return false }
        
        let window = self.ensureSettingsWindow()
        if flag {
            window.makeKeyAndOrderFront(self)
        } else {
            window.setIsVisible(true)
        }
        
        return true
    }
    
    @objc private func handleToggleSettings(_ notification: Notification) {
        let module = notification.userInfo?["module"] as? String
        self.ensureSettingsWindow().open(module: module)
    }
    
    private func showSettingsIfNoActiveWidgets() {
        if self.pauseState { return }
        if Store.shared.bool(key: "CombinedModules", defaultValue: false), CombinedModulesWidget.current != .widgets { return }
        let hasActive = modules.contains(where: { $0.enabled != false && $0.available != false && $0.menuBar.widgets.contains(where: { $0.isActive }) })
        if hasActive { return }
        self.ensureSettingsWindow().setIsVisible(true)
    }
    
    internal func ensureSettingsWindow() -> SettingsWindow {
        if let w = self.settingsWindow { return w }
        let w = SettingsWindow()
        w.onClose = { [weak self] in
            self?.settingsWindow = nil
        }
        self.settingsWindow = w
        return w
    }
    
    internal func ensureSetupWindow() -> SetupWindow {
        if let w = self.setupWindow { return w }
        let w = SetupWindow()
        w.onClose = { [weak self] in self?.setupWindow = nil }
        self.setupWindow = w
        return w
    }
    
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        self.clickInNotification = true
        
        completionHandler()
    }
}

/// `Acto --snapshot <folder>` saves a picture of every enabled panel and exits. No window, no menu bar item.
private enum Snapshot {
    static func lists(in view: NSView) -> [NSView] {
        ((view as? NSScrollView)?.documentView.map { [$0] } ?? []) + view.subviews.flatMap { lists(in: $0) }
    }
    
    static func run(folder: String, dark: Bool) -> Never {
        NSApp.setActivationPolicy(.prohibited)
        NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        modules.forEach { $0.prepareSnapshot() }
        RunLoop.main.run(until: Date().addingTimeInterval(12))
        let settings = SettingsWindow()
        var images = modules.compactMap { module in module.snapshot().map { (module.name, $0) } }
        for page in ["Dashboard", "Settings"] {
            NotificationCenter.default.post(name: .openModuleSettings, object: nil, userInfo: ["module": page])
            guard let view = settings.contentView else { continue }
            view.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.5))
            // Long pages scroll, so take the whole list instead of the visible part.
            if let list = Snapshot.lists(in: view).filter({ !$0.isHiddenOrHasHiddenAncestor }).max(by: { $0.bounds.width < $1.bounds.width }),
               let bitmap = list.bitmapImageRepForCachingDisplay(in: list.bounds) {
                list.cacheDisplay(in: list.bounds, to: bitmap)
                let image = NSImage(size: list.bounds.size)
                image.addRepresentation(bitmap)
                images.append((page, image))
            }
        }
        if let view = settings.contentView {
            // The sidebar, the narrowest list, draws nothing until it is on screen.
            if let list = Snapshot.lists(in: view).filter({ $0.bounds.width > 0 }).min(by: { $0.bounds.width < $1.bounds.width }),
               let bitmap = list.bitmapImageRepForCachingDisplay(in: list.bounds) {
                list.cacheDisplay(in: list.bounds, to: bitmap)
                let image = NSImage(size: list.bounds.size)
                image.addRepresentation(bitmap)
                images.append(("Sidebar", image))
            }
        }
        for (name, image) in images {
            let canvas = NSImage(size: image.size, flipped: false) { rect in
                NSApp.effectiveAppearance.performAsCurrentDrawingAppearance {
                    NSColor.windowBackgroundColor.setFill()
                    rect.fill()
                }
                image.draw(in: rect)
                return true
            }
            guard let data = canvas.tiffRepresentation, let bitmap = NSBitmapImageRep(data: data),
                  let png = bitmap.representation(using: .png, properties: [:]) else { continue }
            try? png.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(name).png"))
        }
        exit(0)
    }
}
