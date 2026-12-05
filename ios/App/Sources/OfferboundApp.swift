import SwiftUI
import SwiftData
import CoreSpotlight
import OfferboundCore

@main
struct OfferboundApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel.live()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            Group {
                if model.profile == nil {
                    OnboardingView()
                        .transition(.opacity)
                } else {
                    RootView()
                        .transition(.opacity.combined(with: .scale(scale: 1.04)))
                }
            }
            .animation(Motion.smooth, value: model.profile == nil)
            .environment(model)
            .modelContainer(model.container)
            .onContinueUserActivity(CSSearchableItemActionType) { activity in
                Router.shared.pendingPoint = SpotlightIndex.pointID(from: activity)
            }
            .task(id: model.trackID) { SpotlightIndex.rebuild(model: model) }
            .onChange(of: scenePhase) { _, phase in
                if phase == .background {
                    Router.updateQuickActions(model: model)
                    Task { await Reminders.reschedule(model: model) }
                }
            }
        }
    }
}

enum AppTab: Hashable {
    case today, path, progress, interview
}

/// Today / Path / Progress, plus Interview as a separate round button.
/// On iOS 26 the system draws the tab bar in Liquid Glass and puts the `.search`-role tab in its own circle.
struct RootView: View {
    @Environment(AppModel.self) private var model
    @State private var tab: AppTab = .today
    @State private var destination: Destination?
    private let router = Router.shared

    private enum Destination: Identifiable {
        case mock
        case practice(ContentBundle.Point, ContentBundle.Question)

        var id: String {
            switch self {
            case .mock: "mock"
            case .practice(let point, let question): point.id + "/" + question.id
            }
        }
    }

    var body: some View {
        TabView(selection: $tab) {
            Tab("Today", systemImage: "calendar", value: AppTab.today) {
                TodayView()
            }
            Tab("Path", systemImage: "point.topleft.down.to.point.bottomright.curvepath", value: AppTab.path) {
                PathView(role: (model.today ?? SampleData.today).role)
            }
            Tab("Progress", systemImage: "chart.bar", value: AppTab.progress) {
                ProgressTabView()
            }
            Tab("Interview", systemImage: "waveform", value: AppTab.interview, role: .search) {
                InterviewView()
            }
        }
        .tint(Palette.ink)
        .modifier(MinimizeTabBarOnScroll())
        .fullScreenCover(item: $destination) { destination in
            switch destination {
            case .mock: MockRoomView(setup: Preferences.mockSetup)
            case .practice(let point, let question): PracticeFlowView(point: point, question: question)
            }
        }
        .onChange(of: router.pendingPoint, initial: true) { _, id in
            guard id != nil else { return }
            destination = nil
            tab = .path
        }
        .onChange(of: router.pending, initial: true) { _, route in
            guard let route, destination == nil else { return }
            router.pending = nil
            switch route {
            case .mock:
                tab = .interview
                destination = .mock
            case .upNext:
                tab = .today
                if let next = model.today?.upNext, let point = model.point(next.id), let question = model.nextQuestion(in: point) {
                    destination = .practice(point, question)
                }
            }
        }
    }
}

private struct MinimizeTabBarOnScroll: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.tabBarMinimizeBehavior(.onScrollDown)
        } else {
            content
        }
    }
}
