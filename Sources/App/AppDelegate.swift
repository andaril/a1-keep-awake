import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let session = Session()
    var window: NSWindow!
    var item: NSStatusItem?
    var timer: Timer?
    func applicationDidFinishLaunching(_ notification: Notification) {
        let prefs = UserDefaults.standard
        prefs.register(defaults: [
            "protect": true, "duration": 120, "displayMinutes": 0, "displayThreshold": 15,
        ])
        session.minutes = prefs.integer(forKey: "duration")
        session.journal.record("\(AppIdentity.name) запущен.")
        session.refreshBattery()
        session.checkProtection()
        observeSystemEvents()
        configureMainMenu()
        configureWindow()

        // Режимы продолжают обновляться и при открытом меню.
        let clock = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.session.tick() }
        RunLoop.main.add(clock, forMode: .common)
        timer = clock
        if prefs.bool(forKey: "auto") { session.startLid() }
    }

    private func configureWindow() {
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 398, height: 610),
            styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        window.title = AppIdentity.name
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(
            rootView: MainView(
                session: session, refreshInterface: { [weak self] in self?.refreshInterface() }))
        window.center()
        session.updateMenu = { [weak self] in self?.refreshInterface() }
        refreshInterface()
        show()
    }

    private func configureMainMenu() {
        let main = NSMenu()
        let appMenu = NSMenu()
        let edit = NSMenu()
        main.addItem(withTitle: AppIdentity.name, action: nil, keyEquivalent: "").submenu = appMenu
        appMenu.addItem(
            withTitle: "Скрыть \(AppIdentity.name)", action: #selector(NSApplication.hide(_:)),
            keyEquivalent: "h")
        appMenu.addItem(
            withTitle: "Завершить \(AppIdentity.name)", action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q")
        edit.title = "Окно"
        main.addItem(withTitle: "Окно", action: nil, keyEquivalent: "").submenu = edit
        edit.addItem(withTitle: "Свернуть", action: #selector(NSWindow.miniaturize(_:)), keyEquivalent: "m")
        edit.addItem(withTitle: "Закрыть", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        NSApp.mainMenu = main
    }

    // MARK: - Уведомления macOS

    private func observeSystemEvents() {
        NotificationCenter.default.addObserver(
            self, selector: #selector(thermalChanged(_:)),
            name: ProcessInfo.thermalStateDidChangeNotification, object: nil)
        let center = NSWorkspace.shared.notificationCenter
        for name in [
            NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification,
            NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification,
        ] {
            center.addObserver(self, selector: #selector(workspaceEvent(_:)), name: name, object: nil)
        }
    }

    @objc func thermalChanged(_ notification: Notification) {
        DispatchQueue.main.async { self.session.checkProtection() }
    }
    @objc func workspaceEvent(_ notification: Notification) {
        let name = notification.name
        DispatchQueue.main.async {
            self.session.observeLid(LidMonitor.closed())
            switch name {
            case NSWorkspace.willSleepNotification: self.session.journal.record("Mac переходит в сон.")
            case NSWorkspace.didWakeNotification:
                self.session.journal.record("Mac вышел из сна.")
                self.session.refreshBattery()
                self.session.checkProtection()
            case NSWorkspace.screensDidSleepNotification: self.session.journal.record("Дисплей погас.")
            case NSWorkspace.screensDidWakeNotification: self.session.journal.record("Дисплей включился.")
            default: break
            }
        }
    }

    // MARK: - Окно и завершение приложения

    @objc func show() {
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
    func applicationWillTerminate(_ notification: Notification) {
        session.journal.record("Выход из \(AppIdentity.name).")
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        show()
        return false
    }

    // Крестик скрывает окно. Оба режима по-прежнему доступны через чашку.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        session.settings = false
        sender.orderOut(nil)
        return false
    }
    // При выходе через ⌘Q дожидаемся восстановления сна активного сеанса.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        session.endDisplay()
        if session.phase == .idle { return .terminateNow }
        if session.phase == .waiting {
            session.stopLid()
            return .terminateNow
        }
        session.onIdle = {
            if sleepDisabled() != false {
                let alert = NSAlert()
                alert.messageText = "Проверь настройки сна"
                alert.informativeText =
                    "Не удалось подтвердить возврат сна. Для ручного восстановления выполни в Терминале sudo pmset -a disablesleep 0"
                alert.runModal()
            }
            sender.reply(toApplicationShouldTerminate: true)
        }
        session.stopLid()
        return .terminateLater
    }
}
