import SwiftUI
import UIKit
import AppIntents
import OfferboundCore

/// Ways into the app from outside it: Siri and Shortcuts, Spotlight, and the Home Screen
/// quick actions on the app icon. Each sets a pending route that RootView opens once it's on screen.
enum Route: String, Sendable, Equatable {
    case mock
    case upNext
}

@MainActor
@Observable
final class Router {
    static let shared = Router()
    var pending: Route?
    /// A topic to open on the Path tab, from a Spotlight result.
    var pendingPoint: String?

    @discardableResult
    func handle(_ item: UIApplicationShortcutItem) -> Bool {
        guard let route = Route(rawValue: item.type) else { return false }
        pending = route
        return true
    }

    /// The icon's quick actions, rewritten from today's plan each time the app goes to the background.
    static func updateQuickActions(model: AppModel) {
        var items: [UIApplicationShortcutItem] = []
        if let next = model.today?.upNext {
            items.append(UIApplicationShortcutItem(
                type: Route.upNext.rawValue,
                localizedTitle: next.title,
                localizedSubtitle: "\(next.minutes) min",
                icon: UIApplicationShortcutIcon(systemImageName: next.isWeak ? "arrow.counterclockwise" : "mic.fill")
            ))
        }
        items.append(UIApplicationShortcutItem(
            type: Route.mock.rawValue,
            localizedTitle: "Mock interview",
            localizedSubtitle: nil,
            icon: UIApplicationShortcutIcon(systemImageName: "person.wave.2.fill")
        ))
        UIApplication.shared.shortcutItems = items
    }
}

// MARK: - Quick actions

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        // Launched cold from a quick action.
        if let item = options.shortcutItem { Router.shared.handle(item) }
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }
}

final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    // Already running.
    func windowScene(_ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem, completionHandler: @escaping (Bool) -> Void) {
        completionHandler(Router.shared.handle(shortcutItem))
    }
}

// MARK: - Siri, Shortcuts, Spotlight

struct StartMockInterviewIntent: AppIntent {
    static let title: LocalizedStringResource = "Start a mock interview"
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        Router.shared.pending = .mock
        return .result()
    }
}

struct PracticeUpNextIntent: AppIntent {
    static let title: LocalizedStringResource = "Practise the next question"
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        Router.shared.pending = .upNext
        return .result()
    }
}

struct OfferboundShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartMockInterviewIntent(),
            phrases: [
                "Start a mock interview in \(.applicationName)",
                "Interview me with \(.applicationName)",
            ],
            shortTitle: "Mock interview",
            systemImageName: "person.wave.2.fill"
        )
        AppShortcut(
            intent: PracticeUpNextIntent(),
            phrases: [
                "Practise with \(.applicationName)",
                "Practice with \(.applicationName)",
                "Next question in \(.applicationName)",
            ],
            shortTitle: "Next question",
            systemImageName: "mic.fill"
        )
    }
}
