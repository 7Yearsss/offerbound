import CoreSpotlight
import UniformTypeIdentifiers
import OfferboundCore

/// Puts the active track's topics in Spotlight, so "isolation levels" on the Home Screen opens that topic.
/// The index is rebuilt whenever the role changes; it holds only bundled content, never answers.
enum SpotlightIndex {
    static let domain = "topics"

    @MainActor
    static func rebuild(model: AppModel) {
        let library = model.library
        // Plain Sendable values cross into the task; the non-Sendable index items are made and used inside it.
        let entries: [(domain: String, point: ContentBundle.Point)] = library.practiceDomains(for: model.trackID).flatMap { domain in
            domain.points.filter(\.available).compactMap { entry in library.point(entry.id).map { (domain.title, $0) } }
        }
        Task.detached(priority: .utility) {
            let items = entries.map { entry in
                let attributes = CSSearchableItemAttributeSet(contentType: .text)
                attributes.title = entry.point.title
                attributes.contentDescription = entry.point.card.summary
                attributes.keywords = [entry.domain] + entry.point.questions.prefix(3).map(\.prompt)
                return CSSearchableItem(uniqueIdentifier: entry.point.id, domainIdentifier: Self.domain, attributeSet: attributes)
            }
            let index = CSSearchableIndex.default()
            try? await index.deleteSearchableItems(withDomainIdentifiers: [Self.domain])
            try? await index.indexSearchableItems(items)
        }
    }

    /// The topic id a Spotlight tap carries, if this activity came from one.
    static func pointID(from activity: NSUserActivity) -> String? {
        activity.userInfo?[CSSearchableItemActivityIdentifier] as? String
    }
}
