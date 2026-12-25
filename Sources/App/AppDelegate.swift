import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let session: Session
    init(session: Session = Session()) { self.session = session }
    private(set) var window: NSWindow?
    var item: NSStatusItem?
    lazy var background = Background(session)
    private var lastLanguage = russian
    func applicationDidFinishLaunching(_ notification: Notification) {
        let prefs = UserDefaults.standard
        prefs.register(defaults: [
            "protect": true, "duration": 120, "displayMinutes": 0, "displayThreshold": 15,
        ])
        let duration = prefs.integer(forKey: "duration")
        session.minutes = (0...480).contains(duration) ? duration : 120
        session.journal.record(tr("\(AppIdentity.name) started.", "\(AppIdentity.name) запущен."), .app)
        session.refreshBattery()
        session.checkProtection()
        observeSystemEvents()
        configureMainMenu()
        session.onModeChange = { [weak self] in
            self?.refreshInterface()
            self?.background.configure()
        }
        session.visible = false
        session.inspectRecovery()
        let interrupted = session.recovery.pending
        if interrupted { session.page = .recovery }
        if !interrupted && prefs.bool(forKey: "hiddenStart") { updateAppIcons() } else { show() }

        background.start()
        if prefs.bool(forKey: "autoDisplay") { session.toggleDisplay() }
        guard !interrupted else { return }
        if prefs.bool(forKey: "auto") {
            session.startLid()
        } else if AccessPolicy.current == .atLaunch {
            session.prepareAccess()
        }
    }

    // При скрытом старте меню и защита работают без окна и дерева SwiftUI.
    // Повторно используем то же окно. Скрытые графики и таймеры отключает MainView.
    func prepareWindow() -> NSWindow {
        if let window { return window }
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 890, height: 680),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        window.title = AppIdentity.name
        window.minSize = NSSize(width: 750, height: 575)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.level = UserDefaults.standard.bool(forKey: "top") ? .floating : .normal
        window.contentView = NSHostingView(
            rootView: MainView(
                session: session, refreshInterface: { [weak self] in self?.applySettings() }))
        window.center()
        self.window = window
        return window
    }

    func applySettings() {
        if lastLanguage != russian {
            lastLanguage = russian
            configureMainMenu()
        }
        session.refreshBattery()
        session.tick()
        refreshInterface()
        background.configure()
    }
    func windowDidChangeOcclusionState(_ notification: Notification) {
        guard let window else { return }
        let visible = window.occlusionState.contains(.visible)
        if session.visible != visible { session.visible = visible }
    }

    // MARK: - Меню приложения

    private func configureMainMenu() {
        let main = NSMenu()
        let appMenu = NSMenu()
        let edit = NSMenu()
        main.addItem(withTitle: AppIdentity.name, action: nil, keyEquivalent: "").submenu = appMenu
        appMenu.addItem(
            withTitle: tr("Hide \(AppIdentity.name)", "Скрыть \(AppIdentity.name)"),
            action: #selector(NSApplication.hide(_:)),
            keyEquivalent: "h")
        appMenu.addItem(
            withTitle: tr("Quit \(AppIdentity.name)", "Завершить \(AppIdentity.name)"),
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q")
        edit.title = tr("Window", "Окно")
        main.addItem(withTitle: tr("Window", "Окно"), action: nil, keyEquivalent: "").submenu = edit
        edit.addItem(
            withTitle: tr("Minimize", "Свернуть"), action: #selector(NSWindow.miniaturize(_:)),
            keyEquivalent: "m")
        edit.addItem(
            withTitle: tr("Close", "Закрыть"), action: #selector(NSWindow.performClose(_:)),
            keyEquivalent: "w")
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
        DispatchQueue.main.async { self.session.tick() }
    }
    @objc func workspaceEvent(_ notification: Notification) {
        let name = notification.name
        DispatchQueue.main.async {
            self.session.observeLid(LidMonitor.closed())
            switch name {
            case NSWorkspace.willSleepNotification:
                self.session.journal.record(tr("Mac going to sleep.", "Mac переходит в сон."), .sleep)
            case NSWorkspace.didWakeNotification:
                self.session.journal.record(tr("Mac woke up.", "Mac вышел из сна."), .sleep)
                self.session.refreshBattery()
                self.session.tick()
            case NSWorkspace.screensDidSleepNotification:
                self.session.journal.record(tr("Display turned off.", "Дисплей погас."), .screen)
            case NSWorkspace.screensDidWakeNotification:
                self.session.journal.record(tr("Display turned on.", "Дисплей включился."), .screen)
            default: break
            }
        }
    }

    // MARK: - Окно и завершение приложения

    @objc func show() {
        let window = prepareWindow()
        if NSApp.isHidden { NSApp.unhide(nil) }
        if window.isMiniaturized { window.deminiaturize(nil) }
        session.visible = true
        window.makeKeyAndOrderFront(nil)
        updateAppIcons()
        NSApp.activate(ignoringOtherApps: true)
    }
    func applicationDidHide(_ notification: Notification) { updateAppIcons() }
    func applicationDidUnhide(_ notification: Notification) { updateAppIcons() }
    func windowDidMiniaturize(_ notification: Notification) { updateAppIcons() }
    func windowDidDeminiaturize(_ notification: Notification) { updateAppIcons() }

    func applicationWillTerminate(_ notification: Notification) {
        session.journal.record(tr("Quitting \(AppIdentity.name).", "Выход из \(AppIdentity.name)."), .app)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        show()
        return false
    }

    // Крестик скрывает окно. Оба режима по-прежнему доступны через чашку.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if UserDefaults.standard.bool(forKey: "quitClose") {
            NSApp.terminate(nil)
            return false
        }
        session.visible = false
        sender.orderOut(nil)
        updateAppIcons()
        return false
    }
    // При выходе через ⌘Q дожидаемся восстановления сна активного сеанса.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        session.endDisplay()
        if session.phase == .idle {
            session.revokeAccess()
            return .terminateNow
        }
        if session.phase == .waiting {
            session.revokeAccess()
            return .terminateNow
        }
        session.onIdle = {
            if sleepDisabled() != false {
                let alert = NSAlert()
                alert.messageText = tr("Check sleep settings", "Проверьте настройки сна")
                alert.informativeText =
                    tr(
                        "Could not verify sleep restoration. To restore it manually, run sudo pmset -a disablesleep 0 in Terminal.",
                        "Не удалось подтвердить возврат сна. Для ручного восстановления выполните в Терминале sudo pmset -a disablesleep 0"
                    )
                alert.runModal()
            }
            sender.reply(toApplicationShouldTerminate: true)
        }
        session.revokeAccess()
        return .terminateLater
    }
}
