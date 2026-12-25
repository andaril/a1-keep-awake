import Combine
import Foundation

struct Event: Identifiable, Codable {
    let id: UUID
    let date: Date
    let text: String
}

/// Новые события идут первыми. В тестах можно передать nil и не писать в настройки.
final class Journal: ObservableObject {
    @Published private(set) var entries: [Event]
    private let store: UserDefaults?
    private let key = "awakeHistory"

    init(store: UserDefaults? = .standard) {
        self.store = store
        entries = store?.data(forKey: key).flatMap { try? JSONDecoder().decode([Event].self, from: $0) } ?? []
    }

    func record(_ text: String) {
        entries.insert(Event(id: UUID(), date: Date(), text: text), at: 0)
        if entries.count > 200 { entries.removeLast() }
        if let store, let data = try? JSONEncoder().encode(entries) {
            store.set(data, forKey: key)
        }
    }

    func clear() {
        entries = []
        store?.removeObject(forKey: key)
    }
}
