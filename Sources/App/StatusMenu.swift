import AppKit

let displayDurations = [0, 5, 15, 30, 60, 120, 240, 480]
func durationLabel(_ m: Int) -> String {
    m == 0 ? "Бессрочно" : m < 60 ? "\(m) мин" : "\(m/60) ч"
}

extension AppDelegate {
    func refreshInterface() {
        let prefs = UserDefaults.standard
        window.level = prefs.bool(forKey: "top") ? .floating : .normal
        if item == nil {
            item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            item?.button?.target = self
            item?.button?.action = #selector(statusItemClicked)
            item?.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        let symbol = session.display == nil ? "cup.and.saucer" : "cup.and.saucer.fill"
        item?.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: AppIdentity.name)
        let hint = session.display == nil ? "Не гасить дисплей" : "Разрешить отключение дисплея"
        item?.button?.toolTip =
            hint + " · Правый клик — меню"
            + (session.phase == .running ? "\nРабота с закрытой крышкой включена" : "")
        if !window.isVisible && (session.fallback || session.restorationFailed) { show() }
    }

    // Левый клик управляет только дисплеем. Для крышки нужна явная команда.
    @objc func statusItemClicked() {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp
            || event?.modifierFlags.intersection([.control, .option]).isEmpty == false
        {
            guard let button = item?.button else { return }
            let menu = makeStatusMenu()
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.minY - 4), in: button)
        } else {
            toggleDisplay()
        }
    }

    // Собираем меню при открытии, чтобы показать текущий таймер и состояние режимов.
    private func makeStatusMenu() -> NSMenu {
        let menu = NSMenu()
        func add(_ name: String, _ action: Selector?, to parent: NSMenu) -> NSMenuItem {
            let entry = parent.addItem(withTitle: name, action: action, keyEquivalent: "")
            entry.target = self
            return entry
        }
        let display = add("Не гасить дисплей", #selector(toggleDisplay), to: menu)
        display.state = session.display == nil ? .off : .on
        if let end = session.display?.deadline {
            _ = add("До " + end.formatted(date: .omitted, time: .shortened), nil, to: menu)
        } else if session.display != nil {
            _ = add("Бессрочно", nil, to: menu)
        }
        let choices = NSMenu()
        let selected = UserDefaults.standard.integer(forKey: "displayMinutes")
        for m in displayDurations {
            let choice = add(durationLabel(m), #selector(choose(_:)), to: choices)
            choice.tag = m
            choice.state = m == selected ? .on : .off
        }
        add("Длительность следующего включения", nil, to: menu).submenu = choices
        menu.addItem(.separator())
        let lidTitle: String
        switch session.phase {
        case .waiting: lidTitle = "Отменить запуск"
        case .stopping: lidTitle = "Завершение…"
        case .idle, .running: lidTitle = "Работа с закрытой крышкой"
        }
        let lid = add(lidTitle, session.phase == .stopping ? nil : #selector(toggleLid), to: menu)
        lid.state = session.phase == .running ? .on : .off
        menu.addItem(.separator())
        _ = add("Открыть \(AppIdentity.name)", #selector(show), to: menu)
        _ = add("Журнал событий…", #selector(openJournal), to: menu)
        _ = add("Настройки…", #selector(settings), to: menu)
        _ = add("Выйти из \(AppIdentity.name)", #selector(quit), to: menu)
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
        if session.phase == .idle {
            session.startLid()
            if session.phase == .idle { show() }
        } else {
            session.stopLid()
        }
    }
    @objc func openJournal() {
        show()
        session.settings = false
        session.showingJournal = true
    }
    @objc func settings() {
        show()
        session.settings = true
    }
    @objc func quit() { NSApp.terminate(nil) }
}
