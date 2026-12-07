import Foundation
import Observation

@MainActor
@Observable
final class OpenedTopicsStore {
    private let defaults: UserDefaults
    private let key = "opened-topics-v1"
    private let maximumCount = 1_000

    private(set) var openedIDs: Set<String> = []

    @ObservationIgnored private var orderedIDs: [String] = []
    @ObservationIgnored private var lastEncodedData = Data()
    @ObservationIgnored private var isWritingDefaults = false
    @ObservationIgnored private var defaultsObservation: DefaultsObservation?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let data = defaults.data(forKey: key) ?? Data()
        load(from: data)
        defaultsObservation = DefaultsObservation(defaults: defaults) { [weak self] in
            self?.syncFromDefaultsIfNeeded()
        }
    }

    func contains(_ key: String) -> Bool {
        openedIDs.contains(key)
    }

    func markOpened(_ key: String) {
        guard !openedIDs.contains(key) else { return }
        openedIDs.insert(key)
        orderedIDs.append(key)
        if orderedIDs.count > maximumCount {
            let overflow = orderedIDs.count - maximumCount
            for removed in orderedIDs.prefix(overflow) {
                openedIDs.remove(removed)
            }
            orderedIDs.removeFirst(overflow)
        }
        persist()
    }

    func reset() {
        isWritingDefaults = true
        defaults.removeObject(forKey: key)
        isWritingDefaults = false
        lastEncodedData = Data()
        orderedIDs = []
        openedIDs = []
    }

    private func load(from data: Data) {
        lastEncodedData = data
        let decoded = (try? JSONDecoder().decode([String].self, from: data)) ?? []
        if decoded.count > maximumCount {
            orderedIDs = Array(decoded.suffix(maximumCount))
        } else {
            orderedIDs = decoded
        }
        openedIDs = Set(orderedIDs)
    }

    private func syncFromDefaultsIfNeeded() {
        guard !isWritingDefaults else { return }
        let data = defaults.data(forKey: key) ?? Data()
        guard data != lastEncodedData else { return }
        load(from: data)
    }

    private func persist() {
        let encoded = (try? JSONEncoder().encode(orderedIDs)) ?? Data()
        lastEncodedData = encoded
        isWritingDefaults = true
        defaults.set(encoded, forKey: key)
        isWritingDefaults = false
    }
}
