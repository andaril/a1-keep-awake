import ServiceManagement
import SwiftUI
import UserNotifications

final class PreferencesViewModel: ObservableObject {
    @Published var note = ""
    @Published var login = SMAppService.mainApp.status == .enabled
    @Published var reset = false
}

struct SettingsView: View {
    @ObservedObject var controller: SleepModeController
    let refreshInterface: () -> Void
    @StateObject private var model = PreferencesViewModel()
    private let prefs = UserDefaults.standard

    var body: some View {
        VStack {
            if !model.note.isEmpty { note(model.note) }
            Form {
                switch controller.page {
                case .settings: general
                case .modes: modes
                case .temperature: temperature
                default: logging
                }
            }.formStyle(.grouped).toggleStyle(.switch)
                .scrollIndicatorsFlash(onAppear: true)
        }
    }

    // MARK: - Общие элементы и применение настроек

    private func set(_ value: Any, _ key: String) {
        prefs.set(value, forKey: key)
        model.objectWillChange.send()
        if ["logDays", "logMB"].contains(key), controller.journal.enabled { controller.journal.prune() }
        if key == "notifyHeat", prefs.bool(forKey: key) {
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in
                if !granted {
                    DispatchQueue.main.async {
                        self.set(false, "notifyHeat")
                        model.note = tr(
                            "Notifications are disabled in macOS.", "Уведомления отключены в macOS.")
                    }
                }
            }
        }
        refreshInterface()
    }
    func flag(_ key: String, _ title: String, _ fallback: Bool = false) -> some View {
        Toggle(
            title,
            isOn: Binding(
                get: { prefs.flag(key, default: fallback) },
                set: { value in
                    if !value && key == "dock" { prefs.set(true, forKey: "showMenu") }
                    if !value && key == "showMenu" { prefs.set(true, forKey: "dock") }
                    set(value, key)
                }))
    }
    func choice(
        _ key: String, _ title: String, _ options: [Int], _ fallback: Int, _ label: @escaping (Int) -> String
    ) -> some View {
        Picker(title, selection: Binding(get: { prefs.number(key, fallback) }, set: { set($0, key) })) {
            ForEach(options, id: \.self) { value in Text(label(value)).tag(value) }
        }
    }
    func stringChoice(_ key: String, _ title: String, _ options: [(String, String)]) -> some View {
        Picker(title, selection: Binding(get: { prefs.string(forKey: key) ?? "auto" }, set: { set($0, key) }))
        {
            ForEach(options, id: \.0) { item in Text(item.1).tag(item.0) }
        }
    }
    func note(_ text: String) -> some View {
        Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - Общие настройки и строка меню

    @ViewBuilder private var general: some View {
        Section {
            stringChoice(
                "language", tr("Language", "Язык"),
                [("auto", tr("System", "Системный")), ("en", "English"), ("ru", "Русский")])
            stringChoice(
                "theme", tr("Appearance", "Оформление"),
                [
                    ("auto", tr("System", "Системное")), ("light", tr("Light", "Светлое")),
                    ("dark", tr("Dark", "Тёмное")),
                ])
            Toggle(
                tr("Open at login", "Запускать при входе"),
                isOn: Binding(
                    get: { model.login },
                    set: { on in
                        do {
                            if on {
                                try SMAppService.mainApp.register()
                            } else {
                                try SMAppService.mainApp.unregister()
                            }
                            model.login = SMAppService.mainApp.status == .enabled
                            model.note =
                                model.login == on
                                ? ""
                                : tr(
                                    "Check Login Items in System Settings.",
                                    "Проверьте объекты входа в настройках macOS.")
                        } catch { model.note = error.localizedDescription }
                    }))
            flag("hiddenStart", tr("Start with window hidden", "Запускать со скрытым окном"))
            flag("top", tr("Always on top", "Поверх других окон"))
            flag("quitClose", tr("Quit when the window closes", "Выходить при закрытии окна"))
        }
        Section(tr("Menu bar and Dock", "Строка меню и Dock")) {
            flag("showMenu", tr("Show cup in menu bar", "Показывать чашку в строке меню"), true)
            flag(
                "dock", tr("Show in Dock while the window is open", "Показывать в Dock при открытом окне"),
                true)
            Text(
                tr(
                    "When the window is hidden or minimized, only the menu bar cup is shown.",
                    "Если окно скрыто или свёрнуто, остаётся только чашка в строке меню.")
            ).foregroundStyle(.secondary)
            Picker(
                tr("Left click on cup", "Левый клик по чашке"),
                selection: Binding(
                    get: { CupAction.selected(in: prefs) },
                    set: { set($0.rawValue, "cupAction") })
            ) {
                ForEach(CupAction.allCases, id: \.self) { action in Text(action.title).tag(action) }
            }.pickerStyle(.menu).disabled(!prefs.flag("showMenu", default: true))
            note(
                tr(
                    "A filled cup means display mode is on. A crescent means closed-lid mode is on. Right-click for the menu.",
                    "Заливка чашки — режим дисплея. Луна — работа с закрытой крышкой. Правый клик открывает меню."
                ))
        }
        Section {
            Button(tr("Restore app defaults…", "Восстановить настройки приложения…")) { model.reset = true }
                .disabled(controller.active || controller.lid.phase != .idle)
                .confirmationDialog(
                    tr(
                        "Reset preferences? Your history and login item will be preserved.",
                        "Сбросить настройки? Журнал и автозапуск при входе сохранятся."),
                    isPresented: $model.reset
                ) {
                    Button(tr("Reset", "Сбросить"), role: .destructive) {
                        controller.lid.revokeAccess()
                        for key in [
                            "accessPolicy",
                            "language", "theme", "hiddenStart", "top", "quitClose", "showMenu", "dock",
                            "clickWindow", "cupAction", "onlyAC", "autoDisplay", "displayMinutes",
                            "displayThreshold",
                            "displayAC", "duration", "auto", "protect", "lidAC", "lidThreshold", "dimLid",
                            "keepExternal", "stopOnOpen", "systemProtection", "sensors", "sensorSeconds",
                            "sensorAction",
                            "delay", "limits", "notifyHeat", "logEnabled", "logMB", "logDays",
                            "historySeconds", "temperatureGraph", "batteryGraph", "activeHistory", "delta",
                        ] + EventKind.allCases.map(\.key) { prefs.removeObject(forKey: key) }
                        controller.lid.minutes = 120
                        refreshInterface()
                        model.objectWillChange.send()
                    }
                }
        }
    }

    // MARK: - Режимы и авторизация

    @ViewBuilder private var modes: some View {
        Section(tr("Both modes", "Оба режима")) {
            flag("onlyAC", tr("AC power only", "Только от сети"))
            note(
                tr(
                    "Unplugging ends affected sessions. Reconnect and start them manually.",
                    "При отключении питания выбранные режимы завершаются. После подключения запустите их вручную."
                ))
        }
        Section(tr("Keep display on", "Не гасить дисплей")) {
            flag("autoDisplay", tr("Enable at launch", "Включать при запуске"))
            choice(
                "displayMinutes", tr("Next session", "Следующий сеанс"), displayDurations, 0, durationLabel)
            flag("displayAC", tr("AC power only", "Только от сети")).disabled(prefs.bool(forKey: "onlyAC"))
            choice("displayThreshold", tr("Stop on battery at", "Отключать при заряде"), Array(0...100), 15) {
                $0 == 0 ? tr("Never", "Никогда") : "≤ \($0)%"
            }
        }
        Section(tr("Run with lid closed", "Работа с закрытой крышкой")) {
            flag("auto", tr("Request at launch", "Запрашивать при запуске"))
            LidDurationPicker(lid: controller.lid).onChange(of: controller.lid.minutes) { _, m in
                set(m, "duration")
            }
            flag("lidAC", tr("AC power only", "Только от сети")).disabled(prefs.bool(forKey: "onlyAC"))
            flag("protect", tr("Stop on low battery", "Останавливать при низком заряде"), true)
            if prefs.flag("protect", default: true) {
                choice("lidThreshold", tr("Battery threshold", "Порог заряда"), Array(1...100), 15) {
                    "≤ \($0)%"
                }
            }
            flag(
                "dimLid", tr("Turn off built-in display when alone", "Гасить экран без внешнего монитора"),
                true)
            flag("keepExternal", tr("Keep external displays on", "Не гасить внешние мониторы"))
            Text(
                tr(
                    "Prevents idle display sleep while the lid is closed and an external display is connected.",
                    "Пока крышка закрыта и подключён внешний монитор, активные экраны не гаснут при простое.")
            ).font(.caption).foregroundStyle(.secondary)
            flag("stopOnOpen", tr("End session when lid opens", "Завершать при открытии крышки"))
        }
        Section(tr("Closed-lid authorization", "Авторизация для режима крышки")) {
            Picker(
                tr("Remember authorization", "Запоминать доступ"),
                selection: Binding(
                    get: { AccessPolicy.current },
                    set: { policy in
                        controller.lid.revokeAccess()
                        set(policy.rawValue, "accessPolicy")
                    })
            ) {
                ForEach(AccessPolicy.allCases, id: \.rawValue) { policy in Text(policy.title).tag(policy) }
            }.disabled(controller.lid.phase != .idle || controller.lid.preparingAccess)
            if AccessPolicy.current == .atLaunch {
                Text(
                    tr(
                        "Starting next launch, approve once until quit. Closed-lid mode starts separately.",
                        "Со следующего запуска доступ запрашивается один раз до выхода. Режим крышки включается отдельно."
                    )
                ).foregroundStyle(.secondary)
            }
            LabeledContent(tr("Access", "Доступ"), value: accessLabel)
            if controller.lid.accessGranted {
                Button(tr("Revoke access", "Отозвать доступ")) { controller.lid.revokeAccess() }
            }
            note(
                tr(
                    "The time limit applies to new starts. Revoking access stops closed-lid mode immediately. Your password is never saved.",
                    "Срок действует для новых запусков. Отзыв доступа завершает режим крышки сразу. Пароль не сохраняется."
                ))
        }
    }

    private var accessLabel: String {
        if controller.lid.phase == .stopping { return tr("Restoring sleep", "Восстановление сна") }
        if controller.lid.phase == .waiting || controller.lid.preparingAccess {
            return tr("Waiting for authorization", "Ожидание подтверждения")
        }
        if controller.lid.accessGranted {
            if let end = controller.lid.accessUntil {
                return tr("Until ", "До ") + end.formatted(date: .omitted, time: .standard)
            }
            return AccessPolicy.untilQuit.title
        }
        return controller.lid.phase == .running
            ? tr("Current session only", "Только текущий сеанс") : tr("Not granted", "Не предоставлен")
    }

    // MARK: - Защита от перегрева

    @ViewBuilder private var temperature: some View {
        Section(tr("System assessment", "Системная оценка")) {
            LabeledContent("macOS", value: thermalName(controller.temperature.thermalState))
            flag(
                "systemProtection",
                tr("Stop both modes on high thermal load", "Завершать оба режима при сильном нагреве"), true)
            note(
                tr(
                    "Uses system notifications, no sensor polling. This switch only controls how this app responds to serious and critical states.",
                    "Уведомления macOS без опроса датчиков. Переключатель меняет только реакцию приложения на состояния serious и critical."
                ))
        }
        Section {
            flag("sensors", tr("Experimental sensor readings", "Экспериментальные датчики"))
            Label(
                tr(
                    "Unofficial interface. Values can be inaccurate, stale or missing. Keep system protection enabled.",
                    "Неофициальный интерфейс. Возможны ошибочные, устаревшие и пропущенные показания. Лучше оставить системную защиту включённой."
                ), systemImage: "exclamationmark.triangle.fill"
            )
            .foregroundStyle(.orange).font(.callout).fixedSize(horizontal: false, vertical: true)
            if prefs.bool(forKey: "sensors") {
                let seconds = max(5, prefs.number("sensorSeconds", 30))
                note(
                    tr(
                        "The app checks temperatures every \(seconds) seconds. Turn this off to reduce background work. The app will stop checking your temperature limits.",
                        "Приложение проверяет температуру каждые \(seconds) с. Если выключить датчики, фоновая нагрузка снизится, но приложение перестанет следить за заданными пределами температуры."
                    ))
                choice(
                    "sensorSeconds", tr("Check every", "Как часто проверять"), [5, 15, 30, 60, 120, 300], 30
                ) {
                    "\($0) " + tr("s", "с")
                }
                choice("delay", tr("Sustained for", "Длительность превышения"), [0, 15, 30, 60, 120], 15) {
                    "\($0) " + tr("s", "с")
                }
                note(
                    tr(
                        "If a sensor misses a reading, the countdown starts over.",
                        "Если датчик не передаст температуру, отсчёт начнётся заново."))
                choice(
                    "sensorAction", tr("When a limit is reached", "При достижении порога"),
                    SensorAction.allCases.map(\.rawValue), SensorAction.stopBoth.rawValue
                ) { SensorAction(rawValue: $0)?.title ?? SensorAction.stopLid.title }
                flag("notifyHeat", tr("Notify on sensor limit", "Уведомлять о превышении порога"))
                Button(tr("Scan now", "Проверить сейчас")) {
                    (NSApp.delegate as? AppDelegate)?.background.readSensors()
                }
                if !controller.temperature.warning.isEmpty { note(controller.temperature.warning) }
            } else {
                note(
                    tr(
                        "The app isn’t reading temperatures or checking your limits. System protection works separately.",
                        "Приложение не измеряет температуру и не проверяет заданные пределы. Системная защита работает отдельно."
                    ))
            }
        }
        if prefs.bool(forKey: "sensors") {
            Section(tr("Sensor limits · °C", "Пороги датчиков · °C")) {
                let limits = prefs.dictionary(forKey: "limits") as? [String: Double] ?? [:]
                ForEach(Set(controller.temperature.readings.keys).union(limits.keys).sorted(), id: \.self) {
                    key in
                    HStack {
                        Text(key)
                        Text(
                            controller.temperature.readings[key].map { String(format: "%.1f °C", $0) } ?? "—"
                        )
                        .foregroundStyle(.secondary)
                        Spacer()
                        Picker(
                            "",
                            selection: Binding(
                                get: { Int(limits[key] ?? 0) },
                                set: { value in
                                    var changed = limits
                                    changed[key] = value == 0 ? nil : Double(value)
                                    set(changed, "limits")
                                })
                        ) {
                            Text(tr("Off", "Выкл.")).tag(0)
                            ForEach(20...110, id: \.self) { Text("\($0) °C").tag($0) }
                        }.labelsHidden().frame(width: 110)
                    }
                }
            }
        }
    }

    // MARK: - Журнал и хранение данных

    @ViewBuilder private var logging: some View {
        let on = prefs.flag("logEnabled", default: true)
        Section(tr("Event log", "Журнал событий")) {
            JournalPrivacyNote()
            flag("logEnabled", tr("Event log and history", "Журнал и история"), true)
            note(
                tr(
                    "If you turn off logging, the app keeps existing entries and stops adding new ones. Protection stays active.",
                    "Если выключить журнал, новые записи не появятся. Старые записи сохранятся. Настройки защиты не изменятся."
                ))
            flag(
                "temperatureGraph",
                tr("Record temperatures for charts", "Записывать температуру для графиков")
            ).disabled(!on || !prefs.bool(forKey: "sensors"))
            if !prefs.bool(forKey: "sensors") {
                note(
                    tr(
                        "Temperature recording needs experimental sensors.",
                        "Для записи температуры включите экспериментальные датчики."))
            }
            flag("batteryGraph", tr("Record charge for charts", "Записывать заряд для графиков")).disabled(
                !on)
            choice(
                "historySeconds", tr("Save every", "Интервал записи"), [60, 300, 600, 900, 1800, 3600], 300
            ) { "\($0/60) " + tr("min", "мин") }.disabled(!on)
            choice("delta", tr("Temperature change", "Изменение температуры"), [0, 1, 2, 5, 10], 0) {
                $0 == 0 ? tr("Every sample", "Все показания") : "≥ \($0) °C"
            }.disabled(!on)
            flag("activeHistory", tr("Record only during sessions", "Запись только во время сеансов"), true)
                .disabled(!on)
            let plan = BackgroundSchedule(prefs, active: true)
            let writes = plan.historySeconds.map { 3600 / $0 } ?? 0
            note(
                tr(
                    "Up to \(writes) sample rows per active hour. Both graphs share a single write. Turning both off removes the recording timer. Charts render only when opened.",
                    "До \(writes) записей замеров за час работы. Оба графика используют одну запись. Выключите оба, чтобы убрать таймер записи. Графики строятся только при просмотре."
                ))
        }
        Section(tr("Event categories", "Категории событий")) {
            ForEach(EventKind.allCases) { kind in flag(kind.key, kind.title, kind != .diagnostic) }
        }.disabled(!on)
        Section(tr("Automatic cleanup", "Автоочистка")) {
            choice("logDays", tr("Retention", "Срок хранения"), [1, 3, 7, 14, 30, 90], 7) {
                "\($0) " + tr("days", "дн.")
            }
            choice("logMB", tr("Size limit", "Лимит размера"), [1, 5, 10, 25, 50, 100], 10) {
                "\($0) " + tr("MB", "МБ")
            }
            note(
                tr(
                    "Reducing limits may delete older entries immediately. Export important data first.",
                    "Уменьшение лимитов может сразу удалить старые записи. Сначала экспортируйте важные данные."
                ))
        }.disabled(!on)
    }
}
