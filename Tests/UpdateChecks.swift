import Foundation

extension Tests {
    @MainActor
    static func testUpdateCheck() async {
        let checker = GitHubUpdateChecker()
        precondition(checker.task == nil && checker.result == nil)
        let (started, signal) = AsyncStream<Void>.makeStream()
        checker.start(installed: 9) { _ in
            signal.yield()
            try await Task.sleep(for: .seconds(5))
            throw URLError(.timedOut)
        }
        let pending = checker.task!
        for await _ in started { break }
        checker.start(installed: 9) { _ in preconditionFailure("Повторный запрос во время проверки") }
        precondition(checker.task == pending)
        checker.cancel()
        await pending.value
        precondition(pending.isCancelled && checker.task == nil && checker.result == nil)

        let release = #"{"tag_name":"v10","draft":false,"prerelease":false,"html_url":"https://example.org"}"#
        func check(
            _ installed: Int?, body: String, status: Int = 200, expected: GitHubUpdateChecker.Result
        ) async {
            checker.start(installed: installed) { request in
                precondition(request.httpMethod == "GET")
                precondition(
                    request.url?.absoluteString
                        == "https://api.github.com/repos/andaril/a1-keep-awake/releases/latest")
                let response = HTTPURLResponse(
                    url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
                return (Data(body.utf8), response)
            }
            await checker.task?.value
            precondition(checker.task == nil && checker.result == expected)
        }

        let url = URL(string: "https://github.com/andaril/a1-keep-awake/releases/tag/v10")!
        await check(9, body: release, expected: .available(tag: "v10", url: url))
        await check(10, body: release, expected: .upToDate)
        await check(11, body: release, expected: .upToDate)
        await check(nil, body: release, expected: .failed)
        await check(9, body: release, status: 403, expected: .failed)
        await check(9, body: release, status: 503, expected: .failed)
        await check(9, body: "<html>", expected: .failed)
        for tag in ["10", "v0", "v010", "v10.1", "v10-beta", "v10/other"] {
            await check(9, body: release.replacingOccurrences(of: "v10", with: tag), expected: .failed)
        }
        for key in ["draft", "prerelease"] {
            let body = release.replacingOccurrences(of: "\(key)\":false", with: "\(key)\":true")
            await check(9, body: body, expected: .failed)
        }
        for code in [URLError.timedOut, .notConnectedToInternet, .cannotFindHost] {
            checker.start(installed: 9) { _ in throw URLError(code) }
            await checker.task?.value
            precondition(checker.result == .failed)
        }
        print("Проверены версии GitHub, ссылка на релиз, ошибки сети и тайм-аут")
    }
}
