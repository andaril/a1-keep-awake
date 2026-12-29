import AppKit

var appAppearance: NSAppearance {
    switch UserDefaults.standard.string(forKey: "theme") {
    case "dark": return NSAppearance(named: .darkAqua) ?? NSApp.effectiveAppearance
    case "light": return NSAppearance(named: .aqua) ?? NSApp.effectiveAppearance
    default: return NSApp.effectiveAppearance
    }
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
        if controller.lid.fallback || controller.lid.restorationFailed {
            controller.page = controller.lid.restorationFailed ? .recovery : .status
            if window?.isVisible != true { show() }
        }
    }

    // Перекрытие окна другим приложением не должно убирать значок из Dock.
    // Когда Dock недоступен, оставляем вход через чашку, не меняя настройки.
    func updateAppIcons(presentingWindow: Bool = false) {
        let prefs = UserDefaults.standard
        window?.level = prefs.bool(forKey: "top") ? .floating : .normal
        let presented =
            presentingWindow
            || (window?.isVisible == true && window?.isMiniaturized == false && !NSApp.isHidden)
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
            let display = controller.display.isActive
            let lid = controller.lid.phase == .running
            button.image = CupIcon.image(display: display, lid: lid)
            var state: String
            switch (display, lid) {
            case (false, false): state = tr("Both modes off", "Оба режима выключены")
            case (true, false): state = tr("Display mode on", "Режим дисплея включён")
            case (false, true): state = tr("Closed-lid mode on", "Работа с закрытой крышкой включена")
            case (true, true): state = tr("Both modes on", "Оба режима включены")
            }
            if controller.lid.phase == .waiting || controller.lid.preparingAccess {
                state = tr("Waiting for authorization", "Ожидание подтверждения")
            }
            if controller.lid.phase == .stopping {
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
            return !controller.display.isActive
                ? action.title : tr("Allow display sleep", "Разрешить отключение дисплея")
        case .window: return action.title
        case .lid:
            switch controller.lid.phase {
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
        menu.appearance = appAppearance

        func add(_ name: String, _ action: Selector?, to parent: NSMenu) -> NSMenuItem {
            let entry = parent.addItem(withTitle: name, action: action, keyEquivalent: "")
            entry.target = self
            return entry
        }
        func addDuration(_ mode: ModeDuration, title: String) {
            let choices = NSMenu()
            choices.appearance = menu.appearance
            let selected = mode.selected()
            for minutes in mode.choices(including: selected) {
                let choice = add(ModeDuration.label(minutes), #selector(choose(_:)), to: choices)
                choice.representedObject = mode
                choice.tag = minutes
                choice.state = minutes == selected ? .on : .off
            }
            choices.addItem(.separator())
            let custom = add(tr("Custom…", "Своя длительность…"), #selector(customDuration(_:)), to: choices)
            custom.representedObject = mode
            add(title, nil, to: menu).submenu = choices
        }

        let display = add(tr("Keep display on", "Не гасить дисплей"), #selector(toggleDisplay), to: menu)
        display.state = controller.display.isActive ? .on : .off
        if let end = controller.display.current?.deadline {
            let date: Date.FormatStyle.DateStyle =
                Calendar.current.isDateInToday(end) ? .omitted : .abbreviated
            _ = add(tr("Until ", "До ") + end.formatted(date: date, time: .shortened), nil, to: menu)
        } else if controller.display.isActive {
            _ = add(tr("Indefinitely", "Бессрочно"), nil, to: menu)
        }
        addDuration(.display, title: tr("Next display session", "Следующий сеанс дисплея"))
        menu.addItem(.separator())
        let lidTitle: String
        switch controller.lid.phase {
        case .waiting: lidTitle = tr("Cancel start", "Отменить запуск")
        case .stopping: lidTitle = tr("Stopping…", "Завершение…")
        case .idle, .running: lidTitle = tr("Run with lid closed", "Работа с закрытой крышкой")
        }
        let lid = add(
            lidTitle,
            !controller.lid.canToggle
                ? nil : #selector(toggleLid),
            to: menu)
        lid.state = controller.lid.phase == .running ? .on : .off
        if controller.lid.phase == .idle {
            addDuration(.lid, title: tr("Next closed-lid session", "Следующий сеанс с закрытой крышкой"))
        }
        menu.addItem(.separator())
        _ = add(tr("Open \(AppIdentity.name)", "Открыть \(AppIdentity.name)"), #selector(show), to: menu)
        _ = add(tr("History…", "Журнал событий…"), #selector(openJournal), to: menu)
        _ = add(tr("Settings…", "Настройки…"), #selector(settings), to: menu)
        _ = add(tr("Quit \(AppIdentity.name)", "Выйти из \(AppIdentity.name)"), #selector(quit), to: menu)
        return menu
    }

    @objc func choose(_ sender: NSMenuItem) {
        guard let mode = sender.representedObject as? ModeDuration else { return }
        UserDefaults.standard.set(sender.tag, forKey: mode.rawValue)
    }

    @objc func customDuration(_ sender: NSMenuItem) {
        guard let mode = sender.representedObject as? ModeDuration else { return }
        DurationPrompt().run(for: mode)
    }
    @objc func toggleDisplay() {
        controller.toggleDisplay()
        if !controller.display.message.isEmpty { show() }
    }
    @objc func toggleLid() {
        guard !controller.lid.recovering else { return }
        if controller.lid.phase == .idle {
            controller.startLid()
            if controller.lid.phase == .idle {
                controller.page = .status
                show()
            }
        } else {
            controller.lid.stop()
        }
    }
    @objc func openJournal() {
        show()
        controller.page = .history
    }
    @objc func settings() {
        show()
        controller.page = .settings
    }
    @objc func quit() { NSApp.terminate(nil) }
}
