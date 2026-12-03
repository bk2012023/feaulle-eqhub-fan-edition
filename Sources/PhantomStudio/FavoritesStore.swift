import Foundation
import Combine

@MainActor
final class FavoritesStore: ObservableObject {
    @Published private var identifiers: Set<String>
    private let defaults: UserDefaults
    private let storageKey = "favoritePresets.v1"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        identifiers = Set(defaults.stringArray(forKey: storageKey) ?? [])
    }

    func contains(_ selection: SoundSelection, productID: Int) -> Bool {
        guard let key = key(for: selection, productID: productID) else { return false }
        return identifiers.contains(key)
    }

    func toggle(_ selection: SoundSelection, productID: Int) {
        guard let key = key(for: selection, productID: productID) else { return }
        if identifiers.contains(key) { identifiers.remove(key) } else { identifiers.insert(key) }
        defaults.set(identifiers.sorted(), forKey: storageKey)
    }

    private func key(for selection: SoundSelection, productID: Int) -> String? {
        switch selection {
        case .online(let id): return "\(productID)/preset/\(id)"
        case .personal, .local: return nil
        }
    }
}
