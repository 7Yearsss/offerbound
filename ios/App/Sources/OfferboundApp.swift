import SwiftUI
import OfferboundCore

@main
struct OfferboundApp: App {
    @State private var model = AppModel.live()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
        }
    }
}

enum AppTab: Hashable {
    case today, path, progress, practice
}

/// Today / Path / Progress, plus the microphone as a separate round button.
/// On iOS 26 the system draws the tab bar in Liquid Glass and puts the `.search`-role tab in its own circle.
struct RootView: View {
    @State private var tab: AppTab = .today

    var body: some View {
        TabView(selection: $tab) {
            Tab("Today", systemImage: "calendar", value: AppTab.today) {
                TodayView(snapshot: SampleData.today)
            }
            Tab("Path", systemImage: "point.topleft.down.to.point.bottomright.curvepath", value: AppTab.path) {
                PathView(role: SampleData.today.role)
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
