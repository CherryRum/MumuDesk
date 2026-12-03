import Foundation

final class Library {
    private let store: HistoryStore
    private let queue = DispatchQueue(label: "com.cherryrum.mumudesk.history", qos: .userInitiated)
    var onError: (String) -> Void = { _ in }

    init(directory: URL) throws { store = try HistoryStore(directory: directory) }

    func perform<T>(_ operation: @escaping (HistoryStore) throws -> T, then: @escaping (T) -> Void = { _ in }) {
        queue.async {
            do {
                let result = try operation(self.store)
                DispatchQueue.main.async { then(result) }
            } catch {
                DispatchQueue.main.async { self.onError(error.localizedDescription) }
            }
        }
    }

    func drain() { queue.sync {} }
}
