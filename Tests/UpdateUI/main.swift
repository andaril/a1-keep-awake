import AppKit
import SwiftUI

// URLSession выполняет настоящий запрос через локальный протокол без выхода в сеть.
// Первый запрос остаётся без ответа до отмены, остальные завершаются ошибкой сети.
private final class OfflineGitHub: URLProtocol {
    @MainActor static var requests = 0
    @MainActor static var stopped = false

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        precondition(request.url?.host == "api.github.com")
        Task { @MainActor in
            Self.requests += 1
            if Self.requests > 1 {
                client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            }
        }
    }

    override func stopLoading() {
        Task { @MainActor in Self.stopped = true }
    }
}

// Сохраняем действие настоящей кнопки SwiftUI и её положение в окне.
// События мыши в другие приложения не отправляются.
private struct ButtonProbe: PrimitiveButtonStyle {
    struct State: Equatable {
        let frame: CGRect
        let enabled: Bool
    }

    @Environment(\.isEnabled) var enabled
    let record: (CGRect, Bool, @escaping () -> Void) -> Void

    func makeBody(configuration: Configuration) -> some View {
        Button(configuration).buttonStyle(.automatic)
            .background {
                GeometryReader { proxy in
                    let state = State(frame: proxy.frame(in: .global), enabled: enabled)
                    Color.clear.onChange(of: state, initial: true) { _, value in
                        record(value.frame, value.enabled, configuration.trigger)
                    }
                }
            }
    }
}

@MainActor
private final class UpdateWindowTest {
    let controller = SleepModeController(journal: Journal(store: nil))
    var checker: GitHubUpdateChecker?
    var requests: Int { OfflineGitHub.requests }
    var press: (() -> Void)?
    var frame = CGRect.zero
    var enabled = false

    func start(_ checker: GitHubUpdateChecker) {
        self.checker = checker
        checker.start(installed: 9) { request in
            let config = URLSessionConfiguration.ephemeral
            config.protocolClasses = [OfflineGitHub.self]
            return try await GitHubUpdateChecker.fetch(request, config: config)
        }
    }

    func wait(_ message: String, until condition: () -> Bool) async {
        let deadline = ContinuousClock.now + .seconds(3)
        while !condition() {
            precondition(ContinuousClock.now < deadline, message)
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    func run() async {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 750, height: 610),
            styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        window.alphaValue = 0
        window.ignoresMouseEvents = true
        let root = MainView(controller: controller, refreshInterface: {})
            .environment(\.checkForUpdates, start)
            .buttonStyle(
                ButtonProbe { [self] rect, active, action in
                    // В «Статусе» исключаем кнопки карточек, в «О программе» ищем кнопку в форме.
                    guard !rect.isEmpty, rect.minX > 214,
                        (rect.minY < 66) == (controller.page == .status)
                    else { return }
                    frame = rect
                    enabled = active
                    press = action
                })
        let view = NSHostingView(rootView: root)
        view.sizingOptions = []
        window.contentView = view
        window.orderBack(nil)
        defer { window.orderOut(nil) }

        await wait("Нет кнопки в заголовке «Статус»") { press != nil && enabled }
        precondition(abs(frame.maxX - (view.bounds.width - 20)) < 1)
        precondition(requests == 0 && checker == nil)
        let initial = frame
        let deadline = ContinuousClock.now + .seconds(3)
        press!()
        await wait("Запрос не начался или кнопка осталась активной") { requests == 1 && !enabled }
        precondition(!OfflineGitHub.stopped && frame == initial)
        let task = checker!.task!

        // Пока GitHub молчит, окно обязано перерисоваться до сетевого тайм-аута.
        window.setContentSize(NSSize(width: 890, height: 610))
        await wait("При ожидании GitHub окно не перерисовалось") { abs(frame.maxX - 870) < 1 }
        precondition(!enabled && !task.isCancelled && !OfflineGitHub.stopped)
        precondition(ContinuousClock.now < deadline, "Проверка обновлений задержала главный поток")

        press = nil
        frame = .zero
        controller.page = .about
        await wait("Переход в «О программе» заблокирован") { press != nil && enabled }
        await wait("Запрос не отменён") { task.isCancelled && OfflineGitHub.stopped }
        precondition(checker?.result == nil && requests == 1)
        press!()
        await wait("Офлайн-проверка не завершилась") { requests == 2 && checker?.result == .failed }
        await wait("Кнопка недоступна после ошибки") { enabled }
        press!()
        await wait("Повторная проверка не запустилась") { requests == 3 && checker?.result == .failed }
        print(
            "Проверены кнопки обновления (\(russian ? "ru" : "en")), перерисовка, отмена и повтор после ошибки"
        )
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
UserDefaults.standard.setVolatileDomain(
    ["language": CommandLine.arguments.last == "en" ? "en" : "ru", "sensors": false, "logEnabled": false],
    forName: UserDefaults.argumentDomain)
// Сработает и при блокировке главного потока.
DispatchQueue.global().asyncAfter(deadline: .now() + 15) {
    fatalError("Окно не отвечает во время проверки обновлений")
}
Task { @MainActor in
    await UpdateWindowTest().run()
    exit(0)
}
app.run()
