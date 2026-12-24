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
import Remote

let updater = Updater(github: "exelban/stats", url: "https://api.mac-stats.com/release/latest")
var modules: [Module] = [
    CPU(),
    GPU(),
    RAM(),
    Disk(),
    Sensors(),
    Network(),
    Battery(),
    Bluetooth(),
    Clock(),
    Remote()
]

@main
class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    internal var settingsWindow: SettingsWindow?
    internal var updateWindow: UpdateWindow?
    internal var setupWindow: SetupWindow?
    internal var supportWindow: SupportWindow?
    
    internal var menuBarItem: NSStatusItem? = nil
    internal var combinedView: CombinedView = CombinedView()
    internal var modulesMounted: Bool = false
    
    internal let updateActivity = NSBackgroundActivityScheduler(identifier: "com.sagarmohansingh.fanhold.updateCheck")
    internal let supportActivity = NSBackgroundActivityScheduler(identifier: "com.sagarmohansingh.fanhold.support")
    internal let supportRetryActivity = NSBackgroundActivityScheduler(identifier: "com.sagarmohansingh.fanhold.supportRetry")
    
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
        NotificationCenter.default.addObserver(self, selector: #selector(self.handleRemoteAuthenticated), name: .remoteAuthenticated, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(self.handleRemoteUpdate), name: .remoteUpdate, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(self.handlePopupVisibility), name: .popupVisibilityChanged, object: nil)
        
        info("Stats started in \((startingPoint.timeIntervalSinceNow * -1).rounded(toPlaces: 4)) seconds")
        self.startTS = Date()
    }
    
    func applicationWillTerminate(_ aNotification: Notification) {
        self.popupHotKeys = nil
        modules.forEach{ $0.terminate() }
        DB.shared.flush()
        SystemStats.shared.terminate()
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
    
    @objc private func handleRemoteAuthenticated() {
        DispatchQueue.main.async {
            self.checkIfShouldShowSupportWindow()
        }
    }
    
    @objc private func handleRemoteUpdate() {
        DispatchQueue.main.async {
            self.checkForNewVersion(silent: true)
        }
    }
    
    @objc private func handlePopupVisibility(_ notification: Notification) {
        guard let state = notification.userInfo?["state"] as? Bool, !state else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            self.tryToShowSupportWindow(interaction: true)
        }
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
            self?.tryToShowSupportWindow(interaction: true)
        }
        self.settingsWindow = w
        return w
    }
    
    internal func ensureUpdateWindow() -> UpdateWindow {
        if let w = self.updateWindow { return w }
        let w = UpdateWindow()
        w.onClose = { [weak self] in self?.updateWindow = nil }
        self.updateWindow = w
        return w
    }
    
    internal func ensureSetupWindow() -> SetupWindow {
        if let w = self.setupWindow { return w }
        let w = SetupWindow()
        w.onClose = { [weak self] in self?.setupWindow = nil }
        self.setupWindow = w
        return w
    }
    
    internal func ensureSupportWindow() -> SupportWindow {
        if let w = self.supportWindow { return w }
        let w = SupportWindow()
        w.onClose = { [weak self] in self?.supportWindow = nil }
        self.supportWindow = w
        return w
    }
    
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        self.clickInNotification = true
        
        if let uri = response.notification.request.content.userInfo["url"] as? String {
            debug("Downloading new version of app...")
            if let url = URL(string: uri) {
                updater.download(url, completion: { path in
                    updater.install(path: path) { error in
                        if let error {
                            showAlert("Error update Stats", error, .critical)
                        }
                    }
                })
            }
        }
        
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
        if let view = settings.contentView {
            view.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.5))
            if let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                view.cacheDisplay(in: view.bounds, to: bitmap)
                let image = NSImage(size: view.bounds.size)
                image.addRepresentation(bitmap)
                images.append(("Settings", image))
            }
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
