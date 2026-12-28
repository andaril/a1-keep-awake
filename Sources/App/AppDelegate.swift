import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let controller: SleepModeController
    init(controller: SleepModeController = SleepModeController()) { self.controller = controller }
    private(set) var window: NSWindow?
    var item: NSStatusItem?
    lazy var background = BackgroundScheduler(controller)
    private var lastLanguage = russian
    func applicationDidFinishLaunching(_ notification: Notification) {
        let prefs = UserDefaults.standard
        prefs.register(defaults: [
            "protect": true, "duration": 120, "displayMinutes": 0, "displayThreshold": 15,
        ])
        let duration = prefs.integer(forKey: "duration")
        controller.lid.minutes = (0...480).contains(duration) ? duration : 120
        controller.journal.record(tr("\(AppIdentity.name) started.", "\(AppIdentity.name) запущен."), .app)
        controller.refreshBattery()
        controller.checkProtection()
        observeSystemEvents()
        configureMainMenu()
        controller.onModeChange = { [weak self] in
            self?.refreshInterface()
            self?.background.configure()
        }
        controller.visible = false
        controller.lid.inspectRecovery()
        let interrupted = controller.lid.recovery.pending
        if interrupted { controller.page = .recovery }
        if !interrupted && prefs.bool(forKey: "hiddenStart") { updateAppIcons() } else { show() }

        background.start()
        if prefs.bool(forKey: "autoDisplay") { controller.toggleDisplay() }
        guard !interrupted else { return }
        if prefs.bool(forKey: "auto") {
            controller.startLid()
        } else if AccessPolicy.current == .atLaunch {
            controller.lid.prepareAccess()
        }
    }

    // При скрытом старте меню и защита работают без окна и дерева SwiftUI.
    // Повторно используем то же окно. Скрытые графики и таймеры отключает MainView.
    func prepareWindow() -> NSWindow {
        if let window {
            fitWindowToScreen()
            return window
        }
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 890, height: 680),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        window.title = AppIdentity.name
        // Главное окно участвует в Mission Control и не присоединяется к чужому полноэкранному окну.
        window.collectionBehavior = [.primary, .managed, .fullScreenPrimary]
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.level = UserDefaults.standard.bool(forKey: "top") ? .floating : .normal
        let content = NSHostingView(
            rootView: MainView(
                controller: controller, refreshInterface: { [weak self] in self?.applySettings() }))
        // Размер задаёт окно. Длинные формы прокручиваются внутри него.
        content.sizingOptions = []
        window.contentView = content
        window.center()
        self.window = window
        fitWindowToScreen()
        return window
    }

    private func fitWindowToScreen() {
        guard let screen = window?.screen ?? NSScreen.main else { return }
        fitWindow(in: screen.visibleFrame)
    }

    func fitWindow(in area: NSRect, keepPosition: Bool = false) {
        guard let window, !window.styleMask.contains(.fullScreen), !area.isEmpty else { return }
        window.minSize = NSSize(width: min(750, area.width), height: min(575, area.height))
        window.maxSize = area.size

        var frame = window.frame
        frame.size.width = min(max(frame.width, window.minSize.width), area.width)
        frame.size.height = min(max(frame.height, window.minSize.height), area.height)
        if !keepPosition {
            frame.origin.x = min(max(frame.minX, area.minX), area.maxX - frame.width)
            frame.origin.y = min(max(frame.minY, area.minY), area.maxY - frame.height)
        }
        if frame != window.frame { window.setFrame(frame, display: true) }
    }

    func windowDidChangeScreen(_ notification: Notification) {
        guard let screen = window?.screen else { return }
        // При переносе между экранами положение задаёт курсор, даже если окно пересекает границу.
        fitWindow(in: screen.visibleFrame, keepPosition: true)
    }

    func windowDidExitFullScreen(_ notification: Notification) {
        fitWindowToScreen()
    }

    func applySettings() {
        if lastLanguage != russian {
            lastLanguage = russian
            configureMainMenu()
        }
        controller.refreshPowerAndModes()
        refreshInterface()
        background.configure()
    }
    func windowDidChangeOcclusionState(_ notification: Notification) {
        guard let window else { return }
        let visible = window.occlusionState.contains(.visible)
        if controller.visible != visible { controller.visible = visible }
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
            self, selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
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

    @objc private func screensChanged(_ notification: Notification) {
        fitWindowToScreen()
        if controller.lid.phase == .running { controller.tick() }
    }

    @objc func thermalChanged(_ notification: Notification) {
        DispatchQueue.main.async { self.controller.tick() }
    }
    @objc func workspaceEvent(_ notification: Notification) {
        let name = notification.name
        DispatchQueue.main.async {
            self.controller.observeLid(LidMonitor.closed())
            switch name {
            case NSWorkspace.willSleepNotification:
                self.controller.journal.record(tr("Mac going to sleep.", "Mac переходит в сон."), .sleep)
            case NSWorkspace.didWakeNotification:
                self.controller.journal.record(tr("Mac woke up.", "Mac вышел из сна."), .sleep)
                self.controller.refreshPowerAndModes()
            case NSWorkspace.screensDidSleepNotification:
                self.controller.journal.record(tr("Display turned off.", "Дисплей погас."), .screen)
            case NSWorkspace.screensDidWakeNotification:
                self.controller.journal.record(tr("Display turned on.", "Дисплей включился."), .screen)
            default: break
            }
        }
    }

    // MARK: - Окно и завершение приложения

    @objc func show() {
        if NSApp.isHidden { NSApp.unhide(nil) }
        // macOS выбирает рабочий стол при первом показе окна, пока приложение ещё может быть агентом.
        updateAppIcons(presentingWindow: true)
        let window = prepareWindow()
        if window.isMiniaturized { window.deminiaturize(nil) }
        controller.visible = true
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
    func applicationDidHide(_ notification: Notification) { updateAppIcons() }
    func applicationDidUnhide(_ notification: Notification) { updateAppIcons() }
    func windowDidMiniaturize(_ notification: Notification) { updateAppIcons() }
    func windowDidDeminiaturize(_ notification: Notification) { updateAppIcons() }

    func applicationWillTerminate(_ notification: Notification) {
        controller.journal.record(tr("Quitting \(AppIdentity.name).", "Выход из \(AppIdentity.name)."), .app)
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
        controller.visible = false
        sender.orderOut(nil)
        updateAppIcons()
        return false
    }
    // При выходе через ⌘Q дожидаемся восстановления сна активного сеанса.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        controller.display.stop()
        if controller.lid.phase == .idle {
            controller.lid.revokeAccess()
            return .terminateNow
        }
        if controller.lid.phase == .waiting {
            controller.lid.revokeAccess()
            return .terminateNow
        }
        controller.lid.onIdle = {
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
        controller.lid.revokeAccess()
        return .terminateLater
    }
}
