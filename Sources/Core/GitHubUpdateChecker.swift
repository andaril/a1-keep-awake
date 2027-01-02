import Combine
import Foundation

@MainActor
final class GitHubUpdateChecker: ObservableObject {
    enum Result: Equatable {
        case available(tag: String, url: URL)
        case upToDate
        case failed
    }

    private struct Release: Decodable {
        let tagName: String
        let draft: Bool
        let prerelease: Bool
    }

    @Published private(set) var result: Result?
    @Published private(set) var task: Task<Void, Never>?

    func start(
        installed: Int? = AppIdentity.buildNumber,
        load: @escaping (URLRequest) async throws -> (Data, URLResponse) = { try await fetch($0) }
    ) {
        guard task == nil else { return }
        result = nil
        task = Task {
            let response = await Self.check(installed: installed, load: load)
            guard !Task.isCancelled else { return }
            result = response
            task = nil
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
    }

    private nonisolated static func check(
        installed: Int?, load: (URLRequest) async throws -> (Data, URLResponse)
    ) async -> Result {
        guard !Task.isCancelled, let installed,
            let endpoint = URL(string: "https://api.github.com/repos/andaril/a1-keep-awake/releases/latest")
        else { return .failed }
        var request = URLRequest(url: endpoint)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("a1-keep-awake", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await load(request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { return .failed }
            let decoder = JSONDecoder()
            decoder.keyDecodingStrategy = .convertFromSnakeCase
            let release = try decoder.decode(Release.self, from: data)
            guard !release.draft, !release.prerelease,
                let number = Int(release.tagName.dropFirst()), number > 0, release.tagName == "v\(number)"
            else { return .failed }
            guard number > installed else { return .upToDate }

            // Ссылку собираем только из адреса нашего репозитория и проверенного номера.
            guard let url = URL(string: "https://github.com/andaril/a1-keep-awake/releases/tag/v\(number)")
            else { return .failed }
            return .available(tag: release.tagName, url: url)
        } catch {
            return .failed
        }
    }

    nonisolated static func fetch(
        _ request: URLRequest, config: URLSessionConfiguration = .ephemeral
    ) async throws -> (Data, URLResponse) {
        config.waitsForConnectivity = false
        config.timeoutIntervalForRequest = 5
        config.timeoutIntervalForResource = 10
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        return try await session.data(for: request)
    }
}
