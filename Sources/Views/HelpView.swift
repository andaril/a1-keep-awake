import SwiftUI

struct GuideView: View {
    var body: some View {
        Form {
            Section(tr("Keep display on", "Не гасить дисплей")) {
                Text(
                    tr(
                        "The screen stays on while idle. Closing the lid pauses this mode, but its timer keeps running.",
                        "Экран не гаснет при бездействии. При закрытии крышки режим приостанавливается, а таймер продолжает отсчёт."
                    ))
            }
            Section(tr("Run with lid closed", "Работа с закрытой крышкой")) {
                Text(
                    tr(
                        "Wait for “Ready to close the lid”. Your Mac stays awake. Without an external display, the app requests display sleep.",
                        "Дождитесь сообщения «Можно закрыть крышку». Mac продолжит работу. Если внешний монитор не подключён, приложение попытается погасить встроенный экран."
                    ))
                Label(
                    tr(
                        "Never put a running MacBook in a closed bag.",
                        "Не кладите работающий MacBook в закрытую сумку."),
                    systemImage: "exclamationmark.triangle")
            }
            Section(tr("When sessions end", "После завершения")) {
                Text(
                    tr(
                        "Each mode has its own timer. When it ends, the app releases its sleep restriction.",
                        "У каждого режима свой таймер. По его окончании приложение снимает соответствующий запрет сна."
                    ))
                DisclosureGroup(tr("Restore sleep after a crash", "Как восстановить сон после сбоя")) {
                    Text(
                        tr(
                            "Run pmset -g in Terminal. Use the command below only if SleepDisabled is 1 and no other app needs it.",
                            "В Терминале выполните pmset -g. Используйте команду ниже, только если SleepDisabled равен 1 и другим приложениям запрет сна не нужен."
                        ))
                    Text("sudo pmset -a disablesleep 0").font(.body.monospaced()).textSelection(.enabled)
                }
            }
        }.formStyle(.grouped)
    }
}

private final class HelpPage: ObservableObject {
    @Published var query = ""
    @Published var profiles = [String: [String: String]]()
    @Published var blockers = ""
    @Published var all = false
    func refresh(_ page: Page) {
        guard page == .help || page == .blockers else { return }
        let showBlockers = page == .blockers
        DispatchQueue.global(qos: .utility).async {
            if showBlockers {
                let text = PowerReport.read(["-g", "assertions"])
                DispatchQueue.main.async { self.blockers = text }
            } else {
                var values = PowerReport.parse(PowerReport.read(["-g", "custom"]))
                let global = PowerReport.parse(PowerReport.read(["-g"]))
                values["SleepDisabled"] = [
                    "global": global["SleepDisabled"]?["global"] ?? (global.isEmpty ? "—" : "0")
                ]
                DispatchQueue.main.async { self.profiles = values }
            }
        }
    }
}

struct HelpView: View {
    let page: Page
    @StateObject private var model = HelpPage()
    var manual: [String: String] {
        let binary = tr("0 off · 1 on. ", "0 выкл. · 1 вкл. ")
        let delay = tr(
            " Minutes of inactivity, 0 disables the timer.", " Минуты бездействия, 0 отключает таймер.")
        return [
            "sleep": tr("System sleep.", "Переход Mac в сон.") + delay,
            "displaysleep": tr("Display sleep.", "Отключение экрана.") + delay,
            "disksleep": tr("Spin down hard drives.", "Остановка вращения дисков.") + delay,
            "Sleep On Power Button": binary
                + tr("Sleep on power button press.", "Переход в сон при нажатии кнопки питания."),
            "networkoversleep": tr(
                "Visibility of shared services during sleep. Model dependent.",
                "Видимость сетевых служб во сне. Зависит от модели."),
            "womp": binary
                + tr("Wake on Ethernet magic packet.", "Пробуждение сетевым пакетом Ethernet."),
            "powernap": binary
                + tr(
                    "Allow supported maintenance during sleep.",
                    "Фоновые задачи во сне на поддерживаемых Mac."),
            "standby": binary + tr("Allow delayed hibernation.", "Отложенный переход к гибернации."),
            "hibernatemode": tr(
                "0 keeps RAM powered, 3 also saves a copy to disk, 25 saves to disk and powers RAM down. Model dependent. Do not change casually.",
                "0 — питание памяти, 3 — дополнительно копия на диске, 25 — копия на диске и отключение памяти. Зависит от модели. Не меняйте без необходимости."
            ),
            "hibernatefile": tr("Path to the system sleep image.", "Путь к файлу сохранения памяти."),
            "ttyskeepawake": binary
                + tr(
                    "Active terminal sessions prevent idle sleep.",
                    "Активные терминалы могут мешать сну при бездействии."),
            "SleepDisabled": binary
                + tr(
                    "System-wide sleep restriction used by closed-lid mode. Absent normally means 0.",
                    "Общий запрет сна для режима крышки. Отсутствие параметра обычно означает 0."),
            "tcpkeepalive": binary
                + tr(
                    "Maintain eligible network connections during sleep.",
                    "Поддержание сетевых соединений во сне."),
            "lessbright": binary
                + tr("Reduce brightness on battery.", "Уменьшение яркости на аккумуляторе."),
            "lowpowermode": binary + tr("Low power mode.", "Режим энергосбережения."),
            "powermode": tr(
                "0 automatic, 1 low power, 2 high power on supported Macs.",
                "0 авто, 1 энергосбережение, 2 высокая мощность на поддерживаемых Mac."),
            "standbydelayhigh": tr(
                "Seconds before standby above the charge threshold.",
                "Секунды до гибернации выше порога заряда."),
            "standbydelaylow": tr(
                "Seconds before standby at low charge.", "Секунды до гибернации при низком заряде."),
            "highstandbythreshold": tr(
                "Battery threshold in percent, 0–100.", "Граница высокого заряда в процентах, 0–100."),
            "autopoweroff": binary
                + tr(
                    "Enter a lower power state when supported.",
                    "Переход в глубокий сон, если поддерживается."),
            "autopoweroffdelay": tr(
                "Delay in seconds before automatic power down.", "Задержка глубокого сна в секундах."),
            "acwake": binary + tr("Wake on power source change.", "Пробуждение при смене питания."),
            "lidwake": binary + tr("Wake on lid opening.", "Пробуждение при открытии крышки."),
            "proximitywake": binary
                + tr("Allow wake from nearby devices.", "Пробуждение устройствами поблизости."),
            "autorestart": binary + tr("Restart after power failure.", "Перезапуск после сбоя питания."),
            "displaysleepnow": tr(
                "A command to sleep all displays, not a stored timeout.",
                "Команда отключения всех дисплеев без изменения таймера."),
        ]
    }
    var body: some View {
        VStack {
            Form {
                if page == .help || page == .blockers {
                    Button {
                        model.refresh(page)
                    } label: {
                        Label(tr("Refresh", "Обновить"), systemImage: "arrow.clockwise")
                    }
                }
                switch page {
                case .help: profiles
                case .blockers:
                    Text(
                        tr(
                            "Live macOS assertions at last refresh. Idle sleep and lid sleep are different. Check SleepDisabled in Power as well.",
                            "Снимок блокировок при последнем обновлении. Сон от бездействия и при закрытии крышки различаются. Проверьте также SleepDisabled в разделе питания."
                        ))
                    Button(tr("Copy diagnostics", "Скопировать диагностику")) {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(model.blockers, forType: .string)
                    }
                    Text(model.blockers).font(.caption.monospaced()).textSelection(.enabled).fixedSize(
                        horizontal: false, vertical: true)
                case .commands:
                    ForEach(
                        [
                            "pmset -g", "pmset -g custom", "pmset -g cap", "pmset -g assertions",
                            "pmset -g log", "man pmset",
                        ], id: \.self
                    ) { command in
                        VStack(alignment: .leading) {
                            Text(command).font(.body.monospaced()).textSelection(.enabled)
                            Text(commandHelp(command)).foregroundStyle(.secondary)
                        }
                    }
                default:
                    HStack {
                        Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 80, height: 80)
                        VStack(alignment: .leading) {
                            Text(AppIdentity.name).font(.title2.bold())
                            Text("© 2026 andaril · MIT")
                        }
                    }
                    LabeledContent(
                        tr("Version", "Версия"),
                        value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString")
                            as? String ?? "—")
                    Text(ProcessInfo.processInfo.operatingSystemVersionString)
                    Text("Apple silicon · arm64")
                    if let url = Bundle.main.url(forResource: "LICENSE", withExtension: nil),
                        let text = try? String(contentsOf: url, encoding: .utf8)
                    {
                        DisclosureGroup(tr("License", "Лицензия")) { Text(text).textSelection(.enabled) }
                    }
                }
            }.formStyle(.grouped)
        }.onAppear { model.refresh(page) }
    }
    func commandHelp(_ command: String) -> String {
        switch command {
        case "pmset -g": return tr("Current settings", "Текущие параметры")
        case "pmset -g custom": return tr("Saved power profiles", "Сохранённые профили питания")
        case "pmset -g cap": return tr("Supported features", "Поддерживаемые функции")
        case "pmset -g assertions": return tr("Active sleep restrictions", "Активные запреты сна")
        case "pmset -g log": return tr("Sleep and wake history", "История сна и пробуждений")
        default: return tr("Local system manual", "Встроенная справка macOS")
        }
    }
    @ViewBuilder var profiles: some View {
        TextField(tr("Search parameters", "Поиск параметров"), text: $model.query)
        Toggle(
            tr("Include entries absent from this Mac", "Показывать параметры, которых нет на этом Mac"),
            isOn: $model.all)
        let descriptions = manual
        let keys = Set(model.profiles.keys).union(model.all ? Array(descriptions.keys) : [])
        ForEach(
            keys.sorted().filter {
                model.query.isEmpty || $0.localizedCaseInsensitiveContains(model.query)
                    || descriptions[$0]?.localizedCaseInsensitiveContains(model.query) == true
            },
            id: \.self
        ) { key in
            let profile = model.profiles[key] ?? [:]
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(key).font(.body.monospaced())
                    Spacer()
                    if let value = profile["global"] {
                        Text(tr("Global", "Общий") + " · " + value)
                    } else {
                        Label(profile["ac"] ?? "—", systemImage: "bolt")
                        Label(profile["battery"] ?? "—", systemImage: "battery.75percent")
                    }
                }.textSelection(.enabled)
                Text(
                    descriptions[key]
                        ?? tr(
                            "Model-specific parameter. See man pmset.",
                            "Параметр зависит от модели. Подробнее в man pmset.")
                )
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 3)
        }
    }
}
