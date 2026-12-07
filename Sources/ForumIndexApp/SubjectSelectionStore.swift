import ForumIndexCore
import Foundation
import Observation

@MainActor
@Observable
final class SubjectSelectionStore {
    private static let defaultSubjectSlugs = [
        "for_you", "trending", "ai", "technology", "creative", "markets", "opensource", "jobs", "gaming",
        "audio", "community", "web-dev", "sport", "lifestyle", "science"
    ]

    private let defaults: UserDefaults
    private let key = "selected-subjects-v1"
    private(set) var selection: SubjectSelection?

    @ObservationIgnored private var lastEncodedData = Data()
    @ObservationIgnored private var isWritingDefaults = false
    @ObservationIgnored private var defaultsObservation: DefaultsObservation?
    @ObservationIgnored private var cachedAvailable: [ReaderDestination] = []
    @ObservationIgnored private var cachedForYouEligible = false
    @ObservationIgnored private var cachedSelection: SubjectSelection?
    @ObservationIgnored private var cachedVisible: [ReaderDestination] = []
    @ObservationIgnored private var hasCachedVisible = false

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let data = defaults.data(forKey: key) ?? Data()
        lastEncodedData = data
        selection = SubjectSelection.load(from: data)
        defaultsObservation = DefaultsObservation(defaults: defaults) { [weak self] in
            self?.syncFromDefaultsIfNeeded()
        }
    }

    func reset() {
        isWritingDefaults = true
        defaults.removeObject(forKey: key)
        isWritingDefaults = false
        lastEncodedData = Data()
        hasCachedVisible = false
        selection = nil
    }

    func visibleDestinations(in available: [ReaderDestination], forYouEligible: Bool) -> [ReaderDestination] {
        let currentSelection = selection
        if hasCachedVisible,
           cachedForYouEligible == forYouEligible,
           cachedSelection == currentSelection,
           cachedAvailable == available {
            return cachedVisible
        }
        guard !available.isEmpty else {
            cachedAvailable = available
            cachedForYouEligible = forYouEligible
            cachedSelection = currentSelection
            cachedVisible = []
            hasCachedVisible = true
            return []
        }

        var savedIDs = currentSelection?.orderedIDs ?? []
        if !savedIDs.isEmpty, forYouEligible, currentSelection?.forYouIntroduced != true {
            savedIDs.removeAll { $0 == ReaderDestination.forYou.id }
            savedIDs.insert(ReaderDestination.forYou.id, at: 0)
        }
        var selectionWithFeeds = SubjectSelection(
            orderedIDs: savedIDs.isEmpty ? defaultSubjectIDs(in: available) : savedIDs,
            introducedFeedIDs: currentSelection?.introducedFeedIDs
        )
        selectionWithFeeds.introduceFeeds(available.filter(\.isDiscovered).map(\.id))
        let orderedIDs = selectionWithFeeds.orderedIDs
        let destinationsByID = Dictionary(uniqueKeysWithValues: available.map { ($0.id, $0) })
        let resolved = orderedIDs.compactMap { destinationsByID[$0] }
        let result = resolved.isEmpty ? [available[0]] : resolved

        cachedAvailable = available
        cachedForYouEligible = forYouEligible
        cachedSelection = currentSelection
        cachedVisible = result
        hasCachedVisible = true
        return result
    }

    func introduceDiscoveredFeeds(_ ids: [String], available: [ReaderDestination]) {
        guard !ids.isEmpty else { return }
        var updated = selection ?? SubjectSelection(orderedIDs: defaultSubjectIDs(in: available))
        updated.introduceFeeds(ids)
        guard updated != selection else { return }
        save(updated)
    }

    func introduceForYouIfNeeded(forYouEligible: Bool) {
        guard forYouEligible,
              var updated = selection,
              !updated.orderedIDs.isEmpty,
              updated.forYouIntroduced != true else { return }
        updated.orderedIDs.removeAll { $0 == ReaderDestination.forYou.id }
        updated.orderedIDs.insert(ReaderDestination.forYou.id, at: 0)
        updated.forYouIntroduced = true
        save(updated)
    }

    func applySelection(
        _ ids: [String],
        available: [ReaderDestination],
        forYouEligible: Bool,
        selectedID: String?
    ) -> ReaderDestination? {
        let availableIDs = Set(available.map(\.id))
        var seen = Set<String>()
        let resolved = ids.filter { availableIDs.contains($0) && seen.insert($0).inserted }
        guard !resolved.isEmpty else { return nil }
        let previous = selection
        var saved = resolved
        // Keep a temporarily unavailable feed in its saved position.
        if !forYouEligible,
           let index = previous?.orderedIDs.firstIndex(of: ReaderDestination.forYou.id) {
            saved.insert(ReaderDestination.forYou.id, at: min(index, saved.count))
        }
        let updated = SubjectSelection(
            orderedIDs: saved,
            forYouIntroduced: forYouEligible || previous?.forYouIntroduced == true,
            introducedFeedIDs: Array(Set(previous?.introducedFeedIDs ?? [])
                .union(available.filter(\.isDiscovered).map(\.id))).sorted()
        )
        save(updated)
        guard let selectedID, !resolved.contains(selectedID) else { return nil }
        return available.first(where: { $0.id == resolved[0] })
    }

    private func defaultSubjectIDs(in available: [ReaderDestination]) -> [String] {
        Self.defaultSubjectSlugs.compactMap { slug in
            available.first { !$0.isDiscovered && $0.slug.caseInsensitiveCompare(slug) == .orderedSame }?.id
        }
    }

    private func syncFromDefaultsIfNeeded() {
        guard !isWritingDefaults else { return }
        let data = defaults.data(forKey: key) ?? Data()
        guard data != lastEncodedData else { return }
        lastEncodedData = data
        hasCachedVisible = false
        selection = SubjectSelection.load(from: data)
    }

    private func save(_ updated: SubjectSelection) {
        let encoded = updated.data
        lastEncodedData = encoded
        hasCachedVisible = false
        selection = updated
        isWritingDefaults = true
        defaults.set(encoded, forKey: key)
        isWritingDefaults = false
    }
}
