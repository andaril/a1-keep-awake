import AppKit

let displayDurations = [0, 5, 15, 30, 60, 120, 240, 480]
func durationLabel(_ m: Int) -> String {
    m == 0
        ? tr("Indefinitely", "Бессрочно") : m < 60 ? tr("\(m) min", "\(m) мин") : tr("\(m/60) h", "\(m/60) ч")
}

// Заливка и луна независимы. macOS сама задаёт цвет шаблонной иконки.
enum CupIcon {
    static func image(display: Bool, lid: Bool) -> NSImage? {
        let name = display ? "cup.and.saucer.fill" : "cup.and.saucer"
        guard let cup = NSImage(systemSymbolName: name, accessibilityDescription: AppIdentity.name) else {
            return nil
        }
        guard lid, let moon = NSImage(systemSymbolName: "moon.fill", accessibilityDescription: nil) else {
            return cup
        }
        let icon = NSImage(size: NSSize(width: 21, height: 18), flipped: false) { _ in
            cup.draw(in: NSRect(x: 0, y: 0, width: 18, height: 15))
            moon.draw(in: NSRect(x: 13, y: 10, width: 8, height: 8))
            return true
        }
        icon.isTemplate = true
        return icon
    }
}

extension AppDelegate {
    func refreshInterface() {
        updateAppIcons()
        if session.fallback || session.restorationFailed {
            session.page = session.restorationFailed ? .recovery : .status
            if window?.isVisible != true { show() }
        }
    }

    // Перекрытие окна другим приложением не должно убирать значок из Dock.
    // Когда Dock недоступен, оставляем вход через чашку, не меняя настройки.
    func updateAppIcons() {
        let prefs = UserDefaults.standard
        window?.level = prefs.bool(forKey: "top") ? .floating : .normal
        let presented = window?.isVisible == true && window?.isMiniaturized == false && !NSApp.isHidden
        let dock = presented && prefs.flag("dock", default: true)
        let policy: NSApplication.ActivationPolicy = dock ? .regular : .accessory
        if NSApp.activationPolicy() != policy { NSApp.setActivationPolicy(policy) }
        let menu = prefs.flag("showMenu", default: true) || !dock
        if !menu, let item {
            NSStatusBar.system.removeStatusItem(item)
            self.item = nil
        }
        if menu && item == nil {
            item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            item?.button?.target = self
            item?.button?.action = #selector(statusItemClicked)
            item?.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        if let button = item?.button {
            let display = session.display != nil
            let lid = session.phase == .running
            button.image = CupIcon.image(display: display, lid: lid)
            var state: String
            switch (display, lid) {
            case (false, false): state = tr("Both modes off", "Оба режима выключены")
            case (true, false): state = tr("Display mode on", "Режим дисплея включён")
            case (false, true): state = tr("Closed-lid mode on", "Работа с закрытой крышкой включена")
            case (true, true): state = tr("Both modes on", "Оба режима включены")
            }
            if session.phase == .waiting || session.preparingAccess {
                state = tr("Waiting for authorization", "Ожидание подтверждения")
            }
            if session.phase == .stopping {
                state = tr("Restoring sleep settings", "Восстановление настроек сна")
            }
            button.setAccessibilityLabel(AppIdentity.name + " · " + state)
            button.toolTip = state + "\n" + clickHint + tr(" · Right-click for menu", " · Правый клик — меню")
        }
    }

    private var clickHint: String {
        let action = CupAction.selected()
        switch action {
        case .display:
            return session.display == nil
                ? action.title : tr("Allow display sleep", "Разрешить отключение дисплея")
        case .window: return action.title
        case .lid:
            switch session.phase {
            case .idle: return action.title
            case .waiting: return tr("Cancel start", "Отменить запуск")
            case .running: return tr("Stop closed-lid mode", "Завершить работу с закрытой крышкой")
            case .stopping: return tr("Restoring sleep settings", "Восстановление настроек сна")
            }
        }
    }

    @objc func statusItemClicked() {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp
            || event?.modifierFlags.intersection([.control, .option]).isEmpty == false
        {
            guard let button = item?.button else { return }
            let menu = makeStatusMenu()
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.minY - 4), in: button)
        } else {
            switch CupAction.selected() {
            case .display: toggleDisplay()
            case .lid: toggleLid()
            case .window: show()
            }
        }
    }

    // Собираем меню при открытии, чтобы показать текущий таймер и состояние режимов.
    private func makeStatusMenu() -> NSMenu {
        let menu = NSMenu()
        // SwiftUI задаёт тему только окну. При скрытом старте окна может ещё не быть.
        switch UserDefaults.standard.string(forKey: "theme") {
        case "dark": menu.appearance = NSAppearance(named: .darkAqua)
        case "light": menu.appearance = NSAppearance(named: .aqua)
        default: menu.appearance = NSApp.effectiveAppearance
        }

        func add(_ name: String, _ action: Selector?, to parent: NSMenu) -> NSMenuItem {
            let entry = parent.addItem(withTitle: name, action: action, keyEquivalent: "")
            entry.target = self
            return entry
        }
        let display = add(tr("Keep display on", "Не гасить дисплей"), #selector(toggleDisplay), to: menu)
        display.state = session.display == nil ? .off : .on
        if let end = session.display?.deadline {
            _ = add(tr("Until ", "До ") + end.formatted(date: .omitted, time: .shortened), nil, to: menu)
        } else if session.display != nil {
            _ = add(tr("Indefinitely", "Бессрочно"), nil, to: menu)
        }
        let choices = NSMenu()
        choices.appearance = menu.appearance
        let selected = UserDefaults.standard.integer(forKey: "displayMinutes")
        for m in displayDurations {
            let choice = add(durationLabel(m), #selector(choose(_:)), to: choices)
            choice.tag = m
            choice.state = m == selected ? .on : .off
        }
        add(tr("Next display session", "Длительность следующего включения"), nil, to: menu).submenu = choices
        menu.addItem(.separator())
        let lidTitle: String
        switch session.phase {
        case .waiting: lidTitle = tr("Cancel start", "Отменить запуск")
        case .stopping: lidTitle = tr("Stopping…", "Завершение…")
        case .idle, .running: lidTitle = tr("Run with lid closed", "Работа с закрытой крышкой")
        }
        let lid = add(
            lidTitle,
            session.phase == .stopping || session.preparingAccess || session.recovering
                ? nil : #selector(toggleLid),
            to: menu)
        lid.state = session.phase == .running ? .on : .off
        menu.addItem(.separator())
        _ = add(tr("Open \(AppIdentity.name)", "Открыть \(AppIdentity.name)"), #selector(show), to: menu)
        _ = add(tr("History…", "Журнал событий…"), #selector(openJournal), to: menu)
        _ = add(tr("Settings…", "Настройки…"), #selector(settings), to: menu)
        _ = add(tr("Quit \(AppIdentity.name)", "Выйти из \(AppIdentity.name)"), #selector(quit), to: menu)
        return menu
    }

    @objc func choose(_ sender: NSMenuItem) {
        UserDefaults.standard.set(sender.tag, forKey: "displayMinutes")
    }
    @objc func toggleDisplay() {
        session.toggleDisplay()
        if !session.displayMessage.isEmpty { show() }
    }
    @objc func toggleLid() {
        guard !session.recovering else { return }
        if session.phase == .idle {
            session.startLid()
            if session.phase == .idle {
                session.page = .status
                show()
            }
        } else {
            session.stopLid()
        }
    }
    @objc func openJournal() {
        show()
        session.page = .history
    }
    @objc func settings() {
        show()
        session.page = .settings
    }
    @objc func quit() { NSApp.terminate(nil) }
}
