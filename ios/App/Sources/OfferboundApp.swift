import SwiftUI
import SwiftData
import OfferboundCore

@main
struct OfferboundApp: App {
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
            .onChange(of: scenePhase) { _, phase in
                if phase == .background { Task { await Reminders.reschedule(model: model) } }
            }
        }
    }
}

enum AppTab: Hashable {
    case today, path, progress, practice
}

/// Today / Path / Progress, plus the microphone as a separate round button.
/// On iOS 26 the system draws the tab bar in Liquid Glass and puts the `.search`-role tab in its own circle.
struct RootView: View {
    @Environment(AppModel.self) private var model
    @State private var tab: AppTab = .today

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
            Tab("Practice", systemImage: "mic.fill", value: AppTab.practice, role: .search) {
                QuickPracticeView()
            }
        }
        .tint(Palette.ink)
        .modifier(MinimizeTabBarOnScroll())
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
